class_name FacilitySystem
extends RefCounted
## E 阶段社会基础设施系统（最小可用）：
##  - 公共场所 plaza：周期性集体活动，参与者相互增加熟悉度；
##  - 工坊 workshop：氏族成员采集食物/木材获得工具加成；
##  - 祭祀场所 ritual_site：氏族图腾仪式，参与者增加熟悉度并写入历史。
## 建筑由氏族成年居民采集木材并共同建造；不实现复杂制度、仪式规则或设施等级。

const QUANT := 10000.0

var facilities: Dictionary = {}  # id -> Facility
var next_facility_id: int = 1
## 本轮集体活动已到场者：facility_id -> {agent_id: true}
var _attendees: Dictionary = {}
var _last_gathering_cycle: Dictionary = {}  # facility_id -> int

var _map: WorldMap
var _agents: Array
var _society: SocietySystem
var _resources: ResourceSystem
var _pathfinder: Pathfinder
var _history: WorldHistory = null
var _stats: Dictionary
var _relationships: RelationshipSystem = null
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
	_attendees.clear()
	_last_gathering_cycle.clear()


func bind_relationships(relationships: RelationshipSystem) -> void:
	_relationships = relationships


func set_config(cfg: Dictionary) -> void:
	_cfg = cfg


func enabled() -> bool:
	return bool(_cfg.get("enabled", true))


func min_population() -> int:
	return maxi(int(_cfg.get("min_population", 5)), 1)


func gathering_interval() -> int:
	return maxi(int(_cfg.get("gathering_interval_ticks", 60)), 1)


func gathering_duration() -> int:
	return maxi(int(_cfg.get("gathering_duration_ticks", 10)), 1)


func _q(value: float) -> float:
	return round(value * QUANT) / QUANT


func _bump(key: String, amount: float) -> void:
	_stats[key] = _q(float(_stats.get(key, 0.0)) + amount)


func facility_by_id(facility_id: int) -> Facility:
	return facilities.get(facility_id, null)


func facility_at(x: int, y: int) -> Facility:
	var fid := _map.facility_id_at(x, y)
	if fid < 0:
		return null
	return facilities.get(fid, null)


func facilities_owned_by_clan(clan_id: int) -> Array:
	var out: Array = []
	var ids: Array = facilities.keys()
	ids.sort()
	for fid in ids:
		var f: Facility = facilities[fid]
		if f.owner_clan_id == clan_id:
			out.append(f)
	return out


func project_of_clan(clan_id: int) -> Facility:
	var ids: Array = facilities.keys()
	ids.sort()
	for fid in ids:
		var f: Facility = facilities[fid]
		if f.owner_clan_id == clan_id and not f.is_complete():
			return f
	return null


func complete_of_clan_and_type(clan_id: int, type: String) -> Facility:
	var ids: Array = facilities.keys()
	ids.sort()
	for fid in ids:
		var f: Facility = facilities[fid]
		if f.owner_clan_id == clan_id and f.type == type and f.is_complete():
			return f
	return null


func completed_count() -> int:
	var count := 0
	for fid in facilities.keys():
		if (facilities[fid] as Facility).is_complete():
			count += 1
	return count


func wood_in_facilities() -> float:
	var sum := 0.0
	for fid in facilities.keys():
		sum += float((facilities[fid] as Facility).wood_invested)
	return sum


func next_facility_type_for_clan(clan_id: int) -> String:
	if not enabled() or _society == null or not _society.clans.has(clan_id):
		return ""
	var clan: Clan = _society.clans[clan_id]
	for type in [Facility.TYPE_PLAZA, Facility.TYPE_WORKSHOP, Facility.TYPE_RITUAL_SITE]:
		if complete_of_clan_and_type(clan_id, type) != null:
			continue
		if type == Facility.TYPE_RITUAL_SITE and clan.totem_id < 0:
			continue
		return type
	return ""


## 工坊工具加成：氏族拥有已建成工坊时，成员采集效率提升（返回倍率，如 1.25）。
func gather_speed_multiplier(agent: Agent) -> float:
	if not enabled() or _society == null or agent.clan_id < 0:
		return 1.0
	for cid in _society.agent_clan_ids(agent):
		if complete_of_clan_and_type(cid, Facility.TYPE_WORKSHOP) != null:
			return 1.0 + float(_cfg.get("workshop_gather_bonus", 0.25))
	return 1.0


func build_cost_for(type: String) -> float:
	var costs: Variant = _cfg.get("build_cost_wood", {})
	if costs is Dictionary and (costs as Dictionary).has(type):
		return float((costs as Dictionary)[type])
	return 6.0


