class_name ResidenceSystem
extends RefCounted
## B7 婚后居住系统：婚姻成立后按双方氏族的居住规则安排住所。
## 只更新 House.resident_ids / Agent.house_id / Agent.settlement_id 与 WorldHistory 居住事件；
## 不改变 Family 成员资格、Genealogy 亲属边、Agent.clan_id 或任何既有制度规则。
## 双居：双方各自保留住所，不移动、不重复计入住所人口；新居制：优先使用空闲已建成房屋，
## 无空闲房屋时在附近寻找合法建址建立一栋新住所；无法安排时保留原住所并记录回退原因。

var _agents: Array
var _families: Dictionary
var _genealogy: Genealogy
var _society: SocietySystem
var _houses: HouseSystem
var _care: CareSystem
var _history: WorldHistory
var _stats: Dictionary
var _cfg: Dictionary
var _agent_lookup: Dictionary = {}
var _active_agents: Array = []


func setup(agents: Array, families: Dictionary, genealogy: Genealogy, society: SocietySystem, houses: HouseSystem, care: CareSystem, history: WorldHistory, stats: Dictionary, cfg: Dictionary) -> void:
	_agents = agents
	_families = families
	_genealogy = genealogy
	_society = society
	_houses = houses
	_care = care
	_history = history
	_stats = stats
	_cfg = cfg if cfg is Dictionary else {}


func bind_active_agents(active: Array) -> void:
	_active_agents = active


func bind_agent_lookup(lookup: Dictionary) -> void:
	_agent_lookup = lookup


func _find_agent(agent_id: int) -> Agent:
	if not _agent_lookup.is_empty():
		return _agent_lookup.get(agent_id, null)
	for a_v in _agents:
		var a: Agent = a_v
		if a.id == agent_id:
			return a
	return null


func _rule_of(agent: Agent) -> String:
	if agent == null or _society == null or agent.clan_id < 0:
		return ""
	var c: Clan = _society.clans.get(agent.clan_id, null)
	if c == null or not c.is_active():
		return ""
	var inst: KinshipInstitution = _society.institution_for_clan(c.id)
	return inst.residence_rule if inst != null else ""


## 双方氏族居住规则不同时按居民 id 较小一方的规则执行，保证可复现。
func _residence_rule_for(a: Agent, b: Agent) -> String:
	var ra := _rule_of(a)
	var rb := _rule_of(b)
	if ra == rb:
		return ra if ra != "" else KinshipInstitution.RESIDENCE_NEOLOCAL
	if ra == "":
		return rb
	if rb == "":
		return ra
	return ra if a.id <= b.id else rb


func _usable_house(agent: Agent) -> House:
	if agent == null or agent.house_id < 0 or _houses == null:
		return null
	var h: House = _houses.house_by_id(agent.house_id)
	if h == null or not h.is_complete():
		return null
	return h


func _can_fit(house: House, agents_to_move: Array) -> bool:
	if house == null or not house.is_complete():
		return false
	var need := 0
	for av in agents_to_move:
		var ag: Agent = av
		if ag == null or not ag.alive:
			continue
		if not house.resident_ids.has(ag.id):
			need += 1
	return house.resident_ids.size() + need <= house.capacity


func _ensure_settlement_for_house(house: House, tick: int) -> Settlement:
	if house == null or _society == null:
		return null
	var ids: Array = _society.settlements.keys()
	ids.sort()
	for sid_v in ids:
		var s: Settlement = _society.settlements[sid_v]
		if s.dissolved_tick >= 0:
			continue
		if s.house_ids.has(house.id):
			return s
	var best: Settlement = null
	var best_d := 1e9
	for sid_v in ids:
		var s2: Settlement = _society.settlements[sid_v]
		if s2.dissolved_tick >= 0:
			continue
		var d := absi(s2.x - house.x) + absi(s2.y - house.y)
		if d <= 12 and d < best_d:
			best_d = d
			best = s2
	if best == null:
		best = _society.create_settlement("聚落 %d" % _society.next_settlement_id, house.x, house.y, tick)
	if best != null:
		_society.assign_house_to_settlement(house.id, best.id)
	return best


