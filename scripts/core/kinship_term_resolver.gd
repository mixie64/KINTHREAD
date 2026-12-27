class_name KinshipTermResolver
extends RefCounted
## 亲属称谓计算模块（独立于 UI）：只读取 Genealogy 中已有的生物亲子、社会亲子、伴侣、群婚与照料关系，
## 按真实关系路径推导标准中文称谓、类别、父系/母系来源、代际距离与关系性质。
## 不修改任何亲属事实；信息不足时给出宽泛称谓并标记 uncertain。

const CAT_ANCESTOR := "直系祖先"
const CAT_DESCENDANT := "直系后代"
const CAT_SIBLING := "同辈亲属"
const CAT_PATERNAL := "父系旁系亲属"
const CAT_MATERNAL := "母系旁系亲属"
const CAT_AFFINAL := "婚姻及姻亲关系"
const CAT_SOCIAL := "社会亲属关系"
const CATEGORY_ORDER := [CAT_ANCESTOR, CAT_DESCENDANT, CAT_SIBLING, CAT_PATERNAL, CAT_MATERNAL, CAT_AFFINAL, CAT_SOCIAL]

var _sim: WorldSimulator = null
var _g: Genealogy = null
var _ego: Agent = null
var _ego_id: int = -1


## 解析 Ego 与目标居民之间所有可推导的亲属关系（保留多重路径，如既是表亲又是姻亲）。
static func resolve(sim: WorldSimulator, ego_id: int, target_id: int) -> Array:
	var r := KinshipTermResolver.new()
	if not r._setup(sim, ego_id):
		return []
	if target_id < 0 or target_id == ego_id:
		return []
	return r._resolve_target(target_id)


## 构建 Ego 的三代亲属网络（默认上方两代、下方两代），返回节点、分组条目与包含集合。
static func build_ego_view(sim: WorldSimulator, ego_id: int, max_up: int = 2, max_down: int = 2) -> Dictionary:
	var empty := {"ego_id": ego_id, "entries": [], "by_agent": {}, "paths_by_target": {}, "included_ids": {ego_id: true} if ego_id >= 0 else {}}
	var r := KinshipTermResolver.new()
	if not r._setup(sim, ego_id):
		return empty
	var candidates := r._candidate_ids()
	var entries: Array = []
	var by_agent: Dictionary = {}
	var paths_by_target: Dictionary = {}
	var included: Dictionary = {ego_id: true}
	for cid_v in candidates:
		var cid := int(cid_v)
		if cid == ego_id:
			continue
		var interps := r._resolve_target(cid)
		var valid: Array = []
		for it_v in interps:
			var it: Dictionary = it_v
			var gd := int(it.get("generation_delta", 0))
			if gd < -max_up or gd > max_down:
				continue
			valid.append(it)
		if valid.is_empty():
			continue
		included[cid] = true
		paths_by_target[cid] = valid
		var a := sim.find_agent(cid)
		if a == null:
			continue
		for it2_v in valid:
			var it2: Dictionary = it2_v
			var entry := it2.duplicate(true)
			entry["agent_id"] = cid
			entry["name"] = a.display_name()
			entry["sex"] = a.sex
			entry["age"] = int(a.age)
			entry["alive"] = a.alive
			entries.append(entry)
		if not by_agent.has(cid):
			by_agent[cid] = valid
	# 按类别固定顺序、同类按代际距离与姓名排序
	entries.sort_custom(func(x: Dictionary, y: Dictionary) -> bool:
		var ci_x := CATEGORY_ORDER.find(str(x.get("category", "")))
		var ci_y := CATEGORY_ORDER.find(str(y.get("category", "")))
		if ci_x != ci_y:
			return ci_x < ci_y
		if int(x.get("generation_delta", 0)) != int(y.get("generation_delta", 0)):
			return int(x.get("generation_delta", 0)) < int(y.get("generation_delta", 0))
		if int(x["agent_id"]) != int(y["agent_id"]):
			return int(x["agent_id"]) < int(y["agent_id"])
		return str(x.get("term", "")) < str(y.get("term", ""))
	)
	return {
		"ego_id": ego_id, "entries": entries, "by_agent": by_agent,
		"paths_by_target": paths_by_target, "included_ids": included,
	}


