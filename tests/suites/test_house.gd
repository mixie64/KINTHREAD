extends TestCase
## P1-1 房屋系统测试：房屋数据与占用、产权/居住/家族分离、住房需求计算、
## 选址约束、建屋与入住、建造者死亡接手、人口下降取消多余项目、资源守恒、确定性。


func _new_rng(seed_value: int) -> RngService:
	var rng := RngManager.create_service(seed_value)
	for stream_name in DataManager.get_stream_names():
		rng.get_stream(str(stream_name))
	return rng


func _new_sim(seed_value: int, env_id: String) -> WorldSimulator:
	return WorldSimulator.create_new(seed_value, env_id, _new_rng(seed_value))


func _agent_cfg() -> Dictionary:
	return DataManager.get_sim_section("agent")


func _house_cfg() -> Dictionary:
	return DataManager.get_sim_section("house")


func _find_open_cell(sim: WorldSimulator, avoid: Array = []) -> Vector2i:
	var spacing := int(_house_cfg().get("house_spacing", 3))
	var hs: HouseSystem = sim.house_system()
	for y in range(sim.map.height):
		for x in range(sim.map.width):
			if not sim.map.is_passable(x, y) or sim.map.has_structure(x, y):
				continue
			var ok := true
			for hid in hs.houses.keys():
				var h: House = hs.houses[hid]
				if absi(h.x - x) + absi(h.y - y) < spacing:
					ok = false
					break
			if not ok:
				continue
			for av in avoid:
				var ac: Vector2i = av
				if absi(ac.x - x) + absi(ac.y - y) < spacing:
					ok = false
					break
			if ok:
				return Vector2i(x, y)
	return Vector2i(-1, -1)


func _expand_family(sim: WorldSimulator, family: Family, count: int) -> void:
	var added := 0
	for agent_v in sim.agents:
		if added >= count:
			break
		var agent: Agent = agent_v
		if not agent.alive or agent.family_id == family.id:
			continue
		var old_family: Family = sim.families.get(agent.family_id, null)
		if old_family != null:
			old_family.member_ids.erase(agent.id)
		agent.family_id = family.id
		family.member_ids.append(agent.id)
		added += 1


func _alive_members(sim: WorldSimulator, family: Family) -> Array:
	var result: Array = []
	for aid in family.member_ids:
		var a: Agent = sim.find_agent(int(aid))
		if a != null and a.alive:
			result.append(a)
	result.sort_custom(func(a: Agent, b: Agent) -> bool: return a.id < b.id)
	return result


func _adult_of_family(sim: WorldSimulator, family: Family) -> Agent:
	var min_age := float(_house_cfg().get("build_min_age", 16))
	for agent_v in sim.agents:
		var a: Agent = agent_v
		if a.alive and a.family_id == family.id and a.age >= min_age:
			return a
	return null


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


func _kill(agent: Agent, tick: int) -> void:
	agent.alive = false
	agent.health = 0.0
	agent.death_tick = tick
	agent.death_cause = "starvation"
	agent.state = Agent.STATE_DEAD
	agent.long_term_goal = {}
	agent.urgent_goal = {}


# ============ A. 房屋数据与地图占用 ============