# ============ 选址与建造 ============

func _site_allowed(cell: Vector2i) -> bool:
	if not _map.in_bounds(cell.x, cell.y) or not _map.is_passable(cell.x, cell.y):
		return false
	if _map.has_structure(cell.x, cell.y):
		return false
	var spacing := int(_cfg.get("site_spacing", 3))
	for fid in facilities.keys():
		var f: Facility = facilities[fid]
		if absi(f.x - cell.x) + absi(f.y - cell.y) < spacing:
			return false
	return true


func find_site(agent: Agent, _clan_id: int) -> Vector2i:
	var radius := maxi(int(_cfg.get("site_radius", 8)), 1)
	var candidates := maxi(int(_cfg.get("site_candidates", 12)), 1)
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
			var dist := float(absi(cx - agent.x) + absi(cy - agent.y))
			var score := -dist * 0.3
			if score > best_score:
				best_score = score
				best = cell
		if best != Vector2i(-1, -1):
			return best
		radius *= 2
	return Vector2i(-1, -1)


func start_project(clan_id: int, type: String, cell: Vector2i, tick: int) -> Facility:
	if not enabled() or clan_id < 0 or _society == null or not _society.clans.has(clan_id):
		return null
	if not Facility.TYPE_NAMES.has(type):
		return null
	if project_of_clan(clan_id) != null or complete_of_clan_and_type(clan_id, type) != null:
		return null
	if not _site_allowed(cell):
		return null
	var f := Facility.new()
	f.id = next_facility_id
	next_facility_id += 1
	f.x = cell.x
	f.y = cell.y
	f.type = type
	f.owner_clan_id = clan_id
	f.state = Facility.STATE_UNDER_CONSTRUCTION
	f.build_cost_wood = build_cost_for(type)
	f.created_tick = tick
	facilities[f.id] = f
	var idx := _map.idx(cell.x, cell.y)
	_map.structure[idx] = WorldMap.STRUCTURE_FACILITY
	_map.owner_facility[idx] = f.id
	if _history != null:
		var clan: Clan = _society.clans[clan_id]
		_history.add_event(tick, "facility_started", "氏族「%s」开始建造%s #%d。" % [clan.name, f.type_name(), f.id], cell.x, cell.y, [], -1, -1, {"facility_id": f.id, "clan_id": clan_id, "facility_type": type}, WorldHistory.SOURCE_AGENT)
	return f


func contribute_wood(facility: Facility, agent: Agent, amount: float, tick: int) -> float:
	if facility == null or facility.is_complete() or not agent.alive:
		return 0.0
	var remaining := facility.build_cost_wood - facility.wood_invested
	if remaining <= 0.0001:
		return 0.0
	var moved := _resources.take_carried_wood(agent, minf(amount, remaining))
	if moved <= 0.0:
		return 0.0
	facility.wood_invested = _q(minf(facility.build_cost_wood, facility.wood_invested + moved))
	if facility.wood_invested >= facility.build_cost_wood - 0.0001:
		facility.wood_invested = facility.build_cost_wood
		facility.state = Facility.STATE_COMPLETE
		facility.completed_tick = tick
		_bump("facilities_built", 1.0)
		if _history != null and _society != null:
			var clan: Clan = _society.clans.get(facility.owner_clan_id, null)
			_history.add_event(tick, "facility_completed", "氏族「%s」的%s #%d 建成。" % [clan.name if clan != null else "未知", facility.type_name(), facility.id], facility.x, facility.y, [agent.id], -1, -1, {"facility_id": facility.id, "clan_id": facility.owner_clan_id, "facility_type": facility.type}, WorldHistory.SOURCE_AGENT)
	return moved


func handle_actions(tick: int) -> void:
	for agent_v in _agents:
		var agent: Agent = agent_v
		if not agent.alive:
			continue
		var goal: Dictionary = agent.long_term_goal
		if goal.is_empty() or str(goal.get("type", "")) != "build_facility":
			continue
		var target: Variant = goal.get("target", null)
		if not (target is Vector2i) or target != agent.cell():
			continue
		var f: Facility = facility_by_id(int(goal.get("facility_id", -1)))
		if f == null or f.cell() != agent.cell():
			agent.long_term_goal = {}
			continue
		if f.is_complete():
			agent.long_term_goal = {}
			continue
		var moved := contribute_wood(f, agent, float(_cfg.get("build_wood_per_tick", 0.5)), tick)
		if moved > 0.0:
			agent.state = Agent.STATE_BUILDING
		if f.is_complete() or agent.carrying_wood <= 0.0001 or moved <= 0.0:
			agent.long_term_goal = {}


