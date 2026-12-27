extends TestCase
## B5 精简测试：死亡成员展示与代际高亮、世系颜色稳定、婚姻统计、部落关系统计、可视化不修改底层数据。


func before_each() -> void:
	GameManager.abandon_game()


func after_each() -> void:
	GameManager.abandon_game()


func _tree() -> SceneTree:
	return Engine.get_main_loop() as SceneTree


func _free_node(node: Node) -> void:
	if node != null and is_instance_valid(node):
		var parent := node.get_parent()
		if parent != null:
			parent.remove_child(node)
		node.free()


func _new_rng(seed_value: int) -> RngService:
	var rng := RngManager.create_service(seed_value)
	for stream_name in DataManager.get_stream_names():
		rng.get_stream(str(stream_name))
	return rng


func _new_sim(seed_value: int = 20261226, env_id: String = "abundant", mode: String = "normal") -> WorldSimulator:
	return WorldSimulator.create_new(seed_value, env_id, _new_rng(seed_value), mode)


func _alive_in_clan(sim: WorldSimulator, clan_id: int, count: int) -> Array:
	var out: Array = []
	var society := sim.society_system()
	var clan: Clan = society.clans.get(clan_id, null)
	if clan == null:
		return out
	for mid in clan.member_ids:
		var a := sim.find_agent(int(mid))
		if a != null and a.alive:
			out.append(a)
			if out.size() >= count:
				break
	return out


func _partnership_edge_count(sim: WorldSimulator) -> int:
	var n := 0
	for edge_v in sim.genealogy.edges:
		if str((edge_v as Dictionary)["type"]) == Genealogy.TYPE_PARTNERSHIP:
			n += 1
	return n


func _find_record(records: Array, edge_id: int) -> Dictionary:
	for rec_v in records:
		var rec: Dictionary = rec_v
		if int(rec.get("edge_id", -1)) == edge_id:
			return rec
	return {}


func test_dead_members_displayed_with_hover_and_generation_stats() -> void:
	var sim := _new_sim()
	var dead := sim.find_agent(20)
	dead.alive = false
	dead.death_tick = 5
	dead.death_cause = "starvation"
	sim.genealogy.set_alive(20, false)
	var view := GenealogyView.new()
	_tree().root.add_child(view)
	view.size = Vector2(720, 1280)
	view.open(sim)
	var graph: Dictionary = view.graph
	assert_eq((graph["nodes"] as Array).size(), sim.agents.size(), "死亡成员仍保留在系谱图数据中")
	assert_true(bool((graph["by_id"][20] as Dictionary)["dead"]), "死亡成员标记为已死亡")
	assert_false(bool((graph["by_id"][1] as Dictionary)["dead"]), "存活成员与死亡成员状态区分")
	assert_true(str((graph["by_id"][20] as Dictionary).get("name", "")) != "", "节点包含真实姓名")
	var dead_text := view.build_hover_text(sim, 20)
	assert_true(dead_text.contains("已死亡"), "悬停死亡成员显示已死亡状态")
	assert_true(dead_text.contains("年龄："), "悬停信息显示年龄")
	var alive_text := view.build_hover_text(sim, 1)
	assert_true(alive_text.contains("存活"), "悬停存活成员显示存活状态")
	# 悬停节点显示浮框
	var n20: Dictionary = graph["by_id"][20]
	var p20 := view.world_to_screen(Vector2(float(n20["x"]), float(n20["y"])))
	view.update_hover(p20)
	assert_eq(view.hovered_agent_id, 20, "鼠标悬停死亡成员可识别")
	assert_true(view._tooltip_panel.visible, "悬停显示信息浮框")
	assert_true(view._tooltip_label.text.contains("已死亡"), "浮框显示死亡成员完整信息")
	# 代际统计与锁定
	var gens: Dictionary = graph.get("generations", {})
	assert_true(gens.has(0), "布局按世代层级分组")
	var st: Dictionary = gens[0]
	assert_true(int(st.get("births", 0)) > 0, "代际统计出生人数")
	assert_eq(int(st.get("births", 0)), int(st.get("alive", 0)) + int(st.get("dead", 0)), "代际存活+死亡=出生")
	assert_true(int(st.get("families", 0)) > 0, "代际统计家庭数量")
	assert_true(int(st.get("lineages", 0)) > 0, "代际统计世系分支数量")
	var gen_text := view.build_gen_hover_text(0)
	assert_true(gen_text.contains("出生") and gen_text.contains("存活") and gen_text.contains("死亡"), "代际悬停显示基本统计")
	assert_true(gen_text.contains("形成家庭") and gen_text.contains("世系分支"), "代际统计包含家庭与世系分支")
	view.lock_generation(0)
	assert_eq(view.locked_gen, 0, "点击代际可锁定高亮")
	assert_eq(view.active_gen(), 0, "锁定代际成为当前高亮代")
	view.lock_generation(0)
	assert_eq(view.locked_gen, -1, "再次点击同一代解除锁定")
	_free_node(view)


