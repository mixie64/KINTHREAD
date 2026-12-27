extends TestCase
## E 阶段社会基础设施最小验证：建造、工坊加成、公共场所/祭祀场所集体活动、存档迁移。

const TEST_ROOT := "user://test_facility_saves"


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
	var granary_food := sim.granary_system().total_stored_food() if sim.granary_system() != null else 0.0
	sim._update_stats()
	var food_total := res.map_food_total() + res.agents_food_total() + granary_food
	assert_almost_eq(food_total, float(sim.stats["total_food"]), 0.05, "食物总量 = 地图 + 携带 + 粮仓")
	var expected := float(sim.stats["initial_food"]) + float(sim.stats["cumulative_food_regenerated"]) + float(sim.stats.get("farm_food_harvested", 0.0)) - float(sim.stats["cumulative_food_consumed"]) - float(sim.stats.get("farm_seed_used", 0.0))
	assert_almost_eq(float(sim.stats["total_food"]), expected, 0.1, "食物守恒恒等式成立")
	var granary_wood := sim.granary_system().wood_in_granaries() if sim.granary_system() != null else 0.0
	var facility_wood := sim.facility_system().wood_in_facilities() if sim.facility_system() != null else 0.0
	var wood_total := res.map_wood_total() + res.agents_wood_total() + sim.house_system().wood_in_houses() + granary_wood + facility_wood
	assert_almost_eq(wood_total, float(sim.stats["total_wood"]), 0.05, "木材总量 = 地图 + 携带 + 房屋 + 粮仓 + 设施")


func _force_complete(fac: Facility) -> void:
	fac.wood_invested = fac.build_cost_wood
	fac.state = Facility.STATE_COMPLETE
	fac.completed_tick = 0


func test_facility_build_and_uses_in_simulation() -> void:
	var sim := _new_sim(20261226, "abundant", "fast")
	var fs: FacilitySystem = sim.facility_system()
	for i in range(2000):
		sim.step()
		if float(sim.stats.get("gatherings_held", 0.0)) >= 1.0 or float(sim.stats.get("rituals_held", 0.0)) >= 1.0:
			break
	var type_counts: Dictionary = {}
	for fid in fs.facilities.keys():
		var f: Facility = fs.facilities[fid]
		if f.is_complete():
			type_counts[f.type] = int(type_counts.get(f.type, 0)) + 1
	print("  [FACILITY] tick=%d completed=%d types=%s gatherings=%d rituals=%d facilities_built=%d facility_wood=%.1f" % [
		sim.tick, fs.completed_count(), str(type_counts),
		int(float(sim.stats.get("gatherings_held", 0.0))), int(float(sim.stats.get("rituals_held", 0.0))),
		int(float(sim.stats.get("facilities_built", 0.0))), float(sim.stats.get("facility_wood", 0.0)),
	])
	assert_true(fs.completed_count() >= 1, "氏族应自主建成社会基础设施")
	assert_true(sim.history.events_of_type("facility_started").size() >= 1, "记录设施开工历史")
	assert_true(sim.history.events_of_type("facility_completed").size() >= 1, "记录设施完工历史")
	assert_true(float(sim.stats.get("gatherings_held", 0.0)) + float(sim.stats.get("rituals_held", 0.0)) >= 1.0, "设施应产生实际集体活动/仪式")
	# 若建成工坊，氏族成员获得采集加成
	if int(type_counts.get(Facility.TYPE_WORKSHOP, 0)) >= 1:
		var bonus_found := false
		for agent_v in sim.agents:
			var a: Agent = agent_v
			if a.alive and fs.gather_speed_multiplier(a) > 1.0:
				bonus_found = true
				break
		assert_true(bonus_found, "工坊为氏族成员提供采集加成")
	_check_conservation(sim)


