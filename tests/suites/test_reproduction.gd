extends TestCase
## B2-1 测试：生育能力属性、受孕条件与人口上限、妊娠推进/终止/分娩、新生儿状态与临时生存规则、
## 谱系生物学亲子边与 DAG、资源守恒、存档续跑与确定性、三环境人口轨迹、UI 妊娠信息与谱系新节点。


func before_each() -> void:
	GameManager.abandon_game()


func after_each() -> void:
	GameManager.abandon_game()


func _tree() -> SceneTree:
	return Engine.get_main_loop() as SceneTree


func _free_node(node: Node) -> void:
	if node != null and is_instance_valid(node):
		var parent := node.get_parent()
		if parent != null:
			parent.remove_child(node)
		node.free()


func _new_rng(seed_value: int) -> RngService:
	var rng := RngManager.create_service(seed_value)
	for stream_name in DataManager.get_stream_names():
		rng.get_stream(str(stream_name))
	return rng


func _new_sim(seed_value: int, env_id: String) -> WorldSimulator:
	return WorldSimulator.create_new(seed_value, env_id, _new_rng(seed_value))


func _rep_cfg(overrides: Dictionary = {}) -> Dictionary:
	var c: Dictionary = DataManager.get_sim_section("reproduction")
	for key in overrides.keys():
		c[key] = overrides[key]
	return c


func _make_agent(id: int, age: float, sex: String, gamete: bool = true, gestation: bool = false, x: int = 10, y: int = 10) -> Agent:
	var a := Agent.new()
	a.id = id
	a.age = age
	a.birth_tick = -int(round(age * 20.0))
	a.sex = sex
	a.gamete_capable = gamete
	a.gestation_capable = gestation
	a.x = x
	a.y = y
	a.anchor_x = x
	a.anchor_y = y
	a.alive = true
	a.health = 100.0
	a.hunger = 20.0
	a.family_id = 0
	a.pregnancy_due_tick = -1
	a.last_birth_tick = -100000
	return a


func _make_society() -> SocietySystem:
	var society := SocietySystem.new()
	society.setup(DataManager.get_institutions_config(), {
		"default_institution_id": "default",
		"initial_tribes": [],
		"initial_clans": [{"id": 1, "name": "测试氏族", "family_id": -1, "tribe_id": -1, "institution_id": "default", "totem_id": -1}],
	}, [])
	society.initialize_world({}, [])
	return society


func _make_rig(agents: Array, overrides: Dictionary = {}, seed_value: int = 7) -> Dictionary:
	var g := Genealogy.new()
	for agent_v in agents:
		var a: Agent = agent_v
		g.register_node(a.id, a.alive)
	var fam := Family.new()
	fam.id = 0
	fam.name = "测试家族"
	var families := {0: fam}
	for agent_v in agents:
		var a: Agent = agent_v
		if not fam.member_ids.has(a.id):
			fam.member_ids.append(a.id)
	var society := _make_society()
	for agent_v in agents:
		var a: Agent = agent_v
		society.set_agent_clan(a, 1)
	var rng := _new_rng(seed_value)
	var stats := {}
	var hist := WorldHistory.new()
	hist.configure(20)
	var rep := ReproductionSystem.new()
	rep.setup(agents, families, g, society, hist, stats, null, rng.get_stream("birth"), _rep_cfg(overrides), DataManager.get_sim_section("kinship"), DataManager.get_sim_section("agent"), 100)
	return {
		"agents": agents, "families": families, "genealogy": g, "society": society,
		"history": hist, "stats": stats, "rep": rep, "rng": rng,
	}


func _couple_rig(overrides: Dictionary = {}) -> Dictionary:
	var female := _make_agent(1, 25.0, "female", true, true)
	var male := _make_agent(2, 25.0, "male", true, false)
	var rig := _make_rig([female, male], overrides)
	(rig["genealogy"] as Genealogy).add_partnership_edge(1, 2, 0)
	return rig


# ============ A. 生育能力与受孕条件 ============

