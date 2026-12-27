class_name ReproductionSystem
extends RefCounted
## B2-1 生育生命周期：受孕、妊娠、分娩与新生儿基础状态。
## 不包含社会亲子、收养、照料制度与继嗣规则（留给 B2-2）。
## 设计原则：
##  - 妊娠记录独立于 Genealogy；生物学亲子边只在分娩时经 Genealogy.add_parent_edge 写入（受 DAG 校验）。
##  - 伴侣关系只是受孕候选基础；生物学亲本由实际受孕记录，不能把伴侣关系当作生育能力证明。
##  - 生育能力（gamete_capable / gestation_capable）是 Agent 独立字段，不从 sex 实时推导。
##  - 新生儿氏族/家族归属为临时默认（temporary_*），通过 _resolve_newborn_* 钩子为 B2-2 预留替换点。
##  - 新生儿（age < newborn_growth_age）不参与成年行为；照料制度未实现前启用明确的临时生存规则。

const QUANT := 10000.0

var pregnancies: Dictionary = {}  # id(int) -> Pregnancy（进行中与已结束均保留）
var next_pregnancy_id: int = 1
var next_agent_id: int = 1

var _agents: Array
var _families: Dictionary
var _genealogy: Genealogy
var _society: SocietySystem
var _history: WorldHistory
var _stats: Dictionary
var _house_system: HouseSystem
var _rng_birth: RandomNumberGenerator
var _cfg: Dictionary
var _kinship_cfg: Dictionary
var _agent_cfg: Dictionary
var _organizations: OrganizationSystem = null
var _active_agents: Array = []
var _active_bound: bool = false
var _agent_lookup: Dictionary = {}


func bind_agent_lookup(lookup: Dictionary) -> void:
	_agent_lookup = lookup


func bind_active_agents(active: Array) -> void:
	_active_agents = active
	_active_bound = true


func _iter_agents() -> Array:
	return _active_agents if _active_bound else _agents


func setup(agents: Array, families: Dictionary, genealogy: Genealogy, society: SocietySystem, history: WorldHistory, stats: Dictionary, house_system: HouseSystem, rng_birth: RandomNumberGenerator, cfg: Dictionary, kinship_cfg: Dictionary, agent_cfg: Dictionary, initial_next_agent_id: int = 1) -> void:
	_agents = agents
	_families = families
	_genealogy = genealogy
	_society = society
	_history = history
	_stats = stats
	_house_system = house_system
	_rng_birth = rng_birth
	_cfg = cfg
	_kinship_cfg = kinship_cfg
	_agent_cfg = agent_cfg
	next_agent_id = maxi(initial_next_agent_id, 1)


## 刷新生育配置（切换演化模式时调用）。
func set_config(cfg: Dictionary) -> void:
	_cfg = cfg


func bind_organization(org_system: OrganizationSystem) -> void:
	_organizations = org_system


func _q(value: float) -> float:
	return round(value * QUANT) / QUANT


func _find_agent(agent_id: int) -> Agent:
	if not _agent_lookup.is_empty():
		return _agent_lookup.get(agent_id, null)
	for agent_v in _iter_agents():
		var a: Agent = agent_v
		if a.id == agent_id:
			return a
	if _active_bound:
		for agent_v in _agents:
			var a2: Agent = agent_v
			if a2.id == agent_id:
				return a2
	return null


func _alive_count() -> int:
	if _active_bound:
		return _active_agents.size()
	var count := 0
	for agent_v in _agents:
		if (agent_v as Agent).alive:
			count += 1
	return count


func growth_age() -> float:
	return float(_cfg.get("newborn_growth_age", 0.0))


func _capable(cfg_key: String, sex: String) -> bool:
	var sexes: Variant = _cfg.get(cfg_key, [])
	return sexes is Array and (sexes as Array).has(sex)


func _has_active_pregnancy(agent_id: int) -> bool:
	return active_pregnancy_of(agent_id) != null


## 返回某居民进行中的妊娠（无则 null）；按妊娠 id 升序扫描，结果确定。
func active_pregnancy_of(agent_id: int) -> Pregnancy:
	var ids: Array = pregnancies.keys()
	ids.sort()
	for id_v in ids:
		var p: Pregnancy = pregnancies[int(id_v)]
		if p.is_active() and p.gestational_agent_id == agent_id:
			return p
	return null


func active_count() -> int:
	var count := 0
	for key in pregnancies.keys():
		if (pregnancies[key] as Pregnancy).is_active():
			count += 1
	return count


func pregnancy_count() -> int:
	return pregnancies.size()


