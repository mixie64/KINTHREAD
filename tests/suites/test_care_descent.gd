extends TestCase
## B2-2 照料、社会亲子与继嗣的最小验证测试。

const TEST_ROOT := "user://test_care_saves"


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


func _new_sim(seed_value: int, env_id: String, mode: String = "normal") -> WorldSimulator:
	return WorldSimulator.create_new(seed_value, env_id, _new_rng(seed_value), mode)


func _care_edge_count(sim: WorldSimulator) -> int:
	var count := 0
	for edge_v in sim.genealogy.edges:
		if str((edge_v as Dictionary)["type"]) == Genealogy.TYPE_CARE:
			count += 1
	return count


func test_care_edges_food_transfer_and_conservation() -> void:
	var sim := _new_sim(20261226, "abundant", "fast")
	for i in range(160):
		sim.step()
	var formed := int(float(sim.stats.get("care_relationships_formed", 0.0)))
	var care_food := float(sim.stats.get("care_food_consumed", 0.0))
	assert_true(formed > 0, "应有照料关系形成")
	assert_true(_care_edge_count(sim) > 0, "Genealogy 中记录照料边")
	assert_true(care_food > 0.0, "照料产生真实食物转移")
	var res: ResourceSystem = sim.resource_system()
	var granary_food := sim.granary_system().total_stored_food() if sim.granary_system() != null else 0.0
	assert_almost_eq(res.map_food_total() + res.agents_food_total() + granary_food, float(sim.stats["total_food"]), 0.05, "食物总量 = 地图 + 携带 + 粮仓")
	var expected := float(sim.stats["initial_food"]) + float(sim.stats["cumulative_food_regenerated"]) + float(sim.stats.get("farm_food_harvested", 0.0)) - float(sim.stats["cumulative_food_consumed"]) - float(sim.stats.get("farm_seed_used", 0.0))
	assert_almost_eq(float(sim.stats["total_food"]), expected, 0.1, "照料食物转移保持资源守恒")
	assert_true(sim.care_system().dependents_of(sim.care_system().caregiver_of(sim.agents[0].id)).size() >= 0, "照料查询可用")


func test_caregiver_death_reassigns_caregiver() -> void:
	var sim := _new_sim(20261226, "abundant", "fast")
	var care: CareSystem = sim.care_system()
	var child: Agent = null
	var cg_id := -1
	for i in range(200):
		sim.step()
		for agent_v in sim.agents:
			var a: Agent = agent_v
			if a.alive and care.is_dependent(a):
				var c := care.caregiver_of(a.id)
				if c >= 0:
					child = a
					cg_id = c
					break
		if child != null:
			break
	assert_true(child != null and cg_id >= 0, "应出现有照料者的幼年居民")
	if child == null or cg_id < 0:
		return
	var cg := sim.find_agent(cg_id)
	assert_true(cg != null, "照料者存在")
	cg.health = 0.0
	sim.step()
	for i in range(40):
		sim.step()
	var new_cg := care.caregiver_of(child.id)
	assert_true(new_cg >= 0 and new_cg != cg_id, "照料者死亡后幼童找到新的照料者")
	assert_true(child.alive, "幼童在重新分配后存活")
	assert_true(sim.genealogy.caregivers(child.id).has(new_cg), "新的照料关系写入 Genealogy")
	assert_true(int(float(sim.stats.get("care_reassignments", 0.0))) >= 1, "记录照料重新分配统计")
	var events: Array = sim.history.events_of_type("care_reassigned")
	assert_true(events.size() >= 1, "重新分配写入历史事件")


func test_descent_rules_change_newborn_clan() -> void:
	var sim := _new_sim(4242, "abundant", "normal")
	var rep: ReproductionSystem = sim.reproduction_system()
	var society: SocietySystem = sim.society_system()
	var gest: Agent = null
	var co: Agent = null
	for agent_v in sim.agents:
		var a: Agent = agent_v
		if not a.alive or a.clan_id < 0:
			continue
		if gest == null:
			gest = a
		elif a.clan_id != gest.clan_id:
			co = a
			break
	assert_true(gest != null and co != null, "找到分属不同氏族的两位居民")
	if gest == null or co == null:
		return
	var g_clan := gest.clan_id
	var c_clan := co.clan_id
	var bilateral := rep.resolve_descent_clans(gest, co)
	assert_true(bilateral.has(g_clan) and bilateral.has(c_clan), "双系继嗣同时属于父母双方氏族")
	assert_eq(bilateral[0], g_clan, "双系主归属随妊娠者")
	assert_true(society.set_clan_institution(g_clan, "clan_exogamy_polygamy"), "切换为父系制度")
	assert_eq(rep.resolve_descent_clans(gest, co), [c_clan], "父系继嗣随共同亲本氏族")
	assert_true(society.set_clan_institution(g_clan, "matrilineal_household"), "切换为母系制度")
	assert_eq(rep.resolve_descent_clans(gest, co), [g_clan], "母系继嗣随妊娠者氏族")
	assert_true(society.set_clan_institution(g_clan, "ambilineal_communal"), "切换为双可继嗣制度")
	var pg := society.clan_population(g_clan, sim.agents)
	var pc := society.clan_population(c_clan, sim.agents)
	var expected_ambilineal := c_clan if pc < pg else g_clan
	assert_eq(rep.resolve_descent_clans(gest, co), [expected_ambilineal], "双可继嗣随存活人口较少的氏族")
	assert_true(society.set_clan_institution(g_clan, "default"), "恢复默认制度")
	# 实际出生：默认双系下新生儿获得氏族成员资格与继嗣事件数据
	var fast := _new_sim(20261226, "abundant", "fast")
	for i in range(160):
		fast.step()
		if float(fast.stats.get("births", 0.0)) >= 1.0:
			break
	var child: Agent = null
	for agent_v in fast.agents:
		var a: Agent = agent_v
		if not fast.genealogy.biological_parents(a.id).is_empty():
			child = a
			break
	assert_true(child != null, "快速模式出现新生儿")
	if child != null:
		assert_true(child.clan_id >= 0 and child.clan_ids.has(child.clan_id), "新生儿按继嗣规则获得氏族成员资格")
		assert_true((fast.society_system().clans[child.clan_id] as Clan).member_ids.has(child.id), "氏族成员名单包含新生儿")
		var child_parents: Array[int] = fast.genealogy.biological_parents(child.id)
		assert_eq(child_parents.size(), 2, "新生儿有两位生物父母")
		if child_parents.size() >= 2:
			var cp1 := fast.find_agent(child_parents[0])
			var cp2 := fast.find_agent(child_parents[1])
			assert_true(cp1 != null and cp2 != null, "生物父母可查询")
			if cp1 != null and cp2 != null:
				assert_true(child.surname == cp1.surname or child.surname == cp2.surname, "新生儿姓氏按继嗣规则随父或随母")
		assert_eq(child.name, child.surname + Agent.pick_given_name(child.id, child.sex), "姓名格式为姓+名")
		assert_false(child.display_name().contains("居民"), "显示名称不含居民编号")
		var births: Array = fast.history.events_of_type("birth")
		assert_true(births.size() >= 1 and str((births[0] as Dictionary)["data"]).contains("descent_rule"), "出生事件记录继嗣规则")


