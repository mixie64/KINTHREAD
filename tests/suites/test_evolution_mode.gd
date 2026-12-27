extends TestCase
## B2-1.1 快速演化模式测试：预设解析、正常模式兼容、快速模式世代速度、切换与存档。

const TEST_ROOT := "user://test_evo_saves"


func before_each() -> void:
	GameManager.abandon_game()
	if DirAccess.dir_exists_absolute(TEST_ROOT):
		var dir := DirAccess.open(TEST_ROOT)
		if dir != null:
			for file_name in dir.get_files():
				dir.remove(file_name)
	SaveManager.set_save_root(TEST_ROOT)


func after_each() -> void:
	GameManager.abandon_game()
	SaveManager.reset_save_root()


func _new_rng(seed_value: int) -> RngService:
	var rng := RngManager.create_service(seed_value)
	for stream_name in DataManager.get_stream_names():
		rng.get_stream(str(stream_name))
	return rng


func _new_sim(seed_value: int, env_id: String, mode: String) -> WorldSimulator:
	return WorldSimulator.create_new(seed_value, env_id, _new_rng(seed_value), mode)


func _max_generation(sim: WorldSimulator) -> int:
	var cache: Dictionary = {}
	var best := 0
	for agent_v in sim.agents:
		var a: Agent = agent_v
		best = maxi(best, _depth(sim, a.id, cache, {}))
	return best


func _depth(sim: WorldSimulator, agent_id: int, cache: Dictionary, visiting: Dictionary) -> int:
	if cache.has(agent_id):
		return int(cache[agent_id])
	if visiting.has(agent_id):
		return 0
	visiting[agent_id] = true
	var ps: Array[int] = sim.genealogy.biological_parents(agent_id)
	var m := 0
	for p in ps:
		m = maxi(m, _depth(sim, int(p), cache, visiting) + 1)
	cache[agent_id] = m
	visiting.erase(agent_id)
	return m


func test_profiles_resolve_and_normal_keeps_base() -> void:
	assert_true(DataManager.has_evolution_profile("normal"), "存在正常演化预设")
	assert_true(DataManager.has_evolution_profile("fast"), "存在快速演化预设")
	var base_rep := DataManager.get_sim_section("reproduction")
	var base_kin := DataManager.get_sim_section("kinship")
	var base_agent := DataManager.get_sim_section("agent")
	var normal := DataManager.resolve_sim_config("normal")
	assert_eq(normal.get("reproduction", {}), base_rep, "正常模式生育配置与基础参数一致")
	var normal_kin: Dictionary = normal.get("kinship", {})
	for key in ["interaction_distance", "interaction_interval_ticks", "familiarity_gain_per_interaction", "familiarity_threshold", "partnership_min_age", "partnership_close_kin_depth", "partnership_recent_interaction_ticks", "partnership_max_candidates"]:
		assert_eq(normal_kin.get(key), base_kin.get(key), "正常模式基础婚配参数保持不变：%s" % key)
	assert_eq(normal.get("agent", {}), base_agent, "正常模式居民配置与基础参数一致")
	var fast := DataManager.resolve_sim_config("fast")
	var fast_rep: Dictionary = fast.get("reproduction", {})
	assert_true(float(fast_rep.get("newborn_growth_age", 99.0)) < float(base_rep.get("newborn_growth_age", 0.0)), "快速模式缩短成长年龄")
	assert_true(int(fast_rep.get("gestation_duration_ticks", 999)) < int(base_rep.get("gestation_duration_ticks", 0)), "快速模式缩短妊娠时长")
	assert_true(float(fast_rep.get("reproductive_min_age", 99.0)) < float(base_rep.get("reproductive_min_age", 0.0)), "快速模式提前可生育年龄")
	assert_true(float(base_rep.get("newborn_growth_age", 0.0)) == 14.0, "基础成长年龄未被修改")


