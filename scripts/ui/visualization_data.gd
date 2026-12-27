class_name VisualizationData
extends RefCounted
## B5 可视化数据层：只读统计（代际、氏族通婚、部落关系），不修改 Genealogy / Lineage / Clan / Tribe。
## 统计单位：每段 partnership 边计 1 次婚姻（同一对伴侣复婚按现有伴侣边分别计数）。
## 氏族归属：优先使用 partnership_formed 事件中记录的婚姻发生时归属；无记录时回退当前归属并标记为当前口径。

const WINDOW_LABELS := {0: "全部历史", 1: "最近一代", 3: "最近三代", 5: "最近五代"}
const CATEGORY_SAME_CLAN := "same_clan"
const CATEGORY_SAME_TRIBE := "same_tribe"
const CATEGORY_CROSS_TRIBE := "cross_tribe"
const CATEGORY_UNAFFILIATED := "unaffiliated"


static func window_label(window_gens: int) -> String:
	return str(WINDOW_LABELS.get(window_gens, "最近%d代" % window_gens))


static func compute_generations(sim: WorldSimulator) -> Dictionary:
	var out: Dictionary = {}
	if sim == null:
		return out
	var g := sim.genealogy
	for a_v in sim.agents:
		var a: Agent = a_v
		_compute_gen(g, a.id, out, {})
	return out


static func _compute_gen(g: Genealogy, agent_id: int, cache: Dictionary, visiting: Dictionary) -> int:
	if cache.has(agent_id):
		return int(cache[agent_id])
	if visiting.has(agent_id):
		return 0
	visiting[agent_id] = true
	var ps: Array[int] = g.parents(agent_id)
	var m := 0
	for p in ps:
		m = maxi(m, _compute_gen(g, p, cache, visiting) + 1)
	visiting.erase(agent_id)
	cache[agent_id] = m
	return m


## 婚姻发生时归属映射：key = "lo_hi_since_tick" -> {clan_a, clan_b, tribe_a, tribe_b}。
static func _history_attribution_map(sim: WorldSimulator) -> Dictionary:
	var out: Dictionary = {}
	if sim == null or sim.history == null:
		return out
	for ev_v in sim.history.events:
		var ev: Dictionary = ev_v
		if str(ev.get("type", "")) != "partnership_formed":
			continue
		var d: Variant = ev.get("data", {})
		if not (d is Dictionary):
			continue
		var dd: Dictionary = d
		if not dd.has("clan_a") or not dd.has("clan_b"):
			continue
		var a_id := int(dd.get("a", -1))
		var b_id := int(dd.get("b", -1))
		if a_id < 0 or b_id < 0:
			var ids: Variant = ev.get("agent_ids", [])
			if ids is Array and (ids as Array).size() >= 2:
				a_id = int((ids as Array)[0])
				b_id = int((ids as Array)[1])
		if a_id < 0 or b_id < 0:
			continue
		var ca := int(dd.get("clan_a", -1))
		var cb := int(dd.get("clan_b", -1))
		var ta := int(dd.get("tribe_a", -1))
		var tb := int(dd.get("tribe_b", -1))
		if a_id > b_id:
			var tmp_id := a_id
			a_id = b_id
			b_id = tmp_id
			var tmp_c := ca
			ca = cb
			cb = tmp_c
			var tmp_t := ta
			ta = tb
			tb = tmp_t
		var key := "%d_%d_%d" % [a_id, b_id, int(ev.get("tick", 0))]
		out[key] = {"clan_a": ca, "clan_b": cb, "tribe_a": ta, "tribe_b": tb}
	return out


static func _current_clan_id(sim: WorldSimulator, a: Agent) -> int:
	if a == null or a.clan_id < 0:
		return -1
	var society := sim.society_system()
	if society == null:
		return -1
	var c: Clan = society.clans.get(a.clan_id, null)
	if c == null or not c.is_active():
		return -1
	return c.id


static func _current_tribe_id(sim: WorldSimulator, clan_id: int) -> int:
	if clan_id < 0:
		return -1
	var society := sim.society_system()
	if society == null:
		return -1
	var c: Clan = society.clans.get(clan_id, null)
	if c == null or not c.is_active() or c.tribe_id < 0:
		return -1
	var t: Tribe = society.tribes.get(c.tribe_id, null)
	if t == null or not t.is_active():
		return -1
	return t.id


static func _clan_name(society: SocietySystem, clan_id: int) -> String:
	if clan_id < 0:
		return "无氏族"
	var c: Clan = society.clans.get(clan_id, null) if society != null else null
	return c.name if c != null else "氏族 #%d" % clan_id


static func _tribe_name(society: SocietySystem, tribe_id: int) -> String:
	if tribe_id < 0:
		return "无部落"
	var t: Tribe = society.tribes.get(tribe_id, null) if society != null else null
	return t.name if t != null else "部落 #%d" % tribe_id


static func _collect_records(sim: WorldSimulator, window_gens: int, generations: Dictionary, history_map: Dictionary) -> Array:
	var records: Array = []
	if sim == null:
		return records
	var society := sim.society_system()
	var max_gen := 0
	for g_v in generations.values():
		max_gen = maxi(max_gen, int(g_v))
	var min_gen := 0
	if window_gens > 0:
		min_gen = maxi(max_gen - window_gens + 1, 0)
	var tps := maxi(sim.ticks_per_year(), 1)
	for edge_v in sim.genealogy.edges:
		var e: Dictionary = edge_v
		if str(e["type"]) != Genealogy.TYPE_PARTNERSHIP:
			continue
		var a_id := int(e["a"])
		var b_id := int(e["b"])
		var since := int(e["since_tick"])
		var until := int(e["until_tick"])
		var gen_a := int(generations.get(a_id, 0))
		var gen_b := int(generations.get(b_id, 0))
		if window_gens > 0 and maxi(gen_a, gen_b) < min_gen:
			continue
		var key := "%d_%d_%d" % [mini(a_id, b_id), maxi(a_id, b_id), since]
		var hist: Dictionary = history_map.get(key, {})
		var ca := -1
		var cb := -1
		var ta := -1
		var tb := -1
		var attribution := "current"
		if not hist.is_empty():
			attribution = "historical"
			ca = int(hist.get("clan_a", -1))
			cb = int(hist.get("clan_b", -1))
			ta = int(hist.get("tribe_a", -1))
			tb = int(hist.get("tribe_b", -1))
		else:
			var a_cur := sim.find_agent(a_id)
			var b_cur := sim.find_agent(b_id)
			ca = _current_clan_id(sim, a_cur)
			cb = _current_clan_id(sim, b_cur)
			ta = _current_tribe_id(sim, ca)
			tb = _current_tribe_id(sim, cb)
		var a := sim.find_agent(a_id)
		var b := sim.find_agent(b_id)
		var category := CATEGORY_UNAFFILIATED
		if ca >= 0 and ca == cb:
			category = CATEGORY_SAME_CLAN
		elif ca >= 0 and cb >= 0:
			if ta >= 0 and ta == tb:
				category = CATEGORY_SAME_TRIBE
			elif ta >= 0 and tb >= 0:
				category = CATEGORY_CROSS_TRIBE
		records.append({
			"edge_id": int(e.get("id", 0)),
			"a": a_id,
			"b": b_id,
			"name_a": a.display_name() if a != null else "一位居民",
			"name_b": b.display_name() if b != null else "一位居民",
			"since_tick": since,
			"until_tick": until,
			"since_year": since / tps,
			"until_year": (until / tps) if until >= 0 else -1,
			"active": until < 0,
			"alive": (a != null and a.alive) and (b != null and b.alive),
			"clan_a": ca,
			"clan_b": cb,
			"clan_name_a": _clan_name(society, ca),
			"clan_name_b": _clan_name(society, cb),
			"tribe_a": ta,
			"tribe_b": tb,
			"tribe_name_a": _tribe_name(society, ta),
			"tribe_name_b": _tribe_name(society, tb),
			"attribution": attribution,
			"gen_a": gen_a,
			"gen_b": gen_b,
			"category": category,
		})
	return records


static func _clan_info(sim: WorldSimulator) -> Dictionary:
	var out: Dictionary = {}
	var society := sim.society_system()
	if society == null:
		return out
	var cids: Array = society.clans.keys()
	cids.sort()
	for cid_v in cids:
		var c: Clan = society.clans[cid_v]
		var pop := 0
		if c.is_active():
			for mid in c.member_ids:
				var a := sim.find_agent(int(mid))
				if a != null and a.alive:
					pop += 1
		var t: Tribe = society.tribes.get(c.tribe_id, null) if (c.is_active() and c.tribe_id >= 0) else null
		var tribe_active := t != null and t.is_active()
		out[c.id] = {
			"id": c.id,
			"name": c.name,
			"alive_population": pop,
			"active": c.is_active(),
			"status": "活跃" if c.is_active() else "已解体",
			"status_raw": c.status,
			"tribe_id": t.id if tribe_active else -1,
			"tribe_name": t.name if tribe_active else "无部落",
			"tribe_color": t.color if tribe_active else Color(0.55, 0.55, 0.55),
			"totem_id": c.totem_id,
			"created_tick": c.created_tick,
			"dissolved_tick": c.dissolved_tick,
		}
	return out


static func _count_active(records: Array) -> int:
	var n := 0
	for rec_v in records:
		if bool((rec_v as Dictionary).get("active", false)):
			n += 1
	return n


static func _count_alive(records: Array) -> int:
	var n := 0
	for rec_v in records:
		if bool((rec_v as Dictionary).get("alive", false)):
			n += 1
	return n


