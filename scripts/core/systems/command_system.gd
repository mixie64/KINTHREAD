class_name CommandSystem
extends RefCounted
## 玩家干预统一入口：所有上帝视角操作都经由 WorldSimulator.execute_command → 本系统执行。
## 每条干预都会写入世界历史，来源标记为 player_intervention，与自然/居民自主事件区分。
## 本阶段实现代表性指令（个体/制度/群体各若干），完整控制台 UI 留待后续。

const SOURCE_PLAYER := WorldHistory.SOURCE_PLAYER

var _agents: Array
var _families: Dictionary
var _genealogy: Genealogy
var _society: SocietySystem
var _history: WorldHistory
var _house_system: HouseSystem
var _stats: Dictionary
var _organizations: OrganizationSystem = null
var _residence: ResidenceSystem = null
var _relationships: RelationshipSystem = null
## 弱引用模拟器，避免 WorldSimulator ↔ CommandSystem 循环强引用导致无法释放
var _sim_ref: WeakRef = null


func bind_organization(org_system: OrganizationSystem) -> void:
	_organizations = org_system


func bind_residence(residence_system: ResidenceSystem) -> void:
	_residence = residence_system


func bind_relationships(relationships: RelationshipSystem) -> void:
	_relationships = relationships


func bind_simulator(simulator: WorldSimulator) -> void:
	_sim_ref = weakref(simulator)


func _sim() -> WorldSimulator:
	if _sim_ref == null:
		return null
	return _sim_ref.get_ref() as WorldSimulator


func setup(agents: Array, families: Dictionary, genealogy: Genealogy, society: SocietySystem, history: WorldHistory, house_system: HouseSystem, stats: Dictionary) -> void:
	_agents = agents
	_families = families
	_genealogy = genealogy
	_society = society
	_history = history
	_house_system = house_system
	_stats = stats


func _agent_by_id(agent_id: int) -> Agent:
	for agent_v in _agents:
		var a: Agent = agent_v
		if a.id == agent_id:
			return a
	return null


func _fail(message: String) -> Dictionary:
	return {"ok": false, "error": message}


func _ok(result: Variant = null) -> Dictionary:
	return {"ok": true, "result": result}


func _log(tick: int, type: String, text: String, x: int, y: int, agent_ids: Array, data: Dictionary) -> void:
	if _history == null:
		return
	var payload: Dictionary = data.duplicate(true)
	payload["command"] = true
	_history.add_event(tick, type, text, x, y, agent_ids, -1, -1, payload, SOURCE_PLAYER)


## 执行指令。cmd 至少包含 action 字段；返回 {ok, result?/error?}。
func execute(cmd: Dictionary, tick: int) -> Dictionary:
	if not (cmd is Dictionary):
		return _fail("指令必须是对象")
	var action := str(cmd.get("action", ""))
	match action:
		"set_agent_clan":
			return _cmd_set_agent_clan(cmd, tick)
		"create_clan":
			return _cmd_create_clan(cmd, tick)
		"set_clan_institution":
			return _cmd_set_clan_institution(cmd, tick)
		"assign_totem":
			return _cmd_assign_totem(cmd, tick)
		"form_partnership":
			return _cmd_form_partnership(cmd, tick)
		"marry_all_opposite":
			return _cmd_marry_all_opposite(cmd, tick)
		"arrange_marriage_residence":
			return _cmd_arrange_marriage_residence(cmd, tick)
		"move_agent_to_house":
			return _cmd_move_agent_to_house(cmd, tick)
		"end_partnership":
			return _cmd_end_partnership(cmd, tick)
		"create_settlement":
			return _cmd_create_settlement(cmd, tick)
		"assign_house_to_settlement":
			return _cmd_assign_house_to_settlement(cmd, tick)
		"add_intergroup_relation":
			return _cmd_add_intergroup_relation(cmd, tick)
		"form_alliance":
			return _cmd_form_alliance(cmd, tick)
		"split_organization":
			return _cmd_split_organization(cmd, tick)
		"unite_organizations":
			return _cmd_unite_organizations(cmd, tick)
		"absorb_into_organization":
			return _cmd_absorb_into_organization(cmd, tick)
		"dissolve_organization":
			return _cmd_dissolve_organization(cmd, tick)
		"set_organization_rule":
			return _cmd_set_organization_rule(cmd, tick)
		"set_ancestor_narrative":
			return _cmd_set_ancestor_narrative(cmd, tick)
		"create_agent":
			return _cmd_create_agent(cmd, tick)
		"arrange_meeting":
			return _cmd_arrange_meeting(cmd, tick)
		"adopt":
			return _cmd_adopt(cmd, tick)
		"set_marriage_forms":
			return _cmd_set_marriage_forms(cmd, tick)
		"adjust_resources":
			return _cmd_adjust_resources(cmd, tick)
		"migrate_organization":
			return _cmd_migrate_organization(cmd, tick)
		_:
			return _fail("未知指令：%s" % action)


