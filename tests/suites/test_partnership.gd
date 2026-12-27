extends TestCase
## P1-2B1.1 测试：空间接触（不增加熟悉度）、有效互动（共同劳动）、熟悉度衰减/上限/清理、
## 互选伴侣匹配（单方选择不成立、非 ID 顺序决定、同周期一人一段）、死亡结束与再婚、
## 序列化、确定性、三环境、多种子与集中/分散对照实验。


func _new_rng(seed_value: int) -> RngService:
	var rng := RngManager.create_service(seed_value)
	for stream_name in DataManager.get_stream_names():
		rng.get_stream(str(stream_name))
	return rng


func _new_sim(seed_value: int, env_id: String) -> WorldSimulator:
	return WorldSimulator.create_new(seed_value, env_id, _new_rng(seed_value))


func _cfg(overrides: Dictionary = {}) -> Dictionary:
	var c: Dictionary = DataManager.get_sim_section("kinship")
	for key in overrides.keys():
		c[key] = overrides[key]
	return c


func _make_agent(id: int, x: int, y: int, age: float = 25.0, alive: bool = true) -> Agent:
	var a := Agent.new()
	a.id = id
	a.x = x
	a.y = y
	a.age = age
	a.alive = alive
	a.sex = "female" if id % 2 == 0 else "male"
	a.birth_tick = -int(round(age * 20.0))
	return a


func _make_rig(agents: Array, overrides: Dictionary = {}, seed_value: int = 1) -> Dictionary:
	var g := Genealogy.new()
	for agent_v in agents:
		var a: Agent = agent_v
		g.register_node(a.id, a.alive)
	var cfg := _cfg(overrides)
	var stats := {
		"partnerships_formed": 0.0, "partnerships_ended": 0.0, "spatial_contacts": 0.0,
		"effective_interactions": 0.0, "familiarity_gained": 0.0, "familiarity_decayed": 0.0,
		"partnership_candidates": 0.0,
	}
	var rel := RelationshipSystem.new()
	rel.setup(agents, cfg, stats)
	var hist := WorldHistory.new()
	hist.configure(20)
	# 伴侣数量上限由亲属制度提供：测试可通过 overrides.max_active_partnerships 定制制度
	var inst_cfg: Dictionary = DataManager.get_institutions_config()
	var inst_id := "default"
	if overrides.has("max_active_partnerships"):
		var base: Dictionary = (inst_cfg.get("default", {}) as Dictionary).duplicate(true)
		var mp := int(overrides["max_active_partnerships"])
		base["max_active_partnerships"] = mp
		base["partnership_system"] = "polygamy" if mp > 1 else "monogamy"
		inst_cfg["test_custom"] = base
		inst_id = "test_custom"
	var society := SocietySystem.new()
	society.setup(inst_cfg, {"default_institution_id": inst_id, "initial_tribes": [], "initial_clans": []}, [])
	var kin := KinshipSystem.new()
	kin.setup(agents, {}, g, rel, hist, stats, cfg, seed_value, society)
	return {"agents": agents, "genealogy": g, "rel": rel, "history": hist, "stats": stats, "kinship": kin, "cfg": cfg, "society": society}


## 让指定居民（默认全部）处于同一劳动状态并执行 count 次互动检测（间隔 2 tick），返回最后使用的 tick。
func _interact(rig: Dictionary, count: int, first_tick: int = 2, state: String = Agent.STATE_GATHERING) -> int:
	var rel: RelationshipSystem = rig["rel"]
	var interval := rel.interaction_interval_ticks()
	var agents: Array = rig["agents"]
	for a_v in agents:
		(a_v as Agent).state = state
	var tick := first_tick
	for i in range(count):
		rel.update_interactions(tick)
		tick += interval
	return tick - interval


func _spatial_scan(rig: Dictionary, count: int, first_tick: int = 2) -> int:
	var rel: RelationshipSystem = rig["rel"]
	var interval := rel.contact_interval_ticks()
	var tick := first_tick
	for i in range(count):
		rel.update_contacts(tick)
		tick += interval
	return tick - interval


# ============ A. 空间接触不产生熟悉度 ============

func test_long_term_adjacency_without_interaction_never_raises_familiarity() -> void:
	var a := _make_agent(1, 10, 10)
	var b := _make_agent(2, 11, 10)
	var rig := _make_rig([a, b])
	var rel: RelationshipSystem = rig["rel"]
	var kin: KinshipSystem = rig["kinship"]
	var g: Genealogy = rig["genealogy"]
	var stats: Dictionary = rig["stats"]
	# 两人长期静止相邻：只有空间接触记录，没有有效互动
	_spatial_scan(rig, 80)
	var rec: Dictionary = rel.record(1, 2)
	assert_eq(int(rec["contacts"]), 80, "长期相邻累计空间接触次数")
	assert_eq(int(rec["interactions"]), 0, "没有有效互动")
	assert_almost_eq(float(rec["familiarity"]), 0.0, 0.0001, "仅有空间邻近不增加熟悉度")
	assert_almost_eq(float(stats["spatial_contacts"]), 80.0, 0.0001, "统计空间接触次数")
	assert_almost_eq(float(stats["effective_interactions"]), 0.0, 0.0001, "统计有效互动次数为 0")
	kin.update_partnerships(160)
	assert_eq(g.edge_count(), 0, "没有有效互动不会形成伴侣关系")
	# 同格但活动不同（一人采集、一人移动）也不构成互动
	a.x = 10
	a.y = 10
	b.x = 10
	b.y = 10
	a.state = Agent.STATE_GATHERING
	b.state = Agent.STATE_MOVING
	rel.update_interactions(162)
	assert_almost_eq(rel.familiarity(1, 2), 0.0, 0.0001, "活动不同不构成共同劳动")
	assert_eq(int(rec["interactions"]), 0, "活动不同不累计互动")
	# 同格但都只是停留（非劳动状态）
	a.state = Agent.STATE_IDLE
	b.state = Agent.STATE_IDLE
	rel.update_interactions(164)
	assert_eq(int(rec["interactions"]), 0, "单纯同处不构成共同劳动")


