extends TestCase
## P1-2B1.1（制度与组织）测试：社会组织对象（Clan/Tribe/Totem/Settlement/Household/Family）、
## KinshipInstitution 配置与行为接入、WorldHistory 来源、WorldCommand 玩家干预、存档迁移与确定性。


func _new_rng(seed_value: int) -> RngService:
	var rng := RngManager.create_service(seed_value)
	for stream_name in DataManager.get_stream_names():
		rng.get_stream(str(stream_name))
	return rng


func _new_sim(seed_value: int, env_id: String) -> WorldSimulator:
	return WorldSimulator.create_new(seed_value, env_id, _new_rng(seed_value))


func _make_agent(id: int, x: int, y: int, age: float = 25.0) -> Agent:
	var a := Agent.new()
	a.id = id
	a.x = x
	a.y = y
	a.age = age
	a.alive = true
	a.sex = "female" if id % 2 == 0 else "male"
	a.birth_tick = -int(round(age * 20.0))
	return a


func _make_society(inst_for_clan1: String = "default", extra_inst: Dictionary = {}) -> SocietySystem:
	var inst_cfg: Dictionary = DataManager.get_institutions_config()
	for k in extra_inst.keys():
		inst_cfg[k] = extra_inst[k]
	var society := SocietySystem.new()
	society.setup(inst_cfg, {
		"default_institution_id": "default",
		"initial_tribes": [],
		"initial_clans": [
			{"id": 1, "name": "甲氏族", "family_id": -1, "tribe_id": -1, "institution_id": inst_for_clan1, "totem_id": -1},
			{"id": 2, "name": "乙氏族", "family_id": -1, "tribe_id": -1, "institution_id": "default", "totem_id": -1},
			{"id": 3, "name": "丙氏族", "family_id": -1, "tribe_id": -1, "institution_id": "default", "totem_id": -1},
		],
	}, [])
	society.initialize_world({}, [])
	return society


func _make_rig(agents: Array, society: SocietySystem) -> Dictionary:
	var g := Genealogy.new()
	for agent_v in agents:
		var a: Agent = agent_v
		g.register_node(a.id, a.alive)
	var cfg: Dictionary = DataManager.get_sim_section("kinship")
	var stats := {
		"partnerships_formed": 0.0, "partnerships_ended": 0.0, "spatial_contacts": 0.0,
		"effective_interactions": 0.0, "familiarity_gained": 0.0, "familiarity_decayed": 0.0,
		"partnership_candidates": 0.0,
	}
	var rel := RelationshipSystem.new()
	rel.setup(agents, cfg, stats)
	var hist := WorldHistory.new()
	hist.configure(20)
	var kin := KinshipSystem.new()
	kin.setup(agents, {}, g, rel, hist, stats, cfg, 1, society)
	return {"agents": agents, "genealogy": g, "rel": rel, "history": hist, "stats": stats, "kinship": kin, "society": society}


func _interact(rig: Dictionary, count: int) -> void:
	var rel: RelationshipSystem = rig["rel"]
	for a_v in rig["agents"]:
		(a_v as Agent).state = Agent.STATE_GATHERING
	var tick := 2
	for i in range(count):
		rel.update_interactions(tick)
		tick += rel.interaction_interval_ticks()