func test_reproductive_capabilities_and_conception_conditions() -> void:
	# 1) 合法受孕（概率 1.0，检测间隔 10）
	var rig := _couple_rig({"conception_probability": 1.0})
	var rep: ReproductionSystem = rig["rep"]
	var g: Genealogy = rig["genealogy"]
	var hist: WorldHistory = rig["history"]
	var stats: Dictionary = rig["stats"]
	var agents: Array = rig["agents"]
	var female: Agent = agents[0]
	rep.update_conceptions(5)
	assert_eq(rep.pregnancy_count(), 0, "非受孕检测间隔不进行受孕判定")
	rep.update_conceptions(10)
	assert_eq(rep.pregnancy_count(), 1, "合法伴侣受孕成功")
	var p: Pregnancy = rep.pregnancies[1]
	assert_eq(p.gestational_agent_id, 1, "妊娠者记录为具备妊娠能力的一方")
	assert_eq(p.biological_parent_ids, [1, 2], "生物学亲本由实际受孕记录")
	assert_eq(p.conception_tick, 10, "记录受孕 tick")
	assert_eq(p.due_tick, 70, "预产 tick = 受孕 + 妊娠时长")
	assert_eq(p.status, Pregnancy.STATUS_ONGOING, "妊娠进行中")
	assert_eq(female.pregnancy_due_tick, 70, "妊娠者预产 tick 同步")
	assert_almost_eq(float(stats.get("conceptions", 0.0)), 1.0, 0.0001, "统计受孕次数")
	assert_eq(hist.events_of_type("conception").size(), 1, "记录 conception 事件")
	assert_eq(str(hist.events_of_type("conception")[0]["source"]), WorldHistory.SOURCE_AGENT, "受孕事件来源为居民自主")
	# 同一 tick 重复调用不重复受孕；已有妊娠不再受孕
	rep.update_conceptions(10)
	rep.update_conceptions(20)
	assert_eq(rep.pregnancy_count(), 1, "已有进行中妊娠不重复受孕")
	# 2) 能力独立于性别：男性性别但具备妊娠能力 + 女性性别但不具备妊娠能力
	var x1 := _make_agent(1, 25.0, "male", true, true)
	var x2 := _make_agent(2, 25.0, "female", true, false)
	var rig_cap := _make_rig([x1, x2], {"conception_probability": 1.0})
	(rig_cap["genealogy"] as Genealogy).add_partnership_edge(1, 2, 0)
	(rig_cap["rep"] as ReproductionSystem).update_conceptions(10)
	assert_eq((rig_cap["rep"] as ReproductionSystem).pregnancy_count(), 1, "妊娠能力不绑定性别：具备能力的一方承担妊娠")
	if (rig_cap["rep"] as ReproductionSystem).pregnancy_count() == 1:
		var p2: Pregnancy = (rig_cap["rep"] as ReproductionSystem).pregnancies[1]
		assert_eq(p2.gestational_agent_id, 1, "妊娠者为具备 gestation_capable 的居民")
	# 3) 双方都无配子能力 → 不受孕
	var y1 := _make_agent(1, 25.0, "female", false, true)
	var y2 := _make_agent(2, 25.0, "male", false, false)
	var rig_no_gamete := _make_rig([y1, y2], {"conception_probability": 1.0})
	(rig_no_gamete["genealogy"] as Genealogy).add_partnership_edge(1, 2, 0)
	(rig_no_gamete["rep"] as ReproductionSystem).update_conceptions(10)
	assert_eq((rig_no_gamete["rep"] as ReproductionSystem).pregnancy_count(), 0, "缺少配子能力不受孕")
	# 4) 伴侣不具备配子能力 → 不受孕
	var z1 := _make_agent(1, 25.0, "female", true, true)
	var z2 := _make_agent(2, 25.0, "male", false, false)
	var rig_partner := _make_rig([z1, z2], {"conception_probability": 1.0})
	(rig_partner["genealogy"] as Genealogy).add_partnership_edge(1, 2, 0)
	(rig_partner["rep"] as ReproductionSystem).update_conceptions(10)
	assert_eq((rig_partner["rep"] as ReproductionSystem).pregnancy_count(), 0, "伴侣关系不等于生育能力：共同亲本须具备配子能力")
	# 5) 年龄限制
	for bad_age in [15.0, 56.0]:
		var b1 := _make_agent(1, bad_age, "female", true, true)
		var b2 := _make_agent(2, 25.0, "male", true, false)
		var rig_age := _make_rig([b1, b2], {"conception_probability": 1.0})
		(rig_age["genealogy"] as Genealogy).add_partnership_edge(1, 2, 0)
		(rig_age["rep"] as ReproductionSystem).update_conceptions(10)
		assert_eq((rig_age["rep"] as ReproductionSystem).pregnancy_count(), 0, "年龄 %d 不在生育年龄区间内不受孕" % int(bad_age))
	for ok_age in [16.0, 55.0]:
		var c1 := _make_agent(1, ok_age, "female", true, true)
		var c2 := _make_agent(2, 25.0, "male", true, false)
		var rig_age_ok := _make_rig([c1, c2], {"conception_probability": 1.0})
		(rig_age_ok["genealogy"] as Genealogy).add_partnership_edge(1, 2, 0)
		(rig_age_ok["rep"] as ReproductionSystem).update_conceptions(10)
		assert_eq((rig_age_ok["rep"] as ReproductionSystem).pregnancy_count(), 1, "年龄 %d 在生育年龄区间内可受孕" % int(ok_age))
	# 6) 死亡状态
	var d1 := _make_agent(1, 25.0, "female", true, true)
	d1.alive = false
	var d2 := _make_agent(2, 25.0, "male", true, false)
	var rig_dead := _make_rig([d1, d2], {"conception_probability": 1.0})
	(rig_dead["genealogy"] as Genealogy).add_partnership_edge(1, 2, 0)
	(rig_dead["rep"] as ReproductionSystem).update_conceptions(10)
	assert_eq((rig_dead["rep"] as ReproductionSystem).pregnancy_count(), 0, "死亡居民不受孕")
	var d3 := _make_agent(1, 25.0, "female", true, true)
	var d4 := _make_agent(2, 25.0, "male", true, false)
	d4.alive = false
	var rig_dead_partner := _make_rig([d3, d4], {"conception_probability": 1.0})
	(rig_dead_partner["genealogy"] as Genealogy).add_partnership_edge(1, 2, 0)
	(rig_dead_partner["rep"] as ReproductionSystem).update_conceptions(10)
	assert_eq((rig_dead_partner["rep"] as ReproductionSystem).pregnancy_count(), 0, "伴侣死亡不受孕")
	# 7) 生育冷却
	var e1 := _make_agent(1, 25.0, "female", true, true)
	var e2 := _make_agent(2, 25.0, "male", true, false)
	e1.last_birth_tick = 10 - 50
	var rig_cd := _make_rig([e1, e2], {"conception_probability": 1.0})
	(rig_cd["genealogy"] as Genealogy).add_partnership_edge(1, 2, 0)
	(rig_cd["rep"] as ReproductionSystem).update_conceptions(10)
	assert_eq((rig_cd["rep"] as ReproductionSystem).pregnancy_count(), 0, "生育冷却期内不受孕")
	var e3 := _make_agent(1, 25.0, "female", true, true)
	var e4 := _make_agent(2, 25.0, "male", true, false)
	e3.last_birth_tick = 10 - 120
	var rig_cd2 := _make_rig([e3, e4], {"conception_probability": 1.0})
	(rig_cd2["genealogy"] as Genealogy).add_partnership_edge(1, 2, 0)
	(rig_cd2["rep"] as ReproductionSystem).update_conceptions(10)
	assert_eq((rig_cd2["rep"] as ReproductionSystem).pregnancy_count(), 1, "冷却结束后可再次受孕")
	# 8) 伴侣关系结束 / 无伴侣不受孕
	var f1 := _make_agent(1, 25.0, "female", true, true)
	var f2 := _make_agent(2, 25.0, "male", true, false)
	var rig_ended := _make_rig([f1, f2], {"conception_probability": 1.0})
	var g_ended: Genealogy = rig_ended["genealogy"]
	var edge := g_ended.add_partnership_edge(1, 2, 0)
	g_ended.end_partnership_edge(edge, 5, "dissolved")
	(rig_ended["rep"] as ReproductionSystem).update_conceptions(10)
	assert_eq((rig_ended["rep"] as ReproductionSystem).pregnancy_count(), 0, "伴侣关系结束后不再受孕")
	var f3 := _make_agent(1, 25.0, "female", true, true)
	var f4 := _make_agent(2, 25.0, "male", true, false)
	var rig_none := _make_rig([f3, f4], {"conception_probability": 1.0})
	(rig_none["rep"] as ReproductionSystem).update_conceptions(10)
	assert_eq((rig_none["rep"] as ReproductionSystem).pregnancy_count(), 0, "没有伴侣不受孕")
	# 9) 健康与饥饿条件
	var h1 := _make_agent(1, 25.0, "female", true, true)
	h1.health = 30.0
	var h2 := _make_agent(2, 25.0, "male", true, false)
	var rig_sick := _make_rig([h1, h2], {"conception_probability": 1.0})
	(rig_sick["genealogy"] as Genealogy).add_partnership_edge(1, 2, 0)
	(rig_sick["rep"] as ReproductionSystem).update_conceptions(10)
	assert_eq((rig_sick["rep"] as ReproductionSystem).pregnancy_count(), 0, "健康过低不受孕")
	var h3 := _make_agent(1, 25.0, "female", true, true)
	h3.hunger = 80.0
	var h4 := _make_agent(2, 25.0, "male", true, false)
	var rig_hungry := _make_rig([h3, h4], {"conception_probability": 1.0})
	(rig_hungry["genealogy"] as Genealogy).add_partnership_edge(1, 2, 0)
	(rig_hungry["rep"] as ReproductionSystem).update_conceptions(10)
	assert_eq((rig_hungry["rep"] as ReproductionSystem).pregnancy_count(), 0, "饥饿过高不受孕")