func _cmd_set_agent_clan(cmd: Dictionary, tick: int) -> Dictionary:
	var agent := _agent_by_id(int(cmd.get("agent_id", -1)))
	if agent == null or not agent.alive:
		return _fail("居民不存在或已死亡")
	var clan_id := int(cmd.get("clan_id", -1))
	if clan_id >= 0 and not _society.clans.has(clan_id):
		return _fail("氏族不存在：%d" % clan_id)
	var old_clan := agent.clan_id
	if not _society.set_agent_clan(agent, clan_id):
		return _fail("无法修改氏族归属")
	_log(tick, "agent_clan_changed", "（神谕）%s 的氏族归属由 %d 改为 %d。" % [agent.display_name(), old_clan, clan_id], agent.x, agent.y, [agent.id], {"agent_id": agent.id, "old_clan_id": old_clan, "clan_id": clan_id})
	return _ok({"agent_id": agent.id, "clan_id": clan_id})


func _cmd_create_clan(cmd: Dictionary, tick: int) -> Dictionary:
	var clan_name := str(cmd.get("name", ""))
	var tribe_id := int(cmd.get("tribe_id", -1))
	var institution_id := str(cmd.get("institution_id", _society.default_institution_id))
	var totem_id := int(cmd.get("totem_id", -1))
	var clan := _society.create_clan(clan_name, tribe_id, institution_id, totem_id, tick)
	if clan == null:
		return _fail("创建氏族失败：请检查名称、部落、制度或图腾是否存在")
	_log(tick, "clan_created", "（神谕）氏族「%s」建立。" % clan.name, -1, -1, [], {"clan_id": clan.id, "tribe_id": tribe_id, "institution_id": institution_id, "totem_id": totem_id})
	return _ok({"clan_id": clan.id})


func _cmd_set_clan_institution(cmd: Dictionary, tick: int) -> Dictionary:
	var clan_id := int(cmd.get("clan_id", -1))
	var institution_id := str(cmd.get("institution_id", ""))
	if not _society.clans.has(clan_id):
		return _fail("氏族不存在：%d" % clan_id)
	if not _society.institutions.has(institution_id):
		return _fail("亲属制度不存在：%s" % institution_id)
	var clan_obj: Clan = _society.clans[clan_id]
	var old_id := clan_obj.institution_id
	var old_rules := _clan_rule_snapshot(clan_obj)
	if not _society.set_clan_institution(clan_id, institution_id):
		return _fail("修改氏族制度失败")
	var inst: KinshipInstitution = _society.institutions[institution_id]
	var new_rules := _clan_rule_snapshot(clan_obj)
	_log(tick, "clan_institution_changed", "（神谕）氏族「%s」的亲属制度由 %s 改为「%s」。" % [clan_obj.name, old_id, inst.name], -1, -1, [], {"clan_id": clan_id, "old_institution_id": old_id, "institution_id": institution_id, "old_rules": old_rules, "new_rules": new_rules})
	return _ok({"clan_id": clan_id, "institution_id": institution_id})


## 记录氏族当前生效的制度快照（用于制度变化历史，不参与任何规则计算）。
func _clan_rule_snapshot(clan: Clan) -> Dictionary:
	var inst: KinshipInstitution = _society.institution_for_clan(clan.id) if _society != null else null
	var eff_marriage := clan.marriage_rule_override
	if eff_marriage == "" and inst != null:
		eff_marriage = inst.marriage_rule
	var eff_descent := clan.descent_rule
	if eff_descent == "" and inst != null:
		eff_descent = inst.descent_rule
	return {
		"institution_id": clan.institution_id,
		"partnership_system": inst.partnership_system if inst != null else "",
		"max_active_partnerships": inst.max_active_partnerships if inst != null else 1,
		"descent_rule": eff_descent,
		"residence_rule": inst.residence_rule if inst != null else "",
		"marriage_rule": eff_marriage,
		"social_parent_rule": inst.social_parent_rule if inst != null else "",
		"care_rule": inst.care_rule if inst != null else "",
		"inheritance_rule": inst.inheritance_rule if inst != null else "",
	}