func test_house_round_trip_and_map_occupancy() -> void:
	var sim := _new_sim(20261226, "abundant")
	assert_true(sim != null, "世界应能创建")
	if sim == null:
		return
	var hs: HouseSystem = sim.house_system()
	var family: Family = sim.families[0]
	_expand_family(sim, family, 6)
	assert_eq(hs.family_alive_count(family), 12, "家族扩展到 12 人")
	var cell := _find_open_cell(sim)
	assert_true(cell.x >= 0, "应找到可建房的空格")
	var house: House = hs.start_project(family, cell, 5)
	assert_true(house != null, "家族容量不足时应能开新项目")
	if house == null:
		return
	assert_eq(house.id, 1, "首栋房屋 id 为 1")
	assert_eq(house.owner_family_id, family.id, "产权归属家族")
	assert_eq(house.state, House.STATE_UNDER_CONSTRUCTION, "初始为在建状态")
	assert_eq(house.wood_invested, 0.0, "初始投入木材为 0")
	assert_almost_eq(house.build_progress(), 0.0, 0.0001, "初始进度为 0")
	var idx := sim.map.idx(cell.x, cell.y)
	assert_eq(int(sim.map.structure[idx]), WorldMap.STRUCTURE_HOUSE, "地图记录房屋占用")
	assert_eq(int(sim.map.owner_house[idx]), house.id, "地图记录房屋 id")
	assert_eq(sim.map.house_id_at(cell.x, cell.y), house.id, "查询格子房屋 id")
	assert_true(hs.house_at(cell.x, cell.y) == house, "按坐标查询房屋")
	assert_true(family.house_ids.has(house.id), "家族产权索引包含该房屋")
	assert_true(sim.map.is_passable(cell.x, cell.y), "房屋格仍可通行（居民要站上去建造与居住）")

	# JSON 往返
	var parsed: Variant = JSON.parse_string(JSON.stringify(house.to_dict()))
	var restored := House.from_dict(parsed)
	assert_true(restored.to_dict() == house.to_dict(), "房屋数据 JSON 往返一致")

	# 间距不足：相邻格不可再建房（家族此时仍需要第二栋）
	var spacing := int(_house_cfg().get("house_spacing", 3))
	if spacing > 1:
		var near := Vector2i(cell.x + 1, cell.y)
		assert_true(hs.start_project(family, near, 5) == null, "不满足房屋间距的格子不能建房")
	# 不可通行格不能建房
	var blocked := Vector2i(-1, -1)
	for y in range(sim.map.height):
		for x in range(sim.map.width):
			if not sim.map.is_passable(x, y):
				blocked = Vector2i(x, y)
				break
		if blocked.x >= 0:
			break
	assert_true(blocked.x >= 0, "地图上应存在不可通行格")
	assert_true(hs.start_project(family, blocked, 5) == null, "不可通行格不能建房")
	# 远处合法空格可以开始第二个项目
	var cell2 := _find_open_cell(sim)
	assert_true(cell2.x >= 0, "应找到第二块合法空地")
	var house2: House = hs.start_project(family, cell2, 6)
	assert_true(house2 != null, "12 人家庭容量不足时应能开第二个项目")
	if house2 != null:
		assert_eq(house2.id, 2, "第二栋房屋 id 递增")
		assert_ne(house2.cell(), house.cell(), "两栋房屋不重叠")


# ============ B. 产权 / 居住 / 家族分离 ============