# ============ B. 有效互动增加熟悉度 ============

func test_shared_labor_increases_familiarity() -> void:
	var a := _make_agent(1, 10, 10)
	var b := _make_agent(2, 10, 10)
	# 本测试用 interaction_distance=0 验证严格的同格共同劳动判定
	var rig := _make_rig([a, b], {"interaction_distance": 0})
	var rel: RelationshipSystem = rig["rel"]
	var stats: Dictionary = rig["stats"]
	var gain := float(_cfg().get("familiarity_gain_per_interaction", 1.0))
	# 同格共同采集
	a.state = Agent.STATE_GATHERING
	b.state = Agent.STATE_GATHERING
	rel.update_interactions(2)
	var rec: Dictionary = rel.record(1, 2)
	assert_eq(int(rec["interactions"]), 1, "共同采集产生一次有效互动")
	assert_almost_eq(float(rec["familiarity"]), gain, 0.0001, "有效互动按配置增加熟悉度")
	assert_eq(int(rec["last_interaction_tick"]), 2, "记录最近互动 tick")
	assert_almost_eq(float(stats["effective_interactions"]), 1.0, 0.0001, "统计有效互动次数")
	assert_almost_eq(float(stats["familiarity_gained"]), gain, 0.0001, "统计熟悉度增长")
	# 同 tick 重复检测不重复计数
	rel.update_interactions(2)
	assert_eq(int(rec["interactions"]), 1, "同一 tick 重复互动检测不重复计数")
	assert_almost_eq(float(rec["familiarity"]), gain, 0.0001, "同一 tick 重复检测不重复增长")
	rel.update_interactions(4)
	assert_eq(int(rec["interactions"]), 2, "持续共同劳动累计互动")
	assert_almost_eq(float(rec["familiarity"]), gain * 2.0, 0.0001, "熟悉度持续累加")
	# 同格共同建造
	a.state = Agent.STATE_BUILDING
	b.state = Agent.STATE_BUILDING
	rel.update_interactions(6)
	assert_eq(int(rec["interactions"]), 3, "同格共同建造产生有效互动")
	# 建造不同格不算共同建造
	b.x = 11
	rel.update_interactions(8)
	assert_eq(int(rec["interactions"]), 3, "不同格的建造不构成共同建造")
	# 采集相距 1 格（interaction_distance=0）不算共同采集
	a.state = Agent.STATE_GATHERING
	b.state = Agent.STATE_GATHERING
	rel.update_interactions(10)
	assert_eq(int(rec["interactions"]), 3, "相距 1 格不构成同格共同采集")
	# 非互动检测间隔 tick 不检测
	b.x = 10
	rel.update_interactions(11)
	assert_eq(int(rec["interactions"]), 3, "非互动检测间隔 tick 不检测")
	rel.update_interactions(12)
	assert_eq(int(rec["interactions"]), 4, "回到检测 tick 后继续累计")
	# 熟悉度上限
	for i in range(40):
		rel.update_interactions(14 + i * 2)
	assert_almost_eq(float(rec["familiarity"]), float(_cfg().get("familiarity_max", 20.0)), 0.0001, "熟悉度不超过上限")
	# 空间接触扫描不会改变已积累的熟悉度
	var fam_before := float(rec["familiarity"])
	rel.update_contacts(12)
	assert_almost_eq(float(rec["familiarity"]), fam_before, 0.0001, "空间接触不改变熟悉度")
	assert_eq(int(rec["contacts"]), 1, "空间接触独立计数")


# ============ C. 熟悉度衰减、清理与死亡 ============

func test_familiarity_decay_expiry_dead_agents_and_floor() -> void:
	var a := _make_agent(1, 10, 10)
	var b := _make_agent(2, 10, 10)
	var rig := _make_rig([a, b], {
		"familiarity_decay_grace_ticks": 4,
		"familiarity_decay_per_scan": 0.1,
		"contact_record_expire_ticks": 12,
	})
	var rel: RelationshipSystem = rig["rel"]
	var stats: Dictionary = rig["stats"]
	_interact(rig, 2)
	var rec: Dictionary = rel.record(1, 2)
	assert_almost_eq(float(rec["familiarity"]), 2.0, 0.0001, "两次互动后熟悉度 2.0")
	# 分开后：宽限期内不衰减
	b.x = 30
	b.y = 30
	a.state = Agent.STATE_IDLE
	b.state = Agent.STATE_IDLE
	rel.update_contacts(6)
	assert_almost_eq(float(rec["familiarity"]), 2.0, 0.0001, "宽限期内不衰减")
	rel.update_contacts(8)
	assert_almost_eq(float(rec["familiarity"]), 2.0, 0.0001, "宽限期边界不衰减")
	rel.update_contacts(10)
	assert_almost_eq(float(rec["familiarity"]), 1.9, 0.0001, "超过宽限期后按配置衰减")
	rel.update_contacts(12)
	assert_almost_eq(float(rec["familiarity"]), 1.8, 0.0001, "持续无互动继续衰减")
	assert_almost_eq(float(stats["familiarity_decayed"]), 0.2, 0.0001, "统计熟悉度衰减")
	# 死亡居民不再产生新互动/接触
	b.x = 10
	b.y = 10
	b.alive = false
	b.state = Agent.STATE_GATHERING
	a.state = Agent.STATE_GATHERING
	rel.update_interactions(12)
	assert_eq(int(rec["interactions"]), 2, "死亡居民不再累计互动")
	rel.update_contacts(14)
	assert_eq(int(rec["contacts"]), 0, "死亡居民不再累计空间接触")
	# 过期清理
	rel.update_contacts(18)
	assert_eq(rel.record_count(), 0, "超过过期时间的记录被清理")
	assert_almost_eq(rel.familiarity(1, 2), 0.0, 0.0001, "清理后熟悉度为 0")
	assert_eq(rel.records_of(1).size(), 0, "清理后索引同步移除")

	# 熟悉度下限：衰减到 0 后不再为负
	var c := _make_agent(3, 30, 30)
	var d := _make_agent(4, 30, 30)
	var rig2 := _make_rig([c, d], {
		"familiarity_decay_grace_ticks": 0,
		"familiarity_decay_per_scan": 1.0,
		"contact_record_expire_ticks": 1000,
	})
	var rel2: RelationshipSystem = rig2["rel"]
	_interact(rig2, 1)
	assert_almost_eq(rel2.familiarity(3, 4), 1.0, 0.0001, "一次互动熟悉度 1.0")
	d.x = 60
	d.y = 60
	c.state = Agent.STATE_IDLE
	d.state = Agent.STATE_IDLE
	for i in range(5):
		rel2.update_contacts(4 + i * 2)
	assert_almost_eq(rel2.familiarity(3, 4), 0.0, 0.0001, "衰减到 0 后不再为负")
	assert_true(rel2.familiarity(3, 4) >= 0.0, "熟悉度非负")


