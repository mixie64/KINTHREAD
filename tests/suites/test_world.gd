extends TestCase
## 世界模拟（P0-1）测试：地图生成确定性、环境真实差异、地图序列化、寻路、
## 初始人口、居民自主移动、长期目标持久性与紧急需求中断。


func _new_rng(seed_value: int) -> RngService:
	var rng := RngManager.create_service(seed_value)
	for stream_name in DataManager.get_stream_names():
		rng.get_stream(str(stream_name))
	return rng


func _new_sim(seed_value: int, env_id: String) -> WorldSimulator:
	return WorldSimulator.create_new(seed_value, env_id, _new_rng(seed_value))


func test_generator_same_seed_same_world() -> void:
	var a := _new_sim(20261226, "abundant")
	var b := _new_sim(20261226, "abundant")
	assert_true(a != null and b != null, "世界应能创建")
	if a == null or b == null:
		return
	assert_true(a.map.to_dict() == b.map.to_dict(), "相同种子应生成完全相同的地图")
	assert_eq(a.agents.size(), b.agents.size(), "初始人口数量一致")
	for i in range(a.agents.size()):
		assert_eq(a.agents[i].to_dict(), b.agents[i].to_dict(), "第 %d 位居民初始状态一致" % i)


func test_generator_different_seed_differs() -> void:
	var a := _new_sim(1, "abundant")
	var b := _new_sim(2, "abundant")
	assert_false(a.map.to_dict() == b.map.to_dict(), "不同种子应生成不同地图")


func test_environments_have_real_terrain_differences() -> void:
	var abundant := _new_sim(20261226, "abundant")
	var arid := _new_sim(20261226, "arid")
	var island := _new_sim(20261226, "island")
	assert_true(abundant != null and arid != null and island != null, "三种环境都应能生成")
	if abundant == null or arid == null or island == null:
		return
	for sim in [abundant, arid, island]:
		var m: WorldMap = (sim as WorldSimulator).map
		assert_true(m.terrain_count(WorldGenerator.TERRAIN_PLAIN) > 0, "%s 应有平原" % (sim as WorldSimulator).environment_id)
		assert_true(m.terrain_count(WorldGenerator.TERRAIN_FOREST) > 0, "%s 应有森林" % (sim as WorldSimulator).environment_id)
		assert_true(m.terrain_count(WorldGenerator.TERRAIN_RIVER) > 0, "%s 应有河流" % (sim as WorldSimulator).environment_id)
		assert_true(m.terrain_count(WorldGenerator.TERRAIN_MOUNTAIN) > 0, "%s 应有山地" % (sim as WorldSimulator).environment_id)

	var am := abundant.map
	var dm := arid.map
	var im := island.map
	assert_true(am.terrain_count(WorldGenerator.TERRAIN_FOREST) > dm.terrain_count(WorldGenerator.TERRAIN_FOREST), "丰饶之地森林多于干旱之地")
	assert_true(am.terrain_count(WorldGenerator.TERRAIN_RIVER) > dm.terrain_count(WorldGenerator.TERRAIN_RIVER), "丰饶之地河流多于干旱之地")
	assert_true(dm.terrain_count(WorldGenerator.TERRAIN_MOUNTAIN) > am.terrain_count(WorldGenerator.TERRAIN_MOUNTAIN), "干旱之地山地多于丰饶之地")
	assert_true(am.total_food() > dm.total_food(), "丰饶之地食物总量高于干旱之地")
	assert_true(am.total_wood() > dm.total_wood(), "丰饶之地木材总量高于干旱之地")
	assert_true(im.terrain_count(WorldGenerator.TERRAIN_OCEAN) > 0, "孤岛周围应有海洋")
	assert_eq(am.terrain_count(WorldGenerator.TERRAIN_OCEAN), 0, "丰饶之地没有海洋")
	assert_eq(dm.terrain_count(WorldGenerator.TERRAIN_OCEAN), 0, "干旱之地没有海洋")
	var island_passable := 0
	var abundant_passable := 0
	for y in range(am.height):
		for x in range(am.width):
			if am.is_passable(x, y):
				abundant_passable += 1
			if im.is_passable(x, y):
				island_passable += 1
	assert_true(island_passable < abundant_passable, "孤岛可通行区域少于丰饶之地")
	assert_true(im.total_food() < am.total_food(), "孤岛食物总量低于丰饶之地")


