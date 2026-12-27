class_name SocietySystem
extends RefCounted
## 社会组织与亲属制度：氏族、部落、图腾、聚落、群体间关系与亲属制度库。
## 与 Family（具名群体/产权主体）、House（住所/家户）、Genealogy（亲属事实）分离。
## 氏族成员资格由 Agent.clan_id 与 Clan.member_ids 同步维护；部落/聚落/图腾关联均为独立关系。

var default_institution_id: String = "default"
var institutions: Dictionary = {}       # id(String) -> KinshipInstitution
var tribes: Dictionary = {}             # id(int) -> Tribe
var clans: Dictionary = {}              # id(int) -> Clan
var totems: Dictionary = {}             # id(int) -> Totem
var settlements: Dictionary = {}        # id(int) -> Settlement
var intergroup_relations: Dictionary = {}  # id(int) -> IntergroupRelation
var next_clan_id: int = 1
var next_tribe_id: int = 1
var next_totem_id: int = 1
var next_settlement_id: int = 1
var next_relation_id: int = 1

var _initial_tribes_cfg: Array = []
var _initial_clans_cfg: Array = []
var _initial_totems_cfg: Array = []
var _agent_lookup: Dictionary = {}


func bind_agent_lookup(lookup: Dictionary) -> void:
	_agent_lookup = lookup


## 加载制度库与初始组织配置（不创建世界成员；由 initialize_world 完成）。
func setup(institutions_cfg: Dictionary, society_cfg: Dictionary, totems_cfg: Array) -> void:
	institutions.clear()
	for key in institutions_cfg.keys():
		var def: Variant = institutions_cfg[key]
		if def is Dictionary:
			institutions[str(key)] = KinshipInstitution.from_dict(str(key), def)
	default_institution_id = str(society_cfg.get("default_institution_id", "default"))
	if not institutions.has(default_institution_id) and not institutions.is_empty():
		var ids: Array = institutions.keys()
		ids.sort()
		default_institution_id = str(ids[0])
	var tribes_raw: Variant = society_cfg.get("initial_tribes", [])
	_initial_tribes_cfg = (tribes_raw as Array).duplicate(true) if tribes_raw is Array else []
	var clans_raw: Variant = society_cfg.get("initial_clans", [])
	_initial_clans_cfg = (clans_raw as Array).duplicate(true) if clans_raw is Array else []
	_initial_totems_cfg = totems_cfg.duplicate(true) if totems_cfg is Array else []


## 按配置创建初始图腾、部落与氏族，并把现有居民按家族映射归入氏族（幂等：已有氏族时不重复创建）。
func initialize_world(families: Dictionary, agents: Array) -> void:
	if not clans.is_empty():
		return
	if _initial_clans_cfg.is_empty():
		return
	for def_v in _initial_totems_cfg:
		if not (def_v is Dictionary):
			continue
		var def: Dictionary = def_v
		var t := Totem.from_dict(def)
		if t.id <= 0:
			t.id = next_totem_id
		t.created_tick = 0
		totems[t.id] = t
		if t.id >= next_totem_id:
			next_totem_id = t.id + 1
	for def_v in _initial_tribes_cfg:
		if not (def_v is Dictionary):
			continue
		var def: Dictionary = def_v
		var tribe := Tribe.new()
		tribe.id = int(def.get("id", next_tribe_id))
		tribe.name = str(def.get("name", "部落 %d" % tribe.id))
		tribe.color = Color(str(def.get("color", "#808080")))
		tribe.created_tick = 0
		tribes[tribe.id] = tribe
		if tribe.id >= next_tribe_id:
			next_tribe_id = tribe.id + 1
	var family_to_clan: Dictionary = {}
	for def_v in _initial_clans_cfg:
		if not (def_v is Dictionary):
			continue
		var def: Dictionary = def_v
		var clan := Clan.new()
		clan.id = int(def.get("id", next_clan_id))
		clan.name = str(def.get("name", "氏族 %d" % clan.id))
		clan.tribe_id = int(def.get("tribe_id", -1))
		clan.institution_id = str(def.get("institution_id", default_institution_id))
		clan.totem_id = int(def.get("totem_id", -1))
		clan.created_tick = 0
		var inst: KinshipInstitution = institutions.get(clan.institution_id, null)
		if inst != null:
			clan.descent_rule = inst.descent_rule
		clans[clan.id] = clan
		if clan.id >= next_clan_id:
			next_clan_id = clan.id + 1
		var tribe: Tribe = tribes.get(clan.tribe_id, null)
		if tribe != null and not tribe.clan_ids.has(clan.id):
			tribe.clan_ids.append(clan.id)
		family_to_clan[int(def.get("family_id", -1))] = clan.id
	for agent_v in agents:
		var a: Agent = agent_v
		if a.clan_id >= 0 and clans.has(a.clan_id):
			if a.clan_ids.is_empty():
				a.clan_ids = [a.clan_id]
			continue
		var cid := int(family_to_clan.get(a.family_id, -1))
		if cid >= 0:
			_assign_agent_to_clan(a, cid)


