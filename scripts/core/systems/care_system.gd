class_name CareSystem
extends RefCounted
## B2-2 照料与社会亲子（最小可用版）：
##  - 为幼年居民分配合适的成年照料者（父母优先，其次同屋/同家族/同氏族成年人）；
##  - 每 tick 从照料者携带食物中真实转移少量食物给幼童（经 ResourceSystem.care_feed 记账，不生成食物）；
##  - 照料者死亡或长期无法补给时结束旧照料边并重新寻找照料者；
##  - 照料关系写入 Genealogy 的 care 边；社会亲子（继亲/收养）与生物亲子分开记录。
## 不做复杂家庭伦理、照料偏好与社会规范模型。

const QUANT := 10000.0

var _agents: Array
var _families: Dictionary
var _genealogy: Genealogy
var _society: SocietySystem
var _history: WorldHistory
var _stats: Dictionary
var _resources: ResourceSystem
var _cfg: Dictionary
var _agent_cfg: Dictionary
var _growth_age: float = 0.0
var _assignment: Dictionary = {}  # dependent_id -> caregiver_id
var _fed: Dictionary = {}         # dependent_id -> true（本 tick 已获补给）
var _neglect: Dictionary = {}     # dependent_id -> 连续未成功补给 tick 数
var _last_social_tick: int = -1000000
var _agent_lookup: Dictionary = {}


func bind_agent_lookup(lookup: Dictionary) -> void:
	_agent_lookup = lookup


func setup(agents: Array, families: Dictionary, genealogy: Genealogy, society: SocietySystem, history: WorldHistory, stats: Dictionary, resources: ResourceSystem, cfg: Dictionary, _kinship_cfg: Dictionary, agent_cfg: Dictionary, reproduction_cfg: Dictionary) -> void:
	_agents = agents
	_families = families
	_genealogy = genealogy
	_society = society
	_history = history
	_stats = stats
	_resources = resources
	_assignment.clear()
	_fed.clear()
	_neglect.clear()
	set_configs(cfg, _kinship_cfg, agent_cfg, reproduction_cfg)


func set_configs(cfg: Dictionary, _kinship_cfg: Dictionary, agent_cfg: Dictionary, reproduction_cfg: Dictionary) -> void:
	_cfg = cfg
	_agent_cfg = agent_cfg
	_growth_age = float(reproduction_cfg.get("newborn_growth_age", 0.0))


func enabled() -> bool:
	return bool(_cfg.get("enabled", true))


func _min_age() -> float:
	return float(_cfg.get("min_age", 12.0))


func _max_dependents() -> int:
	return maxi(int(_cfg.get("max_dependents_per_caregiver", 3)), 1)


func _food_per_tick() -> float:
	return float(_cfg.get("food_per_tick", 0.04))


func _feed_radius() -> int:
	return maxi(int(_cfg.get("feed_radius", 3)), 0)


func caregiver_food_reserve() -> float:
	return float(_cfg.get("caregiver_food_reserve", 1.2))


func return_hunger() -> float:
	return float(_cfg.get("return_hunger", 35.0))


func feed_done_hunger() -> float:
	return float(_cfg.get("feed_done_hunger", 10.0))


func _q(value: float) -> float:
	return round(value * QUANT) / QUANT


func _bump(key: String, amount: float) -> void:
	_stats[key] = _q(float(_stats.get(key, 0.0)) + amount)


func _find_agent(agent_id: int) -> Agent:
	if not _agent_lookup.is_empty():
		return _agent_lookup.get(agent_id, null)
	for agent_v in _agents:
		var a: Agent = agent_v
		if a.id == agent_id:
			return a
	return null


func is_dependent(agent: Agent) -> bool:
	return agent != null and _growth_age > 0.0 and agent.age < _growth_age


func is_fed(agent_id: int) -> bool:
	return _fed.has(agent_id)