func test_map_round_trip_through_json() -> void:
	var sim := _new_sim(999, "island")
	var defs: Array = DataManager.get_terrain_defs()
	var json_text := JSON.stringify(sim.map.to_dict())
	var parsed: Variant = JSON.parse_string(json_text)
	var restored := WorldMap.from_dict(parsed, defs)
	assert_true(restored != null, "地图应能从 JSON 还原")
	if restored == null:
		return
	assert_eq(restored.width, sim.map.width, "宽度一致")
	assert_eq(restored.height, sim.map.height, "高度一致")
	assert_eq(restored.terrain, sim.map.terrain, "地形逐格一致")
	assert_eq(restored.food, sim.map.food, "食物逐格一致")
	assert_eq(restored.wood, sim.map.wood, "木材逐格一致")
	assert_eq(restored.fertility, sim.map.fertility, "肥沃度逐格一致")
	assert_eq(restored.owner_house, sim.map.owner_house, "产权占有状态一致")
	assert_eq(restored.owner_settlement, sim.map.owner_settlement, "聚落占有状态一致")


func test_pathfinder_routes_only_through_passable_cells() -> void:
	var sim := _new_sim(4242, "abundant")
	var pf: Pathfinder = sim.pathfinder()
	var start: Vector2i = sim.agents[0].cell()
	var target := Vector2i(-1, -1)
	for y in range(sim.map.height):
		for x in range(sim.map.width):
			if sim.map.is_passable(x, y) and Vector2i(x, y) != start and absi(x - start.x) + absi(y - start.y) <= 8:
				target = Vector2i(x, y)
				break
		if target.x >= 0:
			break
	assert_true(target.x >= 0, "应找到附近的可通行目标")
	var path: Array = pf.find_path(start, target)
	assert_true(path.size() >= 2, "应返回至少包含起点与终点的路径")
	if path.size() >= 2:
		assert_eq(path[0], start, "路径从起点出发")
		assert_eq(path[path.size() - 1], target, "路径抵达终点")
		for i in range(1, path.size()):
			var prev: Vector2i = path[i - 1]
			var cur: Vector2i = path[i]
			assert_true(sim.map.is_passable(cur.x, cur.y), "路径只经过可通行格")
			assert_eq(absi(cur.x - prev.x) + absi(cur.y - prev.y), 1, "路径每一步相邻")

	var blocked := Vector2i(-1, -1)
	for y in range(sim.map.height):
		for x in range(sim.map.width):
			if not sim.map.is_passable(x, y):
				blocked = Vector2i(x, y)
				break
		if blocked.x >= 0:
			break
	assert_true(blocked.x >= 0, "地图上应存在不可通行格")
	assert_true(pf.find_path(start, blocked).is_empty(), "不可通行目标不可达")


func test_initial_population_and_family_spatial_clustering() -> void:
	var sim := _new_sim(12345, "arid")
	assert_eq(sim.agents.size(), 20, "初始人口为 20")
	assert_eq(sim.families.size(), 4, "初始有 4 个家族")
	assert_eq(sim.tick, 0, "初始 tick 为 0")
	assert_eq(sim.year(), 0, "初始年份为 0")
	var seen_ids: Dictionary = {}
	for agent in sim.agents:
		var a: Agent = agent
		assert_false(seen_ids.has(a.id), "居民 id 唯一")
		seen_ids[a.id] = true
		assert_true(sim.map.is_passable(a.x, a.y), "居民出生在可通行格")
		assert_true(sim.families.has(a.family_id), "居民归属已存在的家族")
		assert_eq(a.house_id, -1, "初始没有住所")
		assert_eq(a.settlement_id, -1, "初始没有聚落")
		assert_true(a.age > 0.0, "年龄有效")
	for family in sim.families.values():
		var fam: Family = family
		assert_true(fam.member_ids.size() >= 4, "家族有初始成员")
		assert_ne(fam.color, Color.WHITE, "家族有识别颜色")
		# 初始家族成员应生活在相邻区域
		var sum := Vector2.ZERO
		for member_id in fam.member_ids:
			var member: Agent = sim.find_agent(int(member_id))
			if member != null:
				sum += Vector2(member.x, member.y)
		var centroid := sum / float(maxi(fam.member_ids.size(), 1))
		for member_id in fam.member_ids:
			var member: Agent = sim.find_agent(int(member_id))
			if member != null:
				assert_true(Vector2(member.x, member.y).distance_to(centroid) <= 8.0, "家族成员初始居住区域相近")