func _move_agent(agent: Agent, target: House, tick: int, moves: Array) -> bool:
	if agent == null or target == null or not agent.alive:
		return false
	if agent.house_id == target.id and target.resident_ids.has(agent.id):
		_ensure_settlement_for_house(target, tick)
		return false
	var old_house_id := agent.house_id
	var old_settlement_id := agent.settlement_id
	var old_family_id := agent.family_id
	if not _houses.move_resident(target, agent):
		return false
	var s := _ensure_settlement_for_house(target, tick)
	if s != null:
		agent.settlement_id = s.id
	moves.append({
		"agent_id": agent.id,
		"old_house_id": old_house_id,
		"new_house_id": agent.house_id,
		"old_settlement_id": old_settlement_id,
		"new_settlement_id": agent.settlement_id,
		"old_family_id": old_family_id,
		"new_family_id": agent.family_id,
	})
	return true


func _is_dependent(agent: Agent) -> bool:
	if _care != null and _care.has_method("is_dependent"):
		return _care.is_dependent(agent)
	return agent.age < 14.0


## 未成年子女优先随主要照料者（或同住照料者）迁居；不删除任何照料/亲子边，不改变 family_id。
func _move_dependents_with(mover: Agent, from_house: House, target: House, tick: int, moves: Array, left_counter: Dictionary) -> void:
	if mover == null or from_house == null or target == null:
		return
	if from_house.id == target.id:
		return
	var candidate_ids: Array = []
	for rid_v in from_house.resident_ids.duplicate():
		var rid := int(rid_v)
		if rid == mover.id:
			continue
		var child := _find_agent(rid)
		if child == null or not child.alive or not _is_dependent(child):
			continue
		var primary_cg := -1
		if _care != null and _care.has_method("caregiver_of"):
			primary_cg = int(_care.caregiver_of(child.id))
		var same_house := child.house_id == from_house.id
		if primary_cg != mover.id and not same_house:
			continue
		candidate_ids.append(rid)
	for cid_v in candidate_ids:
		var child2 := _find_agent(int(cid_v))
		if child2 == null or not child2.alive:
			continue
		if not _can_fit(target, [child2]):
			left_counter["count"] = int(left_counter.get("count", 0)) + 1
			continue
		_move_agent(child2, target, tick, moves)


func _record_event(tick: int, etype: String, text: String, arrangement: String, rule: String, reason: String, fallback: bool, source: String, a: Agent, b: Agent, before: Dictionary, moves: Array, left_children: int = 0) -> Dictionary:
	if _history == null:
		return {}
	var moved_ids: Array = []
	var moved_children := 0
	for mv in moves:
		var m: Dictionary = mv
		var mid := int(m.get("agent_id", -1))
		if mid < 0:
			continue
		if not moved_ids.has(mid):
			moved_ids.append(mid)
		if a != null and mid != a.id and (b == null or mid != b.id):
			moved_children += 1
	var old_house_a := int(before.get("house_a", -1))
	var old_house_b := int(before.get("house_b", -1))
	var old_set_a := int(before.get("settlement_a", -1))
	var old_set_b := int(before.get("settlement_b", -1))
	var old_fam_a := int(before.get("family_a", -1))
	var old_fam_b := int(before.get("family_b", -1))
	var clan_a := a.clan_id if a != null else -1
	var clan_b := b.clan_id if b != null else -1
	var moved_across_clan := (not moved_ids.is_empty()) and clan_a >= 0 and clan_b >= 0 and clan_a != clan_b
	var agent_ids: Array = []
	if a != null:
		agent_ids.append(a.id)
	if b != null:
		agent_ids.append(b.id)
	for mid2 in moved_ids:
		if not agent_ids.has(int(mid2)):
			agent_ids.append(int(mid2))
	var settlement_id := a.settlement_id if a != null else -1
	if b != null and b.settlement_id >= 0:
		settlement_id = b.settlement_id
	var data := {
		"a": a.id if a != null else -1,
		"b": b.id if b != null else -1,
		"rule": rule,
		"arrangement": arrangement,
		"reason": reason,
		"fallback": fallback,
		"player": source == WorldHistory.SOURCE_PLAYER,
		"moved_agent_ids": moved_ids,
		"moved_children": moved_children,
		"children_not_moved": left_children,
		"moved_across_clan": moved_across_clan,
		"clan_a": clan_a,
		"clan_b": clan_b,
		"old_house_a": old_house_a,
		"new_house_a": a.house_id if a != null else -1,
		"old_house_b": old_house_b,
		"new_house_b": b.house_id if b != null else -1,
		"old_settlement_a": old_set_a,
		"new_settlement_a": a.settlement_id if a != null else -1,
		"old_settlement_b": old_set_b,
		"new_settlement_b": b.settlement_id if b != null else -1,
		"old_family_a": old_fam_a,
		"new_family_a": a.family_id if a != null else -1,
		"old_family_b": old_fam_b,
		"new_family_b": b.family_id if b != null else -1,
		"moves": moves.duplicate(true),
	}
	var x := a.x if a != null else -1
	var y := a.y if a != null else -1
	var fam_id := a.family_id if a != null else -1
	return _history.add_event(tick, etype, text, x, y, agent_ids, fam_id, settlement_id, data, source)