## 氏族通婚统计（含全部氏族信息、氏族对统计、内部婚姻、明细记录）。
static func build_marriage_stats(sim: WorldSimulator, window_gens: int = 0, generations: Dictionary = {}) -> Dictionary:
	var result := {
		"window_gens": window_gens,
		"window_label": window_label(window_gens),
		"clans": {},
		"clan_ids": [],
		"clan_visible_ids": [],
		"clan_totals": {},
		"internal": {},
		"pairs": {},
		"pair_order": [],
		"records": [],
		"total_marriages": 0,
		"active_marriages": 0,
		"alive_marriages": 0,
		"all_total_marriages": 0,
		"all_active_marriages": 0,
		"all_alive_marriages": 0,
		"historical_attribution_count": 0,
		"current_fallback_count": 0,
		"unaffiliated_marriages": 0,
		"category_totals": {},
		"max_gen": 0,
		"min_gen": 0,
	}
	if sim == null:
		return result
	if generations.is_empty():
		generations = compute_generations(sim)
	var max_gen := 0
	for g_v in generations.values():
		max_gen = maxi(max_gen, int(g_v))
	var min_gen := 0 if window_gens <= 0 else maxi(max_gen - window_gens + 1, 0)
	result["max_gen"] = max_gen
	result["min_gen"] = min_gen
	var history_map := _history_attribution_map(sim)
	var records := _collect_records(sim, window_gens, generations, history_map)
	var clans := _clan_info(sim)
	result["clans"] = clans
	var cids: Array = clans.keys()
	cids.sort()
	result["clan_ids"] = cids
	var clan_totals: Dictionary = {}
	var internal: Dictionary = {}
	for cid_v in cids:
		var cid := int(cid_v)
		clan_totals[cid] = {
			"total": 0, "active": 0, "alive": 0,
			"internal": 0, "internal_active": 0,
			"external": 0, "external_active": 0,
			"to_unaffiliated": 0,
		}
		internal[cid] = {"total": 0, "active": 0, "alive": 0}
	var pairs: Dictionary = {}
	var cat_totals := {"same_clan": 0, "same_tribe": 0, "cross_tribe": 0, "unaffiliated": 0}
	var visible_set: Dictionary = {}
	var historical_count := 0
	var current_count := 0
	var unaffiliated := 0
	for rec_v in records:
		var rec: Dictionary = rec_v
		var ca := int(rec["clan_a"])
		var cb := int(rec["clan_b"])
		var active := bool(rec["active"])
		var alive := bool(rec["alive"])
		if str(rec["attribution"]) == "historical":
			historical_count += 1
		else:
			current_count += 1
		var cat := str(rec["category"])
		cat_totals[cat] = int(cat_totals.get(cat, 0)) + 1
		if ca >= 0:
			visible_set[ca] = true
		if cb >= 0:
			visible_set[cb] = true
		if ca >= 0 and clan_totals.has(ca):
			var tca: Dictionary = clan_totals[ca]
			tca["total"] = int(tca["total"]) + 1
			if active:
				tca["active"] = int(tca["active"]) + 1
			if alive:
				tca["alive"] = int(tca["alive"]) + 1
		if cb >= 0 and cb != ca and clan_totals.has(cb):
			var tcb: Dictionary = clan_totals[cb]
			tcb["total"] = int(tcb["total"]) + 1
			if active:
				tcb["active"] = int(tcb["active"]) + 1
			if alive:
				tcb["alive"] = int(tcb["alive"]) + 1
		if ca >= 0 and ca == cb:
			if internal.has(ca):
				var ti: Dictionary = internal[ca]
				ti["total"] = int(ti["total"]) + 1
				if active:
					ti["active"] = int(ti["active"]) + 1
				if alive:
					ti["alive"] = int(ti["alive"]) + 1
			if clan_totals.has(ca):
				var tcai: Dictionary = clan_totals[ca]
				tcai["internal"] = int(tcai["internal"]) + 1
				if active:
					tcai["internal_active"] = int(tcai["internal_active"]) + 1
		elif ca >= 0 and cb >= 0:
			if clan_totals.has(ca):
				var tca2: Dictionary = clan_totals[ca]
				tca2["external"] = int(tca2["external"]) + 1
				if active:
					tca2["external_active"] = int(tca2["external_active"]) + 1
			if clan_totals.has(cb):
				var tcb2: Dictionary = clan_totals[cb]
				tcb2["external"] = int(tcb2["external"]) + 1
				if active:
					tcb2["external_active"] = int(tcb2["external_active"]) + 1
			var lo := mini(ca, cb)
			var hi := maxi(ca, cb)
			var key := "%d_%d" % [lo, hi]
			if not pairs.has(key):
				pairs[key] = {"a": lo, "b": hi, "total": 0, "active": 0, "alive": 0, "historical": 0, "current_fallback": 0}
			var p: Dictionary = pairs[key]
			p["total"] = int(p["total"]) + 1
			if active:
				p["active"] = int(p["active"]) + 1
			if alive:
				p["alive"] = int(p["alive"]) + 1
			if str(rec["attribution"]) == "historical":
				p["historical"] = int(p["historical"]) + 1
			else:
				p["current_fallback"] = int(p["current_fallback"]) + 1
		else:
			var one := ca if ca >= 0 else cb
			if one >= 0 and clan_totals.has(one):
				var tco: Dictionary = clan_totals[one]
				tco["to_unaffiliated"] = int(tco["to_unaffiliated"]) + 1
				tco["external"] = int(tco["external"]) + 1
				if active:
					tco["external_active"] = int(tco["external_active"]) + 1
			else:
				unaffiliated += 1
	var all_total := 0
	var all_active := 0
	var all_alive := 0
	for edge_v in sim.genealogy.edges:
		var e: Dictionary = edge_v
		if str(e["type"]) != Genealogy.TYPE_PARTNERSHIP:
			continue
		all_total += 1
		if int(e["until_tick"]) < 0:
			all_active += 1
		var ea := sim.find_agent(int(e["a"]))
		var eb := sim.find_agent(int(e["b"]))
		if ea != null and eb != null and ea.alive and eb.alive:
			all_alive += 1
	var visible_ids: Array = []
	for cid_v in cids:
		var cid2 := int(cid_v)
		var cinfo: Dictionary = clans[cid2]
		if bool(cinfo.get("active", false)) or visible_set.has(cid2):
			visible_ids.append(cid2)
	result["clan_visible_ids"] = visible_ids
	result["clan_totals"] = clan_totals
	result["internal"] = internal
	result["pairs"] = pairs
	var pair_keys: Array = pairs.keys()
	pair_keys.sort()
	result["pair_order"] = pair_keys
	result["records"] = records
	result["total_marriages"] = records.size()
	result["active_marriages"] = _count_active(records)
	result["alive_marriages"] = _count_alive(records)
	result["all_total_marriages"] = all_total
	result["all_active_marriages"] = all_active
	result["all_alive_marriages"] = all_alive
	result["historical_attribution_count"] = historical_count
	result["current_fallback_count"] = current_count
	result["unaffiliated_marriages"] = unaffiliated
	result["category_totals"] = cat_totals
	return result


## 部落关系统计：区分同氏族内部、同部落不同氏族、跨部落三类婚姻。
static func build_tribe_stats(sim: WorldSimulator, window_gens: int = 0, generations: Dictionary = {}) -> Dictionary:
	var result := {
		"window_gens": window_gens,
		"window_label": window_label(window_gens),
		"tribes": {},
		"tribe_ids": [],
		"tribe_pairs": {},
		"tribe_pair_order": [],
		"unaffiliated_clans": [],
		"unaffiliated_population": 0,
		"clans": {},
		"clan_pairs": {},
		"internal": {},
		"clan_totals": {},
		"clan_visible_ids": [],
		"records": [],
		"total_marriages": 0,
		"active_marriages": 0,
		"alive_marriages": 0,
		"all_total_marriages": 0,
		"all_active_marriages": 0,
		"all_alive_marriages": 0,
		"historical_attribution_count": 0,
		"current_fallback_count": 0,
		"unaffiliated_marriages": 0,
		"category_totals": {},
		"max_gen": 0,
		"min_gen": 0,
	}
	if sim == null:
		return result
	if generations.is_empty():
		generations = compute_generations(sim)
	var base := build_marriage_stats(sim, window_gens, generations)
	for key in ["clans", "internal", "clan_totals", "clan_visible_ids", "records", "total_marriages", "active_marriages", "alive_marriages", "all_total_marriages", "all_active_marriages", "all_alive_marriages", "historical_attribution_count", "current_fallback_count", "unaffiliated_marriages", "category_totals", "max_gen", "min_gen"]:
		result[key] = base[key]
	result["clan_pairs"] = base["pairs"]
	var society := sim.society_system()
	if society == null:
		return result
	var clans: Dictionary = base["clans"]
	var tribes: Dictionary = {}
	var tids: Array = society.tribes.keys()
	tids.sort()
	for tid_v in tids:
		var t: Tribe = society.tribes[tid_v]
		if t == null or not t.is_active():
			continue
		var member_clans: Array = []
		var pop := 0
		var cids_sorted: Array = society.clans.keys()
		cids_sorted.sort()
		for cid_v in cids_sorted:
			var c: Clan = society.clans[cid_v]
			if c.is_active() and c.tribe_id == t.id:
				member_clans.append(c.id)
				if clans.has(c.id):
					pop += int((clans[c.id] as Dictionary).get("alive_population", 0))
		tribes[t.id] = {
			"id": t.id,
			"name": t.name,
			"color": t.color,
			"status": t.status,
			"clan_ids": member_clans,
			"clan_count": member_clans.size(),
			"alive_population": pop,
			"same_tribe_marriages": 0,
			"same_tribe_active": 0,
			"cross_tribe_marriages": 0,
			"cross_tribe_active": 0,
			"clan_internal_marriages": 0,
			"clan_internal_active": 0,
			"main_affines": [],
		}
	var tribe_pairs: Dictionary = {}
	var records: Array = base["records"]
	for rec_v in records:
		var rec: Dictionary = rec_v
		var cat := str(rec["category"])
		var ta := int(rec["tribe_a"])
		var tb := int(rec["tribe_b"])
		var active := bool(rec["active"])
		if cat == CATEGORY_SAME_TRIBE:
			if tribes.has(ta):
				var tt: Dictionary = tribes[ta]
				tt["same_tribe_marriages"] = int(tt["same_tribe_marriages"]) + 1
				if active:
					tt["same_tribe_active"] = int(tt["same_tribe_active"]) + 1
		elif cat == CATEGORY_CROSS_TRIBE:
			if tribes.has(ta):
				var tta: Dictionary = tribes[ta]
				tta["cross_tribe_marriages"] = int(tta["cross_tribe_marriages"]) + 1
				if active:
					tta["cross_tribe_active"] = int(tta["cross_tribe_active"]) + 1
			if tribes.has(tb):
				var ttb: Dictionary = tribes[tb]
				ttb["cross_tribe_marriages"] = int(ttb["cross_tribe_marriages"]) + 1
				if active:
					ttb["cross_tribe_active"] = int(ttb["cross_tribe_active"]) + 1
			var lo := mini(ta, tb)
			var hi := maxi(ta, tb)
			var key := "%d_%d" % [lo, hi]
			if not tribe_pairs.has(key):
				tribe_pairs[key] = {"a": lo, "b": hi, "total": 0, "active": 0, "alive": 0, "historical": 0, "current_fallback": 0}
			var p: Dictionary = tribe_pairs[key]
			p["total"] = int(p["total"]) + 1
			if active:
				p["active"] = int(p["active"]) + 1
			if bool(rec["alive"]):
				p["alive"] = int(p["alive"]) + 1
			if str(rec["attribution"]) == "historical":
				p["historical"] = int(p["historical"]) + 1
			else:
				p["current_fallback"] = int(p["current_fallback"]) + 1
		elif cat == CATEGORY_SAME_CLAN:
			if tribes.has(ta):
				var ttc: Dictionary = tribes[ta]
				ttc["clan_internal_marriages"] = int(ttc["clan_internal_marriages"]) + 1
				if active:
					ttc["clan_internal_active"] = int(ttc["clan_internal_active"]) + 1
	var tids_sorted: Array = tribes.keys()
	tids_sorted.sort()
	for tid_v in tids_sorted:
		var tid := int(tid_v)
		var affines: Array = []
		for key_v in tribe_pairs.keys():
			var p2: Dictionary = tribe_pairs[key_v]
			var other := -1
			if int(p2["a"]) == tid:
				other = int(p2["b"])
			elif int(p2["b"]) == tid:
				other = int(p2["a"])
			if other >= 0 and tribes.has(other):
				affines.append({
					"tribe_id": other,
					"name": str((tribes[other] as Dictionary).get("name", "")),
					"count": int(p2["total"]),
					"active": int(p2["active"]),
				})
		affines.sort_custom(func(x: Dictionary, y: Dictionary) -> bool:
			if int(x["count"]) != int(y["count"]):
				return int(x["count"]) > int(y["count"])
			return int(x["tribe_id"]) < int(y["tribe_id"])
		)
		if affines.size() > 3:
			affines = affines.slice(0, 3)
		(tribes[tid] as Dictionary)["main_affines"] = affines
	var unaff: Array = []
	var unaff_pop := 0
	var cids_all: Array = clans.keys()
	cids_all.sort()
	for cid_v in cids_all:
		var cid := int(cid_v)
		var cinfo: Dictionary = clans[cid]
		if not bool(cinfo.get("active", false)):
			continue
		var ctid := int(cinfo.get("tribe_id", -1))
		if ctid < 0 or not tribes.has(ctid):
			unaff.append(cid)
			unaff_pop += int(cinfo.get("alive_population", 0))
	result["tribes"] = tribes
	result["tribe_ids"] = tids_sorted
	result["tribe_pairs"] = tribe_pairs
	var tp_keys: Array = tribe_pairs.keys()
	tp_keys.sort()
	result["tribe_pair_order"] = tp_keys
	result["unaffiliated_clans"] = unaff
	result["unaffiliated_population"] = unaff_pop
	return result


