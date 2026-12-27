class_name CivilizationArchive
extends RefCounted
## 文明结算档案：只读分析 WorldSimulator 的既有数据（Genealogy、WorldHistory、Agent 与组织），
## 生成亲属制度史统计、历史时间轴、代表性人物/亲属网络与「爱」主题终章文案。
## 不修改任何模拟数据，也不重新生成亲属关系。

const FORM_ORDER: Array[String] = ["monogamy", "polygyny", "polyandry", "group_marriage"]
const FORM_LABELS := {
	"monogamy": "一夫一妻制",
	"polygyny": "一夫多妻制",
	"polyandry": "一妻多夫制",
	"group_marriage": "群婚制",
	"polygamy": "双方多配偶",
}
const DESCENT_LABELS := {
	"patrilineal": "父系继嗣",
	"matrilineal": "母系继嗣",
	"bilateral": "双边继嗣",
	"ambilineal": "双可继嗣",
}
const CARE_LABELS := {
	"childcare": "幼童照料",
	"eldercare": "长者照料",
	"sickcare": "病患照料",
}
const CATEGORY_LABELS := {
	"founding": "创世",
	"marriage": "婚姻",
	"group_marriage": "群婚",
	"birth": "出生",
	"adoption": "收养",
	"step": "继亲",
	"institution": "制度",
	"lineage": "世系",
	"clan": "氏族",
	"tribe": "部落",
	"split": "分裂",
	"merge": "联合",
	"dissolve": "解体",
}

var sim: WorldSimulator = null
var mode: String = "manual"
var tps: int = 20
var _ancestor_cache: Dictionary = {}
var _birth_children_adj: Dictionary = {}
var _kin_neighbors: Dictionary = {}
var _events_by_id: Dictionary = {}
var _partnership_event_lookup: Dictionary = {}
var _snapshot_cache: Dictionary = {}


static func build(simulator: WorldSimulator, settlement_mode: String = "manual") -> Dictionary:
	var archive := CivilizationArchive.new()
	archive.sim = simulator
	archive.mode = "extinct" if settlement_mode == "extinct" else "manual"
	archive.tps = maxi(simulator.ticks_per_year(), 1) if simulator != null else 20
	return archive._build()


func _build() -> Dictionary:
	if sim == null:
		return {}
	_build_event_index()
	_build_birth_adjacency()
	_build_kin_neighbors()
	var summary := _build_summary()
	var marriage := _build_marriage()
	var descent := _build_descent()
	var care := _build_care()
	var boundaries := _build_boundaries()
	var networks := _build_networks(descent)
	var people := _build_people()
	var timeline := _build_timeline()
	var finale := _build_finale(summary, marriage, descent, care, boundaries)
	var methodology := _build_methodology()
	return {
		"mode": mode,
		"extinct": sim.alive_count() <= 0,
		"title": "一个文明的终章" if sim.alive_count() <= 0 else "一段文明史的回顾",
		"summary": summary,
		"marriage": marriage,
		"descent": descent,
		"care": care,
		"boundaries": boundaries,
		"networks": networks,
		"people": people,
		"timeline": timeline,
		"finale": finale,
		"methodology": methodology,
	}


# ============ 基础工具 ============

func _year(tick: int) -> int:
	return maxi(tick, 0) / maxi(tps, 1)


func _years_between(from_tick: int, to_tick: int) -> float:
	return float(maxi(to_tick - from_tick, 0)) / float(maxi(tps, 1))


func _round1(v: float) -> float:
	return round(v * 10.0) / 10.0


func _name_of(agent_id: int) -> String:
	var a := sim.find_agent(agent_id)
	return a.display_name() if a != null else "一位居民"


func _clan_name(clan_id: int) -> String:
	if clan_id < 0 or sim.society_system() == null:
		return "无氏族"
	var c: Clan = sim.society_system().clans.get(clan_id, null)
	return c.name if c != null else "氏族 #%d" % clan_id


func _tribe_name(tribe_id: int) -> String:
	if tribe_id < 0 or sim.society_system() == null:
		return "无部落"
	var t: Tribe = sim.society_system().tribes.get(tribe_id, null)
	return t.name if t != null else "部落 #%d" % tribe_id


func _lineage_name(lineage_id: int) -> String:
	var org := sim.organization_system()
	if org == null:
		return "世系 #%d" % lineage_id
	var l: Lineage = org.lineages.get(lineage_id, null)
	return l.name if l != null else "世系 #%d" % lineage_id


func _build_event_index() -> void:
	_events_by_id.clear()
	_partnership_event_lookup.clear()
	for ev_v in sim.history.events:
		var ev: Dictionary = ev_v
		_events_by_id[int(ev.get("id", -1))] = ev
		if str(ev.get("type", "")) == "partnership_formed":
			var data: Dictionary = ev.get("data", {}) if ev.get("data", {}) is Dictionary else {}
			var a := int(data.get("a", -1))
			var b := int(data.get("b", -1))
			if a >= 0 and b >= 0:
				_partnership_event_lookup[_pair_tick_key(a, b, int(ev.get("tick", 0)))] = data


func _pair_tick_key(a: int, b: int, tick: int) -> String:
	return "%d-%d@%d" % [mini(a, b), maxi(a, b), tick]


func _build_birth_adjacency() -> void:
	_birth_children_adj.clear()
	for edge_v in sim.genealogy.edges:
		var e: Dictionary = edge_v
		var etype := str(e.get("type", ""))
		if etype != Genealogy.TYPE_PARENT_BIOLOGICAL and etype != Genealogy.TYPE_PARENT_SOCIAL:
			continue
		var parent_id := int(e.get("a", -1))
		var child_id := int(e.get("b", -1))
		if not _birth_children_adj.has(parent_id):
			_birth_children_adj[parent_id] = []
		(_birth_children_adj[parent_id] as Array).append(child_id)


func _build_kin_neighbors() -> void:
	_kin_neighbors.clear()
	for edge_v in sim.genealogy.edges:
		var e: Dictionary = edge_v
		var etype := str(e.get("type", ""))
		if etype == Genealogy.TYPE_PARENT_BIOLOGICAL or etype == Genealogy.TYPE_PARENT_SOCIAL:
			var a := int(e.get("a", -1))
			var b := int(e.get("b", -1))
			_add_neighbor(a, b)
			_add_neighbor(b, a)
		elif etype == Genealogy.TYPE_PARTNERSHIP:
			var a2 := int(e.get("a", -1))
			var b2 := int(e.get("b", -1))
			_add_neighbor(a2, b2)
			_add_neighbor(b2, a2)


func _add_neighbor(a: int, b: int) -> void:
	if a < 0 or b < 0:
		return
	if not _kin_neighbors.has(a):
		_kin_neighbors[a] = {}
	(_kin_neighbors[a] as Dictionary)[b] = true
	if not _kin_neighbors.has(b):
		_kin_neighbors[b] = {}
	(_kin_neighbors[b] as Dictionary)[a] = true


func _kin_degree(agent_id: int) -> int:
	if not _kin_neighbors.has(agent_id):
		return 0
	return (_kin_neighbors[agent_id] as Dictionary).size()


## 以某人出发的关系总数（含照料关系与兄弟姐妹等直接亲属，按去重后的个体计数）。
func _kin_relation_count(agent_id: int) -> int:
	var seen: Dictionary = {}
	var g := sim.genealogy
	for pid in g.parents(agent_id):
		seen[int(pid)] = true
	for cid in g.children(agent_id, true):
		seen[int(cid)] = true
	for pid2 in g.partnerships(agent_id, true):
		seen[int(pid2)] = true
	for sib in g.siblings(agent_id, "any"):
		seen[int(sib)] = true
	for cg in g.caregivers(agent_id, false):
		seen[int(cg)] = true
	for dep in g.dependents(agent_id, false):
		seen[int(dep)] = true
	seen.erase(agent_id)
	return seen.size()


## 生物祖先深度表（含自己 depth=0），用于近亲婚配距离计算。
func _bio_ancestor_depths(agent_id: int) -> Dictionary:
	if _ancestor_cache.has(agent_id):
		return _ancestor_cache[agent_id]
	var depths: Dictionary = {agent_id: 0}
	var frontier: Array = [agent_id]
	var depth := 0
	while not frontier.is_empty() and depth < 8:
		depth += 1
		var next: Array = []
		for node_v in frontier:
			var node := int(node_v)
			for pid in sim.genealogy.biological_parents(node):
				if depths.has(int(pid)):
					continue
				depths[int(pid)] = depth
				next.append(int(pid))
		frontier = next
	_ancestor_cache[agent_id] = depths
	return depths


## 两人之间经由生物共同祖先的最小血缘距离；无共同祖先返回 -1。
func _blood_distance(a: int, b: int) -> int:
	if a == b:
		return 0
	var da := _bio_ancestor_depths(a)
	var db := _bio_ancestor_depths(b)
	var best := -1
	for anc_v in da.keys():
		var anc := int(anc_v)
		if not db.has(anc):
			continue
		var dist := int(da[anc]) + int(db[anc])
		if best < 0 or dist < best:
			best = dist
	return best