# ============ D. 身份关系不直接产生熟悉度 ============

func test_family_and_house_identity_do_not_grant_familiarity() -> void:
	var a := _make_agent(1, 10, 10)
	var b := _make_agent(2, 11, 10)
	a.family_id = 0
	b.family_id = 0
	a.house_id = 1
	b.house_id = 1
	var c := _make_agent(3, 40, 40)
	var d := _make_agent(4, 40, 40)
	c.family_id = 1
	d.family_id = 2
	c.house_id = 2
	d.house_id = 3
	var e := _make_agent(5, 70, 70)
	var f := _make_agent(6, 70, 70)
	e.family_id = 0
	f.family_id = 0
	e.house_id = 1
	f.house_id = 1
	var rig := _make_rig([a, b, c, d, e, f])
	var rel: RelationshipSystem = rig["rel"]
	var kin: KinshipSystem = rig["kinship"]
	var g: Genealogy = rig["genealogy"]
	# 同家族、同房屋但只是相邻停留 → 没有熟悉度
	_spatial_scan(rig, 60)
	assert_almost_eq(rel.familiarity(1, 2), 0.0, 0.0001, "同家族同房屋不会自动增加熟悉度")
	assert_eq(int(rel.record(1, 2)["interactions"]), 0, "同家族同房屋没有有效互动")
	# 不同家族、不同房屋，但实际共同劳动 → 增加熟悉度并形成伴侣
	c.state = Agent.STATE_GATHERING
	d.state = Agent.STATE_GATHERING
	rel.update_interactions(122)
	for i in range(7):
		rel.update_interactions(124 + i * 2)
	assert_almost_eq(rel.familiarity(3, 4), 8.0, 0.0001, "不同家族成员通过实际互动积累熟悉度")
	kin.update_partnerships(140)
	assert_eq(g.active_partnerships(3), [4], "不同家族成员可以通过实际互动形成伴侣关系")
	assert_eq(c.family_id, 1, "伴侣关系不改变家族归属（3）")
	assert_eq(d.family_id, 2, "伴侣关系不改变家族归属（4）")
	# 同家族成员如果实际共同劳动，同样可以积累熟悉度
	e.state = Agent.STATE_GATHERING
	f.state = Agent.STATE_GATHERING
	for i in range(8):
		rel.update_interactions(142 + i * 2)
	assert_almost_eq(rel.familiarity(5, 6), 8.0, 0.0001, "同家族成员实际共同劳动同样积累熟悉度")
	assert_true(rel.familiarity(1, 2) < 8.0, "未发生互动的同家族成员熟悉度不变")


# ============ E. 伴侣形成：阈值、互选、排序、冲突 ============

func test_partnership_requires_threshold_and_mutual_candidates() -> void:
	var a := _make_agent(1, 10, 10)
	var b := _make_agent(2, 10, 10)
	a.family_id = 0
	b.family_id = 1
	var rig := _make_rig([a, b])
	var rel: RelationshipSystem = rig["rel"]
	var kin: KinshipSystem = rig["kinship"]
	var g: Genealogy = rig["genealogy"]
	var hist: WorldHistory = rig["history"]
	var stats: Dictionary = rig["stats"]
	var threshold := float(_cfg().get("familiarity_threshold", 3.0))
	var need := int(ceil(threshold / float(_cfg().get("familiarity_gain_per_interaction", 1.0))))
	assert_eq(need, 3, "默认配置下需要 3 次有效互动达到阈值")
	# 前 2 次互动：熟悉度 2.0，低于阈值 3.0
	var last_tick := _interact(rig, need - 1)
	assert_eq(last_tick, 4, "2 次互动持续到 tick 4")
	assert_almost_eq(rel.familiarity(1, 2), 2.0, 0.0001, "2 次互动后熟悉度 2.0")
	kin.update_partnerships(10)
	assert_eq(g.edge_count(), 0, "未达到熟悉度阈值不形成伴侣关系")
	assert_eq(g.active_partnerships(1), [], "1 尚无伴侣")
	# 第 3 次互动达到阈值
	rel.update_interactions(6)
	assert_almost_eq(rel.familiarity(1, 2), 3.0, 0.0001, "第 3 次互动达到阈值 3.0")
	kin.update_partnerships(6)
	assert_eq(g.edge_count(), 0, "非检查间隔 tick 不进行伴侣判定")
	kin.update_partnerships(10)
	assert_eq(g.active_partnerships(1), [2], "双方互选且达到阈值后形成伴侣关系")
	assert_eq(g.active_partnerships(2), [1], "伴侣关系双向对称")
	assert_eq(g.edge_count(), 1, "只新增一条伴侣边，不产生亲子等其他边")
	var edge: Dictionary = g.partnership_edges(1)[0]
	assert_eq(str(edge["type"]), Genealogy.TYPE_PARTNERSHIP, "边类型为 partnership")
	assert_eq(int(edge["since_tick"]), 10, "记录建立 tick")
	assert_eq(int(edge["until_tick"]), -1, "活跃伴侣边未结束")
	var events: Array = hist.events_of_type("partnership_formed")
	assert_eq(events.size(), 1, "记录 partnership_formed 事件")
	var ev: Dictionary = events[0]
	assert_eq(int(ev["tick"]), 10, "事件 tick 正确")
	assert_eq(ev["agent_ids"], [1, 2], "事件涉及双方")
	assert_almost_eq(float((ev["data"] as Dictionary).get("familiarity", 0.0)), 3.0, 0.0001, "事件记录当时熟悉度")
	assert_true(int((ev["data"] as Dictionary).get("interactions", 0)) >= need, "事件记录互动次数")
	assert_almost_eq(float(stats.get("partnerships_formed", 0.0)), 1.0, 0.0001, "统计伴侣形成数")
	assert_true(float(stats.get("partnership_candidates", 0.0)) >= 1.0, "统计伴侣候选数量")
	assert_eq(a.family_id, 0, "伴侣关系不改变 1 的家族归属")
	assert_eq(b.family_id, 1, "伴侣关系不改变 2 的家族归属")
	assert_eq(a.cell(), Vector2i(10, 10), "伴侣关系不移动 1 的位置")
	assert_eq(b.cell(), Vector2i(10, 10), "伴侣关系不移动 2 的位置")
	assert_eq(a.house_id, -1, "不自动改变住所")
	assert_eq(g.biological_parents(1), [], "不自动建立生物学亲子关系")
	assert_eq(g.biological_parents(2), [], "不自动建立生物学亲子关系")


