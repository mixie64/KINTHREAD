class_name KinshipGraphBuilder
extends RefCounted
## B9 系谱图数据转换层：只读取 Genealogy / Agent / 组织数据，输出唯一节点与明确类型的图边。
## 不修改任何亲属事实；SIBLING_CONNECTOR 仅作为图形辅助结构放在 sibling_connectors 中。

const NEUTRAL_COLOR := Color("9a9a9a")

const EDGE_PARTNER_MARRIAGE := "PARTNER_MARRIAGE"
const EDGE_PARTNER_ENDED := "PARTNER_ENDED"
const EDGE_BIOLOGICAL_PARENT := "BIOLOGICAL_PARENT"
const EDGE_SOCIAL_PARENT := "SOCIAL_PARENT"
const EDGE_ADOPTIVE_PARENT := "ADOPTIVE_PARENT"
const EDGE_SIBLING_CONNECTOR := "SIBLING_CONNECTOR"
const EDGE_CARE_RELATION := "CARE_RELATION"


static func _passes_filter(a: Agent, society: SocietySystem, filter_kind: String, filter_id: int) -> bool:
	if filter_kind == "tribe":
		var clan: Clan = society.clans.get(a.clan_id, null)
		return clan != null and clan.tribe_id == filter_id
	if filter_kind == "clan":
		return a.clan_id == filter_id
	return true


static func _included_ids(sim: WorldSimulator, filter_kind: String, filter_id: int, focus_scope: String, selected_id: int, ego_mode: bool = false, ego_id: int = -1) -> Dictionary:
	var g := sim.genealogy
	var society := sim.society_system()
	var included: Dictionary = {}
	# Ego 观察模式：只显示以 Ego 为中心的三代亲属网络，不显示无关节点
	if ego_mode and ego_id >= 0 and sim.find_agent(ego_id) != null:
		var net := KinshipTermResolver.build_ego_view(sim, ego_id, 2, 2)
		included = (net.get("included_ids", {}) as Dictionary).duplicate()
		for aid_v in included.keys():
			var a_ego := sim.find_agent(int(aid_v))
			if a_ego == null:
				included.erase(aid_v)
		return included
	if focus_scope == "ego" and selected_id >= 0 and sim.find_agent(selected_id) != null:
		included[selected_id] = true
		for p in g.parents(selected_id):
			included[int(p)] = true
		for p in g.parents(selected_id):
			for gp in g.parents(int(p)):
				included[int(gp)] = true
		for c in g.children(selected_id, true):
			included[int(c)] = true
			for gc in g.children(int(c), true):
				included[int(gc)] = true
		for partner_id in g.partnerships(selected_id, true):
			included[int(partner_id)] = true
		for sib in g.siblings(selected_id, "any"):
			included[int(sib)] = true
		for aid in included.keys():
			if int(aid) == selected_id:
				continue
			var a := sim.find_agent(int(aid))
			if a == null or not _passes_filter(a, society, filter_kind, filter_id):
				included.erase(aid)
	else:
		for agent_v in sim.agents:
			var a2: Agent = agent_v
			if a2 != null and _passes_filter(a2, society, filter_kind, filter_id):
				included[a2.id] = true
	return included