func _agent_by_id(agents: Array, agent_id: int) -> Agent:
	for agent_v in agents:
		var a: Agent = agent_v
		if a.id == agent_id:
			return a
	return null


func _assign_agent_to_clan(agent: Agent, clan_id: int) -> void:
	_assign_agent_to_clans(agent, [clan_id] if clan_id >= 0 else [])


## 设置居民的全部氏族成员资格（clan_id 为主归属，取列表第一个）。
func _assign_agent_to_clans(agent: Agent, clan_ids_in: Array) -> void:
	var old_ids := agent_clan_ids(agent)
	for old_id in old_ids:
		if clans.has(old_id):
			(clans[old_id] as Clan).member_ids.erase(agent.id)
	var normalized: Array[int] = []
	for cid_v in clan_ids_in:
		var cid := int(cid_v)
		if cid >= 0 and clans.has(cid) and not normalized.has(cid):
			normalized.append(cid)
	normalized.sort()
	# 主归属保持传入顺序的第一个（双系：随妊娠者优先）
	if normalized.size() > 1 and clan_ids_in.size() > 0:
		var preferred := int(clan_ids_in[0])
		if normalized.has(preferred):
			normalized.erase(preferred)
			normalized.push_front(preferred)
	agent.clan_ids = normalized
	agent.clan_id = normalized[0] if not normalized.is_empty() else -1
	for cid in normalized:
		var clan: Clan = clans[cid]
		if not clan.member_ids.has(agent.id):
			clan.member_ids.append(agent.id)
			clan.member_ids.sort()


## 居民的全部氏族成员资格；兼容直接写 clan_id 的旧数据/测试。
func agent_clan_ids(agent: Agent) -> Array[int]:
	if agent == null:
		return []
	if not agent.clan_ids.is_empty():
		return agent.clan_ids.duplicate()
	if agent.clan_id >= 0:
		return [agent.clan_id]
	return []


## 修改居民所属氏族（-1 表示无氏族）；同步维护新旧氏族成员名单。
func set_agent_clan(agent: Agent, clan_id: int) -> bool:
	if clan_id >= 0 and not clans.has(clan_id):
		return false
	_assign_agent_to_clans(agent, [clan_id] if clan_id >= 0 else [])
	return true


## 设置居民多个氏族成员资格（双系继嗣）；任一氏族不存在返回 false。
func set_agent_clans(agent: Agent, clan_ids_in: Array) -> bool:
	for cid_v in clan_ids_in:
		var cid := int(cid_v)
		if cid >= 0 and not clans.has(cid):
			return false
	_assign_agent_to_clans(agent, clan_ids_in)
	return true


# ============ 制度查询 ============

func institution_for_clan(clan_id: int) -> KinshipInstitution:
	var inst_id := default_institution_id
	var clan: Clan = clans.get(clan_id, null)
	if clan != null and str(clan.institution_id) != "":
		inst_id = clan.institution_id
	if institutions.has(inst_id):
		return institutions[inst_id]
	return institutions.get(default_institution_id, null)


func institution_for_agent(agent: Agent) -> KinshipInstitution:
	return institution_for_clan(agent.clan_id)


func max_partnerships_for_agent(agent: Agent) -> int:
	var inst := institution_for_agent(agent)
	if inst != null:
		return maxi(inst.max_active_partnerships, 1)
	return 1