func _max_generation_depth() -> int:
	# 沿亲子边（生物+社会）计算最长代际链：无父母者为第 1 代
	var memo: Dictionary = {}
	var ids: Array = []
	for a_v in sim.agents:
		ids.append((a_v as Agent).id)
	for id_v in ids:
		_gen_depth(int(id_v), memo)
	var best := 0
	for k in memo.keys():
		best = maxi(best, int(memo[k]))
	return maxi(best, 1 if not sim.agents.is_empty() else 0)


func _gen_depth(agent_id: int, memo: Dictionary) -> int:
	if memo.has(agent_id):
		return int(memo[agent_id])
	memo[agent_id] = 1
	var ps := sim.genealogy.parents(agent_id)
	var best := 1
	for pid in ps:
		best = maxi(best, _gen_depth(int(pid), memo) + 1)
	memo[agent_id] = best
	return best


func _descendant_depth(start_id: int) -> int:
	if start_id < 0:
		return 0
	var visited: Dictionary = {start_id: true}
	var frontier: Array = [start_id]
	var depth := 0
	while not frontier.is_empty() and depth < 64:
		var next: Array = []
		for node_v in frontier:
			var kids: Array = _birth_children_adj.get(int(node_v), [])
			for cid_v in kids:
				var cid := int(cid_v)
				if visited.has(cid):
					continue
				visited[cid] = true
				next.append(cid)
		if next.is_empty():
			break
		depth += 1
		frontier = next
	return depth


func _partnership_edges() -> Array:
	var out: Array = []
	for edge_v in sim.genealogy.edges:
		var e: Dictionary = edge_v
		if str(e.get("type", "")) == Genealogy.TYPE_PARTNERSHIP:
			out.append(e)
	return out


# ============ 总览 ============

func _build_summary() -> Dictionary:
	var agents := sim.agents
	var alive := sim.alive_count()
	var initial_count := 0
	var born_count := 0
	var death_count := 0
	var peak := 0
	var events: Array = []
	for a_v in agents:
		var a: Agent = a_v
		if a.birth_tick < 0:
			initial_count += 1
		else:
			born_count += 1
		if not a.alive:
			death_count += 1
		# 出生 +1
		if a.birth_tick > 0:
			events.append({"tick": a.birth_tick, "delta": 1, "kind": 0})
		# 死亡 -1
		if not a.alive and a.death_tick > 0:
			events.append({"tick": a.death_tick, "delta": -1, "kind": 1})
	events.sort_custom(func(x: Dictionary, y: Dictionary) -> bool:
		if int(x["tick"]) != int(y["tick"]):
			return int(x["tick"]) < int(y["tick"])
		return int(x["kind"]) < int(y["kind"])
	)
	var start_alive := 0
	for a_v2 in agents:
		var a2: Agent = a_v2
		if a2.birth_tick <= 0 and (a2.alive or a2.death_tick > 0):
			start_alive += 1
	var cur := start_alive
	peak = cur
	for ev_v in events:
		var ev: Dictionary = ev_v
		cur += int(ev["delta"])
		if cur > peak:
			peak = cur
	var society := sim.society_system()
	var org := sim.organization_system()
	var clans_total := society.clans.size() if society != null else 0
	var clans_active := 0
	if society != null:
		for cid_v in society.clans.keys():
			if (society.clans[cid_v] as Clan).is_active():
				clans_active += 1
	var tribes_total := society.tribes.size() if society != null else 0
	var tribes_active := 0
	if society != null:
		for tid_v in society.tribes.keys():
			if (society.tribes[tid_v] as Tribe).is_active():
				tribes_active += 1
	var lineages_total := org.lineages.size() if org != null else 0
	var lineages_active := 0
	if org != null:
		for lid_v in org.lineages.keys():
			if (org.lineages[lid_v] as Lineage).is_active():
				lineages_active += 1
	var env_name := sim.environment_id
	var env := DataManager.get_environment(sim.environment_id)
	if not env.is_empty():
		env_name = str(env.get("name", sim.environment_id))
	var out := {
		"years": sim.year(),
		"ticks": sim.tick,
		"alive": alive,
		"initial_population": initial_count,
		"total_born": born_count,
		"total_deaths": death_count,
		"historical_population": agents.size(),
		"peak_population": peak,
		"generations": _max_generation_depth(),
		"clans_total": clans_total,
		"clans_active": clans_active,
		"tribes_total": tribes_total,
		"tribes_active": tribes_active,
		"lineages_total": lineages_total,
		"lineages_active": lineages_active,
		"families_total": sim.families.size(),
		"environment_name": env_name,
		"evolution_mode": sim.evolution_mode_label(),
		"death_causes": {},
	}
	var causes: Dictionary = {}
	for a_v3 in agents:
		var a3: Agent = a_v3
		if a3.alive:
			continue
		var cause := a3.death_cause if a3.death_cause != "" else "unknown"
		causes[cause] = int(causes.get(cause, 0)) + 1
	out["death_causes"] = causes
	# 最后一位居民（人口归零时）
	if alive <= 0 and not agents.is_empty():
		var last: Agent = null
		for a_v4 in agents:
			var a4: Agent = a_v4
			if last == null or a4.death_tick > last.death_tick or (a4.death_tick == last.death_tick and a4.id < last.id):
				last = a4
		if last != null:
			out["last_survivor"] = _person_brief(last.id)
			var last_clan: Clan = null
			if society != null:
				for cid_v2 in society.clans.keys():
					var c: Clan = society.clans[cid_v2]
					if last_clan == null or c.dissolved_tick > last_clan.dissolved_tick:
						last_clan = c
			if last_clan != null:
				out["last_clan_name"] = last_clan.name
				out["last_clan_dissolved_year"] = _year(last_clan.dissolved_tick) if last_clan.dissolved_tick >= 0 else -1
			var last_tribe: Tribe = null
			if society != null:
				for tid_v2 in society.tribes.keys():
					var t: Tribe = society.tribes[tid_v2]
					if last_tribe == null or t.dissolved_tick > last_tribe.dissolved_tick:
						last_tribe = t
			if last_tribe != null:
				out["last_tribe_name"] = last_tribe.name
				out["last_tribe_dissolved_year"] = _year(last_tribe.dissolved_tick) if last_tribe.dissolved_tick >= 0 else -1
	else:
		out["last_survivor"] = {}
	return out


func _person_brief(agent_id: int) -> Dictionary:
	var a := sim.find_agent(agent_id)
	if a == null:
		return {"id": agent_id, "name": "一位居民", "life_text": "", "age_years": 0, "alive": false, "birth_tick": 0, "death_tick": -1}
	return {
		"id": a.id,
		"name": a.display_name(),
		"sex": a.sex,
		"alive": a.alive,
		"birth_tick": a.birth_tick,
		"death_tick": a.death_tick,
		"birth_year": _year(a.birth_tick) if a.birth_tick >= 0 else -1,
		"death_year": _year(a.death_tick) if a.death_tick >= 0 else -1,
		"age_years": _round1(_lifespan_years(a)),
		"life_text": _life_text(a),
	}


func _lifespan_years(a: Agent) -> float:
	var end_tick := a.death_tick if not a.alive and a.death_tick >= 0 else sim.tick
	return _years_between(a.birth_tick, end_tick)


func _life_text(a: Agent) -> String:
	if a.birth_tick < 0:
		var start_age := int(round(-float(a.birth_tick) / float(tps)))
		if a.alive:
			return "创世时约 %d 岁 · 现年约 %d 岁" % [start_age, int(round(_lifespan_years(a)))]
		return "创世时约 %d 岁 · 第 %d 年去世，享年约 %d 岁" % [start_age, _year(a.death_tick), int(round(_lifespan_years(a)))]
	if a.alive:
		return "第 %d 年出生 · 现年 %d 岁" % [_year(a.birth_tick), int(floor(_lifespan_years(a)))]
	return "第 %d – %d 年 · 享年 %d 岁" % [_year(a.birth_tick), _year(a.death_tick), int(round(_lifespan_years(a)))]


# ============ 婚姻制度史 ============

