extends TestCase
## 存档系统测试：保存/读取一致性、世界快照续跑、版本号、迁移、损坏存档处理。

const TEST_ROOT := "user://test_saves"


func before_each() -> void:
	GameManager.abandon_game()
	_clean_test_root()
	SaveManager.set_save_root(TEST_ROOT)


func after_each() -> void:
	GameManager.abandon_game()
	_clean_test_root()
	SaveManager.reset_save_root()


func _clean_test_root() -> void:
	if DirAccess.dir_exists_absolute(TEST_ROOT):
		var dir := DirAccess.open(TEST_ROOT)
		if dir != null:
			for file_name in dir.get_files():
				dir.remove(file_name)


func test_save_and_load_round_trip() -> void:
	var created: Dictionary = GameManager.new_game("arid", 20261226)
	assert_true(created.get("ok", false), "新游戏应创建成功")
	var ticks_per_year: int = GameManager.simulator.ticks_per_year()
	GameManager.step(ticks_per_year)
	GameManager.step(ticks_per_year)
	# 消耗随机数，验证读档后随机流也能恢复
	GameManager.rng.get_stream("population").randi()

	var save_result: Dictionary = GameManager.save_game_to_slot(1)
	assert_true(save_result.get("ok", false), "保存应成功：%s" % str(save_result.get("error", "")))
	assert_true(FileAccess.file_exists(SaveManager.slot_path(1)), "存档文件应存在")
	# 保存时会把最新的随机流与世界快照同步进 GameState，因此快照在保存之后获取
	var snapshot: Dictionary = GameManager.state.to_dict()
	var world_snapshot: Dictionary = GameManager.simulator.to_dict()

	# 改变内存状态后再读取，确认确实是从文件恢复
	GameManager.step(ticks_per_year)
	assert_eq(GameManager.state.year, 3, "读取前内存状态已变化")
	var load_result: Dictionary = GameManager.load_game_from_slot(1)
	assert_true(load_result.get("ok", false), "读取应成功：%s" % str(load_result.get("error", "")))
	assert_true(GameManager.state.to_dict() == snapshot, "读取后状态应与保存时完全一致")
	assert_eq(GameManager.state.year, 2, "年份恢复为第 2 年")
	assert_true(GameManager.simulator.to_dict() == world_snapshot, "读取后世界状态应与保存时完全一致")


func test_rng_continues_identically_after_load() -> void:
	GameManager.new_game("island", 424242)
	var before: Array = []
	for i in range(5):
		before.append(GameManager.rng.get_stream("events").randi())
	assert_true(GameManager.save_game_to_slot(0).get("ok", false), "保存应成功")
	var expected_after: Array = []
	for i in range(5):
		expected_after.append(GameManager.rng.get_stream("events").randi())

	GameManager.load_game_from_slot(0)
	var actual_after: Array = []
	for i in range(5):
		actual_after.append(GameManager.rng.get_stream("events").randi())
	assert_eq(actual_after, expected_after, "读档后随机流应从保存点继续")


func test_world_evolution_continues_identically_after_load() -> void:
	GameManager.new_game("abundant", 8888)
	GameManager.step(25)
	assert_true(GameManager.save_game_to_slot(2).get("ok", false), "保存应成功")
	GameManager.step(12)
	var expected: Dictionary = GameManager.simulator.to_dict()
	GameManager.load_game_from_slot(2)
	assert_eq(GameManager.state.tick, 25, "读档恢复 tick 25")
	GameManager.step(12)
	var actual: Dictionary = GameManager.simulator.to_dict()
	assert_true(actual == expected, "读档后继续演化 12 tick 应与未中断时完全一致")


func test_save_file_contains_version_and_metadata() -> void:
	GameManager.new_game("abundant", 8888)
	var ticks_per_year: int = GameManager.simulator.ticks_per_year()
	GameManager.step(ticks_per_year)
	assert_true(GameManager.save_game_to_slot(2).get("ok", false), "保存应成功")
	var text := FileAccess.get_file_as_string(SaveManager.slot_path(2))
	var data: Variant = JSON.parse_string(text)
	assert_true(data is Dictionary, "存档文件应为合法 JSON 对象")
	assert_eq(str(data.get("format", "")), SaveManager.SAVE_FORMAT, "存档格式标识")
	assert_eq(int(data.get("save_version", 0)), SaveManager.CURRENT_SAVE_VERSION, "存档包含当前版本号")
	assert_true(data.has("saved_at") and data.has("state"), "存档包含时间与状态")
	assert_true((data["state"] as Dictionary).has("world"), "存档包含世界快照")

	var info: Dictionary = SaveManager.get_slot_info(2)
	assert_true(info["exists"] and info["valid"], "存档位信息有效")
	assert_eq(int(info["year"]), 1, "存档位年份")
	assert_eq(int(info["seed_value"]), 8888, "存档位种子")
	assert_eq(str(info["environment_id"]), "abundant", "存档位环境")
	var slots: Array = SaveManager.list_slots()
	assert_eq(slots.size(), 3, "存档位数量来自配置")
	assert_false(slots[0]["exists"], "未使用的存档位为空")


