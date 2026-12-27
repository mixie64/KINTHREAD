class_name KinshipSystem
extends RefCounted
## 亲属行为规则（P1-2B1.1）：伴侣关系的形成与结束。
## 形成采用「双方互选 + 统一候选配对排序 + 冲突处理」：
##   1. 收集合格居民（存活、达到最低年龄、未超活跃伴侣上限）
##   2. 每位居民在合格对象中按「熟悉度 → 近期互动 → 互动次数 → 种子派生哈希」排序，取前 K 个作为自己的候选
##   3. 只有互相进入对方候选集的配对才成为候选配对（单方面选择不成立）
##   4. 所有候选配对统一排序后贪心匹配：每人每个检查周期最多形成一段新关系，已被占用者跳过
## 只读 RelationshipSystem 的熟悉度与互动历史，只写 Genealogy 的 partnership 边与世界历史事件。
## 不改变家族归属、住所、产权，也不建立任何亲子关系。

const QUANT := 10000.0

var _agents: Array
var _families: Dictionary
var _genealogy: Genealogy
var _relationships: RelationshipSystem
var _history: WorldHistory
var _stats: Dictionary
var _cfg: Dictionary
var _seed_value: int = 0
var _love_announced: Dictionary = {}
var _society: SocietySystem = null
## 本 tick 新形成的婚姻边，供 WorldSimulator 交给 ResidenceSystem 安排婚后居住
var _new_marriage_edges: Array = []
## 世界级允许的婚姻形式；未显式配置时保持旧的「按氏族制度上限」行为（兼容直接构造的单元测试）
var _allowed_marriage_forms: Array = ["monogamy"]
var _allowed_forms_configured: bool = false
var _agent_lookup: Dictionary = {}


func bind_agent_lookup(lookup: Dictionary) -> void:
	_agent_lookup = lookup


func setup(agents: Array, families: Dictionary, genealogy: Genealogy, relationships: RelationshipSystem, history: WorldHistory, stats: Dictionary, cfg: Dictionary, seed_value: int = 0, society: SocietySystem = null) -> void:
	_agents = agents
	_families = families
	_genealogy = genealogy
	_relationships = relationships
	_history = history
	_stats = stats
	_cfg = cfg
	_seed_value = seed_value
	_society = society


## 刷新亲属/伴侣配置（切换演化模式时调用）。
func set_config(cfg: Dictionary) -> void:
	_cfg = cfg


## 设置本世界允许的婚姻形式（来自创世菜单 / 存档恢复）。
func set_allowed_marriage_forms(forms: Array) -> void:
	_allowed_marriage_forms = KinshipInstitution.normalize_allowed_marriage_forms(forms)
	_allowed_forms_configured = true


func allowed_marriage_forms() -> Array:
	return _allowed_marriage_forms.duplicate()


func _group_marriage_allowed() -> bool:
	return _allowed_forms_configured and _allowed_marriage_forms.has(KinshipInstitution.PARTNERSHIP_GROUP_MARRIAGE)


## 有效伴侣上限：制度上限决定实际可容纳数量，世界级允许的婚姻形式决定是否允许多偶。
## - 一夫一妻：所有性别上限 1
## - 一夫多妻：男性可用制度上限，女性 1
## - 一妻多夫：女性可用制度上限，男性 1
## - 群婚：走独立集团逻辑，不增加两两伴侣边上限
func _max_partners(agent: Agent) -> int:
	var inst_cap := 1
	if _society != null:
		inst_cap = _society.max_partnerships_for_agent(agent)
	else:
		inst_cap = maxi(int(_cfg.get("max_active_partnerships", 1)), 1)
	if not _allowed_forms_configured:
		return inst_cap
	var has_pair_form := _allowed_marriage_forms.has(KinshipInstitution.PARTNERSHIP_MONOGAMY) \
		or _allowed_marriage_forms.has(KinshipInstitution.PARTNERSHIP_POLYGYNY) \
		or _allowed_marriage_forms.has(KinshipInstitution.PARTNERSHIP_POLYANDRY)
	if not has_pair_form:
		return 0
	if agent.sex == "male" and _allowed_marriage_forms.has(KinshipInstitution.PARTNERSHIP_POLYGYNY):
		return inst_cap
	if agent.sex == "female" and _allowed_marriage_forms.has(KinshipInstitution.PARTNERSHIP_POLYANDRY):
		return inst_cap
	return 1