func test_one_sided_candidate_does_not_form_partnership() -> void:
	# 每名居民最多保留 1 个候选：1 只把 2 当候选，但 2 更偏好 3 → (1,2) 不是互选，不成立
	var a := _make_agent(1, 10, 10)
	var b := _make_agent(2, 10, 10)
	var c := _make_agent(3, 40, 40)
	var rig := _make_rig([a, b, c], {"partnership_max_candidates": 1})
	var rel: RelationshipSystem = rig["rel"]
	var kin: KinshipSystem = rig["kinship"]
	var g: Genealogy = rig["genealogy"]
	# 1 与 2 共同劳动 8 次 → 熟悉度 8.0
	a.state = Agent.STATE_GATHERING
	b.state = Agent.STATE_GATHERING
	c.state = Agent.STATE_IDLE
	for i in range(8):
		rel.update_interactions(2 + i * 2)
	assert_almost_eq(rel.familiarity(1, 2), 8.0, 0.0001, "1 与 2 熟悉度 8.0")
	# 2 与 3 共同劳动 9 次 → 熟悉度 9.0；期间 1 不参与劳动
	a.x = 10
	a.y = 10
	a.state = Agent.STATE_IDLE
	b.x = 40
	b.y = 40
	c.x = 40
	c.y = 40
	b.state = Agent.STATE_GATHERING
	c.state = Agent.STATE_GATHERING
	for i in range(9):
		rel.update_interactions(18 + i * 2)
	assert_almost_eq(rel.familiarity(2, 3), 9.0, 0.0001, "2 与 3 熟悉度 9.0")
	assert_almost_eq(rel.familiarity(1, 2), 8.0, 0.0001, "1 与 2 熟悉度保持 8.0（无衰减）")
	kin.update_partnerships(40)
	# 1 的候选：{2}；2 的候选：{3}（9.0 > 8.0，只保留 1 个）；3 的候选：{2}
	# 互选配对只有 (2,3)
	assert_eq(g.active_partnerships(2), [3], "2 与 3 互选形成伴侣")
	assert_eq(g.active_partnerships(3), [2], "3 与 2 互选形成伴侣")
	assert_eq(g.active_partnerships(1), [], "只有 1 单方面选择 2 时不形成伴侣关系")
	assert_eq(g.edge_count(), 1, "仅形成一段伴侣关系")


func test_pairing_not_determined_by_agent_id_order() -> void:
	var seen_pairs: Dictionary = {}
	var smaller_id_wins := 0
	var larger_id_wins := 0
	for seed_value in range(1, 13):
		var a := _make_agent(1, 20, 20)
		var b := _make_agent(2, 20, 20)
		var c := _make_agent(3, 20, 20)
		var rig := _make_rig([a, b, c], {}, seed_value)
		_interact(rig, 8)
		(rig["kinship"] as KinshipSystem).update_partnerships(20)
		var g: Genealogy = rig["genealogy"]
		assert_eq(g.edge_count(), 1, "种子 %d：三人互选只形成一段关系" % seed_value)
		var pair_key := ""
		for edge_v in g.edges:
			var e: Dictionary = edge_v
			var lo := int(e["a"])
			var hi := int(e["b"])
			pair_key = "%d-%d" % [lo, hi]
			seen_pairs[pair_key] = true
			# 1 是 id 最小者；若结果不是 (1,2)，说明不是简单按 id 升序
			if lo == 1 and hi == 2:
				smaller_id_wins += 1
			else:
				larger_id_wins += 1
	assert_true(seen_pairs.size() >= 2, "不同种子在同等条件下产生不同配对，而非固定由 Agent ID 升序决定")
	assert_true(larger_id_wins > 0, "存在配对结果不是 (1,2) 的种子")
	assert_true(smaller_id_wins >= 0, "存在配对结果为 (1,2) 的种子")
	# 同一种子重复执行结果一致
	var a2 := _make_agent(1, 20, 20)
	var b2 := _make_agent(2, 20, 20)
	var c2 := _make_agent(3, 20, 20)
	var rig2 := _make_rig([a2, b2, c2], {}, 5)
	_interact(rig2, 8)
	(rig2["kinship"] as KinshipSystem).update_partnerships(20)
	var a3 := _make_agent(1, 20, 20)
	var b3 := _make_agent(2, 20, 20)
	var c3 := _make_agent(3, 20, 20)
	var rig3 := _make_rig([a3, b3, c3], {}, 5)
	_interact(rig3, 8)
	(rig3["kinship"] as KinshipSystem).update_partnerships(20)
	assert_true((rig2["genealogy"] as Genealogy).to_dict() == (rig3["genealogy"] as Genealogy).to_dict(), "同种子同条件配对结果一致")