## 指定两氏族之间的婚姻记录（clan_a == clan_b 时返回该氏族内部婚姻）。
static func marriage_records(sim: WorldSimulator, clan_a: int, clan_b: int, window_gens: int = 0, generations: Dictionary = {}) -> Array:
	var out: Array = []
	if sim == null:
		return out
	if generations.is_empty():
		generations = compute_generations(sim)
	var history_map := _history_attribution_map(sim)
	var records := _collect_records(sim, window_gens, generations, history_map)
	var lo := mini(clan_a, clan_b)
	var hi := maxi(clan_a, clan_b)
	for rec_v in records:
		var rec: Dictionary = rec_v
		var ca := int(rec["clan_a"])
		var cb := int(rec["clan_b"])
		if lo == hi:
			if ca == lo and cb == lo:
				out.append(rec)
		elif (ca == lo and cb == hi) or (ca == hi and cb == lo):
			out.append(rec)
	return out


## 指定两部落之间的跨部落婚姻记录。
static func tribe_pair_records(sim: WorldSimulator, tribe_a: int, tribe_b: int, window_gens: int = 0, generations: Dictionary = {}) -> Array:
	var out: Array = []
	if sim == null:
		return out
	if generations.is_empty():
		generations = compute_generations(sim)
	var history_map := _history_attribution_map(sim)
	var records := _collect_records(sim, window_gens, generations, history_map)
	var lo := mini(tribe_a, tribe_b)
	var hi := maxi(tribe_a, tribe_b)
	for rec_v in records:
		var rec: Dictionary = rec_v
		if str(rec["category"]) != CATEGORY_CROSS_TRIBE:
			continue
		var ta := int(rec["tribe_a"])
		var tb := int(rec["tribe_b"])
		if (ta == lo and tb == hi) or (ta == hi and tb == lo):
			out.append(rec)
	return out


# ============ B6：社会制度只读统计 ============

const RULE_LABELS := {
	"partnership_system": {"monogamy": "一夫一妻", "polygamy": "多配偶", "polygyny": "一夫多妻", "polyandry": "一妻多夫", "group_marriage": "群婚（多伴侣）"},
	"descent_rule": {"bilateral": "双系（双边）", "patrilineal": "父系继嗣", "matrilineal": "母系继嗣", "ambilineal": "双可继嗣"},
	"residence_rule": {"virilocal": "从夫居", "uxorilocal": "从妻居", "neolocal": "新居制", "ambilocal": "双居（从双方居）"},
	"marriage_rule": {"bilateral_open": "双边开放（仅排除近亲）", "clan_exogamy": "氏族外婚", "clan_endogamy": "氏族内婚"},
	"social_parent_rule": {"biological_only": "仅生物学父母", "adoption_allowed": "允许收养", "step_allowed": "允许继亲"},
	"care_rule": {"parental": "父母照料", "matrilineal_kin": "母系亲属照料", "patrilineal_kin": "父系亲属照料", "communal": "群体共同照料"},
	"inheritance_rule": {"children": "子女继承", "clan": "氏族共有", "matrilineal": "母系亲属继承", "patrilineal": "父系亲属继承", "none": "尚未规定"},
	"membership_rule": {"descent": "继嗣归属", "residence": "居住归属", "absorption": "吸纳归属", "choice": "自选归属"},
}

const IMPLEMENTATION_STATUS := {
	"partnership_system": "implemented",
	"max_active_partnerships": "implemented",
	"descent_rule": "implemented",
	"marriage_rule": "implemented",
	"social_parent_rule": "partial",
	"care_rule": "partial",
	"residence_rule": "implemented",
	"inheritance_rule": "display_only",
	"membership_rule": "display_only",
}

const DIMENSION_LABELS := {
	"institution": "亲属制度",
	"partnership_system": "婚姻制度",
	"max_active_partnerships": "伴侣数量上限",
	"descent_rule": "继嗣制度",
	"residence_rule": "婚后居住",
	"marriage_rule": "婚姻规则",
	"social_parent_rule": "社会亲子/收养",
	"care_rule": "照料规则",
	"inheritance_rule": "财产继承",
	"membership_rule": "成员资格",
	"organization": "组织变化",
}


static func rule_label(key: String, value: String) -> String:
	var m: Dictionary = RULE_LABELS.get(key, {})
	if value == "":
		return "未设置"
	return str(m.get(value, value))


static func implementation_label(key: String) -> String:
	var status := str(IMPLEMENTATION_STATUS.get(key, "display_only"))
	if status == "implemented":
		return "已参与模拟"
	if status == "partial":
		return "部分参与模拟"
	return "仅配置/尚未参与模拟"


static func dimension_label(key: String) -> String:
	return str(DIMENSION_LABELS.get(key, key))


static func _inst_field(inst: KinshipInstitution, field: String) -> Variant:
	if inst == null:
		return ""
	if field == "max_active_partnerships":
		return inst.max_active_partnerships
	if field == "partnership_system":
		return inst.partnership_system
	if field == "descent_rule":
		return inst.descent_rule
	if field == "residence_rule":
		return inst.residence_rule
	if field == "marriage_rule":
		return inst.marriage_rule
	if field == "social_parent_rule":
		return inst.social_parent_rule
	if field == "care_rule":
		return inst.care_rule
	if field == "inheritance_rule":
		return inst.inheritance_rule
	return ""


static func _rule_display(field: String, value: String) -> String:
	if field == "max_active_partnerships":
		return "%s 段" % value
	if field == "institution" or field == "organization":
		return value
	return rule_label(field, value)


static func _institution_snapshot(sim: WorldSimulator, clan: Clan) -> Dictionary:
	var society := sim.society_system()
	var inst: KinshipInstitution = society.institution_for_clan(clan.id) if society != null else null
	var eff_marriage := clan.marriage_rule_override
	if eff_marriage == "" and inst != null:
		eff_marriage = inst.marriage_rule
	var eff_descent := clan.descent_rule
	if eff_descent == "" and inst != null:
		eff_descent = inst.descent_rule
	return {
		"institution_id": clan.institution_id,
		"institution_name": inst.name if inst != null else clan.institution_id,
		"partnership_system": inst.partnership_system if inst != null else "",
		"max_active_partnerships": inst.max_active_partnerships if inst != null else 1,
		"descent_rule": eff_descent,
		"institution_descent_rule": inst.descent_rule if inst != null else "",
		"residence_rule": inst.residence_rule if inst != null else "",
		"marriage_rule": eff_marriage,
		"institution_marriage_rule": inst.marriage_rule if inst != null else "",
		"marriage_rule_override": clan.marriage_rule_override,
		"social_parent_rule": inst.social_parent_rule if inst != null else "",
		"care_rule": inst.care_rule if inst != null else "",
		"inheritance_rule": inst.inheritance_rule if inst != null else "",
		"membership_rule": clan.membership_rule,
	}


