class_name Genealogy
extends RefCounted
## 谱系图：亲属关系事实的唯一数据源（纯数据，不依赖场景树与制度规则）。
## 只存储四类基础关系边：生物亲子、社会亲子、伴侣（partnership）、照料（care）。
## 兄弟姐妹、祖父母、祖先/后代、共同祖先、关系路径、亲属网络全部由基础边派生查询，不落盘。
## 亲子边构成有向无环图（DAG）；死亡不会删除已经形成的谱系关系。

const TYPE_PARENT_BIOLOGICAL := "parent_biological"
const TYPE_PARENT_SOCIAL := "parent_social"
const TYPE_PARTNERSHIP := "partnership"
const TYPE_CARE := "care"

const CARE_CHILDCARE := "childcare"
const CARE_ELDERCARE := "eldercare"
const CARE_SICKCARE := "sickcare"

var next_tie_id: int = 1
## 唯一落盘的关系边列表（按加入顺序，id 递增）
var edges: Array = []
## 群婚集团：成员资格独立于伴侣边与生育关系保存（group_id -> {id, member_ids, since_tick, until_tick, end_reason}）
var next_group_id: int = 1
var marriage_groups: Dictionary = {}
## 诊断信息：最近一次写入失败的原因
var last_error: String = ""

# 以下为内存索引，不序列化，from_dict 时重建
var _nodes: Dictionary = {}            # agent_id -> alive(bool)
var _edge_by_id: Dictionary = {}       # edge_id -> edge dict
var _by_child: Dictionary = {}         # child_id -> Array[edge_id]（亲子边）
var _by_parent: Dictionary = {}        # parent_id -> Array[edge_id]
var _by_partner: Dictionary = {}       # agent_id -> Array[edge_id]
var _by_caregiver: Dictionary = {}     # caregiver_id -> Array[edge_id]
var _by_dependent: Dictionary = {}     # dependent_id -> Array[edge_id]
var _group_by_member: Dictionary = {}  # active agent_id -> group_id


# ============ 节点注册 ============

func register_node(agent_id: int, alive: bool = true) -> void:
	_nodes[agent_id] = alive


func has_node(agent_id: int) -> bool:
	return _nodes.has(agent_id)


func is_alive(agent_id: int) -> bool:
	return bool(_nodes.get(agent_id, false))


func set_alive(agent_id: int, alive: bool) -> void:
	_nodes[agent_id] = alive


func node_count() -> int:
	return _nodes.size()


func edge_count() -> int:
	return edges.size()


# ============ 内部：索引与边存储 ============

func _append_id(index: Dictionary, key: int, edge_id: int) -> void:
	if not index.has(key):
		index[key] = []
	index[key].append(edge_id)


func _index_edge(edge: Dictionary) -> void:
	var etype := str(edge["type"])
	var eid := int(edge["id"])
	if etype == TYPE_PARENT_BIOLOGICAL or etype == TYPE_PARENT_SOCIAL:
		_append_id(_by_child, int(edge["b"]), eid)
		_append_id(_by_parent, int(edge["a"]), eid)
	elif etype == TYPE_PARTNERSHIP:
		_append_id(_by_partner, int(edge["a"]), eid)
		_append_id(_by_partner, int(edge["b"]), eid)
	elif etype == TYPE_CARE:
		_append_id(_by_caregiver, int(edge["a"]), eid)
		_append_id(_by_dependent, int(edge["b"]), eid)


func _add_edge(edge: Dictionary) -> int:
	var eid := next_tie_id
	next_tie_id += 1
	edge["id"] = eid
	edges.append(edge)
	_edge_by_id[eid] = edge
	_index_edge(edge)
	return eid


func _rebuild_indices() -> void:
	_edge_by_id.clear()
	_by_child.clear()
	_by_parent.clear()
	_by_partner.clear()
	_by_caregiver.clear()
	_by_dependent.clear()
	for edge_v in edges:
		var edge: Dictionary = edge_v
		_edge_by_id[int(edge["id"])] = edge
		_index_edge(edge)


func _edges_in(index: Dictionary, key: int) -> Array:
	var out: Array = []
	var ids: Variant = index.get(key, [])
	for eid in ids:
		var e: Dictionary = _edge_by_id.get(int(eid), {})
		if not e.is_empty():
			out.append(e)
	return out


