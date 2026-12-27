extends TestCase
## B7 精简测试：从夫居/从妻居、新居制、双居、迁居不破坏亲属与照料、存档与居住历史一致。


func before_each() -> void:
	GameManager.abandon_game()


func after_each() -> void:
	GameManager.abandon_game()


func _tree() -> SceneTree:
	return Engine.get_main_loop() as SceneTree


func _new_rng(seed_value: int) -> RngService:
	var rng := RngManager.create_service(seed_value)
	for stream_name in DataManager.get_stream_names():
		rng.get_stream(str(stream_name))
	return rng


func _new_sim(seed_value: int = 20261226, env_id: String = "abundant", mode: String = "normal") -> WorldSimulator:
	return WorldSimulator.create_new(seed_value, env_id, _new_rng(seed_value), mode)


func _alive_in_clan(sim: WorldSimulator, clan_id: int) -> Array:
	var out: Array = []
	var clan: Clan = sim.society_system().clans.get(clan_id, null)
	if clan == null:
		return out
	for mid in clan.member_ids:
		var a := sim.find_agent(int(mid))
		if a != null and a.alive:
			out.append(a)
	return out


func _pick_sex(list: Array, sex: String) -> Agent:
	for av in list:
		var a: Agent = av
		if a.sex == sex:
			return a
	return null


func _pick_sex_not(list: Array, sex: String, used: Dictionary) -> Agent:
	for av in list:
		var a: Agent = av
		if a.sex == sex and not used.has(a.id):
			return a
	return null


func _make_house(sim: WorldSimulator, family_id: int, near: Vector2i, residents: Array) -> House:
	var hs := sim.house_system()
	var cell := hs.find_open_site_near(near, 24)
	assert_true(cell.x >= 0, "找到合法建址")
	if cell.x < 0:
		return null
	var h := hs.create_completed_house(family_id, cell, sim.tick)
	assert_true(h != null, "创建测试房屋")
	if h == null:
		return null
	var society := sim.society_system()
	var s := society.create_settlement("测试聚落%d" % society.next_settlement_id, h.x, h.y, sim.tick)
	society.assign_house_to_settlement(h.id, s.id)
	for av in residents:
		var a: Agent = av
		hs.add_resident(h, a)
		a.settlement_id = s.id
	return h


func _spawn_child(sim: WorldSimulator, mover: Agent, age: float = 3.0) -> Agent:
	var child := Agent.new()
	child.id = sim.next_agent_id
	sim.next_agent_id += 1
	child.sex = "female"
	child.name = Agent.generate_name(child.id, child.sex)
	child.age = age
	child.birth_tick = sim.tick - int(round(age * float(sim.ticks_per_year())))
	child.family_id = mover.family_id
	child.clan_id = mover.clan_id
	child.clan_ids = mover.clan_ids.duplicate()
	child.lineage_id = mover.lineage_id
	child.lineage_ids = mover.lineage_ids.duplicate()
	child.x = mover.x
	child.y = mover.y
	child.anchor_x = mover.anchor_x
	child.anchor_y = mover.anchor_y
	child.state = Agent.STATE_DEPENDENT
	child.alive = true
	sim.agents.append(child)
	sim._agent_index[child.id] = child
	sim._active_agents.append(child)
	sim.genealogy.register_node(child.id, true)
	return child