# ============ 周期性集体活动 / 仪式 ============

## 当前 tick 是否处于集体活动窗口内。
func in_gathering_window(tick: int) -> bool:
	if not enabled():
		return false
	var interval := gathering_interval()
	var cycle := tick % interval
	return cycle < gathering_duration()


## 居民可参加的已建成公共场所/祭祀场所（氏族所有，按 id 升序）。
func gathering_sites_for(agent: Agent) -> Array:
	var out: Array = []
	if _society == null:
		return out
	for cid in _society.agent_clan_ids(agent):
		for type in [Facility.TYPE_PLAZA, Facility.TYPE_RITUAL_SITE]:
			var f := complete_of_clan_and_type(cid, type)
			if f != null and not out.has(f):
				out.append(f)
	out.sort_custom(func(a: Facility, b: Facility) -> bool: return a.id < b.id)
	return out


func update_use(tick: int) -> void:
	if not enabled():
		return
	var interval := gathering_interval()
	var duration := gathering_duration()
	var cycle := tick % interval
	var cycle_id := tick / interval
	if cycle >= duration:
		return
	var ids: Array = facilities.keys()
	ids.sort()
	for fid_v in ids:
		var f: Facility = facilities[fid_v]
		if not f.is_complete() or (f.type != Facility.TYPE_PLAZA and f.type != Facility.TYPE_RITUAL_SITE):
			continue
		if not _attendees.has(f.id):
			_attendees[f.id] = {}
		# 到场的氏族成年成员（本 tick 在设施格上且状态为参与集体活动/停留）
		for agent_v in _agents:
			var a: Agent = agent_v
			if not a.alive or a.cell() != f.cell():
				continue
			if _society == null or not _society.agent_clan_ids(a).has(f.owner_clan_id):
				continue
			(_attendees[f.id] as Dictionary)[a.id] = true
		# 活动窗口结束：结算本次集体活动的熟悉度与历史
		if cycle == duration - 1:
			var att: Dictionary = _attendees[f.id]
			var ids_list: Array = att.keys()
			ids_list.sort()
			var min_att := maxi(int(_cfg.get("gathering_min_attendees", 2)), 1)
			if ids_list.size() >= min_att:
				var gain := float(_cfg.get("gathering_familiarity", 0.5))
				if _relationships != null:
					for i in range(ids_list.size()):
						for j in range(i + 1, ids_list.size()):
							_relationships.record_social_interaction(int(ids_list[i]), int(ids_list[j]), gain, tick)
				f.gatherings_held += 1
				f.total_attendees += ids_list.size()
				if f.type == Facility.TYPE_RITUAL_SITE:
					_bump("rituals_held", 1.0)
					if _history != null and _society != null:
						var clan: Clan = _society.clans.get(f.owner_clan_id, null)
						_history.add_event(tick, "ritual_held", "氏族「%s」在祭祀场所 #%d 举行图腾仪式，%d 人参加。" % [clan.name if clan != null else "未知", f.id, ids_list.size()], f.x, f.y, ids_list, -1, -1, {"facility_id": f.id, "clan_id": f.owner_clan_id, "attendees": ids_list.size()}, WorldHistory.SOURCE_INSTITUTION)
				else:
					_bump("gatherings_held", 1.0)
					if _history != null and _society != null:
						var clan2: Clan = _society.clans.get(f.owner_clan_id, null)
						_history.add_event(tick, "plaza_gathering", "氏族「%s」在公共场所 #%d 集会，%d 人参加。" % [clan2.name if clan2 != null else "未知", f.id, ids_list.size()], f.x, f.y, ids_list, -1, -1, {"facility_id": f.id, "clan_id": f.owner_clan_id, "attendees": ids_list.size()}, WorldHistory.SOURCE_AGENT)
			_attendees[f.id] = {}


# ============ 序列化 ============

func to_dict() -> Dictionary:
	var items: Dictionary = {}
	var ids: Array = facilities.keys()
	ids.sort()
	for fid in ids:
		items[str(int(fid))] = (facilities[fid] as Facility).to_dict()
	return {
		"next_facility_id": next_facility_id,
		"facilities": items,
	}


func from_dict(data: Dictionary) -> void:
	facilities.clear()
	_attendees.clear()
	_last_gathering_cycle.clear()
	next_facility_id = int(data.get("next_facility_id", 1))
	var items: Variant = data.get("facilities", {})
	if items is Dictionary:
		for key in (items as Dictionary).keys():
			var f := Facility.from_dict((items as Dictionary)[key])
			facilities[f.id] = f
			if f.id >= next_facility_id:
				next_facility_id = f.id + 1