func caregiver_of(agent_id: int) -> int:
	return int(_assignment.get(agent_id, -1))


func dependents_of(caregiver_id: int) -> Array[int]:
	var out: Array[int] = []
	var ids: Array = _assignment.keys()
	ids.sort()
	for id_v in ids:
		if int(_assignment[id_v]) == caregiver_id:
			out.append(int(id_v))
	return out


## 从 Genealogy 活跃照料边重建分配（读档后调用，保证续跑与不中断一致）。
func rebuild_from_edges() -> void:
	_assignment.clear()
	_fed.clear()
	for agent_v in _agents:
		var a: Agent = agent_v
		if not a.alive or not is_dependent(a):
			continue
		for cid in _genealogy.caregivers(a.id):
			var cg := _find_agent(cid)
			if cg != null and cg.alive and _eligible(cg):
				_assignment[a.id] = cid
				break


func to_dict() -> Dictionary:
	var assign_out: Dictionary = {}
	for key in _assignment.keys():
		assign_out[str(int(key))] = int(_assignment[key])
	var neglect_out: Dictionary = {}
	for key in _neglect.keys():
		neglect_out[str(int(key))] = int(_neglect[key])
	return {
		"assignment": assign_out,
		"neglect": neglect_out,
		"last_social_tick": _last_social_tick,
	}


func from_dict(data: Dictionary) -> void:
	_assignment.clear()
	_fed.clear()
	_neglect.clear()
	_last_social_tick = int(data.get("last_social_tick", -1000000))
	var assign_in: Variant = data.get("assignment", {})
	if assign_in is Dictionary:
		for key in (assign_in as Dictionary).keys():
			_assignment[int(str(key))] = int((assign_in as Dictionary)[key])
	var neglect_in: Variant = data.get("neglect", {})
	if neglect_in is Dictionary:
		for key in (neglect_in as Dictionary).keys():
			_neglect[int(str(key))] = int((neglect_in as Dictionary)[key])
	if _assignment.is_empty():
		rebuild_from_edges()


func _dependents_count(caregiver_id: int) -> int:
	var count := 0
	for key in _assignment.keys():
		if int(_assignment[key]) == caregiver_id:
			count += 1
	return count


func _eligible(cg: Agent) -> bool:
	if cg == null or not cg.alive:
		return false
	if is_dependent(cg):
		return false
	if cg.age < _min_age():
		return false
	return true


func _end_care_edge(caregiver_id: int, dependent_id: int, tick: int, reason: String) -> bool:
	for edge_v in _genealogy.edges:
		var e: Dictionary = edge_v
		if str(e["type"]) != Genealogy.TYPE_CARE or int(e["until_tick"]) >= 0:
			continue
		if int(e["a"]) == caregiver_id and int(e["b"]) == dependent_id:
			return _genealogy.end_care_edge(int(e["id"]), tick, reason)
	return false


func _assign(child: Agent, cg: Agent, tick: int, old_assignment: Dictionary) -> void:
	var edge_id := _genealogy.add_care_edge(cg.id, child.id, Genealogy.CARE_CHILDCARE, tick)
	if edge_id <= 0:
		return
	_assignment[child.id] = cg.id
	_neglect[child.id] = 0
	_bump("care_relationships_formed", 1.0)
	var old_id := int(old_assignment.get(child.id, -1))
	if old_id >= 0 and old_id != cg.id:
		_bump("care_reassignments", 1.0)
		if _history != null:
			_history.add_event(
				tick, "care_reassigned",
				"%s 的照料者由 %s 更换为 %s。" % [child.display_name(), _find_agent(old_id).display_name() if _find_agent(old_id) != null else "一位居民", cg.display_name()],
				child.x, child.y, [child.id, old_id, cg.id], child.family_id, -1,
				{"dependent_id": child.id, "old_caregiver_id": old_id, "caregiver_id": cg.id},
				WorldHistory.SOURCE_AGENT
			)
	elif _history != null:
		_history.add_event(
			tick, "care_started",
			"%s 开始照料幼年的 %s。" % [cg.display_name(), child.display_name()],
			child.x, child.y, [cg.id, child.id], child.family_id, -1,
			{"caregiver_id": cg.id, "dependent_id": child.id},
			WorldHistory.SOURCE_AGENT
		)