static func _care_stats(sim: WorldSimulator, clan_scope: Dictionary) -> Dictionary:
	var g := sim.genealogy
	var care_by_dep: Dictionary = {}
	for edge_v in g.edges:
		var e: Dictionary = edge_v
		if str(e["type"]) != Genealogy.TYPE_CARE or int(e["until_tick"]) >= 0:
			continue
		var dep := int(e["b"])
		if not care_by_dep.has(dep):
			care_by_dep[dep] = []
		(care_by_dep[dep] as Array).append(int(e["a"]))
	var children := 0
	var total_caregivers := 0
	var non_bio := 0
	var total_edges := 0
	var multiple := 0
	var cross_clan := 0
	var cross_tribe := 0
	var dependents_seen: Dictionary = {}
	for dep_v in care_by_dep.keys():
		var dep := int(dep_v)
		var a := sim.find_agent(dep)
		if a == null or not a.alive:
			continue
		if not clan_scope.is_empty() and not clan_scope.has(a.clan_id):
			continue
		var cgs: Array = care_by_dep[dep]
		children += 1
		total_caregivers += cgs.size()
		total_edges += cgs.size()
		if cgs.size() >= 2:
			multiple += 1
		var bio := g.biological_parents(dep)
		var ta := _current_tribe_id(sim, a.clan_id)
		for cg_v in cgs:
			var cg := sim.find_agent(int(cg_v))
			if cg == null:
				continue
			if not bio.has(cg.id):
				non_bio += 1
			if cg.clan_id != a.clan_id:
				cross_clan += 1
			var tc := _current_tribe_id(sim, cg.clan_id)
			if ta >= 0 and tc >= 0 and ta != tc:
				cross_tribe += 1
		dependents_seen[dep] = true
	var no_caregiver := 0
	var care_sys = sim.care_system()
	for a_v in sim.agents:
		var a2: Agent = a_v
		if not a2.alive:
			continue
		if not clan_scope.is_empty() and not clan_scope.has(a2.clan_id):
			continue
		var is_dep := false
		if care_sys != null and care_sys.has_method("is_dependent"):
			is_dep = care_sys.is_dependent(a2)
		else:
			is_dep = a2.age < 14.0
		if is_dep and not dependents_seen.has(a2.id):
			no_caregiver += 1
	var adopted_set: Dictionary = {}
	var step_set: Dictionary = {}
	for edge_v in g.edges:
		var e2: Dictionary = edge_v
		if str(e2["type"]) != Genealogy.TYPE_PARENT_SOCIAL:
			continue
		var child := sim.find_agent(int(e2["b"]))
		if child == null or not child.alive:
			continue
		if not clan_scope.is_empty() and not clan_scope.has(child.clan_id):
			continue
		var sub := str(e2.get("subtype", ""))
		if sub == "adoption":
			adopted_set[child.id] = true
		elif sub == "step":
			step_set[child.id] = true
	var avg := 0.0
	if children > 0:
		avg = float(total_caregivers) / float(children)
	var non_bio_share := 0.0
	if total_edges > 0:
		non_bio_share = float(non_bio) / float(total_edges)
	return {
		"children_with_caregivers": children,
		"total_caregivers": total_caregivers,
		"avg_caregivers": avg,
		"care_edges": total_edges,
		"non_bio_caregivers": non_bio,
		"non_bio_share": non_bio_share,
		"multiple_caregivers_children": multiple,
		"children_no_caregiver": no_caregiver,
		"adopted_children": adopted_set.size(),
		"step_children": step_set.size(),
		"cross_clan_care_links": cross_clan,
		"cross_tribe_care_links": cross_tribe,
	}


## 当前双居伴侣：最近一次婚后居住安排为 dual，双方仍为有效伴侣、存活、各有不同住所，且之后未再发生迁居。
static func current_dual_pairs(sim: WorldSimulator) -> Array:
	var out: Array = []
	if sim == null:
		return out
	var latest_arrangement: Dictionary = {}
	var latest_tick: Dictionary = {}
	var last_move_tick: Dictionary = {}
	for ev_v in sim.history.events:
		var ev: Dictionary = ev_v
		var et := str(ev.get("type", ""))
		if not et.begins_with("residence_"):
			continue
		var d: Variant = ev.get("data", {})
		if not (d is Dictionary):
			continue
		var dd: Dictionary = d
		var tick := int(ev.get("tick", 0))
		var moved: Variant = dd.get("moved_agent_ids", [])
		if moved is Array:
			for mid_v in (moved as Array):
				var mid := int(mid_v)
				if int(last_move_tick.get(mid, -1)) < tick:
					last_move_tick[mid] = tick
		var a_id := int(dd.get("a", -1))
		var b_id := int(dd.get("b", -1))
		if a_id < 0 or b_id < 0 or a_id == b_id:
			continue
		var key := "%d_%d" % [mini(a_id, b_id), maxi(a_id, b_id)]
		if int(latest_tick.get(key, -1)) <= tick:
			latest_tick[key] = tick
			latest_arrangement[key] = str(dd.get("arrangement", ""))
	for key_v in latest_arrangement.keys():
		if str(latest_arrangement[key_v]) != "dual":
			continue
		var parts := str(key_v).split("_")
		if parts.size() != 2:
			continue
		var a := int(parts[0])
		var b := int(parts[1])
		if int(latest_tick.get(key_v, -1)) <= int(last_move_tick.get(a, -1)):
			continue
		if int(latest_tick.get(key_v, -1)) <= int(last_move_tick.get(b, -1)):
			continue
		if not sim.genealogy.active_partnerships(a).has(b):
			continue
		var aa := sim.find_agent(a)
		var bb := sim.find_agent(b)
		if aa == null or bb == null or not aa.alive or not bb.alive:
			continue
		if aa.house_id < 0 or bb.house_id < 0 or aa.house_id == bb.house_id:
			continue
		out.append({"a": a, "b": b, "house_a": aa.house_id, "house_b": bb.house_id})
	return out


static func _residence_history_stats(sim: WorldSimulator, clan_scope: Dictionary) -> Dictionary:
	var stats := {
		"total_events": 0,
		"moved_events": 0,
		"moved_members": 0,
		"moved_to_spouse_events": 0,
		"new_house_events": 0,
		"dual_events": 0,
		"capacity_fallback_events": 0,
		"cross_clan_moves": 0,
		"first_tick": -1,
		"first_year": -1,
		"last_tick": -1,
	}
	if sim == null:
		return stats
	var tps := maxi(sim.ticks_per_year(), 1)
	for ev_v in sim.history.events:
		var ev: Dictionary = ev_v
		var et := str(ev.get("type", ""))
		if not et.begins_with("residence_"):
			continue
		var d: Variant = ev.get("data", {})
		if not (d is Dictionary):
			continue
		var dd: Dictionary = d
		if not clan_scope.is_empty():
			var ca := int(dd.get("clan_a", -1))
			var cb := int(dd.get("clan_b", -1))
			if not clan_scope.has(ca) and not clan_scope.has(cb):
				continue
		var tick := int(ev.get("tick", 0))
		stats["total_events"] = int(stats["total_events"]) + 1
		if int(stats["first_tick"]) < 0 or tick < int(stats["first_tick"]):
			stats["first_tick"] = tick
			stats["first_year"] = tick / tps
		if tick > int(stats["last_tick"]):
			stats["last_tick"] = tick
		var moved: Variant = dd.get("moved_agent_ids", [])
		var moved_n := (moved as Array).size() if moved is Array else 0
		if moved_n > 0:
			stats["moved_events"] = int(stats["moved_events"]) + 1
			stats["moved_members"] = int(stats["moved_members"]) + moved_n
			if bool(dd.get("moved_across_clan", false)):
				stats["cross_clan_moves"] = int(stats["cross_clan_moves"]) + 1
		if et == "residence_moved" and int(dd.get("b", -1)) >= 0:
			stats["moved_to_spouse_events"] = int(stats["moved_to_spouse_events"]) + 1
		elif et == "residence_new_house":
			stats["new_house_events"] = int(stats["new_house_events"]) + 1
		elif et == "residence_dual":
			stats["dual_events"] = int(stats["dual_events"]) + 1
		elif et == "residence_capacity_fallback":
			stats["capacity_fallback_events"] = int(stats["capacity_fallback_events"]) + 1
	return stats


static func _residence_rule_distribution(sim: WorldSimulator) -> Dictionary:
	var out: Dictionary = {}
	var society := sim.society_system() if sim != null else null
	if society == null:
		return out
	for cid_v in society.clans.keys():
		var c: Clan = society.clans[cid_v]
		if not c.is_active():
			continue
		var inst := society.institution_for_clan(c.id)
		var rule := inst.residence_rule if inst != null else ""
		if not out.has(rule):
			out[rule] = {"rule": rule, "label": rule_label("residence_rule", rule), "clans": 0, "alive_members": 0}
		var d: Dictionary = out[rule]
		d["clans"] = int(d["clans"]) + 1
		var pop := 0
		for mid in c.member_ids:
			var a := sim.find_agent(int(mid))
			if a != null and a.alive:
				pop += 1
		d["alive_members"] = int(d["alive_members"]) + pop
	return out