func test_lineage_colors_stable_across_reload_and_split() -> void:
	var sim := _new_sim(4242, "abundant")
	var org: OrganizationSystem = sim.organization_system()
	var view := GenealogyView.new()
	_tree().root.add_child(view)
	view.size = Vector2(720, 1280)
	view.open(sim)
	# 同一世系成员颜色一致
	var by_lineage: Dictionary = {}
	for node_v in view.graph["nodes"]:
		var node: Dictionary = node_v
		var lid := int(node.get("lineage_id", -1))
		if lid < 0:
			continue
		if by_lineage.has(lid):
			assert_eq(node["color"], by_lineage[lid], "同一世系群成员填充色一致")
		else:
			by_lineage[lid] = node["color"]
	# 分裂：新分支新颜色，原世系不变
	var split_src: Lineage = null
	for lid_v in org.lineages.keys():
		var l: Lineage = org.lineages[lid_v]
		if l.is_active() and l.member_ids.size() >= 2:
			split_src = l
			break
	assert_true(split_src != null, "存在可分裂世系")
	if split_src != null:
		var old_color := split_src.color
		var branch_id := int(split_src.member_ids[0])
		var new_lin := org.split_lineage(split_src.id, [branch_id], "Migration", sim.tick)
		assert_true(new_lin != null, "世系分裂成功")
		if new_lin != null:
			assert_ne(new_lin.color, old_color, "分裂后新世系获得独立颜色")
			assert_eq(split_src.color, old_color, "原世系颜色保持稳定")
			assert_eq(new_lin.parent_lineage_id, split_src.id, "新分支记录历史来源")
	# 读档后颜色保持稳定
	var colors_before: Dictionary = {}
	for lid_v in org.lineages.keys():
		colors_before[int(lid_v)] = (org.lineages[lid_v] as Lineage).color
	var data: Dictionary = sim.to_dict()
	var loaded := WorldSimulator.from_dict(data, _new_rng(4242))
	var org_loaded := loaded.organization_system()
	for lid_v in colors_before.keys():
		if org_loaded.lineages.has(int(lid_v)):
			assert_eq((org_loaded.lineages[int(lid_v)] as Lineage).color, str(colors_before[int(lid_v)]), "读档后世系颜色保持一致")
	_free_node(view)