func set_clan_institution(clan_id: int, institution_id: String) -> bool:
	if not clans.has(clan_id) or not institutions.has(institution_id):
		return false
	var clan: Clan = clans[clan_id]
	clan.institution_id = institution_id
	var inst: KinshipInstitution = institutions[institution_id]
	clan.descent_rule = inst.descent_rule
	return true


# ============ 组织创建与关联 ============

func create_clan(clan_name: String, tribe_id: int, institution_id: String, totem_id: int, tick: int) -> Clan:
	if clan_name == "":
		return null
	if not institutions.has(institution_id):
		return null
	if tribe_id >= 0 and not tribes.has(tribe_id):
		return null
	if totem_id >= 0 and not totems.has(totem_id):
		return null
	var clan := Clan.new()
	clan.id = next_clan_id
	next_clan_id += 1
	clan.name = clan_name
	clan.tribe_id = tribe_id
	clan.institution_id = institution_id
	clan.totem_id = totem_id
	clan.created_tick = tick
	clan.status = "emerging"
	var inst: KinshipInstitution = institutions[institution_id]
	clan.descent_rule = inst.descent_rule
	clans[clan.id] = clan
	if tribe_id >= 0:
		var tribe: Tribe = tribes[tribe_id]
		if not tribe.clan_ids.has(clan.id):
			tribe.clan_ids.append(clan.id)
			tribe.clan_ids.sort()
	return clan


func create_tribe(tribe_name: String, color: Color, tick: int) -> Tribe:
	if tribe_name == "":
		return null
	var tribe := Tribe.new()
	tribe.id = next_tribe_id
	next_tribe_id += 1
	tribe.name = tribe_name
	tribe.color = color
	tribe.created_tick = tick
	tribes[tribe.id] = tribe
	return tribe


func create_totem(totem_name: String, category: String, meaning: String, taboos: Array, tick: int) -> Totem:
	if totem_name == "":
		return null
	var t := Totem.new()
	t.id = next_totem_id
	next_totem_id += 1
	t.name = totem_name
	t.category = category
	t.symbolic_meaning = meaning
	for item in taboos:
		t.taboos.append(str(item))
	t.created_tick = tick
	totems[t.id] = t
	return t


func assign_totem(clan_id: int, totem_id: int) -> bool:
	if not clans.has(clan_id):
		return false
	if totem_id >= 0 and not totems.has(totem_id):
		return false
	(clans[clan_id] as Clan).totem_id = totem_id
	return true


func create_settlement(settlement_name: String, x: int, y: int, tick: int) -> Settlement:
	if settlement_name == "":
		return null
	var s := Settlement.new()
	s.id = next_settlement_id
	next_settlement_id += 1
	s.name = settlement_name
	s.x = x
	s.y = y
	s.created_tick = tick
	settlements[s.id] = s
	return s


func assign_house_to_settlement(house_id: int, settlement_id: int) -> bool:
	if not settlements.has(settlement_id):
		return false
	for key in settlements.keys():
		(settlements[key] as Settlement).house_ids.erase(house_id)
	var s: Settlement = settlements[settlement_id]
	if not s.house_ids.has(house_id):
		s.house_ids.append(house_id)
		s.house_ids.sort()
	return true


func add_intergroup_relation(rel_type: String, clan_a: int, clan_b: int, tick: int, count: int = 1, data: Dictionary = {}) -> IntergroupRelation:
	if not IntergroupRelation.ALL_TYPES.has(rel_type):
		return null
	if not clans.has(clan_a) or not clans.has(clan_b) or clan_a == clan_b:
		return null
	var r := IntergroupRelation.new()
	r.id = next_relation_id
	next_relation_id += 1
	r.type = rel_type
	r.clan_a = mini(clan_a, clan_b)
	r.clan_b = maxi(clan_a, clan_b)
	r.since_tick = tick
	r.count = maxi(count, 1)
	r.data = data.duplicate(true)
	intergroup_relations[r.id] = r
	return r


# ============ 查询 ============

func clan_population(clan_id: int, agents: Array) -> int:
	var count := 0
	var clan: Clan = clans.get(clan_id, null)
	if clan == null or not clan.is_active():
		return 0
	var use_lookup := not _agent_lookup.is_empty()
	for aid in clan.member_ids:
		var a: Agent = null
		if use_lookup:
			a = _agent_lookup.get(int(aid), null)
		if a == null and not use_lookup:
			a = _agent_by_id(agents, int(aid))
		if a != null and a.alive:
			count += 1
	return count