# ============ 写入接口（带约束） ============

## 建立亲子边。biological=true 为生物学亲子，false 为社会亲子（收养/继亲/社会认可）。
## 约束：父母与子女不能是同一人；两端必须已注册且存活；同类型同方向不得重复；
## 不允许形成祖先环；生物亲子与社会亲子允许并存。返回 edge_id，失败返回 -1（原因见 last_error）。
func add_parent_edge(parent_id: int, child_id: int, biological: bool, tick: int, subtype: String = "", event_id: int = -1) -> int:
	last_error = ""
	if parent_id == child_id:
		last_error = "self_parent"
		return -1
	if not _nodes.has(parent_id) or not _nodes.has(child_id):
		last_error = "unknown_node"
		return -1
	if not bool(_nodes[parent_id]):
		last_error = "dead_parent"
		return -1
	if not bool(_nodes[child_id]):
		last_error = "dead_child"
		return -1
	var etype := TYPE_PARENT_BIOLOGICAL if biological else TYPE_PARENT_SOCIAL
	for edge_v in _edges_in(_by_child, child_id):
		var e: Dictionary = edge_v
		if str(e["type"]) == etype and int(e["a"]) == parent_id:
			last_error = "duplicate_parent_edge"
			return -1
	# 防环：若 child 已是 parent 的祖先，则新增 parent -> child 会形成循环
	if is_ancestor(child_id, parent_id):
		last_error = "cycle"
		return -1
	return _add_edge({
		"type": etype,
		"a": parent_id,
		"b": child_id,
		"subtype": subtype,
		"since_tick": tick,
		"until_tick": -1,
		"end_reason": "",
		"event_id": event_id,
	})


## 建立伴侣关系边（对称，规范化为 a < b）。允许同一对在旧关系结束后重新建立。
func add_partnership_edge(a: int, b: int, tick: int, event_id: int = -1) -> int:
	last_error = ""
	if a == b:
		last_error = "self_partnership"
		return -1
	if not _nodes.has(a) or not _nodes.has(b):
		last_error = "unknown_node"
		return -1
	if not bool(_nodes[a]) or not bool(_nodes[b]):
		last_error = "dead_partner"
		return -1
	var lo := mini(a, b)
	var hi := maxi(a, b)
	for edge_v in _edges_in(_by_partner, lo):
		var e: Dictionary = edge_v
		if str(e["type"]) != TYPE_PARTNERSHIP or int(e["until_tick"]) >= 0:
			continue
		var other := int(e["b"]) if int(e["a"]) == lo else int(e["a"])
		if other == hi:
			last_error = "duplicate_active_partnership"
			return -1
	return _add_edge({
		"type": TYPE_PARTNERSHIP,
		"a": lo,
		"b": hi,
		"subtype": "",
		"since_tick": tick,
		"until_tick": -1,
		"end_reason": "",
		"event_id": event_id,
	})


func end_partnership_edge(edge_id: int, tick: int, reason: String) -> bool:
	var e: Dictionary = _edge_by_id.get(edge_id, {})
	if e.is_empty() or str(e["type"]) != TYPE_PARTNERSHIP or int(e["until_tick"]) >= 0:
		return false
	e["until_tick"] = tick
	e["end_reason"] = reason
	return true


# ============ 群婚集团（成员资格，独立于伴侣边与生育关系） ============

func _rebuild_group_index() -> void:
	_group_by_member.clear()
	for gid in marriage_groups.keys():
		var g: Dictionary = marriage_groups[gid]
		if int(g.get("until_tick", -1)) >= 0:
			continue
		for mid_v in g.get("member_ids", []):
			_group_by_member[int(mid_v)] = int(gid)


## 创建群婚集团：成员必须已注册且存活，每人同一时期只能属于一个活跃集团；不建立两两伴侣边。
func create_marriage_group(member_ids_in: Array, tick: int) -> int:
	last_error = ""
	var members: Array = []
	for mid_v in member_ids_in:
		var mid := int(mid_v)
		if members.has(mid):
			continue
		if not _nodes.has(mid) or not bool(_nodes[mid]):
			last_error = "invalid_group_member"
			return -1
		if _group_by_member.has(mid):
			last_error = "already_in_group"
			return -1
		members.append(mid)
	if members.size() < 2:
		last_error = "group_too_small"
		return -1
	members.sort()
	var gid := next_group_id
	next_group_id += 1
	marriage_groups[gid] = {
		"id": gid, "member_ids": members, "since_tick": tick,
		"until_tick": -1, "end_reason": "",
	}
	for mid2 in members:
		_group_by_member[int(mid2)] = gid
	return gid


