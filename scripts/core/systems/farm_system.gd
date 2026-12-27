class_name FarmSystem
extends RefCounted
## D 阶段最小农业系统：适合土地（平原 + 肥沃度 + 近水源）、播种（消耗种子食物）、
## 生长（受肥力与环境倍率影响）、成熟收获（产出计入 farm_food_harvested，作为新食物来源）。
## 劳动时间由 AgentSystem.farm 要求居民在田格停留若干 tick；暂不做季节/天气/病虫害/土壤化学。

const QUANT := 10000.0

var farms: Dictionary = {}  # id -> Farm
var next_farm_id: int = 1

var _map: WorldMap
var _agents: Array
var _society: SocietySystem
var _resources: ResourceSystem
var _pathfinder: Pathfinder
var _history: WorldHistory = null
var _stats: Dictionary
var _rng: RandomNumberGenerator
var _cfg: Dictionary
var _env_mult: float = 1.0


func setup(map: WorldMap, agents: Array, society: SocietySystem, resources: ResourceSystem, pathfinder: Pathfinder, history: WorldHistory, stats: Dictionary, rng: RandomNumberGenerator, cfg: Dictionary, env_food_multiplier: float = 1.0) -> void:
	_map = map
	_agents = agents
	_society = society
	_resources = resources
	_pathfinder = pathfinder
	_history = history
	_stats = stats
	_rng = rng
	_cfg = cfg
	_env_mult = maxf(env_food_multiplier, 0.1)


func set_config(cfg: Dictionary) -> void:
	_cfg = cfg


func enabled() -> bool:
	return bool(_cfg.get("enabled", true))


func seed_food() -> float:
	return float(_cfg.get("seed_food", 0.5))


func yield_food() -> float:
	return float(_cfg.get("yield_food", 6.0))


func grow_ticks() -> float:
	return maxf(float(_cfg.get("grow_ticks", 120)), 1.0)


func plant_labor_ticks() -> int:
	return maxi(int(_cfg.get("plant_labor_ticks", 8)), 1)


func harvest_labor_ticks() -> int:
	return maxi(int(_cfg.get("harvest_labor_ticks", 6)), 1)


func min_population() -> int:
	return maxi(int(_cfg.get("min_population", 4)), 1)


func max_farms_for_clan(clan_id: int, agents: Array) -> int:
	var pop := 0
	if _society != null:
		pop = _society.clan_population(clan_id, agents)
	var per := maxi(int(_cfg.get("farms_per_population", 8)), 1)
	var cap := maxi(int(_cfg.get("max_farms_per_clan", 3)), 1)
	return clampi(pop / per, 1, cap)


func _q(value: float) -> float:
	return round(value * QUANT) / QUANT


func _bump(key: String, amount: float) -> void:
	_stats[key] = _q(float(_stats.get(key, 0.0)) + amount)


func farm_by_id(farm_id: int) -> Farm:
	return farms.get(farm_id, null)


func farm_at(x: int, y: int) -> Farm:
	var fid := _map.farm_id_at(x, y)
	if fid < 0:
		return null
	return farms.get(fid, null)


func farms_owned_by_clan(clan_id: int) -> Array:
	var out: Array = []
	var ids: Array = farms.keys()
	ids.sort()
	for fid in ids:
		var f: Farm = farms[fid]
		if f.owner_clan_id == clan_id:
			out.append(f)
	return out


func completed_count() -> int:
	return farms.size()


func record_labor_tick() -> void:
	_bump("farm_labor_ticks", 1.0)


func total_harvested() -> float:
	var sum := 0.0
	for fid in farms.keys():
		sum += float((farms[fid] as Farm).total_harvested)
	return sum


# ============ 选址与开垦 ============

func _near_water(cell: Vector2i, radius: int) -> bool:
	for dy in range(-radius, radius + 1):
		for dx in range(-radius, radius + 1):
			if absi(dx) + absi(dy) > radius:
				continue
			var nx := cell.x + dx
			var ny := cell.y + dy
			if not _map.in_bounds(nx, ny):
				continue
			if _map.terrain_at(nx, ny) == WorldGenerator.TERRAIN_RIVER:
				return true
	return false


func _site_allowed(cell: Vector2i) -> bool:
	if not _map.in_bounds(cell.x, cell.y) or not _map.is_passable(cell.x, cell.y):
		return false
	if _map.terrain_at(cell.x, cell.y) != WorldGenerator.TERRAIN_PLAIN:
		return false
	if _map.has_structure(cell.x, cell.y):
		return false
	var idx := _map.idx(cell.x, cell.y)
	if float(_map.fertility[idx]) < float(_cfg.get("fertility_min", 0.35)):
		return false
	if not _near_water(cell, int(_cfg.get("water_radius", 4))):
		return false
	var spacing := int(_cfg.get("farm_spacing", 2))
	for fid in farms.keys():
		var f: Farm = farms[fid]
		if absi(f.x - cell.x) + absi(f.y - cell.y) < spacing:
			return false
	return true


func find_site(agent: Agent, _clan_id: int) -> Vector2i:
	var radius := maxi(int(_cfg.get("site_radius", 8)), 1)
	var candidates := maxi(int(_cfg.get("site_candidates", 14)), 1)
	var center := Vector2i(agent.anchor_x, agent.anchor_y)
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
			var idx := _map.idx(cx, cy)
			var dist := float(absi(cx - agent.x) + absi(cy - agent.y))
			var score := float(_map.fertility[idx]) * 3.0 - dist * 0.25
			if score > best_score:
				best_score = score
				best = cell
		if best != Vector2i(-1, -1):
			return best
		radius *= 2
	return Vector2i(-1, -1)