func tribe_of_clan(clan_id: int) -> Tribe:
	var clan: Clan = clans.get(clan_id, null)
	if clan == null or clan.tribe_id < 0:
		return null
	return tribes.get(clan.tribe_id, null)


func clans_of_tribe(tribe_id: int) -> Array:
	var out: Array = []
	var ids: Array = clans.keys()
	ids.sort()
	for cid in ids:
		var c: Clan = clans[cid]
		if c.tribe_id == tribe_id:
			out.append(c)
	return out


func clans_of_totem(totem_id: int) -> Array:
	var out: Array = []
	var ids: Array = clans.keys()
	ids.sort()
	for cid in ids:
		var c: Clan = clans[cid]
		if c.totem_id == totem_id:
			out.append(c)
	return out


func tribe_member_ids(tribe_id: int) -> Array[int]:
	var out: Array[int] = []
	for clan_v in clans_of_tribe(tribe_id):
		for aid in (clan_v as Clan).member_ids:
			out.append(int(aid))
	out.sort()
	return out


func _house_resident_ids(house_system: HouseSystem, house_id: int) -> Array:
	if house_system == null:
		return []
	var h: House = house_system.house_by_id(house_id)
	if h == null:
		return []
	return h.resident_ids


## 某聚落包含的氏族（由聚落内房屋的实际居住者所属氏族派生）。
func clans_in_settlement(settlement_id: int, agents: Array, house_system: HouseSystem) -> Array[int]:
	var seen: Dictionary = {}
	var out: Array[int] = []
	var s: Settlement = settlements.get(settlement_id, null)
	if s == null:
		return out
	for hid in s.house_ids:
		for rid in _house_resident_ids(house_system, int(hid)):
			var a := _agent_by_id(agents, int(rid))
			if a != null and a.alive:
				for cid in agent_clan_ids(a):
					seen[cid] = true
	for k in seen.keys():
		out.append(int(k))
	out.sort()
	return out


## 某氏族成员居住分布在哪些聚落（派生查询）
func settlements_of_clan(clan_id: int, agents: Array, house_system: HouseSystem) -> Array:
	var out: Array = []
	var ids: Array = settlements.keys()
	ids.sort()
	for sid in ids:
		var s: Settlement = settlements[sid]
		if clans_in_settlement(int(sid), agents, house_system).has(clan_id):
			out.append(s)
	return out


func relations_of_clan(clan_id: int) -> Array:
	var out: Array = []
	var ids: Array = intergroup_relations.keys()
	ids.sort()
	for rid in ids:
		var r: IntergroupRelation = intergroup_relations[rid]
		if r.clan_a == clan_id or r.clan_b == clan_id:
			out.append(r)
	return out


func relations_between(clan_a: int, clan_b: int, rel_type: String = "") -> Array:
	var lo := mini(clan_a, clan_b)
	var hi := maxi(clan_a, clan_b)
	var out: Array = []
	var ids: Array = intergroup_relations.keys()
	ids.sort()
	for rid in ids:
		var r: IntergroupRelation = intergroup_relations[rid]
		if r.clan_a == lo and r.clan_b == hi and (rel_type == "" or r.type == rel_type):
			out.append(r)
	return out


## 跨氏族婚姻联系（由真实发生的伴侣边派生）：返回 {clan_id: {other_clan_id: 段数}}（双向）。
func cross_clan_marriage_links(genealogy: Genealogy, agents: Array) -> Dictionary:
	var links: Dictionary = {}
	for edge_v in genealogy.edges:
		var e: Dictionary = edge_v
		if str(e["type"]) != Genealogy.TYPE_PARTNERSHIP:
			continue
		var a := _agent_by_id(agents, int(e["a"]))
		var b := _agent_by_id(agents, int(e["b"]))
		if a == null or b == null:
			continue
		var ca := a.clan_id
		var cb := b.clan_id
		if ca < 0 or cb < 0 or ca == cb:
			continue
		if not links.has(ca):
			links[ca] = {}
		if not links.has(cb):
			links[cb] = {}
		links[ca][cb] = int((links[ca] as Dictionary).get(cb, 0)) + 1
		links[cb][ca] = int((links[cb] as Dictionary).get(ca, 0)) + 1
	return links