func test_completion_assigns_residents_without_distance_limit_and_respects_capacity() -> void:
	var sim := _new_sim(20261226, "abundant")
	var hs: HouseSystem = sim.house_system()
	var family: Family = sim.families[0]
	var cap := int(_house_cfg().get("capacity", 6))
	# 扩展到 9 人：超过单栋容量，用于验证容量上限
	_expand_family(sim, family, 3)
	var members := _alive_members(sim, family)
	assert_eq(members.size(), 9, "家族有 9 名存活成员")
	var far_member: Agent = members[0]
	var site := _find_open_cell(sim)
	var far_cell := Vector2i(-1, -1)
	for y in range(sim.map.height):
		for x in range(sim.map.width):
			if sim.map.is_passable(x, y) and absi(x - site.x) + absi(y - site.y) >= 15:
				far_cell = Vector2i(x, y)
				break
		if far_cell.x >= 0:
			break
	assert_true(far_cell.x >= 0, "应找到远离房屋的可通行格")
	far_member.x = far_cell.x
	far_member.y = far_cell.y
	var far_pos_before := far_member.cell()
	var far_family_before := far_member.family_id

	var house: House = hs.start_project(family, site, 1)
	assert_true(house != null, "项目应创建成功")
	if house == null:
		return
	var builder: Agent = members[1]
	builder.x = site.x
	builder.y = site.y
	builder.carrying_wood = house.build_cost_wood
	var guard := 0
	while not house.is_complete() and guard < 100:
		hs.contribute_wood(house, builder, 0.5, 2)
		guard += 1
	assert_true(house.is_complete(), "投入足够木材后房屋完工")
	assert_almost_eq(house.wood_invested, house.build_cost_wood, 0.0001, "完工时木材投入等于成本")
	assert_eq(house.state, House.STATE_COMPLETE, "状态变为已建成")
	assert_eq(house.completed_tick, 2, "记录完工 tick")

	# 入住：按 Agent id 升序，为存活且无住所的家族成员分配，直到容量
	var expected: Array[int] = []
	for agent_v in members:
		if expected.size() >= cap:
			break
		expected.append((agent_v as Agent).id)
	assert_eq(house.resident_ids, expected, "按 Agent id 升序分配入住名额，不超过容量")
	assert_eq(house.resident_ids.size(), cap, "9 人家庭只有前 6 人入住一栋 6 容量房屋")
	for agent_v in members:
		var a: Agent = agent_v
		if expected.has(a.id):
			assert_eq(a.house_id, house.id, "入住者 house_id 指向房屋")
			assert_eq(a.anchor_x, site.x, "入住者活动锚点更新为房屋 x")
			assert_eq(a.anchor_y, site.y, "入住者活动锚点更新为房屋 y")
		else:
			assert_eq(a.house_id, -1, "超出容量的成员暂无住所")
	# 远处成员同样入住，且不被瞬间传送
	assert_true(house.resident_ids.has(far_member.id), "入住分配不受距离硬限制")
	assert_eq(far_member.cell(), far_pos_before, "入住不会瞬间传送居民")
	assert_eq(far_member.family_id, far_family_before, "入住不改变家族归属")
	assert_eq(house.owner_family_id, family.id, "产权仍归原家族")

	# 数据模型允许其他家族成员实际居住，但不改变产权归属与该成员的家族归属
	var other: Agent = null
	for agent_v in sim.agents:
		var a: Agent = agent_v
		if a.alive and a.family_id != family.id and a.house_id == -1:
			other = a
			break
	assert_true(other != null, "应存在其他家族的无住所成员")
	if other != null:
		var other_family_before := other.family_id
		house.resident_ids.append(other.id)
		other.house_id = house.id
		assert_eq(house.owner_family_id, family.id, "非产权家族入住不改变产权")
		assert_eq(other.family_id, other_family_before, "实际居住不改变家族关系")
		assert_eq(other.house_id, house.id, "house_id 记录实际居住地")


# ============ C. 住房需求计算 ============

func test_housing_demand_uses_capacity_and_counts_projects() -> void:
	var sim := _new_sim(20261226, "abundant")
	var hs: HouseSystem = sim.house_system()
	var cap := int(_house_cfg().get("capacity", 6))
	assert_eq(hs.required_houses(0), 0, "0 人不需要房屋")
	assert_eq(hs.required_houses(cap), 1, "刚好一栋容量需要 1 栋")
	assert_eq(hs.required_houses(cap + 1), 2, "超出容量需要 2 栋")
	assert_eq(hs.required_houses(cap * 2 + 1), 3, "13 人容量 6 需要 3 栋")
	var family: Family = sim.families[0]
	assert_eq(hs.family_alive_count(family), 6, "初始家族 6 人")
	assert_true(hs.family_needs_house(family), "初始没有房屋，需要建房")
	_expand_family(sim, family, 6)
	assert_eq(hs.family_alive_count(family), 12, "扩展到 12 人")
	var c1 := _find_open_cell(sim)
	var h1: House = hs.start_project(family, c1, 1)
	assert_true(h1 != null, "第一栋项目创建成功")
	assert_eq(hs.available_capacity(family), cap, "可用容量计入在建项目")
	assert_true(hs.family_needs_house(family), "12 人只有 6 容量，仍需要第二栋")
	var c2 := _find_open_cell(sim)
	var h2: House = hs.start_project(family, c2, 1)
	assert_true(h2 != null, "第二栋项目创建成功")
	assert_eq(hs.available_capacity(family), cap * 2, "已建成 + 在建容量都计入可用容量")
	assert_false(hs.family_needs_house(family), "可用容量满足 12 人后不再需要新项目")
	var c3 := _find_open_cell(sim)
	assert_true(hs.start_project(family, c3, 1) == null, "容量足够时拒绝启动新项目")
	# 完工一栋后可用容量不变（仍计入已建成）
	var giver: Agent = _adult_of_family(sim, family)
	giver.carrying_wood = h1.build_cost_wood
	while not h1.is_complete():
		hs.contribute_wood(h1, giver, 1.0, 2)
	assert_eq(hs.available_capacity(family), cap * 2, "完工后可用容量保持 12")
	assert_false(hs.family_needs_house(family), "已建成 + 在建容量足够时不再需要新项目")