func add_marriage_group_member(group_id: int, agent_id: int, tick: int) -> bool:
	last_error = ""
	var g: Dictionary = marriage_groups.get(group_id, {})
	if g.is_empty() or int(g.get("until_tick", -1)) >= 0:
		last_error = "group_not_active"
		return false
	if not _nodes.has(agent_id) or not bool(_nodes[agent_id]):
		last_error = "invalid_group_member"
		return false
	if _group_by_member.has(agent_id):
		last_error = "already_in_group"
		return false
	var arr: Array = g["member_ids"]
	arr.append(agent_id)
	arr.sort()
	_group_by_member[agent_id] = group_id
	return true


## 移出成员；不足 2 人时自动解散集团。死亡导致成员减少也走此入口。
func remove_marriage_group_member(group_id: int, agent_id: int, tick: int, reason: String = "left") -> bool:
	var g: Dictionary = marriage_groups.get(group_id, {})
	if g.is_empty() or int(g.get("until_tick", -1)) >= 0:
		return false
	var arr: Array = g["member_ids"]
	if not arr.has(agent_id):
		return false
	arr.erase(agent_id)
	if int(_group_by_member.get(agent_id, -1)) == group_id:
		_group_by_member.erase(agent_id)
	if arr.size() < 2:
		dissolve_marriage_group(group_id, tick, "too_small" if reason == "left" else reason)
	return true


func dissolve_marriage_group(group_id: int, tick: int, reason: String = "dissolved") -> bool:
	var g: Dictionary = marriage_groups.get(group_id, {})
	if g.is_empty() or int(g.get("until_tick", -1)) >= 0:
		return false
	g["until_tick"] = tick
	g["end_reason"] = reason
	for mid_v in g.get("member_ids", []):
		var mid := int(mid_v)
		if int(_group_by_member.get(mid, -1)) == group_id:
			_group_by_member.erase(mid)
	return true


func marriage_group_of(agent_id: int) -> Dictionary:
	var gid := int(_group_by_member.get(agent_id, -1))
	if gid < 0:
		return {}
	var g: Dictionary = marriage_groups.get(gid, {})
	if g.is_empty() or int(g.get("until_tick", -1)) >= 0:
		return {}
	return g


func marriage_group_members(group_id: int) -> Array:
	var g: Dictionary = marriage_groups.get(group_id, {})
	if g.is_empty():
		return []
	return (g["member_ids"] as Array).duplicate()


func active_marriage_groups() -> Array:
	var out: Array = []
	for gid_v in marriage_groups.keys():
		var g: Dictionary = marriage_groups[gid_v]
		if int(g.get("until_tick", -1)) < 0 and (g.get("member_ids", []) as Array).size() >= 2:
			out.append(g)
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a["id"]) < int(b["id"]))
	return out


## 建立照料关系边（caregiver -> dependent）。允许多个照料者与多个被照料者（多对多）。
func add_care_edge(caregiver_id: int, dependent_id: int, subtype: String, tick: int, event_id: int = -1) -> int:
	last_error = ""
	if caregiver_id == dependent_id:
		last_error = "self_care"
		return -1
	if not _nodes.has(caregiver_id) or not _nodes.has(dependent_id):
		last_error = "unknown_node"
		return -1
	if not bool(_nodes[caregiver_id]) or not bool(_nodes[dependent_id]):
		last_error = "dead_care_node"
		return -1
	for edge_v in _edges_in(_by_caregiver, caregiver_id):
		var e: Dictionary = edge_v
		if str(e["type"]) == TYPE_CARE and int(e["until_tick"]) < 0 and int(e["b"]) == dependent_id and str(e["subtype"]) == subtype:
			last_error = "duplicate_active_care"
			return -1
	return _add_edge({
		"type": TYPE_CARE,
		"a": caregiver_id,
		"b": dependent_id,
		"subtype": subtype,
		"since_tick": tick,
		"until_tick": -1,
		"end_reason": "",
		"event_id": event_id,
	})