static func build(sim: WorldSimulator, opts: Dictionary = {}) -> Dictionary:
	var filter_kind := str(opts.get("filter_kind", "all"))
	var filter_id := int(opts.get("filter_id", -1))
	var focus_scope := str(opts.get("focus_scope", "all"))
	var selected_id := int(opts.get("selected_id", -1))
	var ego_mode := bool(opts.get("ego_mode", false))
	var ego_id := int(opts.get("ego_id", -1))
	var g := sim.genealogy
	var society := sim.society_system()
	var org := sim.organization_system()
	var included := _included_ids(sim, filter_kind, filter_id, focus_scope, selected_id, ego_mode, ego_id)
	var ids: Array = included.keys()
	ids.sort()
	var nodes: Array = []
	var by_id: Dictionary = {}
	for aid_v in ids:
		var a := sim.find_agent(int(aid_v))
		if a == null:
			continue
		var clan: Clan = society.clans.get(a.clan_id, null) if society != null else null
		var tribe: Tribe = null
		if clan != null and clan.tribe_id >= 0:
			tribe = society.tribes.get(clan.tribe_id, null)
		var lineage: Lineage = org.lineages.get(a.lineage_id, null) if org != null and a.lineage_id >= 0 else null
		var color: Color = Color.from_string(lineage.color, NEUTRAL_COLOR.to_html(false)) if lineage != null and lineage.color != "" else NEUTRAL_COLOR
		var clan_active := clan != null and clan.is_active()
		var org_color: Color = tribe.color if (clan_active and tribe != null) else Color(0.55, 0.55, 0.55)
		var totem: Totem = society.totems.get(clan.totem_id, null) if clan != null else null
		var shape := "circle"
		if a.sex == "male":
			shape = "triangle"
		elif a.sex != "female":
			shape = "square"
		var grp := g.marriage_group_of(a.id)
		var node := {
			"agent_id": a.id,
			"id": a.id,
			"name": a.display_name(),
			"marriage_group_id": int(grp.get("id", -1)),
			"ego": ego_mode and a.id == ego_id,
			"gender": a.sex,
			"sex": a.sex,
			"birth_generation": 0,
			"gen": 0,
			"birth_time": a.birth_tick,
			"birth_tick": a.birth_tick,
			"death_state": "dead" if not a.alive else "alive",
			"dead": not a.alive,
			"family_id": a.family_id,
			"lineage_id": a.lineage_id,
			"lineage_name": lineage.name if lineage != null else "",
			"lineage_color": color,
			"clan_id": a.clan_id,
			"clan_name": clan.name if clan != null else "",
			"clan_active": clan_active,
			"totem_id": clan.totem_id if clan != null else -1,
			"totem_name": totem.name if totem != null else "",
			"tribe_id": clan.tribe_id if clan != null else -1,
			"color": color,
			"org_color": org_color,
			"shape": shape,
			"selected": a.id == selected_id,
			"x": 0.0,
			"y": 0.0,
			"node_position": Vector2.ZERO,
			"visual_state": {"dead": not a.alive, "selected": a.id == selected_id},
		}
		nodes.append(node)
		by_id[a.id] = node

	var edges: Array = []
	var marriage_edges: Array = []
	var care_edges: Array = []
	var bio_by_child: Dictionary = {}
	var social_by_child: Dictionary = {}
	for edge_v in g.edges:
		var e: Dictionary = edge_v
		var etype := str(e["type"])
		var ea := int(e["a"])
		var eb := int(e["b"])
		if not by_id.has(ea) or not by_id.has(eb):
			continue
		if etype == Genealogy.TYPE_PARENT_BIOLOGICAL:
			var be := {"type": "parent", "subtype": "", "style": "solid", "a": ea, "b": eb, "kind": EDGE_BIOLOGICAL_PARENT}
			edges.append(be)
			if not bio_by_child.has(eb):
				bio_by_child[eb] = []
			(bio_by_child[eb] as Array).append(ea)
		elif etype == Genealogy.TYPE_PARENT_SOCIAL:
			var subtype := str(e["subtype"])
			var style := "adoption" if subtype == "adoption" else "social"
			var kind := EDGE_ADOPTIVE_PARENT if subtype == "adoption" else EDGE_SOCIAL_PARENT
			var se := {"type": "parent", "subtype": subtype, "style": style, "a": ea, "b": eb, "kind": kind}
			edges.append(se)
			if not social_by_child.has(eb):
				social_by_child[eb] = {}
			var by_sub: Dictionary = social_by_child[eb]
			if not by_sub.has(subtype):
				by_sub[subtype] = []
			(by_sub[subtype] as Array).append(ea)
		elif etype == Genealogy.TYPE_PARTNERSHIP:
			var active := int(e["until_tick"]) < 0
			var pe := {
				"type": "partnership", "a": ea, "b": eb, "active": active,
				"style": "partnership_active" if active else "partnership_ended",
				"kind": EDGE_PARTNER_MARRIAGE if active else EDGE_PARTNER_ENDED,
				"since_tick": int(e["since_tick"]), "until_tick": int(e["until_tick"]),
				"end_reason": str(e.get("end_reason", "")), "edge_id": int(e.get("id", 0)),
				"offset": 0.0, "segments": [],
			}
			edges.append(pe)
			marriage_edges.append(pe)
		elif etype == Genealogy.TYPE_CARE:
			var active_care := int(e["until_tick"]) < 0
			var ce := {"type": "care", "subtype": str(e["subtype"]), "a": ea, "b": eb, "active": active_care, "style": "care" if active_care else "care_ended", "kind": EDGE_CARE_RELATION}
			edges.append(ce)
			care_edges.append(ce)

	# 共同父母分组：按完整父母集合分组，半同胞不会被错误合并
	var parent_groups: Array = []
	var bio_keys: Array = bio_by_child.keys()
	bio_keys.sort()
	var bio_map: Dictionary = {}
	for child_v in bio_keys:
		var child_id := int(child_v)
		var ps: Array = (bio_by_child[child_id] as Array).duplicate()
		ps.sort()
		var key := "bio|%s" % str(ps)
		if not bio_map.has(key):
			bio_map[key] = {"parent_ids": ps, "child_ids": []}
		(bio_map[key]["child_ids"] as Array).append(child_id)
	var bio_group_keys: Array = bio_map.keys()
	bio_group_keys.sort()
	for k_v in bio_group_keys:
		var gm: Dictionary = bio_map[k_v]
		var gps: Array = gm["parent_ids"]
		var gcs: Array = gm["child_ids"]
		gcs.sort_custom(func(x: int, y: int) -> bool:
			var ax := by_id.get(x, {}) as Dictionary
			var ay := by_id.get(y, {}) as Dictionary
			if int(ax.get("birth_tick", 0)) != int(ay.get("birth_tick", 0)):
				return int(ax.get("birth_tick", 0)) < int(ay.get("birth_tick", 0))
			return x < y
		)
		var union_idx := -1
		if gps.size() == 2:
			for mi in range(marriage_edges.size()):
				var me: Dictionary = marriage_edges[mi]
				if (int(me["a"]) == int(gps[0]) and int(me["b"]) == int(gps[1])) or (int(me["a"]) == int(gps[1]) and int(me["b"]) == int(gps[0])):
					union_idx = mi
					break
		parent_groups.append({
			"parent_ids": gps, "child_ids": gcs, "kind": EDGE_BIOLOGICAL_PARENT, "style": "solid",
			"has_union": union_idx >= 0, "union_edge_index": union_idx,
		})
	var soc_keys: Array = social_by_child.keys()
	soc_keys.sort()
	for child_v2 in soc_keys:
		var child2 := int(child_v2)
		var by_sub2: Dictionary = social_by_child[child2]
		var subtypes: Array = by_sub2.keys()
		subtypes.sort()
		for sub_v in subtypes:
			var sub := str(sub_v)
			var ps2: Array = (by_sub2[sub] as Array).duplicate()
			ps2.sort()
			parent_groups.append({
				"parent_ids": ps2, "child_ids": [child2],
				"kind": EDGE_ADOPTIVE_PARENT if sub == "adoption" else EDGE_SOCIAL_PARENT,
				"style": "adoption" if sub == "adoption" else "social",
				"has_union": false, "union_edge_index": -1, "subtype": sub,
			})
	# 群婚集团：成员资格独立于婚姻边与生育关系；不同集团用不同颜色，供谱系图框选显示
	var marriage_groups_out: Array = []
	var group_palette := [
		Color("#e06c75"), Color("#61afef"), Color("#98c379"), Color("#c678dd"),
		Color("#e5c07b"), Color("#56b6c2"), Color("#d19a66"), Color("#be5046"),
	]
	for grp_v in g.active_marriage_groups():
		var grp_d: Dictionary = grp_v
		var gid := int(grp_d["id"])
		var mids: Array = []
		for mid_v in grp_d.get("member_ids", []):
			if by_id.has(int(mid_v)):
				mids.append(int(mid_v))
		if mids.size() < 2:
			continue
		marriage_groups_out.append({
			"group_id": gid,
			"member_ids": mids,
			"color": group_palette[(gid - 1) % group_palette.size()],
			"since_tick": int(grp_d.get("since_tick", 0)),
			"label": "群婚集团 #%d" % gid,
		})
	return {
		"nodes": nodes,
		"edges": edges,
		"by_id": by_id,
		"marriage_edges": marriage_edges,
		"care_edges": care_edges,
		"parent_groups": parent_groups,
		"marriage_groups": marriage_groups_out,
		"group_boxes": [],
		"sibling_connectors": [],
		"generations": {},
		"bounds": Rect2(),
	}