func test_virilocal_and_uxorilocal_update_couple_residence_and_fallback() -> void:
	var sim := _new_sim()
	var society := sim.society_system()
	assert_true(sim.execute_command({"action": "set_clan_institution", "clan_id": 1, "institution_id": "clan_exogamy_polygamy"}).get("ok", false), "氏族 1 采用从夫居制度")
	assert_true(sim.execute_command({"action": "set_clan_institution", "clan_id": 2, "institution_id": "clan_exogamy_polygamy"}).get("ok", false), "氏族 2 采用从夫居制度")
	var c1 := _alive_in_clan(sim, 1)
	var c2 := _alive_in_clan(sim, 2)
	var husband := _pick_sex(c1, "male")
	var wife := _pick_sex(c2, "female")
	assert_true(husband != null and wife != null, "找到不同氏族的男女居民")
	if husband == null or wife == null:
		return
	var h_husband := _make_house(sim, husband.family_id, Vector2i(20, 20), [husband])
	var h_wife := _make_house(sim, wife.family_id, Vector2i(34, 34), [wife])
	var wife_family_before := wife.family_id
	var wife_clan_before := wife.clan_id
	var res: ResidenceSystem = sim.residence_system()
	var r := res.arrange_after_marriage(husband.id, wife.id, sim.tick, WorldHistory.SOURCE_INSTITUTION)
	assert_true(bool(r.get("ok", false)), "从夫居安排成功")
	assert_eq(str(r.get("arrangement", "")), "virilocal", "采用从夫居安排")
	assert_eq(wife.house_id, h_husband.id, "妻子迁入丈夫住所")
	assert_eq(husband.house_id, h_husband.id, "丈夫保留原住所")
	assert_true(h_husband.resident_ids.has(wife.id) and h_husband.resident_ids.has(husband.id), "丈夫住所居住名单包含夫妻")
	assert_false(h_wife.resident_ids.has(wife.id), "妻子原住所移出妻子")
	assert_eq(wife.family_id, wife_family_before, "婚后居住不改变家族归属")
	assert_eq(wife.clan_id, wife_clan_before, "婚后居住不改变氏族归属")
	assert_true(wife.settlement_id == husband.settlement_id and wife.settlement_id >= 0, "迁居后更新聚落归属")
	var evs: Array = sim.history.events_of_type("residence_moved")
	assert_eq(evs.size(), 1, "写入婚后迁居历史")
	var ev: Dictionary = evs[0]
	assert_eq(str(ev["source"]), WorldHistory.SOURCE_INSTITUTION, "自动居住安排来源为模拟系统")
	var ed: Dictionary = ev["data"]
	assert_eq(int(ed.get("old_house_a", -2)), h_husband.id, "事件记录 A 原住所")
	assert_eq(int(ed.get("old_house_b", -2)), h_wife.id, "事件记录 B 原住所")
	assert_eq(int(ed.get("new_house_b", -2)), h_husband.id, "事件记录 B 新住所")
	assert_true(ed.has("old_family_a") and ed.has("new_family_a") and ed.has("old_family_b") and ed.has("new_family_b"), "事件包含原/新家庭")
	assert_true((ed.get("moved_agent_ids", []) as Array).has(wife.id), "事件记录涉及迁居成员")
	# 从妻居
	assert_true(sim.execute_command({"action": "set_clan_institution", "clan_id": 3, "institution_id": "matrilineal_household"}).get("ok", false), "氏族 3 采用从妻居制度")
	assert_true(sim.execute_command({"action": "set_clan_institution", "clan_id": 4, "institution_id": "matrilineal_household"}).get("ok", false), "氏族 4 采用从妻居制度")
	var c3 := _alive_in_clan(sim, 3)
	var c4 := _alive_in_clan(sim, 4)
	var h2 := _pick_sex(c3, "male")
	var w2 := _pick_sex(c4, "female")
	assert_true(h2 != null and w2 != null, "找到第二对男女居民")
	if h2 == null or w2 == null:
		return
	var hh2 := _make_house(sim, h2.family_id, Vector2i(10, 40), [h2])
	var hw2 := _make_house(sim, w2.family_id, Vector2i(44, 12), [w2])
	var r2 := res.arrange_after_marriage(h2.id, w2.id, sim.tick, WorldHistory.SOURCE_INSTITUTION)
	assert_true(bool(r2.get("ok", false)), "从妻居安排成功")
	assert_eq(str(r2.get("arrangement", "")), "uxorilocal", "采用从妻居安排")
	assert_eq(h2.house_id, hw2.id, "丈夫迁入妻子住所")
	assert_eq(w2.house_id, hw2.id, "妻子保留原住所")
	assert_false(hh2.resident_ids.has(h2.id), "丈夫原住所移出丈夫")
	# 容量不足回退：主要居住方住所已满（切回从夫居）
	assert_true(sim.execute_command({"action": "set_clan_institution", "clan_id": 1, "institution_id": "clan_exogamy_polygamy"}).get("ok", false), "氏族 1 切回从夫居制度")
	assert_true(sim.execute_command({"action": "set_clan_institution", "clan_id": 2, "institution_id": "clan_exogamy_polygamy"}).get("ok", false), "氏族 2 切回从夫居制度")
	var used: Dictionary = {husband.id: true, wife.id: true}
	var c5 := _alive_in_clan(sim, 1)
	var c6 := _alive_in_clan(sim, 2)
	var h3 := _pick_sex_not(c5, "male", used)
	var w3 := _pick_sex_not(c6, "female", used)
	assert_true(h3 != null and w3 != null, "找到第三对男女居民")
	if h3 == null or w3 == null:
		return
	var hh3 := _make_house(sim, h3.family_id, Vector2i(30, 46), [h3])
	hh3.capacity = 1
	var hw3 := _make_house(sim, w3.family_id, Vector2i(46, 30), [w3])
	var r3 := res.arrange_after_marriage(h3.id, w3.id, sim.tick, WorldHistory.SOURCE_INSTITUTION)
	assert_true(bool(r3.get("ok", false)), "容量不足时仍有回退安排")
	assert_eq(str(r3.get("arrangement", "")), "fallback_to_mover_house", "主要住所容量不足时回退到另一方住所")
	assert_eq(h3.house_id, hw3.id, "回退后丈夫迁入妻子住所")
	assert_true(hw3.resident_ids.has(h3.id) and hw3.resident_ids.has(w3.id), "回退后夫妻同住")
	var fallback_evs: Array = sim.history.events_of_type("residence_capacity_fallback")
	assert_true(fallback_evs.size() >= 1, "记录容量回退历史事件")
	assert_true(bool((fallback_evs[fallback_evs.size() - 1] as Dictionary)["data"].get("fallback", false)), "事件标记为回退安排")