func _setup(sim: WorldSimulator, ego_id: int) -> bool:
	if sim == null or sim.genealogy == null:
		return false
	var ego := sim.find_agent(ego_id)
	if ego == null:
		return false
	_sim = sim
	_g = sim.genealogy
	_ego = ego
	_ego_id = ego_id
	return true


# ============ 基础查询 ============

func _agent(aid: int) -> Agent:
	return _sim.find_agent(aid)


func _is_male(aid: int) -> bool:
	var a := _agent(aid)
	return a != null and a.sex == "male"


func _is_female(aid: int) -> bool:
	var a := _agent(aid)
	return a != null and a.sex == "female"


func _sex_word(aid: int, male_w: String, female_w: String, neutral_w: String) -> String:
	if _is_male(aid):
		return male_w
	if _is_female(aid):
		return female_w
	return neutral_w


func _is_older(than_ego_id: int) -> bool:
	var a := _agent(than_ego_id)
	if a == null:
		return false
	if a.birth_tick != _ego.birth_tick:
		return a.birth_tick < _ego.birth_tick
	return a.id < _ego.id


func _is_older_than(aid: int, ref_id: int) -> bool:
	var a := _agent(aid)
	var b := _agent(ref_id)
	if a == null or b == null:
		return false
	if a.birth_tick != b.birth_tick:
		return a.birth_tick < b.birth_tick
	return a.id < b.id


func _bio_siblings_of(person_id: int) -> Array:
	var out: Array = []
	var p_bio := _g.biological_parents(person_id)
	for p in p_bio:
		for c in _g.children(int(p), false):
			if int(c) != person_id and not out.has(int(c)):
				out.append(int(c))
	out.sort()
	return out


func _social_parent_edges(child_id: int) -> Array:
	var out: Array = []
	for e_v in _g.edges:
		var e: Dictionary = e_v
		if str(e["type"]) == Genealogy.TYPE_PARENT_SOCIAL and int(e["b"]) == child_id:
			out.append(e)
	return out


func _social_child_edges(parent_id: int) -> Array:
	var out: Array = []
	for e_v in _g.edges:
		var e: Dictionary = e_v
		if str(e["type"]) == Genealogy.TYPE_PARENT_SOCIAL and int(e["a"]) == parent_id:
			out.append(e)
	return out


func _add(out: Array, term: String, category: String, side: String, gen_delta: int, nature: String, path: Array, uncertain: bool = false) -> void:
	if term == "":
		return
	for it_v in out:
		var it: Dictionary = it_v
		if str(it["term"]) == term and str(it["category"]) == category and str(it["nature"]) == nature and str(it["side"]) == side:
			return
	out.append({
		"term": term, "category": category, "side": side,
		"generation_delta": gen_delta, "nature": nature,
		"path": path.duplicate(), "uncertain": uncertain,
	})


func _sibling_base(ego_id: int, other_id: int) -> String:
	var older := _is_older(other_id)
	if _is_male(other_id):
		return "哥哥" if older else "弟弟"
	if _is_female(other_id):
		return "姐姐" if older else "妹妹"
	return "兄弟姐妹"


func _cousin_term(other_id: int) -> String:
	var older := _is_older(other_id)
	if _is_male(other_id):
		return "堂哥" if older else "堂弟"
	if _is_female(other_id):
		return "堂姐" if older else "堂妹"
	return "堂兄弟姐妹"


func _biao_cousin_term(other_id: int) -> String:
	var older := _is_older(other_id)
	if _is_male(other_id):
		return "表哥" if older else "表弟"
	if _is_female(other_id):
		return "表姐" if older else "表妹"
	return "表兄弟姐妹"