static func _residence_stats(sim: WorldSimulator, clan_scope: Dictionary) -> Dictionary:
	var g := sim.genealogy
	var total := 0
	var same_house := 0
	var same_settlement := 0
	var different := 0
	var no_house := 0
	var cross_clan := 0
	var cross_clan_same_house := 0
	var dual_pairs := 0
	var dual_ids: Dictionary = {}
	for pair_v in current_dual_pairs(sim):
		var pair: Dictionary = pair_v
		dual_ids["%d_%d" % [int(pair["a"]), int(pair["b"])]] = true
	for edge_v in g.edges:
		var e: Dictionary = edge_v
		if str(e["type"]) != Genealogy.TYPE_PARTNERSHIP or int(e["until_tick"]) >= 0:
			continue
		var a := sim.find_agent(int(e["a"]))
		var b := sim.find_agent(int(e["b"]))
		if a == null or b == null or not a.alive or not b.alive:
			continue
		if not clan_scope.is_empty() and not (clan_scope.has(a.clan_id) or clan_scope.has(b.clan_id)):
			continue
		total += 1
		var ca := _current_clan_id(sim, a)
		var cb := _current_clan_id(sim, b)
		var is_cross := ca >= 0 and cb >= 0 and ca != cb
		if is_cross:
			cross_clan += 1
		if a.house_id >= 0 and b.house_id >= 0 and a.house_id == b.house_id:
			same_house += 1
			if is_cross:
				cross_clan_same_house += 1
		elif a.settlement_id >= 0 and b.settlement_id >= 0 and a.settlement_id == b.settlement_id:
			same_settlement += 1
		elif a.house_id < 0 or b.house_id < 0:
			no_house += 1
		else:
			different += 1
		var pair_key := "%d_%d" % [mini(a.id, b.id), maxi(a.id, b.id)]
		if dual_ids.has(pair_key):
			dual_pairs += 1
	var history := _residence_history_stats(sim, clan_scope)
	var cohabit_ratio := 0.0
	if total > 0:
		cohabit_ratio = float(same_house) / float(total)
	var result := {
		"active_couples": total,
		"same_house": same_house,
		"same_settlement_only": same_settlement,
		"different_house": different,
		"no_house": no_house,
		"cross_clan_couples": cross_clan,
		"cross_clan_same_house": cross_clan_same_house,
		"cohabit_ratio": cohabit_ratio,
		"dual_pairs": dual_pairs,
		"rule_distribution": _residence_rule_distribution(sim),
	}
	for key in history.keys():
		result[key] = history[key]
	return result


static func _clan_marriage_stats(sim: WorldSimulator, clan_id: int, marriage_stats: Dictionary, gens: Dictionary) -> Dictionary:
	if marriage_stats.is_empty():
		marriage_stats = build_marriage_stats(sim, 0, gens)
	var society := sim.society_system()
	var clan: Clan = society.clans.get(clan_id, null) if society != null else null
	var rule := ""
	if clan != null:
		rule = str(_institution_snapshot(sim, clan).get("marriage_rule", ""))
	var total := 0
	var active := 0
	var alive := 0
	var same_clan := 0
	var same_clan_active := 0
	var cross_clan := 0
	var cross_clan_active := 0
	var same_tribe := 0
	var cross_tribe := 0
	var cross_tribe_active := 0
	var unaffiliated := 0
	var violation_records: Array = []
	for rec_v in marriage_stats.get("records", []):
		var rec: Dictionary = rec_v
		var ca := int(rec["clan_a"])
		var cb := int(rec["clan_b"])
		if ca != clan_id and cb != clan_id:
			continue
		total += 1
		if bool(rec["active"]):
			active += 1
		if bool(rec["alive"]):
			alive += 1
		var is_same := ca == clan_id and cb == clan_id
		var other := cb if ca == clan_id else ca
		if is_same:
			same_clan += 1
			if bool(rec["active"]):
				same_clan_active += 1
		elif other >= 0:
			cross_clan += 1
			if bool(rec["active"]):
				cross_clan_active += 1
			var cat := str(rec["category"])
			if cat == CATEGORY_SAME_TRIBE:
				same_tribe += 1
			elif cat == CATEGORY_CROSS_TRIBE:
				cross_tribe += 1
				if bool(rec["active"]):
					cross_tribe_active += 1
		else:
			unaffiliated += 1
		if rule == KinshipInstitution.MARRIAGE_CLAN_EXOGAMY and is_same:
			violation_records.append(rec)
		elif rule == KinshipInstitution.MARRIAGE_CLAN_ENDOGAMY and not is_same:
			violation_records.append(rec)
	var denom := float(maxi(total, 1))
	return {
		"rule": rule,
		"rule_label": rule_label("marriage_rule", rule),
		"total": total,
		"active": active,
		"alive": alive,
		"same_clan": same_clan,
		"same_clan_active": same_clan_active,
		"cross_clan": cross_clan,
		"cross_clan_active": cross_clan_active,
		"same_tribe_diff_clan": same_tribe,
		"cross_tribe": cross_tribe,
		"cross_tribe_active": cross_tribe_active,
		"unaffiliated": unaffiliated,
		"same_clan_ratio": float(same_clan) / denom if total > 0 else 0.0,
		"cross_clan_ratio": float(cross_clan) / denom if total > 0 else 0.0,
		"cross_tribe_ratio": float(cross_tribe) / denom if total > 0 else 0.0,
		"violations": violation_records.size(),
		"violation_records": violation_records,
		"historical_attribution_count": int(marriage_stats.get("historical_attribution_count", 0)),
		"current_fallback_count": int(marriage_stats.get("current_fallback_count", 0)),
	}


static func _descent_stats(sim: WorldSimulator, clan: Clan, gens: Dictionary) -> Dictionary:
	var org := sim.organization_system()
	var society := sim.society_system()
	var clan_id := clan.id
	var lineage_map: Dictionary = {}
	var alive_members := 0
	for mid in clan.member_ids:
		var a := sim.find_agent(int(mid))
		if a == null or not a.alive:
			continue
		alive_members += 1
		var lid := a.lineage_id
		if lid < 0 and not a.lineage_ids.is_empty():
			lid = int(a.lineage_ids[0])
		if lid >= 0:
			lineage_map[lid] = int(lineage_map.get(lid, 0)) + 1
	var lineage_rows: Array = []
	for lid_v in lineage_map.keys():
		var lid := int(lid_v)
		var l: Lineage = org.lineages.get(lid, null) if org != null else null
		if l == null:
			continue
		var l_alive := 0
		for mid2 in l.member_ids:
			var a2 := sim.find_agent(int(mid2))
			if a2 != null and a2.alive:
				l_alive += 1
		lineage_rows.append({
			"id": lid,
			"name": l.name,
			"clan_alive": int(lineage_map[lid]),
			"lineage_alive": l_alive,
			"parent_lineage_id": l.parent_lineage_id,
			"status": l.status,
			"active": l.is_active(),
		})
	lineage_rows.sort_custom(func(x: Dictionary, y: Dictionary) -> bool:
		if int(x["clan_alive"]) != int(y["clan_alive"]):
			return int(x["clan_alive"]) > int(y["clan_alive"])
		return int(x["id"]) < int(y["id"])
	)
	var lineage_status := {"active": 0, "split": 0, "dissolved": 0, "extinct": 0, "branches": 0}
	if org != null:
		for lid_v in org.lineages.keys():
			var l2: Lineage = org.lineages[lid_v]
			if l2.status == Lineage.STATUS_SPLIT:
				lineage_status["split"] = int(lineage_status["split"]) + 1
			elif l2.status == Lineage.STATUS_DISSOLVED:
				lineage_status["dissolved"] = int(lineage_status["dissolved"]) + 1
			else:
				lineage_status["active"] = int(lineage_status["active"]) + 1
			if l2.parent_lineage_id >= 0:
				lineage_status["branches"] = int(lineage_status["branches"]) + 1
			var any_alive := false
			for mid3 in l2.member_ids:
				var a3 := sim.find_agent(int(mid3))
				if a3 != null and a3.alive:
					any_alive = true
					break
			if not any_alive:
				lineage_status["extinct"] = int(lineage_status["extinct"]) + 1
	var max_gen := 0
	for g_v in gens.values():
		max_gen = maxi(max_gen, int(g_v))
	var recent: Array = []
	for gen in range(maxi(max_gen - 2, 0), max_gen + 1):
		var cnt := 0
		var alive_c := 0
		var lin_set: Dictionary = {}
		for a_v in sim.agents:
			var a4: Agent = a_v
			if a4.clan_id != clan_id:
				continue
			if int(gens.get(a4.id, 0)) != gen:
				continue
			cnt += 1
			if a4.alive:
				alive_c += 1
			var lid4 := a4.lineage_id
			if lid4 < 0 and not a4.lineage_ids.is_empty():
				lid4 = int(a4.lineage_ids[0])
			if lid4 >= 0:
				lin_set[lid4] = true
		recent.append({"gen": gen, "members": cnt, "alive": alive_c, "lineages": lin_set.size()})
	var descent_dist: Dictionary = {}
	if society != null:
		for cid_v in society.clans.keys():
			var c: Clan = society.clans[cid_v]
			if not c.is_active():
				continue
			var eff := c.descent_rule
			if eff == "":
				var inst := society.institution_for_clan(c.id)
				eff = inst.descent_rule if inst != null else ""
			if not descent_dist.has(eff):
				descent_dist[eff] = {"rule": eff, "label": rule_label("descent_rule", eff), "clans": 0, "alive_members": 0}
			var d: Dictionary = descent_dist[eff]
			d["clans"] = int(d["clans"]) + 1
			var pop := 0
			for mid4 in c.member_ids:
				var a5 := sim.find_agent(int(mid4))
				if a5 != null and a5.alive:
					pop += 1
			d["alive_members"] = int(d["alive_members"]) + pop
	return {
		"clan_descent_rule": clan.descent_rule,
		"lineage_rows": lineage_rows,
		"lineage_status": lineage_status,
		"recent_generations": recent,
		"descent_distribution": descent_dist,
		"alive_members": alive_members,
	}