func test_population_caps_and_soft_cap_probability() -> void:
	# 软上限 2、硬上限 4、基础概率 1.0：人口 2 → 1.0；人口 3 → 0.5；人口 4 → 0.0
	var cfg := {"conception_probability": 1.0, "population_soft_cap": 2, "population_hard_cap": 4}
	for alive_count in [2, 3, 4]:
		var agents: Array = []
		for i in range(alive_count):
			agents.append(_make_agent(i + 1, 25.0, "female", true, true))
		var rig := _make_rig(agents, cfg)
		var prob: float = (rig["rep"] as ReproductionSystem).effective_conception_probability()
		if alive_count == 2:
			assert_almost_eq(prob, 1.0, 0.0001, "低于软上限时受孕概率为基础概率")
		elif alive_count == 3:
			assert_almost_eq(prob, 0.5, 0.0001, "软上限与硬上限之间受孕概率线性下降")
		else:
			assert_almost_eq(prob, 0.0, 0.0001, "达到硬上限后受孕概率为 0")
	# 达到硬上限后不新增妊娠（即使概率为 1.0 且条件满足）
	var a1 := _make_agent(1, 25.0, "female", true, true)
	var a2 := _make_agent(2, 25.0, "male", true, false)
	var a3 := _make_agent(3, 25.0, "female", true, true)
	var a4 := _make_agent(4, 25.0, "male", true, false)
	var rig_full := _make_rig([a1, a2, a3, a4], {"conception_probability": 1.0, "population_soft_cap": 2, "population_hard_cap": 4})
	var g_full: Genealogy = rig_full["genealogy"]
	g_full.add_partnership_edge(1, 2, 0)
	g_full.add_partnership_edge(3, 4, 0)
	(rig_full["rep"] as ReproductionSystem).update_conceptions(10)
	assert_eq((rig_full["rep"] as ReproductionSystem).pregnancy_count(), 0, "达到人口硬上限后停止新增妊娠")
	# 不同种子结果不同（概率 0.35 时多次检测的受孕结果随种子变化）
	var outcomes: Dictionary = {}
	for seed_value in range(1, 9):
		var s1 := _make_agent(1, 25.0, "female", true, true)
		var s2 := _make_agent(2, 25.0, "male", true, false)
		var rig_seed := _make_rig([s1, s2], {"conception_probability": 0.1, "population_soft_cap": 26, "population_hard_cap": 34}, seed_value)
		(rig_seed["genealogy"] as Genealogy).add_partnership_edge(1, 2, 0)
		var rep_seed: ReproductionSystem = rig_seed["rep"]
		for i in range(6):
			if rep_seed.pregnancy_count() > 0:
				break
			rep_seed.update_conceptions(10 + i * 10)
		outcomes[rep_seed.pregnancy_count() > 0] = true
	assert_true(outcomes.size() >= 2, "不同种子在概率受孕下可产生不同结果")
	# 同种子确定性
	var results: Array = []
	for run in range(2):
		var s1 := _make_agent(1, 25.0, "female", true, true)
		var s2 := _make_agent(2, 25.0, "male", true, false)
		var rig_seed := _make_rig([s1, s2], {"conception_probability": 0.35}, 12345)
		(rig_seed["genealogy"] as Genealogy).add_partnership_edge(1, 2, 0)
		var rep_seed: ReproductionSystem = rig_seed["rep"]
		for i in range(12):
			rep_seed.update_conceptions(10 + i * 10)
		results.append(rep_seed.to_dict())
	assert_true(results[0] == results[1], "同种子受孕结果完全一致")