func _snapshot_before(a: Agent, b: Agent) -> Dictionary:
	return {
		"house_a": a.house_id if a != null else -1,
		"house_b": b.house_id if b != null else -1,
		"settlement_a": a.settlement_id if a != null else -1,
		"settlement_b": b.settlement_id if b != null else -1,
		"family_a": a.family_id if a != null else -1,
		"family_b": b.family_id if b != null else -1,
	}


func _prefix(source: String) -> String:
	return "（神谕）" if source == WorldHistory.SOURCE_PLAYER else ""


func _residence_label(rule: String) -> String:
	match rule:
		KinshipInstitution.RESIDENCE_VIRILOCAL:
			return "从夫居"
		KinshipInstitution.RESIDENCE_UXORILOCAL:
			return "从妻居"
		KinshipInstitution.RESIDENCE_NEOLOCAL:
			return "新居制"
		KinshipInstitution.RESIDENCE_AMBILOCAL:
			return "双居（从双方居）"
		_:
			return rule


func _result(ok: bool, arrangement: String, rule: String, event: Dictionary, moves: Array, error: String = "", reason: String = "") -> Dictionary:
	var moved_ids: Array = []
	for mv in moves:
		var m: Dictionary = mv
		moved_ids.append(int(m.get("agent_id", -1)))
	return {
		"ok": ok,
		"arrangement": arrangement,
		"rule": rule,
		"event_id": int(event.get("id", -1)) if not event.is_empty() else -1,
		"moved_agent_ids": moved_ids,
		"error": error,
		"reason": reason,
	}


## 婚姻成立后的居住安排入口。forced_mode 用于玩家命令（cohabit_a / cohabit_b / new_house / dual）。
func arrange_after_marriage(a_id: int, b_id: int, tick: int, source: String = WorldHistory.SOURCE_INSTITUTION, forced_mode: String = "") -> Dictionary:
	var a := _find_agent(a_id)
	var b := _find_agent(b_id)
	if a == null or b == null or not a.alive or not b.alive:
		return _result(false, "", "", {}, [], "居民不存在或已死亡")
	if forced_mode != "":
		return arrange_pair(a_id, b_id, tick, forced_mode, source)
	var rule := _residence_rule_for(a, b)
	match rule:
		KinshipInstitution.RESIDENCE_VIRILOCAL:
			return _arrange_to_side(a, b, tick, rule, "male", source)
		KinshipInstitution.RESIDENCE_UXORILOCAL:
			return _arrange_to_side(a, b, tick, rule, "female", source)
		KinshipInstitution.RESIDENCE_AMBILOCAL:
			return _arrange_ambilocal(a, b, tick, source)
		_:
			return _arrange_neolocal(a, b, tick, source, false)


