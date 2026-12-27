extends TestCase
## C 阶段粮仓最小验证：建造、存入/取出、容量、产权、守恒、存档迁移。

const TEST_ROOT := "user://test_granary_saves"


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


func _check_conservation(sim: WorldSimulator) -> void:
	var res: ResourceSystem = sim.resource_system()
	var gs: GranarySystem = sim.granary_system()
	sim._update_stats()
	var food_total := res.map_food_total() + res.agents_food_total() + gs.total_stored_food()
	assert_almost_eq(food_total, float(sim.stats["total_food"]), 0.05, "食物总量 = 地图 + 携带 + 粮仓")
	var expected_food := float(sim.stats["initial_food"]) + float(sim.stats["cumulative_food_regenerated"]) + float(sim.stats.get("farm_food_harvested", 0.0)) - float(sim.stats["cumulative_food_consumed"]) - float(sim.stats.get("farm_seed_used", 0.0))
	assert_almost_eq(float(sim.stats["total_food"]), expected_food, 0.1, "粮仓账目下食物守恒恒等式成立")
	var facility_wood := sim.facility_system().wood_in_facilities() if sim.facility_system() != null else 0.0
	var wood_total := res.map_wood_total() + res.agents_wood_total() + sim.house_system().wood_in_houses() + gs.wood_in_granaries() + facility_wood
	assert_almost_eq(wood_total, float(sim.stats["total_wood"]), 0.05, "木材总量 = 地图 + 携带 + 房屋 + 粮仓 + 设施")
	assert_almost_eq(float(sim.stats["total_wood"]), float(sim.stats["initial_wood"]) + float(sim.stats["cumulative_wood_regenerated"]), 0.1, "木材账目恒等式成立")


func test_granary_build_deposit_and_conservation() -> void:
	var sim := _new_sim(20261226, "abundant", "fast")
	var gs: GranarySystem = sim.granary_system()
	for i in range(800):
		sim.step()
		if gs.completed_count() >= 1 and float(sim.stats.get("granary_food_stored", 0.0)) >= 4.0:
			break
	print("  [GRANARY] tick=%d built=%d stored=%.1f deposited=%.1f withdrawn=%.1f granary_wood=%.1f" % [
		sim.tick, gs.completed_count(), float(sim.stats.get("granary_food_stored", 0.0)),
		float(sim.stats.get("granary_food_deposited", 0.0)), float(sim.stats.get("granary_food_withdrawn", 0.0)),
		float(sim.stats.get("granary_wood", 0.0)),
	])
	assert_true(gs.completed_count() >= 1, "氏族应自主建成粮仓")
	assert_true(float(sim.stats.get("granary_food_deposited", 0.0)) > 0.0, "居民应把食物运入粮仓")
	assert_true(float(sim.stats.get("granary_food_stored", 0.0)) > 0.0, "粮仓应有库存")
	assert_true(sim.history.events_of_type("granary_started").size() >= 1, "记录粮仓开工历史")
	assert_true(sim.history.events_of_type("granary_completed").size() >= 1, "记录粮仓完工历史")
	_check_conservation(sim)


func _set_carrying(sim: WorldSimulator, agent: Agent, value: float) -> void:
	# 测试直接注入携带食物时同步调整初始账目，保持守恒恒等式可验证
	var delta := value - agent.carrying_food
	agent.carrying_food = value
	sim.stats["initial_food"] = float(sim.stats["initial_food"]) + delta
	sim.stats["total_food"] = float(sim.stats["total_food"]) + delta