# ============ 受孕 ============

## 当前受孕概率：人口低于软上限时为基础概率；软上限与硬上限之间线性下降；达到硬上限为 0。
func effective_conception_probability() -> float:
	var alive := _alive_count()
	var hard := maxi(int(_cfg.get("population_hard_cap", 40)), 1)
	var soft := maxi(int(_cfg.get("population_soft_cap", 28)), 0)
	if alive >= hard:
		return 0.0
	var pressure := 1.0
	if alive > soft:
		pressure = clampf(float(hard - alive) / float(maxi(hard - soft, 1)), 0.0, 1.0)
	return float(_cfg.get("conception_probability", 0.25)) * pressure


## 受孕检查：每 conception_interval_ticks 执行一次，按 Agent id 顺序；随机数只来自命名流 birth。
## 人口压力：超过软上限后受孕概率线性下降，达到硬上限后不再新增妊娠。
func update_conceptions(tick: int) -> void:
	var interval := maxi(int(_cfg.get("conception_interval_ticks", 20)), 1)
	if tick % interval != 0:
		return
	var probability := effective_conception_probability()
	if probability <= 0.0:
		return
	var min_age := float(_cfg.get("reproductive_min_age", 16.0))
	var max_age := float(_cfg.get("reproductive_max_age", 45.0))
	var cooldown := int(_cfg.get("reproductive_cooldown_ticks", 120))
	var min_health := float(_cfg.get("conception_min_health", 0.0))
	var max_hunger := float(_cfg.get("conception_max_hunger", 100.0))
	for agent_v in _iter_agents():
		var a: Agent = agent_v
		if not a.alive or not a.gestation_capable:
			continue
		if a.pregnancy_due_tick >= 0 or _has_active_pregnancy(a.id):
			continue
		if a.age < min_age or a.age > max_age:
			continue
		if tick - a.last_birth_tick < cooldown:
			continue
		if a.health < min_health or a.hunger > max_hunger:
			continue
		var co_parent := _choose_co_parent(a, min_age, max_age)
		if co_parent == null:
			continue
		if _rng_birth.randf() >= probability:
			continue
		_conceive(a, co_parent, tick)


## 共同亲本：必须是有效伴侣，同时自身具备配子能力且在生育年龄内（伴侣身份本身不是能力证明）。
func _choose_co_parent(gest: Agent, min_age: float, max_age: float) -> Agent:
	for pid in _genealogy.active_partnerships(gest.id):
		var p := _find_agent(int(pid))
		if p == null or p.id == gest.id or not p.alive:
			continue
		if not p.gamete_capable:
			continue
		if p.age < min_age or p.age > max_age:
			continue
		return p
	# 群婚集团：成员资格与生育关系分开保存；这里从集团内符合条件的异性成员中确定生父。
	var grp := _genealogy.marriage_group_of(gest.id)
	if not grp.is_empty():
		var mids: Array = (grp.get("member_ids", []) as Array).duplicate()
		mids.sort()
		for mid_v in mids:
			var p2 := _find_agent(int(mid_v))
			if p2 == null or p2.id == gest.id or not p2.alive:
				continue
			if p2.sex == gest.sex:
				continue
			if not p2.gamete_capable:
				continue
			if p2.age < min_age or p2.age > max_age:
				continue
			return p2
	return null


func _conceive(gest: Agent, co_parent: Agent, tick: int) -> void:
	var p := Pregnancy.new()
	p.id = next_pregnancy_id
	next_pregnancy_id += 1
	p.gestational_agent_id = gest.id
	p.biological_parent_ids = [gest.id, co_parent.id]
	p.conception_tick = tick
	p.due_tick = tick + maxi(int(_cfg.get("gestation_duration_ticks", 60)), 1)
	pregnancies[p.id] = p
	gest.pregnancy_due_tick = p.due_tick
	_stats["conceptions"] = _q(float(_stats.get("conceptions", 0.0)) + 1.0)
	if _history != null:
		_history.add_event(
			tick, "conception",
			"%s 与 %s 孕育了新的生命（预产 tick %d）。" % [gest.display_name(), co_parent.display_name(), p.due_tick],
			gest.x, gest.y, [gest.id, co_parent.id], gest.family_id, -1,
			{
				"pregnancy_id": p.id,
				"gestational_agent_id": gest.id,
				"biological_parent_ids": p.biological_parent_ids.duplicate(),
				"due_tick": p.due_tick,
			},
			WorldHistory.SOURCE_AGENT
		)


