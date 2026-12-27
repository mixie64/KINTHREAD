extends TestCase
## P0-2 资源采集与生存测试：资源再生、采集、进食与生存、目标机制、确定性、资源守恒、平衡。


func _new_rng(seed_value: int) -> RngService:
	var rng := RngManager.create_service(seed_value)
	for stream_name in DataManager.get_stream_names():
		rng.get_stream(str(stream_name))
	return rng


func _new_sim(seed_value: int, env_id: String) -> WorldSimulator:
	return WorldSimulator.create_new(seed_value, env_id, _new_rng(seed_value))


func _agent_cfg() -> Dictionary:
	return DataManager.get_sim_section("agent")


func _resource_cfg() -> Dictionary:
	return DataManager.get_sim_section("resources")


## 构造一个「停留」目标，避免决策阶段改变测试中的 Agent 目标。
func _idle_goal(agent: Agent, tick: int, hold_ticks: int = 100) -> Dictionary:
	return {
		"type": "idle",
		"target": agent.cell(),
		"path": [],
		"path_index": 0,
		"created_tick": tick,
		"expires_tick": tick + hold_ticks,
		"arrived_tick": tick,
		"hold_ticks": hold_ticks,
	}


func _gather_goal_at_own_cell(agent: Agent, tick: int, gtype: String = "gather_food") -> Dictionary:
	return {
		"type": gtype,
		"target": agent.cell(),
		"path": [agent.cell()],
		"path_index": 1,
		"created_tick": tick,
		"expires_tick": tick + 100,
		"arrived_tick": -1,
	}


# ============ A. 资源再生 ============

func test_regen_matches_config_and_respects_caps() -> void:
	var sim := _new_sim(20261226, "abundant")
	assert_true(sim != null, "世界应能创建")
	if sim == null:
		return
	var res: ResourceSystem = sim.resource_system()
	var env_cfg: Dictionary = DataManager.get_world_environment("abundant")
	var rcfg: Dictionary = _resource_cfg()
	var defs: Array = DataManager.get_terrain_defs()
	var interval := int(rcfg.get("regen_interval_ticks", 4))
	assert_true(interval >= 1, "再生间隔有效")

	# 找一块可通行的平原格，清零后观察一次再生
	var plain_cell := Vector2i(-1, -1)
	for y in range(sim.map.height):
		for x in range(sim.map.width):
			if sim.map.terrain_at(x, y) == WorldGenerator.TERRAIN_PLAIN:
				plain_cell = Vector2i(x, y)
				break
		if plain_cell.x >= 0:
			break
	assert_true(plain_cell.x >= 0, "应存在平原格")
	var plain_idx := sim.map.idx(plain_cell.x, plain_cell.y)
	sim.map.food[plain_idx] = 0.0
	var plain_def: Dictionary = defs[WorldGenerator.TERRAIN_PLAIN]
	var expected_gain := float(plain_def["food_regen"]) * float(env_cfg["food_multiplier"]) * float(rcfg["food_regen_scale"]) * (float(rcfg["fertility_regen_factor"]) + float(sim.map.fertility[plain_idx]))
	var regen_before := float(sim.stats["cumulative_food_regenerated"])

	# 非再生 tick 不产生变化
	res.regenerate(1)
	assert_eq(float(sim.map.food[plain_idx]), 0.0, "非再生间隔的 tick 不改变资源")

	var map_before := res.map_food_total()
	res.regenerate(interval)
	var map_delta := res.map_food_total() - map_before
	assert_almost_eq(float(sim.map.food[plain_idx]), expected_gain, 0.0005, "平原食物再生量符合配置")
	assert_almost_eq(float(sim.stats["cumulative_food_regenerated"]) - regen_before, map_delta, 0.01, "再生账目记录实际增量")
	assert_true(float(sim.map.food[plain_idx]) >= 0.0, "资源不会出现负数")

	# 不可通行地形不参与食物再生
	var river_cell := Vector2i(-1, -1)
	for y in range(sim.map.height):
		for x in range(sim.map.width):
			if sim.map.terrain_at(x, y) == WorldGenerator.TERRAIN_RIVER:
				river_cell = Vector2i(x, y)
				break
		if river_cell.x >= 0:
			break
	assert_true(river_cell.x >= 0, "应存在河流格")
	var river_idx := sim.map.idx(river_cell.x, river_cell.y)
	sim.map.food[river_idx] = 0.0
	res.regenerate(interval * 2)
	assert_eq(float(sim.map.food[river_idx]), 0.0, "不可通行地形不生成食物")

	# 达到格子上限后不再增长
	var cap: float = res.food_cap_at(plain_cell.x, plain_cell.y)
	sim.map.food[plain_idx] = cap
	res.regenerate(interval * 3)
	assert_almost_eq(float(sim.map.food[plain_idx]), cap, 0.0005, "资源不得超过格子资源上限")