func test_neolocal_creates_new_house_and_updates_population() -> void:
	var sim := _new_sim()
	var hs := sim.house_system()
	var c1 := _alive_in_clan(sim, 1)
	var c2 := _alive_in_clan(sim, 2)
	assert_true(c1.size() >= 1 and c2.size() >= 1, "找到两氏族居民")
	if c1.is_empty() or c2.is_empty():
		return
	var a: Agent = c1[0]
	var b: Agent = c2[0]
	var houses_before: int = hs.houses.size()
	var alive_before := sim.alive_count()
	var fam_a := a.family_id
	var fam_b := b.family_id
	var res: ResidenceSystem = sim.residence_system()
	# 自动新居制在没有空闲房屋时回退，不凭空生成住房
	var auto_r := res.arrange_after_marriage(a.id, b.id, sim.tick, WorldHistory.SOURCE_INSTITUTION)
	assert_true(bool(auto_r.get("ok", false)), "无空闲住房时新居制有回退安排")
	assert_eq(str(auto_r.get("arrangement", "")), "separate", "无空闲住房时暂维持分居并记录原因")
	assert_eq(hs.houses.size(), houses_before, "自动回退不生成新住房")
	# 玩家明确要求建立新住所时创建新居
	assert_true(sim.genealogy.add_partnership_edge(a.id, b.id, sim.tick) > 0, "建立有效伴侣边")
	var cmd_res: Dictionary = sim.execute_command({"action": "arrange_marriage_residence", "a": a.id, "b": b.id, "mode": "new_house"})
	assert_true(cmd_res.get("ok", false), "玩家命令指定建立新住所成功")
	var r: Dictionary = cmd_res.get("result", {})
	assert_eq(str(r.get("arrangement", "")), "new_house", "新居制建立新住所")
	assert_eq(hs.houses.size(), houses_before + 1, "新增一栋住所")
	var new_house: House = hs.house_by_id(a.house_id)
	assert_true(new_house != null and new_house.is_complete(), "新住所已建成")
	assert_true(new_house.resident_ids.has(a.id) and new_house.resident_ids.has(b.id), "新住所包含夫妻")
	assert_eq(a.house_id, b.house_id, "夫妻同住新住所")
	assert_eq(a.family_id, fam_a, "新居制不改变丈夫家族")
	assert_eq(b.family_id, fam_b, "新居制不改变妻子家族")
	assert_true(a.settlement_id >= 0 and a.settlement_id == b.settlement_id, "新住所记录所属聚落")
	var society := sim.society_system()
	var settled := false
	for sid_v in society.settlements.keys():
		if (society.settlements[sid_v] as Settlement).house_ids.has(new_house.id):
			settled = true
			break
	assert_true(settled, "新住所划入聚落")
	assert_eq(sim.alive_count(), alive_before, "迁居不改变存活人口")
	assert_eq(int(sim.population_summary().get("houses", 0)), hs.completed_count(), "人口统计房屋数与住所系统一致")
	var evs: Array = sim.history.events_of_type("residence_new_house")
	assert_eq(evs.size(), 1, "记录新住所建立历史事件")
	var ed: Dictionary = (evs[0] as Dictionary)["data"]
	assert_eq(int(ed.get("new_house_a", -1)), new_house.id, "事件记录新住所")
	assert_true(int(ed.get("new_house_b", -1)) == new_house.id, "事件记录双方新住所")
	assert_eq(str((evs[0] as Dictionary)["source"]), WorldHistory.SOURCE_PLAYER, "玩家建立新住所事件来源为玩家干预")
	assert_true(str((evs[0] as Dictionary)["text"]).begins_with("（神谕）"), "玩家建立新住所事件带统一标记")
	# 已有空闲房屋时自动新居制优先使用，不额外生成新住所
	assert_true(sim.execute_command({"action": "set_clan_institution", "clan_id": 3, "institution_id": "default"}).get("ok", false), "氏族 3 采用新居制")
	assert_true(sim.execute_command({"action": "set_clan_institution", "clan_id": 4, "institution_id": "default"}).get("ok", false), "氏族 4 采用新居制")
	var empty_house := _make_house(sim, 3, Vector2i(40, 40), [])
	var c3 := _alive_in_clan(sim, 3)
	var c4 := _alive_in_clan(sim, 4)
	var c_agent: Agent = c3[0]
	var d_agent: Agent = c4[0]
	var before2: int = hs.houses.size()
	var r2 := res.arrange_after_marriage(c_agent.id, d_agent.id, sim.tick, WorldHistory.SOURCE_INSTITUTION)
	assert_true(bool(r2.get("ok", false)), "新居制使用现有空闲住所成功")
	assert_eq(str(r2.get("arrangement", "")), "neolocal_existing_house", "优先使用空闲已建成房屋")
	assert_eq(hs.houses.size(), before2, "使用空闲房屋不新增住所")
	assert_eq(c_agent.house_id, empty_house.id, "夫妻迁入空闲房屋")
	assert_eq(d_agent.house_id, empty_house.id, "双方同住空闲房屋")