# ============ 单个目标的关系解析 ============

func _resolve_target(tid: int) -> Array:
	var out: Array = []
	var t := _agent(tid)
	if t == null or tid == _ego_id:
		return out
	_resolve_ancestors(tid, out)
	_resolve_descendants(tid, out)
	_resolve_siblings(tid, out)
	_resolve_uncles_and_cousins(tid, out)
	_resolve_affinal(tid, out)
	_resolve_social(tid, out)
	return out


func _resolve_ancestors(tid: int, out: Array) -> void:
	# 生物父母
	for pid in _g.biological_parents(_ego_id):
		if int(pid) == tid:
			var term := _sex_word(tid, "父亲", "母亲", "父母（性别未知）")
			_add(out, term, CAT_ANCESTOR, "paternal" if _is_male(tid) else ("maternal" if _is_female(tid) else "none"), -1, "biological", [_ego_id, tid], term.contains("未知"))
	# 祖父母 / 外祖父母：按父母性别区分父系与母系
	for p_v in _g.biological_parents(_ego_id):
		var p := int(p_v)
		for gp_v in _g.biological_parents(p):
			var gp := int(gp_v)
			if gp == tid:
				if _is_male(p):
					_add(out, _sex_word(gp, "祖父", "祖母", "祖父母（性别未知）"), CAT_ANCESTOR, "paternal", -2, "biological", [_ego_id, p, tid])
				elif _is_female(p):
					_add(out, _sex_word(gp, "外祖父", "外祖母", "外祖父母（性别未知）"), CAT_ANCESTOR, "maternal", -2, "biological", [_ego_id, p, tid])
		# 曾祖父母
		for gp_v2 in _g.biological_parents(p):
			var gp2 := int(gp_v2)
			for ggp_v in _g.biological_parents(gp2):
				var ggp := int(ggp_v)
				if ggp == tid:
					if _is_male(p):
						_add(out, _sex_word(ggp, "曾祖父", "曾祖母", "曾祖父母（性别未知）"), CAT_ANCESTOR, "paternal", -3, "biological", [_ego_id, p, gp2, tid])
					elif _is_female(p):
						_add(out, _sex_word(ggp, "外曾祖父", "外曾祖母", "外曾祖父母（性别未知）"), CAT_ANCESTOR, "maternal", -3, "biological", [_ego_id, p, gp2, tid])


func _resolve_descendants(tid: int, out: Array) -> void:
	# 子女
	for c in _g.children(_ego_id, false):
		if int(c) == tid:
			_add(out, _sex_word(tid, "儿子", "女儿", "子女"), CAT_DESCENDANT, "none", 1, "biological", [_ego_id, tid])
	# 孙辈与曾孙辈（按路径中是否经过女儿区分内/外）
	for c_v in _g.children(_ego_id, false):
		var c := int(c_v)
		for gc_v in _g.children(c, false):
			var gc := int(gc_v)
			if gc == tid:
				if _is_male(c):
					_add(out, _sex_word(gc, "孙子", "孙女", "孙辈"), CAT_DESCENDANT, "paternal", 2, "biological", [_ego_id, c, tid])
				else:
					_add(out, _sex_word(gc, "外孙", "外孙女", "外孙辈"), CAT_DESCENDANT, "maternal", 2, "biological", [_ego_id, c, tid])
			for ggc_v in _g.children(gc, false):
				var ggc := int(ggc_v)
				if ggc == tid:
					if _is_male(c):
						_add(out, _sex_word(ggc, "曾孙", "曾孙女", "曾孙辈"), CAT_DESCENDANT, "paternal", 3, "biological", [_ego_id, c, gc, tid])
					else:
						_add(out, _sex_word(ggc, "外曾孙", "外曾孙女", "外曾孙辈"), CAT_DESCENDANT, "maternal", 3, "biological", [_ego_id, c, gc, tid])