## 婚配限制：近亲排除 + 所属制度提供的婚配范围（如氏族外婚/内婚）。制度只影响许可，不改变个体关系事实。
func _marriage_allowed(a: Agent, b: Agent, kin_depth: int) -> bool:
	# 默认只允许异性结为伴侣（保障小规模人口的繁衍；可在配置中关闭）
	if bool(_cfg.get("partnership_require_opposite_sex", true)) and a.sex == b.sex:
		return false
	if _genealogy.is_close_kin(a.id, b.id, kin_depth):
		return false
	# 直系祖先/后代在任何深度都排除（即使近亲判定深度放宽到 1，也避免祖孙配对）
	if _genealogy.is_ancestor(a.id, b.id) or _genealogy.is_ancestor(b.id, a.id):
		return false
	if _society != null:
		var inst := _society.institution_for_agent(a)
		var mrule := inst.marriage_rule if inst != null else ""
		var clan_a: Clan = _society.clans.get(a.clan_id, null) if a.clan_id >= 0 else null
		if clan_a != null and clan_a.marriage_rule_override != "":
			mrule = clan_a.marriage_rule_override
		if mrule == KinshipInstitution.MARRIAGE_CLAN_EXOGAMY:
			var clans_a: Array[int] = _society.agent_clan_ids(a)
			for cid in _society.agent_clan_ids(b):
				if clans_a.has(cid):
					return false
		elif mrule == KinshipInstitution.MARRIAGE_CLAN_ENDOGAMY:
			var clans_a2: Array[int] = _society.agent_clan_ids(a)
			var clans_b2: Array[int] = _society.agent_clan_ids(b)
			if not clans_a2.is_empty() and not clans_b2.is_empty():
				var shared := false
				for cid in clans_a2:
					if clans_b2.has(cid):
						shared = true
						break
				if not shared:
					return false
	return true


func _q(value: float) -> float:
	return round(value * QUANT) / QUANT


func _bump(key: String, amount: float) -> void:
	_stats[key] = _q(float(_stats.get(key, 0.0)) + amount)


func _agent_by_id(agent_id: int) -> Agent:
	if not _agent_lookup.is_empty():
		return _agent_lookup.get(agent_id, null)
	for agent_v in _agents:
		var a: Agent = agent_v
		if a.id == agent_id:
			return a
	return null


## 种子派生的确定性平局排序值：不依赖 Agent ID 顺序，也不消耗命名随机流。
func _pair_tie(a: int, b: int, tick: int) -> int:
	var lo := mini(a, b)
	var hi := maxi(a, b)
	var h: int = ((lo * 73856093) & 0x7FFFFFFF) ^ ((hi * 19349663) & 0x7FFFFFFF) ^ ((tick * 83492791) & 0x7FFFFFFF) ^ ((_seed_value * 2654435761) & 0x7FFFFFFF)
	h = ((h ^ (h >> 13)) * 1274126177) & 0x7FFFFFFF
	h = (h ^ (h >> 16)) & 0x7FFFFFFF
	return h


## 候选/配对排序：熟悉度高优先 → 距最近一次互动更近优先 → 互动次数多优先 → 种子派生哈希 → id（最终兜底保证全序）。
func _cand_before(x: Dictionary, y: Dictionary) -> bool:
	if float(x["fam"]) != float(y["fam"]):
		return float(x["fam"]) > float(y["fam"])
	if int(x["gap"]) != int(y["gap"]):
		return int(x["gap"]) < int(y["gap"])
	if int(x["interactions"]) != int(y["interactions"]):
		return int(x["interactions"]) > int(y["interactions"])
	if int(x["tie"]) != int(y["tie"]):
		return int(x["tie"]) < int(y["tie"])
	if int(x["a"]) != int(y["a"]):
		return int(x["a"]) < int(y["a"])
	return int(x["b"]) < int(y["b"])