func test_regen_is_deterministic_for_same_seed() -> void:
	var a := _new_sim(31337, "island")
	var b := _new_sim(31337, "island")
	for i in range(40):
		a.step()
		b.step()
	assert_eq(a.map.food, b.map.food, "同种子食物再生结果一致")
	assert_eq(a.map.wood, b.map.wood, "同种子木材再生结果一致")


# ============ B. 资源采集 ============

func test_gather_requires_arriving_at_target_cell() -> void:
	var sim := _new_sim(4242, "abundant")
	var agent: Agent = sim.agents[0]
	var target := Vector2i(-1, -1)
	var path: Array = []
	for y in range(sim.map.height):
		for x in range(sim.map.width):
			if not sim.map.is_passable(x, y) or float(sim.map.food[sim.map.idx(x, y)]) <= 1.0:
				continue
			if absi(x - agent.x) + absi(y - agent.y) < 4:
				continue
			var candidate_path: Array = sim.pathfinder().find_path(agent.cell(), Vector2i(x, y))
			if candidate_path.size() >= 2:
				target = Vector2i(x, y)
				path = candidate_path
				break
		if target.x >= 0:
			break
	assert_true(target.x >= 0, "应找到较远且可达的有食物目标格")
	assert_true(path.size() >= 2, "应存在通往目标格的路径")
	agent.hunger = 10.0
	agent.health = 100.0
	agent.carrying_food = 0.0
	agent.urgent_goal = {}
	agent.long_term_goal = {
		"type": "gather_food",
		"target": target,
		"path": path,
		"path_index": 1,
		"created_tick": sim.tick,
		"expires_tick": sim.tick + 100,
		"arrived_tick": -1,
	}
	sim.step()
	assert_ne(agent.cell(), target, "居民尚在途中")
	assert_eq(agent.carrying_food, 0.0, "未到达目标格不能采集")


func test_gather_transfers_from_cell_to_carrying() -> void:
	var sim := _new_sim(20261226, "abundant")
	var agent: Agent = sim.agents[0]
	agent.age = 25.0
	var idx := sim.map.idx(agent.x, agent.y)
	sim.map.food[idx] = 2.5
	agent.hunger = 10.0
	agent.health = 100.0
	agent.carrying_food = 0.0
	agent.urgent_goal = {}
	agent.long_term_goal = _gather_goal_at_own_cell(agent, sim.tick)
	var gathered_before := float(sim.stats["total_food_gathered"])
	var total_before := float(sim.stats["total_food"])
	# 采集速度 0.5/tick，2 个 tick 采 1 单位
	sim._agent_system.gather(1)
	assert_almost_eq(agent.gather_progress, 0.5, 0.0001, "采集进度按速度累加")
	assert_eq(agent.carrying_food, 0.0, "进度未满 1 不产生采集")
	sim._agent_system.gather(2)
	assert_almost_eq(agent.carrying_food, 1.0, 0.0001, "采集后携带资源增加")
	assert_almost_eq(float(sim.map.food[idx]), 1.5, 0.0005, "采集后格子资源减少")
	assert_almost_eq(float(sim.stats["total_food_gathered"]) - gathered_before, 1.0, 0.0001, "记录采集转移量")
	assert_almost_eq(float(sim.stats["total_food"]), total_before, 0.0001, "采集只是转移，不改变世界总量")
	assert_eq(agent.state, Agent.STATE_GATHERING, "状态为采集中")
	# 继续采集直至格子耗尽
	for i in range(6):
		sim._agent_system.gather(3 + i)
	assert_almost_eq(agent.carrying_food, 2.5, 0.01, "格子剩余资源全部被采走")
	assert_almost_eq(float(sim.map.food[idx]), 0.0, 0.01, "格子资源耗尽")
	assert_true(agent.long_term_goal.is_empty(), "格子耗尽后目标结束")