func test_social_organization_objects_and_independence() -> void:
	var sim := _new_sim(20261226, "abundant")
	var society := sim.society_system()
	assert_eq(society.clans.size(), 4, "初始化 4 个氏族")
	assert_eq(society.tribes.size(), 2, "初始化 2 个部落")
	assert_eq(society.totems.size(), 2, "初始化 2 个图腾")
	var clan1: Clan = society.clans[1]
	assert_eq(clan1.name, "赤鹿氏族", "氏族名称来自配置")
	assert_eq(clan1.tribe_id, 1, "氏族所属部落")
	assert_eq(clan1.institution_id, "group_marriage", "氏族初始制度为群婚制")
	assert_eq(clan1.totem_id, 1, "氏族图腾")
	var clan3: Clan = society.clans[3]
	assert_eq(clan3.totem_id, -1, "氏族可以没有图腾")
	assert_eq(clan3.tribe_id, 2, "第三个氏族属于山麓部落")
	for agent_v in sim.agents:
		var a: Agent = agent_v
		assert_true(a.clan_id >= 0 and society.clans.has(a.clan_id), "居民拥有氏族归属")
		assert_true((society.clans[a.clan_id] as Clan).member_ids.has(a.id), "氏族成员名单与居民氏族一致")
		assert_true(a.family_id >= 0, "家族归属仍独立保留")
	assert_eq(society.clans_of_tribe(1).size(), 2, "河谷部落包含两个氏族")
	assert_eq(society.clans_of_tribe(2).size(), 2, "山麓部落包含两个氏族")
	assert_eq(society.clans_of_totem(1).size(), 1, "图腾关联查询")
	assert_true(society.tribes[1].color != Color("808080"), "部落拥有用于谱系图着色的颜色")
	var tribe_members := society.tribe_member_ids(1)
	assert_true(tribe_members.size() > 0, "部落成员由氏族成员派生")
	# 修改氏族归属不影响家族归属；新旧氏族成员名单同步
	var subject: Agent = sim.agents[0]
	var old_family := subject.family_id
	var old_clan := subject.clan_id
	var target_clan := 1 if old_clan != 1 else 2
	var res: Dictionary = sim.execute_command({"action": "set_agent_clan", "agent_id": subject.id, "clan_id": target_clan})
	assert_true(res.get("ok", false), "通过统一指令修改氏族归属")
	assert_eq(subject.clan_id, target_clan, "居民氏族已更新")
	assert_eq(subject.family_id, old_family, "修改氏族不改变家族归属")
	assert_false((society.clans[old_clan] as Clan).member_ids.has(subject.id), "旧氏族成员名单移除")
	assert_true((society.clans[target_clan] as Clan).member_ids.has(subject.id), "新氏族成员名单加入")
	# 聚落与氏族/家户独立：用真实房屋的居住者派生聚落氏族构成
	var completed: Array = []
	var h1: House = null
	var h2: House = null
	for i in range(600):
		sim.step()
		completed.clear()
		for house_v in sim.house_system().houses.values():
			var h: House = house_v
			if h.is_complete():
				completed.append(h)
		# 选两栋居住者不少于 2 人且产权家族不同的房屋，确保家户与氏族/聚落关系可观察
		completed.sort_custom(func(x: House, y: House) -> bool: return x.id < y.id)
		h1 = null
		h2 = null
		for i2 in range(completed.size()):
			var cand_a: House = completed[i2]
			if cand_a.resident_ids.size() < 2:
				continue
			for j in range(i2 + 1, completed.size()):
				var cand_b: House = completed[j]
				if cand_b.resident_ids.size() >= 2 and cand_b.owner_family_id != cand_a.owner_family_id:
					h1 = cand_a
					h2 = cand_b
					break
			if h1 != null:
				break
		if h1 != null and h2 != null:
			break
	assert_true(completed.size() >= 2, "丰饶之地应建成至少两栋房屋")
	assert_true(h1 != null and h2 != null, "找到两栋不同家族且各有至少两名居住者的房屋")
	if h1 == null or h2 == null:
		return
	var s1_res: Dictionary = sim.execute_command({"action": "create_settlement", "name": "河谷聚落", "x": 10, "y": 10})
	var s2_res: Dictionary = sim.execute_command({"action": "create_settlement", "name": "山麓聚落", "x": 50, "y": 50})
	assert_true(s1_res.get("ok", false) and s2_res.get("ok", false), "创建聚落指令成功")
	var s1_id := int((s1_res.get("result", {}) as Dictionary).get("settlement_id", -1))
	var s2_id := int((s2_res.get("result", {}) as Dictionary).get("settlement_id", -1))
	assert_true(sim.execute_command({"action": "assign_house_to_settlement", "house_id": h1.id, "settlement_id": s1_id}).get("ok", false), "房屋划入聚落 1")
	assert_true(sim.execute_command({"action": "assign_house_to_settlement", "house_id": h2.id, "settlement_id": s2_id}).get("ok", false), "房屋划入聚落 2")
	# 让 h2 的一名居住者改属 h1 居住者的氏族：同一聚落出现多个氏族、同一氏族跨两个聚落
	# 选取未被前面氏族测试改动过的 h1 居住者，避免其被改过的氏族干扰对照
	var r1: Agent = null
	for rid in h1.resident_ids:
		var cand := sim.find_agent(int(rid))
		if cand != null and cand.alive and cand.id != subject.id:
			r1 = cand
			break
	assert_true(r1 != null, "h1 有实际居住者")
	if r1 == null:
		return
	var h1_clan := r1.clan_id
	# 从 h2 中挑一名未被前面氏族测试改动、且原属不同氏族的居住者
	var r2: Agent = null
	for rid in h2.resident_ids:
		var cand := sim.find_agent(int(rid))
		if cand != null and cand.alive and cand.id != subject.id and cand.clan_id != h1_clan:
			r2 = cand
			break
	assert_true(r2 != null, "h2 中存在原属不同氏族的居住者")
	if r2 == null:
		return
	var r2_family_before := r2.family_id
	var r2_old_clan := r2.clan_id
	assert_true(h1_clan != r2_old_clan, "两栋不同家族房屋的居住者原属不同氏族")
	assert_true(sim.execute_command({"action": "set_agent_clan", "agent_id": r2.id, "clan_id": h1_clan}).get("ok", false), "调整 h2 居住者的氏族")
	assert_eq(r2.family_id, r2_family_before, "修改氏族归属不改变家族归属")
	var clans_s1: Array[int] = society.clans_in_settlement(s1_id, sim.agents, sim.house_system())
	var clans_s2: Array[int] = society.clans_in_settlement(s2_id, sim.agents, sim.house_system())
	assert_true(clans_s1.has(h1_clan), "聚落 1 包含 h1 居住者氏族")
	assert_true(clans_s2.has(h1_clan), "聚落 2 包含同一氏族（氏族跨多个聚落）")
	assert_true(clans_s2.has(r2_old_clan), "聚落 2 同时保留原有氏族")
	assert_true(clans_s2.size() >= 2, "聚落 2 同时包含多个氏族")
	var settlements_of := society.settlements_of_clan(h1_clan, sim.agents, sim.house_system())
	assert_eq(settlements_of.size(), 2, "同一氏族成员分布在两个聚落")
	# 家户（房屋居住者）与氏族独立：h2 同一家户的居住者分属两个氏族，而氏族成员又分布在两个家户/聚落
	var household_clans: Dictionary = {}
	for rid in h2.resident_ids:
		var ra := sim.find_agent(int(rid))
		if ra != null and ra.clan_id >= 0:
			household_clans[ra.clan_id] = true
	assert_true(household_clans.size() >= 2, "同一家户（房屋居住者）可包含不同氏族成员")
	assert_true(h1.resident_ids.size() >= 2 and h2.resident_ids.size() >= 2, "家户由实际居住者组成，与氏族、家族、聚落分别记录")
	assert_true(society.clans_of_tribe(1).size() == 2 and (society.clans[1] as Clan).tribe_id == 1, "氏族归属部落，与家户和家族无直接对应")