# ============ 妊娠推进、终止与分娩 ============

func update_pregnancies(tick: int) -> void:
	var ids: Array = pregnancies.keys()
	ids.sort()
	var hard := maxi(int(_cfg.get("population_hard_cap", 40)), 1)
	for id_v in ids:
		var p: Pregnancy = pregnancies[int(id_v)]
		if not p.is_active():
			continue
		var gest := _find_agent(p.gestational_agent_id)
		if gest == null or not gest.alive:
			_end_pregnancy(p, tick, "gestational_parent_death", gest)
			continue
		if tick < p.due_tick:
			continue
		if _alive_count() >= hard:
			_end_pregnancy(p, tick, "population_hard_cap", gest)
			continue
		_deliver(p, gest, tick)


func _end_pregnancy(p: Pregnancy, tick: int, reason: String, gest: Agent) -> void:
	p.status = Pregnancy.STATUS_ENDED
	p.end_tick = tick
	p.end_reason = reason
	if gest != null:
		if gest.pregnancy_due_tick == p.due_tick:
			gest.pregnancy_due_tick = -1
		if gest.alive:
			gest.last_birth_tick = tick
	_stats["pregnancy_losses"] = _q(float(_stats.get("pregnancy_losses", 0.0)) + 1.0)
	if _history != null:
		var x := gest.x if gest != null else -1
		var y := gest.y if gest != null else -1
		var ids: Array = [p.gestational_agent_id]
		for pid in p.biological_parent_ids:
			ids.append(int(pid))
		_history.add_event(
			tick, "pregnancy_ended",
			"%s 的妊娠结束（原因：%s）。" % [gest.display_name() if gest != null else "一位居民", reason],
			x, y, ids, -1, -1,
			{"pregnancy_id": p.id, "status": Pregnancy.STATUS_ENDED, "reason": reason},
			WorldHistory.SOURCE_NATURAL
		)
		_history.add_event(
			tick, "pregnancy_loss",
			"%s 的妊娠终止（原因：%s）。" % [gest.display_name() if gest != null else "一位居民", reason],
			x, y, ids, -1, -1,
			{"pregnancy_id": p.id, "reason": reason},
			WorldHistory.SOURCE_NATURAL
		)


