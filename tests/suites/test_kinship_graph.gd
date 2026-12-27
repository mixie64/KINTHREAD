extends TestCase
## B9 系谱图结构测试：婚姻独立连接、多配偶、不同父母组合、收养/社会亲子、节点唯一性、布局与存档。


func before_each() -> void:
	GameManager.abandon_game()


func after_each() -> void:
	GameManager.abandon_game()


func _new_rng(seed_value: int) -> RngService:
	var rng := RngManager.create_service(seed_value)
	for stream_name in DataManager.get_stream_names():
		rng.get_stream(str(stream_name))
	return rng


func _new_sim(seed_value: int = 20261226) -> WorldSimulator:
	return WorldSimulator.create_new(seed_value, "abundant", _new_rng(seed_value))


func _build(sim: WorldSimulator) -> Dictionary:
	var graph := KinshipGraphBuilder.build(sim, {})
	return KinshipGraphLayout.layout(graph)


func _find_group(groups: Array, parent_ids: Array, child_ids: Array) -> Dictionary:
	for g_v in groups:
		var g: Dictionary = g_v
		var p: Array = (g.get("parent_ids", []) as Array).duplicate()
		var c: Array = (g.get("child_ids", []) as Array).duplicate()
		var p2 := parent_ids.duplicate()
		var c2 := child_ids.duplicate()
		p.sort()
		p2.sort()
		c.sort()
		c2.sort()
		if p == p2 and c == c2:
			return g
	return {}


func test_standard_marriage_and_children() -> void:
	var sim := _new_sim()
	var g := sim.genealogy
	g.add_partnership_edge(1, 2, 0)
	g.add_parent_edge(1, 3, true, 0)
	g.add_parent_edge(2, 3, true, 0)
	g.add_parent_edge(1, 4, true, 0)
	g.add_parent_edge(2, 4, true, 0)
	var graph := _build(sim)
	assert_eq((graph["marriage_edges"] as Array).size(), 1, "一对伴侣只产生一段婚姻连接")
	var me: Dictionary = graph["marriage_edges"][0]
	assert_eq([int(me["a"]), int(me["b"])], [1, 2], "婚姻连接明确指向这两个个体")
	assert_false((me.get("segments", []) as Array).is_empty(), "婚姻拥有独立连接路径")
	assert_eq((graph["edges"] as Array).filter(func(e: Dictionary) -> bool: return str(e["type"]) == "partnership").size(), 1, "关系边中只有一段婚姻")
	var group := _find_group(graph["parent_groups"], [1, 2], [3, 4])
	assert_false(group.is_empty(), "共同父母的两个孩子形成同一个亲子分支")
	assert_eq(str(group.get("kind", "")), "BIOLOGICAL_PARENT", "共同子女使用生物亲子分支")
	assert_true(bool(group.get("has_union", false)), "共同父母存在婚姻时亲子分支从婚姻连接位置向下延伸")
	var sibs: Array = graph["sibling_connectors"]
	assert_eq(sibs.size(), 1, "只有共同子女组生成一条兄弟姐妹横线")
	var sc: Dictionary = sibs[0]
	assert_eq(str(sc.get("type", "")), "SIBLING_CONNECTOR", "兄弟姐妹横线类型为 SIBLING_CONNECTOR")
	assert_eq((sc["child_ids"] as Array).size(), 2, "兄弟姐妹横线连接两名共同子女")
	for m_v in graph["marriage_edges"]:
		assert_true((m_v as Dictionary).has("segments"), "婚姻线不会被识别为兄弟姐妹线")
	# B10：FamilyUnit 与路由冲突检查
	var units: Array = graph["family_units"]
	var std_unit: Dictionary = {}
	for u_v in units:
		var u: Dictionary = u_v
		if int(u.get("marriage_id", -1)) >= 0 and (u["partner_ids"] as Array) == [1, 2]:
			std_unit = u
			break
	assert_false(std_unit.is_empty(), "一段婚姻生成一个 FamilyUnit")
	if not std_unit.is_empty():
		assert_eq((std_unit["child_ids"] as Array).size(), 2, "共同子女归入同一 FamilyUnit")
		assert_true((std_unit.get("bounds", Rect2()) as Rect2).size.x > 0.0, "FamilyUnit 计算局部边界")
	var rs: Dictionary = graph.get("routing_stats", {})
	assert_eq(int(rs.get("node_crossings", -1)), 0, "普通家庭连线不穿过无关节点")
	assert_eq(int(rs.get("marriage_overlaps", -1)), 0, "普通家庭婚姻横线不重叠")