func test_gather_respects_cell_remaining_target_and_carry_cap() -> void:
	var sim := _new_sim(4242, "abundant")
	var agent: Agent = sim.agents[0]
	agent.age = 25.0
	var idx := sim.map.idx(agent.x, agent.y)
	var cfg := _agent_cfg()
	var res: ResourceSystem = sim.resource_system()

	# 采集量不超过格子剩余量
	sim.map.food[idx] = 0.5
	agent.carrying_food = 0.0
	agent.hunger = 10.0
	agent.health = 100.0
	agent.urgent_goal = {}
	agent.long_term_goal = _gather_goal_at_own_cell(agent, sim.tick)
	for i in range(6):
		sim._agent_system.gather(10 + i)
	assert_almost_eq(agent.carrying_food, 0.5, 0.01, "采集量不超过格子剩余量")
	assert_almost_eq(float(sim.map.food[idx]), 0.0, 0.01, "格子被采空")
	assert_true(agent.long_term_goal.is_empty(), "格子耗尽后目标完成")

	# 达到食物储备目标后停止采集
	sim.map.food[idx] = 5.0
	agent.carrying_food = 3.8
	agent.gather_progress = 0.0
	agent.long_term_goal = _gather_goal_at_own_cell(agent, sim.tick)
	for i in range(6):
		sim._agent_system.gather(20 + i)
	assert_almost_eq(agent.carrying_food, float(cfg["food_gather_target"]), 0.01, "达到储备目标后停止采集")
	assert_almost_eq(float(sim.map.food[idx]), 4.8, 0.01, "只采走补足储备所需的量")
	assert_true(agent.long_term_goal.is_empty(), "达到储备目标后目标完成")

	# 携带上限：资源系统不会把资源转移进超过携带上限的空间
	sim.map.food[idx] = 5.0
	agent.carrying_food = float(cfg["carry_cap_food"]) - 0.2
	var got := res.gather_food(agent, 1.0)
	assert_almost_eq(got, 0.2, 0.0001, "只采走剩余携带空间对应的资源")
	assert_almost_eq(agent.carrying_food, float(cfg["carry_cap_food"]), 0.0001, "采集量不超过携带上限")
	assert_almost_eq(float(sim.map.food[idx]), 5.0 - 0.2, 0.01, "格子按实际转移量减少")
	var overflow := res.gather_food(agent, 1.0)
	assert_eq(overflow, 0.0, "携带已满时不再采集")
	assert_almost_eq(float(sim.map.food[idx]), 5.0 - 0.2, 0.01, "携带已满时格子资源不变")
	# 紧急采集：拿到够吃的一份即停止并交给进食阶段
	sim.map.food[idx] = 5.0
	agent.carrying_food = 0.0
	agent.gather_progress = 0.0
	agent.urgent_goal = _gather_goal_at_own_cell(agent, sim.tick, "seek_food")
	agent.long_term_goal = _idle_goal(agent, sim.tick)
	for i in range(4):
		sim._agent_system.gather(30 + i)
	assert_almost_eq(agent.carrying_food, 1.0, 0.01, "紧急采集拿到一份食物后停止")
	assert_true(agent.urgent_goal.is_empty(), "紧急采集目标完成")