func test_institution_rules_and_marriage_exclusion() -> void:
	# 1) 外婚制：同氏族禁止，改属不同氏族后允许
	var society := _make_society("clan_exogamy_polygamy")
	var a := _make_agent(1, 10, 10)
	var b := _make_agent(2, 10, 10)
	a.clan_id = 1
	b.clan_id = 1
	var rig := _make_rig([a, b], society)
	_interact(rig, 3)
	assert_almost_eq((rig["rel"] as RelationshipSystem).familiarity(1, 2), 3.0, 0.0001, "三次有效互动达到阈值")
	(rig["kinship"] as KinshipSystem).update_partnerships(10)
	var g: Genealogy = rig["genealogy"]
	assert_eq(g.edge_count(), 0, "氏族外婚制度下同氏族不形成伴侣关系")
	assert_eq((society.clans[1] as Clan).descent_rule, "patrilineal", "氏族继嗣规则来自其制度")
	assert_true(society.set_agent_clan(b, 2), "把 2 改属另一氏族")
	(rig["kinship"] as KinshipSystem).update_partnerships(20)
	assert_eq(g.active_partnerships(1), [2], "不同氏族在近期互动有效时形成伴侣关系")
	assert_eq((society.clans[1] as Clan).institution_id, "clan_exogamy_polygamy", "制度与关系事实分开记录")
	# 制度切换不覆盖已有关系事实，但改变继嗣标注与后续限制
	assert_true(society.set_clan_institution(1, "default"), "切换氏族制度")
	assert_eq((society.clans[1] as Clan).descent_rule, "bilateral", "切换制度后继嗣标注更新")
	assert_eq(g.active_partnerships(1), [2], "切换制度不删除已有伴侣关系")
	# 2) 多伴侣制度：上限由制度提供，且同一检查周期每人最多一段新关系
	var inst_cfg: Dictionary = DataManager.get_institutions_config()
	var poly: Dictionary = (inst_cfg.get("default", {}) as Dictionary).duplicate(true)
	poly["name"] = "测试多偶制"
	poly["partnership_system"] = "polygamy"
	poly["max_active_partnerships"] = 2
	poly["descent_rule"] = "matrilineal"
	var society2 := _make_society("test_poly", {"test_poly": poly})
	var x1 := _make_agent(1, 15, 15)
	var x2 := _make_agent(2, 15, 15)
	var x3 := _make_agent(3, 15, 15)
	for ag in [x1, x2, x3]:
		(ag as Agent).clan_id = 1
	var rig2 := _make_rig([x1, x2, x3], society2)
	_interact(rig2, 3)
	var kin2: KinshipSystem = rig2["kinship"]
	var g2: Genealogy = rig2["genealogy"]
	assert_eq(society2.max_partnerships_for_agent(x1), 2, "多偶制氏族的活跃伴侣上限为 2")
	kin2.update_partnerships(10)
	assert_eq(g2.edge_count(), 1, "同一检查周期只形成一段新关系")
	kin2.update_partnerships(20)
	assert_eq(g2.edge_count(), 2, "后续周期形成第二段关系")
	var max_active := 0
	for ag in [x1, x2, x3]:
		max_active = maxi(max_active, g2.active_partnerships((ag as Agent).id).size())
	assert_eq(max_active, 2, "数据结构与模拟允许一人两段活跃伴侣关系")
	# 切回单偶制：已有关系保留，但上限变为 1，不再新增
	assert_true(society2.set_clan_institution(1, "default"), "切回默认单偶制度")
	assert_eq(society2.max_partnerships_for_agent(x1), 1, "制度切换后上限变为 1")
	kin2.update_partnerships(30)
	assert_eq(g2.edge_count(), 2, "已有关系保留且不再新增")
	# 3) 制度配置校验
	var bad: Dictionary = {"name": "坏制度", "partnership_system": "invalid", "descent_rule": "bilateral", "residence_rule": "neolocal", "marriage_rule": "bilateral_open", "social_parent_rule": "biological_only", "care_rule": "parental", "inheritance_rule": "children", "max_active_partnerships": 1}
	assert_true(KinshipInstitution.validate_def("bad", bad) != "", "非法制度维度被校验拒绝")
	assert_eq(KinshipInstitution.validate_def("default", inst_cfg["default"]), "", "默认制度配置合法")
	# 4) 制度只影响许可，不改变谱系事实：外婚/内婚判断不影响已有亲子边
	var parent_test := _make_agent(7, 40, 40)
	var child_test := _make_agent(8, 40, 40)
	var society3 := _make_society("clan_exogamy_polygamy")
	var g3 := Genealogy.new()
	g3.register_node(7, true)
	g3.register_node(8, true)
	parent_test.clan_id = 1
	child_test.clan_id = 1
	assert_true(g3.add_parent_edge(7, 8, true, 0) > 0, "亲子边写入不受婚配制度限制")
	assert_eq(g3.biological_parents(8), [7], "亲子事实独立于制度")