func _arrange_to_side(a: Agent, b: Agent, tick: int, rule: String, prefer_sex: String, source: String) -> Dictionary:
	var primary := a
	var mover := b
	if a.sex == prefer_sex:
		primary = a
		mover = b
	elif b.sex == prefer_sex:
		primary = b
		mover = a
	elif a.id > b.id:
		primary = b
		mover = a
	var before := _snapshot_before(a, b)
	var hp := _usable_house(primary)
	var hm := _usable_house(mover)
	var pre := _prefix(source)
	if hp != null and hm != null and hp.id == hm.id:
		var ev := _record_event(tick, "residence_same_house", "%s%s与%s婚后继续同住（%s）。" % [pre, a.display_name(), b.display_name(), _residence_label(rule)], "same_house", rule, "already_same_house", false, source, a, b, before, [])
		return _result(true, "same_house", rule, ev, [], "", "already_same_house")
	if hp != null and _can_fit(hp, [mover]):
		var moves: Array = []
		_move_agent(mover, hp, tick, moves)
		var left: Dictionary = {"count": 0}
		_move_dependents_with(mover, hm, hp, tick, moves, left)
		var text := "%s%s婚后迁入%s的住所（%s）。" % [pre, mover.display_name(), primary.display_name(), _residence_label(rule)]
		var ev2 := _record_event(tick, "residence_moved", text, rule, rule, "rule", false, source, a, b, before, moves, int(left.get("count", 0)))
		return _result(true, rule, rule, ev2, moves, "", "rule")
	# 主要居住方无可用住所/容量不足：回退到迁入方住所
	if hm != null and _can_fit(hm, [primary]):
		var moves2: Array = []
		_move_agent(primary, hm, tick, moves2)
		var left2: Dictionary = {"count": 0}
		_move_dependents_with(primary, hp, hm, tick, moves2, left2)
		var text2 := "%s%s与%s婚后原住所不可用，%s迁入%s的住所（%s）。" % [pre, a.display_name(), b.display_name(), primary.display_name(), mover.display_name(), _residence_label(rule)]
		var ev3 := _record_event(tick, "residence_capacity_fallback", text2, "fallback_to_mover_house", rule, "primary_house_unavailable", true, source, a, b, before, moves2, int(left2.get("count", 0)))
		return _result(true, "fallback_to_mover_house", rule, ev3, moves2, "", "primary_house_unavailable")
	var reason := "no_house" if (hp == null and hm == null) else "no_capacity"
	var text3 := "%s%s与%s因住房限制暂未合并住所（%s）。" % [pre, a.display_name(), b.display_name(), _residence_label(rule)]
	var ev4 := _record_event(tick, "residence_capacity_fallback", text3, "separate", rule, reason, true, source, a, b, before, [])
	return _result(true, "separate", rule, ev4, [], "", reason)