func _build_marriage() -> Dictionary:
	var g := sim.genealogy
	var partner_edges := _partnership_edges()
	var groups: Array = g.marriage_groups.values()
	var allowed: Array = sim.allowed_marriage_forms()
	var form_counts: Dictionary = {}
	var year_buckets: Dictionary = {}
	var intervals_by_agent: Dictionary = {}
	var duration_sum := 0.0
	var duration_max := 0.0
	var duration_count := 0
	var active_count := 0
	var long_lasting := 0
	var duration_samples: Array = []
	for e_v in partner_edges:
		var e: Dictionary = e_v
		var a_id := int(e["a"])
		var b_id := int(e["b"])
		var since := int(e["since_tick"])
		var until := int(e["until_tick"])
		var form := _classify_pair_form(e, partner_edges)
		form_counts[form] = int(form_counts.get(form, 0)) + 1
		var yr := _year(since)
		if not year_buckets.has(yr):
			year_buckets[yr] = {"year": yr, "monogamy": 0, "polygyny": 0, "polyandry": 0, "polygamy": 0, "group_marriage": 0}
		(year_buckets[yr] as Dictionary)[form] = int((year_buckets[yr] as Dictionary).get(form, 0)) + 1
		var end_tick := until if until >= 0 else sim.tick
		var dur := _years_between(since, end_tick)
		duration_sum += dur
		duration_count += 1
		if dur > duration_max:
			duration_max = dur
		if until < 0:
			active_count += 1
		if dur >= 10.0:
			long_lasting += 1
		duration_samples.append({"a": a_id, "b": b_id, "years": _round1(dur), "active": until < 0, "form": form, "since_year": yr})
		for pid in [a_id, b_id]:
			if not intervals_by_agent.has(pid):
				intervals_by_agent[pid] = []
			(intervals_by_agent[pid] as Array).append({"since": since, "until": until})
	# 群婚集团
	var group_form_count := groups.size()
	form_counts["group_marriage"] = group_form_count
	var group_active := 0
	var group_max_members := 0
	var group_changes: Array = []
	for gv in groups:
		var grp: Dictionary = gv
		var since2 := int(grp.get("since_tick", 0))
		var until2 := int(grp.get("until_tick", -1))
		if until2 < 0:
			group_active += 1
		group_max_members = maxi(group_max_members, (grp.get("member_ids", []) as Array).size())
		var yr2 := _year(since2)
		if not year_buckets.has(yr2):
			year_buckets[yr2] = {"year": yr2, "monogamy": 0, "polygyny": 0, "polyandry": 0, "polygamy": 0, "group_marriage": 0}
		(year_buckets[yr2] as Dictionary)["group_marriage"] = int((year_buckets[yr2] as Dictionary)["group_marriage"]) + 1
		group_changes.append({
			"tick": since2, "year": yr2, "kind": "formed",
			"text": "群婚集团 #%d 形成（%d 人）" % [int(grp.get("id", 0)), (grp.get("member_ids", []) as Array).size()],
		})
		if until2 >= 0:
			group_changes.append({
				"tick": until2, "year": _year(until2), "kind": "dissolved",
				"text": "群婚集团 #%d 解散（%s）" % [int(grp.get("id", 0)), _group_end_reason(str(grp.get("end_reason", "")))],
			})
	# 群婚事件（扩充/缩减）
	for ev_v in sim.history.events:
		var ev: Dictionary = ev_v
		var etype := str(ev.get("type", ""))
		if etype == "marriage_group_expanded" or etype == "marriage_group_shrunk" or etype == "marriage_group_formed" or etype == "marriage_group_dissolved":
			group_changes.append({
				"tick": int(ev.get("tick", 0)), "year": int(ev.get("year", 0)),
				"kind": etype,
				"text": str(ev.get("text", "")),
			})
	group_changes.sort_custom(func(x: Dictionary, y: Dictionary) -> bool: return int(x["tick"]) < int(y["tick"]))
	# 多配偶分布：每个居民历史上同时拥有的最大伴侣数
	var max_partners := 0
	var distribution: Dictionary = {}
	var multi_people := 0
	var men_multi := 0
	var women_multi := 0
	for pid_v in intervals_by_agent.keys():
		var pid := int(pid_v)
		var peak := _peak_concurrency(intervals_by_agent[pid])
		if peak <= 0:
			continue
		max_partners = maxi(max_partners, peak)
		distribution[peak] = int(distribution.get(peak, 0)) + 1
		if peak > 1:
			multi_people += 1
			var a := sim.find_agent(pid)
			if a != null:
				if a.sex == "male":
					men_multi += 1
				else:
					women_multi += 1
	var total_records := partner_edges.size() + group_form_count
	var forms_out: Array = []
	for fid in FORM_ORDER:
		var count := int(form_counts.get(fid, 0))
		var is_allowed := allowed.has(fid)
		var status := "occurred" if count > 0 else ("allowed_unused" if is_allowed else "not_allowed")
		var status_text := "实际发生" if status == "occurred" else ("已允许 · 未发生" if status == "allowed_unused" else "未开放")
		var share := 0.0
		if total_records > 0:
			share = _round1(float(count) * 100.0 / float(total_records))
		forms_out.append({
			"id": fid,
			"label": str(FORM_LABELS.get(fid, fid)),
			"allowed": is_allowed,
			"count": count,
			"share": share,
			"status": status,
			"status_text": status_text,
		})
	var polygamy_count := int(form_counts.get("polygamy", 0))
	var buckets: Array = []
	var years: Array = year_buckets.keys()
	years.sort()
	for y in years:
		buckets.append(year_buckets[y])
	duration_samples.sort_custom(func(x: Dictionary, y: Dictionary) -> bool: return float(x["years"]) > float(y["years"]))
	return {
		"allowed_forms": allowed,
		"allowed_labels": _form_labels(allowed),
		"forms": forms_out,
		"total_records": total_records,
		"pair_edges": partner_edges.size(),
		"both_multi": polygamy_count,
		"duration": {
			"avg_years": _round1(duration_sum / float(duration_count)) if duration_count > 0 else 0.0,
			"max_years": _round1(duration_max),
			"count": duration_count,
			"active": active_count,
			"long_lasting": long_lasting,
		},
		"longest": duration_samples.slice(0, 3),
		"polygamy": {
			"max_partners": max_partners,
			"distribution": distribution,
			"multi_people": multi_people,
			"men_multi": men_multi,
			"women_multi": women_multi,
		},
		"groups": {
			"total": group_form_count,
			"active": group_active,
			"max_members": group_max_members,
			"formed_events": _count_events("marriage_group_formed"),
			"expanded_events": _count_events("marriage_group_expanded"),
			"shrunk_events": _count_events("marriage_group_shrunk"),
			"dissolved_events": _count_events("marriage_group_dissolved"),
			"changes": group_changes,
		},
		"year_buckets": buckets,
	}


func _form_labels(forms: Array) -> Array:
	var out: Array = []
	for f in forms:
		out.append(str(FORM_LABELS.get(str(f), str(f))))
	return out


func _group_end_reason(reason: String) -> String:
	match reason:
		"death", "no_opposite_sex":
			return "成员减少"
		"too_small":
			return "人数不足"
		_:
			return "关系结束"


func _count_events(etype: String) -> int:
	var n := 0
	for ev_v in sim.history.events:
		if str((ev_v as Dictionary).get("type", "")) == etype:
			n += 1
	return n


## 按伴侣边建立时双方已有的活跃伴侣数分类：0/0 一夫一妻；仅一方已有伴侣则按该方性别归为多妻/多夫。
func _classify_pair_form(edge: Dictionary, all_edges: Array) -> String:
	var a_id := int(edge["a"])
	var b_id := int(edge["b"])
	var since := int(edge["since_tick"])
	var eid := int(edge["id"])
	var ca := 0
	var cb := 0
	for other_v in all_edges:
		var o: Dictionary = other_v
		if int(o["id"]) == eid:
			continue
		var os := int(o["since_tick"])
		var ou := int(o["until_tick"])
		if os > since or (ou >= 0 and ou <= since):
			continue
		if int(o["a"]) == a_id or int(o["b"]) == a_id:
			ca += 1
		if int(o["a"]) == b_id or int(o["b"]) == b_id:
			cb += 1
	if ca == 0 and cb == 0:
		return "monogamy"
	if ca > 0 and cb > 0:
		return "polygamy"
	var multi_id := a_id if ca > 0 else b_id
	var multi := sim.find_agent(multi_id)
	if multi != null and multi.sex == "male":
		return "polygyny"
	if multi != null and multi.sex == "female":
		return "polyandry"
	return "polygamy"


func _peak_concurrency(intervals: Array) -> int:
	var points: Array = []
	for iv in intervals:
		var item: Dictionary = iv
		points.append({"tick": int(item["since"]), "d": 1})
		var u := int(item["until"])
		# 仍在延续的关系视为尚未结束，避免把“当前 tick”误当成历史终点
		points.append({"tick": u if u >= 0 else 1000000000, "d": -1})
	points.sort_custom(func(x: Dictionary, y: Dictionary) -> bool:
		if int(x["tick"]) != int(y["tick"]):
			return int(x["tick"]) < int(y["tick"])
		return int(x["d"]) < int(y["d"])
	)
	var cur := 0
	var peak := 0
	for p_v in points:
		cur += int((p_v as Dictionary)["d"])
		if cur > peak:
			peak = cur
	return peak


# ============ 继嗣与世系 ============