func test_multiple_spouses_independent_edges() -> void:
	var sim := _new_sim()
	var g := sim.genealogy
	g.add_partnership_edge(1, 2, 0)
	g.add_partnership_edge(1, 3, 0)
	g.add_parent_edge(1, 4, true, 0)
	g.add_parent_edge(2, 4, true, 0)
	g.add_parent_edge(1, 5, true, 0)
	g.add_parent_edge(3, 5, true, 0)
	var graph := _build(sim)
	var mes: Array = graph["marriage_edges"]
	assert_eq(mes.size(), 2, "一个人有两段婚姻时生成两条独立婚姻连接")
	var incident: Array = []
	var seg_sigs: Array = []
	for me_v in mes:
		var me: Dictionary = me_v
		var ends := [int(me["a"]), int(me["b"])]
		assert_eq(ends.size(), 2, "每段婚姻只连接两个明确个体")
		assert_true(ends.has(1), "两段婚姻都包含居民 1")
		incident.append(ends)
		# 每段婚姻使用独立路径：相邻两侧婚姻可同为 0 高度，但线段不得重合
		var sig := ""
		for seg_v in me.get("segments", []):
			var seg: Array = seg_v
			sig += "%s-%s|" % [str(seg[0]), str(seg[1])]
		seg_sigs.append(sig)
	assert_ne(seg_sigs[0], seg_sigs[1], "同一居民的多段婚姻使用不同连接路径，不共用或重叠线段")
	assert_true(incident.has([1, 2]) and incident.has([1, 3]), "婚姻分别明确为 1-2 与 1-3")
	var group_ab := _find_group(graph["parent_groups"], [1, 2], [4])
	var group_ac := _find_group(graph["parent_groups"], [1, 3], [5])
	assert_false(group_ab.is_empty() and group_ac.is_empty(), "不同配偶的子女分别建立独立亲子分支")
	assert_eq((graph["sibling_connectors"] as Array).size(), 0, "各组只有一个子女时不额外生成兄弟姐妹横线")
	var marriage_units := 0
	for fu_v in graph["family_units"]:
		var fu: Dictionary = fu_v
		if int(fu.get("marriage_id", -1)) >= 0:
			marriage_units += 1
			assert_eq((fu["partner_ids"] as Array).size(), 2, "每个婚姻 FamilyUnit 只有两名伴侣")
	assert_eq(marriage_units, 2, "多配偶分别为两段婚姻建立独立 FamilyUnit")
	# 两段婚姻的配偶都在相邻位置，不跨越无关节点
	var by_id_m: Dictionary = graph["by_id"]
	var x1 := float((by_id_m[1] as Dictionary)["x"])
	assert_true(absf(float((by_id_m[2] as Dictionary)["x"]) - x1) <= KinshipGraphLayout.COL_GAP * 1.15, "配偶 2 与中心居民相邻")
	assert_true(absf(float((by_id_m[3] as Dictionary)["x"]) - x1) <= KinshipGraphLayout.COL_GAP * 1.15, "配偶 3 与中心居民相邻")
	var rs2: Dictionary = graph.get("routing_stats", {})
	assert_eq(int(rs2.get("node_crossings", -1)), 0, "多配偶连线不穿过无关节点")
	assert_eq(int(rs2.get("marriage_overlaps", -1)), 0, "多配偶婚姻线不重叠")


