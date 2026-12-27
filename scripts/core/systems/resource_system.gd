class_name ResourceSystem
extends RefCounted
## 资源系统：地图资源再生、采集转移、进食消耗与资源账目。
## 所有对 map.food / map.wood / agent.carrying_* 的修改都必须经过本系统，便于守恒核算。
## 账目约定（P0-2）：
##   食物总量 = 初始食物 + 累计再生 - 累计进食消耗（采集只是地图 → 携带的转移）
##   木材总量 = 初始木材 + 累计再生（P0-2 没有木材消费）
##   死亡 Agent 携带的资源仍计入世界总量；total_*_gathered 只记录转移量。

const QUANT := 10000.0

var _map: WorldMap
var _agents: Array
var _env_cfg: Dictionary
var _terrain_defs: Array
var _cfg: Dictionary
var _stats: Dictionary = {}
var _food_mult: float = 1.0
var _wood_mult: float = 1.0
var _active_agents: Array = []
var _active_bound: bool = false
var _dead_food: float = 0.0
var _dead_wood: float = 0.0
## 再生预计算：可通行格子的索引、上限与单次增量，避免每 4 tick 重复读取地形字典
var _regen_idx: PackedInt32Array = PackedInt32Array()
var _regen_fmax: PackedFloat32Array = PackedFloat32Array()
var _regen_fgain: PackedFloat32Array = PackedFloat32Array()
var _regen_wmax: PackedFloat32Array = PackedFloat32Array()
var _regen_wgain: PackedFloat32Array = PackedFloat32Array()


## 绑定活跃人口列表；死亡居民携带的资源合计单独缓存，避免每 tick 遍历全部历史人口。
func bind_active_agents(active: Array, all_agents: Array) -> void:
	_active_agents = active
	_active_bound = true
	_dead_food = 0.0
	_dead_wood = 0.0
	for agent_v in all_agents:
		var a: Agent = agent_v
		if not a.alive:
			_dead_food += a.carrying_food
			_dead_wood += a.carrying_wood
	_dead_food = _q(_dead_food)
	_dead_wood = _q(_dead_wood)


func on_agent_death(agent: Agent) -> void:
	if not _active_bound or agent == null:
		return
	_dead_food = _q(_dead_food + agent.carrying_food)
	_dead_wood = _q(_dead_wood + agent.carrying_wood)


func setup(map: WorldMap, agents: Array, env_cfg: Dictionary, terrain_defs: Array, cfg: Dictionary, stats: Dictionary) -> void:
	_map = map
	_agents = agents
	_env_cfg = env_cfg
	_terrain_defs = terrain_defs
	_cfg = cfg
	_stats = stats
	_food_mult = float(env_cfg.get("food_multiplier", 1.0))
	_wood_mult = float(env_cfg.get("wood_multiplier", 1.0))
	_precompute_regen()


func _precompute_regen() -> void:
	_regen_idx.clear()
	_regen_fmax.clear()
	_regen_fgain.clear()
	_regen_wmax.clear()
	_regen_wgain.clear()
	var food_scale := float(_cfg.get("food_regen_scale", 0.0))
	var wood_scale := float(_cfg.get("wood_regen_scale", 0.0))
	var fert_factor := float(_cfg.get("fertility_regen_factor", 0.5))
	for y in range(_map.height):
		for x in range(_map.width):
			if not _map.is_passable(x, y):
				continue
			var i := _map.idx(x, y)
			var def := _terrain_def(i)
			var fert := float(_map.fertility[i])
			_regen_idx.append(i)
			_regen_fmax.append(float(def.get("food_max", 0.0)) * _food_mult)
			_regen_fgain.append(float(def.get("food_regen", 0.0)) * _food_mult * food_scale * (fert_factor + fert))
			_regen_wmax.append(float(def.get("wood_max", 0.0)) * _wood_mult)
			_regen_wgain.append(float(def.get("wood_regen", 0.0)) * _wood_mult * wood_scale * (fert_factor + fert))


func _q(value: float) -> float:
	return round(value * QUANT) / QUANT


func _terrain_def(cell_index: int) -> Dictionary:
	var tid := int(_map.terrain[cell_index])
	if tid >= 0 and tid < _terrain_defs.size():
		return _terrain_defs[tid]
	return {}


func food_cap_at(x: int, y: int) -> float:
	if not _map.in_bounds(x, y):
		return 0.0
	return float(_terrain_def(_map.idx(x, y)).get("food_max", 0.0)) * _food_mult


func wood_cap_at(x: int, y: int) -> float:
	if not _map.in_bounds(x, y):
		return 0.0
	return float(_terrain_def(_map.idx(x, y)).get("wood_max", 0.0)) * _wood_mult