func end_care_edge(edge_id: int, tick: int, reason: String) -> bool:
	var e: Dictionary = _edge_by_id.get(edge_id, {})
	if e.is_empty() or str(e["type"]) != TYPE_CARE or int(e["until_tick"]) >= 0:
		return false
	e["until_tick"] = tick
	e["end_reason"] = reason
	return true


## 结束某 Agent 相关的全部活跃照料边（作为照料者或被照料者）。返回结束数量。
func end_care_edges_of(agent_id: int, tick: int, reason: String) -> int:
	var count := 0
	for edge_v in _edges_in(_by_caregiver, agent_id):
		var e: Dictionary = edge_v
		if str(e["type"]) == TYPE_CARE and int(e["until_tick"]) < 0:
			e["until_tick"] = tick
			e["end_reason"] = reason
			count += 1
	for edge_v in _edges_in(_by_dependent, agent_id):
		var e: Dictionary = edge_v
		if str(e["type"]) == TYPE_CARE and int(e["until_tick"]) < 0:
			e["until_tick"] = tick
			e["end_reason"] = reason
			count += 1
	return count


## 结束某照料者某一类照料关系（如幼童成年时结束 childcare）。返回结束数量。
func end_care_edges_by_caregiver(caregiver_id: int, subtype: String, tick: int, reason: String) -> int:
	var count := 0
	for edge_v in _edges_in(_by_caregiver, caregiver_id):
		var e: Dictionary = edge_v
		if str(e["type"]) == TYPE_CARE and int(e["until_tick"]) < 0 and (subtype == "" or str(e["subtype"]) == subtype):
			e["until_tick"] = tick
			e["end_reason"] = reason
			count += 1
	return count


## 结束某被照料者的某一类照料关系。返回结束数量。
func end_care_edges_for_dependent(dependent_id: int, subtype: String, tick: int, reason: String) -> int:
	var count := 0
	for edge_v in _edges_in(_by_dependent, dependent_id):
		var e: Dictionary = edge_v
		if str(e["type"]) == TYPE_CARE and int(e["until_tick"]) < 0 and (subtype == "" or str(e["subtype"]) == subtype):
			e["until_tick"] = tick
			e["end_reason"] = reason
			count += 1
	return count


# ============ 查询接口（只读，结果按 id 升序） ============

func _sorted_unique(ids: Array) -> Array[int]:
	var seen: Dictionary = {}
	for v in ids:
		seen[int(v)] = true
	var out: Array[int] = []
	for k in seen.keys():
		out.append(int(k))
	out.sort()
	return out


func biological_parents(agent_id: int) -> Array[int]:
	var out: Array = []
	for edge_v in _edges_in(_by_child, agent_id):
		var e: Dictionary = edge_v
		if str(e["type"]) == TYPE_PARENT_BIOLOGICAL:
			out.append(int(e["a"]))
	return _sorted_unique(out)


func social_parents(agent_id: int) -> Array[int]:
	var out: Array = []
	for edge_v in _edges_in(_by_child, agent_id):
		var e: Dictionary = edge_v
		if str(e["type"]) == TYPE_PARENT_SOCIAL:
			out.append(int(e["a"]))
	return _sorted_unique(out)


func parents(agent_id: int, include_social: bool = true) -> Array[int]:
	var out: Array = biological_parents(agent_id)
	if include_social:
		for p in social_parents(agent_id):
			out.append(p)
	return _sorted_unique(out)


func children(agent_id: int, include_social: bool = true) -> Array[int]:
	var out: Array = []
	for edge_v in _edges_in(_by_parent, agent_id):
		var e: Dictionary = edge_v
		var etype := str(e["type"])
		if etype == TYPE_PARENT_BIOLOGICAL or (include_social and etype == TYPE_PARENT_SOCIAL):
			out.append(int(e["b"]))
	return _sorted_unique(out)