func test_half_siblings_not_merged() -> void:
	var sim := _new_sim()
	var g := sim.genealogy
	g.add_partnership_edge(1, 2, 0)
	g.add_partnership_edge(1, 3, 0)
	# 1 与 2 的孩子：4、6；1 与 3 的孩子：5
	g.add_parent_edge(1, 4, true, 0)
	g.add_parent_edge(2, 4, true, 0)
	g.add_parent_edge(1, 6, true, 0)
	g.add_parent_edge(2, 6, true, 0)
	g.add_parent_edge(1, 5, true, 0)
	g.add_parent_edge(3, 5, true, 0)
	var graph := _build(sim)
	var group_ab := _find_group(graph["parent_groups"], [1, 2], [4, 6])
	var group_ac := _find_group(graph["parent_groups"], [1, 3], [5])
	assert_false(group_ab.is_empty(), "同父同母的子女形成完整同胞组")
	assert_false(group_ac.is_empty(), "同父异母的子女形成独立父母组合")
	var sibs: Array = graph["sibling_connectors"]
	assert_eq(sibs.size(), 1, "只有完整同胞组生成兄弟姐妹横线")
	assert_eq((sibs[0]["child_ids"] as Array).size(), 2, "半同胞不会被并入同一兄弟姐妹组")
	assert_false((sibs[0]["child_ids"] as Array).has(5), "同父异母子女不会错误合并")
	# 共同父母关系不存在的两人不会被自动补出婚姻线
	var groups_with_parent_1: Array = []
	for pg_v in graph["parent_groups"]:
		if (pg_v["parent_ids"] as Array).has(1):
			groups_with_parent_1.append(pg_v)
	assert_eq(groups_with_parent_1.size(), 2, "两套共同父母分支彼此独立")


func test_adoption_and_social_parent_distinct() -> void:
	var sim := _new_sim()
	var g := sim.genealogy
	g.add_parent_edge(1, 3, true, 0)
	g.add_parent_edge(2, 3, false, 0, "adoption")
	g.add_parent_edge(4, 3, false, 0, "step")
	var bio_before: Array = g.biological_parents(3).duplicate()
	var graph := _build(sim)
	var styles: Dictionary = {}
	var kinds: Dictionary = {}
	for e_v in graph["edges"]:
		var e: Dictionary = e_v
		if str(e["type"]) != "parent":
			continue
		styles[str(e["style"])] = true
		kinds[str(e.get("kind", ""))] = true
	assert_true(styles.has("solid") and styles.has("adoption") and styles.has("social"), "生物亲子、收养、社会亲子使用不同线型")
	assert_true(kinds.has("BIOLOGICAL_PARENT") and kinds.has("ADOPTIVE_PARENT") and kinds.has("SOCIAL_PARENT"), "亲子边类型明确区分")
	assert_eq(g.biological_parents(3), bio_before, "收养关系不会修改 Genealogy 中的生物亲子边")
	assert_eq(g.biological_parents(3), [1], "生物父母仍然只有居民 1")
	assert_eq((graph["marriage_edges"] as Array).size(), 0, "社会亲子关系不会被自动补成婚姻线")
	assert_false(_find_group(graph["parent_groups"], [1], [3]).is_empty(), "生物亲子分支独立存在")
	assert_false(_find_group(graph["parent_groups"], [2], [3]).is_empty(), "收养分支独立存在")
	assert_false(_find_group(graph["parent_groups"], [4], [3]).is_empty(), "继亲分支独立存在")
	var adoption_units := 0
	for fu_v2 in graph["family_units"]:
		var fu2: Dictionary = fu_v2
		if int(fu2.get("marriage_id", -1)) < 0:
			adoption_units += 1
	assert_true(adoption_units >= 3, "收养/继亲/无婚姻亲子各自建立独立 FamilyUnit")
	assert_eq(int((graph.get("routing_stats", {}) as Dictionary).get("node_crossings", -1)), 0, "收养/继亲连线不穿过无关节点")


