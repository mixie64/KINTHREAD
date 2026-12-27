class_name KinshipGraphLayout
extends RefCounted
## B9 系谱图布局：按亲子关系确定代际，配偶相邻，多段婚姻分配不同连接高度，
## 共同父母子女形成独立亲子分支与兄弟姐妹横线；每名 Agent 只有一个节点坐标。

const NODE_R := 16.0
const ROW_GAP := 190.0
const COL_GAP := 140.0
## 不同家庭块之间的额外横向留白，让家庭关系单元形成独立区域
const FAMILY_GAP := 34.0
## 优先使用节点上方高度（避开下方姓名标签），0 高度仅用于相邻且端口空闲的婚姻
const MARRIAGE_OFFSETS := [0.0, -34.0, -60.0, -86.0, 34.0, 60.0, 86.0, 112.0]


static func _span_conflicts(spans: Dictionary, y: float, x1: float, x2: float) -> bool:
	var key := str(int(round(y)))
	var lo := minf(x1, x2)
	var hi := maxf(x1, x2)
	for sp_v in spans.get(key, []):
		var sp: Array = sp_v
		if minf(hi, float(sp[1])) - maxf(lo, float(sp[0])) > 4.0:
			return true
	return false


static func _record_span(spans: Dictionary, y: float, x1: float, x2: float) -> void:
	var key := str(int(round(y)))
	if not spans.has(key):
		spans[key] = []
	(spans[key] as Array).append([minf(x1, x2), maxf(x1, x2)])


static func _lane_blocked(x: float, ylo: float, yhi: float, by_id: Dictionary, ignore_ids: Array) -> bool:
	for n_v in by_id.values():
		var nd: Dictionary = n_v
		if ignore_ids.has(int(nd["id"])):
			continue
		var ny := float(nd["y"])
		if ny < ylo - 4.0 or ny > yhi + 4.0:
			continue
		if absf(float(nd["x"]) - x) < NODE_R + 12.0:
			return true
	return false


static func _seg_dist(p: Vector2, a: Vector2, b: Vector2) -> float:
	var ab := b - a
	var l2 := ab.length_squared()
	if l2 <= 0.0001:
		return p.distance_to(a)
	var t := clampf((p - a).dot(ab) / l2, 0.0, 1.0)
	return p.distance_to(a + ab * t)


static func _uf_find(parent_of: Dictionary, x: int) -> int:
	var cur := x
	while int(parent_of.get(cur, cur)) != cur:
		cur = int(parent_of[cur])
	var root := cur
	cur = x
	while int(parent_of.get(cur, cur)) != cur:
		var nxt := int(parent_of[cur])
		parent_of[cur] = root
		cur = nxt
	return root


static func _uf_union(parent_of: Dictionary, a: int, b: int) -> void:
	var ra := _uf_find(parent_of, a)
	var rb := _uf_find(parent_of, b)
	if ra != rb:
		parent_of[rb] = ra


## 同一家庭块内：按当前活跃婚姻拆成配偶小组，每组把多配偶者放中间、配偶左右交替，
## 再按出生顺序拼接各小组，保证当前处于婚姻的人彼此相邻，婚姻线不跨越其他居民。
static func _arrange_block_nodes(raw_nodes: Array, marriage_edges: Array) -> Array:
	var nodes: Array = raw_nodes.duplicate()
	nodes.sort_custom(func(x: Dictionary, y: Dictionary) -> bool:
		if int(x.get("birth_tick", 0)) != int(y.get("birth_tick", 0)):
			return int(x.get("birth_tick", 0)) < int(y.get("birth_tick", 0))
		return int(x["id"]) < int(y["id"])
	)
	if nodes.size() <= 1:
		return nodes
	var in_block: Dictionary = {}
	for n_v in nodes:
		in_block[int((n_v as Dictionary)["id"])] = n_v
	var partner_map: Dictionary = {}
	for me_v in marriage_edges:
		var me: Dictionary = me_v
		if not bool(me.get("active", true)):
			continue
		var a := int(me["a"])
		var b := int(me["b"])
		if not in_block.has(a) or not in_block.has(b):
			continue
		if not partner_map.has(a):
			partner_map[a] = []
		if not partner_map.has(b):
			partner_map[b] = []
		if not (partner_map[a] as Array).has(b):
			(partner_map[a] as Array).append(b)
		if not (partner_map[b] as Array).has(a):
			(partner_map[b] as Array).append(a)
	# 按活跃婚姻划分连通小组（同一居民的多段活跃婚姻在同一个小组内）
	var visited: Dictionary = {}
	var groups: Array = []
	for n_v2 in nodes:
		var start_id := int((n_v2 as Dictionary)["id"])
		if visited.has(start_id):
			continue
		var comp: Array = []
		var queue: Array = [start_id]
		visited[start_id] = true
		while not queue.is_empty():
			var cur := int(queue.pop_front())
			comp.append(cur)
			for nb_v in partner_map.get(cur, []):
				var nb := int(nb_v)
				if not visited.has(nb):
					visited[nb] = true
					queue.append(nb)
		groups.append(comp)
	groups.sort_custom(func(x: Array, y: Array) -> bool:
		var xid := int(x[0])
		var yid := int(y[0])
		for id_v in x:
			xid = mini(xid, int(id_v))
		for id_v2 in y:
			yid = mini(yid, int(id_v2))
		var nx: Dictionary = in_block[xid]
		var ny: Dictionary = in_block[yid]
		if int(nx.get("birth_tick", 0)) != int(ny.get("birth_tick", 0)):
			return int(nx.get("birth_tick", 0)) < int(ny.get("birth_tick", 0))
		return xid < yid
	)
	var out: Array = []
	for comp_v in groups:
		var comp: Array = comp_v
		if comp.size() == 1:
			out.append(in_block[int(comp[0])])
			continue
		var center_id := -1
		var best_deg := 0
		for cid_v in comp:
			var cid := int(cid_v)
			var deg := 0
			for nb_v2 in partner_map.get(cid, []):
				if comp.has(int(nb_v2)):
					deg += 1
			if deg > best_deg:
				best_deg = deg
				center_id = cid
		if center_id < 0 or best_deg < 2:
			# 两人配偶组：按出生顺序相邻即可
			var pair_ids: Array = comp.duplicate()
			pair_ids.sort_custom(func(x: int, y: int) -> bool:
				var nx2: Dictionary = in_block[x]
				var ny2: Dictionary = in_block[y]
				if int(nx2.get("birth_tick", 0)) != int(ny2.get("birth_tick", 0)):
					return int(nx2.get("birth_tick", 0)) < int(ny2.get("birth_tick", 0))
				return x < y
			)
			for pid in pair_ids:
				out.append(in_block[int(pid)])
			continue
		var partners: Array = []
		for nb_v3 in partner_map.get(center_id, []):
			if comp.has(int(nb_v3)):
				partners.append(int(nb_v3))
		partners.sort_custom(func(x: int, y: int) -> bool:
			var nx3: Dictionary = in_block[x]
			var ny3: Dictionary = in_block[y]
			if int(nx3.get("birth_tick", 0)) != int(ny3.get("birth_tick", 0)):
				return int(nx3.get("birth_tick", 0)) < int(ny3.get("birth_tick", 0))
			return x < y
		)
		var left_ids: Array = []
		var right_ids: Array = []
		for i in range(partners.size()):
			if i % 2 == 0:
				left_ids.append(int(partners[i]))
			else:
				right_ids.append(int(partners[i]))
		left_ids.reverse()
		for lid in left_ids:
			out.append(in_block[int(lid)])
		out.append(in_block[center_id])
		for rid in right_ids:
			out.append(in_block[int(rid)])
		# 同组中未直接连到中心的成员（极少见）补在后面
		for cid2_v in comp:
			var cid2 := int(cid2_v)
			if cid2 != center_id and not partners.has(cid2):
				out.append(in_block[cid2])
	return out


