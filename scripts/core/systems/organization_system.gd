class_name OrganizationSystem
extends RefCounted
## B3 社会组织演化系统：世系群生成与继嗣归属、氏族形成与状态、组织分裂、组织联合（部落形成）、
## 外来人口吸纳、组织衰退与解体、组织关系网络与共同祖先叙事。
## 原则：不修改 Genealogy 中的任何生物/社会亲属事实；组织成员资格与亲属事实分离；
## 所有变化由固定周期、真实模拟指标与带滞后（连续满足次数）的阈值决定；随机流仅使用命名流 events。

const QUANT := 10000.0

var lineages: Dictionary = {}          # id -> Lineage
var next_lineage_id: int = 1
var relations: Dictionary = {}         # id -> OrganizationRelation
var next_relation_id: int = 1
var narratives: Dictionary = {}        # id -> {id, text, symbolic_ancestor_id, org_refs, created_tick}
var next_narrative_id: int = 1

var _agents: Array
var _families: Dictionary
var _genealogy: Genealogy
var _society: SocietySystem
var _history: WorldHistory
var _stats: Dictionary
var _relationships: RelationshipSystem
var _houses: HouseSystem
var _rng: RandomNumberGenerator
var _cfg: Dictionary
## 持续压力/滞后计数：key(String) -> int 或 {target,count}
var _pressure: Dictionary = {}
var _state_counters: Dictionary = {}
var _alliance_states: Dictionary = {}
var _active_agents: Array = []
var _active_bound: bool = false
var _alive_lookup: Dictionary = {}
var _ritual_cache: Dictionary = {}
var _ritual_scanned: int = 0
## 组织数据版本号：结构/成员/关系变化时递增，供谱系图判断是否需要刷新
var revision: int = 0


func bind_active_agents(active: Array) -> void:
	_active_agents = active
	_active_bound = true
	_rebuild_alive_lookup()


func _rebuild_alive_lookup() -> void:
	_alive_lookup.clear()
	if _active_bound:
		for a_v in _active_agents:
			var a: Agent = a_v
			if a.alive:
				_alive_lookup[a.id] = a
	else:
		for a_v in _agents:
			var a: Agent = a_v
			if a.alive:
				_alive_lookup[a.id] = a


func setup(agents: Array, families: Dictionary, genealogy: Genealogy, society: SocietySystem, history: WorldHistory, stats: Dictionary, relationships: RelationshipSystem, houses: HouseSystem, rng_events: RandomNumberGenerator, cfg: Dictionary) -> void:
	_agents = agents
	_families = families
	_genealogy = genealogy
	_society = society
	_history = history
	_stats = stats
	_relationships = relationships
	_houses = houses
	_rng = rng_events
	_cfg = cfg
	lineages.clear()
	relations.clear()
	narratives.clear()
	_pressure.clear()
	_state_counters.clear()
	_alliance_states.clear()
	next_lineage_id = 1
	next_relation_id = 1
	next_narrative_id = 1


func set_config(cfg: Dictionary) -> void:
	_cfg = cfg


func enabled() -> bool:
	return not _cfg.is_empty()


func _q(value: float) -> float:
	return round(value * QUANT) / QUANT


func _bump(key: String, amount: float = 1.0) -> void:
	_stats[key] = _q(float(_stats.get(key, 0.0)) + amount)


var _agent_lookup: Dictionary = {}


func bind_agent_lookup(lookup: Dictionary) -> void:
	_agent_lookup = lookup


func _find_agent(agent_id: int) -> Agent:
	if not _agent_lookup.is_empty():
		return _agent_lookup.get(agent_id, null)
	for agent_v in _agents:
		var a: Agent = agent_v
		if a.id == agent_id:
			return a
	return null


func _alive_members(member_ids: Array) -> Array:
	var out: Array = []
	for mid in member_ids:
		var a: Agent = _alive_lookup.get(int(mid), null)
		if a != null and a.alive:
			out.append(a)
	return out


func _oldest_agent_from_list(list: Array) -> int:
	var best_id := -1
	var best_age := -1.0
	for a_v in list:
		var a: Agent = a_v
		if a.age > best_age or (is_equal_approx(a.age, best_age) and (best_id < 0 or a.id < best_id)):
			best_age = a.age
			best_id = a.id
	return best_id


func _oldest_agent(member_ids: Array) -> int:
	var alive := _alive_members(member_ids)
	if not alive.is_empty():
		return _oldest_agent_from_list(alive)
	var all: Array = []
	for mid in member_ids:
		var a := _find_agent(int(mid))
		if a != null:
			all.append(a)
	return _oldest_agent_from_list(all)


func _centroid(members: Array) -> Vector2:
	if members.is_empty():
		return Vector2.ZERO
	var sx := 0.0
	var sy := 0.0
	for a_v in members:
		var a: Agent = a_v
		sx += float(a.x)
		sy += float(a.y)
	return Vector2(sx / float(members.size()), sy / float(members.size()))


## 递归量化事件/关系数据中的浮点数，保证存档 JSON 往返逐字段一致
func _q_data(value: Variant) -> Variant:
	if value is Dictionary:
		var out: Dictionary = {}
		for k in (value as Dictionary).keys():
			out[k] = _q_data((value as Dictionary)[k])
		return out
	if value is Array:
		var arr: Array = []
		for item in (value as Array):
			arr.append(_q_data(item))
		return arr
	if value is float:
		return _q(float(value))
	return value


func _event(tick: int, type: String, text: String, data: Dictionary, source: String = WorldHistory.SOURCE_INSTITUTION) -> void:
	revision += 1
	if _history == null:
		return
	_history.add_event(tick, type, text, -1, -1, [], -1, -1, _q_data(data), source)


func _add_relation(rel_type: String, source_type: String, source_id: int, target_type: String, target_id: int, tick: int, data: Dictionary = {}) -> OrganizationRelation:
	if not OrganizationRelation.ALL_TYPES.has(rel_type):
		return null
	# 去重：同类型同两端只保留一条
	for rid in relations.keys():
		var r: OrganizationRelation = relations[rid]
		if r.type == rel_type and r.source_type == source_type and r.source_id == source_id and r.target_type == target_type and r.target_id == target_id:
			return r
	var rel := OrganizationRelation.new()
	rel.id = next_relation_id
	next_relation_id += 1
	rel.type = rel_type
	rel.source_type = source_type
	rel.source_id = source_id
	rel.target_type = target_type
	rel.target_id = target_id
	rel.since_tick = tick
	rel.data = _q_data(data)
	relations[rel.id] = rel
	return rel


func record_alliance(a_id: int, b_id: int, tick: int) -> void:
	_society.add_intergroup_relation(IntergroupRelation.TYPE_ALLIANCE, a_id, b_id, tick, 1, {})
	_add_relation(OrganizationRelation.TYPE_ALLIED_WITH, "clan", a_id, "clan", b_id, tick, {})


func relations_of(org_type: String, org_id: int) -> Array:
	var out: Array = []
	var ids: Array = relations.keys()
	ids.sort()
	for rid in ids:
		var r: OrganizationRelation = relations[rid]
		if (r.source_type == org_type and r.source_id == org_id) or (r.target_type == org_type and r.target_id == org_id):
			out.append(r)
	return out


func _create_narrative(text: String, symbolic_ancestor_id: int, org_refs: Array, tick: int) -> Dictionary:
	var n := {
		"id": next_narrative_id,
		"text": text,
		"symbolic_ancestor_id": symbolic_ancestor_id,
		"org_refs": org_refs.duplicate(true),
		"created_tick": tick,
	}
	next_narrative_id += 1
	narratives[int(n["id"])] = n
	return n


func _create_lineage(lineage_name: String, founder_id: int, parent_id: int, member_ids: Array, generation: int, tick: int) -> Lineage:
	var l := Lineage.new()
	l.id = next_lineage_id
	next_lineage_id += 1
	l.name = lineage_name
	l.founding_ancestor_id = founder_id
	l.parent_lineage_id = parent_id
	l.founding_generation = generation
	l.created_tick = tick
	l.color = Lineage.color_for_id(l.id)
	revision += 1
	for mid in member_ids:
		if not l.member_ids.has(int(mid)):
			l.member_ids.append(int(mid))
	l.member_ids.sort()
	lineages[l.id] = l
	return l


# ============ 初始化 ============

