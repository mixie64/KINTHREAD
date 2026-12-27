extends TestCase
## D 阶段最小农业验证：适合土地、播种消耗种子、生长、收获、劳动时间、守恒、存档迁移。

const TEST_ROOT := "user://test_farm_saves"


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


func _check_food_conservation(sim: WorldSimulator) -> void:
	var res: ResourceSystem = sim.resource_system()
	var granary_food := sim.granary_system().total_stored_food() if sim.granary_system() != null else 0.0
	sim._update_stats()
	var food_total := res.map_food_total() + res.agents_food_total() + granary_food
	assert_almost_eq(food_total, float(sim.stats["total_food"]), 0.05, "食物总量 = 地图 + 携带 + 粮仓")
	var expected := float(sim.stats["initial_food"]) + float(sim.stats["cumulative_food_regenerated"]) + float(sim.stats.get("farm_food_harvested", 0.0)) - float(sim.stats["cumulative_food_consumed"]) - float(sim.stats.get("farm_seed_used", 0.0))
	assert_almost_eq(float(sim.stats["total_food"]), expected, 0.1, "农业账目下食物守恒恒等式成立")


func _set_carrying(sim: WorldSimulator, agent: Agent, value: float) -> void:
	var delta := value - agent.carrying_food
	agent.carrying_food = value
	sim.stats["initial_food"] = float(sim.stats["initial_food"]) + delta
	sim.stats["total_food"] = float(sim.stats["total_food"]) + delta


func test_farm_plant_grow_harvest_in_simulation() -> void:
	var sim := _new_sim(20261226, "abundant", "fast")
	var fs: FarmSystem = sim.farm_system()
	for i in range(1200):
		sim.step()
		if float(sim.stats.get("farm_food_harvested", 0.0)) > 0.0:
			break
	print("  [FARM] tick=%d farms=%d planted=%.1f seed=%.1f harvested=%.1f labor=%d" % [
		sim.tick, fs.completed_count(), float(sim.stats.get("farm_food_harvested", 0.0)) + float(sim.stats.get("farm_seed_used", 0.0)),
		float(sim.stats.get("farm_seed_used", 0.0)), float(sim.stats.get("farm_food_harvested", 0.0)),
		int(float(sim.stats.get("farm_labor_ticks", 0.0))),
	])
	assert_true(fs.completed_count() >= 1, "氏族应开垦农田")
	assert_true(float(sim.stats.get("farm_seed_used", 0.0)) > 0.0, "播种消耗真实种子食物")
	assert_true(float(sim.stats.get("farm_food_harvested", 0.0)) > 0.0, "成熟后收获产出食物")
	assert_true(float(sim.stats.get("farm_labor_ticks", 0.0)) > 0.0, "农业消耗居民劳动时间")
	assert_true(sim.history.events_of_type("farm_cleared").size() >= 1, "记录开垦事件")
	assert_true(sim.history.events_of_type("farm_planted").size() >= 1, "记录播种事件")
	assert_true(sim.history.events_of_type("farm_harvested").size() >= 1, "记录收获事件")
	for fid in fs.farms.keys():
		var f: Farm = fs.farms[fid]
		assert_eq(sim.map.terrain_at(f.x, f.y), WorldGenerator.TERRAIN_PLAIN, "农田只开垦在平原地形")
	_check_food_conservation(sim)