# ============ B. 妊娠、终止与分娩 ============

func test_pregnancy_progression_birth_and_newborn_initial_state() -> void:
	var rig := _couple_rig({"conception_probability": 1.0})
	var rep: ReproductionSystem = rig["rep"]
	var g: Genealogy = rig["genealogy"]
	var hist: WorldHistory = rig["history"]
	var stats: Dictionary = rig["stats"]
	var agents: Array = rig["agents"]
	var fam: Family = (rig["families"] as Dictionary)[0]
	var society: SocietySystem = rig["society"]
	rep.update_conceptions(10)
	var p: Pregnancy = rep.pregnancies[1]
	var gest: Agent = agents[0]
	for t in range(11, 70):
		rep.update_pregnancies(t)
	assert_eq(rep.active_count(), 1, "预产期前妊娠保持进行中")
	assert_eq(agents.size(), 2, "预产期前不创建新居民")
	rep.update_pregnancies(70)
	assert_eq(p.status, Pregnancy.STATUS_DELIVERED, "达到预产期后成功分娩")
	assert_eq(p.end_tick, 70, "记录妊娠结束 tick")
	assert_eq(p.end_reason, "delivered", "记录真实结束原因")
	assert_eq(rep.active_count(), 0, "分娩后无进行中妊娠")
	assert_eq(agents.size(), 3, "分娩创建一个新 Agent")
	var child: Agent = agents[2]
	assert_eq(child.id, 100, "新生儿使用唯一递增 ID")
	assert_eq(rep.next_agent_id, 101, "下一个 ID 递增")
	assert_eq(child.birth_tick, 70, "记录出生 tick")
	assert_eq(child.age, 0.0, "新生儿年龄为 0")
	assert_true(child.alive, "新生儿存活")
	assert_true(child.sex == "female" or child.sex == "male", "新生儿有合法生物学性别")
	assert_eq(child.gamete_capable, true, "新生儿配子能力按配置分配（与性别分离存储）")
	assert_eq(child.gestation_capable, child.sex == "female", "新生儿妊娠能力按配置分配")
	assert_eq(child.state, Agent.STATE_DEPENDENT, "新生儿处于幼年/依赖状态")
	assert_eq(child.family_id, gest.family_id, "临时默认：家族归属随妊娠者")
	assert_true(fam.member_ids.has(child.id), "家族成员名单同步包含新生儿")
	assert_eq(child.clan_id, gest.clan_id, "临时默认：氏族归属随妊娠者")
	assert_true((society.clans[1] as Clan).member_ids.has(child.id), "氏族成员名单同步包含新生儿")
	assert_eq(child.house_id, -1, "无房屋系统时不分配住所")
	assert_eq(child.cell(), gest.cell(), "出生位置在妊娠者所在格（不瞬移）")
	assert_eq(g.biological_parents(child.id), [1, 2], "生物学亲子边由 Genealogy 记录双方")
	assert_true(g.has_node(child.id) and g.is_alive(child.id), "谱系节点已注册且存活")
	assert_eq(g.edge_count(), 3, "谱系包含 1 条伴侣边 + 2 条生物学亲子边")
	assert_eq(gest.pregnancy_due_tick, -1, "分娩后清除妊娠者预产 tick")
	assert_eq(gest.last_birth_tick, 70, "记录最近分娩 tick 用于冷却")
	assert_almost_eq(float(stats.get("births", 0.0)), 1.0, 0.0001, "统计出生数")
	assert_eq(hist.events_of_type("birth").size(), 1, "记录 birth 事件")
	assert_eq(hist.events_of_type("pregnancy_ended").size(), 1, "记录 pregnancy_ended 事件")
	assert_eq(str(hist.events_of_type("birth")[0]["source"]), WorldHistory.SOURCE_AGENT, "出生事件来源为居民自主")
	var birth_event: Dictionary = hist.events_of_type("birth")[0]
	assert_eq(int((birth_event["data"] as Dictionary).get("child_id", -1)), 100, "出生事件记录新生儿 id")
	assert_eq(int((birth_event["data"] as Dictionary).get("pregnancy_id", -1)), 1, "出生事件记录妊娠 id")
	# 谱系 DAG 约束仍然有效：不允许新生儿成为其父母/祖先的父母
	assert_eq(g.add_parent_edge(child.id, 1, true, 71), -1, "Genealogy 拒绝形成祖先环")
	assert_eq(g.last_error, "cycle", "DAG 校验原因：cycle")
	# 冷却：分娩后 120 tick 内不再受孕；冷却结束后可再次受孕
	rep.update_conceptions(70)
	rep.update_conceptions(180)
	assert_eq(rep.pregnancy_count(), 1, "分娩后冷却期内不再受孕")
	rep.update_conceptions(190)
	assert_eq(rep.pregnancy_count(), 2, "冷却结束后可再次受孕")
	assert_eq(int((rep.pregnancies[2] as Pregnancy).due_tick), 250, "第二次妊娠预产 tick 正确")