func initialize_from_world() -> void:
	if not lineages.is_empty():
		return
	var clan_ids: Array = _society.clans.keys()
	clan_ids.sort()
	for cid_v in clan_ids:
		var clan: Clan = _society.clans[cid_v]
		if clan.member_ids.is_empty():
			continue
		var founder := _oldest_agent(clan.member_ids)
		if founder < 0:
			continue
		var l := _create_lineage(clan.name + "世系", founder, -1, clan.member_ids, 0, clan.created_tick)
		l.identity_strength = 0.6
		l.continuity = 0.6
		l.political_autonomy = 0.35
		clan.constituent_lineages = [l.id]
		if clan.founding_ancestor_id < 0:
			clan.founding_ancestor_id = founder
		if clan.identity_strength <= 0.0:
			clan.identity_strength = 0.6
		clan.identity_strength = maxf(clan.identity_strength, 0.55)
		clan.internal_cooperation = maxf(clan.internal_cooperation, 0.4)
		if clan.status == "":
			clan.status = "established"
		if clan.ancestor_narrative == "":
			var founder_agent := _find_agent(founder)
			var founder_name := founder_agent.display_name() if founder_agent != null else "一位先辈"
			var n := _create_narrative("氏族「%s」尊奉先祖 %s 为共同祖先。" % [clan.name, founder_name], founder, [{"type": "clan", "id": clan.id}, {"type": "lineage", "id": l.id}], l.created_tick)
			clan.ancestor_narrative_id = int(n["id"])
			clan.ancestor_narrative = str(n["text"])
		for mid in clan.member_ids:
			var a := _find_agent(int(mid))
			if a != null and a.lineage_id < 0:
				a.lineage_id = l.id
				a.lineage_ids = [l.id]
	# 尚未归入任何氏族的居民：按家族/自身建立世系
	for agent_v in _agents:
		var a: Agent = agent_v
		if a.lineage_id < 0:
			_ensure_lineage_for_agent(a, 0)
	# 初始部落状态
	var tids: Array = _society.tribes.keys()
	tids.sort()
	for tid_v in tids:
		var t: Tribe = _society.tribes[tid_v]
		if t.status == "independent":
			t.status = "alliance"
		t.identity_strength = maxf(t.identity_strength, 0.55)
		t.common_defense_strength = maxf(t.common_defense_strength, 0.5)
		t.ritual_cohesion = maxf(t.ritual_cohesion, 0.5)
		t.political_authority = maxf(t.political_authority, 0.45)
		t.resource_sharing = maxf(t.resource_sharing, 0.35)


# ============ 继嗣与世系归属 ============

func _descent_rule_for(gest: Agent, co_parent: Agent) -> String:
	if _society != null:
		if gest != null and gest.clan_id >= 0 and _society.clans.has(gest.clan_id):
			var c: Clan = _society.clans[gest.clan_id]
			if c.descent_rule != "":
				return c.descent_rule
			var inst := _society.institution_for_clan(gest.clan_id)
			if inst != null:
				return inst.descent_rule
		if co_parent != null and co_parent.clan_id >= 0 and _society.clans.has(co_parent.clan_id):
			var c2: Clan = _society.clans[co_parent.clan_id]
			if c2.descent_rule != "":
				return c2.descent_rule
			var inst2 := _society.institution_for_clan(co_parent.clan_id)
			if inst2 != null:
				return inst2.descent_rule
		var inst3 := _society.institution_for_clan(-1)
		if inst3 != null:
			return inst3.descent_rule
	return KinshipInstitution.DESCENT_BILATERAL


func _lineage_name_for(agent: Agent) -> String:
	if agent == null:
		return "无名世系"
	var s := agent.surname
	if s == "":
		s = agent.display_name().substr(0, 1)
	return "%s氏世系" % s


func _ensure_lineage_for_agent(agent: Agent, tick: int) -> int:
	if agent == null:
		return -1
	if agent.lineage_id >= 0 and lineages.has(agent.lineage_id):
		return agent.lineage_id
	if not agent.lineage_ids.is_empty():
		for lid in agent.lineage_ids:
			if lineages.has(int(lid)):
				agent.lineage_id = int(lid)
				return agent.lineage_id
	var l := _create_lineage(_lineage_name_for(agent), agent.id, -1, [agent.id], 0, tick)
	agent.lineage_id = l.id
	agent.lineage_ids = [l.id]
	if agent.clan_id >= 0 and _society.clans.has(agent.clan_id):
		var c: Clan = _society.clans[agent.clan_id]
		if not c.constituent_lineages.has(l.id):
			c.constituent_lineages.append(l.id)
	return l.id


## 婚后随配偶改变氏族与世系归属（单系继嗣 / 从夫居 / 从妻居）：
## 把迁入方的世系成员资格迁移到配偶主世系，使谱系图中的世系颜色、图腾与部落身份同步变化。
func reassign_agent_lineage(agent: Agent, anchor: Agent, tick: int) -> void:
	if agent == null or anchor == null:
		return
	var target_l := _ensure_lineage_for_agent(anchor, tick)
	if target_l < 0:
		return
	var tl: Lineage = lineages.get(target_l, null)
	var old_ids: Array = []
	if agent.lineage_id >= 0:
		old_ids.append(agent.lineage_id)
	for lid_v in agent.lineage_ids:
		if not old_ids.has(int(lid_v)):
			old_ids.append(int(lid_v))
	for oid_v in old_ids:
		var oid := int(oid_v)
		if oid == target_l:
			continue
		var old_l: Lineage = lineages.get(oid, null)
		if old_l != null:
			old_l.member_ids.erase(agent.id)
	if tl != null and not tl.member_ids.has(agent.id):
		tl.member_ids.append(agent.id)
		tl.member_ids.sort()
	agent.lineage_id = target_l
	agent.lineage_ids = [target_l]
	if agent.clan_id >= 0 and _society != null and _society.clans.has(agent.clan_id):
		var c: Clan = _society.clans[agent.clan_id]
		if not c.constituent_lineages.has(target_l):
			c.constituent_lineages.append(target_l)


## 新生儿世系归属：按所属氏族继嗣规则从生物父母世系计算；不改变任何亲子边事实。
func on_birth(child: Agent, gest: Agent, co_parent: Agent, tick: int) -> Array[int]:
	if child == null:
		return []
	var rule := _descent_rule_for(gest, co_parent)
	var g_l := _ensure_lineage_for_agent(gest, tick)
	var c_l := _ensure_lineage_for_agent(co_parent, tick) if co_parent != null else -1
	var result: Array[int] = []
	match rule:
		KinshipInstitution.DESCENT_PATRILINEAL:
			if c_l >= 0:
				result.append(c_l)
			elif g_l >= 0:
				result.append(g_l)
		KinshipInstitution.DESCENT_MATRILINEAL:
			if g_l >= 0:
				result.append(g_l)
			elif c_l >= 0:
				result.append(c_l)
		KinshipInstitution.DESCENT_AMBILINEAL:
			if g_l >= 0 and c_l >= 0 and g_l != c_l:
				var gl: Lineage = lineages.get(g_l, null)
				var cl: Lineage = lineages.get(c_l, null)
				var gp := _alive_members(gl.member_ids).size() if gl != null else 0
				var cp := _alive_members(cl.member_ids).size() if cl != null else 0
				if cp < gp:
					result.append(c_l)
				else:
					result.append(g_l)
			elif g_l >= 0:
				result.append(g_l)
			elif c_l >= 0:
				result.append(c_l)
		_:
			# bilateral（双边）与其他默认：保留父母双方世系，主归属随妊娠者
			if g_l >= 0:
				result.append(g_l)
			if c_l >= 0 and not result.has(c_l):
				result.append(c_l)
	if result.is_empty():
		var nl := _create_lineage(_lineage_name_for(child), child.id, -1, [child.id], 0, tick)
		result.append(nl.id)
	child.lineage_id = result[0]
	child.lineage_ids = result.duplicate()
	for lid in result:
		var l: Lineage = lineages.get(lid, null)
		if l != null and not l.member_ids.has(child.id):
			l.member_ids.append(child.id)
			l.member_ids.sort()
	return result


# ============ 周期评估 ============

func update(tick: int) -> void:
	if not enabled():
		return
	var interval := maxi(int(_cfg.get("check_interval_ticks", 20)), 1)
	if tick % interval != 0:
		return
	_update_metrics(tick)
	_form_clans(tick)
	_evaluate_lineage_splits(tick)
	_evaluate_clan_splits(tick)
	_evaluate_unions(tick)
	_evaluate_absorption(tick)
	_evaluate_dissolution(tick)
	_evaluate_institution_evolution(tick)


## 亲属制度渐进演化（B7 扩展）：从群婚等早期制度出发，按固定周期以低概率随机演变为其他已有制度预设。
## 只调用现有 set_clan_institution 并写入带旧/新快照的历史事件；不改变既有婚姻与亲属事实。
func _evaluate_institution_evolution(tick: int) -> void:
	if not bool(_cfg.get("institution_evolution_enabled", true)):
		return
	var interval := maxi(int(_cfg.get("institution_evolution_interval_ticks", 120)), 1)
	if tick <= 0 or tick % interval != 0:
		return
	var chance := clampf(float(_cfg.get("institution_evolution_chance", 0.15)), 0.0, 1.0)
	var min_pop := maxi(int(_cfg.get("institution_evolution_min_population", 3)), 1)
	var cids: Array = _society.clans.keys()
	cids.sort()
	for cid_v in cids:
		var c: Clan = _society.clans[cid_v]
		if not c.is_active():
			continue
		if _alive_members(c.member_ids).size() < min_pop:
			continue
		if _rng.randf() >= chance:
			continue
		var new_id := _pick_evolved_institution(c.institution_id)
		if new_id == "" or new_id == c.institution_id:
			continue
		apply_natural_institution_change(c.id, new_id, tick)