func test_marriage_statistics_accurate_and_windowed() -> void:
	var sim := _new_sim()
	var society := sim.society_system()
	var g := sim.genealogy
	var c1 := _alive_in_clan(sim, 1, 4)
	var c2 := _alive_in_clan(sim, 2, 4)
	var c3 := _alive_in_clan(sim, 3, 2)
	assert_true(c1.size() >= 3 and c2.size() >= 3 and c3.size() >= 1, "初始氏族有足够存活成员")
	if c1.size() < 3 or c2.size() < 3 or c3.size() < 1:
		return
	var a1: Agent = c1[0]
	var a2: Agent = c1[1]
	var b1: Agent = c2[0]
	var b2: Agent = c2[1]
	var b3: Agent = c2[2]
	var c_agent: Agent = c3[0]
	var base_total := _partnership_edge_count(sim)
	var base := VisualizationData.build_marriage_stats(sim, 0, {})
	var base_pair_12 := int(((base["pairs"] as Dictionary).get("1_2", {}) as Dictionary).get("total", 0))
	var base_int_1 := int(((base["internal"] as Dictionary).get(1, {}) as Dictionary).get("total", 0))
	var base_13 := int(((base["pairs"] as Dictionary).get("1_3", {}) as Dictionary).get("total", 0))
	var base_23 := int(((base["pairs"] as Dictionary).get("2_3", {}) as Dictionary).get("total", 0))
	# 跨氏族 2 段（其中 1 段结束），氏族内部 1 段
	var e1 := g.add_partnership_edge(a1.id, b1.id, 1)
	var e2 := g.add_partnership_edge(a2.id, b2.id, 2)
	var e3 := g.add_partnership_edge(a1.id, a2.id, 3)
	assert_true(e1 > 0 and e2 > 0 and e3 > 0, "建立测试伴侣边")
	g.end_partnership_edge(e1, 5, "dissolved")
	# 历史归属优先：b3 与 c_agent 的婚姻记录当时归属 (2,3)，之后 b3 转入氏族 1
	var e4 := g.add_partnership_edge(b3.id, c_agent.id, 4)
	var lo_id := mini(b3.id, c_agent.id)
	var hi_id := maxi(b3.id, c_agent.id)
	var lo_clan := 2 if b3.id == lo_id else 3
	var hi_clan := 3 if lo_clan == 2 else 2
	var lo_tribe := 1 if lo_clan == 2 else 2
	var hi_tribe := 2 if lo_clan == 2 else 1
	sim.history.add_event(4, "partnership_formed", "测试婚姻历史归属", 0, 0, [lo_id, hi_id], -1, -1,
		{"a": lo_id, "b": hi_id, "clan_a": lo_clan, "clan_b": hi_clan, "tribe_a": lo_tribe, "tribe_b": hi_tribe}, WorldHistory.SOURCE_AGENT)
	assert_true(society.set_agent_clan(b3, 1), "婚姻后 b3 转入另一氏族")
	var stats := VisualizationData.build_marriage_stats(sim, 0, {})
	var records: Array = stats["records"]
	assert_eq(int(stats["total_marriages"]), base_total + 4, "统计包含全部 4 段新增婚姻")
	assert_eq(int(stats["active_marriages"]), int(base["active_marriages"]) + 3, "区分当前有效婚姻与已结束婚姻")
	assert_eq(int(stats["alive_marriages"]), int(base["alive_marriages"]) + 4, "双方存活婚姻计数正确")
	var pair_12: Dictionary = (stats["pairs"] as Dictionary).get("1_2", {})
	assert_eq(int(pair_12.get("total", 0)), base_pair_12 + 2, "跨氏族婚姻计数正确")
	assert_eq(int(pair_12.get("active", 0)), int(((base["pairs"] as Dictionary).get("1_2", {}) as Dictionary).get("active", 0)) + 1, "跨氏族有效婚姻计数正确")
	assert_eq(int(((stats["internal"] as Dictionary).get(1, {}) as Dictionary).get("total", 0)), base_int_1 + 1, "同氏族内部婚姻统计正确")
	# 同一婚姻不会重复计数：氏族对 + 内部 + 无归属 = 总记录数
	var sum_pairs := 0
	for key_v in (stats["pairs"] as Dictionary).keys():
		sum_pairs += int(((stats["pairs"] as Dictionary)[key_v] as Dictionary).get("total", 0))
	var sum_internal := 0
	for key_v in (stats["internal"] as Dictionary).keys():
		sum_internal += int(((stats["internal"] as Dictionary)[key_v] as Dictionary).get("total", 0))
	assert_eq(sum_pairs + sum_internal + int(stats["unaffiliated_marriages"]), int(stats["total_marriages"]), "每段婚姻只被统计一次")
	# 历史归属优先，不被成员当前氏族冒充
	var rec4 := _find_record(records, e4)
	assert_eq(str(rec4.get("attribution", "")), "historical", "有历史记录时使用婚姻发生时归属")
	assert_eq(int(rec4.get("clan_a", -1)), lo_clan, "历史归属氏族 A 正确")
	assert_eq(int(rec4.get("clan_b", -1)), hi_clan, "历史归属氏族 B 正确")
	var pair_23: Dictionary = (stats["pairs"] as Dictionary).get("2_3", {})
	assert_eq(int(pair_23.get("total", 0)), base_23 + 1, "历史归属仍计入原氏族对")
	assert_eq(int(pair_23.get("historical", 0)), int(((base["pairs"] as Dictionary).get("2_3", {}) as Dictionary).get("historical", 0)) + 1, "历史归属计数增加")
	assert_eq(int(((stats["pairs"] as Dictionary).get("1_3", {}) as Dictionary).get("total", 0)), base_13, "不按成员当前氏族伪造历史归属")
	assert_true(int(stats["historical_attribution_count"]) >= 1, "统计记录历史归属数量")
	assert_true(int(stats["current_fallback_count"]) >= 3, "无历史记录的婚姻标记为当前归属口径")
	# 无历史记录的记录明确标为 current
	var rec1 := _find_record(records, e1)
	assert_eq(str(rec1.get("attribution", "")), "current", "无历史记录时标记当前归属口径")
	# 统计窗口：最近一代只保留最高代参与的婚姻
	var gens: Dictionary = VisualizationData.compute_generations(sim)
	gens[b1.id] = 2
	var wstats := VisualizationData.build_marriage_stats(sim, 1, gens)
	assert_eq(int(wstats["total_marriages"]), 1, "最近一代窗口只统计该代参与的婚姻")
	assert_eq(int(wstats["all_total_marriages"]), base_total + 4, "窗口统计保留全部历史总量口径")
	var wrecords: Array = wstats["records"]
	assert_eq(wrecords.size(), 1, "窗口记录数量一致")
	if wrecords.size() == 1:
		assert_eq(int((wrecords[0] as Dictionary)["edge_id"]), e1, "窗口包含正确婚姻记录")
	# 婚姻记录查询
	var pair_records := VisualizationData.marriage_records(sim, 1, 2, 0, {})
	assert_true(pair_records.size() >= 2, "可查询两氏族之间的具体婚姻记录")
	var seen_edges: Dictionary = {}
	for rec_v in pair_records:
		var eid := int((rec_v as Dictionary)["edge_id"])
		assert_false(seen_edges.has(eid), "婚姻记录不重复")
		seen_edges[eid] = true