func test_agent_reselects_goal_after_cell_depleted() -> void:
	var sim := _new_sim(20261226, "abundant")
	var agent: Agent = sim.agents[0]
	# 设为 25 岁成年居民（年龄由 birth_tick 推导，避免被当作幼年依赖居民）
	agent.age = 25.0
	agent.birth_tick = -int(round(25.0 * float(sim.ticks_per_year())))
	var idx := sim.map.idx(agent.x, agent.y)
	sim.map.food[idx] = 0.1
	agent.carrying_food = 0.0
	agent.hunger = 10.0
	agent.health = 100.0
	agent.urgent_goal = {}
	agent.long_term_goal = _gather_goal_at_own_cell(agent, sim.tick)
	var depleted_cell := agent.cell()
	sim._agent_system.gather(1)
	sim._agent_system.gather(2)
	assert_true(agent.long_term_goal.is_empty(), "目标格资源耗尽后取消失效目标")
	# 下一步应重新选择目标，不会停在已耗尽的格子上空转
	sim.step()
	assert_false(agent.long_term_goal.is_empty(), "目标失效后应重新决策")
	var new_type := str(agent.long_term_goal.get("type", ""))
	if new_type == "gather_food":
		assert_ne(agent.long_term_goal.get("target", null), depleted_cell, "新目标不再是已耗尽的格子")
	var start_cell := agent.cell()
	var moved := false
	for i in range(30):
		sim.step()
		if agent.cell() != start_cell:
			moved = true
	assert_true(moved, "资源耗尽后居民会前往新的资源点而不是无限停留")


# ============ C. 进食与生存 ============

func test_eating_consumes_food_and_happens_before_hunger_growth() -> void:
	var sim := _new_sim(4242, "abundant")
	# 关闭照料喂食，避免照料转移干扰本项进食账目测试
	sim.care_system().set_configs({"enabled": false}, DataManager.get_sim_section("kinship"), _agent_cfg(), DataManager.get_sim_section("reproduction"))
	var agent: Agent = sim.agents[0]
	var cfg := _agent_cfg()
	agent.hunger = float(cfg["eat_threshold"])
	agent.health = 100.0
	agent.carrying_food = 5.0
	agent.carrying_wood = float(cfg["carry_cap_wood"])
	agent.urgent_goal = {}
	agent.long_term_goal = _idle_goal(agent, sim.tick)
	var consumed_before := float(sim.stats["cumulative_food_consumed"]) - float(sim.stats.get("newborn_food_consumed", 0.0))
	sim.step()
	var expected_hunger := float(cfg["eat_threshold"]) - float(cfg["eat_amount"]) * float(cfg["eat_relief"]) + float(cfg["hunger_rate"])
	assert_almost_eq(agent.carrying_food, 4.0, 0.0001, "进食消耗携带食物")
	assert_almost_eq(agent.hunger, expected_hunger, 0.0001, "进食先于自然饥饿增长，饥饿按 进食后 + 增长 计算")
	var adult_consumed_after := float(sim.stats["cumulative_food_consumed"]) - float(sim.stats.get("newborn_food_consumed", 0.0))
	assert_almost_eq(adult_consumed_after - consumed_before, 1.0, 0.0001, "进食计入累计消耗")
	# 未达到进食阈值时不进食
	agent.hunger = 20.0
	agent.carrying_food = 2.0
	sim.step()
	assert_almost_eq(agent.carrying_food, 2.0, 0.0001, "饥饿较低时不进食")
	assert_almost_eq(agent.hunger, 20.0 + float(cfg["hunger_rate"]), 0.0001, "饥饿自然增长")


func test_high_hunger_damages_health_and_lowers_labor() -> void:
	var sim := _new_sim(4242, "abundant")
	var agent: Agent = sim.agents[0]
	var cfg := _agent_cfg()
	agent.hunger = 90.0
	agent.health = 100.0
	agent.carrying_food = 0.0
	agent.carrying_wood = float(cfg["carry_cap_wood"])
	agent.urgent_goal = {}
	agent.long_term_goal = _idle_goal(agent, sim.tick)
	var labor_before: float = agent.labor_factor(14.0, 60.0, 0.75, 0.75)
	sim.step()
	assert_almost_eq(agent.health, 100.0 - float(cfg["health_loss_rate"]), 0.0001, "高饥饿导致健康下降")
	assert_true(agent.hunger >= float(cfg["hunger_damage_threshold"]), "饥饿仍在损害阈值之上")
	var labor_after: float = agent.labor_factor(14.0, 60.0, 0.75, 0.75)
	assert_true(labor_after < labor_before, "健康下降使劳动能力降低")
	# 健康很低时劳动能力显著下降
	agent.health = 40.0
	assert_almost_eq(agent.labor_factor(14.0, 60.0, 0.75, 0.75), 0.4, 0.0001, "劳动能力随健康线性下降")