static func _membership_stats(sim: WorldSimulator, clan: Clan) -> Dictionary:
	var org := sim.organization_system()
	var lineage_names: Array = []
	for lid_v in clan.constituent_lineages:
		var l: Lineage = org.lineages.get(int(lid_v), null) if org != null else null
		if l != null:
			lineage_names.append(l.name)
	var births := 0
	var absorbed := 0
	var split_from := 0
	var split_created := 0
	var merged_into := 0
	var alliances := 0
	for ev_v in sim.history.events:
		var ev: Dictionary = ev_v
		var et := str(ev.get("type", ""))
		var d: Variant = ev.get("data", {})
		if not (d is Dictionary):
			continue
		var dd: Dictionary = d
		if et == "birth":
			var cids: Variant = dd.get("clan_ids", [])
			if int(dd.get("clan_id", -1)) == clan.id or (cids is Array and (cids as Array).has(clan.id)):
				births += 1
		elif et == "org_absorbed":
			if str(dd.get("org_type", "")) == "clan" and int(dd.get("org_id", -1)) == clan.id:
				var aids: Variant = dd.get("agent_ids", [])
				if aids is Array:
					absorbed += (aids as Array).size()
		elif et == "org_split":
			if str(dd.get("org_type", "")) == "clan":
				if int(dd.get("org_id", -1)) == clan.id:
					split_from += 1
				if str(dd.get("source_org_type", "")) == "clan" and int(dd.get("source_org_id", -1)) == clan.id:
					split_created += 1
		elif et == "org_merged":
			if int(dd.get("org_id", -1)) == clan.id or int(dd.get("source_org_id", -1)) == clan.id:
				merged_into += 1
		elif et == "org_alliance":
			if int(dd.get("clan_a", -1)) == clan.id or int(dd.get("clan_b", -1)) == clan.id:
				alliances += 1
	var alive := 0
	for mid in clan.member_ids:
		var a := sim.find_agent(int(mid))
		if a != null and a.alive:
			alive += 1
	return {
		"rule": clan.membership_rule,
		"rule_label": rule_label("membership_rule", clan.membership_rule),
		"alive_members": alive,
		"total_members": clan.member_ids.size(),
		"lineage_sources": lineage_names,
		"births": births,
		"absorbed_members": absorbed,
		"split_from": split_from,
		"split_created": split_created,
		"merged_into": merged_into,
		"alliances": alliances,
		"marriage_affects_membership": false,
		"adoption_affects_membership": false,
		"outsider_absorption": true,
	}


static func _clan_institution_stats(sim: WorldSimulator, clan_id: int, marriage_stats: Dictionary, gens: Dictionary) -> Dictionary:
	var society := sim.society_system()
	var clan: Clan = society.clans.get(clan_id, null) if society != null else null
	if clan == null:
		return {}
	var snap := _institution_snapshot(sim, clan)
	var scope: Dictionary = {clan_id: true}
	var descent := _descent_stats(sim, clan, gens)
	descent["institution_descent_rule"] = snap.get("institution_descent_rule", "")
	var residence := _residence_stats(sim, scope)
	residence["rule"] = snap.get("residence_rule", "")
	residence["rule_label"] = rule_label("residence_rule", str(residence["rule"]))
	residence["implemented"] = false
	var care := _care_stats(sim, scope)
	care["rule"] = snap.get("care_rule", "")
	care["rule_label"] = rule_label("care_rule", str(care["rule"]))
	var membership := _membership_stats(sim, clan)
	var marriage := _clan_marriage_stats(sim, clan_id, marriage_stats, gens)
	var t: Tribe = society.tribe_of_clan(clan_id) if society != null else null
	return {
		"org_type": "clan",
		"org_id": clan_id,
		"name": clan.name,
		"active": clan.is_active(),
		"status": "活跃" if clan.is_active() else "已解体",
		"tribe_id": t.id if t != null else -1,
		"tribe_name": t.name if t != null else "无部落",
		"institution": snap,
		"effective": snap,
		"implementation": IMPLEMENTATION_STATUS,
		"marriage": marriage,
		"descent": descent,
		"residence": residence,
		"care": care,
		"membership": membership,
	}


static func _tribe_institution_stats(sim: WorldSimulator, tribe_id: int, gens: Dictionary) -> Dictionary:
	var society := sim.society_system()
	var t: Tribe = society.tribes.get(tribe_id, null) if society != null else null
	if t == null:
		return {}
	var tstats := build_tribe_stats(sim, 0, gens)
	var tribes: Dictionary = tstats.get("tribes", {})
	var info: Dictionary = tribes.get(tribe_id, {})
	if info.is_empty():
		# 已解体部落也允许查看历史统计
		info = {"id": t.id, "name": t.name, "color": t.color, "status": t.status, "clan_ids": [], "clan_count": 0, "alive_population": 0, "same_tribe_marriages": 0, "same_tribe_active": 0, "cross_tribe_marriages": 0, "cross_tribe_active": 0, "clan_internal_marriages": 0, "clan_internal_active": 0, "main_affines": []}
	var member_clan_ids: Array = info.get("clan_ids", [])
	var clan_scope: Dictionary = {}
	for cid_v in member_clan_ids:
		clan_scope[int(cid_v)] = true
	var inst_dist: Dictionary = {}
	var clan_rows: Array = []
	var descent_rules: Dictionary = {}
	var lineage_sources: Dictionary = {}
	for cid_v in member_clan_ids:
		var c: Clan = society.clans.get(int(cid_v), null)
		if c == null:
			continue
		var snap := _institution_snapshot(sim, c)
		var key := str(snap.get("institution_id", ""))
		if not inst_dist.has(key):
			inst_dist[key] = {"institution_id": key, "name": str(snap.get("institution_name", key)), "clans": 0, "clan_ids": [], "descent_rules": {}}
		var entry: Dictionary = inst_dist[key]
		entry["clans"] = int(entry["clans"]) + 1
		(entry["clan_ids"] as Array).append(c.id)
		var dr := str(snap.get("descent_rule", ""))
		(entry["descent_rules"] as Dictionary)[dr] = int((entry["descent_rules"] as Dictionary).get(dr, 0)) + 1
		descent_rules[dr] = int(descent_rules.get(dr, 0)) + 1
		for lid_v in c.constituent_lineages:
			var l: Lineage = sim.organization_system().lineages.get(int(lid_v), null) if sim.organization_system() != null else null
			if l != null:
				lineage_sources[l.name] = true
		var pop := int((tstats["clans"].get(c.id, {}) as Dictionary).get("alive_population", 0))
		clan_rows.append({"id": c.id, "name": c.name, "institution_id": key, "institution_name": snap.institution_name, "descent_rule": dr, "marriage_rule": snap.marriage_rule, "alive_population": pop})
	var cats: Dictionary = tstats.get("category_totals", {})
	var total_m := int(tstats.get("total_marriages", 0))
	var same_clan_m := int(cats.get("same_clan", 0))
	var same_tribe_m := int(cats.get("same_tribe", 0))
	var cross_tribe_m := int(cats.get("cross_tribe", 0))
	var unaff_m := int(cats.get("unaffiliated", 0))
	var cross_clan_m := same_tribe_m + cross_tribe_m
	var denom := float(maxi(total_m, 1))
	var marriage := {
		"rule": "",
		"rule_label": "部落层面未设独立婚姻制度（由各氏族制度决定）",
		"total": total_m,
		"active": int(tstats.get("active_marriages", 0)),
		"alive": int(tstats.get("alive_marriages", 0)),
		"same_clan": same_clan_m,
		"same_clan_active": 0,
		"cross_clan": cross_clan_m,
		"cross_clan_active": 0,
		"same_tribe_diff_clan": same_tribe_m,
		"cross_tribe": cross_tribe_m,
		"cross_tribe_active": int(info.get("cross_tribe_active", 0)),
		"unaffiliated": unaff_m,
		"same_clan_ratio": float(same_clan_m) / denom if total_m > 0 else 0.0,
		"cross_clan_ratio": float(cross_clan_m) / denom if total_m > 0 else 0.0,
		"cross_tribe_ratio": float(cross_tribe_m) / denom if total_m > 0 else 0.0,
		"violations": 0,
		"violation_records": [],
		"historical_attribution_count": int(tstats.get("historical_attribution_count", 0)),
		"current_fallback_count": int(tstats.get("current_fallback_count", 0)),
		"note": "部落层面不设婚姻规则；违规统计按各氏族规则分别判断，请在氏族对象中查看。",
	}
	var residence := _residence_stats(sim, clan_scope)
	residence["rule"] = ""
	residence["rule_label"] = "部落层面未设独立居住制度（由各氏族制度决定）"
	residence["implemented"] = false
	var care := _care_stats(sim, clan_scope)
	care["rule"] = ""
	care["rule_label"] = "部落层面未设独立照料制度（由各氏族制度决定）"
	var lineage_names: Array = []
	for nm in lineage_sources.keys():
		lineage_names.append(str(nm))
	lineage_names.sort()
	var membership := {
		"rule": "",
		"rule_label": "由各氏族成员资格规则决定",
		"alive_members": int(info.get("alive_population", 0)),
		"total_members": int(tstats.get("unaffiliated_population", 0)) * 0,
		"lineage_sources": lineage_names,
		"births": 0,
		"absorbed_members": 0,
		"split_from": 0,
		"split_created": 0,
		"merged_into": 0,
		"alliances": 0,
		"marriage_affects_membership": false,
		"adoption_affects_membership": false,
		"outsider_absorption": true,
		"clan_count": int(info.get("clan_count", 0)),
	}
	var descent := {
		"clan_descent_rule": "",
		"institution_descent_rule": "",
		"lineage_rows": [],
		"lineage_status": {"active": 0, "split": 0, "dissolved": 0, "extinct": 0, "branches": 0},
		"recent_generations": [],
		"descent_distribution": {},
		"alive_members": int(info.get("alive_population", 0)),
		"rule": "",
		"rule_label": "由各氏族继嗣规则决定",
		"clan_distribution": descent_rules,
		"clans": clan_rows,
	}
	return {
		"org_type": "tribe",
		"org_id": tribe_id,
		"name": t.name,
		"active": t.is_active(),
		"status": "活跃" if t.is_active() else "已解体",
		"tribe_id": t.id,
		"tribe_name": t.name,
		"institution": {
			"institution_id": "",
			"institution_name": "无部落级统一制度",
			"partnership_system": "",
			"max_active_partnerships": 0,
			"descent_rule": "",
			"residence_rule": "",
			"marriage_rule": "",
			"social_parent_rule": "",
			"care_rule": "",
			"inheritance_rule": "",
			"membership_rule": "",
			"institution_distribution": inst_dist,
		},
		"effective": {
			"institution_id": "",
			"institution_name": "无部落级统一制度",
			"partnership_system": "",
			"max_active_partnerships": 0,
			"descent_rule": "",
			"residence_rule": "",
			"marriage_rule": "",
			"social_parent_rule": "",
			"care_rule": "",
			"inheritance_rule": "",
			"membership_rule": "",
			"institution_distribution": inst_dist,
		},
		"implementation": IMPLEMENTATION_STATUS,
		"marriage": marriage,
		"descent": descent,
		"residence": residence,
		"care": care,
		"membership": membership,
		"clan_rows": clan_rows,
		"institution_distribution": inst_dist,
	}