func test_tribe_statistics_and_dissolved_affiliation() -> void:
	var sim := _new_sim()
	var society := sim.society_system()
	var org: OrganizationSystem = sim.organization_system()
	var g := sim.genealogy
	var c1 := _alive_in_clan(sim, 1, 3)
	var c2 := _alive_in_clan(sim, 2, 2)
	var c3 := _alive_in_clan(sim, 3, 3)
	var c4 := _alive_in_clan(sim, 4, 3)
	assert_true(c1.size() >= 2 and c2.size() >= 1 and c3.size() >= 2 and c4.size() >= 2, "四个氏族有足够存活成员")
	if c1.size() < 2 or c2.size() < 1 or c3.size() < 2 or c4.size() < 2:
		return
	var base := VisualizationData.build_tribe_stats(sim, 0, {})
	var base_cats: Dictionary = base["category_totals"]
	var base_t1: Dictionary = (base["tribes"] as Dictionary).get(1, {})
	var base_t2: Dictionary = (base["tribes"] as Dictionary).get(2, {})
	var base_tp: Dictionary = base["tribe_pairs"]
	# 同部落不同氏族（氏族 1 & 2 同属部落 1）
	g.add_partnership_edge((c1[0] as Agent).id, (c2[0] as Agent).id, 1)
	# 跨部落（氏族 1 在部落 1，氏族 3 在部落 2）
	g.add_partnership_edge((c1[1] as Agent).id, (c3[0] as Agent).id, 2)
	# 同氏族内部（氏族 1 两名成员）
	g.add_partnership_edge((c1[0] as Agent).id, (c1[1] as Agent).id, 3)
	var stats := VisualizationData.build_tribe_stats(sim, 0, {})
	var cats: Dictionary = stats["category_totals"]
	assert_eq(int(cats["same_tribe"]), int(base_cats["same_tribe"]) + 1, "同部落不同氏族婚姻单独统计")
	assert_eq(int(cats["cross_tribe"]), int(base_cats["cross_tribe"]) + 1, "跨部落婚姻单独统计")
	assert_eq(int(cats["same_clan"]), int(base_cats["same_clan"]) + 1, "同氏族内部婚姻单独统计")
	var t1: Dictionary = (stats["tribes"] as Dictionary).get(1, {})
	var t2: Dictionary = (stats["tribes"] as Dictionary).get(2, {})
	assert_eq(int(t1["same_tribe_marriages"]), int(base_t1["same_tribe_marriages"]) + 1, "部落 1 内部氏族通婚统计正确")
	assert_eq(int(t1["cross_tribe_marriages"]), int(base_t1["cross_tribe_marriages"]) + 1, "部落 1 跨部落婚姻统计正确")
	assert_eq(int(t1["clan_internal_marriages"]), int(base_t1["clan_internal_marriages"]) + 1, "部落 1 同氏族内部婚姻单独统计")
	assert_eq(int(t2["cross_tribe_marriages"]), int(base_t2["cross_tribe_marriages"]) + 1, "部落 2 跨部落婚姻统计正确")
	var tp12: Dictionary = (stats["tribe_pairs"] as Dictionary).get("1_2", {})
	assert_eq(int(tp12.get("total", 0)), int(((base_tp as Dictionary).get("1_2", {}) as Dictionary).get("total", 0)) + 1, "部落对通婚数量正确")
	var affines: Array = t1.get("main_affines", [])
	var has_affine_2 := false
	for av in affines:
		if int((av as Dictionary).get("tribe_id", -1)) == 2:
			has_affine_2 = true
	assert_true(has_affine_2, "主要姻亲部落包含部落 2")
	# 解体后的当前归属：不把已解体氏族当作当前归属；历史记录保留
	var e_unhist := g.add_partnership_edge((c3[1] as Agent).id, (c4[1] as Agent).id, 4)
	var e_hist := g.add_partnership_edge((c3[1] as Agent).id, (c4[0] as Agent).id, 5)
	var lo_id := mini((c3[1] as Agent).id, (c4[0] as Agent).id)
	var hi_id := maxi((c3[1] as Agent).id, (c4[0] as Agent).id)
	var lo_clan := 3 if (c3[1] as Agent).id == lo_id else 4
	var hi_clan := 4 if lo_clan == 3 else 3
	sim.history.add_event(5, "partnership_formed", "测试部落内历史归属", 0, 0, [lo_id, hi_id], -1, -1,
		{"a": lo_id, "b": hi_id, "clan_a": lo_clan, "clan_b": hi_clan, "tribe_a": 2, "tribe_b": 2}, WorldHistory.SOURCE_AGENT)
	assert_true(org.force_dissolve_clan(4, "TestDissolve", 6), "氏族 4 解体")
	var stats2 := VisualizationData.build_tribe_stats(sim, 0, {})
	var clans2: Dictionary = stats2["clans"]
	assert_false(bool((clans2.get(4, {}) as Dictionary).get("active", true)), "解体氏族标记为不活跃")
	assert_eq(int((clans2.get(4, {}) as Dictionary).get("alive_population", -1)), 0, "解体氏族当前存活人口为 0")
	var t2_after: Dictionary = (stats2["tribes"] as Dictionary).get(2, {})
	assert_false((t2_after.get("clan_ids", []) as Array).has(4), "解体氏族不再属于当前部落成员")
	var expected_pop := 0
	for cid_v in t2_after.get("clan_ids", []):
		expected_pop += int((clans2.get(int(cid_v), {}) as Dictionary).get("alive_population", 0))
	assert_eq(int(t2_after.get("alive_population", -1)), expected_pop, "部落存活人口只统计当前活跃氏族")
	var recs2: Array = stats2["records"]
	var rec_unhist := _find_record(recs2, e_unhist)
	assert_eq(str(rec_unhist.get("attribution", "")), "current", "无历史记录婚姻使用当前归属口径")
	assert_true(int(rec_unhist.get("clan_a", -1)) != 4 and int(rec_unhist.get("clan_b", -1)) != 4, "解体后不出现错误的当前组织归属")
	var rec_hist := _find_record(recs2, e_hist)
	assert_eq(str(rec_hist.get("attribution", "")), "historical", "历史归属婚姻保留历史归属")
	assert_eq(int(rec_hist.get("clan_a", -1)), lo_clan, "历史记录保留解体前氏族归属 A")
	assert_eq(int(rec_hist.get("clan_b", -1)), hi_clan, "历史记录保留解体前氏族归属 B")
	assert_eq(str(rec_hist.get("category", "")), VisualizationData.CATEGORY_SAME_TRIBE, "历史同部落婚姻仍归入同部落类别")
	# 部落关系图中不出现已解体氏族节点
	var net := MarriageNetworkView.new()
	_tree().root.add_child(net)
	net.size = Vector2(720, 1280)
	net.open(sim, "tribe")
	assert_false((net.stats["tribes"][2] as Dictionary)["clan_ids"].has(4), "部落节点内部不含已解体氏族")
	net.select_clan(4)
	assert_true(net._detail_label.text.contains("已解体"), "氏族详情明确标注已解体")
	_free_node(net)