func test_long_starvation_leads_to_death_and_dead_agent_stops() -> void:
	var sim := _new_sim(777, "abundant")
	var agent: Agent = sim.agents[0]
	agent.hunger = 99.0
	agent.health = 2.0
	agent.carrying_food = 0.0
	agent.carrying_wood = float(_agent_cfg()["carry_cap_wood"])
	agent.urgent_goal = {}
	agent.long_term_goal = _idle_goal(agent, sim.tick)
	for i in range(6):
		sim.step()
	assert_false(agent.alive, "长期严重饥饿导致死亡")
	assert_true(agent.death_tick > 0, "记录死亡 tick")
	assert_eq(agent.death_cause, "starvation", "死亡原因为饥饿")
	assert_eq(agent.state, Agent.STATE_DEAD, "状态为已死亡")
	assert_true(agent.long_term_goal.is_empty() and agent.urgent_goal.is_empty(), "死亡后清空目标")
	var death_pos := agent.cell()
	var death_tick := agent.death_tick
	var death_health := agent.health
	# 死亡后即使仍有携带食物，也不再行动或进食
	agent.carrying_food = 3.0
	agent.hunger = 95.0
	var consumed_before := float(sim.stats["cumulative_food_consumed"]) - float(sim.stats.get("newborn_food_consumed", 0.0))
	for i in range(5):
		sim.step()
	assert_eq(agent.cell(), death_pos, "死亡后不再移动")
	assert_eq(agent.death_tick, death_tick, "死亡记录不再改变")
	assert_almost_eq(agent.carrying_food, 3.0, 0.0001, "死亡后不再进食")
	assert_almost_eq(agent.health, death_health, 0.0001, "死亡后健康不再变化")
	var consumed_after := float(sim.stats["cumulative_food_consumed"]) - float(sim.stats.get("newborn_food_consumed", 0.0))
	assert_almost_eq(consumed_after, consumed_before, 0.0001, "死亡后不产生资源消耗")
	# 死亡 Agent 的携带资源仍计入世界总量
	var total_check: float = sim.resource_system().map_food_total() + sim.resource_system().agents_food_total()
	assert_almost_eq(total_check, float(sim.stats["total_food"]), 0.01, "死亡 Agent 携带资源仍计入总量")


func test_health_recovery_requires_low_hunger_and_rest() -> void:
	var sim := _new_sim(4242, "abundant")
	var agent: Agent = sim.agents[0]
	var cfg := _agent_cfg()
	var max_wood := float(cfg["carry_cap_wood"])
	# 休息且低饥饿：按休息速度恢复
	agent.health = 60.0
	agent.hunger = 20.0
	agent.carrying_food = 6.0
	agent.carrying_wood = max_wood
	agent.urgent_goal = {}
	agent.long_term_goal = {
		"type": "rest",
		"target": agent.cell(),
		"path": [],
		"path_index": 0,
		"created_tick": sim.tick,
		"expires_tick": sim.tick + 100,
		"arrived_tick": sim.tick,
		"hold_ticks": 100,
	}
	sim.step()
	assert_almost_eq(agent.health, 60.0 + float(cfg["rest_health_regen_rate"]), 0.0001, "低饥饿且休息时按休息速度恢复健康")
	assert_eq(agent.state, Agent.STATE_RESTING, "处于休息状态")
	# 休息但饥饿过高：不恢复反而受损
	agent.hunger = 90.0
	agent.carrying_food = 0.0
	sim.step()
	assert_almost_eq(agent.health, 60.0 + float(cfg["rest_health_regen_rate"]) - float(cfg["health_loss_rate"]), 0.0001, "高饥饿时即使休息也会损失健康")
	# 不休息且低饥饿：仅缓慢被动恢复
	agent.health = 60.0
	agent.hunger = 20.0
	agent.long_term_goal = _idle_goal(agent, sim.tick)
	sim.step()
	assert_almost_eq(agent.health, 60.0 + float(cfg["health_regen_rate"]), 0.0001, "非休息状态只获得缓慢恢复")
	# 健康恢复到退出阈值后结束休息目标
	agent.health = float(cfg["rest_exit_health"])
	agent.hunger = 20.0
	agent.long_term_goal = {
		"type": "rest",
		"target": agent.cell(),
		"path": [],
		"path_index": 0,
		"created_tick": sim.tick,
		"expires_tick": sim.tick + 100,
		"arrived_tick": sim.tick,
		"hold_ticks": 100,
	}
	sim.step()
	assert_true(agent.long_term_goal.is_empty(), "健康恢复到退出阈值后结束休息目标")
	assert_ne(agent.state, Agent.STATE_RESTING, "结束休息后不再处于休息状态")