func _resolve_siblings(tid: int, out: Array) -> void:
	if not _bio_siblings_of(_ego_id).has(tid):
		return
	var ego_bio := _g.biological_parents(_ego_id)
	var t_bio := _g.biological_parents(tid)
	var shared: Array = []
	for p in ego_bio:
		if t_bio.has(p):
			shared.append(int(p))
	if shared.is_empty():
		return
	var shared_male := false
	var shared_female := false
	var shared_unknown := false
	for p2 in shared:
		if _is_male(p2):
			shared_male = true
		elif _is_female(p2):
			shared_female = true
		else:
			shared_unknown = true
	var base := _sibling_base(_ego_id, tid)
	var full := shared.size() == ego_bio.size() and shared.size() == t_bio.size()
	if full:
		_add(out, base, CAT_SIBLING, "both", 0, "biological", [_ego_id, shared[0], tid])
	elif shared_male and not shared_female:
		_add(out, "同父异母" + base, CAT_SIBLING, "paternal", 0, "biological", [_ego_id, shared[0], tid])
	elif shared_female and not shared_male:
		_add(out, "同母异父" + base, CAT_SIBLING, "maternal", 0, "biological", [_ego_id, shared[0], tid])
	else:
		_add(out, base, CAT_SIBLING, "none", 0, "biological", [_ego_id, shared[0], tid], shared_unknown)


func _resolve_uncles_and_cousins(tid: int, out: Array) -> void:
	# 父母的兄弟姐妹（伯父/叔叔/姑姑、舅舅/姨妈）
	for p_v in _g.biological_parents(_ego_id):
		var p := int(p_v)
		var p_is_father := _is_male(p)
		var p_is_mother := _is_female(p)
		if not p_is_father and not p_is_mother:
			continue
		for sib_v in _bio_siblings_of(p):
			var sib := int(sib_v)
			if sib == _ego_id:
				continue
			if sib == tid:
				if p_is_father:
					if _is_male(sib):
						var term := "伯父" if _is_older_than(sib, p) else "叔叔"
						_add(out, term, CAT_PATERNAL, "paternal", -1, "biological", [_ego_id, p, tid])
					else:
						_add(out, _sex_word(sib, "姑姑", "姑姑", "父系旁系亲属（性别未知）"), CAT_PATERNAL, "paternal", -1, "biological", [_ego_id, p, tid])
				else:
					if _is_male(sib):
						_add(out, "舅舅", CAT_MATERNAL, "maternal", -1, "biological", [_ego_id, p, tid])
					else:
						_add(out, _sex_word(sib, "姨妈", "姨妈", "母系旁系亲属（性别未知）"), CAT_MATERNAL, "maternal", -1, "biological", [_ego_id, p, tid])
			# 堂/表兄弟姐妹（父母的兄弟姐妹的子女）
			for child_v in _g.children(sib, false):
				var child := int(child_v)
				if child == tid:
					if p_is_father and _is_male(sib):
						_add(out, _cousin_term(tid), CAT_PATERNAL, "paternal", 0, "biological", [_ego_id, p, sib, tid])
					elif p_is_father:
						_add(out, _biao_cousin_term(tid), CAT_PATERNAL, "paternal", 0, "biological", [_ego_id, p, sib, tid])
					else:
						_add(out, _biao_cousin_term(tid), CAT_MATERNAL, "maternal", 0, "biological", [_ego_id, p, sib, tid])
				# 堂侄/堂侄女、表侄/表侄女（堂表亲的子女）
				for gc_v in _g.children(child, false):
					var gc := int(gc_v)
					if gc == tid:
						var is_tang := p_is_father and _is_male(sib)
						var base := _sex_word(gc, "侄子", "侄女", "侄辈")
						var term2 := ("堂" if is_tang else "表") + base
						if is_tang:
							_add(out, term2, CAT_PATERNAL, "paternal", 1, "biological", [_ego_id, p, sib, child, tid])
						else:
							_add(out, term2, CAT_MATERNAL if p_is_mother else CAT_PATERNAL, "maternal" if p_is_mother else "paternal", 1, "biological", [_ego_id, p, sib, child, tid])
	# 兄弟姐妹的子女（侄子/侄女、外甥/外甥女）
	for sib_v2 in _bio_siblings_of(_ego_id):
		var sib2 := int(sib_v2)
		if sib2 == tid:
			continue
		for child_v2 in _g.children(sib2, false):
			var child2 := int(child_v2)
			if child2 != tid:
				continue
			if _is_male(sib2):
				_add(out, _sex_word(tid, "侄子", "侄女", "侄辈"), CAT_PATERNAL, "paternal", 1, "biological", [_ego_id, sib2, tid])
			else:
				_add(out, _sex_word(tid, "外甥", "外甥女", "外甥辈"), CAT_MATERNAL, "maternal", 1, "biological", [_ego_id, sib2, tid])