func test_visualization_does_not_mutate_underlying_data() -> void:
	var sim := _new_sim(4242, "abundant", "fast")
	for i in range(30):
		sim.step()
	var gen_before: Dictionary = sim.genealogy.to_dict()
	var org_before: Dictionary = sim.organization_system().to_dict()
	var soc_before: Dictionary = sim.society_system().to_dict()
	var hist_before: Dictionary = sim.history.to_dict()
	var view := GenealogyView.new()
	_tree().root.add_child(view)
	view.size = Vector2(720, 1280)
	view.open(sim)
	view.update_hover(Vector2(360, 500))
	view.lock_generation(0)
	view.show_page("clan_network")
	var net: MarriageNetworkView = view.network_view()
	assert_true(net != null, "系谱界面包含婚姻网络页面")
	if net != null:
		net.cycle_window()
		net.toggle_view_mode()
		net.select_pair("1_2")
		net.toggle_view_mode()
		net.set_window(0)
		net.select_clan(1)
		net.show_all_tribes()
		view.show_page("tribe_network")
		net.select_clan(1)
		net.show_all_tribes()
	view.show_page("genealogy")
	view.refresh()
	assert_true(sim.genealogy.to_dict() == gen_before, "可视化操作不修改 Genealogy 数据")
	assert_true(sim.organization_system().to_dict() == org_before, "可视化操作不修改 Lineage 等组织数据")
	assert_true(sim.society_system().to_dict() == soc_before, "可视化操作不修改 Clan 与 Tribe 数据")
	assert_true(sim.history.to_dict() == hist_before, "可视化操作不修改世界历史")
	_free_node(view)