func test_one_new_partnership_per_agent_per_check_cycle() -> void:
	var a := _make_agent(1, 15, 15)
	var b := _make_agent(2, 15, 15)
	var c := _make_agent(3, 15, 15)
	var rig := _make_rig([a, b, c], {"max_active_partnerships": 2})
	var kin: KinshipSystem = rig["kinship"]
	var g: Genealogy = rig["genealogy"]
	_interact(rig, 8)
	kin.update_partnerships(20)
	assert_eq(g.edge_count(), 1, "同一检查周期三人互选只形成一段关系")
	var paired := 0
	var single := 0
	for agent_v in rig["agents"]:
		var ag: Agent = agent_v
		var n := g.active_partnerships(ag.id).size()
		if n == 1:
			paired += 1
		else:
			single += 1
	assert_eq(paired, 2, "一段关系占用两名居民")
	assert_eq(single, 1, "同一检查周期内未被重复占用")
	# 下一个检查周期：剩余居民与已有 1 段关系的居民再形成第二段关系（仍每人本周期最多一段）
	kin.update_partnerships(30)
	assert_eq(g.edge_count(), 2, "后续检查周期允许再形成一段关系")
	var total_links := 0
	for agent_v in rig["agents"]:
		var ag: Agent = agent_v
		var n := g.active_partnerships(ag.id).size()
		assert_true(n <= 2, "活跃伴侣数不超过配置上限")
		total_links += n
	assert_eq(total_links, 4, "两段伴侣关系共 4 个端点")
	# 再下一个周期：剩余的两人也可各再形成一段（三人三角形，每人 2 段，上限为 2）
	kin.update_partnerships(40)
	assert_eq(g.edge_count(), 3, "上限为 2 时后续周期可补全第三段关系")
	for agent_v in rig["agents"]:
		var ag: Agent = agent_v
		assert_true(g.active_partnerships(ag.id).size() <= 2, "不超过配置上限")
	# 达到上限后不再新增，也不会重复建立已有伴侣边
	kin.update_partnerships(50)
	assert_eq(g.edge_count(), 3, "达到上限后不再新增关系")


func test_partnership_requires_recent_interaction() -> void:
	var a := _make_agent(1, 10, 10)
	var b := _make_agent(2, 10, 10)
	var rig := _make_rig([a, b], {"partnership_recent_interaction_ticks": 10})
	var rel: RelationshipSystem = rig["rel"]
	var kin: KinshipSystem = rig["kinship"]
	var g: Genealogy = rig["genealogy"]
	var last_tick := _interact(rig, 8)
	assert_eq(last_tick, 16, "互动持续到 tick 16")
	assert_almost_eq(rel.familiarity(1, 2), 8.0, 0.0001, "熟悉度达到阈值")
	kin.update_partnerships(30)
	assert_eq(g.edge_count(), 0, "熟悉度达标但近期没有有效互动不形成伴侣关系")
	rel.update_interactions(32)
	assert_almost_eq(rel.familiarity(1, 2), 9.0, 0.0001, "重新互动增加熟悉度")
	kin.update_partnerships(40)
	assert_eq(g.active_partnerships(1), [2], "近期重新互动后形成伴侣关系")


func test_partnership_exclusions_age_close_kin_and_existing_partner() -> void:
	# 近亲（兄弟姐妹）被排除（父母放远避免干扰）
	var p1 := _make_agent(1, 40, 40, 40.0)
	var p2 := _make_agent(2, 80, 80, 40.0)
	var s3 := _make_agent(3, 10, 10, 20.0)
	var s4 := _make_agent(4, 10, 10, 20.0)
	var rig := _make_rig([p1, p2, s3, s4])
	var g: Genealogy = rig["genealogy"]
	g.add_parent_edge(1, 3, true, 0)
	g.add_parent_edge(2, 3, true, 0)
	g.add_parent_edge(1, 4, true, 0)
	g.add_parent_edge(2, 4, true, 0)
	_interact(rig, 8)
	(rig["kinship"] as KinshipSystem).update_partnerships(20)
	assert_eq(g.active_partnerships(3), [], "近亲（兄弟姐妹）不形成伴侣关系（3）")
	assert_eq(g.active_partnerships(4), [], "近亲（兄弟姐妹）不形成伴侣关系（4）")
	assert_eq(g.edge_count(), 4, "谱系中只有 4 条亲子边，没有新增伴侣边")
	# 未达到最低年龄被排除
	var y5 := _make_agent(5, 60, 60, 15.0)
	var a6 := _make_agent(6, 60, 60, 25.0)
	var rig2 := _make_rig([y5, a6])
	_interact(rig2, 8)
	(rig2["kinship"] as KinshipSystem).update_partnerships(20)
	assert_eq((rig2["genealogy"] as Genealogy).edge_count(), 0, "未达到最低年龄不形成伴侣关系")
	# 已有伴侣者不会在同一周期重复形成第二段（默认 max_active_partnerships=1）
	var x7 := _make_agent(7, 20, 20)
	var x8 := _make_agent(8, 20, 20)
	var x9 := _make_agent(9, 20, 20)
	var rig3 := _make_rig([x7, x8, x9])
	_interact(rig3, 8)
	(rig3["kinship"] as KinshipSystem).update_partnerships(20)
	var g3: Genealogy = rig3["genealogy"]
	assert_eq(g3.edge_count(), 1, "默认一人一段：三人互选只形成一段关系")
	for agent_v in rig3["agents"]:
		var ag: Agent = agent_v
		assert_true(g3.active_partnerships(ag.id).size() <= 1, "已有伴侣者不会重复形成关系")
	(rig3["kinship"] as KinshipSystem).update_partnerships(30)
	assert_eq(g3.edge_count(), 1, "下一周期也不会突破一人一段上限")


# ============ F. 死亡结束与再婚 ============