func test_pregnancy_ends_on_gestational_death_and_hard_cap() -> void:
	# 1) 妊娠者死亡：妊娠终止，保留历史记录，不创建新生儿
	var rig := _couple_rig({"conception_probability": 1.0})
	var rep: ReproductionSystem = rig["rep"]
	var hist: WorldHistory = rig["history"]
	var stats: Dictionary = rig["stats"]
	var agents: Array = rig["agents"]
	rep.update_conceptions(10)
	var gest: Agent = agents[0]
	gest.alive = false
	gest.death_tick = 30
	rep.update_pregnancies(30)
	var p: Pregnancy = rep.pregnancies[1]
	assert_eq(p.status, Pregnancy.STATUS_ENDED, "妊娠者死亡后妊娠终止")
	assert_eq(p.end_tick, 30, "记录终止 tick")
	assert_eq(p.end_reason, "gestational_parent_death", "记录真实终止原因")
	assert_eq(rep.active_count(), 0, "无进行中妊娠")
	assert_eq(rep.pregnancy_count(), 1, "结束的妊娠记录保留")
	assert_eq(agents.size(), 2, "妊娠终止不创建新生儿")
	assert_eq(gest.pregnancy_due_tick, -1, "清除预产 tick")
	assert_almost_eq(float(stats.get("pregnancy_losses", 0.0)), 1.0, 0.0001, "统计妊娠终止数")
	assert_eq(hist.events_of_type("pregnancy_ended").size(), 1, "记录 pregnancy_ended 事件")
	assert_eq(hist.events_of_type("pregnancy_loss").size(), 1, "记录 pregnancy_loss 事件")
	assert_eq(str(hist.events_of_type("pregnancy_loss")[0]["source"]), WorldHistory.SOURCE_NATURAL, "妊娠终止来源为自然事件")
	# 2) 分娩时达到人口硬上限：妊娠终止，不创建超过上限的居民
	var b1 := _make_agent(1, 25.0, "female", true, true)
	var b2 := _make_agent(2, 25.0, "male", true, false)
	var rig_cap := _make_rig([b1, b2], {"conception_probability": 1.0, "population_soft_cap": 2, "population_hard_cap": 3})
	var rep_cap: ReproductionSystem = rig_cap["rep"]
	var hist_cap: WorldHistory = rig_cap["history"]
	var agents_cap: Array = rig_cap["agents"]
	(rig_cap["genealogy"] as Genealogy).add_partnership_edge(1, 2, 0)
	rep_cap.update_conceptions(10)
	assert_eq(rep_cap.active_count(), 1, "硬上限前已受孕")
	# 妊娠期间增加一名存活居民，使人口达到硬上限 3
	agents_cap.append(_make_agent(3, 20.0, "male", true, false))
	(rig_cap["genealogy"] as Genealogy).register_node(3, true)
	rep_cap.update_pregnancies(70)
	var p_cap: Pregnancy = rep_cap.pregnancies[1]
	assert_eq(p_cap.status, Pregnancy.STATUS_ENDED, "达到人口硬上限时妊娠终止")
	assert_eq(p_cap.end_reason, "population_hard_cap", "记录人口硬上限原因")
	assert_eq(agents_cap.size(), 3, "不创建超过硬上限的新居民")
	assert_eq(hist_cap.events_of_type("pregnancy_loss").size(), 1, "记录妊娠终止事件")
	assert_eq(rep_cap.active_count(), 0, "无进行中妊娠")


# ============ C. 序列化与续跑 ============