## 社会制度统计入口：org_type = "clan" / "tribe"。只读，不修改任何底层数据。
static func build_institution_stats(sim: WorldSimulator, org_type: String = "clan", org_id: int = -1, marriage_stats: Dictionary = {}) -> Dictionary:
	if sim == null:
		return {}
	var gens := compute_generations(sim)
	if org_type == "tribe":
		return _tribe_institution_stats(sim, org_id, gens)
	return _clan_institution_stats(sim, org_id, marriage_stats, gens)


## 制度比较：两个氏族或两个部落的左右对照行。
static func build_institution_comparison(sim: WorldSimulator, org_type: String, id_a: int, id_b: int, stats_a: Dictionary = {}, stats_b: Dictionary = {}) -> Dictionary:
	if stats_a.is_empty():
		stats_a = build_institution_stats(sim, org_type, id_a)
	if stats_b.is_empty():
		stats_b = build_institution_stats(sim, org_type, id_b)
	var rows: Array = []
	var a := stats_a
	var b := stats_b
	var ea: Dictionary = a.get("effective", {})
	var eb: Dictionary = b.get("effective", {})
	var ma: Dictionary = a.get("marriage", {})
	var mb: Dictionary = b.get("marriage", {})
	var da: Dictionary = a.get("descent", {})
	var db: Dictionary = b.get("descent", {})
	var ra: Dictionary = a.get("residence", {})
	var rb: Dictionary = b.get("residence", {})
	var ca: Dictionary = a.get("care", {})
	var cb: Dictionary = b.get("care", {})
	var sa: Dictionary = a.get("membership", {})
	var sb: Dictionary = b.get("membership", {})
	# 1. 亲属制度 / 继嗣
	var inst_a := str(ea.get("institution_name", ""))
	var inst_b := str(eb.get("institution_name", ""))
	if org_type == "tribe":
		inst_a = _institution_dist_text(a)
		inst_b = _institution_dist_text(b)
	rows.append(_compare_row("institution", "亲属制度", inst_a, inst_b))
	# 2. 婚姻制度
	var marry_a := "%s · 伴侣上限 %s · 婚配：%s" % [rule_label("partnership_system", str(ea.get("partnership_system", ""))), str(ea.get("max_active_partnerships", "")), rule_label("marriage_rule", str(ea.get("marriage_rule", "")))]
	var marry_b := "%s · 伴侣上限 %s · 婚配：%s" % [rule_label("partnership_system", str(eb.get("partnership_system", ""))), str(eb.get("max_active_partnerships", "")), rule_label("marriage_rule", str(eb.get("marriage_rule", "")))]
	if org_type == "tribe":
		marry_a = "由氏族制度决定（%s）" % _institution_dist_text(a)
		marry_b = "由氏族制度决定（%s）" % _institution_dist_text(b)
	rows.append(_compare_row("marriage_rule", "婚姻制度", marry_a, marry_b))
	# 3. 继嗣
	var desc_a := str(da.get("rule_label", rule_label("descent_rule", str(ea.get("descent_rule", "")))))
	var desc_b := str(db.get("rule_label", rule_label("descent_rule", str(eb.get("descent_rule", "")))))
	if org_type == "clan":
		desc_a = "%s（氏族规则：%s）" % [rule_label("descent_rule", str(ea.get("descent_rule", ""))), rule_label("descent_rule", str(da.get("clan_descent_rule", "")))]
		desc_b = "%s（氏族规则：%s）" % [rule_label("descent_rule", str(eb.get("descent_rule", ""))), rule_label("descent_rule", str(db.get("clan_descent_rule", "")))]
	rows.append(_compare_row("descent_rule", "继嗣制度", desc_a, desc_b))
	# 4. 居住
	var res_a := "%s · 同住 %d/%d 对 · 双居 %d 对 · 迁居事件 %d" % [str(ra.get("rule_label", "")), int(ra.get("same_house", 0)), int(ra.get("active_couples", 0)), int(ra.get("dual_pairs", 0)), int(ra.get("moved_events", 0))]
	var res_b := "%s · 同住 %d/%d 对 · 双居 %d 对 · 迁居事件 %d" % [str(rb.get("rule_label", "")), int(rb.get("same_house", 0)), int(rb.get("active_couples", 0)), int(rb.get("dual_pairs", 0)), int(rb.get("moved_events", 0))]
	rows.append(_compare_row("residence_rule", "婚后居住", res_a, res_b))
	# 5. 照料
	var care_a := "%s · 有照料者儿童 %d · 平均 %.1f 人 · 非生物照料 %d%% · 收养 %d" % [str(ca.get("rule_label", "")), int(ca.get("children_with_caregivers", 0)), float(ca.get("avg_caregivers", 0.0)), int(round(float(ca.get("non_bio_share", 0.0)) * 100.0)), int(ca.get("adopted_children", 0))]
	var care_b := "%s · 有照料者儿童 %d · 平均 %.1f 人 · 非生物照料 %d%% · 收养 %d" % [str(cb.get("rule_label", "")), int(cb.get("children_with_caregivers", 0)), float(cb.get("avg_caregivers", 0.0)), int(round(float(cb.get("non_bio_share", 0.0)) * 100.0)), int(cb.get("adopted_children", 0))]
	rows.append(_compare_row("care_rule", "照料结构", care_a, care_b))
	# 6. 成员资格
	var mem_a := "%s · 存活 %d / 成员 %d · 世系来源 %d" % [str(sa.get("rule_label", "")), int(sa.get("alive_members", 0)), int(sa.get("total_members", 0)), (sa.get("lineage_sources", []) as Array).size()]
	var mem_b := "%s · 存活 %d / 成员 %d · 世系来源 %d" % [str(sb.get("rule_label", "")), int(sb.get("alive_members", 0)), int(sb.get("total_members", 0)), (sb.get("lineage_sources", []) as Array).size()]
	if org_type == "tribe":
		mem_a = "由氏族决定 · 存活 %d · 氏族 %d 个" % [int(sa.get("alive_members", 0)), int(sa.get("clan_count", 0))]
		mem_b = "由氏族决定 · 存活 %d · 氏族 %d 个" % [int(sb.get("alive_members", 0)), int(sb.get("clan_count", 0))]
	rows.append(_compare_row("membership_rule", "成员资格", mem_a, mem_b))
	# 7. 实际婚姻统计
	var ms_a := "历史 %d · 有效 %d · 同氏族 %.0f%% · 跨氏族 %.0f%% · 跨部落 %.0f%% · 违规 %d" % [int(ma.get("total", 0)), int(ma.get("active", 0)), float(ma.get("same_clan_ratio", 0.0)) * 100.0, float(ma.get("cross_clan_ratio", 0.0)) * 100.0, float(ma.get("cross_tribe_ratio", 0.0)) * 100.0, int(ma.get("violations", 0))]
	var ms_b := "历史 %d · 有效 %d · 同氏族 %.0f%% · 跨氏族 %.0f%% · 跨部落 %.0f%% · 违规 %d" % [int(mb.get("total", 0)), int(mb.get("active", 0)), float(mb.get("same_clan_ratio", 0.0)) * 100.0, float(mb.get("cross_clan_ratio", 0.0)) * 100.0, float(mb.get("cross_tribe_ratio", 0.0)) * 100.0, int(mb.get("violations", 0))]
	rows.append(_compare_row("marriage_stats", "实际婚姻", ms_a, ms_b))
	return {"org_type": org_type, "a": stats_a, "b": stats_b, "rows": rows}


static func _institution_dist_text(st: Dictionary) -> String:
	var dist: Dictionary = st.get("institution_distribution", {})
	if dist.is_empty():
		return "无成员氏族"
	var parts: Array[String] = []
	var keys: Array = dist.keys()
	keys.sort()
	for key_v in keys:
		var d: Dictionary = dist[key_v]
		parts.append("%s×%d" % [str(d.get("name", key_v)), int(d.get("clans", 0))])
	return "、".join(parts)


static func _compare_row(key: String, label: String, a_text: String, b_text: String) -> Dictionary:
	return {"key": key, "label": label, "a": a_text, "b": b_text, "same": a_text == b_text}


static func _institution_name(society: SocietySystem, inst_id: String) -> String:
	if society != null and society.institutions.has(inst_id):
		return (society.institutions[inst_id] as KinshipInstitution).name
	return inst_id if inst_id != "" else "未记录"