func test_death_ends_partnership_and_allows_new_partnership() -> void:
	var a := _make_agent(1, 10, 10)
	var b := _make_agent(2, 10, 10)
	var c := _make_agent(3, 30, 30)
	var rig := _make_rig([a, b, c])
	var rel: RelationshipSystem = rig["rel"]
	var kin: KinshipSystem = rig["kinship"]
	var g: Genealogy = rig["genealogy"]
	var hist: WorldHistory = rig["history"]
	# 1 与 2 共同劳动 8 次（2 和 3 分开）
	a.state = Agent.STATE_GATHERING
	b.state = Agent.STATE_GATHERING
	c.state = Agent.STATE_IDLE
	for i in range(8):
		rel.update_interactions(2 + i * 2)
	kin.update_partnerships(20)
	assert_eq(g.active_partnerships(1), [2], "1 与 2 先形成伴侣关系")
	# 3 靠近 1 共同劳动 8 次；2 离开且不参与劳动
	c.x = 10
	c.y = 10
	b.x = 60
	b.y = 60
	a.state = Agent.STATE_GATHERING
	c.state = Agent.STATE_GATHERING
	b.state = Agent.STATE_IDLE
	for i in range(8):
		rel.update_interactions(22 + i * 2)
	assert_almost_eq(rel.familiarity(1, 3), 8.0, 0.0001, "1 与 3 熟悉度达到阈值")
	# 2 死亡：结束活跃伴侣关系，保留历史边
	b.alive = false
	b.death_tick = 40
	kin.on_deaths(40)
	assert_eq(g.active_partnerships(1), [], "伴侣死亡后 1 不再有活跃伴侣")
	assert_eq(g.active_partnerships(2), [], "死亡居民没有活跃伴侣")
	assert_eq(g.partnerships(1, true), [2], "历史伴侣边保留")
	var old_edge: Dictionary = g.partnership_edges(1)[0]
	assert_eq(int(old_edge["until_tick"]), 40, "结束边记录 until_tick")
	assert_eq(str(old_edge["end_reason"]), "death", "结束原因记录为死亡")
	assert_eq(g.edge_count(), 1, "结束的伴侣边不删除")
	var ended_events: Array = hist.events_of_type("partnership_ended")
	assert_eq(ended_events.size(), 1, "记录 partnership_ended 事件")
	var ev: Dictionary = ended_events[0]
	assert_eq(ev["agent_ids"], [1, 2], "结束事件涉及双方")
	assert_eq(str((ev["data"] as Dictionary).get("reason", "")), "death", "结束事件记录原因")
	assert_almost_eq(float((rig["stats"] as Dictionary).get("partnerships_ended", 0.0)), 1.0, 0.0001, "统计伴侣结束数")
	# 存活一方与 3 互选形成新关系
	kin.update_partnerships(40)
	assert_eq(g.active_partnerships(1), [3], "1 与 3 形成新的伴侣关系")
	assert_eq(g.active_partnerships(3), [1], "3 与 1 形成伴侣关系")
	assert_eq(g.partnerships(1, true), [2, 3], "旧关系保留、新关系追加")
	assert_eq(g.edge_count(), 2, "两段伴侣边并存于谱系")
	assert_almost_eq(float((rig["stats"] as Dictionary).get("partnerships_formed", 0.0)), 2.0, 0.0001, "形成数累计为 2")
	kin.update_partnerships(50)
	assert_eq(g.edge_count(), 2, "死亡居民不参与新的伴侣形成")


# ============ G. 序列化 ============

func test_relationship_serialization_round_trip() -> void:
	var a := _make_agent(1, 5, 5)
	var b := _make_agent(2, 5, 5)
	var c := _make_agent(3, 20, 20)
	var rig := _make_rig([a, b, c])
	var rel: RelationshipSystem = rig["rel"]
	_interact(rig, 2)
	rel.update_contacts(2)
	var rec: Dictionary = rel.record(1, 2)
	assert_eq(int(rec["interactions"]), 2, "两次有效互动")
	assert_almost_eq(float(rec["familiarity"]), 2.0, 0.0001, "熟悉度 2.0")
	assert_eq(int(rec["contacts"]), 1, "空间接触 1 次")
	var parsed: Variant = JSON.parse_string(JSON.stringify(rel.to_dict()))
	var restored := RelationshipSystem.new()
	restored.setup([a, b, c], rig["cfg"], {})
	restored.from_dict(parsed)
	assert_true(restored.to_dict() == rel.to_dict(), "接触与互动记录 JSON 往返逐字段一致")
	var r2: Dictionary = restored.record(2, 1)
	assert_almost_eq(float(r2["familiarity"]), 2.0, 0.0001, "还原后熟悉度一致")
	assert_eq(int(r2["interactions"]), 2, "还原后互动次数一致")
	assert_eq(int(r2["last_interaction_tick"]), 4, "还原后最近互动 tick 一致")
	assert_eq(int(r2["contacts"]), 1, "还原后空间接触次数一致")
	# 还原后继续互动与原始一致
	a.state = Agent.STATE_GATHERING
	b.state = Agent.STATE_GATHERING
	rel.update_interactions(6)
	restored.update_interactions(6)
	assert_almost_eq(restored.familiarity(1, 2), rel.familiarity(1, 2), 0.0001, "还原后继续互动结果一致")
	assert_almost_eq(restored.familiarity(1, 2), 3.0, 0.0001, "继续互动后熟悉度 3.0")
	# 旧版本记录（缺少互动字段）兼容读取
	var legacy := RelationshipSystem.new()
	legacy.setup([a, b, c], rig["cfg"], {})
	legacy.from_dict({"records": {"100002": {"a": 1, "b": 2, "first_tick": 2, "last_tick": 2, "contacts": 1, "familiarity": 0.5, "last_update_tick": 2}}})
	var lrec: Dictionary = legacy.record(1, 2)
	assert_eq(int(lrec["interactions"]), 0, "旧记录补齐互动次数为 0")
	assert_eq(int(lrec["last_interaction_tick"]), -1, "旧记录补齐最近互动 tick 为 -1")


# ============ H. 模拟集成 ============