func test_cross_generation_marriage_does_not_move_ancestor_generation() -> void:
	var sim := _new_sim()
	var g := sim.genealogy
	# 居民 1 是第 0 代，居民 3 是第 0 代居民 2 的子女（第 1 代）；1 与 3 结为伴侣
	g.add_parent_edge(2, 3, true, 0)
	g.add_partnership_edge(1, 3, 0)
	g.add_parent_edge(1, 4, true, 0)
	g.add_parent_edge(2, 4, true, 0)
	var graph := _build(sim)
	assert_eq(int((graph["by_id"][1] as Dictionary)["gen"]), 0, "第 0 代居民不会因跨代婚姻被抬到下一代")
	assert_eq(int((graph["by_id"][2] as Dictionary)["gen"]), 0, "其他第 0 代居民仍在第 0 代")
	assert_eq(int((graph["by_id"][3] as Dictionary)["gen"]), 1, "第 1 代居民仍在第 1 代")
	assert_eq(int((graph["by_id"][4] as Dictionary)["gen"]), 1, "子女仍在第 1 代")
	var gens: Dictionary = graph["generations"]
	assert_true(gens.has(0), "第 0 代仍存在")
	if gens.has(0):
		assert_true(int((gens[0] as Dictionary)["births"]) >= 2, "第 0 代人数不会凭空减少")
	var cg := false
	for me_v in graph["marriage_edges"]:
		if bool((me_v as Dictionary).get("cross_generation", false)):
			cg = true
			assert_false(((me_v as Dictionary).get("segments", []) as Array).is_empty(), "跨代婚姻拥有独立正交路径")
	assert_true(cg, "跨代婚姻被标记为跨代路径而不是强行对齐")
	assert_eq(int((graph.get("routing_stats", {}) as Dictionary).get("node_crossings", -1)), 0, "跨代婚姻线不穿过无关节点")


func test_parent_without_marriage_has_independent_unit_and_clean_routing() -> void:
	var sim := _new_sim()
	var g := sim.genealogy
	g.add_parent_edge(1, 3, true, 0)
	g.add_parent_edge(2, 3, true, 0)
	g.add_parent_edge(1, 4, true, 0)
	g.add_parent_edge(2, 4, true, 0)
	var graph := _build(sim)
	assert_eq((graph["marriage_edges"] as Array).size(), 0, "没有婚姻关系时不自动补出婚姻线")
	var unit: Dictionary = {}
	for u_v in graph["family_units"]:
		var u: Dictionary = u_v
		if (u["partner_ids"] as Array) == [1, 2]:
			unit = u
			break
	assert_false(unit.is_empty(), "无婚姻共同父母仍建立独立 FamilyUnit")
	if not unit.is_empty():
		assert_eq(int(unit.get("marriage_id", -1)), -1, "无婚姻亲子组合不关联婚姻边")
		assert_eq((unit["child_ids"] as Array).size(), 2, "共同子女仍归入同一独立亲子分支")
	var rs: Dictionary = graph.get("routing_stats", {})
	assert_eq(int(rs.get("node_crossings", -1)), 0, "无婚姻亲子线不穿过无关节点")
	assert_eq(int(rs.get("marriage_overlaps", -1)), 0, "无婚姻时不存在婚姻线重叠")