func _deliver(p: Pregnancy, gest: Agent, tick: int) -> void:
	var max_health := float(_agent_cfg.get("max_health", 100.0))
	var sex_ratio_female := float(_kinship_cfg.get("sex_ratio_female", 0.5))
	var child := Agent.new()
	child.id = next_agent_id
	next_agent_id += 1
	child.x = gest.x
	child.y = gest.y
	child.anchor_x = gest.x
	child.anchor_y = gest.y
	child.birth_tick = tick
	child.age = 0.0
	child.sex = "female" if _rng_birth.randf() < sex_ratio_female else "male"
	child.gamete_capable = _capable("gamete_capable_sexes", child.sex)
	child.gestation_capable = _capable("gestation_capable_sexes", child.sex)
	child.health = max_health
	child.hunger = float(_cfg.get("newborn_start_hunger", 20.0))
	child.alive = true
	child.state = Agent.STATE_DEPENDENT
	child.pregnancy_due_tick = -1
	child.last_birth_tick = -100000
	# 家族归属仍为临时母系默认；氏族归属按所属氏族的继嗣规则计算
	child.family_id = _resolve_newborn_family(gest, child)
	child.clan_id = -1
	child.clan_ids = []
	var co_parent: Agent = null
	for pid_v in p.biological_parent_ids:
		if int(pid_v) != gest.id:
			co_parent = _find_agent(int(pid_v))
			break
	var resolved_clans: Array = resolve_descent_clans(gest, co_parent)
	_resolve_child_name(child, gest, co_parent, resolved_clans)
	_agents.append(child)
	_genealogy.register_node(child.id, true)
	var fam: Family = _families.get(child.family_id, null)
	if fam != null and not fam.member_ids.has(child.id):
		fam.member_ids.append(child.id)
	if _society != null and not resolved_clans.is_empty():
		_society.set_agent_clans(child, resolved_clans)
	# B3 世系群归属：按继嗣规则从生物父母世系计算（不改变亲子边事实）
	if _organizations != null:
		_organizations.on_birth(child, gest, co_parent, tick)
	# 初始家户/住所：优先随妊娠者现有房屋（容量允许）；不瞬移、不改变房屋产权
	var placed := false
	if gest.house_id >= 0 and _house_system != null:
		var house: House = _house_system.house_by_id(gest.house_id)
		if house != null and _house_system.add_resident(house, child):
			placed = true
	if not placed:
		child.anchor_x = gest.x
		child.anchor_y = gest.y
	# 生物学亲子边：经 Genealogy 现有接口写入，受 DAG 校验
	for pid_v in p.biological_parent_ids:
		_genealogy.add_parent_edge(int(pid_v), child.id, true, tick)
	p.status = Pregnancy.STATUS_DELIVERED
	p.end_tick = tick
	p.end_reason = "delivered"
	gest.pregnancy_due_tick = -1
	gest.last_birth_tick = tick
	_stats["births"] = _q(float(_stats.get("births", 0.0)) + 1.0)
	if _history != null:
		var co_text := ""
		if co_parent != null:
			co_text = "与%s" % co_parent.display_name()
		var rule_name := _governing_descent_rule(gest, co_parent)
		var clan_text := "无氏族"
		if not resolved_clans.is_empty():
			var parts: Array[String] = []
			for cid in resolved_clans:
				var clan: Clan = _society.clans.get(cid, null) if _society != null else null
				parts.append(clan.name if clan != null else "未知氏族")
			clan_text = "、".join(parts)
		_history.add_event(
			tick, "birth",
			"%s%s 的孩子 %s 出生（继嗣规则：%s，氏族：%s）。" % [gest.display_name(), co_text, child.display_name(), rule_name, clan_text],
			child.x, child.y, [child.id, gest.id], child.family_id, -1,
			{
				"pregnancy_id": p.id,
				"child_id": child.id,
				"gestational_agent_id": gest.id,
				"biological_parent_ids": p.biological_parent_ids.duplicate(),
				"descent_rule": rule_name,
				"clan_id": child.clan_id,
				"clan_ids": resolved_clans.duplicate(),
				"lineage_id": child.lineage_id,
				"lineage_ids": child.lineage_ids.duplicate(),
				"temporary_family": true,
			},
			WorldHistory.SOURCE_AGENT
		)
		_history.add_event(
			tick, "pregnancy_ended",
			"%s 的妊娠以分娩结束，孩子 %s 出生。" % [gest.display_name(), child.display_name()],
			child.x, child.y, [child.id, gest.id], child.family_id, -1,
			{"pregnancy_id": p.id, "status": Pregnancy.STATUS_DELIVERED, "reason": "delivered", "child_id": child.id},
			WorldHistory.SOURCE_AGENT
		)


## 新生儿姓名：按当前继嗣规则确定随父姓或随母姓。
## 父系→父姓；母系→母姓；双可→随实际归属氏族的一方；双系→按孩子 id 确定性轮换父/母姓。
func _resolve_child_name(child: Agent, gest: Agent, co_parent: Agent, resolved_clans: Array) -> void:
	var father: Agent = co_parent
	var mother: Agent = gest
	if gest != null and gest.sex == "male" and co_parent != null and co_parent.sex != "male":
		father = gest
		mother = co_parent
	elif co_parent != null and co_parent.sex == "male":
		father = co_parent
		mother = gest
	elif gest != null and gest.sex == "female":
		father = co_parent
		mother = gest
	elif co_parent != null and co_parent.sex == "female":
		father = gest
		mother = co_parent
	var father_surname := father.surname if father != null else ""
	var mother_surname := mother.surname if mother != null else ""
	if father_surname == "" and father != null:
		father_surname = father.display_name().substr(0, 1)
	if mother_surname == "" and mother != null:
		mother_surname = mother.display_name().substr(0, 1)
	var rule := _governing_descent_rule(gest, co_parent)
	var surname := ""
	match rule:
		KinshipInstitution.DESCENT_PATRILINEAL:
			surname = father_surname if father_surname != "" else mother_surname
		KinshipInstitution.DESCENT_MATRILINEAL:
			surname = mother_surname if mother_surname != "" else father_surname
		KinshipInstitution.DESCENT_AMBILINEAL:
			var primary_clan := int(resolved_clans[0]) if not resolved_clans.is_empty() else -1
			if primary_clan >= 0 and father != null and father.clan_id == primary_clan and father_surname != "":
				surname = father_surname
			elif mother_surname != "":
				surname = mother_surname
			else:
				surname = father_surname
		_:
			if child.id % 2 == 0:
				surname = father_surname if father_surname != "" else mother_surname
			else:
				surname = mother_surname if mother_surname != "" else father_surname
	if surname == "":
		surname = Agent.pick_surname(child.id)
	child.surname = surname
	child.name = Agent.generate_name(child.id, child.sex, surname)