func _cmd_assign_totem(cmd: Dictionary, tick: int) -> Dictionary:
	var clan_id := int(cmd.get("clan_id", -1))
	var totem_id := int(cmd.get("totem_id", -1))
	if not _society.clans.has(clan_id):
		return _fail("氏族不存在：%d" % clan_id)
	if totem_id >= 0 and not _society.totems.has(totem_id):
		return _fail("图腾不存在：%d" % totem_id)
	if not _society.assign_totem(clan_id, totem_id):
		return _fail("设置图腾失败")
	var clan: Clan = _society.clans[clan_id]
	var totem_name := "无"
	if totem_id >= 0:
		totem_name = (_society.totems[totem_id] as Totem).name
	_log(tick, "clan_totem_changed", "（神谕）氏族「%s」的图腾设为 %s。" % [clan.name, totem_name], -1, -1, [], {"clan_id": clan_id, "totem_id": totem_id})
	return _ok({"clan_id": clan_id, "totem_id": totem_id})


func _cmd_form_partnership(cmd: Dictionary, tick: int) -> Dictionary:
	var a := _agent_by_id(int(cmd.get("a", -1)))
	var b := _agent_by_id(int(cmd.get("b", -1)))
	if a == null or b == null:
		return _fail("居民不存在")
	if not a.alive or not b.alive:
		return _fail("居民已死亡")
	if a.id == b.id:
		return _fail("不能与自己建立伴侣关系")
	if _genealogy.active_partnerships(a.id).has(b.id):
		return _fail("双方已经是活跃伴侣")
	var edge_id := _genealogy.add_partnership_edge(a.id, b.id, tick)
	if edge_id <= 0:
		return _fail("建立伴侣关系失败：%s" % _genealogy.last_error)
	_stats["partnerships_formed"] = round((float(_stats.get("partnerships_formed", 0.0)) + 1.0) * 10000.0) / 10000.0
	var lo := mini(a.id, b.id)
	var hi := maxi(a.id, b.id)
	# 与自然形成一致：记录婚姻发生时的氏族/部落归属快照（lo 对应 a，hi 对应 b）
	var lo_agent := a if a.id == lo else b
	var hi_agent := b if a.id == lo else a
	var tribe_lo := -1
	var tribe_hi := -1
	if _society != null:
		var c_lo: Clan = _society.clans.get(lo_agent.clan_id, null) if lo_agent.clan_id >= 0 else null
		if c_lo != null and c_lo.is_active() and c_lo.tribe_id >= 0:
			tribe_lo = c_lo.tribe_id
		var c_hi: Clan = _society.clans.get(hi_agent.clan_id, null) if hi_agent.clan_id >= 0 else null
		if c_hi != null and c_hi.is_active() and c_hi.tribe_id >= 0:
			tribe_hi = c_hi.tribe_id
	_log(tick, "partnership_formed", "（神谕）%s 与 %s 被结为伴侣。" % [a.display_name(), b.display_name()], a.x, a.y, [lo, hi], {"a": lo, "b": hi, "forced": true, "clan_a": lo_agent.clan_id, "clan_b": hi_agent.clan_id, "tribe_a": tribe_lo, "tribe_b": tribe_hi})
	var residence_result: Dictionary = {}
	if _residence != null:
		residence_result = _residence.arrange_after_marriage(lo, hi, tick, WorldHistory.SOURCE_PLAYER)
	return _ok({"edge_id": edge_id, "a": lo, "b": hi, "residence": residence_result})


## 上帝之手：让指定居民与世界中所有符合条件的异性（存活、成年）结为伴侣。
func _cmd_marry_all_opposite(cmd: Dictionary, tick: int) -> Dictionary:
	var target := _agent_by_id(int(cmd.get("agent_id", -1)))
	if target == null:
		return _fail("居民不存在")
	if not target.alive:
		return _fail("居民已死亡")
	var existing: Array = _genealogy.active_partnerships(target.id)
	var partner_ids: Array = []
	for agent_v in _agents:
		var a: Agent = agent_v
		if a == null or not a.alive or a.id == target.id:
			continue
		if a.sex == target.sex:
			continue
		if a.age < 16.0:
			continue
		if existing.has(a.id):
			continue
		var edge_id := _genealogy.add_partnership_edge(target.id, a.id, tick)
		if edge_id <= 0:
			continue
		partner_ids.append(a.id)
		_stats["partnerships_formed"] = round((float(_stats.get("partnerships_formed", 0.0)) + 1.0) * 10000.0) / 10000.0
	if partner_ids.is_empty():
		return _fail("没有可结为伴侣的异性")
	var ids: Array = [target.id]
	ids.append_array(partner_ids)
	_log(tick, "partnership_formed", "（神谕）%s 与世界中的 %d 位异性结为伴侣。" % [target.display_name(), partner_ids.size()], target.x, target.y, ids, {"agent_id": target.id, "partner_ids": partner_ids.duplicate(), "forced": true, "bulk": true})
	return _ok({"agent_id": target.id, "added": partner_ids.size(), "partner_ids": partner_ids})