## 把一行家庭块按当前顺序铺开，并以 target_center 作为整行中心。
static func _place_row_blocks(row: int, blist: Array, target_center: float) -> void:
	var total_w := 0.0
	for blk_v in blist:
		var bnodes: Array = (blk_v as Dictionary)["nodes"]
		total_w += float(bnodes.size()) * COL_GAP
	if blist.size() > 1:
		total_w += FAMILY_GAP * float(blist.size() - 1)
	var cursor := target_center - total_w * 0.5
	for bi in range(blist.size()):
		var blk: Dictionary = blist[bi]
		var bnodes2: Array = blk["nodes"]
		for j in range(bnodes2.size()):
			var nd: Dictionary = bnodes2[j]
			var px := cursor + float(j) * COL_GAP
			var py := float(row) * ROW_GAP
			nd["x"] = px
			nd["y"] = py
			nd["gen"] = row
			nd["birth_generation"] = row
			nd["node_position"] = Vector2(px, py)
		blk["x"] = cursor + float(bnodes2.size() - 1) * COL_GAP * 0.5
		cursor += float(bnodes2.size()) * COL_GAP
		if bi < blist.size() - 1:
			cursor += FAMILY_GAP


## Ego 观察模式：平移全部坐标，使 Ego 位于世界原点（0,0），由视图相机居中显示。
static func _shift_graph(graph: Dictionary, dx: float, dy: float) -> void:
	var delta := Vector2(dx, dy)
	for node_v in graph.get("nodes", []):
		var nd: Dictionary = node_v
		nd["x"] = float(nd["x"]) + dx
		nd["y"] = float(nd["y"]) + dy
		nd["node_position"] = Vector2(float(nd["x"]), float(nd["y"]))
	for me_v in graph.get("marriage_edges", []):
		var me: Dictionary = me_v
		if me.has("y"):
			me["y"] = float(me["y"]) + dy
		for seg_v in me.get("segments", []):
			var seg: Array = seg_v
			seg[0] = (seg[0] as Vector2) + delta
			seg[1] = (seg[1] as Vector2) + delta
	# parent_groups 的 child_segments / anchor_segments / sibling_segment 与 segments 共享同一批内部数组，
	# 只平移一次 segments，避免共享线段被重复平移导致标准谱系图出现错位线条和孤立圆点。
	for pg_v in graph.get("parent_groups", []):
		var pg: Dictionary = pg_v
		for seg2_v in pg.get("segments", []):
			var seg2: Array = seg2_v
			seg2[0] = (seg2[0] as Vector2) + delta
			seg2[1] = (seg2[1] as Vector2) + delta
		if pg.has("branch_y"):
			pg["branch_y"] = float(pg["branch_y"]) + dy
		if pg.has("anchor_x"):
			pg["anchor_x"] = float(pg["anchor_x"]) + dx
		if pg.has("child_min_x"):
			pg["child_min_x"] = float(pg["child_min_x"]) + dx
		if pg.has("child_max_x"):
			pg["child_max_x"] = float(pg["child_max_x"]) + dx
		if pg.has("child_top_y"):
			pg["child_top_y"] = float(pg["child_top_y"]) + dy
		if pg.has("parent_bottom_y"):
			pg["parent_bottom_y"] = float(pg["parent_bottom_y"]) + dy
		if pg.has("junctions"):
			var new_j: Array = []
			for j_v in pg["junctions"]:
				new_j.append((j_v as Vector2) + delta)
			pg["junctions"] = new_j
	for sc_v in graph.get("sibling_connectors", []):
		var sc: Dictionary = sc_v
		if sc.has("branch_y"):
			sc["branch_y"] = float(sc["branch_y"]) + dy
		if sc.has("x1"):
			sc["x1"] = float(sc["x1"]) + dx
		if sc.has("x2"):
			sc["x2"] = float(sc["x2"]) + dx
	for fu_v in graph.get("family_units", []):
		var fu: Dictionary = fu_v
		if fu.has("bounds"):
			var fb: Rect2 = fu["bounds"]
			fu["bounds"] = Rect2(fb.position + delta, fb.size)
		if fu.has("center_position"):
			fu["center_position"] = (fu["center_position"] as Vector2) + delta
	for gb_v in graph.get("group_boxes", []):
		var gb_d: Dictionary = gb_v
		if gb_d.has("bounds"):
			var gbb: Rect2 = gb_d["bounds"]
			gb_d["bounds"] = Rect2(gbb.position + delta, gbb.size)
	if graph.has("bounds"):
		var b: Rect2 = graph["bounds"]
		graph["bounds"] = Rect2(b.position + delta, b.size)