func test_fast_mode_accelerates_generations() -> void:
	var normal := _new_sim(20261226, "abundant", "normal")
	var fast := _new_sim(20261226, "abundant", "fast")
	assert_eq(normal.evolution_mode, "normal", "默认/正常模式标记正确")
	assert_eq(fast.evolution_mode, "fast", "快速模式标记正确")
	for i in range(520):
		normal.step()
		fast.step()
	var n_births := int(float(normal.stats.get("births", 0.0)))
	var f_births := int(float(fast.stats.get("births", 0.0)))
	var n_gen := _max_generation(normal)
	var f_gen := _max_generation(fast)
	print("  [EVO] normal births=%d alive=%d deaths=%d gen=%d | fast births=%d alive=%d deaths=%d gen=%d partnerships=%d/%d consumed=%d" % [
		n_births, normal.alive_count(), normal.death_count(), n_gen,
		f_births, fast.alive_count(), fast.death_count(), f_gen,
		int(float(normal.stats.get("partnerships_formed", 0.0))), int(float(fast.stats.get("partnerships_formed", 0.0))),
		int(float(fast.stats.get("cumulative_food_consumed", 0.0))),
	])
	assert_true(f_births > n_births, "快速模式出生数应明显高于正常模式")
	assert_true(f_births >= 8, "快速模式在 520 tick 内应有多次出生")
	assert_true(f_gen >= 2, "快速模式在 520 tick 内应出现孙辈（至少 3 代）")
	assert_true(n_gen <= 1, "正常模式同期尚未出现孙辈")
	assert_true(fast.alive_count() > normal.alive_count(), "快速模式人口增长更快")
	assert_true(fast.alive_count() <= int(fast.effective_sim_section("reproduction").get("population_hard_cap", 38)), "快速模式人口不超过硬上限")
	assert_true(int(float(fast.stats.get("partnerships_formed", 0.0))) > int(float(normal.stats.get("partnerships_formed", 0.0))), "快速模式形成更多伴侣")


func test_mode_switch_is_deterministic_and_saved() -> void:
	GameManager.new_game("abundant", 4242, "normal")
	assert_eq(GameManager.simulator.evolution_mode, "normal", "新游戏初始为正常模式")
	GameManager.step(20, false)
	var switched: Dictionary = GameManager.set_evolution_mode("fast")
	assert_true(switched.get("ok", false), "游戏内可切换到快速模式")
	assert_eq(GameManager.simulator.evolution_mode, "fast", "切换后模式生效")
	assert_true(GameManager.simulator.effective_sim_section("reproduction").get("newborn_growth_age", 0.0) == 6.0, "切换后生效配置为快速档")
	var events: Array = GameManager.simulator.history.events_of_type("evolution_mode_changed")
	assert_eq(events.size(), 1, "切换写入世界历史")
	assert_eq(str((events[0] as Dictionary).get("source", "")), WorldHistory.SOURCE_PLAYER, "切换历史来源为玩家干预")
	var save_result: Dictionary = GameManager.save_game_to_slot(0)
	assert_true(save_result.get("ok", false), "保存快速模式世界")
	var saved_mode: String = GameManager.simulator.evolution_mode
	var snapshot: Dictionary = GameManager.simulator.to_dict()
	GameManager.abandon_game()
	var load_result: Dictionary = GameManager.load_game_from_slot(0)
	assert_true(load_result.get("ok", false), "读取快速模式世界")
	assert_eq(GameManager.simulator.evolution_mode, saved_mode, "存档保存并恢复演化模式")
	assert_true(GameManager.simulator.to_dict() == snapshot, "读档后世界快照一致")
	# 同种子 + 同切换时点 → 后续演化一致
	var a := _new_sim(777, "island", "normal")
	var b := _new_sim(777, "island", "normal")
	for i in range(15):
		a.step()
		b.step()
	a.set_evolution_mode("fast")
	b.set_evolution_mode("fast")
	for i in range(60):
		a.step()
		b.step()
	assert_true(a.to_dict() == b.to_dict(), "同种子同切换时点演化保持确定性")


func test_v7_save_migrates_to_v8() -> void:
	GameManager.new_game("abundant", 20261226, "normal")
	GameManager.step(10)
	assert_true(GameManager.save_game_to_slot(0).get("ok", false), "准备存档")
	var path := SaveManager.slot_path(0)
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	assert_true(data is Dictionary, "存档可解析")
	var envelope: Dictionary = data
	envelope["save_version"] = 7
	(envelope["state"]["world"] as Dictionary).erase("evolution_mode")
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(JSON.stringify(envelope))
	file.close()
	var loaded: Dictionary = SaveManager.load_game(0)
	assert_true(loaded.get("ok", false), "v7 存档应能升级读取：%s" % str(loaded.get("error", "")))
	assert_eq(int(loaded.get("migrated_from", -1)), 7, "记录迁移来源版本 v7")
	var result: Dictionary = GameManager.load_game_from_slot(0)
	assert_true(result.get("ok", false), "v7 存档应能进入模拟")
	assert_eq(GameManager.simulator.evolution_mode, "normal", "v7 旧存档默认按正常演化")
	assert_true(GameManager.step(10).get("ok", false), "迁移后的世界可继续演化")