## 自然演化路径的制度变更：写入模拟系统来源的历史事件与旧/新规则快照，供成就系统识别自然发现。
func apply_natural_institution_change(clan_id: int, new_id: String, tick: int) -> bool:
	if _society == null or not _society.institutions.has(new_id):
		return false
	var c: Clan = _society.clans.get(clan_id, null)
	if c == null or not c.is_active():
		return false
	if c.institution_id == new_id:
		return false
	var old_id := c.institution_id
	var old_rules := _clan_institution_snapshot(c)
	if not _society.set_clan_institution(c.id, new_id):
		return false
	var new_rules := _clan_institution_snapshot(c)
	_event(tick, "clan_institution_changed",
		"氏族「%s」的亲属制度逐渐由「%s」演变为「%s」。" % [c.name, _institution_name(old_id), _institution_name(new_id)],
		{"clan_id": c.id, "old_institution_id": old_id, "institution_id": new_id, "old_rules": old_rules, "new_rules": new_rules, "reason": "institution_evolution"},
		WorldHistory.SOURCE_INSTITUTION)
	return true


func _pick_evolved_institution(current_id: String) -> String:
	var ids: Array = _society.institutions.keys()
	ids.sort()
	var candidates: Array = []
	var total_weight := 0.0
	for id_v in ids:
		var iid := str(id_v)
		if iid == current_id:
			continue
		var w := 1.0
		if iid == "default":
			w = 3.0
		elif iid == "clan_exogamy_polygamy":
			w = 2.0
		candidates.append({"id": iid, "w": w})
		total_weight += w
	if candidates.is_empty() or total_weight <= 0.0:
		return ""
	var roll := _rng.randf() * total_weight
	var acc := 0.0
	for cand_v in candidates:
		var cand: Dictionary = cand_v
		acc += float(cand["w"])
		if roll <= acc:
			return str(cand["id"])
	return str((candidates[candidates.size() - 1] as Dictionary)["id"])


func _institution_name(inst_id: String) -> String:
	if _society != null and _society.institutions.has(inst_id):
		return (_society.institutions[inst_id] as KinshipInstitution).name
	return inst_id


func _clan_institution_snapshot(c: Clan) -> Dictionary:
	var inst: KinshipInstitution = _society.institution_for_clan(c.id) if _society != null else null
	var eff_marriage := c.marriage_rule_override
	if eff_marriage == "" and inst != null:
		eff_marriage = inst.marriage_rule
	var eff_descent := c.descent_rule
	if eff_descent == "" and inst != null:
		eff_descent = inst.descent_rule
	return {
		"institution_id": c.institution_id,
		"partnership_system": inst.partnership_system if inst != null else "",
		"max_active_partnerships": inst.max_active_partnerships if inst != null else 1,
		"descent_rule": eff_descent,
		"residence_rule": inst.residence_rule if inst != null else "",
		"marriage_rule": eff_marriage,
		"social_parent_rule": inst.social_parent_rule if inst != null else "",
		"care_rule": inst.care_rule if inst != null else "",
		"inheritance_rule": inst.inheritance_rule if inst != null else "",
	}


func _pick_new_clan_name() -> String:
	var used: Dictionary = {}
	for cid_v in _society.clans.keys():
		used[(_society.clans[cid_v] as Clan).name] = true
	return OrgNames.pick_clan_name(used, _rng)


func _pick_new_tribe_name() -> String:
	var used: Dictionary = {}
	for tid_v in _society.tribes.keys():
		used[(_society.tribes[tid_v] as Tribe).name] = true
	return OrgNames.pick_tribe_name(used, _rng)


func _internal_cooperation(members: Array) -> float:
	if members.size() < 2:
		return 0.0
	var total := 0.0
	var pairs := 0
	var id_set: Dictionary = {}
	for a_v in members:
		id_set[(a_v as Agent).id] = true
	for i in range(members.size()):
		var a: Agent = members[i]
		for j in range(i + 1, members.size()):
			var b: Agent = members[j]
			total += _relationships.familiarity(a.id, b.id)
			pairs += 1
	var avg := total / float(maxi(pairs, 1))
	var care_links := 0
	for a_v in members:
		var a: Agent = a_v
		for dep_id in _genealogy.dependents(a.id):
			if id_set.has(int(dep_id)):
				care_links += 1
	return clampf(avg / 4.0 + float(care_links) / float(maxi(members.size(), 1)) * 0.3, 0.0, 1.0)


func _ritual_count_for_clan(clan_id: int) -> int:
	return int(_ritual_cache.get(clan_id, 0))


func _rebuild_ritual_cache() -> void:
	if _history == null:
		return
	var total := _history.events.size()
	if total < _ritual_scanned:
		_ritual_cache.clear()
		_ritual_scanned = 0
	# 增量扫描新增历史事件，避免后期每 20 tick 重扫全部历史
	for i in range(_ritual_scanned, total):
		var ev: Dictionary = _history.events[i]
		if str(ev.get("type", "")) != "ritual_held":
			continue
		var d: Variant = ev.get("data", {})
		if d is Dictionary:
			var cid := int((d as Dictionary).get("clan_id", -2))
			if cid >= 0:
				_ritual_cache[cid] = int(_ritual_cache.get(cid, 0)) + 1
	_ritual_scanned = total


func _clan_identity_target(c: Clan, members: Array) -> float:
	var pop := float(members.size())
	var base := 0.28
	var pop_part := clampf(pop / 12.0, 0.0, 1.0) * 0.15
	var totem_part := 0.12 if c.totem_id >= 0 else 0.0
	var ritual_part := clampf(float(_ritual_count_for_clan(c.id)) * 0.03, 0.0, 0.18)
	var coop_part := c.internal_cooperation * 0.35
	return clampf(base + pop_part + totem_part + ritual_part + coop_part, 0.0, 1.0)


func _update_clan_status(c: Clan, pop: int, tick: int) -> void:
	if pop <= 0:
		return
	var target := c.status
	if pop <= int(_cfg.get("dissolve_population", 2)) or c.identity_strength < float(_cfg.get("decline_identity", 0.35)):
		target = "declining"
	elif pop >= int(_cfg.get("institutionalize_population", 12)) and c.identity_strength >= float(_cfg.get("institutionalize_identity", 0.75)):
		target = "institutionalized"
	elif pop >= int(_cfg.get("establish_population", 6)) and c.identity_strength >= float(_cfg.get("establish_identity", 0.55)):
		target = "established"
	elif c.status == "established" or c.status == "institutionalized":
		target = c.status
	else:
		target = "emerging" if c.identity_strength >= float(_cfg.get("clan_formation_identity", 0.4)) else "unformed"
	var key := "clan_status_" + str(c.id)
	if target == c.status:
		_state_counters.erase(key)
		return
	var pending: Dictionary = _state_counters.get(key, {})
	if pending.is_empty() or str(pending.get("target", "")) != target:
		_state_counters[key] = {"target": target, "count": 1}
		return
	pending["count"] = int(pending["count"]) + 1
	_state_counters[key] = pending
	if int(pending["count"]) >= int(_cfg.get("state_sustain_checks", 3)):
		var old := c.status
		c.status = target
		_state_counters.erase(key)
		_event(tick, "org_status_changed", "氏族「%s」状态由 %s 变为 %s。" % [c.name, old, target], {"org_type": "clan", "org_id": c.id, "old_status": old, "status": target, "clan_id": c.id})


func _update_metrics(tick: int) -> void:
	_rebuild_alive_lookup()
	_rebuild_ritual_cache()
	var clan_ids: Array = _society.clans.keys()
	clan_ids.sort()
	for cid_v in clan_ids:
		var c: Clan = _society.clans[cid_v]
		if not c.is_active():
			continue
		var members := _alive_members(c.member_ids)
		var pop := members.size()
		var coop := _internal_cooperation(members)
		c.internal_cooperation = _q(lerpf(c.internal_cooperation, coop, 0.25))
		var target_id := _clan_identity_target(c, members)
		c.identity_strength = _q(clampf(lerpf(c.identity_strength, target_id, 0.25), 0.0, 1.0))
		c.political_autonomy = _q(clampf(lerpf(c.political_autonomy, clampf(0.2 + float(pop) / 20.0 + c.identity_strength * 0.3, 0.0, 1.0), 0.2), 0.0, 1.0))
		_update_clan_status(c, pop, tick)
	var tids: Array = _society.tribes.keys()
	tids.sort()
	for tid_v in tids:
		var t: Tribe = _society.tribes[tid_v]
		if not t.is_active():
			continue
		var active_clans: Array = []
		for cid in t.clan_ids:
			var c: Clan = _society.clans.get(int(cid), null)
			if c != null and c.is_active() and _alive_members(c.member_ids).size() > 0:
				active_clans.append(c)
		if active_clans.is_empty():
			continue
		var id_sum := 0.0
		var totem_ids: Dictionary = {}
		var with_totem := 0
		for c_v in active_clans:
			var c2: Clan = c_v
			id_sum += c2.identity_strength
			if c2.totem_id >= 0:
				with_totem += 1
				totem_ids[c2.totem_id] = int(totem_ids.get(c2.totem_id, 0)) + 1
		var shared_totem := false
		for k in totem_ids.keys():
			if int(totem_ids[k]) >= 2:
				shared_totem = true
		var ritual_target := 0.75 if shared_totem else (0.5 if with_totem == active_clans.size() else 0.35)
		var n := float(active_clans.size())
		t.identity_strength = _q(clampf(lerpf(t.identity_strength, clampf(0.25 + 0.55 * (id_sum / n) + 0.06 * n, 0.0, 1.0), 0.2), 0.0, 1.0))
		t.ritual_cohesion = _q(clampf(lerpf(t.ritual_cohesion, ritual_target, 0.15), 0.0, 1.0))
		t.common_defense_strength = _q(clampf(lerpf(t.common_defense_strength, clampf(0.2 + 0.12 * n + 0.3 * t.identity_strength, 0.0, 1.0), 0.15), 0.0, 1.0))
		t.political_authority = _q(clampf(lerpf(t.political_authority, clampf(0.2 + 0.1 * n + 0.4 * t.identity_strength, 0.0, 1.0), 0.15), 0.0, 1.0))
		t.resource_sharing = _q(clampf(lerpf(t.resource_sharing, 0.2 + 0.3 * t.ritual_cohesion, 0.1), 0.0, 1.0))
		if t.status in ["independent", "contact", "alliance", "confederation", "integrated"]:
			if t.identity_strength >= 0.75 and t.political_authority >= 0.65:
				t.status = "integrated"
			elif t.identity_strength >= 0.58:
				t.status = "confederation"
			elif t.identity_strength >= 0.45:
				t.status = "alliance"
			elif t.identity_strength < float(_cfg.get("decline_identity", 0.35)):
				t.status = "declining"