func test_workshop_bonus_plaza_and_ritual_effects() -> void:
	var sim := _new_sim(4242, "abundant", "normal")
	var fs: FacilitySystem = sim.facility_system()
	var society: SocietySystem = sim.society_system()
	var rel: RelationshipSystem = sim.relationship_system()
	# 找一个有图腾的氏族（1 或 2）和两名成年成员
	var clan_id := -1
	for cid_v in society.clans.keys():
		var c: Clan = society.clans[cid_v]
		if c.totem_id >= 0:
			clan_id = int(cid_v)
			break
	assert_true(clan_id >= 0, "找到有图腾的氏族")
	if clan_id < 0:
		return
	var members: Array = []
	for agent_v in sim.agents:
		var a: Agent = agent_v
		if a.alive and a.age >= 16.0 and society.agent_clan_ids(a).has(clan_id):
			members.append(a)
	assert_true(members.size() >= 2, "氏族有至少两名成年成员")
	if members.size() < 2:
		return
	var leader: Agent = members[0]
	var helper: Agent = members[1]
	# 工坊：建造并完工后采集加成生效
	var site := fs.find_site(leader, clan_id)
	assert_true(site != Vector2i(-1, -1), "找到设施选址")
	var workshop := fs.start_project(clan_id, Facility.TYPE_WORKSHOP, site, 0)
	assert_true(workshop != null, "工坊立项成功")
	_force_complete(workshop)
	assert_true(fs.gather_speed_multiplier(leader) > 1.0, "工坊建成后氏族成员获得采集加成")
	var outsider_bonus := 1.0
	for agent_v in sim.agents:
		var a: Agent = agent_v
		if a.alive and a.clan_id >= 0 and not society.agent_clan_ids(a).has(clan_id):
			outsider_bonus = fs.gather_speed_multiplier(a)
			break
	assert_almost_eq(outsider_bonus, 1.0, 0.0001, "其他氏族不享受工坊加成")
	# 公共场所：窗口结束时到场成员相互增加熟悉度
	var plaza_site := fs.find_site(leader, clan_id)
	assert_true(plaza_site != Vector2i(-1, -1), "找到公共场所选址")
	var plaza := fs.start_project(clan_id, Facility.TYPE_PLAZA, plaza_site, 0)
	assert_true(plaza != null, "公共场所立项成功")
	_force_complete(plaza)
	leader.x = plaza.x
	leader.y = plaza.y
	helper.x = plaza.x
	helper.y = plaza.y
	var fam_before := rel.familiarity(leader.id, helper.id)
	var interval := fs.gathering_interval()
	var duration := fs.gathering_duration()
	var settle_tick := duration - 1
	fs.update_use(settle_tick)
	assert_true(plaza.gatherings_held >= 1, "公共场所举办公开活动")
	assert_true(rel.familiarity(leader.id, helper.id) > fam_before, "集体活动增加参与者熟悉度")
	assert_true(sim.history.events_of_type("plaza_gathering").size() >= 1, "记录公共场所集会历史")
	assert_true(float(sim.stats.get("gatherings_held", 0.0)) >= 1.0, "记录集会统计")
	# 祭祀场所：图腾仪式
	var ritual_site := fs.find_site(leader, clan_id)
	assert_true(ritual_site != Vector2i(-1, -1), "找到祭祀场所选址")
	var ritual := fs.start_project(clan_id, Facility.TYPE_RITUAL_SITE, ritual_site, 0)
	assert_true(ritual != null, "祭祀场所立项成功")
	_force_complete(ritual)
	leader.x = ritual.x
	leader.y = ritual.y
	helper.x = ritual.x
	helper.y = ritual.y
	fs.update_use(interval + settle_tick)
	assert_true(ritual.gatherings_held >= 1, "祭祀场所举行图腾仪式")
	assert_true(sim.history.events_of_type("ritual_held").size() >= 1, "记录图腾仪式历史")
	assert_true(float(sim.stats.get("rituals_held", 0.0)) >= 1.0, "记录仪式统计")
	_check_conservation(sim)


func test_facility_save_load_and_v11_migration() -> void:
	GameManager.new_game("abundant", 20261226, "fast")
	var sim: WorldSimulator = GameManager.simulator
	var fs: FacilitySystem = sim.facility_system()
	for i in range(1800):
		GameManager.step(1, false)
		if fs.completed_count() >= 1:
			break
	assert_true(fs.completed_count() >= 1, "保存前已有设施")
	assert_true(GameManager.save_game_to_slot(0).get("ok", false), "保存含设施世界")
	var snapshot: Dictionary = sim.to_dict()
	GameManager.abandon_game()
	var loaded: Dictionary = GameManager.load_game_from_slot(0)
	assert_true(loaded.get("ok", false), "读取含设施世界")
	assert_true(GameManager.simulator.to_dict() == snapshot, "设施与地图索引随存档完整恢复")
	GameManager.save_game_to_slot(0)
	var path := SaveManager.slot_path(0)
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	assert_true(data is Dictionary, "存档可解析")
	var envelope: Dictionary = data
	envelope["save_version"] = 11
	var world: Dictionary = envelope["state"]["world"]
	world.erase("facilities")
	(world["map"] as Dictionary).erase("owner_facility")
	for key in ["facilities_built", "gatherings_held", "rituals_held", "facility_wood"]:
		(world["stats"] as Dictionary).erase(key)
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(JSON.stringify(envelope))
	file.close()
	var loaded_old: Dictionary = SaveManager.load_game(0)
	assert_true(loaded_old.get("ok", false), "v11 存档可升级读取：%s" % str(loaded_old.get("error", "")))
	assert_eq(int(loaded_old.get("migrated_from", -1)), 11, "记录迁移来源版本 v11")
	var result: Dictionary = GameManager.load_game_from_slot(0)
	assert_true(result.get("ok", false), "v11 存档可进入模拟")
	assert_eq(GameManager.simulator.facility_system().facilities.size(), 0, "v11 迁移后无历史设施")
	assert_true(GameManager.step(10).get("ok", false), "v11 迁移后的世界可继续演化")