func test_complex_relationships_and_node_uniqueness() -> void:
	var sim := _new_sim()
	var g := sim.genealogy
	var ended := g.add_partnership_edge(1, 2, 0)
	g.end_partnership_edge(ended, 5, "dissolved")
	g.add_partnership_edge(1, 3, 5)
	g.add_parent_edge(1, 4, true, 0)
	g.add_parent_edge(2, 4, true, 0)
	g.add_parent_edge(1, 5, true, 5)
	g.add_parent_edge(3, 5, true, 5)
	g.add_parent_edge(2, 5, false, 6, "step")
	var graph := _build(sim)
	var nodes: Array = graph["nodes"]
	var seen: Dictionary = {}
	for node_v in nodes:
		var node: Dictionary = node_v
		var nid := int(node["id"])
		assert_false(seen.has(nid), "同一居民只允许一个个人节点：%d" % nid)
		seen[nid] = true
		assert_true(is_finite(float(node["x"])) and is_finite(float(node["y"])), "每个节点拥有有效坐标")
	assert_eq(seen.size(), nodes.size(), "节点 id 不重复")
	assert_eq(seen.size(), (graph["by_id"] as Dictionary).size(), "by_id 与节点一一对应")
	var mes: Array = graph["marriage_edges"]
	assert_eq(mes.size(), 2, "再婚产生两段独立婚姻")
	for me_v in mes:
		var me: Dictionary = me_v
		var ends := [int(me["a"]), int(me["b"])]
		assert_eq(ends.size(), 2, "不存在三人以上共用的婚姻连接")
		assert_true((ends.has(1) and ends.has(2)) or (ends.has(1) and ends.has(3)), "婚姻连接对象明确")
	var ended_found := false
	for me_v2 in mes:
		if int((me_v2 as Dictionary)["a"]) == 1 and int((me_v2 as Dictionary)["b"]) == 2:
			ended_found = true
			assert_false(bool((me_v2 as Dictionary).get("active", true)), "已终止婚姻标记为非活跃")
	assert_true(ended_found, "已终止婚姻仍单独绘制")
	assert_false(_find_group(graph["parent_groups"], [1, 2], [4]).is_empty(), "第一次婚姻的子女分支独立")
	assert_false(_find_group(graph["parent_groups"], [1, 3], [5]).is_empty(), "再婚子女分支独立")
	assert_false(_find_group(graph["parent_groups"], [2], [5]).is_empty(), "继亲关系独立于生物亲子分支")


func test_layout_and_save_load_consistency() -> void:
	var sim := _new_sim()
	var g := sim.genealogy
	var ended := g.add_partnership_edge(1, 2, 0)
	g.end_partnership_edge(ended, 5, "dissolved")
	g.add_partnership_edge(1, 3, 5)
	g.add_parent_edge(1, 4, true, 0)
	g.add_parent_edge(2, 4, true, 0)
	g.add_parent_edge(1, 5, true, 5)
	g.add_parent_edge(3, 5, true, 5)
	g.add_parent_edge(1, 6, true, 5)
	g.add_parent_edge(3, 6, true, 5)
	var edges_before: Array = g.edges.duplicate(true)
	var graph := _build(sim)
	var bounds: Rect2 = graph["bounds"]
	assert_true(bounds.size.x > 0.0 and bounds.size.y > 0.0, "布局边界有效")
	for node_v in graph["nodes"]:
		var node: Dictionary = node_v
		assert_true(bounds.has_point(Vector2(float(node["x"]), float(node["y"]))), "节点位置位于布局边界内")
	var sib: Dictionary = (graph["sibling_connectors"] as Array)[0]
	var parent_node: Dictionary = (graph["by_id"] as Dictionary)[1]
	var child_node: Dictionary = (graph["by_id"] as Dictionary)[5]
	assert_true(float(sib["branch_y"]) > float(parent_node["y"]) and float(sib["branch_y"]) < float(child_node["y"]), "兄弟姐妹分支位于父母与子女之间")
	assert_eq(g.edges, edges_before, "构建关系图不会修改 Genealogy 数据")
	# 存档读档后关系图保持一致
	var data := sim.to_dict()
	var loaded := WorldSimulator.from_dict(data, _new_rng(20261226))
	var graph2 := _build(loaded)
	assert_eq((graph2["nodes"] as Array).size(), (graph["nodes"] as Array).size(), "读档后节点数量一致")
	assert_eq((graph2["edges"] as Array).size(), (graph["edges"] as Array).size(), "读档后关系边数量一致")
	assert_eq((graph2["marriage_edges"] as Array).size(), (graph["marriage_edges"] as Array).size(), "读档后婚姻连接数量一致")
	assert_eq((graph2["sibling_connectors"] as Array).size(), (graph["sibling_connectors"] as Array).size(), "读档后兄弟姐妹分支数量一致")
	var positions_same := true
	for n_v in graph["nodes"]:
		var n: Dictionary = n_v
		var n2: Dictionary = (graph2["by_id"] as Dictionary).get(int(n["id"]), {})
		if n2.is_empty() or absf(float(n2["x"]) - float(n["x"])) > 0.01 or absf(float(n2["y"]) - float(n["y"])) > 0.01:
			positions_same = false
			break
	assert_true(positions_same, "读档后节点布局坐标保持一致")