func _choose_caregiver(child: Agent, _tick: int, exclude_id: int = -1) -> Agent:
	var bio: Array[int] = _genealogy.biological_parents(child.id)
	var soc: Array[int] = _genealogy.social_parents(child.id)
	var rule := ""
	if _society != null:
		var inst := _society.institution_for_agent(child)
		if inst != null:
			rule = inst.care_rule
	var child_clans: Array[int] = _society.agent_clan_ids(child) if _society != null else []
	var best: Agent = null
	var best_score := -INF
	for agent_v in _agents:
		var cg: Agent = agent_v
		if cg.id == child.id or cg.id == exclude_id:
			continue
		if not _eligible(cg):
			continue
		if _dependents_count(cg.id) >= _max_dependents():
			continue
		var score := 0.0
		if bio.has(cg.id):
			score += 1000.0
			if rule == KinshipInstitution.CARE_MATRILINEAL_KIN and cg.sex == "female":
				score += 300.0
			if rule == KinshipInstitution.CARE_PATRILINEAL_KIN and cg.sex == "male":
				score += 300.0
		elif soc.has(cg.id):
			score += 800.0
		else:
			if rule == KinshipInstitution.CARE_MATRILINEAL_KIN and cg.sex == "female":
				score += 150.0
			elif rule == KinshipInstitution.CARE_PATRILINEAL_KIN and cg.sex == "male":
				score += 150.0
		if child.house_id >= 0 and cg.house_id == child.house_id:
			score += 200.0
		if cg.family_id == child.family_id:
			score += 150.0
		if _society != null:
			for cid in _society.agent_clan_ids(cg):
				if child_clans.has(cid):
					score += 100.0
					break
		var dist := float(absi(cg.x - child.x) + absi(cg.y - child.y))
		score -= dist * 2.0
		score -= float(_dependents_count(cg.id)) * 60.0
		if score > best_score:
			best_score = score
			best = cg
	return best


## 每 tick 调用（在成年居民进食之后、饥饿增长之前）：同步照料关系、重新分配、处理成年/死亡。
## 统一死亡入口调用：结束死亡居民的照料边并清除其分配记录（被照料者下次 sync 会重新寻找照料者）
func on_death(agent: Agent, tick: int) -> void:
	if agent == null:
		return
	var ended := _genealogy.end_care_edges_of(agent.id, tick, "death")
	if ended > 0 and _history != null:
		_history.add_event(
			tick, "care_ended", "%s 死亡，相关照料关系结束。" % agent.display_name(),
			agent.x, agent.y, [agent.id], agent.family_id, -1, {"reason": "death"}, WorldHistory.SOURCE_NATURAL
		)
	_assignment.erase(agent.id)