func test_load_missing_slot_fails_gracefully() -> void:
	var result: Dictionary = SaveManager.load_game(0)
	assert_false(result.get("ok", true), "空存档位读取应失败")
	assert_true(str(result.get("error", "")) != "", "应返回错误说明")
	assert_false(SaveManager.get_slot_info(0)["exists"], "空存档位 exists=false")
	assert_false(SaveManager.load_game(-1).get("ok", true), "负存档位应被拒绝")
	assert_false(SaveManager.load_game(99).get("ok", true), "越界存档位应被拒绝")


func test_corrupt_save_is_rejected() -> void:
	var file := FileAccess.open(SaveManager.slot_path(0), FileAccess.WRITE)
	file.store_string("{ 这不是有效的 JSON")
	file.close()
	var result: Dictionary = SaveManager.load_game(0)
	assert_false(result.get("ok", true), "损坏存档不应被读取")
	assert_true(str(result.get("error", "")).contains("损坏"), "错误信息应说明损坏")
	var info: Dictionary = SaveManager.get_slot_info(0)
	assert_true(info["exists"] and not info["valid"], "损坏存档标记为无效")


func test_legacy_save_migrates_to_current_version() -> void:
	var legacy := {
		"format": SaveManager.SAVE_FORMAT,
		"save_version": 0,
		"saved_at": "2026-01-01T00:00:00",
		"state": {
			"game_id": "legacy_1",
			"seed": 2024,
			"environment_id": "abundant",
			"year": 10,
			"turn": 2,
			"divine_points": 8,
		},
	}
	var file := FileAccess.open(SaveManager.slot_path(1), FileAccess.WRITE)
	file.store_string(JSON.stringify(legacy))
	file.close()

	var result: Dictionary = SaveManager.load_game(1)
	assert_true(result.get("ok", false), "旧版本存档应能升级读取：%s" % str(result.get("error", "")))
	assert_eq(int(result.get("migrated_from", -1)), 0, "记录迁移来源版本")
	var state: GameState = result["state"]
	assert_eq(state.seed_value, 2024, "旧字段 seed 迁移为 seed_value")
	assert_eq(state.year, 10, "年份保留")
	assert_eq(state.turn, 2, "回合保留")
	assert_eq(state.divine_points, 8, "神恩保留")
	assert_eq(state.status, GameState.STATUS_ONGOING, "补齐默认状态")
	assert_true(state.log is Array and state.rng_streams is Dictionary, "补齐默认日志与随机流字段")
	assert_eq(state.tick, 0, "v2 字段 tick 补齐为 0")
	assert_true(state.world.is_empty(), "v2 字段 world 补齐为空")

	# 通过 GameManager 读取旧存档时，应按种子与环境重建世界并对齐日历
	var loaded: Dictionary = GameManager.load_game_from_slot(1)
	assert_true(loaded.get("ok", false), "旧存档应能进入世界模拟：%s" % str(loaded.get("error", "")))
	assert_true(GameManager.simulator != null, "旧存档读取后应有世界模拟器")
	assert_eq(GameManager.state.year, 10, "旧存档年份保持第 10 年")
	assert_eq(GameManager.simulator.year(), 10, "重建后的世界日历与旧存档一致")


func test_world_with_houses_continues_identically_after_load() -> void:
	GameManager.new_game("abundant", 20261226)
	GameManager.step(100)
	assert_true(GameManager.simulator.house_system().houses.size() > 0, "存档前世界已有房屋数据")
	assert_true(GameManager.save_game_to_slot(0).get("ok", false), "保存应成功")
	GameManager.step(30)
	var expected: Dictionary = GameManager.simulator.to_dict()
	var load_result: Dictionary = GameManager.load_game_from_slot(0)
	assert_true(load_result.get("ok", false), "读取应成功：%s" % str(load_result.get("error", "")))
	assert_eq(GameManager.state.tick, 100, "恢复 tick 100")
	assert_true(GameManager.simulator.house_system().houses.size() > 0, "读档恢复房屋数据")
	GameManager.step(30)
	assert_true(GameManager.simulator.to_dict() == expected, "读档后含房屋的演化与不中断完全一致")