func regen_interval_ticks() -> int:
	return maxi(int(_cfg.get("regen_interval_ticks", 4)), 1)


## 固定 tick 再生：仅可通行地形参与；受肥沃度与地形参数影响；不超过格子上限、不为负。
## 返回本次实际增量 {"food": x, "wood": y}，并累计到 regenerated 账目。
func regenerate(tick: int) -> Dictionary:
	var added_food := 0.0
	var added_wood := 0.0
	if tick % regen_interval_ticks() != 0:
		return {"food": 0.0, "wood": 0.0}
	if _regen_idx.is_empty():
		_precompute_regen()
	for k in range(_regen_idx.size()):
		var i := _regen_idx[k]
		var fmax := _regen_fmax[k]
		var fgain := _regen_fgain[k]
		if fgain > 0.0 and fmax > 0.0 and float(_map.food[i]) < fmax:
			var old_f := float(_map.food[i])
			var new_f := minf(fmax, old_f + fgain)
			_map.food[i] = new_f
			added_food += new_f - old_f
		var wmax := _regen_wmax[k]
		var wgain := _regen_wgain[k]
		if wgain > 0.0 and wmax > 0.0 and float(_map.wood[i]) < wmax:
			var old_w := float(_map.wood[i])
			var new_w := minf(wmax, old_w + wgain)
			_map.wood[i] = new_w
			added_wood += new_w - old_w
	if added_food > 0.0:
		_stats["cumulative_food_regenerated"] = _q(float(_stats.get("cumulative_food_regenerated", 0.0)) + _q(added_food))
	if added_wood > 0.0:
		_stats["cumulative_wood_regenerated"] = _q(float(_stats.get("cumulative_wood_regenerated", 0.0)) + _q(added_wood))
	return {"food": added_food, "wood": added_wood}


## 从 Agent 当前所在格采集食物到携带（不改变世界总量，只记录转移量）。
func gather_food(agent: Agent, max_amount: float) -> float:
	if not agent.alive or max_amount <= 0.0:
		return 0.0
	var i := _map.idx(agent.x, agent.y)
	var old := float(_map.food[i])
	var room := float(_cfg.get("carry_cap_food", 6.0)) - agent.carrying_food
	var take := minf(max_amount, minf(float(old), room))
	take = floorf(take * QUANT + 0.000001) / QUANT
	if take <= 0.0:
		return 0.0
	_map.food[i] = maxf(0.0, float(old) - take)
	agent.carrying_food = _q(agent.carrying_food + take)
	_stats["total_food_gathered"] = _q(float(_stats.get("total_food_gathered", 0.0)) + take)
	return take


## 从 Agent 当前所在格采集木材到携带。
func gather_wood(agent: Agent, max_amount: float) -> float:
	if not agent.alive or max_amount <= 0.0:
		return 0.0
	var i := _map.idx(agent.x, agent.y)
	var old := float(_map.wood[i])
	var room := float(_cfg.get("carry_cap_wood", 8.0)) - agent.carrying_wood
	var take := minf(max_amount, minf(float(old), room))
	take = floorf(take * QUANT + 0.000001) / QUANT
	if take <= 0.0:
		return 0.0
	_map.wood[i] = maxf(0.0, float(old) - take)
	agent.carrying_wood = _q(agent.carrying_wood + take)
	_stats["total_wood_gathered"] = _q(float(_stats.get("total_wood_gathered", 0.0)) + take)
	return take


## 从 Agent 携带中取出木材用于建房（不改变世界总量，只记录转移量 total_wood_built）。
func take_carried_wood(agent: Agent, max_amount: float) -> float:
	if not agent.alive or max_amount <= 0.0 or agent.carrying_wood <= 0.0:
		return 0.0
	var take := minf(max_amount, agent.carrying_wood)
	take = floorf(take * QUANT + 0.000001) / QUANT
	if take <= 0.0:
		return 0.0
	agent.carrying_wood = _q(maxf(0.0, agent.carrying_wood - take))
	_stats["total_wood_built"] = _q(float(_stats.get("total_wood_built", 0.0)) + take)
	return take


## 进食消耗携带食物，累计到 consumed 账目。
func consume_food(agent: Agent, max_amount: float) -> float:
	var take := minf(max_amount, agent.carrying_food)
	take = floorf(take * QUANT + 0.000001) / QUANT
	if take <= 0.0:
		return 0.0
	agent.carrying_food = _q(maxf(0.0, agent.carrying_food - take))
	_stats["cumulative_food_consumed"] = _q(float(_stats.get("cumulative_food_consumed", 0.0)) + take)
	return take


