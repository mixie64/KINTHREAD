class_name HouseSystem
extends RefCounted
## 房屋系统：只管理房屋数据、项目状态、木材投入、完工与入住分配。
## 居民是否建房、何时建房由 AgentSystem 决定；木材转移经 ResourceSystem.take_carried_wood 记账。
## 依赖关系：ResourceSystem → HouseSystem → AgentSystem → WorldSimulator 统一编排。

const QUANT := 10000.0

var houses: Dictionary = {}
var next_house_id: int = 1

var _map: WorldMap
var _agents: Array
var _families: Dictionary
var _resources: ResourceSystem
var _pathfinder: Pathfinder
var _cfg: Dictionary
var _history: WorldHistory = null
var _agent_lookup: Dictionary = {}


func bind_agent_lookup(lookup: Dictionary) -> void:
	_agent_lookup = lookup


func setup(map: WorldMap, agents: Array, families: Dictionary, resources: ResourceSystem, pathfinder: Pathfinder, cfg: Dictionary) -> void:
	_map = map
	_agents = agents
	_families = families
	_resources = resources
	_pathfinder = pathfinder
	_cfg = cfg


## 刷新房屋配置（切换演化模式时调用）。
func set_config(cfg: Dictionary) -> void:
	_cfg = cfg


## 可选绑定世界历史（用于记录房屋开工/完工事件）。
func bind_history(history: WorldHistory) -> void:
	_history = history


func _q(value: float) -> float:
	return round(value * QUANT) / QUANT


func capacity_per_house() -> int:
	return maxi(int(_cfg.get("capacity", 6)), 1)


func house_by_id(house_id: int) -> House:
	return houses.get(house_id, null)


func house_at(x: int, y: int) -> House:
	var hid := _map.house_id_at(x, y)
	if hid < 0:
		return null
	return houses.get(hid, null)


func houses_owned_by(family_id: int) -> Array:
	var result: Array = []
	var fam: Family = _families.get(family_id, null)
	if fam != null:
		for hid in fam.house_ids:
			var h: House = houses.get(int(hid), null)
			if h != null and h.owner_family_id == family_id:
				result.append(h)
		return result
	var ids: Array = houses.keys()
	ids.sort()
	for hid in ids:
		var h2: House = houses[hid]
		if h2.owner_family_id == family_id:
			result.append(h2)
	return result


## 家族最早的在建项目（id 最小）；没有则返回 null。
func first_project_of(family_id: int) -> House:
	var fam: Family = _families.get(family_id, null)
	if fam != null:
		var best: House = null
		for hid in fam.house_ids:
			var h: House = houses.get(int(hid), null)
			if h != null and not h.is_complete() and (best == null or h.id < best.id):
				best = h
		return best
	var ids: Array = houses.keys()
	ids.sort()
	for hid2 in ids:
		var h2: House = houses[hid2]
		if h2.owner_family_id == family_id and not h2.is_complete():
			return h2
	return null


func completed_count() -> int:
	var count := 0
	for hid in houses.keys():
		if (houses[hid] as House).is_complete():
			count += 1
	return count


func project_count() -> int:
	var count := 0
	for hid in houses.keys():
		if not (houses[hid] as House).is_complete():
			count += 1
	return count


func total_residents() -> int:
	var count := 0
	for hid in houses.keys():
		count += (houses[hid] as House).resident_ids.size()
	return count


## 当前存放在所有房屋（含在建项目）中的木材总量。
func wood_in_houses() -> float:
	var sum := 0.0
	for hid in houses.keys():
		sum += (houses[hid] as House).wood_invested
	return sum


func _agent_by_id(agent_id: int) -> Agent:
	if not _agent_lookup.is_empty():
		return _agent_lookup.get(agent_id, null)
	for agent in _agents:
		var a: Agent = agent
		if a.id == agent_id:
			return a
	return null


## 把居民加入房屋居住者名单（容量校验；不改产权、不传送，仅设置住所与活动锚点）。
func add_resident(house: House, agent: Agent) -> bool:
	if house == null or agent == null or not agent.alive:
		return false
	if house.resident_ids.has(agent.id):
		return false
	if house.resident_ids.size() >= house.capacity:
		return false
	house.resident_ids.append(agent.id)
	agent.house_id = house.id
	agent.anchor_x = house.x
	agent.anchor_y = house.y
	return true


func family_alive_count(family: Family) -> int:
	var count := 0
	for aid in family.member_ids:
		var a := _agent_by_id(int(aid))
		if a != null and a.alive:
			count += 1
	return count