func _resolve_affinal(tid: int, out: Array) -> void:
	var t := _agent(tid)
	if t == null:
		return
	# 当前/历史配偶
	for e_v in _g.partnership_edges(_ego_id):
		var e: Dictionary = e_v
		var other := int(e["b"]) if int(e["a"]) == _ego_id else int(e["a"])
		if other != tid:
			continue
		var active := int(e["until_tick"]) < 0
		var term := ""
		if active:
			term = _sex_word(tid, "丈夫", "妻子", "配偶")
		else:
			term = _sex_word(tid, "前夫", "前妻", "前配偶")
		_add(out, term, CAT_AFFINAL, "none", 0, "affinal", [_ego_id, tid])
	# 群婚集团成员（不是两两婚姻边）
	var grp := _g.marriage_group_of(_ego_id)
	if not grp.is_empty() and (grp.get("member_ids", []) as Array).has(tid):
		_add(out, "群婚集团成员", CAT_AFFINAL, "none", 0, "group_marriage", [_ego_id, tid])
	# 配偶的父母、配偶的兄弟姐妹
	for pid_v in _g.active_partnerships(_ego_id):
		var pid := int(pid_v)
		var spouse_is_wife := _is_male(_ego_id) and _is_female(pid)
		var spouse_is_husband := _is_female(_ego_id) and _is_male(pid)
		for par_v in _g.parents(pid, true):
			var par := int(par_v)
			if par != tid:
				continue
			if spouse_is_wife:
				_add(out, _sex_word(tid, "岳父", "岳母", "配偶的父亲/母亲"), CAT_AFFINAL, "affinal", -1, "affinal", [_ego_id, pid, tid])
			elif spouse_is_husband:
				_add(out, _sex_word(tid, "公公", "婆婆", "配偶的父亲/母亲"), CAT_AFFINAL, "affinal", -1, "affinal", [_ego_id, pid, tid])
			else:
				_add(out, _sex_word(tid, "配偶的父亲", "配偶的母亲", "配偶的父母"), CAT_AFFINAL, "affinal", -1, "affinal", [_ego_id, pid, tid])
		for sib_v in _bio_siblings_of(pid):
			var sib := int(sib_v)
			if sib != tid:
				continue
			var term2 := ""
			if spouse_is_wife:
				if _is_male(sib):
					term2 = "内兄" if _is_older_than(sib, pid) else "内弟"
				else:
					term2 = "姨姐" if _is_older_than(sib, pid) else "姨妹"
			elif spouse_is_husband:
				if _is_male(sib):
					term2 = "大伯" if _is_older_than(sib, pid) else "小叔"
				else:
					term2 = "大姑" if _is_older_than(sib, pid) else "小姑"
			else:
				term2 = "配偶的兄弟姐妹"
			_add(out, term2, CAT_AFFINAL, "affinal", 0, "affinal", [_ego_id, pid, tid])
	# 子女的配偶
	for c_v in _g.children(_ego_id, false):
		var c := int(c_v)
		for pid2_v in _g.active_partnerships(c):
			if int(pid2_v) != tid:
				continue
			if _is_male(c):
				_add(out, _sex_word(tid, "儿媳", "儿媳", "子女的配偶"), CAT_AFFINAL, "affinal", 1, "affinal", [_ego_id, c, tid])
			else:
				_add(out, _sex_word(tid, "女婿", "女婿", "子女的配偶"), CAT_AFFINAL, "affinal", 1, "affinal", [_ego_id, c, tid])
	# 兄弟姐妹的配偶
	for sib2_v in _bio_siblings_of(_ego_id):
		var sib2 := int(sib2_v)
		for pid3_v in _g.active_partnerships(sib2):
			if int(pid3_v) != tid:
				continue
			var term3 := ""
			if _is_male(sib2):
				term3 = "嫂子" if _is_older(sib2) else "弟媳"
			else:
				term3 = "姐夫" if _is_older(sib2) else "妹夫"
			_add(out, term3, CAT_AFFINAL, "affinal", 0, "affinal", [_ego_id, sib2, tid])
	# 叔伯姑舅姨的配偶
	for p_v in _g.biological_parents(_ego_id):
		var p := int(p_v)
		for sib3_v in _bio_siblings_of(p):
			var sib3 := int(sib3_v)
			if sib3 == _ego_id:
				continue
			for pid4_v in _g.active_partnerships(sib3):
				if int(pid4_v) != tid:
					continue
				if _is_male(p):
					if _is_male(sib3):
						_add(out, "伯母" if _is_older_than(sib3, p) else "婶婶", CAT_AFFINAL, "paternal", -1, "affinal", [_ego_id, p, sib3, tid])
					else:
						_add(out, "姑父", CAT_AFFINAL, "paternal", -1, "affinal", [_ego_id, p, sib3, tid])
				else:
					if _is_male(sib3):
						_add(out, "舅妈", CAT_AFFINAL, "maternal", -1, "affinal", [_ego_id, p, sib3, tid])
					else:
						_add(out, "姨父", CAT_AFFINAL, "maternal", -1, "affinal", [_ego_id, p, sib3, tid])