func _arrange_ambilocal(a: Agent, b: Agent, tick: int, source: String) -> Dictionary:
	var rule := KinshipInstitution.RESIDENCE_AMBILOCAL
	var before := _snapshot_before(a, b)
	var ha := _usable_house(a)
	var hb := _usable_house(b)
	var pre := _prefix(source)
	if ha != null and hb != null:
		if ha.id == hb.id:
			var ev0 := _record_event(tick, "residence_same_house", "%s%s与%s婚后继续同住（%s）。" % [pre, a.display_name(), b.display_name(), _residence_label(rule)], "same_house", rule, "already_same_house", false, source, a, b, before, [])
			return _result(true, "same_house", rule, ev0, [], "", "already_same_house")
		var ev := _record_event(tick, "residence_dual", "%s%s与%s婚后维持双居，各自保留原有住所（%s）。" % [pre, a.display_name(), b.display_name(), _residence_label(rule)], "dual", rule, "rule_ambilocal", false, source, a, b, before, [])
		return _result(true, "dual", rule, ev, [], "", "rule_ambilocal")
	if ha != null and hb == null:
		var moves: Array = []
		_move_agent(b, ha, tick, moves)
		var left: Dictionary = {"count": 0}
		_move_dependents_with(b, hb, ha, tick, moves, left)
		var text := "%s%s婚后迁入%s的住所（%s，一方无住所）。" % [pre, b.display_name(), a.display_name(), _residence_label(rule)]
		var ev2 := _record_event(tick, "residence_moved", text, "ambilocal_cohabit", rule, "other_no_house", false, source, a, b, before, moves, int(left.get("count", 0)))
		return _result(true, "ambilocal_cohabit", rule, ev2, moves, "", "other_no_house")
	if hb != null and ha == null:
		var moves2: Array = []
		_move_agent(a, hb, tick, moves2)
		var left2: Dictionary = {"count": 0}
		_move_dependents_with(a, ha, hb, tick, moves2, left2)
		var text2 := "%s%s婚后迁入%s的住所（%s，一方无住所）。" % [pre, a.display_name(), b.display_name(), _residence_label(rule)]
		var ev3 := _record_event(tick, "residence_moved", text2, "ambilocal_cohabit", rule, "other_no_house", false, source, a, b, before, moves2, int(left2.get("count", 0)))
		return _result(true, "ambilocal_cohabit", rule, ev3, moves2, "", "other_no_house")
	var text3 := "%s%s与%s婚后暂无可用住所，暂维持分居（%s）。" % [pre, a.display_name(), b.display_name(), _residence_label(rule)]
	var ev4 := _record_event(tick, "residence_capacity_fallback", text3, "separate", rule, "no_house", true, source, a, b, before, [])
	return _result(true, "separate", rule, ev4, [], "", "no_house")


func _best_existing_house_for_pair(a: Agent, b: Agent) -> House:
	if _houses == null:
		return null
	var center := Vector2i((a.x + b.x) / 2, (a.y + b.y) / 2)
	var best: House = null
	var best_score := 1e9
	var ids: Array = _houses.houses.keys()
	ids.sort()
	for hid_v in ids:
		var h: House = _houses.houses[hid_v]
		if not h.is_complete():
			continue
		if not _can_fit(h, [a, b]):
			continue
		var owned_score := 0 if (h.owner_family_id == a.family_id or h.owner_family_id == b.family_id) else 1
		var dist := absi(h.x - center.x) + absi(h.y - center.y)
		var score := float(owned_score) * 10000.0 + float(dist)
		if score < best_score:
			best_score = score
			best = h
	return best