## 所需房屋数 = ceil(存活成员数 / 单栋容量)
func required_houses(alive_count: int) -> int:
	if alive_count <= 0:
		return 0
	var cap := capacity_per_house()
	return int(ceil(float(alive_count) / float(cap)))


## 可用容量 = 已建成房屋容量 + 在建房屋容量
func available_capacity(family: Family) -> int:
	var total := 0
	for hid in family.house_ids:
		var h: House = houses.get(int(hid), null)
		if h != null:
			total += h.capacity
	return total


func family_needs_house(family: Family) -> bool:
	var required_capacity := required_houses(family_alive_count(family)) * capacity_per_house()
	return available_capacity(family) < required_capacity


# ============ 选址 ============

## 选址：可通行、无建筑、满足房屋间距；评估候选格周围一定半径内的食物、水源与可通行面积；
## 同时考虑与家族中心/既有房屋的距离，并保证居民实际可达。
func find_build_site(agent: Agent, family: Family, rng: RandomNumberGenerator) -> Vector2i:
	var radius := maxi(int(_cfg.get("site_radius", 10)), 1)
	var candidates := maxi(int(_cfg.get("site_candidates", 16)), 1)
	var center := Vector2i(agent.anchor_x, agent.anchor_y)
	var family_house_cell := Vector2i(-1, -1)
	var owned := houses_owned_by(family.id)
	for h in owned:
		var house: House = h
		if house.is_complete():
			family_house_cell = house.cell()
			center = family_house_cell
			break
	for attempt in range(2):
		var best := Vector2i(-1, -1)
		var best_score := -INF
		for i in range(candidates):
			var dx := rng.randi_range(-radius, radius)
			var dy := rng.randi_range(-radius, radius)
			var cx := clampi(center.x + dx, 0, _map.width - 1)
			var cy := clampi(center.y + dy, 0, _map.height - 1)
			var cell := Vector2i(cx, cy)
			if not _site_allowed(cell):
				continue
			if _pathfinder.find_path(agent.cell(), cell).is_empty():
				continue
			var score := _site_score(cell, center, family_house_cell)
			if score > best_score:
				best_score = score
				best = cell
		if best != Vector2i(-1, -1):
			return best
		radius *= 2
	return Vector2i(-1, -1)


func _site_allowed(cell: Vector2i) -> bool:
	if not _map.in_bounds(cell.x, cell.y):
		return false
	if not _map.is_passable(cell.x, cell.y):
		return false
	if _map.has_structure(cell.x, cell.y):
		return false
	var spacing := int(_cfg.get("house_spacing", 3))
	for hid in houses.keys():
		var h: House = houses[hid]
		if absi(h.x - cell.x) + absi(h.y - cell.y) < spacing:
			return false
	return true


func _site_score(cell: Vector2i, center: Vector2i, family_house_cell: Vector2i) -> float:
	var scan := maxi(int(_cfg.get("site_scan_radius", 4)), 1)
	var food_sum := 0.0
	var water_count := 0
	var passable_count := 0
	var scanned := 0
	for dy in range(-scan, scan + 1):
		for dx in range(-scan, scan + 1):
			var nx := cell.x + dx
			var ny := cell.y + dy
			if not _map.in_bounds(nx, ny):
				continue
			scanned += 1
			var idx := _map.idx(nx, ny)
			var tid := int(_map.terrain[idx])
			if _map.is_passable(nx, ny):
				passable_count += 1
				food_sum += float(_map.food[idx])
			elif tid == WorldGenerator.TERRAIN_RIVER:
				water_count += 1
	var scanned_f := float(maxi(scanned, 1))
	var food_avg := food_sum / scanned_f
	var passable_ratio := float(passable_count) / scanned_f
	var water_score := minf(float(water_count), float(_cfg.get("site_water_cap", 4))) * float(_cfg.get("site_water_weight", 0.8))
	var dist_center := float(absi(cell.x - center.x) + absi(cell.y - center.y))
	var score := food_avg * float(_cfg.get("site_food_weight", 1.0)) \
		+ water_score \
		+ passable_ratio * float(_cfg.get("site_passable_weight", 3.0)) \
		- dist_center * float(_cfg.get("site_anchor_weight", 0.08))
	if family_house_cell.x >= 0:
		var dist_house := float(absi(cell.x - family_house_cell.x) + absi(cell.y - family_house_cell.y))
		score -= dist_house * float(_cfg.get("site_family_house_weight", 0.15))
	return score