# ============ D. 目标机制 ============

func test_urgent_hunger_eats_carried_food_and_resumes_long_term_goal() -> void:
	var sim := _new_sim(4242, "abundant")
	var agent: Agent = sim.agents[0]
	var cfg := _agent_cfg()
	agent.hunger = 95.0
	agent.health = 100.0
	agent.carrying_food = 1.0
	agent.carrying_wood = float(cfg["carry_cap_wood"])
	agent.urgent_goal = {}
	var saved_target: Variant = agent.cell()
	agent.long_term_goal = _idle_goal(agent, sim.tick)
	sim.step()
	assert_eq(str(agent.urgent_goal.get("type", "")), "eat", "有携带食物时紧急进食")
	assert_almost_eq(agent.carrying_food, 0.0, 0.0001, "紧急进食消耗携带食物")
	var expected_hunger := 95.0 - float(cfg["eat_relief"]) + float(cfg["hunger_rate"])
	assert_almost_eq(agent.hunger, expected_hunger, 0.0001, "紧急进食后饥饿下降")
	sim.step()
	assert_true(agent.urgent_goal.is_empty(), "紧急需求解除后清除紧急目标")
	assert_eq(agent.long_term_goal.get("target", null), saved_target, "紧急解除后恢复保留的长期目标")
	assert_ne(agent.state, Agent.STATE_URGENT, "紧急解除后不再处于紧急状态")


func test_wood_is_low_priority_and_stops_at_target_reserve() -> void:
	var sim := _new_sim(20261226, "abundant")
	var cfg := _agent_cfg()
	var wood_target := float(cfg["wood_gather_target"])
	# 统计决策结果：食物充足时不应所有居民都默认去采木
	var wood_decisions := 0
	for agent in sim.agents:
		var a: Agent = agent
		a.carrying_food = float(cfg["food_gather_target"])
		a.carrying_wood = 0.0
		a.hunger = 10.0
		a.health = 100.0
		a.urgent_goal = {}
		a.long_term_goal = {}
		sim._agent_system._choose_long_term_goal(a, sim.tick)
		if str(a.long_term_goal.get("type", "")) == "gather_wood":
			wood_decisions += 1
	assert_true(wood_decisions > 0, "食物充足时部分居民会采集木材")
	assert_true(wood_decisions < sim.agents.size(), "食物充足时并非所有居民都默认去采木")
	# 木材达到目标储备后不再采集
	var agent: Agent = sim.agents[0]
	agent.age = 25.0
	var idx := sim.map.idx(agent.x, agent.y)
	sim.map.wood[idx] = 8.0
	agent.carrying_food = float(cfg["food_gather_target"])
	agent.carrying_wood = wood_target - 0.5
	agent.gather_progress = 0.0
	agent.urgent_goal = {}
	agent.long_term_goal = _gather_goal_at_own_cell(agent, sim.tick, "gather_wood")
	for i in range(6):
		sim._agent_system.gather(50 + i)
	assert_almost_eq(agent.carrying_wood, wood_target, 0.01, "木材达到目标储备后停止采集")
	assert_true(agent.long_term_goal.is_empty(), "木材采集目标在达到储备后完成")
	assert_almost_eq(float(sim.map.wood[idx]), 8.0 - 0.5, 0.01, "只采走补足木材储备所需的量")