func _cmd_arrange_marriage_residence(cmd: Dictionary, tick: int) -> Dictionary:
	if _residence == null:
		return _fail("居住系统未就绪")
	var a_id := int(cmd.get("a", -1))
	var b_id := int(cmd.get("b", -1))
	var mode := str(cmd.get("mode", ""))
	if mode != "cohabit_a" and mode != "cohabit_b" and mode != "new_house" and mode != "dual":
		return _fail("未知居住安排：%s" % mode)
	var result: Dictionary = _residence.arrange_pair(a_id, b_id, tick, mode, WorldHistory.SOURCE_PLAYER)
	if not bool(result.get("ok", false)):
		return _fail(str(result.get("error", "安排婚后居住失败")))
	return _ok({"a": a_id, "b": b_id, "mode": mode, "arrangement": str(result.get("arrangement", "")), "event_id": int(result.get("event_id", -1)), "moved_agent_ids": result.get("moved_agent_ids", [])})


func _cmd_move_agent_to_house(cmd: Dictionary, tick: int) -> Dictionary:
	if _residence == null:
		return _fail("居住系统未就绪")
	var agent_id := int(cmd.get("agent_id", -1))
	var house_id := int(cmd.get("house_id", -1))
	var result: Dictionary = _residence.move_agent_to_house(agent_id, house_id, tick, WorldHistory.SOURCE_PLAYER)
	if not bool(result.get("ok", false)):
		return _fail(str(result.get("error", "迁居失败")))
	return _ok({"agent_id": agent_id, "house_id": house_id, "event_id": int(result.get("event_id", -1)), "moved_agent_ids": result.get("moved_agent_ids", [])})


func _cmd_end_partnership(cmd: Dictionary, tick: int) -> Dictionary:
	var a := _agent_by_id(int(cmd.get("a", -1)))
	var b := _agent_by_id(int(cmd.get("b", -1)))
	if a == null or b == null:
		return _fail("居民不存在")
	var reason := str(cmd.get("reason", "player_command"))
	for edge_v in _genealogy.partnership_edges(a.id):
		var e: Dictionary = edge_v
		if int(e["until_tick"]) >= 0:
			continue
		var other := int(e["b"]) if int(e["a"]) == a.id else int(e["a"])
		if other != b.id:
			continue
		if not _genealogy.end_partnership_edge(int(e["id"]), tick, reason):
			return _fail("结束伴侣关系失败")
		_stats["partnerships_ended"] = round((float(_stats.get("partnerships_ended", 0.0)) + 1.0) * 10000.0) / 10000.0
		var lo := mini(a.id, b.id)
		var hi := maxi(a.id, b.id)
		_log(tick, "partnership_ended", "（神谕）%s 与 %s 的伴侣关系被结束（%s）。" % [a.display_name(), b.display_name(), reason], a.x, a.y, [lo, hi], {"a": lo, "b": hi, "reason": reason})
		return _ok({"a": lo, "b": hi, "reason": reason})
	return _fail("双方没有活跃的伴侣关系")


func _cmd_create_settlement(cmd: Dictionary, tick: int) -> Dictionary:
	var s := _society.create_settlement(str(cmd.get("name", "")), int(cmd.get("x", 0)), int(cmd.get("y", 0)), tick)
	if s == null:
		return _fail("创建聚落失败：名称不能为空")
	_log(tick, "settlement_created", "（神谕）聚落「%s」建立于 (%d, %d)。" % [s.name, s.x, s.y], s.x, s.y, [], {"settlement_id": s.id})
	return _ok({"settlement_id": s.id})


func _cmd_assign_house_to_settlement(cmd: Dictionary, tick: int) -> Dictionary:
	var house_id := int(cmd.get("house_id", -1))
	var settlement_id := int(cmd.get("settlement_id", -1))
	if _house_system == null or _house_system.house_by_id(house_id) == null:
		return _fail("房屋不存在：%d" % house_id)
	if not _society.settlements.has(settlement_id):
		return _fail("聚落不存在：%d" % settlement_id)
	if not _society.assign_house_to_settlement(house_id, settlement_id):
		return _fail("分配房屋到聚落失败")
	_log(tick, "house_assigned_to_settlement", "（神谕）房屋 #%d 被划入聚落 #%d。" % [house_id, settlement_id], -1, -1, [], {"house_id": house_id, "settlement_id": settlement_id})
	return _ok({"house_id": house_id, "settlement_id": settlement_id})