func _form_clans(tick: int) -> void:
	var min_size := int(_cfg.get("clan_formation_min_size", 4))
	var min_identity := float(_cfg.get("clan_formation_identity", 0.4))
	var lids: Array = lineages.keys()
	lids.sort()
	for lid_v in lids:
		var l: Lineage = lineages[lid_v]
		if not l.is_active():
			continue
		var members := _alive_members(l.member_ids)
		if members.size() < min_size or l.identity_strength < min_identity:
			continue
		var attached := false
		for cid_v in _society.clans.keys():
			var c: Clan = _society.clans[cid_v]
			if c.is_active() and c.constituent_lineages.has(l.id):
				attached = true
				break
		if attached:
			continue
		var free_members: Array = []
		for a_v in members:
			var a: Agent = a_v
			if a.clan_id < 0 or not _society.clans.has(a.clan_id) or not (_society.clans[a.clan_id] as Clan).is_active():
				free_members.append(a)
		if free_members.size() < min_size:
			continue
		var founder := _oldest_agent_from_list(free_members)
		var new_clan: Clan = _society.create_clan(_pick_new_clan_name(), -1, _society.default_institution_id, -1, tick)
		if new_clan == null:
			continue
		new_clan.constituent_lineages = [l.id]
		new_clan.founding_ancestor_id = l.founding_ancestor_id if l.founding_ancestor_id >= 0 else founder
		new_clan.status = "emerging"
		new_clan.identity_strength = l.identity_strength
		new_clan.internal_cooperation = 0.4
		new_clan.political_autonomy = 0.45
		new_clan.descent_rule = _descent_rule_for(free_members[0], null)
		var ids: Array[int] = []
		for a_v in free_members:
			var a: Agent = a_v
			_society.set_agent_clan(a, new_clan.id)
			ids.append(a.id)
		var anc_agent := _find_agent(new_clan.founding_ancestor_id)
		var anc_name := anc_agent.display_name() if anc_agent != null else "一位先辈"
		var n := _create_narrative("氏族「%s」以世系先祖 %s 为共同祖先叙事。" % [new_clan.name, anc_name], new_clan.founding_ancestor_id, [{"type": "clan", "id": new_clan.id}, {"type": "lineage", "id": l.id}], tick)
		new_clan.ancestor_narrative_id = int(n["id"])
		new_clan.ancestor_narrative = str(n["text"])
		_add_relation(OrganizationRelation.TYPE_DESCENDED_FROM, "clan", new_clan.id, "lineage", l.id, tick, {})
		_bump("clans_formed")
		_event(tick, "clan_formed", "世系群「%s」形成新氏族「%s」（%d 人）。" % [l.name, new_clan.name, ids.size()], {"org_type": "clan", "org_id": new_clan.id, "lineage_id": l.id, "member_ids": ids, "clan_id": new_clan.id, "institution_id": new_clan.institution_id, "descent_rule": new_clan.descent_rule, "membership_rule": new_clan.membership_rule})


func _evaluate_lineage_splits(tick: int) -> void:
	var min_members := int(_cfg.get("lineage_split_min_members", 6))
	var min_branch := int(_cfg.get("lineage_split_min_branch", 3))
	var dist_threshold := float(_cfg.get("split_distance_threshold", 8.0))
	var sustain := maxi(int(_cfg.get("split_sustain_checks", 3)), 1)
	var lids: Array = lineages.keys()
	lids.sort()
	for lid_v in lids:
		var l: Lineage = lineages[lid_v]
		if not l.is_active():
			continue
		var members := _alive_members(l.member_ids)
		if members.size() < min_members:
			_pressure.erase("lineage_split_" + str(l.id))
			continue
		var center := _centroid(members)
		var far: Array = []
		var near: Array = []
		for a_v in members:
			var a: Agent = a_v
			var d := absf(float(a.x) - center.x) + absf(float(a.y) - center.y)
			if d > dist_threshold:
				far.append(a)
			else:
				near.append(a)
		var key := "lineage_split_" + str(l.id)
		if far.size() < min_branch or near.size() < 2:
			_pressure.erase(key)
			continue
		_pressure[key] = int(_pressure.get(key, 0)) + 1
		if int(_pressure[key]) < sustain:
			continue
		_pressure.erase(key)
		var ids: Array[int] = []
		for a_v in far:
			ids.append((a_v as Agent).id)
		split_lineage(l.id, ids, "Migration", tick)


func split_lineage(lineage_id: int, member_ids: Array, reason: String, tick: int) -> Lineage:
	var old: Lineage = lineages.get(lineage_id, null)
	if old == null or not old.is_active():
		return null
	var ids: Array[int] = []
	for mid in member_ids:
		var id := int(mid)
		if old.member_ids.has(id) and not ids.has(id):
			ids.append(id)
	if ids.is_empty() or ids.size() >= old.member_ids.size():
		return null
	var branch: Array = []
	for id in ids:
		var a := _find_agent(id)
		if a != null:
			branch.append(a)
	var founder := _oldest_agent_from_list(branch)
	var nl := _create_lineage(old.name + "·分支", founder, old.id, ids, old.founding_generation + 1, tick)
	nl.identity_strength = _q(maxf(0.35, old.identity_strength * 0.9))
	nl.continuity = 0.4
	nl.political_autonomy = 0.55
	for id in ids:
		old.member_ids.erase(id)
		var a := _find_agent(id)
		if a != null:
			if a.lineage_id == old.id:
				a.lineage_id = nl.id
			a.lineage_ids.erase(old.id)
			if not a.lineage_ids.has(nl.id):
				a.lineage_ids.push_front(nl.id)
	old.identity_strength = _q(maxf(0.2, old.identity_strength - 0.05))
	_add_relation(OrganizationRelation.TYPE_SPLIT_FROM, "lineage", nl.id, "lineage", old.id, tick, {"reason": reason})
	_bump("orgs_split")
	_event(tick, "org_split", "世系群「%s」分裂出新世系「%s」（%d 人，原因：%s）。" % [old.name, nl.name, ids.size(), reason], {"org_type": "lineage", "org_id": nl.id, "source_org_type": "lineage", "source_org_id": old.id, "member_ids": ids, "reason": reason})
	return nl


func _evaluate_clan_splits(tick: int) -> void:
	var min_pop := int(_cfg.get("split_min_clan_population", 8))
	var min_branch := int(_cfg.get("split_min_branch_size", 3))
	var dist_threshold := float(_cfg.get("split_distance_threshold", 8.0))
	var sustain := maxi(int(_cfg.get("split_sustain_checks", 3)), 1)
	var cids: Array = _society.clans.keys()
	cids.sort()
	for cid_v in cids:
		var c: Clan = _society.clans[cid_v]
		if not c.is_active():
			continue
		var members := _alive_members(c.member_ids)
		var key := "clan_split_" + str(c.id)
		if members.size() < min_pop:
			_pressure.erase(key)
			continue
		var center := _centroid(members)
		var far: Array = []
		var near: Array = []
		for a_v in members:
			var a: Agent = a_v
			var d := absf(float(a.x) - center.x) + absf(float(a.y) - center.y)
			if d > dist_threshold:
				far.append(a)
			else:
				near.append(a)
		if far.size() < min_branch or near.size() < 2:
			_pressure.erase(key)
			continue
		# 分支独立性：分支内部熟悉度 + 与原组织权威距离；按概率触发（命名流 events）
		_pressure[key] = int(_pressure.get(key, 0)) + 1
		if int(_pressure[key]) < sustain:
			continue
		_pressure.erase(key)
		var ids: Array[int] = []
		for a_v in far:
			ids.append((a_v as Agent).id)
		split_clan(c.id, ids, "Migration", tick)