func sync(tick: int) -> void:
	if not enabled():
		return
	var old_assignment: Dictionary = _assignment.duplicate()
	# 1. 结束死亡/已成年居民相关的活跃照料边
	for agent_v in _agents:
		var a: Agent = agent_v
		if not a.alive:
			var ended := _genealogy.end_care_edges_of(a.id, tick, "death")
			if ended > 0 and _history != null:
				_history.add_event(
					tick, "care_ended", "%s 死亡，相关照料关系结束。" % a.display_name(),
					a.x, a.y, [a.id], a.family_id, -1, {"reason": "death"}, WorldHistory.SOURCE_NATURAL
				)
			_neglect.erase(a.id)
			continue
		if not is_dependent(a):
			if not _genealogy.caregivers(a.id).is_empty():
				_genealogy.end_care_edges_for_dependent(a.id, Genealogy.CARE_CHILDCARE, tick, "grown_up")
				if _history != null:
					_history.add_event(
						tick, "care_ended", "%s 已成年，幼年照料关系结束。" % a.display_name(),
						a.x, a.y, [a.id], a.family_id, -1, {"reason": "grown_up"}, WorldHistory.SOURCE_AGENT
					)
			_neglect.erase(a.id)
	# 2. 重建活跃分配（只保留存活且合格的照料者）
	_assignment.clear()
	var dep_ids: Array = []
	for agent_v in _agents:
		var a: Agent = agent_v
		if not a.alive or not is_dependent(a):
			continue
		dep_ids.append(a.id)
		var cgs: Array[int] = _genealogy.caregivers(a.id)
		var kept := -1
		for cid in cgs:
			var cg := _find_agent(cid)
			if cg != null and cg.alive and _eligible(cg):
				kept = cid
				break
		if kept >= 0:
			_assignment[a.id] = kept
			for cid in cgs:
				if cid != kept:
					_end_care_edge(cid, a.id, tick, "duplicate")
	# 3. 为没有照料者的幼年分配照料者（含照料者死亡/离开后的重新寻找）
	for dep_id_v in dep_ids:
		var dep_id := int(dep_id_v)
		if _assignment.has(dep_id):
			continue
		var child := _find_agent(dep_id)
		var new_cg := _choose_caregiver(child, tick)
		if new_cg != null:
			_assign(child, new_cg, tick, old_assignment)
	# 4. 社会亲子（继亲 / 收养）按间隔扫描
	var social_interval := maxi(int(_cfg.get("social_parent_check_interval", 10)), 1)
	if tick % social_interval == 0 and tick != _last_social_tick:
		_last_social_tick = tick
		_update_social_parents(tick)


## 每 tick 调用（在 sync 之后）：从照料者携带食物真实转移给幼童，并处理长期无法补给后的重新分配。
func feed_dependents(tick: int) -> void:
	_fed.clear()
	if not enabled():
		return
	var radius := _feed_radius()
	var eat_relief := float(_agent_cfg.get("eat_relief", 25.0))
	var dep_ids: Array = _assignment.keys()
	dep_ids.sort()
	for dep_id_v in dep_ids:
		var dep_id := int(dep_id_v)
		var child := _find_agent(dep_id)
		var cg := _find_agent(int(_assignment[dep_id]))
		if child == null or not child.alive or not is_dependent(child) or cg == null or not cg.alive:
			continue
		var dist := maxi(absi(cg.x - child.x), absi(cg.y - child.y))
		if dist > radius or cg.carrying_food <= 0.0001:
			_neglect[dep_id] = int(_neglect.get(dep_id, 0)) + 1
			continue
		var moved := _resources.care_feed(cg, child, _food_per_tick())
		if moved > 0.0:
			_fed[dep_id] = true
			_neglect[dep_id] = 0
			child.hunger = maxf(0.0, _q(child.hunger - moved * eat_relief))
		else:
			_neglect[dep_id] = int(_neglect.get(dep_id, 0)) + 1
	# 长期无法补给（离开/失去能力）：尝试更换照料者
	var neglect_limit := maxi(int(_cfg.get("neglect_ticks", 80)), 1)
	var check_interval := maxi(int(_cfg.get("check_interval", 10)), 1)
	if tick % check_interval != 0:
		return
	var old_assignment: Dictionary = _assignment.duplicate()
	for dep_id_v in dep_ids:
		var dep_id := int(dep_id_v)
		if int(_neglect.get(dep_id, 0)) < neglect_limit:
			continue
		var child := _find_agent(dep_id)
		if child == null or not child.alive:
			continue
		var old_cg := int(_assignment.get(dep_id, -1))
		var new_cg := _choose_caregiver(child, tick, old_cg)
		if new_cg == null:
			continue
		if _end_care_edge(old_cg, dep_id, tick, "caregiver_absent"):
			_assignment.erase(dep_id)
			_neglect[dep_id] = 0
			_assign(child, new_cg, tick, old_assignment)