func _cmd_form_alliance(cmd: Dictionary, tick: int) -> Dictionary:
	var a := int(cmd.get("clan_a", -1))
	var b := int(cmd.get("clan_b", -1))
	if not _society.clans.has(a) or not _society.clans.has(b) or a == b:
		return _fail("建立联盟失败：请检查两个氏族")
	var rel := _society.add_intergroup_relation(IntergroupRelation.TYPE_ALLIANCE, a, b, tick, 1, {"forced": true})
	if rel == null:
		return _fail("建立联盟失败")
	if _organizations != null:
		_organizations.record_alliance(a, b, tick)
	_log(tick, "org_alliance", "（神谕）氏族 #%d 与氏族 #%d 结为联盟。" % [rel.clan_a, rel.clan_b], -1, -1, [], {"org_type": "clan", "org_id": rel.clan_a, "clan_a": rel.clan_a, "clan_b": rel.clan_b, "state": "alliance"})
	return _ok({"clan_a": rel.clan_a, "clan_b": rel.clan_b})


func _cmd_split_organization(cmd: Dictionary, tick: int) -> Dictionary:
	if _organizations == null:
		return _fail("组织系统未就绪")
	var org_type := str(cmd.get("org_type", "clan"))
	var org_id := int(cmd.get("org_id", -1))
	var reason := str(cmd.get("reason", "player_command"))
	if org_type == "clan":
		var member_ids: Array = cmd.get("member_ids", [])
		if member_ids.is_empty():
			# 未指定分支时，由系统自动选出约一半在世成员组成新氏族（保留年长者在原氏族）
			var clan: Clan = _society.clans.get(org_id, null)
			if clan == null:
				return _fail("氏族不存在：%d" % org_id)
			var alive: Array = []
			for mid_v in clan.member_ids:
				var a := _agent_by_id(int(mid_v))
				if a != null and a.alive:
					alive.append(a)
			if alive.size() < 2:
				return _fail("氏族在世成员不足，无法分裂")
			alive.sort_custom(func(x: Agent, y: Agent) -> bool:
				if x.age != y.age:
					return x.age < y.age
				return x.id < y.id
			)
			var half := maxi(1, alive.size() / 2)
			for i in range(alive.size() - half, alive.size()):
				member_ids.append((alive[i] as Agent).id)
		var nc := _organizations.split_clan(org_id, member_ids, reason, tick)
		if nc == null:
			return _fail("分裂氏族失败：检查氏族与成员列表")
		_log(tick, "org_split", "（神谕）氏族 #%d 分裂出新氏族 #%d。" % [org_id, nc.id], -1, -1, [], {"org_type": "clan", "org_id": nc.id, "source_org_type": "clan", "source_org_id": org_id, "reason": reason})
		return _ok({"org_type": "clan", "org_id": nc.id})
	elif org_type == "lineage":
		var nl := _organizations.split_lineage(org_id, cmd.get("member_ids", []), reason, tick)
		if nl == null:
			return _fail("分裂世系群失败：检查世系与成员列表")
		_log(tick, "org_split", "（神谕）世系群 #%d 分裂出新世系群 #%d。" % [org_id, nl.id], -1, -1, [], {"org_type": "lineage", "org_id": nl.id, "source_org_type": "lineage", "source_org_id": org_id, "reason": reason})
		return _ok({"org_type": "lineage", "org_id": nl.id})
	elif org_type == "tribe":
		var clan_ids: Array = cmd.get("clan_ids", [])
		if clan_ids.is_empty():
			var tribe: Tribe = _society.tribes.get(org_id, null)
			if tribe == null:
				return _fail("部落不存在：%d" % org_id)
			if tribe.clan_ids.size() < 2:
				return _fail("部落中的氏族不足，无法分裂")
			var sorted_ids: Array = tribe.clan_ids.duplicate()
			sorted_ids.sort()
			clan_ids.append(int(sorted_ids[sorted_ids.size() - 1]))
		var nt := _organizations.force_split_tribe(org_id, clan_ids, reason, tick)
		if nt == null:
			return _fail("分裂部落失败：检查部落与氏族列表")
		_log(tick, "org_split", "（神谕）部落 #%d 分裂出新部落 #%d。" % [org_id, nt.id], -1, -1, [], {"org_type": "tribe", "org_id": nt.id, "source_org_type": "tribe", "source_org_id": org_id, "reason": reason})
		return _ok({"org_type": "tribe", "org_id": nt.id})
	return _fail("未知组织类型：%s" % org_type)