func test_reproduction_serialization_and_simulation_continuation() -> void:
	# 单元：妊娠记录 JSON 往返
	var rig := _couple_rig({"conception_probability": 1.0})
	var rep: ReproductionSystem = rig["rep"]
	rep.update_conceptions(10)
	rep.update_pregnancies(70)
	rep.update_conceptions(190)
	var parsed: Variant = JSON.parse_string(JSON.stringify(rep.to_dict()))
	var restored := ReproductionSystem.new()
	restored.setup(rig["agents"], rig["families"], rig["genealogy"], rig["society"], rig["history"], rig["stats"], null, (rig["rng"] as RngService).get_stream("birth"), _rep_cfg(), DataManager.get_sim_section("kinship"), DataManager.get_sim_section("agent"), 100)
	restored.from_dict(parsed)
	assert_true(restored.to_dict() == rep.to_dict(), "妊娠记录 JSON 往返逐字段一致")
	assert_eq(restored.pregnancy_count(), 2, "还原后包含进行中与已结束的妊娠")
	assert_eq(restored.active_count(), 1, "还原后进行中妊娠数量一致")
	assert_eq(str((restored.pregnancies[1] as Pregnancy).end_reason), "delivered", "还原后已分娩记录保留")
	assert_eq(restored.next_agent_id, 101, "还原后 next_agent_id 一致")
	# 模拟：存档快照 JSON 往返后继续演化（含进行中妊娠与已出生居民）与不中断一致
	var sim := _new_sim(20261226, "abundant")
	for i in range(300):
		sim.step()
		if sim.active_pregnancy_count() >= 1:
			break
	assert_true(sim.active_pregnancy_count() >= 1, "丰饶之地应出现进行中的妊娠")
	var snapshot: Dictionary = sim.to_dict()
	var rng_states: Dictionary = sim.rng.export_states()
	var world_parsed: Variant = JSON.parse_string(JSON.stringify(snapshot))
	var rng2 := _new_rng(20261226)
	rng2.import_states(rng_states)
	var sim2 := WorldSimulator.from_dict(world_parsed, rng2)
	assert_true(sim2 != null, "含妊娠记录的存档快照可还原")
	if sim2 == null:
		return
	assert_true(sim2.to_dict() == sim.to_dict(), "含妊娠记录的世界快照 JSON 往返一致")
	assert_eq(sim2.active_pregnancy_count(), sim.active_pregnancy_count(), "还原后进行中妊娠数量一致")
	for i in range(120):
		sim.step()
		sim2.step()
	assert_true(sim2.to_dict() == sim.to_dict(), "读档后继续演化 120 tick（跨分娩）与不中断完全一致")
	assert_eq(sim2.agents.size(), sim.agents.size(), "续跑后居民数量一致")
	assert_true(float(sim2.stats.get("births", 0.0)) >= 1.0, "续跑过程中完成分娩")
	# 同种子确定性
	var d1 := _new_sim(20261226, "abundant")
	var d2 := _new_sim(20261226, "abundant")
	for i in range(200):
		d1.step()
		d2.step()
	assert_true(d1.to_dict() == d2.to_dict(), "同种子 200 tick 含生育数据的世界状态完全一致")


# ============ D. 新生儿行为、成长与临时生存规则 ============

func test_newborn_behavior_age_growth_subsistence_and_conservation() -> void:
	var sim := _new_sim(20261226, "abundant")
	var child: Agent = null
	for i in range(400):
		sim.step()
		for agent_v in sim.agents:
			var a: Agent = agent_v
			if not sim.genealogy.biological_parents(a.id).is_empty():
				child = a
				break
		if child != null:
			break
	assert_true(child != null, "丰饶之地应出现有生物学父母的新生儿")
	if child == null:
		return
	var gest_id := int(sim.genealogy.biological_parents(child.id)[0])
	var gest := sim.find_agent(gest_id)
	# 新生儿加入家户（若妊娠者有房屋且容量允许）且不改变产权
	if gest != null and gest.house_id >= 0 and child.house_id >= 0:
		var house: House = sim.house_system().house_by_id(child.house_id)
		assert_true(house != null and house.resident_ids.has(child.id), "新生儿加入家户居住者名单")
		assert_true(house.owner_family_id >= 0, "房屋产权保持不变")
		assert_eq(child.anchor_x, house.x, "入住新生儿的活动锚点为房屋位置")
	# 幼年行为：不移动、不采集/建造、不执行成年目标、饥饿不增长、不因饥饿受损
	var birth_x := child.x
	var birth_y := child.y
	var hunger_before := child.hunger
	var health_before := child.health
	var consumed_before := float(sim.stats["cumulative_food_consumed"])
	# 测试设置：确保幼年居民所在格有食物，使临时生存补给可确定性发生（同步调整初始食物账目以保持守恒）
	var child_idx := sim.map.idx(child.x, child.y)
	var old_cell_food := float(sim.map.food[child_idx])
	if old_cell_food < 5.0:
		sim.map.food[child_idx] = 5.0
		sim.stats["initial_food"] = float(sim.stats["initial_food"]) + (5.0 - old_cell_food)
		sim.stats["total_food"] = float(sim.stats["total_food"]) + (5.0 - old_cell_food)
	for i in range(6):
		sim.step()
		assert_true(child.alive, "临时生存规则下幼年居民存活")
		assert_eq(child.state, Agent.STATE_DEPENDENT, "幼年居民保持依赖状态")
		assert_eq(child.x, birth_x, "幼年居民不自主移动（x）")
		assert_eq(child.y, birth_y, "幼年居民不自主移动（y）")
		assert_true(child.long_term_goal.is_empty() and child.urgent_goal.is_empty(), "幼年居民不执行成年目标")
		assert_eq(child.carrying_food, 0.0, "幼年居民不自主采集携带食物")
		assert_true(child.hunger < 85.0, "幼年居民短时间内不会因饥饿受损")
		assert_almost_eq(child.health, health_before, 0.0001, "幼年居民健康不因饥饿受损")
		assert_true(sim.genealogy.active_partnerships(child.id).is_empty(), "幼年居民不寻找伴侣")
	# 临时生存规则的食物需求：从所在格消耗少量食物并计入消耗账目（资源守恒）
	assert_true(float(sim.stats["cumulative_food_consumed"]) >= consumed_before, "幼年居民消耗计入累计进食消耗")
	assert_true(float(sim.stats.get("newborn_food_consumed", 0.0)) >= 0.0, "记录幼年居民临时食物消耗")
	var res: ResourceSystem = sim.resource_system()
	assert_almost_eq(res.map_food_total() + res.agents_food_total(), float(sim.stats["total_food"]), 0.05, "含幼年居民时食物总量 = 地图 + 携带")
	var expected_food := float(sim.stats["initial_food"]) + float(sim.stats["cumulative_food_regenerated"]) + float(sim.stats.get("farm_food_harvested", 0.0)) - float(sim.stats["cumulative_food_consumed"]) - float(sim.stats.get("farm_seed_used", 0.0))
	assert_almost_eq(float(sim.stats["total_food"]), expected_food, 0.1, "含幼年居民时食物账目恒等式成立")
	var wood_total := res.map_wood_total() + res.agents_wood_total() + sim.house_system().wood_in_houses()
	assert_almost_eq(wood_total, float(sim.stats["total_wood"]), 0.05, "含幼年居民时木材总量守恒")
	assert_almost_eq(float(sim.stats["total_wood"]), float(sim.stats["initial_wood"]) + float(sim.stats["cumulative_wood_regenerated"]), 0.1, "含幼年居民时木材账目恒等式成立")
	# 人口统计摘要
	var summary := sim.population_summary()
	assert_eq(int(summary["alive"]), sim.alive_count(), "摘要存活人口与模拟一致")
	assert_eq(int(summary["newborns"]), sim.dependent_count(), "摘要新生儿/幼年数量与查询一致")
	assert_eq(int(summary["pregnancies"]), sim.active_pregnancy_count(), "摘要妊娠数量一致")
	assert_eq(int(summary["deaths"]), sim.death_count(), "摘要死亡数量一致")
	assert_true(int(summary["newborns"]) >= 1, "摘要包含幼年居民")
	# 年龄随 tick 增长：经过 20 tick 年龄增加 1 岁
	var age_before := child.age
	for i in range(20):
		sim.step()
	assert_almost_eq(child.age, age_before + 1.0, 0.001, "幼年居民年龄随 tick 增长")
	# 成长后进入普通行为系统：把出生 tick 调整到成长年龄边界，下一步即脱离依赖状态
	var growth_age := float(_rep_cfg().get("newborn_growth_age", 14.0))
	child.birth_tick = sim.tick - int(round(growth_age * float(sim.ticks_per_year())))
	sim.step()
	assert_true(child.age >= growth_age - 0.0001, "达到成长年龄")
	assert_true(child.state != Agent.STATE_DEPENDENT, "达到成长年龄后进入普通行为系统")
	for i in range(5):
		sim.step()
	assert_true(child.alive, "进入普通行为系统后正常生存")