func test_totem_and_society_serialization() -> void:
	var sim := _new_sim(20261226, "abundant")
	var society := sim.society_system()
	var totem1: Totem = society.totems[1]
	assert_eq(totem1.name, "鹿", "图腾名称")
	assert_eq(totem1.category, "animal", "图腾类别")
	assert_true(totem1.symbolic_meaning != "", "图腾象征含义")
	assert_true(totem1.taboos.has("不可猎鹿"), "图腾禁忌")
	assert_eq(society.clans_of_totem(1).size(), 1, "图腾与氏族关联查询")
	assert_true(society.assign_totem(3, 1), "给无图腾氏族分配图腾")
	assert_eq(society.clans_of_totem(1).size(), 2, "图腾关联更新")
	assert_false(society.assign_totem(3, 999), "不存在的图腾拒绝")
	assert_true(society.assign_totem(3, -1), "可移除氏族图腾")
	assert_eq((society.clans[3] as Clan).totem_id, -1, "氏族再次没有图腾")
	# 图腾序列化
	var totem_parsed: Variant = JSON.parse_string(JSON.stringify(totem1.to_dict()))
	var restored_totem := Totem.from_dict(totem_parsed)
	assert_true(restored_totem.to_dict() == totem1.to_dict(), "图腾 JSON 往返一致")
	# 组织整体序列化
	var parsed: Variant = JSON.parse_string(JSON.stringify(society.to_dict()))
	var restored := SocietySystem.new()
	restored.load_from_dict(parsed)
	assert_true(restored.to_dict() == society.to_dict(), "社会组织 JSON 往返逐字段一致")
	assert_eq(restored.clans.size(), 4, "还原后氏族数量")
	assert_eq(restored.tribes.size(), 2, "还原后部落数量")
	assert_eq(restored.totems.size(), 2, "还原后图腾数量")
	assert_eq((restored.tribes[1] as Tribe).color, (society.tribes[1] as Tribe).color, "还原后部落颜色一致")
	assert_eq((restored.institutions["default"] as KinshipInstitution).descent_rule, "bilateral", "还原后制度一致")
	# 世界快照包含社会结构且可续跑一致
	for i in range(20):
		sim.step()
	var snapshot: Dictionary = sim.to_dict()
	var rng_states: Dictionary = sim.rng.export_states()
	var world_parsed: Variant = JSON.parse_string(JSON.stringify(snapshot))
	var rng2 := _new_rng(20261226)
	rng2.import_states(rng_states)
	var sim2 := WorldSimulator.from_dict(world_parsed, rng2)
	assert_true(sim2 != null, "含社会组织的世界快照可还原")
	if sim2 == null:
		return
	assert_true(sim2.to_dict() == sim.to_dict(), "世界快照 JSON 往返一致（含 society 与 clan_id）")
	for i in range(20):
		sim.step()
		sim2.step()
	assert_true(sim2.to_dict() == sim.to_dict(), "读档后继续演化 20 tick 与不中断一致")