func test_dual_residence_keeps_separate_houses_without_duplicate_population() -> void:
	var sim := _new_sim()
	assert_true(sim.execute_command({"action": "set_clan_institution", "clan_id": 1, "institution_id": "ambilineal_communal"}).get("ok", false), "氏族 1 采用双居制度")
	assert_true(sim.execute_command({"action": "set_clan_institution", "clan_id": 2, "institution_id": "ambilineal_communal"}).get("ok", false), "氏族 2 采用双居制度")
	var c1 := _alive_in_clan(sim, 1)
	var c2 := _alive_in_clan(sim, 2)
	var a: Agent = c1[0]
	var b: Agent = c2[0]
	var ha := _make_house(sim, a.family_id, Vector2i(18, 18), [a])
	var hb := _make_house(sim, b.family_id, Vector2i(38, 38), [b])
	assert_true(sim.genealogy.add_partnership_edge(a.id, b.id, sim.tick) > 0, "建立有效伴侣边")
	var res: ResidenceSystem = sim.residence_system()
	var r := res.arrange_after_marriage(a.id, b.id, sim.tick, WorldHistory.SOURCE_INSTITUTION)
	assert_true(bool(r.get("ok", false)), "双居安排成功")
	assert_eq(str(r.get("arrangement", "")), "dual", "采用双居安排")
	assert_eq(a.house_id, ha.id, "双居保留 A 原住所")
	assert_eq(b.house_id, hb.id, "双居保留 B 原住所")
	assert_true(ha.resident_ids.has(a.id) and not ha.resident_ids.has(b.id), "A 住所只登记 A")
	assert_true(hb.resident_ids.has(b.id) and not hb.resident_ids.has(a.id), "B 住所只登记 B")
	var total_res := 0
	for hid_v in sim.house_system().houses.keys():
		var h: House = sim.house_system().houses[hid_v]
		var seen: Dictionary = {}
		for rid_v in h.resident_ids:
			assert_false(seen.has(int(rid_v)), "同一住所居住名单不重复")
			seen[int(rid_v)] = true
			total_res += 1
	assert_eq(total_res, 2, "双居不重复计算住所人口")
	assert_eq(sim.alive_count(), 20, "双居不改变存活人口")
	var dual_pairs := VisualizationData.current_dual_pairs(sim)
	assert_eq(dual_pairs.size(), 1, "可识别当前双居伴侣")
	var rstats := VisualizationData._residence_stats(sim, {})
	assert_eq(int(rstats.get("dual_pairs", -1)), 1, "居住统计记录双居数量")
	var evs: Array = sim.history.events_of_type("residence_dual")
	assert_eq(evs.size(), 1, "记录双居历史事件")
	# 玩家命令：指定成员迁入住所，双居状态解除
	var mv: Dictionary = sim.execute_command({"action": "move_agent_to_house", "agent_id": b.id, "house_id": ha.id})
	assert_true(mv.get("ok", false), "玩家命令迁入指定住所成功")
	assert_eq(b.house_id, ha.id, "B 已迁入 A 住所")
	assert_false(hb.resident_ids.has(b.id), "B 原住所移出 B")
	assert_true(ha.resident_ids.has(a.id) and ha.resident_ids.has(b.id), "A 住所登记夫妻")
	assert_eq(VisualizationData.current_dual_pairs(sim).size(), 0, "迁居后不再标记为双居")
	var player_evs: Array = sim.history.events_of_source(WorldHistory.SOURCE_PLAYER)
	assert_true(player_evs.size() >= 1, "记录玩家干预事件")
	var last_player: Dictionary = player_evs[player_evs.size() - 1]
	assert_true(str(last_player["text"]).begins_with("（神谕）"), "玩家居住事件带统一标记")
	assert_true(str(last_player["type"]).begins_with("residence_"), "玩家居住事件类型正确")
	# 容量不足的迁入命令被拒绝且不改变状态
	var c3 := _alive_in_clan(sim, 3)
	var c4 := _alive_in_clan(sim, 4)
	var full_house := _make_house(sim, c3[0].family_id, Vector2i(46, 10), [c3[0]])
	full_house.capacity = 1
	var bad: Dictionary = sim.execute_command({"action": "move_agent_to_house", "agent_id": (c4[0] as Agent).id, "house_id": full_house.id})
	assert_false(bad.get("ok", false), "容量不足的迁入命令被拒绝")
	assert_false(full_house.resident_ids.has((c4[0] as Agent).id), "被拒绝的命令不修改居住名单")