func _build_descent() -> Dictionary:
	var society := sim.society_system()
	var org := sim.organization_system()
	var births_by_rule: Dictionary = {}
	var birth_rule_total := 0
	for ev_v in sim.history.events:
		var ev: Dictionary = ev_v
		if str(ev.get("type", "")) != "birth":
			continue
		var data: Dictionary = ev.get("data", {}) if ev.get("data", {}) is Dictionary else {}
		var rule := str(data.get("descent_rule", ""))
		if rule == "":
			continue
		births_by_rule[rule] = int(births_by_rule.get(rule, 0)) + 1
		birth_rule_total += 1
	var births_out: Array = []
	var rule_order := ["patrilineal", "matrilineal", "bilateral", "ambilineal"]
	for rid in rule_order:
		var cnt := int(births_by_rule.get(rid, 0))
		if cnt <= 0:
			continue
		births_out.append({
			"rule": rid, "label": str(DESCENT_LABELS.get(rid, rid)), "count": cnt,
			"share": _round1(float(cnt) * 100.0 / float(maxi(birth_rule_total, 1))),
		})
	# 当前氏族按继嗣规则
	var current_by_rule: Dictionary = {}
	var current_rules: Dictionary = {}
	if society != null:
		var cids: Array = society.clans.keys()
		cids.sort()
		for cid_v in cids:
			var c: Clan = society.clans[cid_v]
			if not c.is_active():
				continue
			var rule2 := c.descent_rule
			if rule2 == "":
				var inst := society.institution_for_clan(c.id)
				rule2 = inst.descent_rule if inst != null else "bilateral"
			current_by_rule[rule2] = int(current_by_rule.get(rule2, 0)) + 1
			current_rules[c.id] = rule2
	var current_out: Array = []
	for rid2 in rule_order:
		var cnt2 := int(current_by_rule.get(rid2, 0))
		if cnt2 > 0:
			current_out.append({"rule": rid2, "label": str(DESCENT_LABELS.get(rid2, rid2)), "count": cnt2})
	# 制度变化历史（继嗣归属变化）
	var rules_history: Array = []
	for ev_v2 in sim.history.events:
		var ev2: Dictionary = ev_v2
		if str(ev2.get("type", "")) != "clan_institution_changed":
			continue
		var data2: Dictionary = ev2.get("data", {}) if ev2.get("data", {}) is Dictionary else {}
		var old_rules: Dictionary = data2.get("old_rules", {}) if data2.get("old_rules", {}) is Dictionary else {}
		var new_rules: Dictionary = data2.get("new_rules", {}) if data2.get("new_rules", {}) is Dictionary else {}
		var old_d := str(old_rules.get("descent_rule", ""))
		var new_d := str(new_rules.get("descent_rule", ""))
		rules_history.append({
			"tick": int(ev2.get("tick", 0)),
			"year": int(ev2.get("year", 0)),
			"clan_name": _clan_name(int(data2.get("clan_id", -1))),
			"old_descent": old_d,
			"new_descent": new_d,
			"old_label": str(DESCENT_LABELS.get(old_d, old_d)),
			"new_label": str(DESCENT_LABELS.get(new_d, new_d)),
			"descent_changed": old_d != "" and new_d != "" and old_d != new_d,
			"text": str(ev2.get("text", "")),
		})
	# 世系统计
	var lineages_out: Array = []
	var status_counts := {"active": 0, "split": 0, "dissolved": 0}
	var max_generations := 0
	var max_members := 0
	var longest_name := ""
	var split_events := 0
	if org != null:
		var lids: Array = org.lineages.keys()
		lids.sort()
		for lid_v in lids:
			var l: Lineage = org.lineages[lid_v]
			var depth := _descendant_depth(l.founding_ancestor_id)
			var generations := maxi(depth + 1, 1)
			var member_count := l.member_ids.size()
			if l.is_active():
				status_counts["active"] = int(status_counts["active"]) + 1
			elif l.status == Lineage.STATUS_SPLIT:
				status_counts["split"] = int(status_counts["split"]) + 1
			else:
				status_counts["dissolved"] = int(status_counts["dissolved"]) + 1
			if generations > max_generations or (generations == max_generations and member_count > max_members):
				max_generations = generations
				longest_name = l.name
			if member_count > max_members:
				max_members = member_count
			lineages_out.append({
				"id": l.id,
				"name": l.name,
				"status": l.status,
				"active": l.is_active(),
				"status_text": "延续中" if l.is_active() else ("已分裂" if l.status == Lineage.STATUS_SPLIT else "已消亡"),
				"members": member_count,
				"generations": generations,
				"created_year": _year(l.created_tick),
				"dissolved_year": _year(l.dissolved_tick) if l.dissolved_tick >= 0 else -1,
				"parent_lineage_id": l.parent_lineage_id,
				"founding_ancestor_id": l.founding_ancestor_id,
				"color": l.color,
			})
		for ev_v3 in sim.history.events:
			var ev3: Dictionary = ev_v3
			if str(ev3.get("type", "")) == "org_split":
				var d3: Dictionary = ev3.get("data", {}) if ev3.get("data", {}) is Dictionary else {}
				if str(d3.get("org_type", "")) == "lineage":
					split_events += 1
	lineages_out.sort_custom(func(x: Dictionary, y: Dictionary) -> bool:
		if int(x["generations"]) != int(y["generations"]):
			return int(x["generations"]) > int(y["generations"])
		if int(x["members"]) != int(y["members"]):
			return int(x["members"]) > int(y["members"])
		return int(x["id"]) < int(y["id"])
	)
	return {
		"rule_labels": DESCENT_LABELS,
		"birth_rule_total": birth_rule_total,
		"births_by_rule": births_out,
		"current_clans_by_rule": current_out,
		"rules_history": rules_history,
		"lineages": lineages_out,
		"lineage_stats": {
			"total": lineages_out.size(),
			"active": int(status_counts["active"]),
			"split": int(status_counts["split"]),
			"dissolved": int(status_counts["dissolved"]),
			"max_generations": max_generations,
			"max_members": max_members,
			"longest_name": longest_name,
			"split_events": split_events,
		},
	}


# ============ 生育、抚养与社会亲属 ============

func _build_care() -> Dictionary:
	var g := sim.genealogy
	var born_children: Array = []
	for a_v in sim.agents:
		var a: Agent = a_v
		if a.birth_tick >= 0:
			born_children.append(a)
	var bio_complete := 0
	var bio_partial := 0
	var bio_missing := 0
	var social_edges: Array = []
	var care_edges: Array = []
	var social_parents_set: Dictionary = {}
	var social_children_set: Dictionary = {}
	var adoptions := 0
	var steps := 0
	for edge_v in g.edges:
		var e: Dictionary = edge_v
		var etype := str(e.get("type", ""))
		if etype == Genealogy.TYPE_PARENT_SOCIAL:
			social_edges.append(e)
			social_parents_set[int(e["a"])] = true
			social_children_set[int(e["b"])] = true
			var sub := str(e.get("subtype", ""))
			if sub == "adoption":
				adoptions += 1
			elif sub == "step":
				steps += 1
		elif etype == Genealogy.TYPE_CARE:
			care_edges.append(e)
	for child_v in born_children:
		var child: Agent = child_v
		var bp := g.biological_parents(child.id)
		if bp.size() >= 2:
			bio_complete += 1
		elif bp.size() == 1:
			bio_partial += 1
		else:
			bio_missing += 1
	# 照料统计
	var caregivers_set: Dictionary = {}
	var care_by_sub: Dictionary = {}
	var care_active := 0
	var care_total_duration := 0.0
	for ce_v in care_edges:
		var ce: Dictionary = ce_v
		caregivers_set[int(ce["a"])] = true
		var sub2 := str(ce.get("subtype", ""))
		if sub2 == "":
			sub2 = "childcare"
		if not care_by_sub.has(sub2):
			care_by_sub[sub2] = {"count": 0, "sum": 0.0, "max": 0.0}
		var until := int(ce.get("until_tick", -1))
		var end_tick := until if until >= 0 else sim.tick
		var dur := _years_between(int(ce.get("since_tick", 0)), end_tick)
		var rec: Dictionary = care_by_sub[sub2]
		rec["count"] = int(rec["count"]) + 1
		rec["sum"] = float(rec["sum"]) + dur
		if dur > float(rec["max"]):
			rec["max"] = dur
		care_total_duration += dur
		if until < 0:
			care_active += 1
	var care_durations: Array = []
	for sub_v in care_by_sub.keys():
		var sub3 := str(sub_v)
		var rec2: Dictionary = care_by_sub[sub3]
		care_durations.append({
			"type": sub3,
			"label": str(CARE_LABELS.get(sub3, sub3)),
			"count": int(rec2["count"]),
			"avg_years": _round1(float(rec2["sum"]) / float(maxi(int(rec2["count"]), 1))),
			"max_years": _round1(float(rec2["max"])),
		})
	# 子女存活与成长
	var growth_age := float(sim.effective_sim_section("reproduction").get("newborn_growth_age", 0.0))
	if growth_age <= 0.0:
		growth_age = float(sim.effective_sim_section("agent").get("child_age", 14.0))
	var alive_children := 0
	var dead_children := 0
	var reached_growth := 0
	var died_before_growth := 0
	for child_v2 in born_children:
		var child2: Agent = child_v2
		if child2.alive:
			alive_children += 1
		else:
			dead_children += 1
		var end_tick2 := child2.death_tick if not child2.alive and child2.death_tick >= 0 else sim.tick
		var age_at_end := float(end_tick2 - child2.birth_tick) / float(tps)
		if age_at_end >= growth_age:
			reached_growth += 1
		elif not child2.alive:
			died_before_growth += 1
	# 代表性个体：同时拥有生物父母与社会父母的孩子（优先收养）
	var representative: Dictionary = {}
	var best_score := -1
	for child_v3 in born_children:
		var child3: Agent = child_v3
		var sp := g.social_parents(child3.id)
		if sp.is_empty():
			continue
		var bp2 := g.biological_parents(child3.id)
		var score := sp.size() * 2 + bp2.size()
		var has_adopt := false
		for se_v in social_edges:
			var se: Dictionary = se_v
			if int(se["b"]) == child3.id and str(se.get("subtype", "")) == "adoption":
				has_adopt = true
				break
		if has_adopt:
			score += 2
		if score > best_score:
			best_score = score
			representative = _relation_card(child3.id, "收养与社会亲子", "同时拥有生物父母与社会父母")
	return {
		"births": born_children.size(),
		"bio_complete": bio_complete,
		"bio_partial": bio_partial,
		"bio_missing": bio_missing,
		"social_edges": social_edges.size(),
		"adoptions": adoptions,
		"step_relations": steps,
		"social_parents_count": social_parents_set.size(),
		"social_children_count": social_children_set.size(),
		"caregivers_count": caregivers_set.size(),
		"care_edges": care_edges.size(),
		"care_active": care_active,
		"care_avg_years": _round1(care_total_duration / float(maxi(care_edges.size(), 1))),
		"care_durations": care_durations,
		"growth_age": growth_age,
		"survival": {
			"born": born_children.size(),
			"alive": alive_children,
			"dead": dead_children,
			"reached_growth": reached_growth,
			"died_before_growth": died_before_growth,
		},
		"representative": representative,
	}