func test_population_decline_prunes_unneeded_projects_without_losing_wood() -> void:
	var sim := _new_sim(20261226, "abundant")
	var hs: HouseSystem = sim.house_system()
	var family: Family = sim.families[0]
	_expand_family(sim, family, 6)
	assert_eq(hs.family_alive_count(family), 12, "家族 12 人，需要 2 栋房屋")
	var c1 := _find_open_cell(sim)
	var h1: House = hs.start_project(family, c1, 1)
	var c2 := _find_open_cell(sim)
	var h2: House = hs.start_project(family, c2, 1)
	assert_true(h1 != null and h2 != null, "两个在建项目创建成功")
	var c2_wood_before := float(sim.map.wood[sim.map.idx(c2.x, c2.y)])
	var giver: Agent = _adult_of_family(sim, family)
	giver.carrying_wood = 6.0
	sim._update_stats()
	var wood_before := float(sim.stats["total_wood"])
	hs.contribute_wood(h1, giver, 3.0, 2)
	hs.contribute_wood(h2, giver, 2.0, 2)
	assert_almost_eq(h1.wood_invested, 3.0, 0.0001, "项目一投入 3 木材")
	assert_almost_eq(h2.wood_invested, 2.0, 0.0001, "项目二投入 2 木材")
	# 人口下降到 5：7 名成员死亡
	var killed := 0
	for aid in family.member_ids.duplicate():
		if killed >= 7:
			break
		var a: Agent = sim.find_agent(int(aid))
		if a != null and a.alive:
			_kill(a, 2)
			killed += 1
	assert_eq(hs.family_alive_count(family), 5, "人口下降到 5 人")
	hs.maintain(3)
	assert_eq(hs.required_houses(5), 1, "5 人只需 1 栋房屋")
	assert_true(hs.house_by_id(h2.id) == null, "多余的较新在建项目被取消")
	assert_true(hs.house_by_id(h1.id) != null, "保留一个在建项目")
	assert_eq(int(sim.map.structure[sim.map.idx(c2.x, c2.y)]), WorldMap.STRUCTURE_NONE, "取消项目释放地图格子")
	assert_eq(int(sim.map.owner_house[sim.map.idx(c2.x, c2.y)]), -1, "取消项目清除房屋占用 id")
	assert_false(family.house_ids.has(h2.id), "取消项目移出家族产权索引")
	assert_almost_eq(float(sim.map.wood[sim.map.idx(c2.x, c2.y)]), c2_wood_before + 2.0, 0.05, "取消项目的已投入木材原地堆放")
	sim._update_stats()
	assert_almost_eq(float(sim.stats["total_wood"]), wood_before, 0.05, "取消项目不改变世界木材总量")
	# 可用容量（保留项目 6）= 需求（5 人 6）→ 不再需要新项目
	assert_false(hs.family_needs_house(family), "剩余容量足够时不再需要房屋")
	var c3 := _find_open_cell(sim)
	assert_true(hs.start_project(family, c3, 4) == null, "人口下降后不会启动多余项目")
	# 死亡居民不再计入需求：再死 1 人仍只需 1 栋
	var victim: Agent = _alive_members(sim, family)[0]
	_kill(victim, 4)
	hs.maintain(5)
	assert_true(hs.house_by_id(h1.id) != null, "仍有 4 人时保留唯一在建项目")
	assert_false(hs.family_needs_house(family), "需求随死亡减少")


# ============ D. 建屋行为与入住 ============