func create_farm(clan_id: int, cell: Vector2i, tick: int) -> Farm:
	if clan_id < 0 or _society == null or not _society.clans.has(clan_id):
		return null
	if not _site_allowed(cell):
		return null
	if farms_owned_by_clan(clan_id).size() >= max_farms_for_clan(clan_id, _agents):
		return null
	var f := Farm.new()
	f.id = next_farm_id
	next_farm_id += 1
	f.x = cell.x
	f.y = cell.y
	f.owner_clan_id = clan_id
	f.created_tick = tick
	farms[f.id] = f
	var idx := _map.idx(cell.x, cell.y)
	_map.structure[idx] = WorldMap.STRUCTURE_FARM
	_map.owner_farm[idx] = f.id
	_bump("farms_created", 1.0)
	if _history != null:
		var clan: Clan = _society.clans[clan_id]
		_history.add_event(tick, "farm_cleared", "氏族「%s」开垦农田 #%d。" % [clan.name, f.id], cell.x, cell.y, [], -1, -1, {"farm_id": f.id, "clan_id": clan_id}, WorldHistory.SOURCE_AGENT)
	return f


# ============ 播种、生长、收获 ============

func plant(farm: Farm, agent: Agent, tick: int) -> bool:
	if farm == null or farm.state != Farm.STATE_EMPTY or not agent.alive:
		return false
	if agent.cell() != farm.cell():
		return false
	var seed := seed_food()
	if agent.carrying_food < seed - 0.0001:
		return false
	var taken := _resources.take_carried_food(agent, seed)
	if taken < seed - 0.0001:
		return false
	farm.state = Farm.STATE_GROWING
	farm.growth = 0.0
	farm.pending_yield = 0.0
	farm.planted_tick = tick
	farm.total_planted = _q(farm.total_planted + taken)
	_bump("farm_seed_used", taken)
	if _history != null:
		_history.add_event(tick, "farm_planted", "居民 #%d 在农田 #%d 播种（消耗种子 %.2f）。" % [agent.id, farm.id, taken], farm.x, farm.y, [agent.id], -1, -1, {"farm_id": farm.id, "seed_food": taken}, WorldHistory.SOURCE_AGENT)
	return true


func update_growth(tick: int) -> void:
	if not enabled():
		return
	var ids: Array = farms.keys()
	ids.sort()
	for fid in ids:
		var f: Farm = farms[fid]
		if f.state != Farm.STATE_GROWING:
			continue
		var idx := _map.idx(f.x, f.y)
		var factor := clampf(0.5 + float(_map.fertility[idx]), 0.5, 1.5) * _env_mult
		f.growth = minf(1.0, _q(f.growth + factor / grow_ticks()))
		if f.growth >= 1.0 - 0.0001:
			f.growth = 1.0
			f.state = Farm.STATE_RIPE
			f.ripe_tick = tick
			f.pending_yield = _q(yield_food() * factor)
			if _history != null:
				_history.add_event(tick, "farm_ripe", "农田 #%d 的作物成熟（预计产量 %.1f）。" % [f.id, f.pending_yield], f.x, f.y, [], -1, -1, {"farm_id": f.id}, WorldHistory.SOURCE_NATURAL)


func harvest(farm: Farm, agent: Agent, tick: int) -> float:
	if farm == null or farm.state != Farm.STATE_RIPE or not agent.alive:
		return 0.0
	if agent.cell() != farm.cell():
		return 0.0
	if farm.pending_yield <= 0.0001:
		farm.state = Farm.STATE_EMPTY
		return 0.0
	var moved := _resources.add_carried_food(agent, farm.pending_yield)
	if moved <= 0.0:
		return 0.0
	farm.pending_yield = _q(maxf(0.0, farm.pending_yield - moved))
	farm.total_harvested = _q(farm.total_harvested + moved)
	_bump("farm_food_harvested", moved)
	if _history != null:
		_history.add_event(tick, "farm_harvested", "居民 #%d 收获农田 #%d（本次 %.1f，累计 %.1f）。" % [agent.id, farm.id, moved, farm.total_harvested], farm.x, farm.y, [agent.id], -1, -1, {"farm_id": farm.id, "harvested": moved, "remaining": farm.pending_yield}, WorldHistory.SOURCE_AGENT)
	if farm.pending_yield <= 0.0001:
		farm.pending_yield = 0.0
		farm.growth = 0.0
		farm.state = Farm.STATE_EMPTY
		_bump("farms_harvested", 1.0)
	return moved


# ============ 序列化 ============

func to_dict() -> Dictionary:
	var items: Dictionary = {}
	var ids: Array = farms.keys()
	ids.sort()
	for fid in ids:
		items[str(int(fid))] = (farms[fid] as Farm).to_dict()
	return {
		"next_farm_id": next_farm_id,
		"farms": items,
	}


func from_dict(data: Dictionary) -> void:
	farms.clear()
	next_farm_id = int(data.get("next_farm_id", 1))
	var items: Variant = data.get("farms", {})
	if items is Dictionary:
		for key in (items as Dictionary).keys():
			var f := Farm.from_dict((items as Dictionary)[key])
			farms[f.id] = f
			if f.id >= next_farm_id:
				next_farm_id = f.id + 1