func test_farm_site_seed_growth_and_harvest_api() -> void:
	var sim := _new_sim(4242, "abundant", "normal")
	var fs: FarmSystem = sim.farm_system()
	var agent: Agent = null
	for agent_v in sim.agents:
		var a: Agent = agent_v
		if a.alive and a.age >= 16.0 and a.clan_id >= 0:
			agent = a
			break
	assert_true(agent != null, "找到成年氏族成员")
	if agent == null:
		return
	# 不适合的格子（山地或已有建筑）不能开垦
	var bad_cell := Vector2i(-1, -1)
	for y in range(sim.map.height):
		for x in range(sim.map.width):
			if sim.map.terrain_at(x, y) == WorldGenerator.TERRAIN_MOUNTAIN:
				bad_cell = Vector2i(x, y)
				break
		if bad_cell.x >= 0:
			break
	assert_true(bad_cell.x >= 0, "找到山地格")
	assert_true(fs.create_farm(agent.clan_id, bad_cell, sim.tick) == null, "山地不能开垦为农田")
	var site := fs.find_site(agent, agent.clan_id)
	assert_true(site != Vector2i(-1, -1), "找到适合的农田选址")
	var farm := fs.create_farm(agent.clan_id, site, sim.tick)
	assert_true(farm != null, "农田开垦成功")
	if farm == null:
		return
	assert_eq(farm.state, Farm.STATE_EMPTY, "新农田为空田")
	# 把居民移动到农田格（模拟劳动需要到田）
	agent.x = farm.x
	agent.y = farm.y
	_set_carrying(sim, agent, 0.1)
	assert_false(fs.plant(farm, agent, sim.tick), "种子食物不足不能播种")
	_set_carrying(sim, agent, 2.0)
	assert_true(fs.plant(farm, agent, sim.tick), "有种子食物时播种成功")
	assert_eq(farm.state, Farm.STATE_GROWING, "播种后进入生长状态")
	assert_almost_eq(float(sim.stats.get("farm_seed_used", 0.0)), 0.5, 0.0001, "播种消耗种子食物")
	assert_almost_eq(agent.carrying_food, 1.5, 0.0001, "居民携带食物相应减少")
	for i in range(400):
		fs.update_growth(i + 1)
		if farm.state == Farm.STATE_RIPE:
			break
	assert_eq(farm.state, Farm.STATE_RIPE, "经过生长时间后成熟")
	assert_true(farm.pending_yield > 0.0, "成熟后具有待收产量")
	_set_carrying(sim, agent, 0.0)
	var moved := fs.harvest(farm, agent, sim.tick)
	assert_true(moved > 0.0, "收获产出食物")
	assert_almost_eq(agent.carrying_food, moved, 0.0001, "收获食物进入居民携带")
	assert_almost_eq(float(sim.stats.get("farm_food_harvested", 0.0)), moved, 0.0001, "收获计入农业产出")
	_check_food_conservation(sim)


func test_farm_save_load_and_v10_migration() -> void:
	GameManager.new_game("abundant", 20261226, "fast")
	var sim: WorldSimulator = GameManager.simulator
	var fs: FarmSystem = sim.farm_system()
	for i in range(900):
		GameManager.step(1, false)
		if fs.completed_count() >= 1:
			break
	assert_true(fs.completed_count() >= 1, "保存前已有农田")
	assert_true(GameManager.save_game_to_slot(0).get("ok", false), "保存含农田世界")
	var snapshot: Dictionary = sim.to_dict()
	GameManager.abandon_game()
	var loaded: Dictionary = GameManager.load_game_from_slot(0)
	assert_true(loaded.get("ok", false), "读取含农田世界")
	assert_true(GameManager.simulator.to_dict() == snapshot, "农田与地图索引随存档完整恢复")
	GameManager.save_game_to_slot(0)
	var path := SaveManager.slot_path(0)
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	assert_true(data is Dictionary, "存档可解析")
	var envelope: Dictionary = data
	envelope["save_version"] = 10
	var world: Dictionary = envelope["state"]["world"]
	world.erase("farms")
	(world["map"] as Dictionary).erase("owner_farm")
	for key in ["farm_food_harvested", "farm_seed_used", "farm_labor_ticks", "farms_created", "farms_harvested"]:
		(world["stats"] as Dictionary).erase(key)
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(JSON.stringify(envelope))
	file.close()
	var loaded_old: Dictionary = SaveManager.load_game(0)
	assert_true(loaded_old.get("ok", false), "v10 存档可升级读取：%s" % str(loaded_old.get("error", "")))
	assert_eq(int(loaded_old.get("migrated_from", -1)), 10, "记录迁移来源版本 v10")
	var result: Dictionary = GameManager.load_game_from_slot(0)
	assert_true(result.get("ok", false), "v10 存档可进入模拟")
	assert_eq(GameManager.simulator.farm_system().farms.size(), 0, "v10 迁移后无历史农田")
	assert_true(GameManager.step(10).get("ok", false), "v10 迁移后的世界可继续演化")