func split_clan(clan_id: int, member_ids: Array, reason: String, tick: int) -> Clan:
	var old: Clan = _society.clans.get(clan_id, null)
	if old == null or not old.is_active():
		return null
	var ids: Array[int] = []
	for mid in member_ids:
		var id := int(mid)
		if old.member_ids.has(id) and not ids.has(id):
			ids.append(id)
	if ids.is_empty() or ids.size() >= old.member_ids.size():
		return null
	var branch: Array = []
	for id in ids:
		var a := _find_agent(id)
		if a != null:
			branch.append(a)
	var founder := _oldest_agent_from_list(branch)
	var new_clan: Clan = _society.create_clan(_pick_new_clan_name(), -1, old.institution_id, old.totem_id, tick)
	if new_clan == null:
		return null
	new_clan.descent_rule = old.descent_rule
	new_clan.marriage_rule_override = old.marriage_rule_override
	new_clan.founding_ancestor_id = founder
	new_clan.status = "emerging"
	new_clan.identity_strength = _q(maxf(0.4, old.identity_strength * 0.85))
	new_clan.internal_cooperation = 0.4
	new_clan.political_autonomy = 0.65
	new_clan.tribe_id = -1
	new_clan.parent_org_type = "clan"
	new_clan.parent_org_id = old.id
	var branch_lineages: Dictionary = {}
	for id in ids:
		old.member_ids.erase(id)
		var a := _find_agent(id)
		if a == null:
			continue
		_society.set_agent_clan(a, new_clan.id)
		var lid := a.lineage_id
		if lid >= 0:
			branch_lineages[lid] = true
			if not new_clan.constituent_lineages.has(lid):
				new_clan.constituent_lineages.append(lid)
	# 若某世系同时跨越分支与原氏族，则同步分裂该世系
	for lid_v in branch_lineages.keys():
		var lid := int(lid_v)
		var l: Lineage = lineages.get(lid, null)
		if l == null or not l.is_active():
			continue
		var branch_ids: Array[int] = []
		var total_in_branch := 0
		for id in ids:
			var a := _find_agent(id)
			if a != null and (a.lineage_id == lid or a.lineage_ids.has(lid)):
				branch_ids.append(id)
				total_in_branch += 1
		var total := _alive_members(l.member_ids).size()
		if total_in_branch >= 2 and total - total_in_branch >= 1:
			split_lineage(lid, branch_ids, reason, tick)
	old.identity_strength = _q(maxf(0.2, old.identity_strength - 0.08))
	old.internal_cooperation = _q(maxf(0.0, old.internal_cooperation - 0.05))
	var founder_a := _find_agent(founder)
	var founder_n := founder_a.display_name() if founder_a != null else "一位先辈"
	var n := _create_narrative("氏族「%s」由氏族「%s」分裂而来（原因：%s），尊奉先祖 %s。" % [new_clan.name, old.name, reason, founder_n], founder, [{"type": "clan", "id": new_clan.id}, {"type": "clan", "id": old.id}], tick)
	new_clan.ancestor_narrative_id = int(n["id"])
	new_clan.ancestor_narrative = str(n["text"])
	_add_relation(OrganizationRelation.TYPE_SPLIT_FROM, "clan", new_clan.id, "clan", old.id, tick, {"reason": reason})
	_bump("clans_split")
	_event(tick, "org_split", "氏族「%s」分裂出新氏族「%s」（%d 人，原因：%s）。" % [old.name, new_clan.name, ids.size(), reason], {"org_type": "clan", "org_id": new_clan.id, "source_org_type": "clan", "source_org_id": old.id, "member_ids": ids, "reason": reason, "clan_id": new_clan.id, "old_clan_id": old.id, "institution_id": new_clan.institution_id, "descent_rule": new_clan.descent_rule, "marriage_rule_override": new_clan.marriage_rule_override, "membership_rule": new_clan.membership_rule})
	return new_clan


# ============ 组织联合（AllianceEvaluation） ============

func _pair_key_for_clans(ca: int, cb: int) -> String:
	return "%d_%d" % [mini(ca, cb), maxi(ca, cb)]


## 一次遍历 Genealogy 边，统计所有氏族两两之间的伴侣关系与活跃照料关系，避免对每个氏族对重复全表扫描。
func _build_pair_counts() -> Dictionary:
	var partnerships: Dictionary = {}
	var cares: Dictionary = {}
	var member_clans: Dictionary = {}
	if _society != null:
		for cid_v in _society.clans.keys():
			var c: Clan = _society.clans[cid_v]
			for mid in c.member_ids:
				var aid := int(mid)
				if not member_clans.has(aid):
					member_clans[aid] = []
				(member_clans[aid] as Array).append(c.id)
	if member_clans.is_empty():
		return {"p": partnerships, "c": cares}
	for edge_v in _genealogy.edges:
		var e: Dictionary = edge_v
		var etype := str(e["type"])
		if etype != Genealogy.TYPE_PARTNERSHIP and etype != Genealogy.TYPE_CARE:
			continue
		if etype == Genealogy.TYPE_CARE and int(e["until_tick"]) >= 0:
			continue
		var ca_list: Array = member_clans.get(int(e["a"]), [])
		var cb_list: Array = member_clans.get(int(e["b"]), [])
		if ca_list.is_empty() or cb_list.is_empty():
			continue
		var target: Dictionary = partnerships if etype == Genealogy.TYPE_PARTNERSHIP else cares
		var edge_keys: Dictionary = {}
		for ca_v in ca_list:
			for cb_v in cb_list:
				var ca := int(ca_v)
				var cb := int(cb_v)
				if ca == cb:
					continue
				edge_keys[_pair_key_for_clans(ca, cb)] = true
		for key_v in edge_keys.keys():
			target[key_v] = int(target.get(key_v, 0)) + 1
	return {"p": partnerships, "c": cares}


func _count_partnerships_between(a: Clan, b: Clan) -> int:
	var count := 0
	var a_ids: Dictionary = {}
	var b_ids: Dictionary = {}
	for mid in a.member_ids:
		a_ids[int(mid)] = true
	for mid in b.member_ids:
		b_ids[int(mid)] = true
	for edge_v in _genealogy.edges:
		var e: Dictionary = edge_v
		if str(e["type"]) != Genealogy.TYPE_PARTNERSHIP:
			continue
		var x := int(e["a"])
		var y := int(e["b"])
		if (a_ids.has(x) and b_ids.has(y)) or (a_ids.has(y) and b_ids.has(x)):
			count += 1
	return count


func _count_care_between(a: Clan, b: Clan) -> int:
	var count := 0
	var a_ids: Dictionary = {}
	var b_ids: Dictionary = {}
	for mid in a.member_ids:
		a_ids[int(mid)] = true
	for mid in b.member_ids:
		b_ids[int(mid)] = true
	for edge_v in _genealogy.edges:
		var e: Dictionary = edge_v
		if str(e["type"]) != Genealogy.TYPE_CARE or int(e["until_tick"]) >= 0:
			continue
		var x := int(e["a"])
		var y := int(e["b"])
		if (a_ids.has(x) and b_ids.has(y)) or (a_ids.has(y) and b_ids.has(x)):
			count += 1
	return count


func _intergroup_count(a_id: int, b_id: int, rel_type: String) -> int:
	var total := 0
	for r_v in _society.relations_between(a_id, b_id, rel_type):
		var r: IntergroupRelation = r_v
		if r.is_active():
			total += r.count
	return total


func _shared_granary(a_id: int, b_id: int) -> float:
	# 若两氏族共同使用同一座粮仓，视为有资源交换/共享联系（由真实数据派生）
	if _society == null:
		return 0.0
	return 0.0


func alliance_metrics(a: Clan, b: Clan, pair_counts: Dictionary = {}) -> Dictionary:
	var marriages := 0
	var cares := 0
	if not pair_counts.is_empty():
		var key := _pair_key_for_clans(a.id, b.id)
		marriages = int((pair_counts.get("p", {}) as Dictionary).get(key, 0))
		cares = int((pair_counts.get("c", {}) as Dictionary).get(key, 0))
	else:
		marriages = _count_partnerships_between(a, b)
		cares = _count_care_between(a, b)
	var mutual_aid := clampf(float(cares) / 2.0 + float(_intergroup_count(a.id, b.id, IntergroupRelation.TYPE_MUTUAL_AID)) * 0.5, 0.0, 1.0)
	var trade := clampf(float(_intergroup_count(a.id, b.id, IntergroupRelation.TYPE_TRADE)) * 0.5, 0.0, 1.0)
	var defense := clampf(float(_intergroup_count(a.id, b.id, IntergroupRelation.TYPE_ALLIANCE)) * 0.5 + (0.4 if a.tribe_id >= 0 and a.tribe_id == b.tribe_id else 0.0), 0.0, 1.0)
	var rituals := 0.0
	if a.totem_id >= 0 and a.totem_id == b.totem_id:
		rituals = 1.0
	elif a.totem_id >= 0 and b.totem_id >= 0:
		rituals = 0.4
	else:
		rituals = 0.2
	var identity_overlap := 0.1
	if a.tribe_id >= 0 and a.tribe_id == b.tribe_id:
		identity_overlap = 1.0
	elif a.totem_id >= 0 and a.totem_id == b.totem_id:
		identity_overlap = 0.5
	var conflict := clampf(float(_intergroup_count(a.id, b.id, IntergroupRelation.TYPE_CONFLICT)) * 0.5, 0.0, 1.0)
	var metrics := {
		"marriage_connection": clampf(float(marriages) / 3.0, 0.0, 1.0),
		"mutual_aid": mutual_aid,
		"trade_connection": trade,
		"defense_cooperation": defense,
		"shared_rituals": rituals,
		"identity_overlap": identity_overlap,
		"conflict_level": conflict,
		"marriage_count": marriages,
		"care_count": cares,
	}
	var score := float(metrics["marriage_connection"]) * float(_cfg.get("weight_marriage", 0.25)) \
		+ float(metrics["mutual_aid"]) * float(_cfg.get("weight_mutual_aid", 0.15)) \
		+ float(metrics["trade_connection"]) * float(_cfg.get("weight_trade", 0.1)) \
		+ float(metrics["defense_cooperation"]) * float(_cfg.get("weight_defense", 0.15)) \
		+ float(metrics["shared_rituals"]) * float(_cfg.get("weight_rituals", 0.15)) \
		+ float(metrics["identity_overlap"]) * float(_cfg.get("weight_identity", 0.2)) \
		- conflict * float(_cfg.get("weight_conflict", 0.3))
	metrics["score"] = _q(clampf(score, 0.0, 1.0))
	return metrics