func _resolve_social(tid: int, out: Array) -> void:
	# 社会父母（收养 / 继亲 / 其他社会认可）
	for e_v in _social_parent_edges(_ego_id):
		var e: Dictionary = e_v
		if int(e["a"]) != tid:
			continue
		var subtype := str(e.get("subtype", ""))
		var term := ""
		if subtype == "adoption":
			term = _sex_word(tid, "养父", "养母", "养父母")
		elif subtype == "step":
			term = _sex_word(tid, "继父", "继母", "继父母")
		else:
			term = _sex_word(tid, "社会父亲", "社会母亲", "社会父母")
		_add(out, term, CAT_SOCIAL, "none", -1, "social", [_ego_id, tid], subtype == "")
	# 社会子女（养子女 / 继子女 / 其他社会子女）
	for e_v2 in _social_child_edges(_ego_id):
		var e2: Dictionary = e_v2
		if int(e2["b"]) != tid:
			continue
		var subtype2 := str(e2.get("subtype", ""))
		var term2 := ""
		if subtype2 == "adoption":
			term2 = _sex_word(tid, "养子", "养女", "养子女")
		elif subtype2 == "step":
			term2 = _sex_word(tid, "继子", "继女", "继子女")
		else:
			term2 = _sex_word(tid, "社会儿子", "社会女儿", "社会子女")
		_add(out, term2, CAT_SOCIAL, "none", 1, "social", [_ego_id, tid], subtype2 == "")
	# 社会兄弟姐妹（通过社会父母共享，且不是已计算的生物兄弟姐妹）
	for e_v3 in _social_parent_edges(_ego_id):
		var sp := int((e_v3 as Dictionary)["a"])
		for c_v in _g.children(sp, true):
			var c := int(c_v)
			if c == tid and c != _ego_id:
				var sub3 := str((e_v3 as Dictionary).get("subtype", ""))
				var prefix := "养" if sub3 == "adoption" else ("继" if sub3 == "step" else "社会")
				_add(out, prefix + _sibling_base(_ego_id, tid), CAT_SOCIAL, "none", 0, "social", [_ego_id, sp, tid], sub3 == "")
	# 照料关系
	for e_v4 in _g.edges:
		var e4: Dictionary = e_v4
		if str(e4["type"]) != Genealogy.TYPE_CARE or int(e4["until_tick"]) >= 0:
			continue
		if int(e4["a"]) == _ego_id and int(e4["b"]) == tid:
			_add(out, "照料对象", CAT_SOCIAL, "none", 0, "social", [_ego_id, tid])
		elif int(e4["b"]) == _ego_id and int(e4["a"]) == tid:
			_add(out, "照料者", CAT_SOCIAL, "none", 0, "social", [_ego_id, tid])