## 新生儿家族归属（临时默认规则；B2-2 按亲属制度/继嗣规则替换）。
func _resolve_newborn_family(gest: Agent, _child: Agent) -> int:
	var rule := str(_kinship_cfg.get("family_assignment_rule", "temporary_maternal_default"))
	# 当前仅实现 temporary_maternal_default：随妊娠者家族；其他规则留待 B2-2。
	if rule == "temporary_maternal_default":
		return gest.family_id
	return gest.family_id


## 继嗣规则来源：以妊娠者所属氏族的制度为准；妊娠者无氏族时取共同亲本氏族；再无则默认制度。
func _governing_descent_rule(gest: Agent, co_parent: Agent) -> String:
	if _society == null:
		return KinshipInstitution.DESCENT_BILATERAL
	if gest != null and gest.clan_id >= 0 and _society.clans.has(gest.clan_id):
		var gc: Clan = _society.clans[gest.clan_id]
		if gc.descent_rule != "":
			return gc.descent_rule
		var inst := _society.institution_for_clan(gest.clan_id)
		if inst != null:
			return inst.descent_rule
	if co_parent != null and co_parent.clan_id >= 0 and _society.clans.has(co_parent.clan_id):
		var cc: Clan = _society.clans[co_parent.clan_id]
		if cc.descent_rule != "":
			return cc.descent_rule
		var inst2 := _society.institution_for_clan(co_parent.clan_id)
		if inst2 != null:
			return inst2.descent_rule
	var inst3 := _society.institution_for_clan(-1)
	return inst3.descent_rule if inst3 != null else KinshipInstitution.DESCENT_BILATERAL


## 按继嗣规则计算新生儿氏族成员资格（返回列表，第一个为主归属）。
## 双系 bilateral：同时属于父母双方氏族；父系 patrilineal：随共同亲本氏族；
## 母系 matrilineal：随妊娠者氏族；双可 ambilineal：随存活人口较少的父母氏族（平衡，平局随妊娠者）。
func resolve_descent_clans(gest: Agent, co_parent: Agent) -> Array:
	if _society == null:
		return [gest.clan_id] if gest != null and gest.clan_id >= 0 else []
	var g := gest.clan_id if gest != null and gest.clan_id >= 0 and _society.clans.has(gest.clan_id) else -1
	var c := co_parent.clan_id if co_parent != null and co_parent.clan_id >= 0 and _society.clans.has(co_parent.clan_id) else -1
	var rule := _governing_descent_rule(gest, co_parent)
	match rule:
		KinshipInstitution.DESCENT_PATRILINEAL:
			if c >= 0:
				return [c]
			if g >= 0:
				return [g]
		KinshipInstitution.DESCENT_MATRILINEAL:
			if g >= 0:
				return [g]
			if c >= 0:
				return [c]
		KinshipInstitution.DESCENT_BILATERAL:
			var out: Array[int] = []
			if g >= 0:
				out.append(g)
			if c >= 0 and not out.has(c):
				out.append(c)
			return out
		KinshipInstitution.DESCENT_AMBILINEAL:
			if g >= 0 and c >= 0 and g != c:
				var pg := _society.clan_population(g, _agents)
				var pc := _society.clan_population(c, _agents)
				return [c] if pc < pg else [g]
			if g >= 0:
				return [g]
			if c >= 0:
				return [c]
		_:
			if g >= 0:
				return [g]
			if c >= 0:
				return [c]
	return []


# ============ 序列化 ============

func to_dict() -> Dictionary:
	var out: Dictionary = {}
	var ids: Array = pregnancies.keys()
	ids.sort()
	for id_v in ids:
		out[str(int(id_v))] = (pregnancies[int(id_v)] as Pregnancy).to_dict()
	return {
		"next_pregnancy_id": next_pregnancy_id,
		"next_agent_id": next_agent_id,
		"pregnancies": out,
	}


func from_dict(data: Dictionary) -> void:
	pregnancies.clear()
	var raw: Variant = data.get("pregnancies", {})
	if raw is Dictionary:
		var keys: Array = (raw as Dictionary).keys()
		keys.sort()
		for key in keys:
			var p := Pregnancy.from_dict((raw as Dictionary)[key])
			pregnancies[p.id] = p
	var max_id := 0
	for key in pregnancies.keys():
		if int(key) > max_id:
			max_id = int(key)
	next_pregnancy_id = maxi(int(data.get("next_pregnancy_id", 1)), max_id + 1)
	next_agent_id = maxi(int(data.get("next_agent_id", 1)), 1)