## 兄弟姐妹（派生）：mode = "any"（生物或社会共享父母）/ "full"（共享全部生物父母）/ "half"（共享部分生物父母）/ "social"（仅通过社会父母共享）。
func siblings(agent_id: int, mode: String = "any") -> Array[int]:
	var bio := biological_parents(agent_id)
	var soc := social_parents(agent_id)
	var out: Array = []
	if mode == "full" or mode == "half" or mode == "any":
		if not bio.is_empty():
			var by_parent: Dictionary = {}
			for p in bio:
				for c in children(int(p), false):
					if c == agent_id:
						continue
					if not by_parent.has(c):
						by_parent[c] = 0
					by_parent[c] = int(by_parent[c]) + 1
			for c in by_parent.keys():
				var shared := int(by_parent[c])
				if mode == "full":
					if shared >= bio.size():
						out.append(int(c))
				elif mode == "half":
					if shared >= 1 and shared < bio.size():
						out.append(int(c))
				else:
					out.append(int(c))
	if mode == "social" or mode == "any":
		for p in soc:
			for c in children(int(p), true):
				if c == agent_id:
					continue
				# 仅通过社会父母建立联系：排除已由生物父母判定的兄弟姐妹在 social 模式下
				if mode == "social":
					var shared_bio := false
					for bp in bio:
						if biological_parents(int(c)).has(int(bp)):
							shared_bio = true
							break
					if shared_bio:
						continue
				out.append(int(c))
	return _sorted_unique(out)


func grandparents(agent_id: int) -> Array[int]:
	var out: Array = []
	for p in parents(agent_id):
		for gp in parents(int(p)):
			out.append(int(gp))
	return _sorted_unique(out)


## 祖先（不含自己）。biological_only=true 时只沿生物亲子边追溯。
func ancestors(agent_id: int, max_depth: int = -1, biological_only: bool = false) -> Array[int]:
	var result: Array = []
	var visited: Dictionary = {agent_id: true}
	var frontier: Array = [agent_id]
	var depth := 0
	while not frontier.is_empty():
		if max_depth >= 0 and depth >= max_depth:
			break
		var next: Array = []
		for node_v in frontier:
			var node := int(node_v)
			var ps: Array[int] = biological_parents(node) if biological_only else parents(node)
			for p in ps:
				if visited.has(p):
					continue
				visited[p] = true
				result.append(p)
				next.append(p)
		frontier = next
		depth += 1
	return _sorted_unique(result)


## 后代（不含自己）。
func descendants(agent_id: int, max_depth: int = -1, biological_only: bool = false) -> Array[int]:
	var result: Array = []
	var visited: Dictionary = {agent_id: true}
	var frontier: Array = [agent_id]
	var depth := 0
	while not frontier.is_empty():
		if max_depth >= 0 and depth >= max_depth:
			break
		var next: Array = []
		for node_v in frontier:
			var node := int(node_v)
			var cs: Array[int] = children(node, not biological_only)
			for c in cs:
				if visited.has(c):
					continue
				visited[c] = true
				result.append(c)
				next.append(c)
		frontier = next
		depth += 1
	return _sorted_unique(result)


## 某人的全部后代（纯谱系后代集合，不含创始人本身）。
## 注意：这不是制度意义上的「世系成员」；世系成员资格由 P1-3 的继嗣规则计算。
func descendants_of(founder_id: int, biological_only: bool = false) -> Array[int]:
	return descendants(founder_id, -1, biological_only)


func common_ancestors(a: int, b: int) -> Array[int]:
	var anc_a: Array[int] = ancestors(a)
	var anc_b: Array[int] = ancestors(b)
	var out: Array = []
	for x in anc_a:
		if anc_b.has(x):
			out.append(x)
	return _sorted_unique(out)


## a 是否是 b 的严格祖先（沿全部亲子边）。
func is_ancestor(a: int, b: int) -> bool:
	if a == b:
		return false
	return ancestors(b).has(a)


func is_descendant(a: int, b: int) -> bool:
	return is_ancestor(b, a)


func partnerships(agent_id: int, include_ended: bool = false) -> Array[int]:
	var out: Array = []
	for edge_v in _edges_in(_by_partner, agent_id):
		var e: Dictionary = edge_v
		if str(e["type"]) != TYPE_PARTNERSHIP:
			continue
		if not include_ended and int(e["until_tick"]) >= 0:
			continue
		var other := int(e["b"]) if int(e["a"]) == agent_id else int(e["a"])
		out.append(other)
	return _sorted_unique(out)