# ============ E. 确定性 ============

func test_same_seed_same_trajectory_and_different_seed_differs() -> void:
	var a := _new_sim(20261226, "abundant")
	var b := _new_sim(20261226, "abundant")
	for i in range(100):
		a.step()
		b.step()
	assert_true(a.to_dict() == b.to_dict(), "同种子同环境 100 tick 后世界状态完全一致")
	assert_true(float(a.stats["total_food_gathered"]) > 0.0, "居民进行了实际采集")
	assert_true(float(a.stats["cumulative_food_consumed"]) > 0.0, "居民进行了实际进食")
	var c := _new_sim(20261227, "abundant")
	for i in range(100):
		c.step()
	assert_false(c.to_dict() == a.to_dict(), "不同种子产生不同的采集与生存轨迹")


# ============ F. 资源守恒 ============

func test_resource_conservation_ledger_every_tick() -> void:
	var sim := _new_sim(20261226, "abundant")
	var res: ResourceSystem = sim.resource_system()
	for i in range(80):
		sim.step()
		var map_food := res.map_food_total()
		var carry_food := res.agents_food_total()
		var granary_food := sim.granary_system().total_stored_food() if sim.granary_system() != null else 0.0
		var total_food := float(sim.stats["total_food"])
		assert_almost_eq(map_food + carry_food + granary_food, total_food, 0.01, "tick %d：食物总量 = 地图 + 携带 + 粮仓" % sim.tick)
		var expected_food := float(sim.stats["initial_food"]) + float(sim.stats["cumulative_food_regenerated"]) + float(sim.stats.get("farm_food_harvested", 0.0)) - float(sim.stats["cumulative_food_consumed"]) - float(sim.stats.get("farm_seed_used", 0.0))
		assert_almost_eq(total_food, expected_food, 0.05, "tick %d：食物账目恒等式" % sim.tick)
		var map_wood := res.map_wood_total()
		var carry_wood := res.agents_wood_total()
		var house_wood := sim.house_system().wood_in_houses()
		var granary_wood := sim.granary_system().wood_in_granaries() if sim.granary_system() != null else 0.0
		var facility_wood := sim.facility_system().wood_in_facilities() if sim.facility_system() != null else 0.0
		var total_wood := float(sim.stats["total_wood"])
		assert_almost_eq(map_wood + carry_wood + house_wood + granary_wood + facility_wood, total_wood, 0.01, "tick %d：木材总量 = 地图 + 携带 + 房屋 + 粮仓 + 设施" % sim.tick)
		var expected_wood := float(sim.stats["initial_wood"]) + float(sim.stats["cumulative_wood_regenerated"])
		assert_almost_eq(total_wood, expected_wood, 0.05, "tick %d：木材总量 = 初始 + 累计再生" % sim.tick)
		assert_almost_eq(float(sim.stats["cumulative_wood_consumed"]), 0.0, 0.0001, "P0-2 没有木材消费")
	assert_true(float(sim.stats["total_food_gathered"]) > 0.0, "有采集转移量记录")
	assert_true(float(sim.stats["cumulative_food_regenerated"]) > 0.0, "有再生记录")
	assert_true(float(sim.stats["cumulative_food_consumed"]) > 0.0, "有进食消耗记录")