func test_v2_save_migrates_to_current_version() -> void:
	GameManager.new_game("abundant", 777)
	GameManager.step(5)
	assert_true(GameManager.save_game_to_slot(0).get("ok", false), "准备存档")
	# 把存档改写为 v2 形态：去掉 houses、house_ids、房屋账目、谱系、历史与 P1-2A 新增 Agent 字段
	var path := SaveManager.slot_path(0)
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	assert_true(data is Dictionary, "存档可解析")
	var envelope: Dictionary = data
	envelope["save_version"] = 2
	var world: Dictionary = envelope["state"]["world"]
	world.erase("houses")
	world.erase("genealogy")
	world.erase("history")
	for key in world["families"].keys():
		(world["families"][key] as Dictionary).erase("house_ids")
	(world["stats"] as Dictionary).erase("house_wood")
	(world["stats"] as Dictionary).erase("total_wood_built")
	for entry in world["agents"]:
		var a: Dictionary = entry
		a.erase("sex")
		a.erase("birth_tick")
		a.erase("pregnancy_due_tick")
		a.erase("last_birth_tick")
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(JSON.stringify(envelope))
	file.close()

	var migrated: Dictionary = SaveManager.migrate_envelope(JSON.parse_string(FileAccess.get_file_as_string(path)))
	assert_true(migrated.get("ok", false), "v2 存档信封应能迁移到当前版本")
	assert_eq(int(migrated.get("from_version", -1)), 2, "记录迁移来源版本 v2")
	var result: Dictionary = GameManager.load_game_from_slot(0)
	assert_true(result.get("ok", false), "v2 存档应能读取进入模拟：%s" % str(result.get("error", "")))
	assert_true(GameManager.simulator != null, "读取后有世界模拟器")
	assert_eq(GameManager.simulator.house_system().houses.size(), 0, "旧存档房屋为空")
	for fid in GameManager.simulator.families.keys():
		assert_true((GameManager.simulator.families[fid] as Family).house_ids.is_empty(), "旧家族 house_ids 补齐为空")
	var tick_now := GameManager.state.tick
	var tps := GameManager.simulator.ticks_per_year()
	for agent_v in GameManager.simulator.agents:
		var a: Agent = agent_v
		assert_eq(a.house_id, -1, "旧 Agent.house_id 保持 -1")
		assert_true(a.sex == "female" or a.sex == "male", "旧 Agent 补齐合法性别")
		assert_eq(a.pregnancy_due_tick, -1, "旧 Agent 补齐未妊娠")
		assert_eq(a.birth_tick, tick_now - int(round(a.age * float(tps))), "旧 Agent 的 birth_tick 由年龄与存档 tick 反推")
		assert_true(GameManager.simulator.genealogy.has_node(a.id), "旧 Agent 注册为谱系节点")
	assert_eq(GameManager.simulator.genealogy.edge_count(), 0, "旧存档谱系边为空")
	assert_eq(GameManager.simulator.history.count(), 0, "旧存档历史事件为空")
	assert_true(GameManager.step(10).get("ok", false), "迁移后的世界可以继续演化")


func test_v3_save_migrates_to_v4() -> void:
	GameManager.new_game("abundant", 20261226)
	GameManager.step(30)
	assert_true(GameManager.save_game_to_slot(0).get("ok", false), "准备存档")
	var path := SaveManager.slot_path(0)
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	assert_true(data is Dictionary, "存档可解析")
	var envelope: Dictionary = data
	envelope["save_version"] = 3
	var world: Dictionary = envelope["state"]["world"]
	world.erase("genealogy")
	world.erase("history")
	for entry in world["agents"]:
		var a: Dictionary = entry
		a.erase("sex")
		a.erase("birth_tick")
		a.erase("pregnancy_due_tick")
		a.erase("last_birth_tick")
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(JSON.stringify(envelope))
	file.close()

	var loaded: Dictionary = SaveManager.load_game(0)
	assert_true(loaded.get("ok", false), "v3 存档应能升级读取：%s" % str(loaded.get("error", "")))
	assert_eq(int(loaded.get("migrated_from", -1)), 3, "记录迁移来源版本 v3")
	var result: Dictionary = GameManager.load_game_from_slot(0)
	assert_true(result.get("ok", false), "v3 存档应能进入模拟：%s" % str(result.get("error", "")))
	var sim: WorldSimulator = GameManager.simulator
	var tps := sim.ticks_per_year()
	var tick_now := GameManager.state.tick
	assert_true(sim.genealogy.has_node(sim.agents[0].id), "v3 迁移后居民注册为谱系节点")
	assert_eq(sim.genealogy.edge_count(), 0, "v3 迁移后谱系边为空")
	assert_eq(sim.history.count(), 0, "v3 迁移后历史事件为空")
	for agent_v in sim.agents:
		var a: Agent = agent_v
		assert_true(a.sex == "female" or a.sex == "male", "v3 迁移补齐性别")
		assert_true(a.birth_tick <= tick_now, "v3 迁移的 birth_tick 不晚于当前 tick")
		assert_almost_eq(float(tick_now - a.birth_tick) / float(tps), a.age, 0.06, "v3 迁移后年龄与 birth_tick 一致")
	assert_true(GameManager.step(10).get("ok", false), "v3 迁移后的世界可以继续演化")