func _pair_before(x: Dictionary, y: Dictionary) -> bool:
	if float(x["fam"]) != float(y["fam"]):
		return float(x["fam"]) > float(y["fam"])
	if int(x["gap"]) != int(y["gap"]):
		return int(x["gap"]) < int(y["gap"])
	if int(x["interactions"]) != int(y["interactions"]):
		return int(x["interactions"]) > int(y["interactions"])
	if int(x["tie"]) != int(y["tie"]):
		return int(x["tie"]) < int(y["tie"])
	if int(x["a"]) != int(y["a"]):
		return int(x["a"]) < int(y["a"])
	return int(x["b"]) < int(y["b"])


## 青年交往：定期让附近尚未成对的合适成年人相互认识（增加熟悉度），
## 使小规模人群也能逐渐形成伴侣关系；不直接建立伴侣边，仍由后续互选与阈值判定。
func _apply_courtship(tick: int) -> void:
	var c_interval := int(_cfg.get("courtship_interval_ticks", 0))
	if c_interval <= 0 or tick % c_interval != 0:
		return
	var radius := maxi(int(_cfg.get("courtship_radius", 12)), 0)
	var gain := float(_cfg.get("courtship_familiarity", 1.0))
	var min_age := float(_cfg.get("partnership_min_age", 16.0))
	var max_age := float(_cfg.get("partnership_max_age", 0.0))
	var kin_depth := maxi(int(_cfg.get("partnership_close_kin_depth", 1)), 1)
	var singles: Array = []
	for agent_v in _agents:
		var a: Agent = agent_v
		if not a.alive or a.age < min_age:
			continue
		if max_age > 0.0 and a.age > max_age:
			continue
		if not _genealogy.marriage_group_of(a.id).is_empty():
			continue
		var cap_a := _max_partners(a)
		var active_a := _genealogy.active_partnerships(a.id)
		if _group_marriage_allowed():
			# 开放群婚时，即使两两伴侣上限为 0，单身者也要继续交往以便形成群婚集团
			if not active_a.is_empty() and active_a.size() >= maxi(cap_a, 1):
				continue
		elif active_a.size() >= cap_a:
			continue
		singles.append(a)
	for i in range(singles.size()):
		for j in range(i + 1, singles.size()):
			var a: Agent = singles[i]
			var b: Agent = singles[j]
			# 先做便宜的曼哈顿距离筛选，再做代价较高的近亲/氏族婚配规则判定
			if absi(a.x - b.x) + absi(a.y - b.y) > radius:
				continue
			if not _marriage_allowed(a, b, kin_depth):
				continue
			_relationships.record_social_interaction(a.id, b.id, gain, tick)
			_maybe_announce_love(a, b, tick)


func _maybe_announce_love(a: Agent, b: Agent, tick: int) -> void:
	var key := "%d_%d" % [mini(a.id, b.id), maxi(a.id, b.id)]
	if _love_announced.has(key):
		return
	var rec: Dictionary = _relationships.record(a.id, b.id)
	var threshold := float(_cfg.get("familiarity_threshold", 3.0))
	if float(rec.get("familiarity", 0.0)) < threshold:
		return
	_love_announced[key] = true
	if _history != null:
		_history.add_event(
			tick, "love_started",
			"%s 与 %s 相爱了。" % [a.display_name(), b.display_name()],
			a.x, a.y, [a.id, b.id], -1, -1,
			{"a": a.id, "b": b.id}, WorldHistory.SOURCE_AGENT
		)


## 取出并清空本 tick 新形成的婚姻边。
func take_new_marriages() -> Array:
	var out := _new_marriage_edges.duplicate()
	_new_marriage_edges.clear()
	return out


## 从历史事件恢复已播报过的恋爱对，避免读档后重复播报。
func rebuild_love_announced(history: WorldHistory) -> void:
	_love_announced.clear()
	if history == null:
		return
	for ev_v in history.events_of_type("love_started"):
		var d: Variant = (ev_v as Dictionary).get("data", {})
		if d is Dictionary:
			var a := int((d as Dictionary).get("a", -1))
			var b := int((d as Dictionary).get("b", -1))
			if a >= 0 and b >= 0:
				_love_announced["%d_%d" % [mini(a, b), maxi(a, b)]] = true