## 临时新生儿生存规则（照料制度尚未实现）：幼年居民从当前格或附近（search_radius 内）有食物的格
## 消耗少量食物，不采集、不携带；地图食物减少计入累计进食消耗，保持资源守恒。
## 附近找不到食物时返回 0（此时幼年居民按普通饥饿规则受损，环境极端时仍会死亡）。
## B2-2 照料制度实现后，将由照料者分享食物替代本临时机制。
func subsistence_consume(agent: Agent, max_amount: float, search_radius: int = 0) -> float:
	if not agent.alive or max_amount <= 0.0:
		return 0.0
	var target_idx := -1
	var r := maxi(search_radius, 0)
	for dist in range(0, r + 1):
		if target_idx >= 0:
			break
		for dy in range(-dist, dist + 1):
			for dx in range(-dist, dist + 1):
				if absi(dx) + absi(dy) != dist:
					continue
				var cx := agent.x + dx
				var cy := agent.y + dy
				if not _map.in_bounds(cx, cy) or not _map.is_passable(cx, cy):
					continue
				var idx := _map.idx(cx, cy)
				if float(_map.food[idx]) > 0.0:
					target_idx = idx
					break
			if target_idx >= 0:
				break
	if target_idx < 0:
		return 0.0
	var old := float(_map.food[target_idx])
	var take := minf(old, max_amount)
	take = floorf(take * QUANT + 0.000001) / QUANT
	if take <= 0.0:
		return 0.0
	_map.food[target_idx] = maxf(0.0, float(old) - take)
	_stats["cumulative_food_consumed"] = _q(float(_stats.get("cumulative_food_consumed", 0.0)) + take)
	_stats["newborn_food_consumed"] = _q(float(_stats.get("newborn_food_consumed", 0.0)) + take)
	return take


## B2-2 照料喂食：从照料者携带食物中扣除并转移给被照料幼童（不生成新食物，计入消耗与幼年食物消耗）。
func care_feed(caregiver: Agent, dependent: Agent, max_amount: float) -> float:
	if not caregiver.alive or not dependent.alive or max_amount <= 0.0 or caregiver.carrying_food <= 0.0:
		return 0.0
	var take := minf(max_amount, caregiver.carrying_food)
	take = floorf(take * QUANT + 0.000001) / QUANT
	if take <= 0.0:
		return 0.0
	caregiver.carrying_food = _q(maxf(0.0, caregiver.carrying_food - take))
	_stats["cumulative_food_consumed"] = _q(float(_stats.get("cumulative_food_consumed", 0.0)) + take)
	_stats["newborn_food_consumed"] = _q(float(_stats.get("newborn_food_consumed", 0.0)) + take)
	_stats["care_food_consumed"] = _q(float(_stats.get("care_food_consumed", 0.0)) + take)
	return take


## 从居民携带食物中取出（用于存入粮仓；只做携带 → 外部库存的转移，不改消耗账目）。
func take_carried_food(agent: Agent, max_amount: float) -> float:
	if not agent.alive or max_amount <= 0.0 or agent.carrying_food <= 0.0:
		return 0.0
	var take := minf(max_amount, agent.carrying_food)
	take = floorf(take * QUANT + 0.000001) / QUANT
	if take <= 0.0:
		return 0.0
	agent.carrying_food = _q(maxf(0.0, agent.carrying_food - take))
	return take


## 把库存食物放入居民携带（用于从粮仓取用；不超过携带上限；不改消耗账目）。
func add_carried_food(agent: Agent, max_amount: float) -> float:
	if not agent.alive or max_amount <= 0.0:
		return 0.0
	var room := float(_cfg.get("carry_cap_food", 6.0)) - agent.carrying_food
	var add := minf(max_amount, room)
	add = floorf(add * QUANT + 0.000001) / QUANT
	if add <= 0.0:
		return 0.0
	agent.carrying_food = _q(agent.carrying_food + add)
	return add


func map_food_total() -> float:
	var sum := 0.0
	for i in range(_map.food.size()):
		sum += float(_map.food[i])
	return sum


func map_wood_total() -> float:
	var sum := 0.0
	for i in range(_map.wood.size()):
		sum += float(_map.wood[i])
	return sum


## 全体 Agent（含死亡 Agent）携带的食物总量。
func agents_food_total() -> float:
	var sum := _dead_food if _active_bound else 0.0
	var list: Array = _active_agents if _active_bound else _agents
	for agent in list:
		sum += (agent as Agent).carrying_food
	return sum


func agents_wood_total() -> float:
	var sum := _dead_wood if _active_bound else 0.0
	var list: Array = _active_agents if _active_bound else _agents
	for agent in list:
		sum += (agent as Agent).carrying_wood
	return sum