func test_world_with_relationships_continues_identically_after_load() -> void:
	GameManager.new_game("abundant", 20261226)
	GameManager.step(150)
	var rel_before: Dictionary = GameManager.simulator.relationship_system().to_dict()
	assert_true(GameManager.simulator.relationship_system().record_count() > 0, "存档前已有接触记录")
	assert_true(GameManager.save_game_to_slot(0).get("ok", false), "保存应成功")
	GameManager.step(40)
	var expected: Dictionary = GameManager.simulator.to_dict()
	var load_result: Dictionary = GameManager.load_game_from_slot(0)
	assert_true(load_result.get("ok", false), "读取应成功：%s" % str(load_result.get("error", "")))
	assert_eq(GameManager.state.tick, 150, "恢复 tick 150")
	assert_true(GameManager.simulator.relationship_system().to_dict() == rel_before, "读档恢复接触与熟悉度记录")
	GameManager.step(40)
	assert_true(GameManager.simulator.to_dict() == expected, "读档后含接触与伴侣的演化与不中断完全一致")


func test_v4_save_migrates_to_v5() -> void:
	GameManager.new_game("abundant", 20261226)
	GameManager.step(20)
	assert_true(GameManager.save_game_to_slot(0).get("ok", false), "准备存档")
	var path := SaveManager.slot_path(0)
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	assert_true(data is Dictionary, "存档可解析")
	var envelope: Dictionary = data
	envelope["save_version"] = 4
	var world: Dictionary = envelope["state"]["world"]
	world.erase("relationships")
	(world["stats"] as Dictionary).erase("partnerships_formed")
	(world["stats"] as Dictionary).erase("partnerships_ended")
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(JSON.stringify(envelope))
	file.close()
	var loaded: Dictionary = SaveManager.load_game(0)
	assert_true(loaded.get("ok", false), "v4 存档应能升级读取：%s" % str(loaded.get("error", "")))
	assert_eq(int(loaded.get("migrated_from", -1)), 4, "记录迁移来源版本 v4")
	var result: Dictionary = GameManager.load_game_from_slot(0)
	assert_true(result.get("ok", false), "v4 存档应能进入模拟：%s" % str(result.get("error", "")))
	assert_eq(GameManager.simulator.relationship_system().record_count(), 0, "v4 迁移后接触记录为空")
	assert_almost_eq(float(GameManager.simulator.stats.get("partnerships_formed", -1.0)), 0.0, 0.0001, "v4 迁移后伴侣统计补齐为 0")
	assert_true(GameManager.step(10).get("ok", false), "v4 迁移后的世界可以继续演化")


func test_v5_save_migrates_to_v6() -> void:
	GameManager.new_game("abundant", 20261226)
	GameManager.step(12)
	assert_true(GameManager.save_game_to_slot(0).get("ok", false), "准备存档")
	var path := SaveManager.slot_path(0)
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	assert_true(data is Dictionary, "存档可解析")
	var envelope: Dictionary = data
	envelope["save_version"] = 5
	var world: Dictionary = envelope["state"]["world"]
	world.erase("society")
	for entry in world["agents"]:
		(entry as Dictionary).erase("clan_id")
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(JSON.stringify(envelope))
	file.close()
	var loaded: Dictionary = SaveManager.load_game(0)
	assert_true(loaded.get("ok", false), "v5 存档应能升级读取：%s" % str(loaded.get("error", "")))
	assert_eq(int(loaded.get("migrated_from", -1)), 5, "记录迁移来源版本 v5")
	var result: Dictionary = GameManager.load_game_from_slot(0)
	assert_true(result.get("ok", false), "v5 存档应能进入模拟：%s" % str(result.get("error", "")))
	var society := GameManager.simulator.society_system()
	assert_eq(society.clans.size(), 4, "v5 迁移后按配置初始化 4 个氏族")
	assert_eq(society.tribes.size(), 2, "v5 迁移后初始化 2 个部落")
	for agent_v in GameManager.simulator.agents:
		var a: Agent = agent_v
		assert_true(a.clan_id >= 0 and society.clans.has(a.clan_id), "v5 迁移后居民归入对应氏族")
		assert_true((society.clans[a.clan_id] as Clan).member_ids.has(a.id), "氏族成员名单与居民氏族一致")
	assert_true(GameManager.step(10).get("ok", false), "v5 迁移后的世界可以继续演化")