## 伴侣形成判定：每 partnership_check_interval tick 执行一次。
func update_partnerships(tick: int) -> void:
	var interval := maxi(int(_cfg.get("partnership_check_interval", 10)), 1)
	if tick % interval != 0:
		return
	_apply_courtship(tick)
	var min_age := float(_cfg.get("partnership_min_age", 16.0))
	var partner_max_age := float(_cfg.get("partnership_max_age", 0.0))
	var threshold := float(_cfg.get("familiarity_threshold", 8.0))
	var recent_ticks := int(_cfg.get("partnership_recent_interaction_ticks", 80))
	var kin_depth := maxi(int(_cfg.get("partnership_close_kin_depth", 2)), 1)
	var max_candidates := maxi(int(_cfg.get("partnership_max_candidates", 3)), 1)

	# 1. 合格居民集合
	var eligible: Dictionary = {}
	var eligible_list: Array = []
	for agent_v in _agents:
		var a: Agent = agent_v
		if not a.alive or a.age < min_age:
			continue
		if partner_max_age > 0.0 and a.age > partner_max_age:
			continue
		if not _genealogy.marriage_group_of(a.id).is_empty():
			continue
		if _genealogy.active_partnerships(a.id).size() >= _max_partners(a):
			continue
		eligible[a.id] = a
		eligible_list.append(a)

	# 预先缓存每位合格居民的活跃伴侣集合与上限，避免在候选循环中反复扫描谱系边
	var active_cache: Dictionary = {}
	for a_v in eligible_list:
		var a0: Agent = a_v
		active_cache[a0.id] = _genealogy.active_partnerships(a0.id)
	# 2. 每位居民自己的合格候选（按偏好排序取前 K 个）
	var prefs: Dictionary = {}  # agent_id -> {partner_id: true}
	for a_v in eligible_list:
		var a: Agent = a_v
		var active: Array = active_cache.get(a.id, [])
		var cands: Array = []
		for rec_v in _relationships.records_of(a.id):
			var rec: Dictionary = rec_v
			var b_id := int(rec["b"]) if int(rec["a"]) == a.id else int(rec["a"])
			if b_id == a.id or not eligible.has(b_id) or active.has(b_id):
				continue
			# 先做便宜的熟悉度/时间筛选，再做昂贵的近亲与婚配规则判定
			var fam := float(rec["familiarity"])
			if fam < threshold - 0.0001:
				continue
			var last_inter := int(rec.get("last_interaction_tick", -1))
			if last_inter < 0 or tick - last_inter > recent_ticks:
				continue
			var b_cand := _agent_by_id(b_id)
			if b_cand == null or (active_cache.get(b_id, []) as Array).size() >= _max_partners(b_cand):
				continue
			if not _marriage_allowed(a, b_cand, kin_depth):
				continue
			cands.append({
				"a": mini(a.id, b_id),
				"b": maxi(a.id, b_id),
				"fam": fam,
				"gap": tick - last_inter,
				"interactions": int(rec.get("interactions", 0)),
				"tie": _pair_tie(a.id, b_id, tick),
			})
		cands.sort_custom(_cand_before)
		var top: Dictionary = {}
		for i in range(mini(max_candidates, cands.size())):
			var b_id := int((cands[i] as Dictionary)["b"]) if int((cands[i] as Dictionary)["a"]) == a.id else int((cands[i] as Dictionary)["a"])
			top[b_id] = true
		prefs[a.id] = top

	# 3. 互相进入对方候选集的配对才是候选配对（单方面选择不成立）
	var mutual: Array = []
	for a_v in eligible_list:
		var a: Agent = a_v
		var top_a: Dictionary = prefs.get(a.id, {})
		for b_id_v in top_a.keys():
			var b_id := int(b_id_v)
			if b_id <= a.id:
				continue
			var top_b: Dictionary = prefs.get(b_id, {})
			if not top_b.has(a.id):
				continue
			var rec: Dictionary = _relationships.record(a.id, b_id)
			var last_inter := int(rec.get("last_interaction_tick", -1))
			mutual.append({
				"a": a.id,
				"b": b_id,
				"fam": float(rec.get("familiarity", 0.0)),
				"gap": tick - last_inter,
				"interactions": int(rec.get("interactions", 0)),
				"tie": _pair_tie(a.id, b_id, tick),
			})
	if not mutual.is_empty():
		_bump("partnership_candidates", float(mutual.size()))

	# 4. 统一排序 + 冲突处理：每人每个检查周期最多形成一段新关系
	mutual.sort_custom(_pair_before)
	var matched: Dictionary = {}
	for pair_v in mutual:
		var p: Dictionary = pair_v
		var a_id := int(p["a"])
		var b_id := int(p["b"])
		if matched.has(a_id) or matched.has(b_id):
			continue
		var a: Agent = eligible.get(a_id, null)
		var b: Agent = eligible.get(b_id, null)
		if a == null or b == null:
			continue
		if _genealogy.active_partnerships(a_id).size() >= _max_partners(a) or _genealogy.active_partnerships(b_id).size() >= _max_partners(b):
			continue
		var edge_id := _genealogy.add_partnership_edge(a_id, b_id, tick)
		if edge_id <= 0:
			continue
		matched[a_id] = true
		matched[b_id] = true
		_new_marriage_edges.append({"edge_id": edge_id, "a": a_id, "b": b_id})
		_bump("partnerships_formed", 1.0)
		if _history != null:
			# 记录婚姻发生时的组织归属快照（供 B5 婚姻网络按历史归属统计；不影响任何亲属或组织规则）
			var clan_a := a.clan_id
			var clan_b := b.clan_id
			var tribe_a := -1
			var tribe_b := -1
			if _society != null:
				var ca_obj: Clan = _society.clans.get(clan_a, null) if clan_a >= 0 else null
				if ca_obj != null and ca_obj.is_active() and ca_obj.tribe_id >= 0:
					tribe_a = ca_obj.tribe_id
				var cb_obj: Clan = _society.clans.get(clan_b, null) if clan_b >= 0 else null
				if cb_obj != null and cb_obj.is_active() and cb_obj.tribe_id >= 0:
					tribe_b = cb_obj.tribe_id
			_history.add_event(
				tick, "partnership_formed",
				"%s 与 %s 在长期共同劳动中彼此选择，结为伴侣。" % [a.display_name(), b.display_name()],
				a.x, a.y, [a_id, b_id], -1, -1,
				{"a": a_id, "b": b_id, "familiarity": _q(float(p["fam"])), "interactions": int(p["interactions"]), "clan_a": clan_a, "clan_b": clan_b, "tribe_a": tribe_a, "tribe_b": tribe_b},
				WorldHistory.SOURCE_AGENT
			)
	_update_marriage_groups(tick, min_age, partner_max_age, threshold, recent_ticks, kin_depth)