func _evaluate_unions(tick: int) -> void:
	var cids: Array = _society.clans.keys()
	cids.sort()
	var active: Array = []
	for cid_v in cids:
		var c: Clan = _society.clans[cid_v]
		if c.is_active() and _alive_members(c.member_ids).size() > 0:
			active.append(c)
	var sustain := maxi(int(_cfg.get("union_sustain_checks", 2)), 1)
	var pair_counts := _build_pair_counts()
	for i in range(active.size()):
		for j in range(i + 1, active.size()):
			var a: Clan = active[i]
			var b: Clan = active[j]
			if a.tribe_id >= 0 and a.tribe_id == b.tribe_id:
				continue
			var m := alliance_metrics(a, b, pair_counts)
			var score := float(m["score"])
			var target := "independent"
			if score >= float(_cfg.get("integrate_threshold", 0.7)):
				target = "integrated"
			elif score >= float(_cfg.get("confederation_threshold", 0.55)):
				target = "confederation"
			elif score >= float(_cfg.get("alliance_threshold", 0.4)):
				target = "alliance"
			elif score >= float(_cfg.get("contact_threshold", 0.25)):
				target = "contact"
			var key := "union_%d_%d" % [mini(a.id, b.id), maxi(a.id, b.id)]
			var state_info: Dictionary = _alliance_states.get(key, {"state": "independent", "count": 0, "score": 0.0})
			var cur := str(state_info.get("state", "independent"))
			state_info["score"] = score
			if target != cur:
				state_info["count"] = int(state_info.get("count", 0)) + 1
				state_info["target"] = target
				if int(state_info["count"]) >= sustain:
					state_info["state"] = target
					state_info["count"] = 0
					_alliance_states[key] = state_info
					if target == "alliance" or target == "confederation" or target == "integrated":
						_society.add_intergroup_relation(IntergroupRelation.TYPE_ALLIANCE, a.id, b.id, tick, 1, {"org_score": score})
						_add_relation(OrganizationRelation.TYPE_ALLIED_WITH, "clan", a.id, "clan", b.id, tick, {"score": score})
						_event(tick, "org_alliance", "氏族「%s」与「%s」关系发展为 %s（评分 %.2f）。" % [a.name, b.name, target, score], {"org_type": "clan", "org_id": a.id, "clan_a": a.id, "clan_b": b.id, "state": target, "score": score, "metrics": m})
					if target == "confederation" or target == "integrated":
						unite_clans(a.id, b.id, tick, "Alliance", target)
				else:
					_alliance_states[key] = state_info
			else:
				state_info["count"] = 0
				_alliance_states[key] = state_info


func _blend_color(a: Clan, b: Clan) -> Color:
	var ca := Color("808080")
	var cb := Color("808080")
	if _society != null:
		var ta: Tribe = _society.tribes.get(a.tribe_id, null) if a.tribe_id >= 0 else null
		var tb: Tribe = _society.tribes.get(b.tribe_id, null) if b.tribe_id >= 0 else null
		if ta != null:
			ca = ta.color
		if tb != null:
			cb = tb.color
	return ca.lerp(cb, 0.5)


func unite_clans(a_id: int, b_id: int, tick: int, reason: String, status: String = "confederation") -> Tribe:
	var a: Clan = _society.clans.get(a_id, null)
	var b: Clan = _society.clans.get(b_id, null)
	if a == null or b == null or a.id == b.id or not a.is_active() or not b.is_active():
		return null
	if a.tribe_id >= 0 and a.tribe_id == b.tribe_id:
		return _society.tribes.get(a.tribe_id, null)
	var ta: Tribe = _society.tribes.get(a.tribe_id, null) if a.tribe_id >= 0 else null
	var tb: Tribe = _society.tribes.get(b.tribe_id, null) if b.tribe_id >= 0 else null
	if ta != null and not ta.is_active():
		ta = null
	if tb != null and not tb.is_active():
		tb = null
	# 两个氏族都已属于现有部落：合并部落并保留较大部落的名称，避免部落频繁改名
	if ta != null and tb != null:
		var host: Tribe = ta if ta.clan_ids.size() >= tb.clan_ids.size() else tb
		var other_t: Tribe = tb if host == ta else ta
		var merged := force_merge_tribes(host.id, other_t.id, tick)
		if merged == null:
			return null
		if status != "":
			merged.status = status
		_ensure_tribe_narrative(merged, a, b, tick)
		return merged
	# 一方已有部落：独立氏族直接加入现有部落，保留原部落名称
	if ta != null or tb != null:
		var host2: Tribe = ta if ta != null else tb
		var joiner: Clan = b if ta != null else a
		var stayer: Clan = a if ta != null else b
		joiner.tribe_id = host2.id
		if not host2.clan_ids.has(joiner.id):
			host2.clan_ids.append(joiner.id)
		_add_relation(OrganizationRelation.TYPE_MERGED_FROM, "tribe", host2.id, "clan", joiner.id, tick, {})
		_add_relation(OrganizationRelation.TYPE_ALLIED_WITH, "clan", a.id, "clan", b.id, tick, {})
		_ensure_tribe_narrative(host2, stayer, joiner, tick)
		_bump("org_merges")
		_event(tick, "tribe_expanded", "氏族「%s」加入部落「%s」（%s）。" % [joiner.name, host2.name, reason], {"org_type": "tribe", "org_id": host2.id, "clan_ids": host2.clan_ids.duplicate(), "clan_a": a.id, "clan_b": b.id, "tribe_id": host2.id, "reason": reason})
		return host2
	# 双方都是独立氏族时才建立新部落并取新名
	var t: Tribe = _society.create_tribe(_pick_new_tribe_name(), _blend_color(a, b), tick)
	if t == null:
		return null
	t.status = status
	t.identity_strength = 0.55
	t.common_defense_strength = 0.55
	t.ritual_cohesion = 0.5
	t.political_authority = 0.45
	t.resource_sharing = 0.4
	for c_v in [a, b]:
		var c: Clan = c_v
		c.tribe_id = t.id
		if not t.clan_ids.has(c.id):
			t.clan_ids.append(c.id)
		_add_relation(OrganizationRelation.TYPE_MERGED_FROM, "tribe", t.id, "clan", c.id, tick, {})
	_add_relation(OrganizationRelation.TYPE_ALLIED_WITH, "clan", a.id, "clan", b.id, tick, {})
	_ensure_tribe_narrative(t, a, b, tick)
	_bump("tribes_formed")
	_event(tick, "tribe_formed", "氏族「%s」与「%s」联合形成部落「%s」（%s）。" % [a.name, b.name, t.name, reason], {"org_type": "tribe", "org_id": t.id, "clan_ids": [a.id, b.id], "clan_a": a.id, "clan_b": b.id, "tribe_id": t.id, "reason": reason})
	return t


func _ensure_tribe_narrative(t: Tribe, a: Clan, b: Clan, tick: int) -> void:
	if t == null or t.ancestor_narrative != "":
		return
	var n := _create_narrative("部落「%s」由氏族「%s」与「%s」联合形成；共同祖先叙事为象征性社会认同，不改变生物亲属事实。" % [t.name, a.name, b.name], -1, [{"type": "tribe", "id": t.id}, {"type": "clan", "id": a.id}, {"type": "clan", "id": b.id}], tick)
	t.ancestor_narrative_id = int(n["id"])
	t.ancestor_narrative = str(n["text"])
	_event(tick, "ancestor_narrative_created", "部落「%s」形成共同祖先叙事（象征性，不修改 Genealogy）。" % t.name, {"org_type": "tribe", "org_id": t.id, "narrative_id": int(n["id"]), "symbolic_ancestor_id": -1})