func _arrange_neolocal(a: Agent, b: Agent, tick: int, source: String, forced_new: bool) -> Dictionary:
	var rule := KinshipInstitution.RESIDENCE_NEOLOCAL
	var before := _snapshot_before(a, b)
	var ha := _usable_house(a)
	var hb := _usable_house(b)
	var pre := _prefix(source)
	if not forced_new and ha != null and hb != null and ha.id == hb.id:
		var ev0 := _record_event(tick, "residence_same_house", "%s%s与%s婚后继续同住（新居制）。" % [pre, a.display_name(), b.display_name()], "same_house", rule, "already_same_house", false, source, a, b, before, [])
		return _result(true, "same_house", rule, ev0, [], "", "already_same_house")
	if not forced_new:
		var existing := _best_existing_house_for_pair(a, b)
		if existing != null:
			var moves: Array = []
			var left: Dictionary = {"count": 0}
			_move_agent(a, existing, tick, moves)
			_move_dependents_with(a, ha, existing, tick, moves, left)
			_move_agent(b, existing, tick, moves)
			_move_dependents_with(b, hb, existing, tick, moves, left)
			var text := "%s%s与%s婚后迁入空闲住所 #%d（新居制）。" % [pre, a.display_name(), b.display_name(), existing.id]
			var ev := _record_event(tick, "residence_moved", text, "neolocal_existing_house", rule, "existing_vacant_house", false, source, a, b, before, moves, int(left.get("count", 0)))
			return _result(true, "neolocal_existing_house", rule, ev, moves, "", "existing_vacant_house")
	var center := Vector2i((a.x + b.x) / 2, (a.y + b.y) / 2)
	if ha != null:
		center = Vector2i(ha.x, ha.y)
	elif hb != null:
		center = Vector2i(hb.x, hb.y)
	if forced_new:
		# 仅玩家明确要求建立新住所时直接创建；自动新居制不凭空生成住房，优先使用空闲房屋或回退
		var cell := _houses.find_open_site_near(center, 10)
		if cell.x < 0:
			return _result(false, "", rule, {}, [], "没有可用建址，无法建立新住所")
		var owner_family_id := a.family_id if _families.has(a.family_id) else (b.family_id if _families.has(b.family_id) else -1)
		var new_house := _houses.create_completed_house(owner_family_id, cell, tick)
		if new_house == null:
			return _result(false, "", rule, {}, [], "建立新住所失败")
		var moves2: Array = []
		var left2: Dictionary = {"count": 0}
		_move_agent(a, new_house, tick, moves2)
		_move_dependents_with(a, ha, new_house, tick, moves2, left2)
		_move_agent(b, new_house, tick, moves2)
		_move_dependents_with(b, hb, new_house, tick, moves2, left2)
		var text2 := "%s%s与%s婚后建立新住所 #%d（新居制）。" % [pre, a.display_name(), b.display_name(), new_house.id]
		var ev2 := _record_event(tick, "residence_new_house", text2, "new_house", rule, "rule_neolocal", false, source, a, b, before, moves2, int(left2.get("count", 0)))
		return _result(true, "new_house", rule, ev2, moves2, "", "rule_neolocal")
	# 自动新居制：没有空闲房屋时按现有住房逻辑回退，不无条件生成住房
	if ha != null and _can_fit(ha, [b]):
		var moves3: Array = []
		_move_agent(b, ha, tick, moves3)
		var left3: Dictionary = {"count": 0}
		_move_dependents_with(b, hb, ha, tick, moves3, left3)
		var text3 := "%s%s与%s暂无空闲新住所，%s迁入%s的住所（新居制回退）。" % [pre, a.display_name(), b.display_name(), b.display_name(), a.display_name()]
		var ev3 := _record_event(tick, "residence_capacity_fallback", text3, "fallback_to_a_house", rule, "no_vacant_house", true, source, a, b, before, moves3, int(left3.get("count", 0)))
		return _result(true, "fallback_to_a_house", rule, ev3, moves3, "", "no_vacant_house")
	if hb != null and _can_fit(hb, [a]):
		var moves4: Array = []
		_move_agent(a, hb, tick, moves4)
		var left4: Dictionary = {"count": 0}
		_move_dependents_with(a, ha, hb, tick, moves4, left4)
		var text4 := "%s%s与%s暂无空闲新住所，%s迁入%s的住所（新居制回退）。" % [pre, a.display_name(), b.display_name(), a.display_name(), b.display_name()]
		var ev4 := _record_event(tick, "residence_capacity_fallback", text4, "fallback_to_b_house", rule, "no_vacant_house", true, source, a, b, before, moves4, int(left4.get("count", 0)))
		return _result(true, "fallback_to_b_house", rule, ev4, moves4, "", "no_vacant_house")
	var text5 := "%s%s与%s暂无空闲新住所，暂维持分居（新居制回退）。" % [pre, a.display_name(), b.display_name()]
	var ev5 := _record_event(tick, "residence_capacity_fallback", text5, "separate", rule, "no_housing", true, source, a, b, before, [])
	return _result(true, "separate", rule, ev5, [], "", "no_housing")


