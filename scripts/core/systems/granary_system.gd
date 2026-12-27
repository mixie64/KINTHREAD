class_name GranarySystem
extends RefCounted
## C 阶段粮仓系统（最小可用）：氏族立项建造、存入/取出食物、库存账目。
## 食物从居民携带 ↔ 粮仓库存之间转移，不生成食物；总食物 = 地图 + 携带 + 粮仓。
## 暂不做粮食损耗、腐败与复杂分配制度。

const QUANT := 10000.0

var granaries: Dictionary = {}  # id -> Granary
var next_granary_id: int = 1

var _map: WorldMap
var _agents: Array
var _society: SocietySystem
var _resources: ResourceSystem
var _pathfinder: Pathfinder
var _history: WorldHistory = null
var _stats: Dictionary
var _rng: RandomNumberGenerator
var _cfg: Dictionary


func setup(map: WorldMap, agents: Array, society: SocietySystem, resources: ResourceSystem, pathfinder: Pathfinder, history: WorldHistory, stats: Dictionary, rng: RandomNumberGenerator, cfg: Dictionary) -> void:
	_map = map
	_agents = agents
	_society = society
	_resources = resources
	_pathfinder = pathfinder
	_history = history
	_stats = stats
	_rng = rng
	_cfg = cfg


func set_config(cfg: Dictionary) -> void:
	_cfg = cfg


func min_population() -> int:
	return maxi(int(_cfg.get("min_population", 4)), 1)


func deposit_keep() -> float:
	return float(_cfg.get("deposit_keep", 4.0))


func deposit_extra() -> float:
	return float(_cfg.get("deposit_extra", 2.0))


func withdraw_reserve() -> float:
	return float(_cfg.get("withdraw_reserve", 2.0))


func _q(value: float) -> float:
	return round(value * QUANT) / QUANT


func _bump(key: String, amount: float) -> void:
	_stats[key] = _q(float(_stats.get(key, 0.0)) + amount)


func granary_by_id(granary_id: int) -> Granary:
	return granaries.get(granary_id, null)


func granary_at(x: int, y: int) -> Granary:
	var gid := _map.granary_id_at(x, y)
	if gid < 0:
		return null
	return granaries.get(gid, null)


func granaries_owned_by_clan(clan_id: int) -> Array:
	var out: Array = []
	var ids: Array = granaries.keys()
	ids.sort()
	for gid in ids:
		var g: Granary = granaries[gid]
		if g.owner_clan_id == clan_id:
			out.append(g)
	return out


func project_of_clan(clan_id: int) -> Granary:
	var ids: Array = granaries.keys()
	ids.sort()
	for gid in ids:
		var g: Granary = granaries[gid]
		if g.owner_clan_id == clan_id and not g.is_complete():
			return g
	return null


func complete_of_clan(clan_id: int) -> Granary:
	var ids: Array = granaries.keys()
	ids.sort()
	for gid in ids:
		var g: Granary = granaries[gid]
		if g.owner_clan_id == clan_id and g.is_complete():
			return g
	return null


## 可用于取用的粮仓（氏族成员或共同使用氏族；优先有库存且最近）。
func accessible_granaries(agent: Agent) -> Array:
	var out: Array = []
	if _society == null:
		return out
	var agent_clans: Array[int] = _society.agent_clan_ids(agent)
	var ids: Array = granaries.keys()
	ids.sort()
	for gid in ids:
		var g: Granary = granaries[gid]
		if not g.is_complete():
			continue
		if agent_clans.has(g.owner_clan_id) or _has_shared_clan(g, agent_clans):
			out.append(g)
	return out


func _has_shared_clan(g: Granary, agent_clans: Array[int]) -> bool:
	for cid in g.user_clan_ids:
		if agent_clans.has(cid):
			return true
	return false


func can_use(g: Granary, agent: Agent) -> bool:
	if g == null or not g.is_complete() or _society == null:
		return false
	var agent_clans: Array[int] = _society.agent_clan_ids(agent)
	return agent_clans.has(g.owner_clan_id) or _has_shared_clan(g, agent_clans)


func total_stored_food() -> float:
	var sum := 0.0
	for gid in granaries.keys():
		sum += float((granaries[gid] as Granary).stored_food)
	return sum


func wood_in_granaries() -> float:
	var sum := 0.0
	for gid in granaries.keys():
		sum += float((granaries[gid] as Granary).wood_invested)
	return sum


func completed_count() -> int:
	var count := 0
	for gid in granaries.keys():
		if (granaries[gid] as Granary).is_complete():
			count += 1
	return count


# ============ 选址与建造 ============

func _site_allowed(cell: Vector2i) -> bool:
	if not _map.in_bounds(cell.x, cell.y) or not _map.is_passable(cell.x, cell.y):
		return false
	if _map.has_structure(cell.x, cell.y):
		return false
	var spacing := int(_cfg.get("site_spacing", 3))
	for gid in granaries.keys():
		var g: Granary = granaries[gid]
		if absi(g.x - cell.x) + absi(g.y - cell.y) < spacing:
			return false
	return true