func force_merge_tribes(a_id: int, b_id: int, tick: int) -> Tribe:
	var ta: Tribe = _society.tribes.get(a_id, null)
	var tb: Tribe = _society.tribes.get(b_id, null)
	if ta == null or tb == null or ta.id == tb.id or not ta.is_active() or not tb.is_active():
		return null
	if ta.clan_ids.size() < tb.clan_ids.size():
		var tmp := ta
		ta = tb
		tb = tmp
	for cid in tb.clan_ids.duplicate():
		var c: Clan = _society.clans.get(int(cid), null)
		if c != null:
			c.tribe_id = ta.id
		if not ta.clan_ids.has(int(cid)):
			ta.clan_ids.append(int(cid))
	_add_relation(OrganizationRelation.TYPE_MERGED_FROM, "tribe", ta.id, "tribe", tb.id, tick, {})
	tb.status = "dissolved"
	tb.dissolved_tick = tick
	tb.parent_tribe_ids.append(ta.id)
	ta.status = "integrated"
	ta.identity_strength = maxf(ta.identity_strength, 0.7)
	ta.political_authority = maxf(ta.political_authority, 0.6)
	_bump("org_merges")
	_event(tick, "org_merged", "部落「%s」并入部落「%s」。" % [tb.name, ta.name], {"org_type": "tribe", "org_id": ta.id, "source_org_type": "tribe", "source_org_id": tb.id, "clan_a": ta.id, "clan_b": tb.id, "tribe_id": ta.id})
	return ta


func force_split_tribe(tribe_id: int, clan_ids: Array, reason: String, tick: int) -> Tribe:
	var old: Tribe = _society.tribes.get(tribe_id, null)
	if old == null or not old.is_active():
		return null
	var ids: Array[int] = []
	for cid in clan_ids:
		var id := int(cid)
		if old.clan_ids.has(id) and not ids.has(id):
			ids.append(id)
	if ids.is_empty() or ids.size() >= old.clan_ids.size():
		return null
	var t: Tribe = _society.create_tribe(_pick_new_tribe_name(), old.color.darkened(0.1), tick)
	if t == null:
		return null
	t.status = "confederation"
	t.parent_tribe_ids = [old.id]
	t.identity_strength = 0.5
	for id in ids:
		old.clan_ids.erase(id)
		var c: Clan = _society.clans.get(id, null)
		if c != null:
			c.tribe_id = t.id
		t.clan_ids.append(id)
	_add_relation(OrganizationRelation.TYPE_SPLIT_FROM, "tribe", t.id, "tribe", old.id, tick, {"reason": reason})
	_bump("orgs_split")
	_event(tick, "org_split", "部落「%s」分裂出新部落「%s」（原因：%s）。" % [old.name, t.name, reason], {"org_type": "tribe", "org_id": t.id, "source_org_type": "tribe", "source_org_id": old.id, "clan_ids": ids, "reason": reason, "tribe_id": t.id})
	return t


# ============ 外来人口吸纳 ============

func absorb_agents(clan_id: int, agent_ids: Array, tick: int, reason: String = "ResidenceOrAid", source: String = WorldHistory.SOURCE_INSTITUTION) -> int:
	var c: Clan = _society.clans.get(clan_id, null)
	if c == null or not c.is_active():
		return 0
	var moved := 0
	var moved_ids: Array[int] = []
	for aid in agent_ids:
		var a := _find_agent(int(aid))
		if a == null or not a.alive:
			continue
		if a.clan_id == c.id:
			continue
		_society.set_agent_clan(a, c.id)
		var lid := _ensure_lineage_for_agent(a, tick)
		if lid >= 0 and not c.constituent_lineages.has(lid):
			c.constituent_lineages.append(lid)
		moved += 1
		moved_ids.append(a.id)
	if moved > 0:
		_bump("orgs_absorbed")
		_event(tick, "org_absorbed", "氏族「%s」吸纳 %d 名外来成员（%s）。" % [c.name, moved, reason], {"org_type": "clan", "org_id": c.id, "agent_ids": moved_ids, "reason": reason, "clan_id": c.id}, source)
	return moved


func _evaluate_absorption(tick: int) -> void:
	var radius := int(_cfg.get("absorb_radius", 10))
	var min_age := float(_cfg.get("absorb_min_age", 14.0))
	var cids: Array = _society.clans.keys()
	cids.sort()
	var absorb_iter: Array = _active_agents if _active_bound else _agents
	for agent_v in absorb_iter:
		var a: Agent = agent_v
		if not a.alive or a.age < min_age:
			continue
		if a.clan_id >= 0 and _society.clans.has(a.clan_id) and (_society.clans[a.clan_id] as Clan).is_active():
			continue
		var best: Clan = null
		var best_d := 1e9
		for cid_v in cids:
			var c: Clan = _society.clans[cid_v]
			if not c.is_active():
				continue
			var members := _alive_members(c.member_ids)
			if members.is_empty():
				continue
			var center := _centroid(members)
			var d := absf(float(a.x) - center.x) + absf(float(a.y) - center.y)
			if d <= float(radius) and d < best_d:
				best_d = d
				best = c
		if best != null:
			absorb_agents(best.id, [a.id], tick, "Residence")


# ============ 衰退与解体 ============

func _best_absorbing_clan(c: Clan) -> int:
	# 优先有 allied_with/merged_from 关系的活跃氏族，否则同部落人口最多氏族
	var ids: Array = relations.keys()
	ids.sort()
	for rid in ids:
		var r: OrganizationRelation = relations[rid]
		var other_id := -1
		if r.type == OrganizationRelation.TYPE_ALLIED_WITH and r.source_type == "clan" and r.target_type == "clan":
			if r.source_id == c.id:
				other_id = r.target_id
			elif r.target_id == c.id:
				other_id = r.source_id
		if other_id >= 0 and other_id != c.id:
			var oc: Clan = _society.clans.get(other_id, null)
			if oc != null and oc.is_active() and _alive_members(oc.member_ids).size() > 0:
				return oc.id
	if c.tribe_id >= 0 and _society.tribes.has(c.tribe_id):
		var t: Tribe = _society.tribes[c.tribe_id]
		var best_id := -1
		var best_pop := -1
		for cid in t.clan_ids:
			var oc2: Clan = _society.clans.get(int(cid), null)
			if oc2 == null or oc2.id == c.id or not oc2.is_active():
				continue
			var pop := _alive_members(oc2.member_ids).size()
			if pop > best_pop:
				best_pop = pop
				best_id = oc2.id
		if best_id >= 0:
			return best_id
	# 没有盟友/同部落时，就近并入其他活跃氏族，保证剩余成员仍有有效归属
	var fallback_id := -1
	var fallback_pop := -1
	for cid_v in _society.clans.keys():
		var oc3: Clan = _society.clans[cid_v]
		if oc3.id == c.id or not oc3.is_active():
			continue
		var pop3 := _alive_members(oc3.member_ids).size()
		if pop3 > fallback_pop:
			fallback_pop = pop3
			fallback_id = oc3.id
	return fallback_id


func _dissolve_clan(c: Clan, reason: String, tick: int, target_clan_id: int = -1) -> void:
	if c == null or not c.is_active():
		return
	var members := _alive_members(c.member_ids)
	var original_ids: Array[int] = c.member_ids.duplicate()
	c.status = "dissolved"
	c.dissolved_tick = tick
	var target: Clan = _society.clans.get(target_clan_id, null)
	var moved_ids: Array[int] = []
	for a_v in members:
		var a: Agent = a_v
		if target != null and target.is_active() and target.id != c.id:
			_society.set_agent_clan(a, target.id)
			if a.lineage_id >= 0 and not target.constituent_lineages.has(a.lineage_id):
				target.constituent_lineages.append(a.lineage_id)
			moved_ids.append(a.id)
		else:
			_society.set_agent_clans(a, [])
	# 保留历史成员名册（人口统计按存活且组织活跃计算）
	c.member_ids = original_ids
	if c.tribe_id >= 0 and _society.tribes.has(c.tribe_id):
		var t: Tribe = _society.tribes[c.tribe_id]
		t.clan_ids.erase(c.id)
	if target != null:
		_add_relation(OrganizationRelation.TYPE_DISSOLVED_INTO, "clan", c.id, "clan", target.id, tick, {"reason": reason})
	_bump("orgs_dissolved")
	_event(tick, "org_dissolved", "氏族「%s」解体（原因：%s）。" % [c.name, reason], {"org_type": "clan", "org_id": c.id, "reason": reason, "member_ids": original_ids, "moved_to_org_type": "clan" if target != null else "", "moved_to_org_id": target.id if target != null else -1, "clan_id": c.id})


func _dissolve_tribe(t: Tribe, reason: String, tick: int) -> void:
	if t == null or not t.is_active():
		return
	var original_clans: Array[int] = t.clan_ids.duplicate()
	for cid in original_clans:
		var c: Clan = _society.clans.get(int(cid), null)
		if c != null and c.tribe_id == t.id:
			c.tribe_id = -1
	t.status = "dissolved"
	t.dissolved_tick = tick
	t.clan_ids = original_clans
	_bump("orgs_dissolved")
	_event(tick, "org_dissolved", "部落「%s」解体（原因：%s）。" % [t.name, reason], {"org_type": "tribe", "org_id": t.id, "reason": reason, "clan_ids": original_clans, "tribe_id": t.id})