func test_building_starts_completes_and_residents_return_home() -> void:
	var sim := _new_sim(20261226, "abundant")
	var hs: HouseSystem = sim.house_system()
	var completed_tick := -1
	for i in range(600):
		sim.step()
		if hs.completed_count() >= 1:
			completed_tick = sim.tick
			break
	assert_true(completed_tick > 0, "丰饶之地应能自然启动并完成房屋建造")
	if completed_tick < 0:
		return
	var house: House = null
	for hid in hs.houses.keys():
		if (hs.houses[hid] as House).is_complete():
			house = hs.houses[hid]
			break
	assert_true(house != null, "应找到已建成房屋")
	if house == null:
		return
	assert_almost_eq(house.wood_invested, house.build_cost_wood, 0.0001, "完工时木材投入等于成本")
	assert_true(house.resident_ids.size() > 0, "完工后应有居民入住")
	assert_true(house.resident_ids.size() <= house.capacity, "入住人数不超过容量")
	var family: Family = sim.families[house.owner_family_id]
	assert_true(family.house_ids.has(house.id), "家族产权索引记录房屋")
	for rid in house.resident_ids:
		var a: Agent = sim.find_agent(int(rid))
		assert_true(a != null and a.alive, "居住者存活")
		if a != null:
			assert_eq(a.house_id, house.id, "居住者 house_id 指向房屋")
			assert_eq(a.anchor_x, house.x, "居住者锚点更新为房屋 x")
			assert_eq(a.anchor_y, house.y, "居住者锚点更新为房屋 y")
	# 继续运行：入住居民通过正常行动返回住所附近（不瞬间传送）
	var near_home := false
	for i in range(150):
		sim.step()
		for rid in house.resident_ids:
			var a: Agent = sim.find_agent(int(rid))
			if a != null and a.alive and absi(a.x - house.x) + absi(a.y - house.y) <= 4:
				near_home = true
				break
		if near_home:
			break
	assert_true(near_home, "入住居民会在后续行动中返回住所附近")
	# 木材守恒：地图 + 携带 + 房屋
	var res: ResourceSystem = sim.resource_system()
	var total_wood := res.map_wood_total() + res.agents_wood_total() + hs.wood_in_houses()
	assert_almost_eq(total_wood, float(sim.stats["total_wood"]), 0.05, "木材总量 = 地图 + 携带 + 房屋")
	var expected_wood := float(sim.stats["initial_wood"]) + float(sim.stats["cumulative_wood_regenerated"])
	assert_almost_eq(float(sim.stats["total_wood"]), expected_wood, 0.1, "木材账目恒等式")
	assert_true(float(sim.stats["total_wood_built"]) >= house.build_cost_wood, "记录入屋木材转移量")
	assert_true(float(sim.stats["house_wood"]) > 0.0, "房屋木材账目大于 0")


# ============ E. 建造者死亡接续 / 人口变化 ============

func test_builder_death_other_family_member_takes_over_project() -> void:
	var sim := _new_sim(20261226, "abundant")
	var hs: HouseSystem = sim.house_system()
	var family: Family = sim.families[0]
	var site := _find_open_cell(sim)
	var house: House = hs.start_project(family, site, 1)
	assert_true(house != null, "项目应创建成功")
	if house == null:
		return
	var builder: Agent = _adult_of_family(sim, family)
	assert_true(builder != null, "应存在成年建造者")
	builder.x = site.x
	builder.y = site.y
	builder.carrying_wood = 4.0
	hs.contribute_wood(house, builder, 4.0, 2)
	assert_almost_eq(house.wood_invested, 4.0, 0.0001, "建造者已投入一半木材")
	# 建造者死亡
	_kill(builder, 2)
	hs.prune_dead_residents()
	var completed := false
	for i in range(600):
		sim.step()
		if house.is_complete():
			completed = true
			break
	assert_true(completed, "建造者死亡后其他存活家族成员应接手并完成项目")
	assert_almost_eq(house.wood_invested, house.build_cost_wood, 0.0001, "剩余木材由其他成员补齐")
	assert_true(not house.resident_ids.has(builder.id), "死亡建造者不列入居住者")
	assert_eq(builder.house_id, -1, "死亡前无住所的建造者不获得住所")
	assert_true(house.resident_ids.size() > 0, "其他家族成员完工后入住")
	for rid in house.resident_ids:
		var a: Agent = sim.find_agent(int(rid))
		assert_true(a != null and a.alive, "居住者均为存活成员")


# ============ F. 守恒与确定性 ============