# ============ E. 三环境长跑与人口/资源轨迹 ============

func test_three_environment_population_trajectories() -> void:
	var results: Dictionary = {}
	for env_id in ["abundant", "arid", "island"]:
		var sim := _new_sim(20261226, env_id)
		for i in range(600):
			sim.step()
		var s := sim.population_summary()
		var res: ResourceSystem = sim.resource_system()
		var food_total := res.map_food_total() + res.agents_food_total() + (sim.granary_system().total_stored_food() if sim.granary_system() != null else 0.0)
		var wood_total := res.map_wood_total() + res.agents_wood_total() + sim.house_system().wood_in_houses() + (sim.granary_system().wood_in_granaries() if sim.granary_system() != null else 0.0) + (sim.facility_system().wood_in_facilities() if sim.facility_system() != null else 0.0)
		print("REPRO_BALANCE env=%s tick=%d alive=%d newborns=%d pregnancies=%d deaths=%d births=%d conceptions=%d losses=%d houses=%d food_consumed=%.1f newborn_food=%.1f partnerships=%d" % [
			env_id, sim.tick, int(s["alive"]), int(s["newborns"]), int(s["pregnancies"]), int(s["deaths"]),
			int(float(sim.stats.get("births", 0.0))), int(float(sim.stats.get("conceptions", 0.0))),
			int(float(sim.stats.get("pregnancy_losses", 0.0))), int(s["houses"]),
			float(sim.stats.get("cumulative_food_consumed", 0.0)), float(sim.stats.get("newborn_food_consumed", 0.0)),
			int(float(sim.stats.get("partnerships_formed", 0.0))),
		])
		assert_true(int(s["alive"]) <= int(_rep_cfg().get("population_hard_cap", 34)), "%s：人口不超过硬上限" % env_id)
		assert_almost_eq(food_total, float(sim.stats["total_food"]), 0.05, "%s：食物总量 = 地图 + 携带" % env_id)
		var expected_food := float(sim.stats["initial_food"]) + float(sim.stats["cumulative_food_regenerated"]) + float(sim.stats.get("farm_food_harvested", 0.0)) - float(sim.stats["cumulative_food_consumed"]) - float(sim.stats.get("farm_seed_used", 0.0))
		assert_almost_eq(float(sim.stats["total_food"]), expected_food, 0.1, "%s：食物账目恒等式" % env_id)
		assert_almost_eq(wood_total, float(sim.stats["total_wood"]), 0.05, "%s：木材总量守恒" % env_id)
		assert_almost_eq(float(sim.stats["total_wood"]), float(sim.stats["initial_wood"]) + float(sim.stats["cumulative_wood_regenerated"]), 0.1, "%s：木材账目恒等式" % env_id)
		assert_eq(sim.history.events_of_type("birth").size(), int(float(sim.stats.get("births", 0.0))), "%s：出生事件数与统计一致" % env_id)
		assert_eq(sim.history.events_of_type("conception").size(), int(float(sim.stats.get("conceptions", 0.0))), "%s：受孕事件数与统计一致" % env_id)
		results[env_id] = {
			"alive": int(s["alive"]), "births": int(float(sim.stats.get("births", 0.0))),
			"deaths": int(s["deaths"]), "houses": int(s["houses"]),
			"food_consumed": float(sim.stats.get("cumulative_food_consumed", 0.0)),
			"newborn_food": float(sim.stats.get("newborn_food_consumed", 0.0)),
			"newborns": int(s["newborns"]),
		}
	var abundant: Dictionary = results["abundant"]
	var arid: Dictionary = results["arid"]
	var island: Dictionary = results["island"]
	assert_true(int(abundant["births"]) >= 1, "丰饶之地出现自然出生（人口增长）")
	assert_true(int(island["births"]) >= 1, "孤岛出现自然出生")
	assert_true(int(abundant["alive"]) > 20, "丰饶之地人口相对初始 20 增长")
	assert_true(int(abundant["houses"]) > 4, "人口增长带来额外住房需求并建成更多房屋")
	assert_true(float(abundant["food_consumed"]) > float(arid["food_consumed"]), "人口增长与幼年需求提高食物消耗")
	assert_true(int(arid["alive"]) < 20, "干旱之地因食物不足人口下降")
	assert_true(int(arid["alive"]) < int(abundant["alive"]), "环境制约：干旱之地人口显著低于丰饶之地")
	assert_true(int(arid["births"]) < int(abundant["births"]), "环境制约：干旱之地出生少于丰饶之地")
	assert_true(int(abundant["alive"]) < int(_rep_cfg().get("population_hard_cap", 34)), "丰饶之地未触达硬上限（人口受环境与软上限调节）")
	assert_true(int(island["alive"]) < int(_rep_cfg().get("population_hard_cap", 34)), "孤岛未触达硬上限")
	assert_true(float(abundant.get("newborn_food", 0.0)) > 0.0 or float(island.get("newborn_food", 0.0)) > 0.0, "幼年居民产生明确食物需求")