func _relation_card(agent_id: int, title: String, detail: String) -> Dictionary:
	var a := sim.find_agent(agent_id)
	if a == null:
		return {}
	var g := sim.genealogy
	var bio_names: Array = []
	for p in g.biological_parents(agent_id):
		bio_names.append(_name_of(int(p)))
	var soc_names: Array = []
	for p2 in g.social_parents(agent_id):
		soc_names.append(_name_of(int(p2)))
	var partner_names: Array = []
	for pt in g.partnerships(agent_id, true):
		partner_names.append(_name_of(int(pt)))
	var child_names: Array = []
	for c in g.children(agent_id, true):
		child_names.append(_name_of(int(c)))
	var parts: Array = []
	if not bio_names.is_empty():
		parts.append("生物父母：" + "、".join(bio_names))
	if not soc_names.is_empty():
		parts.append("社会父母：" + "、".join(soc_names))
	if not partner_names.is_empty():
		parts.append("伴侣：" + "、".join(partner_names))
	if not child_names.is_empty():
		parts.append("子女：%d 人" % child_names.size())
	return {
		"title": title,
		"detail": detail,
		"ego_id": agent_id,
		"name": a.display_name(),
		"life_text": _life_text(a),
		"relations": parts,
		"bio_parents": bio_names,
		"social_parents": soc_names,
		"partners": partner_names,
		"children_count": child_names.size(),
	}


# ============ 近亲婚配与婚姻边界 ============

func _build_boundaries() -> Dictionary:
	var partner_edges := _partnership_edges()
	var total := partner_edges.size()
	var cross_clan := 0
	var same_clan := 0
	var unknown_clan := 0
	var cross_tribe := 0
	var same_tribe := 0
	var unknown_tribe := 0
	var blood_related := 0
	var near_kin := 0
	var by_distance: Dictionary = {}
	var involved_clans: Dictionary = {}
	var involved_lineages: Dictionary = {}
	var near_list: Array = []
	for e_v in partner_edges:
		var e: Dictionary = e_v
		var a_id := int(e["a"])
		var b_id := int(e["b"])
		var ev: Dictionary = _events_by_id.get(int(e.get("event_id", -1)), {})
		var data: Dictionary = ev.get("data", {}) if ev.get("data", {}) is Dictionary else {}
		if data.is_empty():
			# 伴侣边未记录 event_id 时，用（双方 id + 建立 tick）匹配婚姻事件快照
			data = _partnership_event_lookup.get(_pair_tick_key(a_id, b_id, int(e.get("since_tick", 0))), {})
		var has_clan_snapshot := data.has("clan_a") and data.has("clan_b")
		if has_clan_snapshot:
			var ca := int(data.get("clan_a", -1))
			var cb := int(data.get("clan_b", -1))
			if ca >= 0 and cb >= 0:
				involved_clans[ca] = true
				involved_clans[cb] = true
				if ca == cb:
					same_clan += 1
				else:
					cross_clan += 1
			else:
				unknown_clan += 1
			var ta := int(data.get("tribe_a", -1))
			var tb := int(data.get("tribe_b", -1))
			if ta >= 0 and tb >= 0:
				if ta == tb:
					same_tribe += 1
				else:
					cross_tribe += 1
			else:
				unknown_tribe += 1
		else:
			unknown_clan += 1
			unknown_tribe += 1
		var a := sim.find_agent(a_id)
		var b := sim.find_agent(b_id)
		if a != null:
			for lid in a.lineage_ids:
				involved_lineages[int(lid)] = true
			if a.lineage_id >= 0:
				involved_lineages[a.lineage_id] = true
		if b != null:
			for lid2 in b.lineage_ids:
				involved_lineages[int(lid2)] = true
			if b.lineage_id >= 0:
				involved_lineages[b.lineage_id] = true
		var dist := _blood_distance(a_id, b_id)
		if dist >= 1:
			blood_related += 1
			by_distance[dist] = int(by_distance.get(dist, 0)) + 1
			if dist <= 4:
				near_kin += 1
				near_list.append({
					"a": _name_of(a_id), "b": _name_of(b_id), "distance": dist,
					"relation": _distance_label(dist),
					"year": _year(int(e.get("since_tick", 0))),
				})
	var dist_out: Array = []
	var dist_keys := by_distance.keys()
	dist_keys.sort()
	for d in dist_keys:
		dist_out.append({"distance": int(d), "label": _distance_label(int(d)), "count": int(by_distance[d])})
	return {
		"has_data": total > 0,
		"total_marriages": total,
		"consanguineous": blood_related,
		"near_kin": near_kin,
		"near_kin_list": near_list,
		"unrelated": maxi(total - blood_related, 0),
		"by_distance": dist_out,
		"cross_clan": cross_clan,
		"same_clan": same_clan,
		"unknown_clan": unknown_clan,
		"cross_tribe": cross_tribe,
		"same_tribe": same_tribe,
		"unknown_tribe": unknown_tribe,
		"involved_clans": involved_clans.size(),
		"involved_lineages": involved_lineages.size(),
		"snapshot_available": unknown_clan < total,
	}


func _distance_label(dist: int) -> String:
	match dist:
		1:
			return "亲子"
		2:
			return "兄弟姐妹 / 祖孙"
		3:
			return "叔伯姑舅 / 侄甥"
		4:
			return "堂表亲"
		_:
			return "%d 步血亲" % dist


# ============ 亲属网络卡片 ============