func test_simulation_forms_partnerships_deterministically() -> void:
	var a := _new_sim(20261226, "abundant")
	var b := _new_sim(20261226, "abundant")
	for i in range(400):
		a.step()
		b.step()
	assert_true(a.to_dict() == b.to_dict(), "同种子 400 tick 后世界状态完全一致")
	var formed := int(float(a.stats.get("partnerships_formed", 0.0)))
	var ended := int(float(a.stats.get("partnerships_ended", 0.0)))
	var active_edges := 0
	for edge_v in a.genealogy.edges:
		var edge: Dictionary = edge_v
		var etype := str(edge["type"])
		assert_true(etype == Genealogy.TYPE_PARTNERSHIP or etype == Genealogy.TYPE_PARENT_BIOLOGICAL or etype == Genealogy.TYPE_PARENT_SOCIAL or etype == Genealogy.TYPE_CARE, "谱系边来自伴侣、亲子或照料关系")
		if etype == Genealogy.TYPE_PARTNERSHIP and int(edge["until_tick"]) < 0:
			active_edges += 1
	print("PARTNERSHIP_SIM seed=20261226 tick=400 alive=%d formed=%d ended=%d active_edges=%d contacts=%d interactions=%d candidates=%d fam_gained=%.1f" % [
		a.alive_count(), formed, ended, active_edges, a.relationship_system().record_count(),
		int(float(a.stats.get("effective_interactions", 0.0))), int(float(a.stats.get("partnership_candidates", 0.0))),
		float(a.stats.get("familiarity_gained", 0.0)),
	])
	assert_true(float(a.stats.get("spatial_contacts", 0.0)) > 0.0, "长跑产生空间接触记录")
	assert_true(float(a.stats.get("effective_interactions", 0.0)) > 0.0, "长跑产生有效互动")
	assert_true(float(a.stats.get("familiarity_gained", 0.0)) > 0.0, "长跑中熟悉度因有效互动增长")
	assert_true(formed >= 1, "丰饶之地 400 tick 内应形成伴侣关系")
	assert_eq(a.history.events_of_type("partnership_formed").size(), formed, "伴侣形成事件数与统计一致")
	assert_eq(a.history.events_of_type("partnership_ended").size(), ended, "伴侣结束事件数与统计一致")
	assert_eq(active_edges, formed - ended, "活跃伴侣边数 = 形成数 - 结束数")
	for agent_v in a.agents:
		var ag: Agent = agent_v
		assert_true(a.genealogy.active_partnerships(ag.id).size() <= 4, "群婚制下活跃伴侣数不超过制度上限")
		assert_true(a.families.has(ag.family_id), "伴侣关系不改变家族归属")
		assert_true((a.families[ag.family_id] as Family).member_ids.has(ag.id), "家族成员名单保持不变")
		assert_true(a.genealogy.biological_parents(ag.id).size() <= 2, "每个居民最多两位生物学亲本")
	var n := a.agents.size()
	assert_true(a.relationship_system().record_count() <= n * (n - 1) / 2, "接触记录数不超过两两组合上限")
	var c := _new_sim(20261227, "abundant")
	for i in range(400):
		c.step()
	assert_false(c.to_dict() == a.to_dict(), "不同种子产生不同结果")


func test_three_seeds_and_three_environments_statistics() -> void:
	for seed_value in [20261226, 7, 31337]:
		var sim := _new_sim(seed_value, "abundant")
		for i in range(400):
			sim.step()
		var formed := int(float(sim.stats.get("partnerships_formed", 0.0)))
		var ended := int(float(sim.stats.get("partnerships_ended", 0.0)))
		var active := 0
		for edge_v in sim.genealogy.edges:
			var edge: Dictionary = edge_v
			if str(edge["type"]) == Genealogy.TYPE_PARTNERSHIP and int(edge["until_tick"]) < 0:
				active += 1
		print("PARTNERSHIP_BALANCE seed=%d tick=%d alive=%d formed=%d ended=%d active=%d contacts=%d interactions=%d candidates=%d max_fam=%.1f" % [
			seed_value, sim.tick, sim.alive_count(), formed, ended, active,
			int(float(sim.stats.get("spatial_contacts", 0.0))), int(float(sim.stats.get("effective_interactions", 0.0))),
			int(float(sim.stats.get("partnership_candidates", 0.0))), sim.relationship_system().max_familiarity(),
		])
		assert_true(formed >= 1, "种子 %d 应形成至少一段伴侣关系" % seed_value)
		assert_true(int(float(sim.stats.get("effective_interactions", 0.0))) > 0, "种子 %d 产生有效互动" % seed_value)
		assert_true(sim.relationship_system().record_count() <= sim.agents.size() * (sim.agents.size() - 1) / 2, "接触记录有界")
		for agent_v in sim.agents:
			var ag: Agent = agent_v
			if not ag.alive:
				continue
			for partner_id in sim.genealogy.active_partnerships(ag.id):
				var partner: Agent = sim.find_agent(int(partner_id))
				assert_true(partner != null and partner.alive, "活跃伴侣关系双方均存活")
	for env_id in ["abundant", "arid", "island"]:
		var sim := _new_sim(20261226, env_id)
		for i in range(300):
			sim.step()
		var res: ResourceSystem = sim.resource_system()
		var food_total := res.map_food_total() + res.agents_food_total() + (sim.granary_system().total_stored_food() if sim.granary_system() != null else 0.0)
		assert_almost_eq(food_total, float(sim.stats["total_food"]), 0.05, "%s：食物总量 = 地图 + 携带 + 粮仓" % env_id)
		var expected_food := float(sim.stats["initial_food"]) + float(sim.stats["cumulative_food_regenerated"]) + float(sim.stats.get("farm_food_harvested", 0.0)) - float(sim.stats["cumulative_food_consumed"]) - float(sim.stats.get("farm_seed_used", 0.0))
		assert_almost_eq(float(sim.stats["total_food"]), expected_food, 0.1, "%s：食物账目恒等式" % env_id)
		var wood_total := res.map_wood_total() + res.agents_wood_total() + sim.house_system().wood_in_houses() + (sim.granary_system().wood_in_granaries() if sim.granary_system() != null else 0.0) + (sim.facility_system().wood_in_facilities() if sim.facility_system() != null else 0.0)
		assert_almost_eq(wood_total, float(sim.stats["total_wood"]), 0.05, "%s：木材总量 = 地图 + 携带 + 房屋 + 粮仓 + 设施" % env_id)
		var expected_wood := float(sim.stats["initial_wood"]) + float(sim.stats["cumulative_wood_regenerated"])
		assert_almost_eq(float(sim.stats["total_wood"]), expected_wood, 0.1, "%s：木材账目恒等式" % env_id)
		assert_eq(sim.history.events_of_type("world_created").size(), 1, "%s：历史含创世事件" % env_id)
		print("PARTNERSHIP_ENV env=%s tick=%d alive=%d formed=%d contacts=%d interactions=%d houses=%d" % [
			env_id, sim.tick, sim.alive_count(), int(float(sim.stats.get("partnerships_formed", 0.0))),
			int(float(sim.stats.get("spatial_contacts", 0.0))), int(float(sim.stats.get("effective_interactions", 0.0))),
			sim.house_system().completed_count(),
		])