func test_gather_only_moves_resources_without_changing_world_total() -> void:
	var sim := _new_sim(4242, "abundant")
	var agent: Agent = sim.agents[0]
	var idx := sim.map.idx(agent.x, agent.y)
	sim.map.food[idx] = 3.0
	sim.map.wood[idx] = 4.0
	sim._update_stats()
	agent.carrying_food = 0.0
	agent.carrying_wood = 0.0
	agent.hunger = 10.0
	agent.health = 100.0
	agent.urgent_goal = {}
	agent.long_term_goal = _gather_goal_at_own_cell(agent, sim.tick)
	var food_before := float(sim.stats["total_food"])
	var wood_before := float(sim.stats["total_wood"])
	var gathered_before := float(sim.stats["total_food_gathered"])
	for i in range(4):
		sim._agent_system.gather(60 + i)
	assert_true(agent.carrying_food > 0.0, "采集到食物")
	var res: ResourceSystem = sim.resource_system()
	assert_almost_eq(res.map_food_total() + res.agents_food_total(), food_before, 0.001, "采集只发生地图到携带的转移，世界食物总量不变")
	assert_almost_eq(float(sim.stats["total_food"]), food_before, 0.001, "统计总量不因采集改变")
	assert_almost_eq(float(sim.stats["total_food_gathered"]) - gathered_before, agent.carrying_food, 0.001, "total_food_gathered 只记录转移量")
	# 木材采集同样不改变世界总量
	agent.gather_progress = 0.0
	agent.carrying_wood = 0.0
	agent.long_term_goal = _gather_goal_at_own_cell(agent, sim.tick, "gather_wood")
	for i in range(6):
		sim._agent_system.gather(70 + i)
	assert_true(agent.carrying_wood > 0.0, "采集到木材")
	assert_almost_eq(res.map_wood_total() + res.agents_wood_total() + sim.house_system().wood_in_houses(), wood_before, 0.001, "木材采集只发生转移，世界木材总量不变")
	assert_almost_eq(float(sim.stats["total_wood"]), wood_before, 0.001, "统计木材总量不因采集改变")


# ============ 平衡与极端情况 ============

func test_extreme_scarcity_causes_starvation_deaths() -> void:
	var sim := _new_sim(99, "arid")
	for i in range(sim.map.food.size()):
		sim.map.food[i] = 0.0
	for i in range(420):
		sim.step()
	print("EXTREME tick=%d alive=%d deaths=%d" % [sim.tick, sim.alive_count(), sim.agents.size() - sim.alive_count()])
	assert_eq(sim.alive_count(), 0, "完全没有食物时所有居民最终都会饿死")
	for agent in sim.agents:
		var a: Agent = agent
		assert_false(a.alive, "居民已死亡")
		assert_eq(a.death_cause, "starvation", "死亡原因为饥饿")
		assert_true(a.death_tick > 0, "记录了死亡 tick")
		assert_eq(a.state, Agent.STATE_DEAD, "死亡后状态为已死亡")


func test_balance_abundant_sustainable_arid_scarce() -> void:
	var abundant := _new_sim(20261226, "abundant")
	for i in range(600):
		abundant.step()
	var arid := _new_sim(20261226, "arid")
	for i in range(900):
		arid.step()
	var island := _new_sim(20261226, "island")
	for i in range(600):
		island.step()
	print("BALANCE abundant tick=%d alive=%d gathered=%.1f consumed=%.1f food=%.1f houses=%d" % [
		abundant.tick, abundant.alive_count(),
		float(abundant.stats["total_food_gathered"]), float(abundant.stats["cumulative_food_consumed"]),
		float(abundant.stats["total_food"]), abundant.house_system().completed_count(),
	])
	print("BALANCE arid tick=%d alive=%d gathered=%.1f consumed=%.1f food=%.1f deaths=%d houses=%d" % [
		arid.tick, arid.alive_count(),
		float(arid.stats["total_food_gathered"]), float(arid.stats["cumulative_food_consumed"]),
		float(arid.stats["total_food"]), arid.agents.size() - arid.alive_count(), arid.house_system().completed_count(),
	])
	print("BALANCE island tick=%d alive=%d gathered=%.1f consumed=%.1f food=%.1f" % [
		island.tick, island.alive_count(),
		float(island.stats["total_food_gathered"]), float(island.stats["cumulative_food_consumed"]),
		float(island.stats["total_food"]),
	])
	assert_true(abundant.alive_count() >= 16, "丰饶之地 600 tick 内不应出现快速集体死亡")
	assert_true(float(abundant.stats["total_food_gathered"]) > 0.0, "丰饶之地居民进行了采集")
	assert_true(float(abundant.stats["cumulative_food_consumed"]) > 0.0, "丰饶之地居民进行了进食")
	assert_true(arid.alive_count() < 20, "干旱之地长期资源不足应出现死亡")