func test_granary_deposit_withdraw_capacity_and_owner() -> void:
	var sim := _new_sim(4242, "abundant", "normal")
	var gs: GranarySystem = sim.granary_system()
	var agent: Agent = null
	for agent_v in sim.agents:
		var a: Agent = agent_v
		if a.alive and a.age >= 16.0 and a.clan_id >= 0:
			agent = a
			break
	assert_true(agent != null, "找到成年氏族成员")
	if agent == null:
		return
	var clan_id := agent.clan_id
	var site := gs.find_site(agent, clan_id)
	assert_true(site != Vector2i(-1, -1), "找到粮仓选址")
	var g := gs.start_project(clan_id, site, sim.tick)
	assert_true(g != null, "粮仓立项成功")
	if g == null:
		return
	assert_true(gs.start_project(clan_id, site, sim.tick) == null, "同一氏族不重复立项")
	g.state = Granary.STATE_COMPLETE
	g.completed_tick = sim.tick
	_set_carrying(sim, agent, 5.0)
	var dep := gs.deposit(g, agent, 3.0)
	assert_almost_eq(dep, 3.0, 0.0001, "存入 3.0 食物")
	assert_almost_eq(g.stored_food, 3.0, 0.0001, "粮仓库存增加")
	assert_almost_eq(agent.carrying_food, 2.0, 0.0001, "居民携带相应减少")
	var wd := gs.withdraw(g, agent, 1.0)
	assert_almost_eq(wd, 1.0, 0.0001, "取出 1.0 食物")
	assert_almost_eq(g.stored_food, 2.0, 0.0001, "粮仓库存减少")
	assert_almost_eq(agent.carrying_food, 3.0, 0.0001, "居民携带相应增加")
	# 容量上限（直接设置库存时同步调整初始账目）
	var fill_delta := (g.capacity - 0.5) - g.stored_food
	g.stored_food = g.capacity - 0.5
	sim.stats["initial_food"] = float(sim.stats["initial_food"]) + fill_delta
	_set_carrying(sim, agent, 5.0)
	var dep2 := gs.deposit(g, agent, 3.0)
	assert_almost_eq(dep2, 0.5, 0.0001, "存入量不超过剩余容量")
	assert_almost_eq(g.stored_food, g.capacity, 0.0001, "库存不超过容量")
	# 非成员不能存取
	var outsider: Agent = null
	for agent_v in sim.agents:
		var a: Agent = agent_v
		if a.alive and a.id != agent.id and a.clan_id >= 0 and a.clan_id != clan_id:
			outsider = a
			break
	assert_true(outsider != null, "找到其他氏族成员")
	if outsider != null:
		_set_carrying(sim, outsider, 4.0)
		assert_eq(gs.deposit(g, outsider, 1.0), 0.0, "非成员不能存入")
		assert_eq(gs.withdraw(g, outsider, 1.0), 0.0, "非成员不能取出")
	_check_conservation(sim)


func test_granary_save_load_and_v9_migration() -> void:
	GameManager.new_game("abundant", 20261226, "fast")
	var sim: WorldSimulator = GameManager.simulator
	var gs: GranarySystem = sim.granary_system()
	for i in range(400):
		GameManager.step(1, false)
		if gs.completed_count() >= 1:
			break
	assert_true(gs.completed_count() >= 1, "保存前已有粮仓")
	assert_true(GameManager.save_game_to_slot(0).get("ok", false), "保存含粮仓世界")
	var snapshot: Dictionary = sim.to_dict()
	GameManager.abandon_game()
	var loaded: Dictionary = GameManager.load_game_from_slot(0)
	assert_true(loaded.get("ok", false), "读取含粮仓世界")
	assert_true(GameManager.simulator.to_dict() == snapshot, "粮仓与地图索引随存档完整恢复")
	# 构造 v9 旧档：无 granaries、地图无 owner_granary、无粮仓统计键
	GameManager.save_game_to_slot(0)
	var path := SaveManager.slot_path(0)
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	assert_true(data is Dictionary, "存档可解析")
	var envelope: Dictionary = data
	envelope["save_version"] = 9
	var world: Dictionary = envelope["state"]["world"]
	world.erase("granaries")
	(world["map"] as Dictionary).erase("owner_granary")
	for key in ["granary_food_stored", "granary_food_deposited", "granary_food_withdrawn", "granary_wood", "granaries_built"]:
		(world["stats"] as Dictionary).erase(key)
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(JSON.stringify(envelope))
	file.close()
	var loaded_old: Dictionary = SaveManager.load_game(0)
	assert_true(loaded_old.get("ok", false), "v9 存档可升级读取：%s" % str(loaded_old.get("error", "")))
	assert_eq(int(loaded_old.get("migrated_from", -1)), 9, "记录迁移来源版本 v9")
	var result: Dictionary = GameManager.load_game_from_slot(0)
	assert_true(result.get("ok", false), "v9 存档可进入模拟")
	assert_eq(GameManager.simulator.granary_system().granaries.size(), 0, "v9 迁移后无历史粮仓")
	assert_true(GameManager.step(10).get("ok", false), "v9 迁移后的世界可继续演化")