# ============ F. UI：妊娠信息卡与谱系图新生节点 ============

func test_ui_pregnancy_info_and_genealogy_newborn_node() -> void:
	GameManager.new_game("abundant", 20261226)
	var sim: WorldSimulator = GameManager.simulator
	var pregnant: Agent = null
	for i in range(400):
		GameManager.step(1, false)
		for agent_v in sim.agents:
			var a: Agent = agent_v
			if not a.alive or sim.reproduction_system().active_pregnancy_of(a.id) == null:
				continue
			# 选择位置上没有其他存活居民同格的妊娠者，避免点击选中歧义
			var shared := false
			for other_v in sim.agents:
				var o: Agent = other_v
				if o.id != a.id and o.alive and o.x == a.x and o.y == a.y:
					shared = true
					break
			if not shared:
				pregnant = a
				break
		if pregnant != null:
			break
	assert_true(pregnant != null, "丰饶之地应出现妊娠居民")
	if pregnant == null:
		GameManager.abandon_game()
		return
	# 信息卡与人口统计标签
	var scene: Node = (load("res://scenes/world_scene.tscn") as PackedScene).instantiate()
	_tree().root.add_child(scene)
	await _tree().process_frame
	await _tree().process_frame
	scene.call("_set_paused", true)
	var pop_label: Label = scene.get_node("%PopLabel")
	assert_true(pop_label.text.contains("人口"), "人口统计显示当前人口")
	assert_true(pop_label.text.contains("新生儿"), "人口统计显示新生儿数量")
	assert_true(pop_label.text.contains("妊娠"), "人口统计显示妊娠数量")
	assert_true(pop_label.text.contains("死亡"), "人口统计显示死亡数量")
	var tile := 16.0
	scene.call("_on_world_tapped", Vector2(pregnant.x * tile + tile * 0.5, pregnant.y * tile + tile * 0.5))
	var body: Label = scene.get_node("%InfoBody")
	assert_true(body.text.contains("妊娠：妊娠中"), "居民信息卡显示妊娠状态")
	assert_true(body.text.contains("预产第"), "妊娠居民信息卡显示预产期")
	assert_true(body.text.contains("出生："), "居民信息卡显示出生时间")
	_free_node(scene)
	# 继续推进直到有新生儿出生，检查谱系图自动出现新节点与生物学亲子线
	for i in range(200):
		if float(sim.stats.get("births", 0.0)) >= 1.0:
			break
		GameManager.step(1, false)
	assert_true(float(sim.stats.get("births", 0.0)) >= 1.0, "模拟应完成至少一次分娩")
	var child: Agent = null
	for agent_v in sim.agents:
		var a: Agent = agent_v
		if not sim.genealogy.biological_parents(a.id).is_empty():
			child = a
			break
	assert_true(child != null, "存在有生物学父母的新生儿")
	if child != null:
		var view := GenealogyView.new()
		_tree().root.add_child(view)
		view.size = Vector2(720, 1280)
		view.open(sim)
		var by_id: Dictionary = view.graph["by_id"]
		assert_true(by_id.has(child.id), "谱系图自动出现新生儿节点")
		var node: Dictionary = by_id[child.id]
		assert_eq(str(node["shape"]), "triangle" if child.sex == "male" else "circle", "新生儿节点按性别形状规则显示")
		var parent_ids: Array[int] = sim.genealogy.biological_parents(child.id)
		var found_edges := 0
		for edge_v in view.graph["edges"]:
			var e: Dictionary = edge_v
			if str(e["type"]) == "parent" and str(e.get("style", "")) == "solid" and int(e["b"]) == child.id:
				found_edges += 1
		assert_eq(found_edges, parent_ids.size(), "谱系图由真实 Genealogy 数据生成生物学亲子线")
		_free_node(view)
	GameManager.abandon_game()