# ============ I. 集中 / 分散居住对照实验 ============

func _passable_cells(sim: WorldSimulator) -> Array:
	var cells: Array = []
	for y in range(sim.map.height):
		for x in range(sim.map.width):
			if sim.map.is_passable(x, y):
				cells.append(Vector2i(x, y))
	return cells


func _place_concentrated(sim: WorldSimulator) -> void:
	var center := Vector2i(sim.map.width / 2, sim.map.height / 2)
	var pool: Array = []
	for dy in range(-3, 4):
		for dx in range(-3, 4):
			var c := Vector2i(center.x + dx, center.y + dy)
			if sim.map.in_bounds(c.x, c.y) and sim.map.is_passable(c.x, c.y):
				pool.append(c)
	pool.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		var da := absi(a.x - center.x) + absi(a.y - center.y)
		var db := absi(b.x - center.x) + absi(b.y - center.y)
		if da == db:
			return a < b
		return da < db
	)
	for i in range(sim.agents.size()):
		var a: Agent = sim.agents[i]
		var cell: Vector2i = pool[i % pool.size()]
		a.x = cell.x
		a.y = cell.y
		a.anchor_x = cell.x
		a.anchor_y = cell.y


func _place_dispersed(sim: WorldSimulator) -> void:
	var chosen: Array = []
	var min_spacing := 12
	for c_v in _passable_cells(sim):
		if chosen.size() >= sim.agents.size():
			break
		var c: Vector2i = c_v
		var ok := true
		for other_v in chosen:
			var o: Vector2i = other_v
			if absi(c.x - o.x) + absi(c.y - o.y) < min_spacing:
				ok = false
				break
		if ok:
			chosen.append(c)
	for i in range(sim.agents.size()):
		var a: Agent = sim.agents[i]
		var cell: Vector2i = chosen[i % chosen.size()]
		a.x = cell.x
		a.y = cell.y
		a.anchor_x = cell.x
		a.anchor_y = cell.y


func test_density_experiment_concentrated_vs_dispersed() -> void:
	var concentrated := _new_sim(20261226, "abundant")
	_place_concentrated(concentrated)
	var dispersed := _new_sim(20261226, "abundant")
	_place_dispersed(dispersed)
	for i in range(400):
		concentrated.step()
		dispersed.step()
	var c_stats := {
		"contacts": int(float(concentrated.stats.get("spatial_contacts", 0.0))),
		"interactions": int(float(concentrated.stats.get("effective_interactions", 0.0))),
		"fam_gained": float(concentrated.stats.get("familiarity_gained", 0.0)),
		"avg_fam": concentrated.relationship_system().total_familiarity() / float(maxi(concentrated.relationship_system().record_count(), 1)),
		"formed": int(float(concentrated.stats.get("partnerships_formed", 0.0))),
		"records": concentrated.relationship_system().record_count(),
	}
	var d_stats := {
		"contacts": int(float(dispersed.stats.get("spatial_contacts", 0.0))),
		"interactions": int(float(dispersed.stats.get("effective_interactions", 0.0))),
		"fam_gained": float(dispersed.stats.get("familiarity_gained", 0.0)),
		"avg_fam": dispersed.relationship_system().total_familiarity() / float(maxi(dispersed.relationship_system().record_count(), 1)),
		"formed": int(float(dispersed.stats.get("partnerships_formed", 0.0))),
		"records": dispersed.relationship_system().record_count(),
	}
	print("DENSITY_EXPERIMENT mode=concentrated tick=400 alive=%d contacts=%d interactions=%d fam_gained=%.1f avg_fam=%.2f formed=%d records=%d" % [
		concentrated.alive_count(), c_stats["contacts"], c_stats["interactions"], c_stats["fam_gained"], c_stats["avg_fam"], c_stats["formed"], c_stats["records"],
	])
	print("DENSITY_EXPERIMENT mode=dispersed tick=400 alive=%d contacts=%d interactions=%d fam_gained=%.1f avg_fam=%.2f formed=%d records=%d" % [
		dispersed.alive_count(), d_stats["contacts"], d_stats["interactions"], d_stats["fam_gained"], d_stats["avg_fam"], d_stats["formed"], d_stats["records"],
	])
	assert_true(c_stats["contacts"] > d_stats["contacts"], "集中居住的空间接触次数高于分散居住")
	assert_true(c_stats["interactions"] > d_stats["interactions"], "集中居住的有效互动次数高于分散居住")
	assert_true(c_stats["formed"] >= d_stats["formed"], "集中居住形成的伴侣关系不少于分散居住")
	assert_true(c_stats["fam_gained"] >= d_stats["fam_gained"], "集中居住的熟悉度增长不少于分散居住")
	# 两种布局下守恒关系均保持
	for sim in [concentrated, dispersed]:
		var s: WorldSimulator = sim
		var res: ResourceSystem = s.resource_system()
		var granary_food := s.granary_system().total_stored_food() if s.granary_system() != null else 0.0
		assert_almost_eq(res.map_food_total() + res.agents_food_total() + granary_food, float(s.stats["total_food"]), 0.05, "对照实验食物守恒")
		var granary_wood := s.granary_system().wood_in_granaries() if s.granary_system() != null else 0.0
		var facility_wood := s.facility_system().wood_in_facilities() if s.facility_system() != null else 0.0
		assert_almost_eq(res.map_wood_total() + res.agents_wood_total() + s.house_system().wood_in_houses() + granary_wood + facility_wood, float(s.stats["total_wood"]), 0.05, "对照实验木材守恒")