# ============ 项目生命周期 ============

## 家族可用容量不足时开新项目；否则返回 null（由 AgentSystem 决定是否来调用）。
func start_project(family: Family, cell: Vector2i, tick: int) -> House:
	if family == null or not family_needs_house(family):
		return null
	if not _site_allowed(cell):
		return null
	var house := House.new()
	house.id = next_house_id
	next_house_id += 1
	house.x = cell.x
	house.y = cell.y
	house.owner_family_id = family.id
	house.state = House.STATE_UNDER_CONSTRUCTION
	house.wood_invested = 0.0
	house.build_cost_wood = float(_cfg.get("build_cost_wood", 8.0))
	house.capacity = capacity_per_house()
	house.max_durability = float(_cfg.get("max_durability", 100.0))
	house.durability = house.max_durability
	house.created_tick = tick
	house.completed_tick = -1
	houses[house.id] = house
	var idx := _map.idx(cell.x, cell.y)
	_map.structure[idx] = WorldMap.STRUCTURE_HOUSE
	_map.owner_house[idx] = house.id
	if not family.house_ids.has(house.id):
		family.house_ids.append(house.id)
	if _history != null:
		_history.add_event(tick, "house_started", "家族「%s」开始建造房屋 #%d。" % [family.name, house.id], cell.x, cell.y, [], family.id, -1, {"house_id": house.id}, WorldHistory.SOURCE_AGENT)
	return house


## 投入木材：经 ResourceSystem.take_carried_wood 从 Agent 携带扣除，转入房屋 wood_invested。
func contribute_wood(house: House, agent: Agent, amount: float, tick: int) -> float:
	if house == null or house.is_complete() or not agent.alive:
		return 0.0
	var remaining := house.build_cost_wood - house.wood_invested
	if remaining <= 0.0001:
		return 0.0
	var want := minf(amount, remaining)
	var moved := _resources.take_carried_wood(agent, want)
	if moved <= 0.0:
		return 0.0
	house.wood_invested = _q(minf(house.build_cost_wood, house.wood_invested + moved))
	if house.wood_invested >= house.build_cost_wood - 0.0001:
		house.wood_invested = house.build_cost_wood
		house.state = House.STATE_COMPLETE
		house.completed_tick = tick
		assign_residents(house)
		if _history != null:
			var fam: Family = _families.get(house.owner_family_id, null)
			var fam_name := fam.name if fam != null else "无主"
			_history.add_event(tick, "house_completed", "家族「%s」的房屋 #%d 建成，%d 位居民入住。" % [fam_name, house.id, house.resident_ids.size()], house.x, house.y, [agent.id], house.owner_family_id, -1, {"house_id": house.id, "residents": house.resident_ids.size()}, WorldHistory.SOURCE_AGENT)
	return moved


## 完工入住：按 Agent id 升序，为产权家族中存活且尚无住所的成员分配名额，直到容量上限。
## 不限制距离、不瞬间传送；入住者更新 house_id 与活动锚点，之后通过正常行动返回住所。
func assign_residents(house: House) -> void:
	var family: Family = _families.get(house.owner_family_id, null)
	if family == null:
		return
	for agent_v in _agents:
		var agent: Agent = agent_v
		if house.resident_ids.size() >= house.capacity:
			break
		if not agent.alive or agent.house_id >= 0:
			continue
		if agent.family_id != house.owner_family_id:
			continue
		house.resident_ids.append(agent.id)
		agent.house_id = house.id
		agent.anchor_x = house.x
		agent.anchor_y = house.y


## 每个 tick 开始前按当前存活人口重算住房需求：可用容量过剩时取消多余的在建项目。
func maintain(tick: int) -> void:
	var fam_ids: Array = _families.keys()
	fam_ids.sort()
	for fid in fam_ids:
		var family: Family = _families[fid]
		var alive := family_alive_count(family)
		var required := required_houses(alive)
		var cap := capacity_per_house()
		var available := available_capacity(family)
		if available <= required * cap:
			continue
		var projects: Array = []
		for hid in family.house_ids:
			var h: House = houses.get(int(hid), null)
			if h != null and not h.is_complete():
				projects.append(h)
		# 优先取消最新开始的项目
		projects.sort_custom(func(a: House, b: House) -> bool: return a.id > b.id)
		for p in projects:
			if available <= required * cap:
				break
			var project: House = p
			available -= project.capacity
			_cancel_project(project)