## 制度变化历史：从 WorldHistory 事件读取，不根据当前状态反推过去。
static func build_institution_history(sim: WorldSimulator, org_type: String = "clan", org_id: int = -1) -> Array:
	var entries: Array = []
	if sim == null:
		return entries
	var society := sim.society_system()
	var tps := maxi(sim.ticks_per_year(), 1)
	var clan_scope: Dictionary = {}
	var tribe_obj: Tribe = null
	if org_type == "clan":
		clan_scope[org_id] = true
	elif society != null:
		tribe_obj = society.tribes.get(org_id, null)
		if tribe_obj != null:
			for cid in tribe_obj.clan_ids:
				clan_scope[int(cid)] = true
	var fields := ["partnership_system", "max_active_partnerships", "descent_rule", "residence_rule", "marriage_rule", "social_parent_rule", "care_rule", "inheritance_rule"]
	for ev_v in sim.history.events:
		var ev: Dictionary = ev_v
		var et := str(ev.get("type", ""))
		var d: Variant = ev.get("data", {})
		if not (d is Dictionary):
			continue
		var dd: Dictionary = d
		var tick := int(ev.get("tick", 0))
		var year := tick / tps
		var source := str(ev.get("source", WorldHistory.SOURCE_NATURAL))
		var player := source == WorldHistory.SOURCE_PLAYER
		var ev_id := int(ev.get("id", 0))
		if et == "clan_institution_changed":
			var cid := int(dd.get("clan_id", -1))
			if not clan_scope.has(cid):
				continue
			var clan: Clan = society.clans.get(cid, null) if society != null else null
			var cname := clan.name if clan != null else "氏族 #%d" % cid
			var old_id := str(dd.get("old_institution_id", ""))
			var new_id := str(dd.get("institution_id", ""))
			var old_inst: KinshipInstitution = society.institutions.get(old_id, null) if society != null else null
			var new_inst: KinshipInstitution = society.institutions.get(new_id, null) if society != null else null
			var old_rules: Dictionary = dd.get("old_rules", {}) if dd.get("old_rules", {}) is Dictionary else {}
			var new_rules: Dictionary = dd.get("new_rules", {}) if dd.get("new_rules", {}) is Dictionary else {}
			var added := 0
			for field in fields:
				var ov: Variant = old_rules.get(field, _inst_field(old_inst, field))
				var nv: Variant = new_rules.get(field, _inst_field(new_inst, field))
				if old_rules.is_empty() and new_rules.is_empty():
					ov = _inst_field(old_inst, field)
					nv = _inst_field(new_inst, field)
				if str(ov) == str(nv):
					continue
				added += 1
				entries.append({
					"tick": tick, "year": year, "org_type": "clan", "org_id": cid, "org_name": cname,
					"dimension": field, "dimension_label": dimension_label(field),
					"old_value": str(ov), "new_value": str(nv),
					"old_text": _rule_display(field, str(ov)), "new_text": _rule_display(field, str(nv)),
					"source": source, "player": player, "kind": "institution_changed",
					"event_type": et, "event_id": ev_id,
					"description": "亲属制度由「%s」改为「%s」" % [_institution_name(society, old_id), _institution_name(society, new_id)],
				})
			if added == 0:
				entries.append({
					"tick": tick, "year": year, "org_type": "clan", "org_id": cid, "org_name": cname,
					"dimension": "institution", "dimension_label": dimension_label("institution"),
					"old_value": old_id, "new_value": new_id,
					"old_text": _institution_name(society, old_id), "new_text": _institution_name(society, new_id),
					"source": source, "player": player, "kind": "institution_changed",
					"event_type": et, "event_id": ev_id,
					"description": "亲属制度由「%s」改为「%s」" % [_institution_name(society, old_id), _institution_name(society, new_id)],
				})
		elif et == "org_rule_changed":
			var cid2 := int(dd.get("clan_id", dd.get("org_id", -1)))
			if not clan_scope.has(cid2):
				continue
			var clan2: Clan = society.clans.get(cid2, null) if society != null else null
			var cname2 := clan2.name if clan2 != null else "氏族 #%d" % cid2
			var rule := str(dd.get("rule", ""))
			var old_v := str(dd.get("old_value", "")) if dd.has("old_value") else ""
			var new_v := str(dd.get("value", ""))
			entries.append({
				"tick": tick, "year": year, "org_type": "clan", "org_id": cid2, "org_name": cname2,
				"dimension": rule, "dimension_label": dimension_label(rule),
				"old_value": old_v, "new_value": new_v,
				"old_text": _rule_display(rule, old_v) if old_v != "" else "未记录",
				"new_text": _rule_display(rule, new_v),
				"source": source, "player": player, "kind": "rule_changed",
				"event_type": et, "event_id": ev_id,
				"description": "规则修改",
			})
		elif et == "org_split":
			var new_type := str(dd.get("org_type", ""))
			var new_id2 := int(dd.get("org_id", -1))
			var src_type := str(dd.get("source_org_type", new_type))
			var src_id := int(dd.get("source_org_id", -1))
			var relevant := false
			if org_type == "clan":
				relevant = new_type == "clan" and (clan_scope.has(new_id2) or clan_scope.has(src_id))
			else:
				relevant = (new_type == "tribe" and (new_id2 == org_id or src_id == org_id)) or (new_type == "clan" and (clan_scope.has(new_id2) or clan_scope.has(src_id)))
			if not relevant:
				continue
			var new_name := _org_name_by_id(society, new_type, new_id2)
			var src_name := _org_name_by_id(society, src_type, src_id)
			var inher_inst := str(dd.get("institution_id", ""))
			var old_txt := src_name
			var new_txt := "%s（继承制度：%s）" % [new_name, _institution_name(society, inher_inst) if inher_inst != "" else "未记录"]
			if new_type == "tribe":
				old_txt = src_name
				new_txt = new_name
			entries.append({
				"tick": tick, "year": year, "org_type": new_type, "org_id": new_id2, "org_name": new_name,
				"dimension": "organization" if new_type == "tribe" or inher_inst == "" else "institution",
				"dimension_label": dimension_label("organization") if new_type == "tribe" or inher_inst == "" else dimension_label("institution"),
				"old_value": str(src_id), "new_value": str(new_id2),
				"old_text": old_txt, "new_text": new_txt,
				"source": source, "player": player, "kind": "split",
				"event_type": et, "event_id": ev_id,
				"description": "组织分裂：%s 分裂出 %s" % [src_name, new_name],
			})
		elif et == "clan_formed":
			var cid3 := int(dd.get("clan_id", dd.get("org_id", -1)))
			if org_type != "clan" or not clan_scope.has(cid3):
				continue
			var inst_id := str(dd.get("institution_id", ""))
			entries.append({
				"tick": tick, "year": year, "org_type": "clan", "org_id": cid3, "org_name": _org_name_by_id(society, "clan", cid3),
				"dimension": "institution", "dimension_label": dimension_label("institution"),
				"old_value": "", "new_value": inst_id,
				"old_text": "—", "new_text": _institution_name(society, inst_id) if inst_id != "" else "未记录",
				"source": source, "player": player, "kind": "formed",
				"event_type": et, "event_id": ev_id,
				"description": "氏族形成，采用制度：%s" % (_institution_name(society, inst_id) if inst_id != "" else "未记录"),
			})
		elif et == "tribe_formed":
			var tid := int(dd.get("tribe_id", dd.get("org_id", -1)))
			var cids: Variant = dd.get("clan_ids", [])
			var relevant2 := false
			if org_type == "tribe":
				relevant2 = tid == org_id
			elif cids is Array:
				for c_v in (cids as Array):
					if clan_scope.has(int(c_v)):
						relevant2 = true
						break
			if not relevant2:
				continue
			entries.append({
				"tick": tick, "year": year, "org_type": "tribe", "org_id": tid, "org_name": _org_name_by_id(society, "tribe", tid),
				"dimension": "organization", "dimension_label": dimension_label("organization"),
				"old_value": "", "new_value": str(tid),
				"old_text": "多个氏族", "new_text": _org_name_by_id(society, "tribe", tid),
				"source": source, "player": player, "kind": "union",
				"event_type": et, "event_id": ev_id,
				"description": "多个氏族联合形成部落",
			})
		elif et == "org_merged":
			var m_type := str(dd.get("org_type", ""))
			var m_id := int(dd.get("org_id", -1))
			var s_type := str(dd.get("source_org_type", ""))
			var s_id := int(dd.get("source_org_id", -1))
			var relevant3 := false
			if org_type == "tribe":
				relevant3 = (m_type == "tribe" and (m_id == org_id or s_id == org_id)) or (m_type == "clan" and (clan_scope.has(m_id) or clan_scope.has(s_id)))
			else:
				relevant3 = m_type == "clan" and (clan_scope.has(m_id) or clan_scope.has(s_id))
			if not relevant3:
				continue
			entries.append({
				"tick": tick, "year": year, "org_type": m_type, "org_id": m_id, "org_name": _org_name_by_id(society, m_type, m_id),
				"dimension": "organization", "dimension_label": dimension_label("organization"),
				"old_value": str(s_id), "new_value": str(m_id),
				"old_text": _org_name_by_id(society, s_type, s_id), "new_text": _org_name_by_id(society, m_type, m_id),
				"source": source, "player": player, "kind": "merge",
				"event_type": et, "event_id": ev_id,
				"description": "组织合并：%s 并入 %s" % [_org_name_by_id(society, s_type, s_id), _org_name_by_id(society, m_type, m_id)],
			})
		elif et == "org_absorbed":
			var cid4 := int(dd.get("clan_id", dd.get("org_id", -1)))
			if not clan_scope.has(cid4):
				continue
			var aids2: Variant = dd.get("agent_ids", [])
			var n := (aids2 as Array).size() if aids2 is Array else 0
			entries.append({
				"tick": tick, "year": year, "org_type": "clan", "org_id": cid4, "org_name": _org_name_by_id(society, "clan", cid4),
				"dimension": "membership_rule", "dimension_label": dimension_label("membership_rule"),
				"old_value": "", "new_value": str(n),
				"old_text": "外来人口", "new_text": "吸纳 %d 名新成员" % n,
				"source": source, "player": player, "kind": "absorption",
				"event_type": et, "event_id": ev_id,
				"description": "组织吸纳新成员",
			})
		elif et == "org_dissolved":
			var d_type := str(dd.get("org_type", ""))
			var d_id := int(dd.get("org_id", -1))
			var relevant4 := false
			if org_type == "tribe":
				relevant4 = d_type == "tribe" and d_id == org_id
			else:
				relevant4 = d_type == "clan" and d_id == org_id
			if not relevant4:
				continue
			entries.append({
				"tick": tick, "year": year, "org_type": d_type, "org_id": d_id, "org_name": _org_name_by_id(society, d_type, d_id),
				"dimension": "organization", "dimension_label": dimension_label("organization"),
				"old_value": "active", "new_value": "dissolved",
				"old_text": "存续", "new_text": "已解体",
				"source": source, "player": player, "kind": "dissolved",
				"event_type": et, "event_id": ev_id,
				"description": "组织解体",
			})
	entries.sort_custom(func(x: Dictionary, y: Dictionary) -> bool:
		if int(x["tick"]) != int(y["tick"]):
			return int(x["tick"]) > int(y["tick"])
		return int(x["event_id"]) > int(y["event_id"])
	)
	return entries


static func _org_name_by_id(society: SocietySystem, org_type: String, org_id: int) -> String:
	if society == null:
		return "%s #%d" % [org_type, org_id]
	if org_type == "clan":
		var c: Clan = society.clans.get(org_id, null)
		return c.name if c != null else "氏族 #%d" % org_id
	if org_type == "tribe":
		var t: Tribe = society.tribes.get(org_id, null)
		return t.name if t != null else "部落 #%d" % org_id
	return "%s #%d" % [org_type, org_id]