func _evaluate_dissolution(tick: int) -> void:
	var sustain := maxi(int(_cfg.get("dissolve_sustain_checks", 3)), 1)
	var dissolve_pop := int(_cfg.get("dissolve_population", 2))
	var cids: Array = _society.clans.keys()
	cids.sort()
	for cid_v in cids:
		var c: Clan = _society.clans[cid_v]
		if not c.is_active():
			continue
		var pop := _alive_members(c.member_ids).size()
		var key := "clan_dissolve_" + str(c.id)
		if pop == 0:
			_dissolve_clan(c, "PopulationExtinction", tick, _best_absorbing_clan(c))
			continue
		if c.status == "declining" and pop <= dissolve_pop:
			_pressure[key] = int(_pressure.get(key, 0)) + 1
			if int(_pressure[key]) >= sustain:
				_pressure.erase(key)
				_dissolve_clan(c, "DeclineAndMembershipLoss", tick, _best_absorbing_clan(c))
		else:
			_pressure.erase(key)
	var tids: Array = _society.tribes.keys()
	tids.sort()
	for tid_v in tids:
		var t: Tribe = _society.tribes[tid_v]
		if not t.is_active():
			continue
		var active_clans := 0
		for cid in t.clan_ids:
			var c2: Clan = _society.clans.get(int(cid), null)
			if c2 != null and c2.is_active() and _alive_members(c2.member_ids).size() > 0:
				active_clans += 1
		var key2 := "tribe_dissolve_" + str(t.id)
		if active_clans < int(_cfg.get("tribe_min_clans", 2)) or t.identity_strength < float(_cfg.get("decline_identity", 0.35)):
			_pressure[key2] = int(_pressure.get(key2, 0)) + 1
			if int(_pressure[key2]) >= sustain:
				_pressure.erase(key2)
				_dissolve_tribe(t, "CohesionOrPopulationLoss", tick)
		else:
			_pressure.erase(key2)


# ============ 玩家/外部强制操作 ============

func force_dissolve_clan(clan_id: int, reason: String, tick: int) -> bool:
	var c: Clan = _society.clans.get(clan_id, null)
	if c == null or not c.is_active():
		return false
	_dissolve_clan(c, reason, tick, _best_absorbing_clan(c))
	return true


func force_dissolve_tribe(tribe_id: int, reason: String, tick: int) -> bool:
	var t: Tribe = _society.tribes.get(tribe_id, null)
	if t == null or not t.is_active():
		return false
	_dissolve_tribe(t, reason, tick)
	return true


func set_ancestor_narrative(org_type: String, org_id: int, ancestor_agent_id: int, narrative: String, tick: int) -> bool:
	var refs: Array = [{"type": org_type, "id": org_id}]
	if org_type == "clan":
		var c: Clan = _society.clans.get(org_id, null)
		if c == null:
			return false
		var n := _create_narrative(narrative, ancestor_agent_id, refs, tick)
		c.founding_ancestor_id = ancestor_agent_id
		c.ancestor_narrative_id = int(n["id"])
		c.ancestor_narrative = narrative
	elif org_type == "tribe":
		var t: Tribe = _society.tribes.get(org_id, null)
		if t == null:
			return false
		var n2 := _create_narrative(narrative, ancestor_agent_id, refs, tick)
		t.founding_ancestor_id = ancestor_agent_id
		t.ancestor_narrative_id = int(n2["id"])
		t.ancestor_narrative = narrative
	else:
		return false
	_event(tick, "ancestor_narrative_created", "为%s #%d 设定共同祖先叙事：%s" % [org_type, org_id, narrative], {"org_type": org_type, "org_id": org_id, "symbolic_ancestor_id": ancestor_agent_id, "narrative": narrative})
	return true


# ============ 查询 ============

func lineage_members(lineage_id: int) -> Array:
	var l: Lineage = lineages.get(lineage_id, null)
	if l == null:
		return []
	return l.member_ids.duplicate()


func org_history(org_type: String, org_id: int) -> Array:
	var out: Array = []
	if _history == null:
		return out
	for ev_v in _history.events:
		var ev: Dictionary = ev_v
		var d: Variant = ev.get("data", {})
		if not (d is Dictionary):
			continue
		var dd: Dictionary = d
		if str(dd.get("org_type", "")) == org_type and int(dd.get("org_id", -1)) == org_id:
			out.append(ev)
		elif str(dd.get("source_org_type", "")) == org_type and int(dd.get("source_org_id", -1)) == org_id:
			out.append(ev)
		elif str(dd.get("moved_to_org_type", "")) == org_type and int(dd.get("moved_to_org_id", -1)) == org_id:
			out.append(ev)
	return out


# ============ 序列化 ============

func to_dict() -> Dictionary:
	var lin_out: Dictionary = {}
	var lids: Array = lineages.keys()
	lids.sort()
	for lid in lids:
		lin_out[str(int(lid))] = (lineages[int(lid)] as Lineage).to_dict()
	var rel_out: Dictionary = {}
	var rids: Array = relations.keys()
	rids.sort()
	for rid in rids:
		rel_out[str(int(rid))] = (relations[int(rid)] as OrganizationRelation).to_dict()
	var nar_out: Dictionary = {}
	var nids: Array = narratives.keys()
	nids.sort()
	for nid in nids:
		nar_out[str(int(nid))] = (narratives[int(nid)] as Dictionary).duplicate(true)
	return {
		"next_lineage_id": next_lineage_id,
		"lineages": lin_out,
		"next_relation_id": next_relation_id,
		"relations": rel_out,
		"next_narrative_id": next_narrative_id,
		"narratives": nar_out,
		"pressure": _pressure.duplicate(true),
		"state_counters": _state_counters.duplicate(true),
		"alliance_states": _alliance_states.duplicate(true),
	}


func from_dict(data: Dictionary) -> void:
	revision = 0
	lineages.clear()
	relations.clear()
	narratives.clear()
	_pressure.clear()
	_state_counters.clear()
	_alliance_states.clear()
	next_lineage_id = int(data.get("next_lineage_id", 1))
	var lin_in: Variant = data.get("lineages", {})
	if lin_in is Dictionary:
		for key in (lin_in as Dictionary).keys():
			var l := Lineage.from_dict((lin_in as Dictionary)[key])
			lineages[l.id] = l
			if l.id >= next_lineage_id:
				next_lineage_id = l.id + 1
	next_relation_id = int(data.get("next_relation_id", 1))
	var rel_in: Variant = data.get("relations", {})
	if rel_in is Dictionary:
		for key in (rel_in as Dictionary).keys():
			var r := OrganizationRelation.from_dict((rel_in as Dictionary)[key])
			relations[r.id] = r
			if r.id >= next_relation_id:
				next_relation_id = r.id + 1
	next_narrative_id = int(data.get("next_narrative_id", 1))
	var nar_in: Variant = data.get("narratives", {})
	if nar_in is Dictionary:
		for key in (nar_in as Dictionary).keys():
			var n: Variant = (nar_in as Dictionary)[key]
			if n is Dictionary:
				var nd: Dictionary = n
				var nid := int(nd.get("id", int(str(key))))
				var refs_out: Array = []
				var refs_in: Variant = nd.get("org_refs", [])
				if refs_in is Array:
					for ref_v in (refs_in as Array):
						if ref_v is Dictionary:
							refs_out.append({"type": str((ref_v as Dictionary).get("type", "")), "id": int((ref_v as Dictionary).get("id", -1))})
				narratives[nid] = {
					"id": nid,
					"text": str(nd.get("text", "")),
					"symbolic_ancestor_id": int(nd.get("symbolic_ancestor_id", -1)),
					"org_refs": refs_out,
					"created_tick": int(nd.get("created_tick", 0)),
				}
				if nid >= next_narrative_id:
					next_narrative_id = nid + 1
	var p_in: Variant = data.get("pressure", {})
	if p_in is Dictionary:
		for key in (p_in as Dictionary).keys():
			_pressure[str(key)] = int((p_in as Dictionary)[key])
	var sc_in: Variant = data.get("state_counters", {})
	if sc_in is Dictionary:
		for key in (sc_in as Dictionary).keys():
			var v: Variant = (sc_in as Dictionary)[key]
			if v is Dictionary:
				_state_counters[str(key)] = {"target": str((v as Dictionary).get("target", "")), "count": int((v as Dictionary).get("count", 0))}
			else:
				_state_counters[str(key)] = int(v)
	var as_in: Variant = data.get("alliance_states", {})
	if as_in is Dictionary:
		for key in (as_in as Dictionary).keys():
			var v2: Variant = (as_in as Dictionary)[key]
			if v2 is Dictionary:
				var entry := {
					"state": str((v2 as Dictionary).get("state", "independent")),
					"count": int((v2 as Dictionary).get("count", 0)),
					"score": _q(float((v2 as Dictionary).get("score", 0.0))),
				}
				if (v2 as Dictionary).has("target"):
					entry["target"] = str((v2 as Dictionary).get("target", ""))
				_alliance_states[str(key)] = entry