func find_site(agent: Agent, clan_id: int) -> Vector2i:
	var radius := maxi(int(_cfg.get("site_radius", 8)), 1)
	var candidates := maxi(int(_cfg.get("site_candidates", 14)), 1)
	var center := Vector2i(agent.anchor_x, agent.anchor_y)
	# 优先靠近氏族已有房屋
	if _society != null:
		var clan: Clan = _society.clans.get(clan_id, null)
		if clan != null and clan.member_ids.size() > 0:
			var sum_x := 0
			var sum_y := 0
			var count := 0
			for aid in clan.member_ids:
				var m: Agent = null
				for agent_v in _agents:
					if (agent_v as Agent).id == int(aid):
						m = agent_v
						break
				if m != null and m.alive and m.house_id >= 0:
					sum_x += m.x
					sum_y += m.y
					count += 1
			if count > 0:
				center = Vector2i(sum_x / count, sum_y / count)
	for attempt in range(2):
		var best := Vector2i(-1, -1)
		var best_score := -INF
		for i in range(candidates):
			var dx := _rng.randi_range(-radius, radius)
			var dy := _rng.randi_range(-radius, radius)
			var cx := clampi(center.x + dx, 0, _map.width - 1)
			var cy := clampi(center.y + dy, 0, _map.height - 1)
			var cell := Vector2i(cx, cy)
			if not _site_allowed(cell):
				continue
			if _pathfinder.find_path(agent.cell(), cell).is_empty():
				continue
			var dist := float(absi(cx - agent.x) + absi(cy - agent.y))
			var score := -dist * 0.3
			# 附近食物/肥沃度略加分，便于居民就近存粮
			for dy2 in range(-2, 3):
				for dx2 in range(-2, 3):
					var nx := cx + dx2
					var ny := cy + dy2
					if _map.in_bounds(nx, ny) and _map.is_passable(nx, ny):
						var idx := _map.idx(nx, ny)
						score += float(_map.food[idx]) * 0.05 + float(_map.fertility[idx]) * 0.2
			if score > best_score:
				best_score = score
				best = cell
		if best != Vector2i(-1, -1):
			return best
		radius *= 2
	return Vector2i(-1, -1)


func start_project(clan_id: int, cell: Vector2i, tick: int) -> Granary:
	if clan_id < 0 or _society == null or not _society.clans.has(clan_id):
		return null
	if project_of_clan(clan_id) != null or complete_of_clan(clan_id) != null:
		return null
	if not _site_allowed(cell):
		return null
	var g := Granary.new()
	g.id = next_granary_id
	next_granary_id += 1
	g.x = cell.x
	g.y = cell.y
	g.owner_clan_id = clan_id
	g.user_clan_ids = [clan_id]
	g.state = Granary.STATE_UNDER_CONSTRUCTION
	g.build_cost_wood = float(_cfg.get("build_cost_wood", 10.0))
	g.capacity = float(_cfg.get("capacity", 40.0))
	g.created_tick = tick
	granaries[g.id] = g
	var idx := _map.idx(cell.x, cell.y)
	_map.structure[idx] = WorldMap.STRUCTURE_GRANARY
	_map.owner_granary[idx] = g.id
	if _history != null:
		var clan: Clan = _society.clans[clan_id]
		_history.add_event(tick, "granary_started", "氏族「%s」开始建造粮仓 #%d。" % [clan.name, g.id], cell.x, cell.y, [], -1, -1, {"granary_id": g.id, "clan_id": clan_id}, WorldHistory.SOURCE_AGENT)
	return g


func contribute_wood(granary: Granary, agent: Agent, amount: float, tick: int) -> float:
	if granary == null or granary.is_complete() or not agent.alive:
		return 0.0
	var remaining := granary.build_cost_wood - granary.wood_invested
	if remaining <= 0.0001:
		return 0.0
	var want := minf(amount, remaining)
	var moved := _resources.take_carried_wood(agent, want)
	if moved <= 0.0:
		return 0.0
	granary.wood_invested = _q(minf(granary.build_cost_wood, granary.wood_invested + moved))
	if granary.wood_invested >= granary.build_cost_wood - 0.0001:
		granary.wood_invested = granary.build_cost_wood
		granary.state = Granary.STATE_COMPLETE
		granary.completed_tick = tick
		_bump("granaries_built", 1.0)
		if _history != null and _society != null:
			var clan: Clan = _society.clans.get(granary.owner_clan_id, null)
			_history.add_event(tick, "granary_completed", "氏族「%s」的粮仓 #%d 建成（容量 %d）。" % [clan.name if clan != null else "未知", granary.id, int(granary.capacity)], granary.x, granary.y, [agent.id], -1, -1, {"granary_id": granary.id, "clan_id": granary.owner_clan_id}, WorldHistory.SOURCE_AGENT)
	return moved


# ============ 存入 / 取出 ============