# ============ 候选亲属集合（只围绕当前 Ego 的局部网络） ============

func _candidate_ids() -> Array:
	var ids: Dictionary = {_ego_id: true}
	var add := func(aid: int) -> void:
		if aid >= 0 and aid != _ego_id and _agent(aid) != null:
			ids[aid] = true
	# 祖先 / 后代（各三层，供 resolve 直接查询；build_ego_view 再按 max_up/max_down 过滤）
	var frontier: Array = [_ego_id]
	for depth in range(3):
		var nxt: Array = []
		for cur_v in frontier:
			for p in _g.biological_parents(int(cur_v)):
				add.call(int(p))
				nxt.append(int(p))
		frontier = nxt
	frontier = [_ego_id]
	for depth2 in range(3):
		var nxt2: Array = []
		for cur_v2 in frontier:
			for c in _g.children(int(cur_v2), false):
				add.call(int(c))
				nxt2.append(int(c))
		frontier = nxt2
	# 生物兄弟姐妹
	for sib_v in _bio_siblings_of(_ego_id):
		var sib := int(sib_v)
		add.call(sib)
		for c2 in _g.children(sib, false):
			add.call(int(c2))
	# 父母的兄弟姐妹、堂表亲、堂表侄辈
	for p_v in _g.biological_parents(_ego_id):
		var p := int(p_v)
		for sib2_v in _bio_siblings_of(p):
			var sib2 := int(sib2_v)
			if sib2 == _ego_id:
				continue
			add.call(sib2)
			for c3 in _g.children(sib2, false):
				add.call(int(c3))
				for gc in _g.children(int(c3), false):
					add.call(int(gc))
	# 配偶、群婚成员、姻亲
	for pid_v in _g.partnerships(_ego_id, true):
		var pid := int(pid_v)
		add.call(pid)
		for par in _g.parents(pid, true):
			add.call(int(par))
		for sib3 in _bio_siblings_of(pid):
			add.call(int(sib3))
	for c4_v in _g.children(_ego_id, true):
		for pid2 in _g.partnerships(int(c4_v), true):
			add.call(int(pid2))
	var grp := _g.marriage_group_of(_ego_id)
	if not grp.is_empty():
		for mid_v in grp.get("member_ids", []):
			add.call(int(mid_v))
	# 社会父母、社会子女、社会兄弟姐妹、照料关系
	for e_v in _social_parent_edges(_ego_id):
		var sp := int((e_v as Dictionary)["a"])
		add.call(sp)
		for c5 in _g.children(sp, true):
			add.call(int(c5))
	for e_v2 in _social_child_edges(_ego_id):
		add.call(int((e_v2 as Dictionary)["b"]))
	for e_v3 in _g.edges:
		var e3: Dictionary = e_v3
		if str(e3["type"]) != Genealogy.TYPE_CARE or int(e3["until_tick"]) >= 0:
			continue
		if int(e3["a"]) == _ego_id:
			add.call(int(e3["b"]))
		elif int(e3["b"]) == _ego_id:
			add.call(int(e3["a"]))
	var out: Array = ids.keys()
	out.sort()
	return out