func _build_networks(descent: Dictionary) -> Array:
	var out: Array = []
	var g := sim.genealogy
	var partner_edges := _partnership_edges()
	# 1. 最早形成的结合 / 最早的居民
	if not partner_edges.is_empty():
		var earliest: Dictionary = partner_edges[0]
		for e_v in partner_edges:
			if int((e_v as Dictionary).get("since_tick", 0)) < int(earliest.get("since_tick", 0)):
				earliest = e_v
		var ea := int(earliest["a"])
		var eb := int(earliest["b"])
		out.append(_network_card("earliest", "最早的结合", ea,
			"第 %d 年，%s 与 %s 建立了文明中最早记录在册的伴侣关系。" % [_year(int(earliest.get("since_tick", 0))), _name_of(ea), _name_of(eb)]))
	elif not sim.agents.is_empty():
		var first_agent: Agent = sim.agents[0]
		out.append(_network_card("earliest", "最早的居民", first_agent.id, "文明创世时的第一批居民之一。"))
	# 2. 规模最大的亲属网络（连通分量）
	var largest := _largest_component()
	if not largest.is_empty():
		var comp_size := int(largest.get("size", 0))
		var ego_id := int(largest.get("ego", -1))
		out.append(_network_card("largest", "规模最大的亲属网络", ego_id,
			"以 %s 为中心，连通的亲属网络共有 %d 人。" % [_name_of(ego_id), comp_size]))
	# 3. 延续代数最多的世系
	var lins: Array = descent.get("lineages", [])
	if not lins.is_empty():
		var top: Dictionary = lins[0]
		var ego_id2 := int(top.get("founding_ancestor_id", -1))
		if ego_id2 < 0 or sim.find_agent(ego_id2) == null:
			var members: Array = []
			if sim.organization_system() != null:
				var l: Lineage = sim.organization_system().lineages.get(int(top.get("id", -1)), null)
				if l != null and not l.member_ids.is_empty():
					members = l.member_ids
			if not members.is_empty():
				ego_id2 = int(members[0])
		if ego_id2 >= 0:
			out.append(_network_card("longest_lineage", "延续最久的世系", ego_id2,
				"世系「%s」已延续 %d 代，记录成员 %d 人。" % [str(top.get("name", "")), int(top.get("generations", 0)), int(top.get("members", 0))]))
	# 4. 婚姻关系最复杂的居民
	var most_partner_id := -1
	var most_partner_count := 0
	for a_v in sim.agents:
		var a: Agent = a_v
		var cnt := g.partnership_edges(a.id).size()
		if cnt > most_partner_count or (cnt == most_partner_count and cnt > 0 and a.id < most_partner_id):
			most_partner_count = cnt
			most_partner_id = a.id
	if most_partner_id >= 0:
		out.append(_network_card("complex_marriage", "婚姻关系最复杂的居民", most_partner_id,
			"%s 一生中留下了 %d 段伴侣关系记录。" % [_name_of(most_partner_id), most_partner_count]))
	# 5. 收养/社会亲子关系最明显的家庭
	var social_parent_id := -1
	var social_child_count := 0
	var social_by_parent: Dictionary = {}
	for edge_v in g.edges:
		var e2: Dictionary = edge_v
		if str(e2.get("type", "")) == Genealogy.TYPE_PARENT_SOCIAL:
			var pid := int(e2["a"])
			if not social_by_parent.has(pid):
				social_by_parent[pid] = {}
			(social_by_parent[pid] as Dictionary)[int(e2["b"])] = true
	for pid_v in social_by_parent.keys():
		var n := (social_by_parent[pid_v] as Dictionary).size()
		if n > social_child_count or (n == social_child_count and int(pid_v) < social_parent_id):
			social_child_count = n
			social_parent_id = int(pid_v)
	if social_parent_id >= 0:
		out.append(_network_card("social_family", "血缘之外的家庭", social_parent_id,
			"%s 通过收养或继亲关系，承担了 %d 名孩子的社会父母身份。" % [_name_of(social_parent_id), social_child_count]))
	# 6. 最后一代人的亲属网络
	var last_id := -1
	if sim.alive_count() <= 0:
		var last_dead: Agent = null
		for a_v2 in sim.agents:
			var a2: Agent = a_v2
			if last_dead == null or a2.death_tick > last_dead.death_tick or (a2.death_tick == last_dead.death_tick and a2.id < last_dead.id):
				last_dead = a2
		if last_dead != null:
			last_id = last_dead.id
	if last_id < 0:
		var latest: Agent = null
		for a_v3 in sim.agents:
			var a3: Agent = a_v3
			if latest == null or a3.birth_tick > latest.birth_tick or (a3.birth_tick == latest.birth_tick and a3.id < latest.id):
				latest = a3
		if latest != null:
			last_id = latest.id
	if last_id >= 0:
		var is_extinct := sim.alive_count() <= 0
		out.append(_network_card("last_generation", "最后一位居民" if is_extinct else "最后出生的一代", last_id,
			("%s 是文明中最后离世的居民。" if is_extinct else "%s 是文明中最后出生的居民。") % _name_of(last_id)))
	return out


func _network_card(key: String, title: String, ego_id: int, description: String) -> Dictionary:
	var a := sim.find_agent(ego_id)
	return {
		"key": key,
		"title": title,
		"ego_id": ego_id,
		"ego_name": a.display_name() if a != null else "一位居民",
		"description": description,
		"life_text": _life_text(a) if a != null else "",
		"kin_count": _kin_relation_count(ego_id),
	}


func _largest_component() -> Dictionary:
	var parent_map: Dictionary = {}
	for a_v in sim.agents:
		parent_map[(a_v as Agent).id] = (a_v as Agent).id
	var find := func(x: int) -> int:
		var r := x
		while int(parent_map.get(r, r)) != r:
			r = int(parent_map[r])
		var c := x
		while int(parent_map.get(c, c)) != r:
			var nxt := int(parent_map[c])
			parent_map[c] = r
			c = nxt
		return r
	for edge_v in sim.genealogy.edges:
		var e: Dictionary = edge_v
		var etype := str(e.get("type", ""))
		if etype != Genealogy.TYPE_PARENT_BIOLOGICAL and etype != Genealogy.TYPE_PARENT_SOCIAL and etype != Genealogy.TYPE_PARTNERSHIP:
			continue
		var a := int(e["a"])
		var b := int(e["b"])
		if not parent_map.has(a) or not parent_map.has(b):
			continue
		var ra: int = find.call(a)
		var rb: int = find.call(b)
		if ra != rb:
			parent_map[rb] = ra
	var comps: Dictionary = {}
	for a_v2 in sim.agents:
		var id := (a_v2 as Agent).id
		var r: int = find.call(id)
		if not comps.has(r):
			comps[r] = []
		(comps[r] as Array).append(id)
	var best_members: Array = []
	for r_v in comps.keys():
		var members: Array = comps[r_v]
		if members.size() > best_members.size():
			best_members = members
	if best_members.is_empty():
		return {}
	var best_ego := -1
	var best_deg := -1
	for mid_v in best_members:
		var deg := _kin_degree(int(mid_v))
		if deg > best_deg or (deg == best_deg and int(mid_v) < best_ego):
			best_deg = deg
			best_ego = int(mid_v)
	return {"size": best_members.size(), "ego": best_ego, "degree": best_deg}


# ============ 重要人物 ============

func _build_people() -> Array:
	var out: Array = []
	if sim.agents.is_empty():
		return out
	var g := sim.genealogy
	var earliest: Agent = null
	var latest: Agent = null
	var longest: Agent = null
	var most_children: Agent = null
	var most_children_n := -1
	var most_care: Agent = null
	var most_care_n := -1
	var most_kin: Agent = null
	var most_kin_n := -1
	var bio_child_count: Dictionary = {}
	var care_dep_count: Dictionary = {}
	for a_v in sim.agents:
		var a: Agent = a_v
		if earliest == null or a.birth_tick < earliest.birth_tick or (a.birth_tick == earliest.birth_tick and a.id < earliest.id):
			earliest = a
		if latest == null or a.birth_tick > latest.birth_tick or (a.birth_tick == latest.birth_tick and a.id < latest.id):
			latest = a
		var life := _lifespan_years(a)
		if longest == null or life > _lifespan_years(longest) or (is_equal_approx(life, _lifespan_years(longest)) and a.id < longest.id):
			longest = a
		var bio_kids := g.children(a.id, false).size()
		bio_child_count[a.id] = bio_kids
		if bio_kids > most_children_n:
			most_children_n = bio_kids
			most_children = a
		var deps: Array = g.dependents(a.id, false)
		var child_deps: Dictionary = {}
		for edge_v in g.edges:
			var e: Dictionary = edge_v
			if str(e.get("type", "")) == Genealogy.TYPE_CARE and int(e["a"]) == a.id and str(e.get("subtype", "")) == Genealogy.CARE_CHILDCARE:
				child_deps[int(e["b"])] = true
		care_dep_count[a.id] = child_deps.size()
		if child_deps.size() > most_care_n:
			most_care_n = child_deps.size()
			most_care = a
		var kin_n := _kin_relation_count(a.id)
		if kin_n > most_kin_n or (kin_n == most_kin_n and most_kin != null and a.id < most_kin.id):
			most_kin_n = kin_n
			most_kin = a
	# 后代最多（只在有子女记录的人中计算）
	var most_desc: Agent = null
	var most_desc_n := -1
	for a_v2 in sim.agents:
		var a2: Agent = a_v2
		if int(bio_child_count.get(a2.id, 0)) <= 0:
			continue
		var desc_n := g.descendants(a2.id, -1, false).size()
		if desc_n > most_desc_n or (desc_n == most_desc_n and most_desc != null and a2.id < most_desc.id):
			most_desc_n = desc_n
			most_desc = a2
	out.append(_make_person("earliest_born", "最早出生的人", earliest, "文明中出生时间最早的居民。"))
	out.append(_make_person("latest_born", "最后出生的人", latest, "文明中出生时间最晚的居民。"))
	out.append(_make_person("longest_lived", "最长寿的人", longest, "在记录中拥有最长生命跨度的人。"))
	if most_children != null and most_children_n > 0:
		out.append(_make_person("most_children", "子女最多的人", most_children, "有 %d 名生物学子女。" % most_children_n))
	if most_desc != null and most_desc_n > 0:
		out.append(_make_person("most_descendants", "后代最多的人", most_desc, "谱系中有 %d 名后代（生物与社会亲子关系均计入）。" % most_desc_n))
	if most_care != null and most_care_n > 0:
		out.append(_make_person("most_care", "照料过最多孩子的人", most_care, "曾承担 %d 名幼童的照料关系。" % most_care_n))
	if most_kin != null:
		out.append(_make_person("most_relations", "亲属关系最多的人", most_kin, "与 %d 人存在直接亲属或照料关系。" % most_kin_n))
	if sim.alive_count() <= 0:
		var last_dead: Agent = null
		for a_v3 in sim.agents:
			var a3: Agent = a_v3
			if last_dead == null or a3.death_tick > last_dead.death_tick or (a3.death_tick == last_dead.death_tick and a3.id < last_dead.id):
				last_dead = a3
		if last_dead != null:
			out.append(_make_person("last_survivor", "最后一位存活者", last_dead, "文明人口归零时最后离世的居民。"))
	return out