static func layout(graph: Dictionary, center_ego_id: int = -1) -> Dictionary:
	var nodes: Array = graph.get("nodes", [])
	var by_id: Dictionary = graph.get("by_id", {})
	if nodes.is_empty():
		graph["bounds"] = Rect2()
		graph["generations"] = {}
		graph["sibling_connectors"] = []
		return graph
	var parent_edges: Array = []
	for e_v in graph.get("edges", []):
		var e: Dictionary = e_v
		if str(e["type"]) == "parent":
			parent_edges.append(e)
	var marriage_edges: Array = graph.get("marriage_edges", [])
	var gen: Dictionary = {}
	for node_v in nodes:
		gen[int((node_v as Dictionary)["id"])] = 0
	# 代际严格由亲子关系决定：祖先在上、子女在下；不再为了对齐配偶而抬高/移动某一方，
	# 避免创始代或长辈被配偶对齐“抬”到下一代而从第 0 代凭空消失。
	var max_passes := nodes.size() + 5
	for pass_i in range(max_passes):
		var changed := false
		for pe_v in parent_edges:
			var pe: Dictionary = pe_v
			var a := int(pe["a"])
			var b := int(pe["b"])
			if gen.has(a) and gen.has(b) and int(gen[b]) <= int(gen[a]):
				gen[b] = int(gen[a]) + 1
				changed = true
		if not changed:
			break
	# 配偶合并为相邻块
	var parent_of: Dictionary = {}
	for node_v2 in nodes:
		var nid := int((node_v2 as Dictionary)["id"])
		parent_of[nid] = nid
	for me2_v in marriage_edges:
		var me2: Dictionary = me2_v
		# 只有当前仍活跃的同代婚姻才强制合并为相邻家庭块；已终止婚姻不再把两人绑在一起
		if not bool(me2.get("active", true)):
			continue
		var ma2 := int(me2["a"])
		var mb2 := int(me2["b"])
		if gen.has(ma2) and gen.has(mb2) and int(gen[ma2]) == int(gen[mb2]):
			_uf_union(parent_of, ma2, mb2)
	# 同一对生物父母的同胞合并为相邻块，使兄弟姐妹横线只跨越自己的家庭单元
	for pg_u in graph.get("parent_groups", []):
		var pg_d: Dictionary = pg_u
		if str(pg_d.get("kind", "")) != "BIOLOGICAL_PARENT":
			continue
		var kids: Array = pg_d.get("child_ids", [])
		if kids.size() < 2:
			continue
		var first_gen := -1
		var same_gen := true
		for kid_v in kids:
			var kid := int(kid_v)
			if not gen.has(kid):
				same_gen = false
				break
			if first_gen < 0:
				first_gen = int(gen[kid])
			elif int(gen[kid]) != first_gen:
				same_gen = false
				break
		if not same_gen:
			continue
		for i in range(1, kids.size()):
			_uf_union(parent_of, int(kids[0]), int(kids[i]))
	var rows: Dictionary = {}
	for node_v3 in nodes:
		var n3: Dictionary = node_v3
		var row := int(gen.get(int(n3["id"]), 0))
		if not rows.has(row):
			rows[row] = []
		(rows[row] as Array).append(n3)
	var row_ids: Array = rows.keys()
	row_ids.sort()
	var row_blocks: Dictionary = {}
	for row_v in row_ids:
		var row2 := int(row_v)
		var blocks: Dictionary = {}
		for node_v4 in rows[row_v]:
			var n4: Dictionary = node_v4
			var root := _uf_find(parent_of, int(n4["id"]))
			if not blocks.has(root):
				blocks[root] = []
			(blocks[root] as Array).append(n4)
		var block_list: Array = []
		for root_v in blocks.keys():
			var bnodes: Array = _arrange_block_nodes(blocks[root_v], marriage_edges)
			var first_node: Dictionary = bnodes[0]
			block_list.append({
				"nodes": bnodes,
				"birth": int(first_node.get("birth_tick", 0)),
				"clan": int(first_node.get("clan_id", -1)),
				"min_id": int(first_node["id"]),
				"order": 0,
				"x": 0.0,
				"desired": 0.0,
			})
		block_list.sort_custom(func(x: Dictionary, y: Dictionary) -> bool:
			if int(x["birth"]) != int(y["birth"]):
				return int(x["birth"]) < int(y["birth"])
			if int(x["clan"]) != int(y["clan"]):
				return int(x["clan"]) < int(y["clan"])
			return int(x["min_id"]) < int(y["min_id"])
		)
		for bi in range(block_list.size()):
			(block_list[bi] as Dictionary)["order"] = bi
		row_blocks[row2] = block_list
		_place_row_blocks(row2, block_list, 0.0)
	# 动态布局迭代：子女向父母靠拢；当前跨代婚姻的配偶互相牵引，自动排到同一列附近，
	# 让婚姻线变短，不再横跨整行穿过其他居民。
	for pass_i in range(6):
		for row_v2 in row_ids:
			var row2 := int(row_v2)
			var blist: Array = row_blocks[row_v2]
			for blk_v in blist:
				var blk: Dictionary = blk_v
				var tx := 0.0
				var tw := 0.0
				for bn_v in blk["nodes"]:
					var bn: Dictionary = bn_v
					var nid := int(bn["id"])
					for pe3_v in parent_edges:
						var pe3: Dictionary = pe3_v
						if int(pe3["b"]) != nid:
							continue
						var pid3 := int(pe3["a"])
						if by_id.has(pid3) and int(gen.get(pid3, 0)) < row2:
							tx += float((by_id[pid3] as Dictionary)["x"])
							tw += 1.0
					for me4_v in marriage_edges:
						var me4: Dictionary = me4_v
						if not bool(me4.get("active", true)):
							continue
						var other := -1
						if int(me4["a"]) == nid:
							other = int(me4["b"])
						elif int(me4["b"]) == nid:
							other = int(me4["a"])
						if other >= 0 and by_id.has(other) and int(gen.get(other, 0)) != row2:
							tx += float((by_id[other] as Dictionary)["x"]) * 1.6
							tw += 1.6
				blk["desired"] = (tx / tw) if tw > 0.0 else float(blk["x"])
			blist.sort_custom(func(x: Dictionary, y: Dictionary) -> bool:
				if absf(float(x["desired"]) - float(y["desired"])) > 0.001:
					return float(x["desired"]) < float(y["desired"])
				return int(x["order"]) < int(y["order"])
			)
			for bi2 in range(blist.size()):
				(blist[bi2] as Dictionary)["order"] = bi2
			# 整行平移：有跨代配偶时优先让该居民与配偶纵向对齐；否则让整行向父母位置靠拢。
			var min_x := 1e18
			var max_x := -1e18
			for blk_v2 in blist:
				for bn_v2 in (blk_v2 as Dictionary)["nodes"]:
					min_x = minf(min_x, float((bn_v2 as Dictionary)["x"]))
					max_x = maxf(max_x, float((bn_v2 as Dictionary)["x"]))
			var old_center := (min_x + max_x) * 0.5
			var cg_dx := 0.0
			var cg_w := 0.0
			var par_dx := 0.0
			var par_w := 0.0
			for blk_v3 in blist:
				for bn_v3 in (blk_v3 as Dictionary)["nodes"]:
					var bn3: Dictionary = bn_v3
					var nid3 := int(bn3["id"])
					var nx3 := float(bn3["x"])
					for me5_v in marriage_edges:
						var me5: Dictionary = me5_v
						if not bool(me5.get("active", true)):
							continue
						var other5 := -1
						if int(me5["a"]) == nid3:
							other5 = int(me5["b"])
						elif int(me5["b"]) == nid3:
							other5 = int(me5["a"])
						if other5 >= 0 and by_id.has(other5) and int(gen.get(other5, 0)) != row2:
							cg_dx += float((by_id[other5] as Dictionary)["x"]) - nx3
							cg_w += 1.0
					var psum3 := 0.0
					var pcnt3 := 0
					for pe5_v in parent_edges:
						var pe5: Dictionary = pe5_v
						if int(pe5["b"]) != nid3:
							continue
						var pid5 := int(pe5["a"])
						if by_id.has(pid5) and int(gen.get(pid5, 0)) < row2:
							psum3 += float((by_id[pid5] as Dictionary)["x"])
							pcnt3 += 1
					if pcnt3 > 0:
						par_dx += psum3 / float(pcnt3) - nx3
						par_w += 1.0
			var row_delta := 0.0
			if cg_w > 0.0:
				row_delta = cg_dx / cg_w
			elif par_w > 0.0:
				row_delta = par_dx / par_w
			_place_row_blocks(row2, blist, old_center + row_delta)
	var order_index: Dictionary = {}
	for row_v3 in row_ids:
		var row2 := int(row_v3)
		for blk_v3 in row_blocks[row_v3]:
			for nd_v in (blk_v3 as Dictionary)["nodes"]:
				var nd: Dictionary = nd_v
				order_index[int(nd["id"])] = float(nd["x"]) / COL_GAP
	# 每段婚姻独立分配连接高度：相邻且端口空闲的婚姻直接水平连接（0 高度），
	# 多配偶在两侧时可各自使用 0 高度而不重叠；其余婚姻使用独立上方/下方通道。
	var node_used: Dictionary = {}
	var node_side_zero: Dictionary = {}
	var horizontal_spans: Dictionary = {}
	var cross_gap_lane: Dictionary = {}
	for mi in range(marriage_edges.size()):
		var me3: Dictionary = marriage_edges[mi]
		var a3 := int(me3["a"])
		var b3 := int(me3["b"])
		var na: Dictionary = by_id.get(a3, {})
		var nb: Dictionary = by_id.get(b3, {})
		if na.is_empty() or nb.is_empty():
			continue
		var x1 := float(na["x"])
		var x2 := float(nb["x"])
		var y1 := float(na["y"])
		var y2 := float(nb["y"])
		# 跨代婚姻（配偶分属不同代际）：不抬高/移动任何一方代际。
		# 相邻两代时，从上方父母底部向下到两代之间的空白间隙，再横向到下方父母正上方，
		# 最后垂直接入其顶部；横线不经过任何一代的节点行，不会穿过其他居民。
		if absf(y1 - y2) > 0.5:
			var upper_is_a := y1 < y2
			var ux := x1 if upper_is_a else x2
			var uy := y1 if upper_is_a else y2
			var lx := x2 if upper_is_a else x1
			var ly := y2 if upper_is_a else y1
			var row_lo := int(floor(minf(y1, y2) / ROW_GAP + 0.5))
			var row_hi := int(floor(maxf(y1, y2) / ROW_GAP + 0.5))
			var segs_cg: Array = []
			if row_hi - row_lo == 1:
				var lane_idx := int(cross_gap_lane.get(row_lo, 0))
				cross_gap_lane[row_lo] = lane_idx + 1
				var lane_y := (uy + ly) * 0.5 + float((lane_idx % 5) - 2) * 14.0
				segs_cg.append([Vector2(ux, uy + NODE_R), Vector2(ux, lane_y)])
				if absf(lx - ux) > 0.5:
					segs_cg.append([Vector2(ux, lane_y), Vector2(lx, lane_y)])
				segs_cg.append([Vector2(lx, lane_y), Vector2(lx, ly - NODE_R)])
				me3["offset"] = 0.0
				me3["y"] = lane_y
				me3["segments"] = segs_cg
				me3["cross_generation"] = true
				continue
			var dir_cg := 1.0 if x2 >= x1 else -1.0
			var ylo := minf(y1, y2)
			var yhi := maxf(y1, y2)
			var lane_candidates := [x1 + dir_cg * COL_GAP * 0.55, x2 - dir_cg * COL_GAP * 0.55, (x1 + x2) * 0.5]
			var lane_x := float(lane_candidates[0])
			for cand_v in lane_candidates:
				var cand := float(cand_v)
				if not _lane_blocked(cand, ylo, yhi, by_id, [a3, b3]):
					lane_x = cand
					break
			var start_x := x1 + (NODE_R if lane_x > x1 else -NODE_R)
			segs_cg.append([Vector2(start_x, y1), Vector2(lane_x, y1)])
			segs_cg.append([Vector2(lane_x, y1), Vector2(lane_x, y2)])
			var end_x := x2 + (NODE_R if lane_x > x2 else -NODE_R)
			segs_cg.append([Vector2(lane_x, y2), Vector2(end_x, y2)])
			me3["offset"] = 0.0
			me3["y"] = (y1 + y2) * 0.5
			me3["segments"] = segs_cg
			me3["cross_generation"] = true
			continue
		var y_node := y1
		var adjacent := absf(x1 - x2) <= COL_GAP * 1.15
		var used_a: Dictionary = node_used.get(a3, {})
		var used_b: Dictionary = node_used.get(b3, {})
		var side_a: Dictionary = node_side_zero.get(a3, {"left": false, "right": false})
		var side_b: Dictionary = node_side_zero.get(b3, {"left": false, "right": false})
		var side_key_a := "right" if x2 > x1 else "left"
		var side_key_b := "left" if side_key_a == "right" else "right"
		var chosen := 0.0
		var found := false
		for off_v in MARRIAGE_OFFSETS:
			var off := float(off_v)
			if off == 0.0:
				if not adjacent:
					continue
				if bool(side_a[side_key_a]) or bool(side_b[side_key_b]):
					continue
				if _span_conflicts(horizontal_spans, y_node, x1, x2):
					continue
				side_a[side_key_a] = true
				side_b[side_key_b] = true
				node_side_zero[a3] = side_a
				node_side_zero[b3] = side_b
				chosen = 0.0
				found = true
				break
			if used_a.has(off) or used_b.has(off):
				continue
			if _span_conflicts(horizontal_spans, y_node + off, x1, x2):
				continue
			chosen = off
			found = true
			break
		if not found:
			chosen = 112.0
		used_a[chosen] = true
		used_b[chosen] = true
		node_used[a3] = used_a
		node_used[b3] = used_b
		_record_span(horizontal_spans, y_node + chosen, x1, x2)
		me3["offset"] = chosen
		var y_line := y_node + chosen
		var segs: Array = []
		if chosen == 0.0:
			var dirx := 1.0 if x2 >= x1 else -1.0
			segs.append([Vector2(x1 + dirx * NODE_R, y_line), Vector2(x2 - dirx * NODE_R, y_line)])
		else:
			var y_edge := y_node + (NODE_R if chosen > 0.0 else -NODE_R)
			segs.append([Vector2(x1, y_edge), Vector2(x1, y_line)])
			segs.append([Vector2(x1, y_line), Vector2(x2, y_line)])
			segs.append([Vector2(x2, y_line), Vector2(x2, y_edge)])
		me3["y"] = y_line
		me3["segments"] = segs
	# 亲子分支与兄弟姐妹横线：同一代际间隙内按锚点顺序分配独立横向通道，避免多条横线重叠
	var parent_groups: Array = graph.get("parent_groups", [])
	var sibling_connectors: Array = []
	var prelim: Array = []
	for pg_v in parent_groups:
		var pg: Dictionary = pg_v
		var pids: Array = pg.get("parent_ids", [])
		var cids: Array = pg.get("child_ids", [])
		var pnodes: Array = []
		for pid_v in pids:
			if by_id.has(int(pid_v)):
				pnodes.append(by_id[int(pid_v)])
		var cnodes: Array = []
		for cid_v in cids:
			if by_id.has(int(cid_v)):
				cnodes.append(by_id[int(cid_v)])
		if cnodes.is_empty():
			continue
		var child_min_x := 1e9
		var child_max_x := -1e9
		var child_top_y := 1e9
		var child_gen := 1e9
		for cn_v in cnodes:
			var cn: Dictionary = cn_v
			child_min_x = minf(child_min_x, float(cn["x"]))
			child_max_x = maxf(child_max_x, float(cn["x"]))
			child_top_y = minf(child_top_y, float(cn["y"]) - NODE_R)
			child_gen = minf(child_gen, float(cn.get("gen", 0)))
		var parent_bottom_y := child_top_y - ROW_GAP * 0.5
		if not pnodes.is_empty():
			parent_bottom_y = -1e9
			for pn_v in pnodes:
				parent_bottom_y = maxf(parent_bottom_y, float((pn_v as Dictionary)["y"]) + NODE_R)
		var anchor_x := (child_min_x + child_max_x) * 0.5
		var has_union := bool(pg.get("has_union", false))
		var union_idx := int(pg.get("union_edge_index", -1))
		var cross_union := false
		if has_union and union_idx >= 0 and union_idx < marriage_edges.size() and pnodes.size() >= 2:
			var ume: Dictionary = marriage_edges[union_idx]
			var ua: Dictionary = by_id.get(int(ume["a"]), {})
			var ub: Dictionary = by_id.get(int(ume["b"]), {})
			cross_union = bool(ume.get("cross_generation", false))
			if not ua.is_empty() and not ub.is_empty():
				# 跨代婚姻的婚姻线在两人之间折线连接，不能把其中点当作亲子分支起点，
				# 否则亲子线会从空白处开始而出现“断线”；跨代时改从较低一代的父母节点直接引出。
				if absf(float(ua["y"]) - float(ub["y"])) > 0.5:
					cross_union = true
				if not cross_union:
					anchor_x = (float(ua["x"]) + float(ub["x"])) * 0.5
			if not cross_union:
				var ume_y := float(ume.get("y", parent_bottom_y))
				parent_bottom_y = maxf(parent_bottom_y, ume_y + 8.0)
		prelim.append({
			"pg": pg, "pids": pids, "cids": cids, "pnodes": pnodes, "cnodes": cnodes,
			"child_min_x": child_min_x, "child_max_x": child_max_x, "child_top_y": child_top_y,
			"parent_bottom_y": parent_bottom_y, "anchor_x": anchor_x, "gap_row": int(child_gen),
			"has_union": has_union, "union_idx": union_idx, "cross_union": cross_union,
		})
	var gaps: Dictionary = {}
	for item_v in prelim:
		var item: Dictionary = item_v
		var gr := int(item["gap_row"])
		if not gaps.has(gr):
			gaps[gr] = []
		(gaps[gr] as Array).append(item)
	for gr_v in gaps.keys():
		var items: Array = gaps[gr_v]
		items.sort_custom(func(x: Dictionary, y: Dictionary) -> bool:
			if absf(float(x["anchor_x"]) - float(y["anchor_x"])) > 0.5:
				return float(x["anchor_x"]) < float(y["anchor_x"])
			return str(x["pids"]) < str(y["pids"])
		)
		var gap_top := -1e9
		var gap_bottom := 1e9
		for it_v in items:
			var it: Dictionary = it_v
			gap_top = maxf(gap_top, float(it["parent_bottom_y"]))
			gap_bottom = minf(gap_bottom, float(it["child_top_y"]))
		var avail := maxf(gap_bottom - gap_top, 30.0)
		var lane_count := items.size()
		var spacing := 20.0
		if lane_count > 1:
			spacing = clampf((avail - 44.0) / float(lane_count - 1), 10.0, 22.0)
		var start_y := gap_top + 24.0
		if start_y + spacing * float(lane_count - 1) > gap_bottom - 16.0:
			start_y = maxf(gap_top + 12.0, gap_bottom - 16.0 - spacing * float(lane_count - 1))
		for i in range(items.size()):
			(items[i] as Dictionary)["branch_y"] = start_y + spacing * float(i)
	for item_v2 in prelim:
		var it2: Dictionary = item_v2
		var pg2: Dictionary = it2["pg"]
		var pnodes2: Array = it2["pnodes"]
		var cnodes2: Array = it2["cnodes"]
		var pids2: Array = it2["pids"]
		var cids2: Array = it2["cids"]
		var child_min_x2 := float(it2["child_min_x"])
		var child_max_x2 := float(it2["child_max_x"])
		var branch_y := float(it2["branch_y"])
		var anchor_x2 := float(it2["anchor_x"])
		var has_union2 := bool(it2["has_union"])
		var union_idx2 := int(it2["union_idx"])
		var cross_union2 := bool(it2.get("cross_union", false))
		var anchor_segs: Array = []
		if has_union2 and cross_union2 and union_idx2 >= 0 and union_idx2 < marriage_edges.size() and pnodes2.size() >= 2:
			# 跨代婚姻：从较低一代（画面更靠下）的父母节点底部引出亲子分支，
			# 与婚姻线的折线路径无关，婚姻线怎么绕都不会让亲子线断开。
			var lower_pn: Dictionary = pnodes2[0]
			for pn_l_v in pnodes2:
				var pn_l: Dictionary = pn_l_v
				if float(pn_l["y"]) > float(lower_pn["y"]):
					lower_pn = pn_l
			anchor_x2 = float(lower_pn["x"])
			var lower_bottom := float(lower_pn["y"]) + NODE_R
			if branch_y < lower_bottom + 14.0:
				branch_y = lower_bottom + 14.0
			anchor_segs.append([Vector2(anchor_x2, lower_bottom), Vector2(anchor_x2, branch_y)])
		elif has_union2 and union_idx2 >= 0 and union_idx2 < marriage_edges.size() and pnodes2.size() >= 2:
			var ume2: Dictionary = marriage_edges[union_idx2]
			var ume_y2 := float(ume2.get("y", branch_y - 16.0))
			if branch_y < ume_y2 + 14.0:
				branch_y = ume_y2 + 14.0
			anchor_segs.append([Vector2(anchor_x2, ume_y2), Vector2(anchor_x2, branch_y)])
		elif pnodes2.size() == 1:
			var pn: Dictionary = pnodes2[0]
			anchor_x2 = float(pn["x"])
			anchor_segs.append([Vector2(anchor_x2, float(pn["y"]) + NODE_R), Vector2(anchor_x2, branch_y)])
		else:
			for pn2_v in pnodes2:
				var pn2: Dictionary = pn2_v
				anchor_segs.append([Vector2(float(pn2["x"]), float(pn2["y"]) + NODE_R), Vector2(float(pn2["x"]), branch_y)])
		var sibling_seg: Array = []
		if cnodes2.size() >= 2:
			var lx1 := minf(child_min_x2, anchor_x2)
			var lx2 := maxf(child_max_x2, anchor_x2)
			sibling_seg = [Vector2(lx1, branch_y), Vector2(lx2, branch_y)]
			sibling_connectors.append({
				"type": "SIBLING_CONNECTOR", "kind": str(pg2.get("kind", "")), "style": str(pg2.get("style", "solid")),
				"parent_ids": pids2.duplicate(), "child_ids": cids2.duplicate(),
				"branch_y": branch_y, "x1": lx1, "x2": lx2, "segments": [sibling_seg],
			})
		elif cnodes2.size() == 1:
			if absf(anchor_x2 - child_min_x2) > 0.5:
				anchor_segs.append([Vector2(anchor_x2, branch_y), Vector2(child_min_x2, branch_y)])
		var child_segs: Array = []
		var junctions: Array = [Vector2(anchor_x2, branch_y)]
		for cn2_v in cnodes2:
			var cn2: Dictionary = cn2_v
			child_segs.append([Vector2(float(cn2["x"]), branch_y), Vector2(float(cn2["x"]), float(cn2["y"]) - NODE_R)])
			junctions.append(Vector2(float(cn2["x"]), branch_y))
		var all_segs: Array = []
		for s_v in anchor_segs:
			all_segs.append(s_v)
		if not sibling_seg.is_empty():
			all_segs.append(sibling_seg)
		for s_v2 in child_segs:
			all_segs.append(s_v2)
		pg2["branch_y"] = branch_y
		pg2["anchor_x"] = anchor_x2
		pg2["segments"] = all_segs
		pg2["sibling_segment"] = sibling_seg
		pg2["child_segments"] = child_segs
		pg2["junctions"] = junctions
		pg2["node_ids"] = pids2 + cids2
	graph["sibling_connectors"] = sibling_connectors
	# FamilyUnit：一段婚姻/伴侣关系及其共同子女，或无婚姻关系的亲子组合；仅用于布局与路由，不写入 Genealogy
	var family_units: Array = []
	var unit_by_marriage: Dictionary = {}
	var next_uid := 1
	for mi in range(marriage_edges.size()):
		var me_u: Dictionary = marriage_edges[mi]
		var ua: Dictionary = by_id.get(int(me_u["a"]), {})
		var ub: Dictionary = by_id.get(int(me_u["b"]), {})
		if ua.is_empty() or ub.is_empty():
			continue
		var unit := {
			"unit_id": next_uid, "partner_ids": [int(me_u["a"]), int(me_u["b"])], "child_ids": [],
			"marriage_id": mi, "kind": str(me_u.get("kind", "PARTNER_MARRIAGE")),
			"generation": int(ua.get("gen", 0)), "bounds": Rect2(), "center_position": Vector2.ZERO,
		}
		next_uid += 1
		family_units.append(unit)
		unit_by_marriage[mi] = unit
	for pg_u2 in parent_groups:
		var pg_d2: Dictionary = pg_u2
		var cids_u: Array = pg_d2.get("child_ids", [])
		if cids_u.is_empty():
			continue
		var uid := int(pg_d2.get("union_edge_index", -1))
		var attached := false
		if bool(pg_d2.get("has_union", false)) and uid >= 0 and unit_by_marriage.has(uid):
			var host_u: Dictionary = unit_by_marriage[uid]
			(host_u["child_ids"] as Array).append_array(cids_u)
			attached = true
		if not attached:
			var pids_u: Array = pg_d2.get("parent_ids", [])
			var first_gen := 0
			if not pids_u.is_empty() and by_id.has(int(pids_u[0])):
				first_gen = int((by_id[int(pids_u[0])] as Dictionary).get("gen", 0))
			elif not cids_u.is_empty() and by_id.has(int(cids_u[0])):
				first_gen = int((by_id[int(cids_u[0])] as Dictionary).get("gen", 0)) - 1
			family_units.append({
				"unit_id": next_uid, "partner_ids": pids_u.duplicate(), "child_ids": cids_u.duplicate(),
				"marriage_id": -1, "kind": str(pg_d2.get("kind", "")),
				"generation": first_gen, "bounds": Rect2(), "center_position": Vector2.ZERO,
			})
			next_uid += 1
	for fu_v in family_units:
		var fu: Dictionary = fu_v
		var fmin_x := 1e9
		var fmax_x := -1e9
		var fmin_y := 1e9
		var fmax_y := -1e9
		var fids: Array = (fu["partner_ids"] as Array) + (fu["child_ids"] as Array)
		for fid_v in fids:
			var fn: Dictionary = by_id.get(int(fid_v), {})
			if fn.is_empty():
				continue
			fmin_x = minf(fmin_x, float(fn["x"]) - NODE_R)
			fmax_x = maxf(fmax_x, float(fn["x"]) + NODE_R)
			fmin_y = minf(fmin_y, float(fn["y"]) - NODE_R)
			fmax_y = maxf(fmax_y, float(fn["y"]) + NODE_R)
		if fmin_x <= fmax_x:
			fu["bounds"] = Rect2(Vector2(fmin_x, fmin_y), Vector2(fmax_x - fmin_x, fmax_y - fmin_y))
			fu["center_position"] = Vector2((fmin_x + fmax_x) * 0.5, (fmin_y + fmax_y) * 0.5)
	graph["family_units"] = family_units
	# 轻量级连线冲突检查：统计连线穿过非关联节点、婚姻横线重叠、婚姻线穿过其他家庭区域
	var node_crossings := 0
	var marriage_overlaps := 0
	var family_crossings := 0
	for me_c_v in marriage_edges:
		var me_c: Dictionary = me_c_v
		var allowed_me := [int(me_c["a"]), int(me_c["b"])]
		var me_segs: Array = me_c.get("segments", [])
		for seg_v in me_segs:
			var s: Array = seg_v
			for node_c_v in nodes:
				var node_c: Dictionary = node_c_v
				if allowed_me.has(int(node_c["id"])):
					continue
				if _seg_dist(Vector2(float(node_c["x"]), float(node_c["y"])), s[0] as Vector2, s[1] as Vector2) < NODE_R - 2.0:
					node_crossings += 1
		for fu2_v in family_units:
			var fu2: Dictionary = fu2_v
			if int(fu2["marriage_id"]) == marriage_edges.find(me_c):
				continue
			var fb: Rect2 = fu2.get("bounds", Rect2())
			if fb.size.x <= 0.0:
				continue
			var touches_own := false
			for pid_c in fu2.get("partner_ids", []):
				if allowed_me.has(int(pid_c)):
					touches_own = true
					break
			if touches_own:
				continue
			for seg_v2 in me_segs:
				var s2: Array = seg_v2
				if fb.intersects(Rect2(s2[0] as Vector2, (s2[1] as Vector2) - (s2[0] as Vector2)).abs()):
					family_crossings += 1
					break
	for pg_c_v in parent_groups:
		var pg_c: Dictionary = pg_c_v
		var allowed_pg: Array = pg_c.get("node_ids", [])
		for seg_v3 in pg_c.get("segments", []):
			var s3: Array = seg_v3
			for node_c2_v in nodes:
				var node_c2: Dictionary = node_c2_v
				if allowed_pg.has(int(node_c2["id"])):
					continue
				if _seg_dist(Vector2(float(node_c2["x"]), float(node_c2["y"])), s3[0] as Vector2, s3[1] as Vector2) < NODE_R - 2.0:
					node_crossings += 1
	# 婚姻横线重叠检查
	var marriage_span_list: Array = []
	for me_o_v in marriage_edges:
		var me_o: Dictionary = me_o_v
		for seg_v4 in me_o.get("segments", []):
			var s4: Array = seg_v4
			if absf((s4[0] as Vector2).y - (s4[1] as Vector2).y) < 0.5:
				var xa := minf((s4[0] as Vector2).x, (s4[1] as Vector2).x)
				var xb := maxf((s4[0] as Vector2).x, (s4[1] as Vector2).x)
				for prev_v in marriage_span_list:
					var prev: Array = prev_v
					if absf(float(prev[0]) - (s4[0] as Vector2).y) < 0.5:
						if minf(xb, float(prev[2])) - maxf(xa, float(prev[1])) > 4.0:
							marriage_overlaps += 1
				marriage_span_list.append([(s4[0] as Vector2).y, xa, xb])
	graph["routing_stats"] = {"node_crossings": node_crossings, "marriage_overlaps": marriage_overlaps, "family_crossings": family_crossings}
	# 边界
	var min_x := 1e9
	var max_x := -1e9
	var min_y := 1e9
	var max_y := -1e9
	for node_v5 in nodes:
		var n5: Dictionary = node_v5
		min_x = minf(min_x, float(n5["x"]) - NODE_R)
		max_x = maxf(max_x, float(n5["x"]) + NODE_R)
		min_y = minf(min_y, float(n5["y"]) - NODE_R)
		max_y = maxf(max_y, float(n5["y"]) + NODE_R)
	for me4_v in marriage_edges:
		var me4: Dictionary = me4_v
		if me4.has("y"):
			min_y = minf(min_y, float(me4["y"]) - 10.0)
			max_y = maxf(max_y, float(me4["y"]) + 10.0)
	# 群婚集团框：包围集团成员节点（含顶部标题和底部姓名标签留白）
	var group_boxes: Array = []
	for grp_v in graph.get("marriage_groups", []):
		var grp_d: Dictionary = grp_v
		var g_min_x := 1e9
		var g_max_x := -1e9
		var g_min_y := 1e9
		var g_max_y := -1e9
		var valid := true
		for mid_v in grp_d.get("member_ids", []):
			var mn: Dictionary = by_id.get(int(mid_v), {})
			if mn.is_empty():
				valid = false
				break
			g_min_x = minf(g_min_x, float(mn["x"]))
			g_max_x = maxf(g_max_x, float(mn["x"]))
			g_min_y = minf(g_min_y, float(mn["y"]))
			g_max_y = maxf(g_max_y, float(mn["y"]))
		if not valid:
			continue
		var gb := Rect2(
			Vector2(g_min_x - 36.0, g_min_y - 46.0),
			Vector2((g_max_x - g_min_x) + 72.0, (g_max_y - g_min_y) + 100.0)
		)
		group_boxes.append({
			"group_id": int(grp_d["group_id"]),
			"member_ids": grp_d["member_ids"],
			"color": grp_d["color"],
			"label": str(grp_d.get("label", "群婚集团")),
			"bounds": gb,
		})
		min_x = minf(min_x, gb.position.x)
		max_x = maxf(max_x, gb.position.x + gb.size.x)
		min_y = minf(min_y, gb.position.y)
		max_y = maxf(max_y, gb.position.y + gb.size.y)
	graph["group_boxes"] = group_boxes
	graph["bounds"] = Rect2(Vector2(min_x - 60.0, min_y - 40.0), Vector2(max_x - min_x + 120.0, max_y - min_y + 80.0))
	# 代际统计
	graph["generations"] = _compute_generation_stats(nodes)
	if center_ego_id >= 0 and by_id.has(center_ego_id):
		var ego_nd: Dictionary = by_id[center_ego_id]
		var ego_gen := int(ego_nd.get("gen", 0))
		_shift_graph(graph, -float(ego_nd["x"]), -float(ego_nd["y"]))
		# Ego 模式下坐标已平移到 Ego 为原点，代际编号也同步改为相对 Ego 的代际：
		# Ego 所在代 = 0，父母 = -1，子女 = +1，保证代际参考线与节点行 y 坐标一致。
		if ego_gen != 0:
			for node_v6 in nodes:
				var n6: Dictionary = node_v6
				var rel_gen := int(n6.get("gen", 0)) - ego_gen
				n6["gen"] = rel_gen
				n6["birth_generation"] = rel_gen
			graph["generations"] = _compute_generation_stats(nodes)
	return graph


static func _compute_generation_stats(nodes: Array) -> Dictionary:
	var gen_stats: Dictionary = {}
	var fam_sets: Dictionary = {}
	var lin_sets: Dictionary = {}
	for node_v in nodes:
		var n: Dictionary = node_v
		var row := int(n.get("gen", 0))
		if not gen_stats.has(row):
			gen_stats[row] = {"gen": row, "births": 0, "alive": 0, "dead": 0, "families": 0, "lineages": 0}
			fam_sets[row] = {}
			lin_sets[row] = {}
		var st: Dictionary = gen_stats[row]
		st["births"] = int(st["births"]) + 1
		if bool(n.get("dead", false)):
			st["dead"] = int(st["dead"]) + 1
		else:
			st["alive"] = int(st["alive"]) + 1
		var fid := int(n.get("family_id", -1))
		if fid >= 0:
			(fam_sets[row] as Dictionary)[fid] = true
		var lid := int(n.get("lineage_id", -1))
		if lid >= 0:
			(lin_sets[row] as Dictionary)[lid] = true
		st["families"] = (fam_sets[row] as Dictionary).size()
		st["lineages"] = (lin_sets[row] as Dictionary).size()
	return gen_stats