func active_partnerships(agent_id: int) -> Array[int]:
	return partnerships(agent_id, false)


func has_active_partnership(agent_id: int) -> bool:
	return not active_partnerships(agent_id).is_empty()


## 返回与某 Agent 相关的伴侣边记录（含历史，按加入顺序）。
func partnership_edges(agent_id: int) -> Array:
	var out: Array = []
	for edge_v in _edges_in(_by_partner, agent_id):
		var e: Dictionary = edge_v
		if str(e["type"]) == TYPE_PARTNERSHIP:
			out.append(e)
	return out


func caregivers(dependent_id: int, active_only: bool = true) -> Array[int]:
	var out: Array = []
	for edge_v in _edges_in(_by_dependent, dependent_id):
		var e: Dictionary = edge_v
		if str(e["type"]) != TYPE_CARE:
			continue
		if active_only and int(e["until_tick"]) >= 0:
			continue
		out.append(int(e["a"]))
	return _sorted_unique(out)


func dependents(caregiver_id: int, active_only: bool = true) -> Array[int]:
	var out: Array = []
	for edge_v in _edges_in(_by_caregiver, caregiver_id):
		var e: Dictionary = edge_v
		if str(e["type"]) != TYPE_CARE:
			continue
		if active_only and int(e["until_tick"]) >= 0:
			continue
		out.append(int(e["b"]))
	return _sorted_unique(out)


func has_active_dependents(caregiver_id: int) -> bool:
	return not dependents(caregiver_id, true).is_empty()


# ============ 图查询：通用关系路径与亲属网络 ============

func _graph_neighbors(agent_id: int) -> Array:
	# 返回 [{node, label}]，按 node 升序，同一 node 只保留一个标签（优先级 parent > child > partnership）
	var labels: Dictionary = {}
	for p in parents(agent_id):
		labels[p] = "parent"
	for c in children(agent_id, true):
		if not labels.has(c):
			labels[c] = "child"
	for edge_v in _edges_in(_by_partner, agent_id):
		var e: Dictionary = edge_v
		if str(e["type"]) != TYPE_PARTNERSHIP:
			continue
		var other := int(e["b"]) if int(e["a"]) == agent_id else int(e["a"])
		if not labels.has(other):
			labels[other] = "partnership"
	var nodes: Array = labels.keys()
	nodes.sort()
	var out: Array = []
	for n in nodes:
		out.append({"node": int(n), "label": str(labels[n])})
	return out


## 通用关系路径查询：在亲子边 + 伴侣边构成的无向图上做确定性 BFS。
## 返回 {found, distance, path: Array[int], steps: Array[String]}。
## 注意：这只是「存在关系路径」，最短路径不等于制度认可的具体亲属称谓（称谓由 P1-3 按亲属分类规则计算）。
func relationship_path(a: int, b: int) -> Dictionary:
	if a == b:
		if _nodes.has(a):
			return {"found": true, "distance": 0, "path": [a], "steps": []}
		return {"found": false, "distance": -1, "path": [], "steps": []}
	if not _nodes.has(a) or not _nodes.has(b):
		return {"found": false, "distance": -1, "path": [], "steps": []}
	var prev: Dictionary = {a: -1}
	var prev_label: Dictionary = {}
	var queue: Array = [a]
	var head := 0
	while head < queue.size():
		var cur := int(queue[head])
		head += 1
		if cur == b:
			break
		for nb in _graph_neighbors(cur):
			var node := int(nb["node"])
			if prev.has(node):
				continue
			prev[node] = cur
			prev_label[node] = str(nb["label"])
			queue.append(node)
	if not prev.has(b):
		return {"found": false, "distance": -1, "path": [], "steps": []}
	var path: Array[int] = []
	var steps: Array[String] = []
	var cursor := b
	while cursor != -1:
		path.append(cursor)
		if cursor != a:
			steps.append(str(prev_label[cursor]))
		cursor = int(prev[cursor])
	path.reverse()
	steps.reverse()
	return {"found": true, "distance": path.size() - 1, "path": path, "steps": steps}


func related(a: int, b: int, max_distance: int = -1) -> bool:
	var res := relationship_path(a, b)
	if not bool(res["found"]):
		return false
	if max_distance >= 0 and int(res["distance"]) > max_distance:
		return false
	return true