func test_marriage_move_preserves_kinship_social_parent_and_care_edges() -> void:
	var sim := _new_sim()
	assert_true(sim.execute_command({"action": "set_clan_institution", "clan_id": 1, "institution_id": "clan_exogamy_polygamy"}).get("ok", false), "氏族 1 采用从夫居制度")
	assert_true(sim.execute_command({"action": "set_clan_institution", "clan_id": 2, "institution_id": "clan_exogamy_polygamy"}).get("ok", false), "氏族 2 采用从夫居制度")
	var c1 := _alive_in_clan(sim, 1)
	var c2 := _alive_in_clan(sim, 2)
	var mover := _pick_sex(c1, "female")
	var primary := _pick_sex(c2, "male")
	assert_true(mover != null and primary != null, "找到带子女的迁居方与主要居住方")
	if mover == null or primary == null:
		return
	var child := _spawn_child(sim, mover, 3.0)
	var ha := _make_house(sim, mover.family_id, Vector2i(16, 30), [mover, child])
	var hb := _make_house(sim, primary.family_id, Vector2i(40, 30), [primary])
	var g := sim.genealogy
	assert_true(g.add_parent_edge(mover.id, child.id, true, sim.tick) > 0, "建立生物亲子边")
	assert_true(g.add_parent_edge(primary.id, child.id, false, sim.tick, "adoption") > 0, "建立收养社会亲子边")
	assert_true(g.add_care_edge(mover.id, child.id, Genealogy.CARE_CHILDCARE, sim.tick) > 0, "建立照料边")
	var edges_before: int = g.edges.size()
	var bio_before: Array[int] = g.biological_parents(child.id)
	var soc_before: Array[int] = g.social_parents(child.id)
	var caregivers_before: Array[int] = g.caregivers(child.id)
	var child_family_before := child.family_id
	var child_clan_before := child.clan_id
	var res: ResidenceSystem = sim.residence_system()
	var r := res.arrange_after_marriage(primary.id, mover.id, sim.tick, WorldHistory.SOURCE_INSTITUTION)
	assert_true(bool(r.get("ok", false)), "带子女的婚后迁居安排成功")
	assert_eq(str(r.get("arrangement", "")), "virilocal", "按从夫居安排")
	assert_eq(mover.house_id, hb.id, "母亲迁入父亲住所")
	assert_eq(child.house_id, hb.id, "未成年子女随主要照料者迁居")
	assert_true(hb.resident_ids.has(child.id), "新住所居住名单包含子女")
	assert_false(ha.resident_ids.has(child.id), "原住所移出子女")
	assert_eq(g.edges.size(), edges_before, "迁居不删除或新增任何亲属/照料边")
	assert_eq(g.biological_parents(child.id), bio_before, "生物亲子关系不变")
	assert_eq(g.social_parents(child.id), soc_before, "社会亲子/收养关系不变")
	assert_eq(g.caregivers(child.id), caregivers_before, "照料关系保留")
	assert_eq(child.family_id, child_family_before, "迁居不改变子女家族归属")
	assert_eq(child.clan_id, child_clan_before, "迁居不改变子女氏族归属")
	# 容量不足时子女留在原住所，但亲子/照料边仍保留
	var c3 := _alive_in_clan(sim, 1)
	var c4 := _alive_in_clan(sim, 2)
	var mover2 := _pick_sex(c3, "female")
	var primary2 := _pick_sex(c4, "male")
	if mover2 != null and primary2 != null and mover2 != mover and primary2 != primary:
		var child2 := _spawn_child(sim, mover2, 3.0)
		var ha2 := _make_house(sim, mover2.family_id, Vector2i(10, 46), [mover2, child2])
		var hb2 := _make_house(sim, primary2.family_id, Vector2i(44, 46), [primary2])
		hb2.capacity = 2
		g.add_care_edge(mover2.id, child2.id, Genealogy.CARE_CHILDCARE, sim.tick)
		var r2 := res.arrange_after_marriage(primary2.id, mover2.id, sim.tick, WorldHistory.SOURCE_INSTITUTION)
		assert_true(bool(r2.get("ok", false)), "容量受限的迁居安排成功")
		assert_eq(mover2.house_id, hb2.id, "母亲迁入新住所")
		assert_eq(child2.house_id, ha2.id, "容量不足时子女留在原住所")
		assert_true(g.caregivers(child2.id).has(mover2.id), "分居后照料边仍保留，等待照料系统重新评估")
		assert_true(g.biological_parents(child2.id).has(mover2.id), "容量受限不破坏亲子边")