func _make_person(key: String, title: String, a: Agent, detail: String) -> Dictionary:
	if a == null:
		return {}
	var g := sim.genealogy
	var main: Array = []
	var partners: Array = []
	for pid in g.partnerships(a.id, true):
		partners.append(_name_of(int(pid)))
	if not partners.is_empty():
		main.append("伴侣：" + "、".join(partners))
	var kids: Array = []
	for cid in g.children(a.id, true):
		kids.append(_name_of(int(cid)))
	if not kids.is_empty():
		var kids_text := "、".join(kids.slice(0, 4))
		if kids.size() > 4:
			kids_text += " 等"
		main.append("子女：" + kids_text)
	var bio_parents: Array = []
	for p in g.biological_parents(a.id):
		bio_parents.append(_name_of(int(p)))
	var soc_parents: Array = []
	for p2 in g.social_parents(a.id):
		soc_parents.append(_name_of(int(p2)))
	if not bio_parents.is_empty():
		main.append("生物父母：" + "、".join(bio_parents))
	if not soc_parents.is_empty():
		main.append("社会父母：" + "、".join(soc_parents))
	var sibs: Array = g.siblings(a.id, "any")
	if not sibs.is_empty():
		main.append("兄弟姐妹：%d 人" % sibs.size())
	var brief := _person_brief(a.id)
	return {
		"key": key,
		"title": title,
		"detail": detail,
		"agent_id": a.id,
		"name": a.display_name(),
		"sex": a.sex,
		"life_text": brief["life_text"],
		"age_years": brief["age_years"],
		"kin_count": _kin_relation_count(a.id),
		"main_relations": main,
		"children": g.children(a.id, true).size(),
		"bio_children": g.children(a.id, false).size(),
	}


# ============ 亲属制度历史时间轴 ============

func _build_timeline() -> Array:
	var nodes: Array = []
	# 按年聚合的出生与婚姻节点
	var births_by_year: Dictionary = {}
	var marriages_by_year: Dictionary = {}
	for ev_v in sim.history.events:
		var ev: Dictionary = ev_v
		var etype := str(ev.get("type", ""))
		var tick := int(ev.get("tick", 0))
		var yr := int(ev.get("year", _year(tick)))
		if etype == "birth":
			births_by_year[yr] = int(births_by_year.get(yr, 0)) + 1
		elif etype == "partnership_formed":
			marriages_by_year[yr] = int(marriages_by_year.get(yr, 0)) + 1
		elif etype == "adoption":
			var ad_data: Dictionary = ev.get("data", {}) if ev.get("data", {}) is Dictionary else {}
			var ad_text := "%s 收养了幼年居民 %s（社会亲子）。" % [_name_of(int(ad_data.get("parent_id", -1))), _name_of(int(ad_data.get("child_id", -1)))]
			nodes.append(_timeline_node(tick, "adoption", "收养", ad_text, true))
		elif etype == "step_parent":
			var st_data: Dictionary = ev.get("data", {}) if ev.get("data", {}) is Dictionary else {}
			var st_text := "%s 成为 %s 的继亲（社会亲子）。" % [_name_of(int(st_data.get("parent_id", -1))), _name_of(int(st_data.get("child_id", -1)))]
			nodes.append(_timeline_node(tick, "step", "继亲", st_text, false))
		elif etype == "marriage_group_formed":
			nodes.append(_timeline_node(tick, "group_marriage", "群婚集团形成", str(ev.get("text", "")), true))
		elif etype == "marriage_group_dissolved":
			nodes.append(_timeline_node(tick, "group_marriage", "群婚集团解散", str(ev.get("text", "")), false))
		elif etype == "clan_institution_changed":
			var data: Dictionary = ev.get("data", {}) if ev.get("data", {}) is Dictionary else {}
			var old_r: Dictionary = data.get("old_rules", {}) if data.get("old_rules", {}) is Dictionary else {}
			var new_r: Dictionary = data.get("new_rules", {}) if data.get("new_rules", {}) is Dictionary else {}
			var changed_descent := str(old_r.get("descent_rule", "")) != str(new_r.get("descent_rule", ""))
			nodes.append(_timeline_node(tick, "institution", "继嗣规则变化" if changed_descent else "亲属制度演变", str(ev.get("text", "")), changed_descent))
		elif etype == "clan_formed":
			nodes.append(_timeline_node(tick, "clan", "氏族形成", str(ev.get("text", "")), true))
		elif etype == "tribe_formed":
			nodes.append(_timeline_node(tick, "tribe", "部落形成", str(ev.get("text", "")), true))
		elif etype == "tribe_expanded":
			nodes.append(_timeline_node(tick, "tribe", "部落扩大", str(ev.get("text", "")), false))
		elif etype == "org_split":
			nodes.append(_timeline_node(tick, "split", "组织分裂", str(ev.get("text", "")), true))
		elif etype == "org_merged":
			nodes.append(_timeline_node(tick, "merge", "部落联合", str(ev.get("text", "")), true))
		elif etype == "org_absorbed":
			nodes.append(_timeline_node(tick, "clan", "氏族吸纳成员", str(ev.get("text", "")), false))
		elif etype == "org_dissolved":
			nodes.append(_timeline_node(tick, "dissolve", "组织解体", str(ev.get("text", "")), true))
	# 世系形成（由 Lineage 数据补全）
	var org := sim.organization_system()
	if org != null:
		for lid_v in org.lineages.keys():
			var l: Lineage = org.lineages[lid_v]
			if l.created_tick > 0:
				nodes.append(_timeline_node(l.created_tick, "lineage", "世系形成",
					"世系「%s」形成（%d 人）。" % [l.name, l.member_ids.size()], false))
			if l.dissolved_tick > 0:
				nodes.append(_timeline_node(l.dissolved_tick, "dissolve", "世系消亡",
					"世系「%s」消亡。" % l.name, false))
	# 年度聚合节点
	var birth_years: Array = births_by_year.keys()
	birth_years.sort()
	for by in birth_years:
		var n := int(births_by_year[by])
		nodes.append(_timeline_node(int(by) * tps + maxi(tps - 1, 0), "birth", "出生", "第 %d 年共有 %d 人出生。" % [int(by), n], n >= 3))
	var marriage_years: Array = marriages_by_year.keys()
	marriage_years.sort()
	for my in marriage_years:
		var m := int(marriages_by_year[my])
		nodes.append(_timeline_node(int(my) * tps + maxi(tps - 1, 0), "marriage", "婚姻", "第 %d 年有 %d 对伴侣结合。" % [int(my), m], m >= 2))
	nodes.sort_custom(func(x: Dictionary, y: Dictionary) -> bool:
		if int(x["tick"]) != int(y["tick"]):
			return int(x["tick"]) < int(y["tick"])
		if bool(x["important"]) != bool(y["important"]):
			return bool(x["important"])
		return str(x["category"]) < str(y["category"])
	)
	# 标记重要节点并补充当时快照
	for i in range(nodes.size()):
		var node: Dictionary = nodes[i]
		node["index"] = i
		node["snapshot"] = _snapshot_at(int(node["tick"]))
	return nodes


func _timeline_node(tick: int, category: String, label: String, text: String, important: bool) -> Dictionary:
	return {
		"tick": tick,
		"year": _year(tick),
		"category": category,
		"category_label": str(CATEGORY_LABELS.get(category, category)),
		"label": label,
		"text": text,
		"important": important,
	}