func test_wood_and_food_conservation_with_houses_every_tick() -> void:
	var sim := _new_sim(20261226, "abundant")
	var hs: HouseSystem = sim.house_system()
	for i in range(120):
		sim.step()
		var res: ResourceSystem = sim.resource_system()
		var house_wood := hs.wood_in_houses()
		var granary_wood := sim.granary_system().wood_in_granaries() if sim.granary_system() != null else 0.0
		var facility_wood := sim.facility_system().wood_in_facilities() if sim.facility_system() != null else 0.0
		var total_wood := res.map_wood_total() + res.agents_wood_total() + house_wood + granary_wood + facility_wood
		assert_almost_eq(total_wood, float(sim.stats["total_wood"]), 0.05, "tick %d：木材 = 地图 + 携带 + 房屋 + 粮仓 + 设施" % sim.tick)
		assert_almost_eq(float(sim.stats["house_wood"]), house_wood, 0.01, "tick %d：房屋木材账目一致" % sim.tick)
		var expected_wood := float(sim.stats["initial_wood"]) + float(sim.stats["cumulative_wood_regenerated"])
		assert_almost_eq(float(sim.stats["total_wood"]), expected_wood, 0.1, "tick %d：木材账目恒等式" % sim.tick)
		var expected_food := float(sim.stats["initial_food"]) + float(sim.stats["cumulative_food_regenerated"]) + float(sim.stats.get("farm_food_harvested", 0.0)) - float(sim.stats["cumulative_food_consumed"]) - float(sim.stats.get("farm_seed_used", 0.0))
		assert_almost_eq(float(sim.stats["total_food"]), expected_food, 0.05, "tick %d：食物账目恒等式" % sim.tick)
	assert_true(float(sim.stats["total_wood_built"]) > 0.0, "存在木材入屋转移记录")
	assert_almost_eq(float(sim.stats["cumulative_wood_consumed"]), 0.0, 0.0001, "P1-1 仍没有木材消费")


func test_same_seed_house_trajectory_deterministic_and_differs_by_seed() -> void:
	var a := _new_sim(20261226, "abundant")
	var b := _new_sim(20261226, "abundant")
	for i in range(100):
		a.step()
		b.step()
	assert_true(a.to_dict() == b.to_dict(), "同种子 100 tick 后含房屋的世界状态完全一致")
	assert_true(a.house_system().houses.size() > 0, "100 tick 内应已出现房屋项目")
	var c := _new_sim(20261227, "abundant")
	for i in range(100):
		c.step()
	assert_false(c.to_dict() == a.to_dict(), "不同种子产生不同的建屋与居民轨迹")


# ============ G. 多种子长跑观察 ============

func test_house_long_run_across_seeds() -> void:
	var seeds: Array[int] = [20261226, 7, 31337]
	for seed_value in seeds:
		var sim := _new_sim(seed_value, "abundant")
		var hs: HouseSystem = sim.house_system()
		for i in range(400):
			sim.step()
		var res: ResourceSystem = sim.resource_system()
		var granary_wood := sim.granary_system().wood_in_granaries() if sim.granary_system() != null else 0.0
		var facility_wood := sim.facility_system().wood_in_facilities() if sim.facility_system() != null else 0.0
		var wood_total := res.map_wood_total() + res.agents_wood_total() + hs.wood_in_houses() + granary_wood + facility_wood
		print("HOUSE_BALANCE seed=%d tick=%d alive=%d houses_completed=%d projects=%d residents=%d wood_built=%.1f house_wood=%.1f wood_ledger_diff=%.4f" % [
			seed_value, sim.tick, sim.alive_count(), hs.completed_count(), hs.project_count(), hs.total_residents(),
			float(sim.stats["total_wood_built"]), float(sim.stats["house_wood"]),
			wood_total - float(sim.stats["total_wood"]),
		])
		assert_true(hs.completed_count() >= 1, "种子 %d：丰饶之地应能完成至少一栋房屋（机制不长期停滞）" % seed_value)
		assert_true(hs.total_residents() > 0, "种子 %d：应有居民入住" % seed_value)
		assert_true(sim.alive_count() >= 14, "种子 %d：丰饶之地不应出现快速集体死亡" % seed_value)
		assert_almost_eq(wood_total, float(sim.stats["total_wood"]), 0.05, "种子 %d：木材总量 = 地图 + 携带 + 房屋 + 粮仓 + 设施" % seed_value)
		for agent_v in sim.agents:
			var a: Agent = agent_v
			if a.alive and a.house_id >= 0:
				var h: House = hs.house_by_id(a.house_id)
				assert_true(h != null and h.resident_ids.has(a.id), "种子 %d：存活居民的住所与居住名单一致" % seed_value)