# ============ 序列化 ============

func to_dict() -> Dictionary:
	var inst_out: Dictionary = {}
	for key in institutions.keys():
		inst_out[str(key)] = (institutions[key] as KinshipInstitution).to_dict()
	var tribes_out: Dictionary = {}
	for key in tribes.keys():
		tribes_out[str(int(key))] = (tribes[key] as Tribe).to_dict()
	var clans_out: Dictionary = {}
	for key in clans.keys():
		clans_out[str(int(key))] = (clans[key] as Clan).to_dict()
	var totems_out: Dictionary = {}
	for key in totems.keys():
		totems_out[str(int(key))] = (totems[key] as Totem).to_dict()
	var settle_out: Dictionary = {}
	for key in settlements.keys():
		settle_out[str(int(key))] = (settlements[key] as Settlement).to_dict()
	var rel_out: Dictionary = {}
	for key in intergroup_relations.keys():
		rel_out[str(int(key))] = (intergroup_relations[key] as IntergroupRelation).to_dict()
	return {
		"default_institution_id": default_institution_id,
		"institutions": inst_out,
		"tribes": tribes_out,
		"clans": clans_out,
		"totems": totems_out,
		"settlements": settle_out,
		"intergroup_relations": rel_out,
		"next_clan_id": next_clan_id,
		"next_tribe_id": next_tribe_id,
		"next_totem_id": next_totem_id,
		"next_settlement_id": next_settlement_id,
		"next_relation_id": next_relation_id,
	}


func load_from_dict(data: Dictionary) -> void:
	institutions.clear()
	tribes.clear()
	clans.clear()
	totems.clear()
	settlements.clear()
	intergroup_relations.clear()
	default_institution_id = str(data.get("default_institution_id", "default"))
	var inst_in: Variant = data.get("institutions", {})
	if inst_in is Dictionary:
		for key in (inst_in as Dictionary).keys():
			var def: Variant = (inst_in as Dictionary)[key]
			if def is Dictionary:
				institutions[str(key)] = KinshipInstitution.from_dict(str(key), def)
	var tribes_in: Variant = data.get("tribes", {})
	if tribes_in is Dictionary:
		for key in (tribes_in as Dictionary).keys():
			var t := Tribe.from_dict((tribes_in as Dictionary)[key])
			tribes[t.id] = t
	var clans_in: Variant = data.get("clans", {})
	if clans_in is Dictionary:
		for key in (clans_in as Dictionary).keys():
			var c := Clan.from_dict((clans_in as Dictionary)[key])
			clans[c.id] = c
	var totems_in: Variant = data.get("totems", {})
	if totems_in is Dictionary:
		for key in (totems_in as Dictionary).keys():
			var t := Totem.from_dict((totems_in as Dictionary)[key])
			totems[t.id] = t
	var settle_in: Variant = data.get("settlements", {})
	if settle_in is Dictionary:
		for key in (settle_in as Dictionary).keys():
			var s := Settlement.from_dict((settle_in as Dictionary)[key])
			settlements[s.id] = s
	var rel_in: Variant = data.get("intergroup_relations", {})
	if rel_in is Dictionary:
		for key in (rel_in as Dictionary).keys():
			var r := IntergroupRelation.from_dict((rel_in as Dictionary)[key])
			intergroup_relations[r.id] = r
	next_clan_id = maxi(int(data.get("next_clan_id", 1)), _max_key(clans) + 1)
	next_tribe_id = maxi(int(data.get("next_tribe_id", 1)), _max_key(tribes) + 1)
	next_totem_id = maxi(int(data.get("next_totem_id", 1)), _max_key(totems) + 1)
	next_settlement_id = maxi(int(data.get("next_settlement_id", 1)), _max_key(settlements) + 1)
	next_relation_id = maxi(int(data.get("next_relation_id", 1)), _max_key(intergroup_relations) + 1)


func _max_key(d: Dictionary) -> int:
	var m := 0
	for k in d.keys():
		if int(k) > m:
			m = int(k)
	return m