func _snapshot_at(tick: int) -> Dictionary:
	if _snapshot_cache.has(tick):
		return _snapshot_cache[tick]
	var pop := 0
	for a_v in sim.agents:
		var a: Agent = a_v
		if a.birth_tick <= tick and (a.alive or a.death_tick < 0 or a.death_tick > tick):
			pop += 1
	var society := sim.society_system()
	var clans := 0
	if society != null:
		for cid_v in society.clans.keys():
			var c: Clan = society.clans[cid_v]
			if c.created_tick <= tick and (c.dissolved_tick < 0 or c.dissolved_tick > tick):
				clans += 1
	var tribes := 0
	if society != null:
		for tid_v in society.tribes.keys():
			var t: Tribe = society.tribes[tid_v]
			if t.created_tick <= tick and (t.dissolved_tick < 0 or t.dissolved_tick > tick):
				tribes += 1
	var org := sim.organization_system()
	var lineages := 0
	if org != null:
		for lid_v in org.lineages.keys():
			var l: Lineage = org.lineages[lid_v]
			if l.created_tick <= tick and (l.dissolved_tick < 0 or l.dissolved_tick > tick):
				lineages += 1
	var kin_edges := 0
	var marriages := 0
	var social_edges := 0
	for edge_v in sim.genealogy.edges:
		var e: Dictionary = edge_v
		var since := int(e.get("since_tick", 0))
		var until := int(e.get("until_tick", -1))
		if since > tick or (until >= 0 and until <= tick):
			continue
		var et := str(e.get("type", ""))
		if et == Genealogy.TYPE_PARTNERSHIP:
			marriages += 1
			kin_edges += 1
		elif et == Genealogy.TYPE_PARENT_BIOLOGICAL:
			kin_edges += 1
		elif et == Genealogy.TYPE_PARENT_SOCIAL:
			kin_edges += 1
			social_edges += 1
	var snap := {
		"population": pop,
		"clans": clans,
		"tribes": tribes,
		"lineages": lineages,
		"kin_edges": kin_edges,
		"marriages": marriages,
		"social_edges": social_edges,
	}
	_snapshot_cache[tick] = snap
	return snap


# ============ 终章 ============

func _build_finale(summary: Dictionary, marriage: Dictionary, descent: Dictionary, care: Dictionary, boundaries: Dictionary) -> Dictionary:
	var paragraphs: Array = []
	var facts: Array = []
	var extinct := sim.alive_count() <= 0
	var years := int(summary.get("years", 0))
	var generations := int(summary.get("generations", 0))
	var births := int(summary.get("total_born", 0))
	var alive := int(summary.get("alive", 0))
	var partnerships_total := int(marriage.get("pair_edges", 0))
	var duration: Dictionary = marriage.get("duration", {})
	var max_marriage_years := float(duration.get("max_years", 0.0))
	var long_lasting := int(duration.get("long_lasting", 0))
	var adoptions := int(care.get("adoptions", 0))
	var steps := int(care.get("step_relations", 0))
	var social_edges := int(care.get("social_edges", 0))
	var care_edges := int(care.get("care_edges", 0))
	var max_gen := int(descent.get("lineage_stats", {}).get("max_generations", 0))
	var longest_lineage := str(descent.get("lineage_stats", {}).get("longest_name", ""))
	var cross_clan := int(boundaries.get("cross_clan", 0))
	var cross_tribe := int(boundaries.get("cross_tribe", 0))
	var forms_labels: Array = marriage.get("allowed_labels", [])
	paragraphs.append("一个社会从哪里开始？\n\n或许，是从两个人相遇开始的。")
	var p2 := "他们建立关系，生下孩子，抚养下一代。孩子长大，又与其他人建立新的关系。有人离开，有人加入，有些家庭延续了许多代，有些亲属关系则在历史中逐渐消失。"
	if births > 0:
		p2 += "\n\n在这段 %d 年的历史里，共有 %d 个孩子出生，文明走过了 %d 代人。" % [years, births, generations]
	paragraphs.append(p2)
	var p3 := "人们发明了婚姻，规定了亲属称谓，建立了继嗣规则，也创造了家庭、世系、氏族和部落。不同的人类社会，曾经以不同的方式回答同一个问题：我们如何与他人建立联系，又如何让这种联系延续下去？"
	if not forms_labels.is_empty():
		p3 += "\n\n这个社会所允许的婚姻形式是：%s。" % "、".join(forms_labels)
	if cross_clan > 0 or cross_tribe > 0:
		var cross_parts: Array = []
		if cross_clan > 0:
			cross_parts.append("%d 段婚姻跨越了氏族" % cross_clan)
		if cross_tribe > 0:
			cross_parts.append("%d 段婚姻跨越了部落" % cross_tribe)
		p3 += "在记录中，有 %s，原本陌生的人因此成为彼此生活的一部分。" % "，".join(cross_parts)
	paragraphs.append(p3)
	var p4 := "当我们回望这个文明，看到的其实是一张由无数生命编织而成的关系网络。每个人都来自某些人，也曾与另一些人共同生活。有人给予生命，有人承担抚养，有人在血缘之外成为亲人。"
	if adoptions > 0 or steps > 0:
		var adopt_parts: Array = []
		if adoptions > 0:
			adopt_parts.append("%d 次收养" % adoptions)
		if steps > 0:
			adopt_parts.append("%d 段继亲关系" % steps)
		p4 += "\n\n在这个社会中，血缘并不是亲人的唯一来源：记录里有 %s，还有 %d 条照料关系，让没有直接生育的人也成为孩子生命中的抚养者。" % ["、".join(adopt_parts), care_edges]
	if max_gen >= 3 and longest_lineage != "":
		p4 += "世系「%s」延续了 %d 代，把一个人的生命与后来者的生命连接在一起。" % [longest_lineage, max_gen]
	if partnerships_total > 0 and max_marriage_years >= 10.0:
		p4 += "有 %d 段伴侣关系持续了十年以上，最长的一段延续了 %.1f 年。" % [long_lasting, max_marriage_years]
	paragraphs.append(p4)
	paragraphs.append("或许，爱正是人类社会得以形成的最初力量。\n\n它让陌生的人相互靠近，让脆弱的生命得到照料，让一个人的生命能够在另一个人的生命中留下痕迹。")
	var p6 := "文明会消失，氏族会解体，名字也可能被遗忘。\n\n但人与人之间曾经建立的关系，构成了他们共同生活过的历史。"
	if extinct:
		var last: Dictionary = summary.get("last_survivor", {})
		if not last.is_empty():
			p6 += "\n\n这个文明最终走完了它的人口历史。最后一位居民是 %s，在第 %d 年离世。" % [str(last.get("name", "")), int(last.get("death_year", 0))]
		if summary.has("last_clan_name"):
			p6 += "最后的氏族「%s」也已成为历史。" % str(summary.get("last_clan_name", ""))
	else:
		p6 += "\n\n不过，这段历史并未终结——此刻仍有 %d 位居民生活在这片土地上，%d 个氏族与 %d 个部落仍在延续。你只是结束了这一次观察。" % [alive, int(summary.get("clans_active", 0)), int(summary.get("tribes_active", 0))]
	p6 += "\n\n爱构成了人类社会的基石。"
	paragraphs.append(p6)
	# 事实标签
	facts.append("存续 %d 年" % years)
	if generations > 0:
		facts.append("%d 代人" % generations)
	if births > 0:
		facts.append("%d 人出生" % births)
	if partnerships_total > 0:
		facts.append("%d 段伴侣关系" % partnerships_total)
	if adoptions + steps > 0:
		facts.append("%d 次收养 · %d 段继亲" % [adoptions, steps])
	if max_marriage_years >= 5.0:
		facts.append("最长伴侣关系 %.1f 年" % max_marriage_years)
	if cross_clan > 0:
		facts.append("%d 段跨氏族婚姻" % cross_clan)
	if max_gen >= 2 and longest_lineage != "":
		facts.append("世系延续 %d 代" % max_gen)
	if extinct:
		facts.append("人口归零")
	else:
		facts.append("%d 位居民仍在延续" % alive)
	return {
		"title": "最后，关于爱",
		"paragraphs": paragraphs,
		"facts": facts,
		"extinct": extinct,
	}


func _build_methodology() -> Array:
	return [
		"婚姻记录：每条两两伴侣关系按建立时双方已有的活跃伴侣数分类；群婚按群婚集团记录单列；占比分母为两两伴侣关系数加群婚集团数。",
		"持续时间：伴侣关系从建立 tick 计至结束 tick；仍在延续的关系计至当前 tick。",
		"继嗣统计：历史使用情况取自出生事件记录的继嗣规则；当前分布按氏族现行制度统计；世系代数按谱系后代最大深度计算，创始人为第 1 代。",
		"亲子与照料：生物亲子边与社会亲子边分开统计；社会亲子按收养、继亲区分；照料关系按幼童/长者/病患分别累计时长。",
		"出生与成长：仅统计模拟开始后出生的居民；成长阈值取当前演化模式的幼年成长年龄。",
		"婚配边界：近亲按生物亲子边的共同祖先距离计算（4 步以内视为近亲范围，即至堂表亲）；跨氏族/跨部落依据婚姻事件发生时的组织归属快照，缺失则记为未知，不做推测。",
		"时间轴快照：按居民出生/死亡 tick、组织建立/解体 tick 与关系边起止 tick 还原当时状态；结算只读，不改变世界状态。",
	]