func _cmd_unite_organizations(cmd: Dictionary, tick: int) -> Dictionary:
	if _organizations == null:
		return _fail("组织系统未就绪")
	var org_type := str(cmd.get("org_type", "clan"))
	var a := int(cmd.get("a", -1))
	var b := int(cmd.get("b", -1))
	var reason := str(cmd.get("reason", "player_command"))
	if org_type == "tribe":
		var merged := _organizations.force_merge_tribes(a, b, tick)
		if merged == null:
			return _fail("合并部落失败：请检查两个部落")
		_log(tick, "org_merged", "（神谕）部落 #%d 与部落 #%d 合并为部落 #%d。" % [a, b, merged.id], -1, -1, [], {"org_type": "tribe", "org_id": merged.id, "source_org_type": "tribe", "source_org_id": b, "reason": reason})
		return _ok({"org_type": "tribe", "org_id": merged.id})
	var t := _organizations.unite_clans(a, b, tick, reason, "confederation")
	if t == null:
		return _fail("联合氏族失败：请检查两个氏族")
	_log(tick, "tribe_formed", "（神谕）氏族 #%d 与氏族 #%d 联合形成部落 #%d。" % [a, b, t.id], -1, -1, [], {"org_type": "tribe", "org_id": t.id, "clan_a": a, "clan_b": b, "clan_ids": [a, b], "tribe_id": t.id, "reason": reason})
	return _ok({"org_type": "tribe", "org_id": t.id})


func _cmd_absorb_into_organization(cmd: Dictionary, tick: int) -> Dictionary:
	if _organizations == null:
		return _fail("组织系统未就绪")
	var clan_id := int(cmd.get("clan_id", -1))
	var agent_ids: Array = cmd.get("agent_ids", [])
	var reason := str(cmd.get("reason", "player_command"))
	var moved := _organizations.absorb_agents(clan_id, agent_ids, tick, reason, WorldHistory.SOURCE_PLAYER)
	if moved <= 0:
		return _fail("吸纳失败：请检查氏族与居民列表")
	_log(tick, "org_absorbed", "（神谕）氏族 #%d 吸纳了 %d 名外来成员。" % [clan_id, moved], -1, -1, [], {"org_type": "clan", "org_id": clan_id, "agent_ids": agent_ids, "reason": reason, "clan_id": clan_id})
	return _ok({"clan_id": clan_id, "moved": moved})


func _cmd_dissolve_organization(cmd: Dictionary, tick: int) -> Dictionary:
	if _organizations == null:
		return _fail("组织系统未就绪")
	var org_type := str(cmd.get("org_type", "clan"))
	var org_id := int(cmd.get("org_id", -1))
	var reason := str(cmd.get("reason", "player_command"))
	if org_type == "clan":
		if not _organizations.force_dissolve_clan(org_id, reason, tick):
			return _fail("氏族不存在或已解体")
	elif org_type == "tribe":
		if not _organizations.force_dissolve_tribe(org_id, reason, tick):
			return _fail("部落不存在或已解体")
	else:
		return _fail("未知组织类型：%s" % org_type)
	_log(tick, "org_dissolved", "（神谕）%s #%d 被解体（%s）。" % [org_type, org_id, reason], -1, -1, [], {"org_type": org_type, "org_id": org_id, "reason": reason})
	return _ok({"org_type": org_type, "org_id": org_id})


func _cmd_set_organization_rule(cmd: Dictionary, tick: int) -> Dictionary:
	if _organizations == null:
		return _fail("组织系统未就绪")
	var org_type := str(cmd.get("org_type", "clan"))
	if org_type != "clan":
		return _fail("当前仅支持调整氏族规则")
	var clan_id := int(cmd.get("org_id", -1))
	var clan: Clan = _society.clans.get(clan_id, null)
	if clan == null:
		return _fail("氏族不存在：%d" % clan_id)
	var rule := str(cmd.get("rule", ""))
	var value := str(cmd.get("value", ""))
	var old_value := ""
	if rule == "descent_rule":
		if not KinshipInstitution.VALID_DESCENT.has(value):
			return _fail("无效的继嗣规则：%s" % value)
		old_value = clan.descent_rule
		clan.descent_rule = value
	elif rule == "marriage_rule":
		if not KinshipInstitution.VALID_MARRIAGE.has(value):
			return _fail("无效的婚姻规则：%s" % value)
		if clan.marriage_rule_override != "":
			old_value = clan.marriage_rule_override
		else:
			var inst: KinshipInstitution = _society.institution_for_clan(clan.id)
			old_value = inst.marriage_rule if inst != null else ""
		clan.marriage_rule_override = value
	else:
		return _fail("未知规则：%s" % rule)
	_log(tick, "org_rule_changed", "（神谕）氏族「%s」的 %s 改为 %s。" % [clan.name, rule, value], -1, -1, [], {"org_type": "clan", "org_id": clan.id, "rule": rule, "old_value": old_value, "value": value, "clan_id": clan.id})
	return _ok({"clan_id": clan.id, "rule": rule, "value": value})