func test_social_parent_and_biological_coexist() -> void:
	var sim := _new_sim(20261226, "abundant", "fast")
	var child: Agent = null
	for i in range(200):
		sim.step()
		for agent_v in sim.agents:
			var a: Agent = agent_v
			if a.alive and sim.genealogy.biological_parents(a.id).size() >= 2:
				child = a
				break
		if child != null:
			break
	assert_true(child != null, "出现有双生物父母的新生儿")
	if child == null:
		return
	var bio: Array[int] = sim.genealogy.biological_parents(child.id)
	var parent := sim.find_agent(bio[0])
	var other: Agent = null
	for agent_v in sim.agents:
		var a: Agent = agent_v
		if a.alive and a.id != child.id and not bio.has(a.id) and a.age >= 9.0 and a.clan_id >= 0:
			other = a
			break
	assert_true(parent != null and other != null, "找到生物父母与其他成年居民")
	if parent == null or other == null:
		return
	assert_true(sim.execute_command({"action": "set_clan_institution", "clan_id": other.clan_id, "institution_id": "clan_exogamy_polygamy"}).get("ok", false), "允许继亲的社会亲子规则")
	var formed: Dictionary = sim.execute_command({"action": "form_partnership", "a": parent.id, "b": other.id})
	assert_true(formed.get("ok", false), "父母与新的伴侣形成伴侣关系")
	for i in range(15):
		sim.step()
	assert_true(sim.genealogy.social_parents(child.id).has(other.id), "新伴侣成为幼童的社会父母（继亲）")
	assert_eq(sim.genealogy.biological_parents(child.id).size(), 2, "生物亲子关系保持独立记录")
	assert_true(sim.history.events_of_type("step_parent").size() >= 1, "继亲关系写入历史")


func test_care_save_load_and_v8_migration() -> void:
	GameManager.new_game("abundant", 20261226, "fast")
	for i in range(100):
		GameManager.step(1, false)
	var sim: WorldSimulator = GameManager.simulator
	var care_edges_before := _care_edge_count(sim)
	assert_true(care_edges_before > 0, "保存前已存在照料边")
	assert_true(GameManager.save_game_to_slot(0).get("ok", false), "保存照料世界")
	var snapshot: Dictionary = sim.to_dict()
	GameManager.abandon_game()
	var loaded: Dictionary = GameManager.load_game_from_slot(0)
	assert_true(loaded.get("ok", false), "读取照料世界")
	assert_true(GameManager.simulator.to_dict() == snapshot, "照料边与氏族成员随存档完整恢复")
	# 构造 v8 旧档：无 clan_ids、无照料边、无照料统计
	GameManager.save_game_to_slot(0)
	var path := SaveManager.slot_path(0)
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	assert_true(data is Dictionary, "存档可解析")
	var envelope: Dictionary = data
	envelope["save_version"] = 8
	var world: Dictionary = envelope["state"]["world"]
	for entry in world["agents"]:
		(entry as Dictionary).erase("clan_ids")
	var gen: Dictionary = world["genealogy"]
	var kept: Array = []
	for edge_v in gen["edges"]:
		if str((edge_v as Dictionary).get("type", "")) != "care":
			kept.append(edge_v)
	gen["edges"] = kept
	for key in ["care_food_consumed", "care_relationships_formed", "care_reassignments", "social_parent_edges_formed"]:
		(world["stats"] as Dictionary).erase(key)
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(JSON.stringify(envelope))
	file.close()
	var loaded_old: Dictionary = SaveManager.load_game(0)
	assert_true(loaded_old.get("ok", false), "v8 存档可升级读取：%s" % str(loaded_old.get("error", "")))
	assert_eq(int(loaded_old.get("migrated_from", -1)), 8, "记录迁移来源版本 v8")
	var result: Dictionary = GameManager.load_game_from_slot(0)
	assert_true(result.get("ok", false), "v8 存档可进入模拟")
	for agent_v in GameManager.simulator.agents:
		var a: Agent = agent_v
		if a.clan_id >= 0:
			assert_true(a.clan_ids.has(a.clan_id), "v8 迁移后 clan_ids 由 clan_id 补齐")
	assert_true(GameManager.step(10).get("ok", false), "v8 迁移后的世界可继续演化")