## 群婚集团：成员资格独立保存，不建立两两伴侣边；支持形成、扩大、成员死亡后缩小/解散。
func _update_marriage_groups(tick: int, min_age: float, partner_max_age: float, threshold: float, recent_ticks: int, kin_depth: int) -> void:
	if not _group_marriage_allowed():
		return
	var singles: Array = []
	for agent_v in _agents:
		var a: Agent = agent_v
		if not a.alive or a.age < min_age:
			continue
		if partner_max_age > 0.0 and a.age > partner_max_age:
			continue
		if not _genealogy.marriage_group_of(a.id).is_empty():
			continue
		if not _genealogy.active_partnerships(a.id).is_empty():
			continue
		singles.append(a)
	if singles.is_empty():
		return
	# 1) 现有集团扩大：优先吸收与所有异性成员都熟悉且符合婚配限制的单身者
	for g_v in _genealogy.active_marriage_groups():
		var g: Dictionary = g_v
		var gid := int(g["id"])
		var members: Array = g["member_ids"]
		if members.size() >= 6:
			continue
		var best_a: Agent = null
		var best_fam := -1.0
		for s_v in singles:
			var s: Agent = s_v
			if not _genealogy.marriage_group_of(s.id).is_empty() or not _genealogy.active_partnerships(s.id).is_empty():
				continue
			var ok := true
			var has_opposite := false
			var fam_sum := 0.0
			for mid_v in members:
				var m := _agent_by_id(int(mid_v))
				if m == null or not m.alive or m.sex == s.sex:
					continue
				has_opposite = true
				if not _marriage_allowed(s, m, kin_depth):
					ok = false
					break
				var fam := _recent_familiarity(s.id, m.id, tick, threshold, recent_ticks)
				if fam < 0.0:
					ok = false
					break
				fam_sum += fam
			if ok and has_opposite and fam_sum > best_fam:
				best_fam = fam_sum
				best_a = s
		if best_a != null and _genealogy.add_marriage_group_member(gid, best_a.id, tick):
			_bump("marriage_groups_expanded", 1.0)
			if _history != null:
				_history.add_event(
					tick, "marriage_group_expanded",
					"%s 加入群婚集团 #%d。" % [best_a.display_name(), gid],
					best_a.x, best_a.y, [best_a.id], -1, -1,
					{"group_id": gid, "agent_id": best_a.id, "member_ids": _genealogy.marriage_group_members(gid)},
					WorldHistory.SOURCE_AGENT
				)
	# 2) 新集团形成：至少 2 男 2 女，成员间有足够熟悉度且遵守近亲/婚配限制
	var used: Dictionary = {}
	for seed_v in singles:
		var seed: Agent = seed_v
		if used.has(seed.id) or not _genealogy.marriage_group_of(seed.id).is_empty():
			continue
		if not _genealogy.active_partnerships(seed.id).is_empty():
			continue
		var opp_cands: Array = []
		for s_v2 in singles:
			var s2: Agent = s_v2
			if s2.id == seed.id or used.has(s2.id) or s2.sex == seed.sex:
				continue
			if not _genealogy.marriage_group_of(s2.id).is_empty() or not _genealogy.active_partnerships(s2.id).is_empty():
				continue
			if not _marriage_allowed(seed, s2, kin_depth):
				continue
			var fam2 := _recent_familiarity(seed.id, s2.id, tick, threshold, recent_ticks)
			if fam2 < 0.0:
				continue
			opp_cands.append({"agent": s2, "fam": fam2})
		if opp_cands.size() < 2:
			continue
		opp_cands.sort_custom(func(x: Dictionary, y: Dictionary) -> bool:
			if float(x["fam"]) != float(y["fam"]):
				return float(x["fam"]) > float(y["fam"])
			return int((x["agent"] as Agent).id) < int((y["agent"] as Agent).id)
		)
		var opp1: Agent = opp_cands[0]["agent"]
		var opp2: Agent = opp_cands[1]["agent"]
		# 再找一名与 seed 同性、且与两位异性都熟悉且合法的成员
		var same_pick: Agent = null
		var same_best := -1.0
		for s_v3 in singles:
			var s3: Agent = s_v3
			if s3.id == seed.id or used.has(s3.id) or s3.sex != seed.sex:
				continue
			if not _genealogy.marriage_group_of(s3.id).is_empty() or not _genealogy.active_partnerships(s3.id).is_empty():
				continue
			if not _marriage_allowed(s3, opp1, kin_depth) or not _marriage_allowed(s3, opp2, kin_depth):
				continue
			var f1 := _recent_familiarity(s3.id, opp1.id, tick, threshold, recent_ticks)
			var f2 := _recent_familiarity(s3.id, opp2.id, tick, threshold, recent_ticks)
			if f1 < 0.0 or f2 < 0.0:
				continue
			if f1 + f2 > same_best:
				same_best = f1 + f2
				same_pick = s3
		if same_pick == null:
			continue
		var member_ids := [seed.id, same_pick.id, opp1.id, opp2.id]
		member_ids.sort()
		var new_gid := _genealogy.create_marriage_group(member_ids, tick)
		if new_gid > 0:
			for mid_v2 in member_ids:
				used[int(mid_v2)] = true
			_bump("marriage_groups_formed", 1.0)
			if _history != null:
				_history.add_event(
					tick, "marriage_group_formed",
					"%s、%s、%s、%s 组成群婚集团 #%d。" % [
						_agent_by_id(int(member_ids[0])).display_name(), _agent_by_id(int(member_ids[1])).display_name(),
						_agent_by_id(int(member_ids[2])).display_name(), _agent_by_id(int(member_ids[3])).display_name(), new_gid,
					],
					seed.x, seed.y, member_ids, -1, -1,
					{"group_id": new_gid, "member_ids": member_ids.duplicate()},
					WorldHistory.SOURCE_AGENT
				)