func test_residence_save_load_consistency() -> void:
	var sim := _new_sim()
	assert_true(sim.execute_command({"action": "set_clan_institution", "clan_id": 1, "institution_id": "ambilineal_communal"}).get("ok", false), "氏族 1 采用双居制度")
	assert_true(sim.execute_command({"action": "set_clan_institution", "clan_id": 2, "institution_id": "ambilineal_communal"}).get("ok", false), "氏族 2 采用双居制度")
	var c1 := _alive_in_clan(sim, 1)
	var c2 := _alive_in_clan(sim, 2)
	var a: Agent = c1[0]
	var b: Agent = c2[0]
	var ha := _make_house(sim, a.family_id, Vector2i(18, 22), [a])
	var hb := _make_house(sim, b.family_id, Vector2i(36, 22), [b])
	var res: ResidenceSystem = sim.residence_system()
	res.arrange_after_marriage(a.id, b.id, sim.tick, WorldHistory.SOURCE_INSTITUTION)
	# 再安排一对新居制夫妻
	var c3 := _alive_in_clan(sim, 3)
	var c4 := _alive_in_clan(sim, 4)
	var c_agent: Agent = c3[0]
	var d_agent: Agent = c4[0]
	res.arrange_after_marriage(c_agent.id, d_agent.id, sim.tick, WorldHistory.SOURCE_INSTITUTION)
	var snapshot := sim.to_dict()
	var history_before: Dictionary = sim.history.to_dict()
	var houses_before: Dictionary = sim.house_system().to_dict()
	var society_before: Dictionary = sim.society_system().to_dict()
	var dual_before := VisualizationData.current_dual_pairs(sim)
	var loaded := WorldSimulator.from_dict(snapshot, _new_rng(20261226))
	assert_true(loaded.to_dict() == snapshot, "读档后世界状态与存档一致")
	assert_true(loaded.history.to_dict() == history_before, "读档后居住历史保持一致")
	assert_true(loaded.house_system().to_dict() == houses_before, "读档后房屋与居住名单一致")
	assert_true(loaded.society_system().to_dict() == society_before, "读档后聚落与房屋归属一致")
	assert_eq(VisualizationData.current_dual_pairs(loaded).size(), dual_before.size(), "读档后双居关系保持一致")
	for agent_v in loaded.agents:
		var la: Agent = agent_v
		var oa := sim.find_agent(la.id)
		assert_eq(la.house_id, oa.house_id, "读档后居民住所一致")
		assert_eq(la.settlement_id, oa.settlement_id, "读档后居民聚落一致")
		assert_eq(la.family_id, oa.family_id, "读档后居民家族一致")
	# 读档后不会出现同一成员占据两个住所或居住名单重复
	for hid_v in loaded.house_system().houses.keys():
		var h: House = loaded.house_system().houses[hid_v]
		var seen: Dictionary = {}
		for rid_v in h.resident_ids:
			assert_false(seen.has(int(rid_v)), "读档后住所居住名单无重复")
			seen[int(rid_v)] = true
	for agent_v in loaded.agents:
		var la2: Agent = agent_v
		if not la2.alive or la2.house_id < 0:
			continue
		var h2: House = loaded.house_system().house_by_id(la2.house_id)
		assert_true(h2 != null and h2.resident_ids.has(la2.id), "存活居民住所与居住名单一致")