## 取消在建项目：已投入木材原地堆放在该格（世界木材总量不变），释放格子与产权索引。
func _cancel_project(house: House) -> void:
	var idx := _map.idx(house.x, house.y)
	if house.wood_invested > 0.0:
		_map.wood[idx] = float(_map.wood[idx]) + house.wood_invested
		house.wood_invested = 0.0
	_map.structure[idx] = WorldMap.STRUCTURE_NONE
	_map.owner_house[idx] = -1
	var family: Family = _families.get(house.owner_family_id, null)
	if family != null:
		family.house_ids.erase(house.id)
	houses.erase(house.id)


## 死亡居民从 resident_ids 移除；Agent.house_id 保留为最后住所（历史信息）。
func prune_dead_residents() -> void:
	for hid in houses.keys():
		var house: House = houses[hid]
		if house.resident_ids.is_empty():
			continue
		var kept: Array[int] = []
		for rid in house.resident_ids:
			var a := _agent_by_id(int(rid))
			if a != null and a.alive:
				kept.append(int(rid))
		house.resident_ids = kept


## 把居民迁入另一栋已建成房屋：从旧住所居住名单移除并加入新住所（容量校验）。
## 只更新居住数据与 Agent.house_id/anchor，不改变产权、家庭、氏族或亲属关系。
func move_resident(house: House, agent: Agent) -> bool:
	if house == null or agent == null or not agent.alive:
		return false
	if not house.is_complete():
		return false
	if agent.house_id == house.id and house.resident_ids.has(agent.id):
		return true
	var already_in := house.resident_ids.has(agent.id)
	if not already_in and house.resident_ids.size() >= house.capacity:
		return false
	var old_house: House = houses.get(agent.house_id, null)
	if old_house != null and old_house.id != house.id:
		old_house.resident_ids.erase(agent.id)
	if not already_in:
		house.resident_ids.append(agent.id)
	agent.house_id = house.id
	agent.anchor_x = house.x
	agent.anchor_y = house.y
	return true


## 确定性的可用建址搜索：以 center 为中心由近到远扫描，返回第一个满足可通行/无建筑/房屋间距的格子。
func find_open_site_near(center: Vector2i, radius: int = 10) -> Vector2i:
	for ring in range(0, radius + 1):
		for dy in range(-ring, ring + 1):
			for dx in range(-ring, ring + 1):
				if maxi(absi(dx), absi(dy)) != ring:
					continue
				var cx := clampi(center.x + dx, 0, _map.width - 1)
				var cy := clampi(center.y + dy, 0, _map.height - 1)
				var cell := Vector2i(cx, cy)
				if _site_allowed(cell):
					return cell
	return Vector2i(-1, -1)


## 婚后新居制直接建立的新住所（已建成；不消耗木材，不计入建造账目；每桩婚姻最多调用一次）。
func create_completed_house(owner_family_id: int, cell: Vector2i, tick: int) -> House:
	if not _site_allowed(cell):
		return null
	var house := House.new()
	house.id = next_house_id
	next_house_id += 1
	house.x = cell.x
	house.y = cell.y
	house.owner_family_id = owner_family_id
	house.state = House.STATE_COMPLETE
	house.wood_invested = 0.0
	house.build_cost_wood = 0.0
	house.capacity = capacity_per_house()
	house.max_durability = float(_cfg.get("max_durability", 100.0))
	house.durability = house.max_durability
	house.created_tick = tick
	house.completed_tick = tick
	houses[house.id] = house
	var idx := _map.idx(cell.x, cell.y)
	_map.structure[idx] = WorldMap.STRUCTURE_HOUSE
	_map.owner_house[idx] = house.id
	var family: Family = _families.get(owner_family_id, null)
	if family != null and not family.house_ids.has(house.id):
		family.house_ids.append(house.id)
	return house


# ============ 序列化 ============

func to_dict() -> Dictionary:
	var items: Dictionary = {}
	for hid in houses.keys():
		items[str(hid)] = (houses[hid] as House).to_dict()
	return {
		"next_house_id": next_house_id,
		"houses": items,
	}


func load_from_dict(data: Dictionary) -> void:
	houses.clear()
	next_house_id = int(data.get("next_house_id", 1))
	var items: Variant = data.get("houses", {})
	if items is Dictionary:
		for key in (items as Dictionary).keys():
			var h := House.from_dict((items as Dictionary)[key])
			houses[h.id] = h
			if h.id >= next_house_id:
				next_house_id = h.id + 1