func _recent_familiarity(a_id: int, b_id: int, tick: int, threshold: float, recent_ticks: int) -> float:
	var rec: Dictionary = _relationships.record(a_id, b_id)
	var fam := float(rec.get("familiarity", 0.0))
	if fam < threshold - 0.0001:
		return -1.0
	var last_inter := int(rec.get("last_interaction_tick", -1))
	if last_inter < 0 or tick - last_inter > recent_ticks:
		return -1.0
	return fam


func _handle_group_death(a: Agent, tick: int) -> void:
	var g: Dictionary = _genealogy.marriage_group_of(a.id)
	if g.is_empty():
		return
	var gid := int(g["id"])
	_genealogy.remove_marriage_group_member(gid, a.id, tick, "death")
	var g2: Dictionary = _genealogy.marriage_groups.get(gid, {})
	if g2.is_empty():
		return
	var dissolved := int(g2.get("until_tick", -1)) >= 0
	if not dissolved:
		var males := 0
		var females := 0
		for mid_v in g2.get("member_ids", []):
			var ag := _agent_by_id(int(mid_v))
			if ag != null and ag.alive:
				if ag.sex == "male":
					males += 1
				elif ag.sex == "female":
					females += 1
		if males == 0 or females == 0:
			_genealogy.dissolve_marriage_group(gid, tick, "no_opposite_sex")
			dissolved = true
	if _history != null:
		if dissolved:
			_bump("marriage_groups_dissolved", 1.0)
			_history.add_event(
				tick, "marriage_group_dissolved",
				"%s 死亡后，群婚集团 #%d 解散。" % [a.display_name(), gid],
				a.x, a.y, [a.id], -1, -1,
				{"group_id": gid, "agent_id": a.id, "reason": "death"},
				WorldHistory.SOURCE_NATURAL
			)
		else:
			_bump("marriage_groups_shrunk", 1.0)
			_history.add_event(
				tick, "marriage_group_shrunk",
				"%s 死亡后，群婚集团 #%d 剩余 %d 名成员。" % [a.display_name(), gid, _genealogy.marriage_group_members(gid).size()],
				a.x, a.y, [a.id], -1, -1,
				{"group_id": gid, "agent_id": a.id, "member_ids": _genealogy.marriage_group_members(gid)},
				WorldHistory.SOURCE_NATURAL
			)