## 以某人为中心的亲属网络（亲子 + 伴侣边 BFS，最多 max_distance 步，不含自己）。
func kin_of(agent_id: int, max_distance: int = 3) -> Array[int]:
	var result: Array = []
	var visited: Dictionary = {agent_id: true}
	var frontier: Array = [agent_id]
	var depth := 0
	while not frontier.is_empty() and depth < max_distance:
		var next: Array = []
		for node_v in frontier:
			var node := int(node_v)
			for nb in _graph_neighbors(node):
				var n := int(nb["node"])
				if visited.has(n):
					continue
				visited[n] = true
				result.append(n)
				next.append(n)
		frontier = next
		depth += 1
	return _sorted_unique(result)


## 近亲判定（供婚姻/伴侣规则使用）：两人在 depth 代内存在共同祖先或互为祖先。
## depth=1：父母、子女、兄弟姐妹；depth=2：再加祖孙、叔侄、堂表兄弟姐妹等。
func is_close_kin(a: int, b: int, depth: int = 2) -> bool:
	if a == b:
		return true
	if not _nodes.has(a) or not _nodes.has(b):
		return false
	var d := maxi(depth, 1)
	var closure_a: Dictionary = {a: true}
	for x in ancestors(a, d):
		closure_a[x] = true
	if closure_a.has(b):
		return true
	for x in ancestors(b, d):
		if closure_a.has(x):
			return true
	return false


# ============ 序列化 ============

func to_dict() -> Dictionary:
	var nodes_out: Dictionary = {}
	for key in _nodes.keys():
		nodes_out[str(int(key))] = bool(_nodes[key])
	return {
		"next_tie_id": next_tie_id,
		"edges": edges.duplicate(true),
		"nodes": nodes_out,
		"next_group_id": next_group_id,
		"marriage_groups": marriage_groups.duplicate(true),
	}


func from_dict(data: Dictionary) -> void:
	edges.clear()
	_nodes.clear()
	marriage_groups.clear()
	last_error = ""
	next_group_id = 1
	var nodes_in: Variant = data.get("nodes", {})
	if nodes_in is Dictionary:
		for key in (nodes_in as Dictionary).keys():
			_nodes[int(str(key))] = bool((nodes_in as Dictionary)[key])
	var max_id := 0
	var edges_in: Variant = data.get("edges", [])
	if edges_in is Array:
		for entry in edges_in:
			if not (entry is Dictionary):
				continue
			var raw: Dictionary = entry
			var e := {
				"id": int(raw.get("id", 0)),
				"type": str(raw.get("type", "")),
				"a": int(raw.get("a", 0)),
				"b": int(raw.get("b", 0)),
				"subtype": str(raw.get("subtype", "")),
				"since_tick": int(raw.get("since_tick", 0)),
				"until_tick": int(raw.get("until_tick", -1)),
				"end_reason": str(raw.get("end_reason", "")),
				"event_id": int(raw.get("event_id", -1)),
			}
			edges.append(e)
			if int(e["id"]) > max_id:
				max_id = int(e["id"])
	next_tie_id = maxi(int(data.get("next_tie_id", 1)), max_id + 1)
	var max_gid := 0
	var groups_in: Variant = data.get("marriage_groups", {})
	if groups_in is Dictionary:
		for key in (groups_in as Dictionary).keys():
			var raw_g: Variant = (groups_in as Dictionary)[key]
			if not (raw_g is Dictionary):
				continue
			var rg: Dictionary = raw_g
			var gid := int(rg.get("id", int(str(key))))
			if gid <= 0:
				continue
			var members: Array = []
			for mid_v in rg.get("member_ids", []):
				members.append(int(mid_v))
			members.sort()
			marriage_groups[gid] = {
				"id": gid, "member_ids": members,
				"since_tick": int(rg.get("since_tick", 0)),
				"until_tick": int(rg.get("until_tick", -1)),
				"end_reason": str(rg.get("end_reason", "")),
			}
			if gid > max_gid:
				max_gid = gid
	next_group_id = maxi(int(data.get("next_group_id", 1)), max_gid + 1)
	_rebuild_indices()
	_rebuild_group_index()