func test_v6_save_migrates_to_v7() -> void:
	GameManager.new_game("abundant", 20261226)
	GameManager.step(10)
	assert_true(GameManager.save_game_to_slot(0).get("ok", false), "准备存档")
	var path := SaveManager.slot_path(0)
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	assert_true(data is Dictionary, "存档可解析")
	var envelope: Dictionary = data
	envelope["save_version"] = 6
	var world: Dictionary = envelope["state"]["world"]
	world.erase("reproduction")
	for entry in world["agents"]:
		var a: Dictionary = entry
		a.erase("gamete_capable")
		a.erase("gestation_capable")
	for key in ["conceptions", "births", "pregnancy_losses", "deaths", "newborn_food_consumed"]:
		(world["stats"] as Dictionary).erase(key)
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(JSON.stringify(envelope))
	file.close()
	var loaded: Dictionary = SaveManager.load_game(0)
	assert_true(loaded.get("ok", false), "v6 存档应能升级读取：%s" % str(loaded.get("error", "")))
	assert_eq(int(loaded.get("migrated_from", -1)), 6, "记录迁移来源版本 v6")
	var result: Dictionary = GameManager.load_game_from_slot(0)
	assert_true(result.get("ok", false), "v6 存档应能进入模拟：%s" % str(result.get("error", "")))
	var sim: WorldSimulator = GameManager.simulator
	assert_eq(sim.reproduction_system().pregnancy_count(), 0, "v6 迁移后无历史妊娠记录（不重复创建出生事件）")
	assert_eq(sim.active_pregnancy_count(), 0, "v6 迁移后无进行中妊娠")
	var rep_cfg := DataManager.get_sim_section("reproduction")
	var gamete_sexes: Array = rep_cfg.get("gamete_capable_sexes", [])
	var gestation_sexes: Array = rep_cfg.get("gestation_capable_sexes", [])
	for agent_v in sim.agents:
		var a: Agent = agent_v
		assert_eq(a.gamete_capable, gamete_sexes.has(a.sex), "v6 迁移后配子能力按配置补齐")
		assert_eq(a.gestation_capable, gestation_sexes.has(a.sex), "v6 迁移后妊娠能力按配置补齐")
	assert_eq(int(float(sim.stats.get("births", -1.0))), 0, "v6 迁移后出生统计为 0")
	assert_true(GameManager.step(10).get("ok", false), "v6 迁移后的世界可以继续演化")


func test_newer_save_version_is_rejected() -> void:
	var future := {
		"format": SaveManager.SAVE_FORMAT,
		"save_version": SaveManager.CURRENT_SAVE_VERSION + 1,
		"state": {"game_id": "future"},
	}
	var migrated: Dictionary = SaveManager.migrate_envelope(future)
	assert_false(migrated.get("ok", true), "高于当前版本的存档应被拒绝")
	assert_true(str(migrated.get("error", "")).contains("高于"), "错误信息说明版本过高")


func test_foreign_file_is_rejected() -> void:
	var migrated: Dictionary = SaveManager.migrate_envelope({"format": "other_game", "save_version": 1, "state": {}})
	assert_false(migrated.get("ok", true), "非本游戏存档应被拒绝")
	var missing: Dictionary = SaveManager.migrate_envelope({"format": SaveManager.SAVE_FORMAT})
	assert_false(missing.get("ok", true), "缺少版本号或状态的存档应被拒绝")


func test_delete_slot() -> void:
	GameManager.new_game("island", 1)
	GameManager.save_game_to_slot(0)
	assert_true(SaveManager.get_slot_info(0)["exists"], "删除前存档存在")
	assert_true(SaveManager.delete_slot(0).get("ok", false), "删除存档应成功")
	assert_false(SaveManager.get_slot_info(0)["exists"], "删除后存档不存在")
	assert_true(SaveManager.delete_slot(0).get("ok", false), "重复删除空存档位不报错")