func test_player_intervention_commands_and_history_sources() -> void:
	var sim := _new_sim(20261226, "abundant")
	var society := sim.society_system()
	var hist := sim.history
	# 自然事件来源
	var created_events: Array = hist.events_of_type("world_created")
	assert_eq(created_events.size(), 1, "记录创世事件")
	assert_eq(str(created_events[0]["source"]), WorldHistory.SOURCE_NATURAL, "创世事件来源为自然")
	var clan_events: Array = hist.events_of_type("clan_founded")
	assert_eq(clan_events.size(), 4, "初始四个氏族写入历史")
	for ev in clan_events:
		assert_eq(str((ev as Dictionary)["source"]), WorldHistory.SOURCE_NATURAL, "初始氏族事件来源为自然")
	assert_true(hist.events_for_clan(1).size() >= 1, "可按氏族查询历史事件")
	# 未知指令与参数错误
	assert_false(sim.execute_command({"action": "no_such_command"}).get("ok", false), "未知指令被拒绝")
	assert_false(sim.execute_command({"action": "set_agent_clan", "agent_id": 9999, "clan_id": 1}).get("ok", false), "不存在的居民被拒绝")
	assert_false(sim.execute_command({"action": "set_agent_clan", "agent_id": 1, "clan_id": 9999}).get("ok", false), "不存在的氏族被拒绝")
	# 个体干预：改氏族
	var agent0: Agent = sim.agents[0]
	var old_clan := agent0.clan_id
	var new_clan := 1 if old_clan != 1 else 2
	var r1: Dictionary = sim.execute_command({"action": "set_agent_clan", "agent_id": agent0.id, "clan_id": new_clan})
	assert_true(r1.get("ok", false), "个体干预：修改氏族成功")
	assert_eq(agent0.clan_id, new_clan, "居民氏族已修改")
	var player_events: Array = hist.events_of_source(WorldHistory.SOURCE_PLAYER)
	assert_eq(player_events.size(), 1, "记录玩家干预事件")
	var pe: Dictionary = player_events[0]
	assert_eq(str(pe["type"]), "agent_clan_changed", "玩家干预事件类型")
	assert_true(bool((pe["data"] as Dictionary).get("command", false)), "事件数据标记为指令来源")
	assert_true(hist.events_for_clan(new_clan).has(pe), "玩家干预事件可按新氏族查询")
	# 群体干预：创建氏族、修改制度、分配图腾
	var r2: Dictionary = sim.execute_command({"action": "create_clan", "name": "苍狼氏族", "tribe_id": 2, "institution_id": "clan_exogamy_polygamy", "totem_id": 1})
	assert_true(r2.get("ok", false), "群体干预：创建氏族成功")
	var new_clan_id := int((r2.get("result", {}) as Dictionary).get("clan_id", -1))
	assert_true(society.clans.has(new_clan_id), "新氏族存在")
	var created_clan: Clan = society.clans[new_clan_id]
	assert_eq(created_clan.tribe_id, 2, "新氏族归属指定部落")
	assert_eq(created_clan.descent_rule, "patrilineal", "新氏族继嗣标注来自制度")
	assert_true((society.tribes[2] as Tribe).clan_ids.has(new_clan_id), "部落氏族列表同步")
	assert_eq(hist.events_of_type("clan_created").size(), 1, "创建氏族写入历史")
	assert_eq(str(hist.events_of_type("clan_created")[0]["source"]), WorldHistory.SOURCE_PLAYER, "创建氏族事件来源为玩家干预")
	assert_true(sim.execute_command({"action": "set_clan_institution", "clan_id": new_clan_id, "institution_id": "default"}).get("ok", false), "制度干预：修改氏族制度成功")
	assert_eq(created_clan.institution_id, "default", "氏族制度已修改")
	assert_eq(created_clan.descent_rule, "bilateral", "继嗣标注随制度更新")
	assert_eq(str(hist.events_of_type("clan_institution_changed")[0]["source"]), WorldHistory.SOURCE_PLAYER, "制度干预事件来源为玩家干预")
	assert_true(sim.execute_command({"action": "assign_totem", "clan_id": 3, "totem_id": 2}).get("ok", false), "群体干预：分配图腾成功")
	assert_eq((society.clans[3] as Clan).totem_id, 2, "氏族图腾已更新")
	assert_false(sim.execute_command({"action": "assign_totem", "clan_id": 3, "totem_id": 999}).get("ok", false), "无效图腾被拒绝")
	# 群体干预：聚落、房屋划入、群体间关系
	var r3: Dictionary = sim.execute_command({"action": "create_settlement", "name": "神谕聚落", "x": 20, "y": 22})
	assert_true(r3.get("ok", false), "创建聚落成功")
	var sid := int((r3.get("result", {}) as Dictionary).get("settlement_id", -1))
	assert_false(sim.execute_command({"action": "assign_house_to_settlement", "house_id": 999, "settlement_id": sid}).get("ok", false), "不存在的房屋被拒绝")
	var r4: Dictionary = sim.execute_command({"action": "add_intergroup_relation", "type": "trade", "clan_a": 1, "clan_b": 2, "count": 2})
	assert_true(r4.get("ok", false), "建立群体贸易关系成功")
	assert_eq(society.relations_between(1, 2, "trade").size(), 1, "群体关系可查询")
	assert_eq((society.relations_between(1, 2, "trade")[0] as IntergroupRelation).count, 2, "群体关系数量记录")
	assert_false(sim.execute_command({"action": "add_intergroup_relation", "type": "invalid", "clan_a": 1, "clan_b": 2}).get("ok", false), "无效关系类型被拒绝")
	assert_false(sim.execute_command({"action": "add_intergroup_relation", "type": "trade", "clan_a": 1, "clan_b": 1}).get("ok", false), "同氏族不能建立群体关系")
	assert_eq(str(hist.events_of_type("intergroup_relation_added")[0]["source"]), WorldHistory.SOURCE_PLAYER, "群体关系事件来源为玩家干预")
	# 个体干预：强制结为/结束伴侣关系
	var pa: Agent = sim.find_agent(1)
	var pb: Agent = sim.find_agent(4)
	if pb == null or not pb.alive or pa.id == pb.id:
		pb = sim.find_agent(5)
	assert_false(sim.execute_command({"action": "form_partnership", "a": pa.id, "b": pa.id}).get("ok", false), "不能与自己结为伴侣")
	var r5: Dictionary = sim.execute_command({"action": "form_partnership", "a": pa.id, "b": pb.id})
	assert_true(r5.get("ok", false), "个体干预：结为伴侣成功")
	assert_true(sim.genealogy.active_partnerships(pa.id).has(pb.id), "伴侣边已建立")
	var formed_events: Array = hist.events_of_type("partnership_formed")
	assert_true(formed_events.size() >= 1, "伴侣形成写入历史")
	assert_eq(str(formed_events[formed_events.size() - 1]["source"]), WorldHistory.SOURCE_PLAYER, "强制伴侣事件来源为玩家干预")
	assert_true(bool((formed_events[formed_events.size() - 1]["data"] as Dictionary).get("forced", false)), "标记强制建立")
	assert_false(sim.execute_command({"action": "form_partnership", "a": pa.id, "b": pb.id}).get("ok", false), "重复强制结伴被拒绝")
	var r6: Dictionary = sim.execute_command({"action": "end_partnership", "a": pa.id, "b": pb.id, "reason": "player_command"})
	assert_true(r6.get("ok", false), "个体干预：结束伴侣关系成功")
	assert_false(sim.genealogy.active_partnerships(pa.id).has(pb.id), "活跃伴侣边已结束")
	assert_true(sim.genealogy.partnerships(pa.id, true).has(pb.id), "历史伴侣边保留")
	var ended_events: Array = hist.events_of_type("partnership_ended")
	assert_true(ended_events.size() >= 1, "伴侣结束写入历史")
	assert_eq(str(ended_events[ended_events.size() - 1]["source"]), WorldHistory.SOURCE_PLAYER, "强制结束事件来源为玩家干预")
	assert_false(sim.execute_command({"action": "end_partnership", "a": pa.id, "b": pb.id}).get("ok", false), "无活跃伴侣关系时结束失败")
	# 玩家事件与自然/居民事件可区分
	for ev in hist.events_of_source(WorldHistory.SOURCE_PLAYER):
		assert_true(str((ev as Dictionary)["text"]).begins_with("（神谕）"), "玩家干预事件文本带统一标记")
	# 居民自主事件来源为 agent（跑一段模拟产生房屋/伴侣事件）
	for i in range(120):
		sim.step()
	var agent_events: Array = hist.events_of_source(WorldHistory.SOURCE_AGENT)
	assert_true(agent_events.size() >= 1, "模拟产生居民自主来源事件（如建房/伴侣）")
	for ev in agent_events:
		var etype := str((ev as Dictionary)["type"])
		assert_true(etype in ["house_started", "house_completed", "partnership_formed", "conception", "birth", "pregnancy_ended", "care_started", "care_ended", "care_reassigned", "step_parent", "adoption", "love_started"], "居民自主事件类型属于既有事件")
	# 历史事件 JSON 往返
	var parsed: Variant = JSON.parse_string(JSON.stringify(hist.to_dict()))
	var restored := WorldHistory.new()
	restored.configure(20)
	restored.from_dict(parsed)
	assert_true(restored.to_dict() == hist.to_dict(), "含来源字段的历史事件 JSON 往返一致")
	assert_eq(restored.events_of_source(WorldHistory.SOURCE_PLAYER).size(), hist.events_of_source(WorldHistory.SOURCE_PLAYER).size(), "还原后来源分类一致")