func _social_parent_allowed(parent: Agent, kind: String) -> bool:
	if _society == null:
		return false
	var inst := _society.institution_for_agent(parent)
	if inst == null:
		return false
	if kind == "adoption":
		return inst.social_parent_rule == KinshipInstitution.SOCIAL_PARENT_ADOPTION_ALLOWED or inst.social_parent_rule == KinshipInstitution.SOCIAL_PARENT_STEP_ALLOWED
	return inst.social_parent_rule != KinshipInstitution.SOCIAL_PARENT_BIOLOGICAL_ONLY


## 社会亲子：继亲（父母的新伴侣）与收养（失去生物父母的幼年由照料者收养），与生物亲子分开记录。
func _update_social_parents(tick: int) -> void:
	# 继亲
	var edges: Array = _genealogy.edges.duplicate()
	for edge_v in edges:
		var e: Dictionary = edge_v
		if str(e["type"]) != Genealogy.TYPE_PARTNERSHIP or int(e["until_tick"]) >= 0:
			continue
		var pairs := [[int(e["a"]), int(e["b"])], [int(e["b"]), int(e["a"])]]
		for pair_v in pairs:
			var pair: Array = pair_v
			var parent := _find_agent(int(pair[0]))
			var other := _find_agent(int(pair[1]))
			if parent == null or other == null or not parent.alive or not other.alive:
				continue
			if not _social_parent_allowed(other, "step"):
				continue
			for child_id_v in _genealogy.children(parent.id, false):
				var child := _find_agent(int(child_id_v))
				if child == null or not child.alive or not is_dependent(child):
					continue
				if _genealogy.biological_parents(child.id).has(other.id):
					continue
				if _genealogy.social_parents(child.id).has(other.id):
					continue
				if _genealogy.add_parent_edge(other.id, child.id, false, tick, "step") > 0:
					_bump("social_parent_edges_formed", 1.0)
					if _history != null:
						_history.add_event(
							tick, "step_parent", "%s 成为 %s 的继亲（社会亲子）。" % [other.display_name(), child.display_name()],
							child.x, child.y, [other.id, child.id], child.family_id, -1,
							{"parent_id": other.id, "child_id": child.id, "subtype": "step"}, WorldHistory.SOURCE_AGENT
						)
	# 收养：无存活生物父母的幼年，由允许收养的照料者收养
	var max_age := float(_cfg.get("adoption_max_age", 14.0))
	for agent_v in _agents:
		var child: Agent = agent_v
		if not child.alive or not is_dependent(child) or child.age > max_age:
			continue
		var bio: Array[int] = _genealogy.biological_parents(child.id)
		var has_living_bio := false
		for pid in bio:
			var bp := _find_agent(int(pid))
			if bp != null and bp.alive:
				has_living_bio = true
				break
		if has_living_bio:
			continue
		var cg := _find_agent(int(_assignment.get(child.id, -1)))
		if cg == null or not cg.alive or bio.has(cg.id):
			continue
		if _genealogy.social_parents(child.id).has(cg.id):
			continue
		if not _social_parent_allowed(cg, "adoption"):
			continue
		if _genealogy.add_parent_edge(cg.id, child.id, false, tick, "adoption") > 0:
			_bump("social_parent_edges_formed", 1.0)
			if _history != null:
				_history.add_event(
					tick, "adoption", "%s 收养了幼年的 %s（社会亲子）。" % [cg.display_name(), child.display_name()],
					child.x, child.y, [cg.id, child.id], child.family_id, -1,
					{"parent_id": cg.id, "child_id": child.id, "subtype": "adoption"}, WorldHistory.SOURCE_AGENT
				)