## 死亡收尾：一方死亡时结束活跃伴侣关系（保留历史边，记录 partnership_ended 事件）。
func handle_death(a: Agent, tick: int) -> void:
	if a == null:
		return
	_handle_group_death(a, tick)
	for edge_v in _genealogy.partnership_edges(a.id):
		var e: Dictionary = edge_v
		if int(e["until_tick"]) >= 0:
			continue
		var edge_id := int(e["id"])
		if not _genealogy.end_partnership_edge(edge_id, tick, "death"):
			continue
		_bump("partnerships_ended", 1.0)
		var other_id := int(e["b"]) if int(e["a"]) == a.id else int(e["a"])
		var pair_ids := [mini(a.id, other_id), maxi(a.id, other_id)]
		if _history != null:
			_history.add_event(
				tick, "partnership_ended",
				"%s 与 %s 的伴侣关系因 %s 死亡而结束。" % [
					_agent_by_id(int(pair_ids[0])).display_name(), _agent_by_id(int(pair_ids[1])).display_name(), a.display_name(),
				],
				a.x, a.y, pair_ids, -1, -1,
				{"a": int(e["a"]), "b": int(e["b"]), "reason": "death"},
				WorldHistory.SOURCE_NATURAL
			)


func on_deaths(tick: int) -> void:
	for agent_v in _agents:
		var a: Agent = agent_v
		if a.alive or a.death_tick != tick:
			continue
		handle_death(a, tick)