func _cmd_set_ancestor_narrative(cmd: Dictionary, tick: int) -> Dictionary:
	if _organizations == null:
		return _fail("组织系统未就绪")
	var org_type := str(cmd.get("org_type", "clan"))
	var org_id := int(cmd.get("org_id", -1))
	var ancestor := int(cmd.get("ancestor_agent_id", -1))
	var narrative := str(cmd.get("narrative", ""))
	if narrative == "":
		return _fail("共同祖先叙事不能为空")
	if not _organizations.set_ancestor_narrative(org_type, org_id, ancestor, narrative, tick):
		return _fail("设置共同祖先叙事失败：检查组织类型与 ID")
	_log(tick, "ancestor_narrative_created", "（神谕）为%s #%d 指定共同祖先叙事：%s" % [org_type, org_id, narrative], -1, -1, [], {"org_type": org_type, "org_id": org_id, "symbolic_ancestor_id": ancestor, "narrative": narrative})
	return _ok({"org_type": org_type, "org_id": org_id, "narrative": narrative})


func _cmd_add_intergroup_relation(cmd: Dictionary, tick: int) -> Dictionary:
	var rel_type := str(cmd.get("type", ""))
	var clan_a := int(cmd.get("clan_a", -1))
	var clan_b := int(cmd.get("clan_b", -1))
	var count := int(cmd.get("count", 1))
	var rel := _society.add_intergroup_relation(rel_type, clan_a, clan_b, tick, count)
	if rel == null:
		return _fail("建立群体关系失败：请检查类型与氏族")
	var data_in: Variant = cmd.get("data", {})
	var payload: Dictionary = {"relation_id": rel.id, "type": rel_type, "clan_a": rel.clan_a, "clan_b": rel.clan_b, "count": rel.count}
	if data_in is Dictionary:
		payload["detail"] = (data_in as Dictionary).duplicate(true)
	_log(tick, "intergroup_relation_added", "（神谕）氏族 #%d 与氏族 #%d 建立了 %s 关系。" % [rel.clan_a, rel.clan_b, rel_type], -1, -1, [], payload)
	return _ok({"relation_id": rel.id})


func _cmd_create_agent(cmd: Dictionary, tick: int) -> Dictionary:
	var sim := _sim()
	if sim == null:
		return _fail("模拟尚未就绪")
	var result: Dictionary = sim.god_create_agent(
		str(cmd.get("name", "")),
		str(cmd.get("sex", "female")),
		float(cmd.get("age", 20.0)),
		int(cmd.get("clan_id", -1))
	)
	if not bool(result.get("ok", false)):
		return _fail(str(result.get("error", "创造人物失败")))
	var agent: Agent = result.get("agent", null)
	if agent == null:
		return _fail("创造人物失败")
	var clan_text := "无氏族"
	if agent.clan_id >= 0 and _society != null and _society.clans.has(agent.clan_id):
		clan_text = (_society.clans[agent.clan_id] as Clan).name
	_log(tick, "god_created_agent", "（神谕）%s 被创造出来（%s，%d 岁，%s）。" % [agent.display_name(), "女" if agent.sex == "female" else "男", int(round(agent.age)), clan_text], agent.x, agent.y, [agent.id], {"agent_id": agent.id, "sex": agent.sex, "age": agent.age, "clan_id": agent.clan_id})
	return _ok({"agent_id": agent.id})


func _cmd_arrange_meeting(cmd: Dictionary, tick: int) -> Dictionary:
	var a := _agent_by_id(int(cmd.get("a", -1)))
	var b := _agent_by_id(int(cmd.get("b", -1)))
	if a == null or b == null:
		return _fail("居民不存在")
	if not a.alive or not b.alive:
		return _fail("居民已死亡")
	if a.id == b.id:
		return _fail("需要选择两位不同的居民")
	if _relationships == null:
		return _fail("关系系统未就绪")
	var gain := clampf(float(cmd.get("gain", 6.0)), 0.5, 20.0)
	var before := _relationships.familiarity(a.id, b.id)
	_relationships.record_social_interaction(a.id, b.id, gain, tick)
	var after := _relationships.familiarity(a.id, b.id)
	var lo := mini(a.id, b.id)
	var hi := maxi(a.id, b.id)
	_log(tick, "god_arranged_meeting", "（神谕）%s 与 %s 被安排相遇。" % [a.display_name(), b.display_name()], a.x, a.y, [lo, hi], {"a": lo, "b": hi, "gain": gain, "familiarity_before": before, "familiarity": after})
	return _ok({"a": lo, "b": hi, "familiarity": after, "gain": after - before})