func deposit(granary: Granary, agent: Agent, max_amount: float) -> float:
	if granary == null or not granary.is_complete() or not agent.alive:
		return 0.0
	if not can_use(granary, agent) or max_amount <= 0.0:
		return 0.0
	var room := granary.free_capacity()
	var want := minf(max_amount, room)
	if want <= 0.0:
		return 0.0
	var moved := _resources.take_carried_food(agent, want)
	if moved <= 0.0:
		return 0.0
	granary.stored_food = _q(minf(granary.capacity, granary.stored_food + moved))
	granary.total_deposited = _q(granary.total_deposited + moved)
	_bump("granary_food_deposited", moved)
	return moved


func withdraw(granary: Granary, agent: Agent, max_amount: float) -> float:
	if granary == null or not granary.is_complete() or not agent.alive:
		return 0.0
	if not can_use(granary, agent) or max_amount <= 0.0:
		return 0.0
	var want := minf(max_amount, granary.stored_food)
	if want <= 0.0:
		return 0.0
	var moved := _resources.add_carried_food(agent, want)
	if moved <= 0.0:
		return 0.0
	granary.stored_food = _q(maxf(0.0, granary.stored_food - moved))
	granary.total_withdrawn = _q(granary.total_withdrawn + moved)
	_bump("granary_food_withdrawn", moved)
	return moved


# ============ 每 tick 执行居民在粮仓格的建造/存取动作 ============

func handle_actions(tick: int) -> void:
	for agent_v in _agents:
		var agent: Agent = agent_v
		if not agent.alive:
			continue
		var goal: Dictionary = agent.long_term_goal
		var urgent := false
		if not agent.urgent_goal.is_empty() and str(agent.urgent_goal.get("type", "")) == "withdraw_food":
			goal = agent.urgent_goal
			urgent = true
		if goal.is_empty():
			continue
		var gtype := str(goal.get("type", ""))
		if gtype != "build_granary" and gtype != "deposit_food" and gtype != "withdraw_food":
			continue
		var target: Variant = goal.get("target", null)
		if not (target is Vector2i) or target != agent.cell():
			continue
		var g: Granary = granary_by_id(int(goal.get("granary_id", -1)))
		if g == null or g.cell() != agent.cell():
			agent.long_term_goal = {}
			continue
		if gtype == "build_granary":
			if g.is_complete():
				agent.long_term_goal = {}
				agent.state = Agent.STATE_IDLE
				continue
			var moved := contribute_wood(g, agent, float(_cfg.get("build_wood_per_tick", 0.5)), tick)
			if moved > 0.0:
				agent.state = Agent.STATE_BUILDING
			if g.is_complete() or agent.carrying_wood <= 0.0001 or moved <= 0.0:
				agent.long_term_goal = {}
		elif gtype == "deposit_food":
			var keep := float(_cfg.get("deposit_keep", 1.5))
			var surplus := agent.carrying_food - keep
			if surplus <= 0.0001 or g.free_capacity() <= 0.0001:
				agent.long_term_goal = {}
				continue
			var amount := minf(surplus, float(_cfg.get("deposit_per_tick", 3.0)))
			var moved2 := deposit(g, agent, amount)
			agent.state = Agent.STATE_WORKING
			if moved2 <= 0.0 or agent.carrying_food - keep <= 0.0001 or g.free_capacity() <= 0.0001:
				agent.long_term_goal = {}
		elif gtype == "withdraw_food":
			var carry_cap := float(DataManager.get_sim_section("agent").get("carry_cap_food", 6.0))
			var target_amount := float(_cfg.get("withdraw_target", 2.0))
			var want := minf(target_amount - agent.carrying_food, carry_cap - agent.carrying_food)
			if want <= 0.0001 or g.stored_food <= 0.0001:
				_clear_goal(agent, urgent)
				continue
			var moved3 := withdraw(g, agent, want)
			agent.state = Agent.STATE_WORKING
			if moved3 <= 0.0 or g.stored_food <= 0.0001 or agent.carrying_food >= target_amount - 0.0001:
				_clear_goal(agent, urgent)


func _clear_goal(agent: Agent, urgent: bool) -> void:
	if urgent:
		agent.urgent_goal = {}
	else:
		agent.long_term_goal = {}


# ============ 序列化 ============

func to_dict() -> Dictionary:
	var items: Dictionary = {}
	var ids: Array = granaries.keys()
	ids.sort()
	for gid in ids:
		items[str(int(gid))] = (granaries[gid] as Granary).to_dict()
	return {
		"next_granary_id": next_granary_id,
		"granaries": items,
	}


func from_dict(data: Dictionary) -> void:
	granaries.clear()
	next_granary_id = int(data.get("next_granary_id", 1))
	var items: Variant = data.get("granaries", {})
	if items is Dictionary:
		for key in (items as Dictionary).keys():
			var g := Granary.from_dict((items as Dictionary)[key])
			granaries[g.id] = g
			if g.id >= next_granary_id:
				next_granary_id = g.id + 1