## 玩家命令入口：指定夫妻居住安排。
func arrange_pair(a_id: int, b_id: int, tick: int, mode: String, source: String = WorldHistory.SOURCE_PLAYER) -> Dictionary:
	var a := _find_agent(a_id)
	var b := _find_agent(b_id)
	if a == null or b == null or a.id == b.id:
		return _result(false, "", "", {}, [], "夫妻居民不存在")
	if not a.alive or not b.alive:
		return _result(false, "", "", {}, [], "居民已死亡")
	if _genealogy == null or not _genealogy.active_partnerships(a.id).has(b.id):
		return _result(false, "", "", {}, [], "双方不是有效伴侣")
	var rule := _residence_rule_for(a, b)
	var before := _snapshot_before(a, b)
	var pre := _prefix(source)
	var ha := _usable_house(a)
	var hb := _usable_house(b)
	if mode == "cohabit_a" or mode == "cohabit_b":
		var primary := a if mode == "cohabit_a" else b
		var mover := b if mode == "cohabit_a" else a
		var hp := ha if mode == "cohabit_a" else hb
		var hm := hb if mode == "cohabit_a" else ha
		if hp == null:
			return _result(false, "", rule, {}, [], "%s没有可用住所" % primary.display_name())
		if hp.id == mover.house_id and hp.resident_ids.has(mover.id):
			return _result(true, "same_house", rule, {}, [], "", "already_same_house")
		if not _can_fit(hp, [mover]):
			return _result(false, "", rule, {}, [], "住所 #%d 容量不足" % hp.id)
		var moves: Array = []
		_move_agent(mover, hp, tick, moves)
		var left: Dictionary = {"count": 0}
		_move_dependents_with(mover, hm, hp, tick, moves, left)
		var text := "%s%s与%s被安排共同居住在%s的住所（%s）。" % [pre, a.display_name(), b.display_name(), primary.display_name(), _residence_label(rule)]
		var ev := _record_event(tick, "residence_moved", text, "forced_%s" % mode, rule, "player_command", false, source, a, b, before, moves, int(left.get("count", 0)))
		return _result(true, "forced_%s" % mode, rule, ev, moves, "", "player_command")
	if mode == "new_house":
		var r := _arrange_neolocal(a, b, tick, source, true)
		return r
	if mode == "dual":
		if ha == null or hb == null:
			return _result(false, "", rule, {}, [], "双方都需要有可用住所才能维持双居")
		if ha.id == hb.id:
			return _result(false, "", rule, {}, [], "双方已经同住，无需双居")
		var ev2 := _record_event(tick, "residence_dual", "%s%s与%s被安排维持双居，各自保留原有住所。" % [pre, a.display_name(), b.display_name()], "dual", rule, "player_command", false, source, a, b, before, [])
		return _result(true, "dual", rule, ev2, [], "", "player_command")
	return _result(false, "", rule, {}, [], "未知居住安排：%s" % mode)


## 玩家命令入口：指定单个成员迁入某个可用住所（只移动该成员，不自动改动其他人）。
func move_agent_to_house(agent_id: int, house_id: int, tick: int, source: String = WorldHistory.SOURCE_PLAYER) -> Dictionary:
	var agent := _find_agent(agent_id)
	if agent == null or not agent.alive:
		return _result(false, "", "", {}, [], "居民不存在或已死亡")
	var house: House = _houses.house_by_id(house_id) if _houses != null else null
	if house == null:
		return _result(false, "", "", {}, [], "房屋不存在：%d" % house_id)
	if not house.is_complete():
		return _result(false, "", "", {}, [], "房屋尚未建成")
	if agent.house_id == house.id and house.resident_ids.has(agent.id):
		return _result(false, "", _rule_of(agent), {}, [], "成员已居住在该住所")
	if not _can_fit(house, [agent]):
		return _result(false, "", _rule_of(agent), {}, [], "住所容量不足")
	var rule := _rule_of(agent)
	var before := _snapshot_before(agent, null)
	var moves: Array = []
	_move_agent(agent, house, tick, moves)
	var text := "%s%s 迁入房屋 #%d。" % [_prefix(source), agent.display_name(), house.id]
	var ev := _record_event(tick, "residence_moved", text, "forced_move", rule, "player_command", false, source, agent, null, before, moves)
	return _result(true, "forced_move", rule, ev, moves, "", "player_command")