func test_agents_move_autonomously_and_goals_persist() -> void:
	var sim := _new_sim(20261226, "abundant")
	var start_positions: Dictionary = {}
	for agent in sim.agents:
		start_positions[(agent as Agent).id] = (agent as Agent).cell()
	var goal_changes: Dictionary = {}
	var prev_targets: Dictionary = {}
	var streak: Dictionary = {}
	var max_streak := 0
	for i in range(60):
		sim.step()
		for agent in sim.agents:
			var a: Agent = agent
			if a.long_term_goal.is_empty():
				continue
			var target: Variant = a.long_term_goal.get("target", null)
			if target == null:
				continue
			if prev_targets.has(a.id) and prev_targets[a.id] == target:
				streak[a.id] = int(streak.get(a.id, 1)) + 1
				max_streak = maxi(max_streak, int(streak[a.id]))
			else:
				if prev_targets.has(a.id) and prev_targets[a.id] != null:
					goal_changes[a.id] = int(goal_changes.get(a.id, 0)) + 1
				streak[a.id] = 1
			prev_targets[a.id] = target

	var moved := 0
	for agent in sim.agents:
		var a: Agent = agent
		if a.cell() != start_positions[a.id]:
			moved += 1
	assert_true(moved > 0, "60 tick 后应有居民在地图上移动")
	assert_true(max_streak >= 3, "长期目标应持续多个 tick，而不是每个 tick 重新选择")
	for agent in sim.agents:
		var a: Agent = agent
		assert_true(int(goal_changes.get(a.id, 0)) <= 6, "居民 %d 的长期目标不应频繁切换" % a.id)


func test_urgent_need_interrupts_and_preserves_long_term_goal() -> void:
	var sim := _new_sim(777, "abundant")
	for i in range(15):
		sim.step()
	var subject: Agent = null
	for agent in sim.agents:
		if not (agent as Agent).long_term_goal.is_empty():
			subject = agent
			break
	assert_true(subject != null, "运行若干 tick 后应有居民持有长期目标")
	if subject == null:
		return
	var saved_target: Variant = subject.long_term_goal.get("target", null)
	# 没有携带食物时，严重饥饿应触发紧急寻找食物
	subject.carrying_food = 0.0
	subject.hunger = 95.0
	sim.step()
	assert_eq(subject.state, Agent.STATE_URGENT, "严重饥饿触发紧急状态")
	assert_false(subject.urgent_goal.is_empty(), "紧急目标已建立")
	assert_eq(str(subject.urgent_goal.get("type", "")), "seek_food", "紧急目标为寻找食物")
	assert_eq(subject.long_term_goal.get("target", null), saved_target, "紧急响应期间长期目标保持不变")
	for i in range(3):
		# 模拟周围始终找不到食物：保持严重饥饿且没有携带食物
		subject.carrying_food = 0.0
		subject.hunger = 95.0
		sim.step()
		assert_eq(subject.long_term_goal.get("target", null), saved_target, "紧急响应持续期间长期目标仍被保留")
	subject.hunger = 10.0
	sim.step()
	assert_true(subject.urgent_goal.is_empty(), "紧急需求解除后清除紧急目标")
	assert_ne(subject.state, Agent.STATE_URGENT, "紧急解除后回到长期目标行动")
	assert_eq(subject.long_term_goal.get("target", null), saved_target, "紧急解除后恢复原长期目标")


func test_simulation_is_deterministic_across_runs() -> void:
	var a := _new_sim(31337, "island")
	var b := _new_sim(31337, "island")
	for i in range(40):
		a.step()
		b.step()
	assert_true(a.to_dict() == b.to_dict(), "相同种子与环境运行相同 tick 后世界状态完全一致")