func _cmd_adopt(cmd: Dictionary, tick: int) -> Dictionary:
	var parent := _agent_by_id(int(cmd.get("parent_id", -1)))
	var child := _agent_by_id(int(cmd.get("child_id", -1)))
	if parent == null or child == null:
		return _fail("居民不存在")
	if not parent.alive or not child.alive:
		return _fail("居民已死亡")
	if parent.id == child.id:
		return _fail("不能收养自己")
	if parent.age < 16.0:
		return _fail("收养人需为成年人")
	if child.age >= 16.0:
		return _fail("被收养人需为未成年人")
	var edge_id := _genealogy.add_parent_edge(parent.id, child.id, false, tick, "adoption")
	if edge_id <= 0:
		return _fail("建立收养关系失败：%s" % _genealogy.last_error)
	_stats["social_parent_edges_formed"] = round((float(_stats.get("social_parent_edges_formed", 0.0)) + 1.0) * 10000.0) / 10000.0
	_log(tick, "adoption", "（神谕）%s 收养了 %s。" % [parent.display_name(), child.display_name()], child.x, child.y, [parent.id, child.id], {"parent_id": parent.id, "child_id": child.id, "edge_id": edge_id, "forced": true, "subtype": "adoption"})
	return _ok({"parent_id": parent.id, "child_id": child.id, "edge_id": edge_id})


func _marriage_forms_text(forms: Array) -> String:
	var labels := {
		"monogamy": "一夫一妻",
		"polygyny": "一夫多妻",
		"polyandry": "一妻多夫",
		"group_marriage": "群婚",
	}
	var parts: Array[String] = []
	for f in forms:
		parts.append(str(labels.get(str(f), str(f))))
	return "、".join(parts) if not parts.is_empty() else "无"


func _cmd_set_marriage_forms(cmd: Dictionary, tick: int) -> Dictionary:
	var sim := _sim()
	if sim == null:
		return _fail("模拟尚未就绪")
	var raw: Variant = cmd.get("forms", [])
	if not (raw is Array):
		return _fail("婚姻形式格式错误")
	var forms := KinshipInstitution.normalize_allowed_marriage_forms(raw)
	if forms.is_empty():
		return _fail("至少需要保留一种婚姻形式")
	var old_forms := sim.allowed_marriage_forms()
	if not sim.god_set_marriage_forms(forms):
		return _fail("调整婚姻形式失败")
	_log(tick, "marriage_forms_changed", "（神谕）世界允许的婚姻形式调整为：%s（仅影响之后形成的婚姻）。" % _marriage_forms_text(forms), -1, -1, [], {"old_forms": old_forms, "forms": forms})
	return _ok({"forms": forms, "old_forms": old_forms})


func _cmd_adjust_resources(cmd: Dictionary, tick: int) -> Dictionary:
	var sim := _sim()
	if sim == null:
		return _fail("模拟尚未就绪")
	var kind := str(cmd.get("kind", "food"))
	var ratio := float(cmd.get("ratio", 0.5))
	var result: Dictionary = sim.god_adjust_resources(kind, ratio)
	if not bool(result.get("ok", false)):
		return _fail(str(result.get("error", "调整资源失败")))
	var kind_label := "食物" if kind == "food" else "木材"
	_log(tick, "resource_adjusted", "（神谕）世界的%s资源发生变化（约为丰度的 %d%%）。" % [kind_label, int(round(clampf(ratio, 0.0, 1.0) * 100.0))], -1, -1, [], {"kind": kind, "ratio": ratio, "cells": int(result.get("cells", 0)), "before": float(result.get("before", 0.0)), "after": float(result.get("after", 0.0))})
	return _ok(result)


func _cmd_migrate_organization(cmd: Dictionary, tick: int) -> Dictionary:
	var sim := _sim()
	if sim == null:
		return _fail("模拟尚未就绪")
	var org_type := str(cmd.get("org_type", "clan"))
	var org_id := int(cmd.get("org_id", -1))
	var region := str(cmd.get("region", "center"))
	var region_labels := {"north": "北方", "south": "南方", "west": "西方", "east": "东方", "center": "中央"}
	if not region_labels.has(region):
		return _fail("未知目标区域：%s" % region)
	var result: Dictionary = sim.god_migrate_organization(org_type, org_id, region)
	if not bool(result.get("ok", false)):
		return _fail(str(result.get("error", "迁徙失败")))
	var target: Vector2i = result.get("target", Vector2i(-1, -1))
	var moved := int(result.get("moved", 0))
	var label := str(result.get("label", ""))
	_log(tick, "org_migrated", "（神谕）%s 的 %d 位成员迁往%s。" % [label, moved, str(region_labels.get(region, region))], target.x, target.y, [], {"org_type": org_type, "org_id": org_id, "region": region, "moved": moved, "target_x": target.x, "target_y": target.y})
	return _ok({"org_type": org_type, "org_id": org_id, "moved": moved, "region": region, "target_x": target.x, "target_y": target.y})
