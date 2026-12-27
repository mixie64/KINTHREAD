extends TestCase
## 实时谱系图与氏族/亲属制度面板测试：节点形状/部落颜色/关系线型/死亡标记、选中信息、
## 聚焦/筛选/缩放/拖动、刷新、性能、制度面板数据与文本、世界场景入口集成。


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


func _new_sim(seed_value: int, env_id: String) -> WorldSimulator:
	return WorldSimulator.create_new(seed_value, env_id, _new_rng(seed_value))


func _prepare_sim_with_edges() -> WorldSimulator:
	var sim := _new_sim(20261226, "abundant")
	var g := sim.genealogy
	g.add_parent_edge(1, 3, true, 0)
	g.add_parent_edge(2, 3, true, 0)
	g.add_parent_edge(4, 3, false, 0, "step")
	g.add_parent_edge(5, 6, false, 0, "adoption")
	g.add_partnership_edge(7, 8, 0)
	var ended := g.add_partnership_edge(9, 10, 0)
	g.end_partnership_edge(ended, 5, "dissolved")
	var dead := sim.find_agent(20)
	dead.alive = false
	dead.death_tick = 5
	dead.death_cause = "starvation"
	g.set_alive(20, false)
	return sim


func _make_view(sim: WorldSimulator) -> GenealogyView:
	var view := GenealogyView.new()
	_tree().root.add_child(view)
	view.size = Vector2(720, 1280)
	view.open(sim)
	return view


func test_genealogy_tutorial_covers_controls_and_right_click_ego() -> void:
	var sim := _prepare_sim_with_edges()
	var view := GenealogyView.new()
	_tree().root.add_child(view)
	view.size = Vector2(1280, 720)
	view.open(sim)
	view.show_tutorial()
	assert_true(view.is_tutorial_open(), "谱系页可打开专项指引")
	var overlay: TutorialOverlay = view.tutorial_overlay()
	assert_eq(overlay.step_count(), 9, "谱系指引覆盖页面各主要区域")
	var next_button: Button = overlay.find_child("NextButton", true, false)
	var title_label: Label = overlay.find_child("TitleLabel", true, false)
	var body_label: Label = overlay.find_child("BodyLabel", true, false)
	for i in range(5):
		next_button.pressed.emit()
	assert_eq(overlay.current_step_index(), 5, "前进到关系线开关步骤")
	assert_true(title_label.text.contains("关系线"), "有关系线开关专项步骤标题")
	assert_true(body_label.text.contains("勾选"), "说明可通过勾选框禁用各类关系线")
	next_button.pressed.emit()
	assert_eq(overlay.current_step_index(), 6, "前进到右键聚焦步骤")
	assert_true(title_label.text.contains("右键"), "有右键聚焦专项步骤标题")
	assert_true(body_label.text.contains("Ego"), "右键步骤说明进入 Ego 模式")
	assert_true(body_label.text.contains("右键其他节点"), "说明 Ego 内可右键切换中心")
	assert_true(body_label.text.contains("返回谱系图"), "说明如何退出 Ego 模式")
	(overlay.find_child("SkipButton", true, false) as Button).pressed.emit()
	assert_false(view.is_tutorial_open(), "跳过谱系指引后关闭")
	# 再次通过工具栏「指引」按钮打开
	(view.find_child("HelpButton", true, false) as Button).pressed.emit()
	assert_true(view.is_tutorial_open(), "点击指引按钮可重新打开说明")
	# 在 Ego 模式中打开指引会先退回普通谱系图
	view.enter_ego_mode(3)
	view.show_tutorial()
	assert_false(view._ego_mode, "Ego 模式下打开指引会先退出 Ego")
	view.close()
	assert_false(view.is_tutorial_open(), "关闭谱系页时同步关闭指引")
	_free_node(view)


func test_genealogy_line_toggles_disable_each_edge_type() -> void:
	var sim := _prepare_sim_with_edges()
	var view := GenealogyView.new()
	_tree().root.add_child(view)
	view.size = Vector2(1280, 720)
	view.open(sim)
	var toggle_specs := {
		"LineBioToggle": ["show_bio_parent", {"type": "parent", "style": "solid"}],
		"LineSocialToggle": ["show_social_parent", {"type": "parent", "style": "social"}],
		"LineAdoptionToggle": ["show_adoptive_parent", {"type": "parent", "style": "adoption"}],
		"LineMarriageToggle": ["show_active_marriage", {"type": "partnership", "active": true}],
		"LineEndedMarriageToggle": ["show_ended_marriage", {"type": "partnership", "active": false}],
	}
	for toggle_name in toggle_specs.keys():
		var cb: CheckBox = view.find_child(str(toggle_name), true, false) as CheckBox
		assert_true(cb != null, "存在关系线勾选框：%s" % str(toggle_name))
		if cb == null:
			continue
		assert_true(cb.button_pressed, "默认勾选：%s" % str(toggle_name))
		var prop := str((toggle_specs[toggle_name] as Array)[0])
		var sample_edge: Dictionary = (toggle_specs[toggle_name] as Array)[1]
		assert_true(bool(view.get(prop)), "默认启用：%s" % prop)
		assert_true(bool(view.call("_simple_edge_visible", sample_edge)), "默认绘制对应关系线：%s" % prop)
		cb.button_pressed = false
		assert_false(bool(view.get(prop)), "取消勾选后关闭：%s" % prop)
		assert_false(bool(view.call("_simple_edge_visible", sample_edge)), "取消勾选后不再绘制对应关系线：%s" % prop)
		cb.button_pressed = true
		assert_true(bool(view.get(prop)), "重新勾选后恢复：%s" % prop)
	# 照料关系线默认不显示，可勾选开启
	var care_cb: CheckBox = view.find_child("LineCareToggle", true, false) as CheckBox
	assert_true(care_cb != null, "存在照料关系线勾选框")
	if care_cb != null:
		assert_false(care_cb.button_pressed, "照料关系线默认不显示")
		assert_false(bool(view.call("_simple_edge_visible", {"type": "care"})), "默认不绘制照料线")
		care_cb.button_pressed = true
		assert_true(bool(view.get("show_care")), "勾选后开启照料关系线")
		assert_true(bool(view.call("_simple_edge_visible", {"type": "care"})), "勾选后绘制照料线")
		care_cb.button_pressed = false
		assert_false(bool(view.get("show_care")), "再次取消勾选关闭照料关系线")
	view.close()
	_free_node(view)


func test_genealogy_view_shapes_colors_edges_and_dead() -> void:
	var sim := _prepare_sim_with_edges()
	var view := _make_view(sim)
	var graph: Dictionary = view.graph
	var nodes: Array = graph["nodes"]
	assert_eq(nodes.size(), 20, "全部 20 名居民（含死者）显示为节点")
	var society := sim.society_system()
	var ids: Dictionary = {}
	for node_v in nodes:
		var node: Dictionary = node_v
		var a := sim.find_agent(int(node["id"]))
		assert_true(a != null, "节点对应真实居民")
		assert_false(ids.has(int(node["id"])), "不存在重复节点")
		ids[int(node["id"])] = true
		assert_eq(str(node["shape"]), "triangle" if a.sex == "male" else "circle", "节点形状按性别区分（三角形男/圆形女）")
		var clan: Clan = society.clans.get(a.clan_id, null)
		var tribe: Tribe = society.tribes.get(clan.tribe_id, null) if clan != null else null
		var org_sys := sim.organization_system()
		var lineage: Lineage = org_sys.lineages.get(a.lineage_id, null) if org_sys != null and a.lineage_id >= 0 else null
		var expected_fill: Color = Color.from_string(lineage.color, GenealogyView.NEUTRAL_COLOR.to_html(false)) if lineage != null and lineage.color != "" else GenealogyView.NEUTRAL_COLOR
		assert_eq(node["color"], expected_fill, "节点填充色表示所属世系群")
		var expected_ring: Color = tribe.color if (clan != null and clan.is_active() and tribe != null) else Color(0.55, 0.55, 0.55)
		assert_eq(node["org_color"], expected_ring, "节点外环颜色表示当前所属部落")
		assert_eq(bool(node["dead"]), not a.alive, "死亡居民标记正确")
	assert_true(bool((graph["by_id"][20] as Dictionary)["dead"]), "死亡居民保留节点并标记")
	var edge_styles: Dictionary = {}
	for edge_v in graph["edges"]:
		var e: Dictionary = edge_v
		var key := "%s|%s|%d|%d" % [str(e["type"]), str(e.get("style", "")), int(e["a"]), int(e["b"])]
		assert_false(edge_styles.has(key), "不存在重复连线")
		edge_styles[key] = true
	assert_true(edge_styles.has("parent|solid|1|3"), "生物学亲子为实线")
	assert_true(edge_styles.has("parent|solid|2|3"), "第二位生物学父母为实线")
	assert_true(edge_styles.has("parent|social|4|3"), "社会亲子为虚线样式")
	assert_true(edge_styles.has("parent|adoption|5|6"), "收养为点划线样式")
	assert_true(edge_styles.has("partnership|partnership_active|7|8"), "活跃伴侣连线")
	assert_true(edge_styles.has("partnership|partnership_ended|9|10"), "已结束伴侣连线与活跃关系区分")
	assert_eq(graph["edges"].size(), 6, "合成关系边数量正确")
	_free_node(view)


func test_genealogy_view_selection_info_focus_and_refresh() -> void:
	var sim := _prepare_sim_with_edges()
	var view := _make_view(sim)
	var node3: Dictionary = view.graph["by_id"][3]
	var pos := view.world_to_screen(Vector2(float(node3["x"]), float(node3["y"])))
	assert_true(view.select_at(pos), "点击节点可选中居民")
	assert_eq(view.selected_id, 3, "选中居民 3")
	var info := view.build_info_text(sim, 3)
	assert_true(info.contains(sim.find_agent(3).display_name()), "信息含居民姓名")
	assert_false(info.contains("居民 #"), "信息不含居民编号")
	var p1_name := sim.find_agent(1).display_name()
	var p2_name := sim.find_agent(2).display_name()
	assert_true(info.contains("生物父母：%s、%s" % [p1_name, p2_name]), "信息显示生物父母姓名")
	assert_true(info.contains("社会父母：%s" % sim.find_agent(4).display_name()), "信息显示社会父母姓名")
	assert_true(info.contains("子女：无"), "信息显示子女")
	assert_true(info.contains("兄弟姐妹："), "信息显示兄弟姐妹")
	assert_true(info.contains("跨氏族亲属："), "信息显示跨氏族亲属")
	assert_true((view.get_node("InfoLabel") as Label).text.contains(sim.find_agent(3).display_name()), "信息面板文本同步")
	# 聚焦选中：只保留该居民及其父母/子女/伴侣/兄弟姐妹
	view.set_focus_scope("ego")
	var ego_graph: Dictionary = view.graph
	assert_true(ego_graph["by_id"].has(3), "聚焦保留选中居民")
	assert_true(ego_graph["by_id"].has(1) and ego_graph["by_id"].has(2) and ego_graph["by_id"].has(4), "聚焦包含父母")
	assert_false(ego_graph["by_id"].has(20), "聚焦不包含无关居民")
	view.set_focus_scope("all")
	assert_eq((view.graph["nodes"] as Array).size(), 20, "返回全部谱系")
	# 新增关系后刷新
	var edges_before: int = (view.graph["edges"] as Array).size()
	assert_true(sim.genealogy.add_parent_edge(6, 7, true, 1) > 0, "新增一条亲子关系")
	view.refresh()
	assert_eq((view.graph["edges"] as Array).size(), edges_before + 1, "刷新后新增连线")
	assert_eq((view.graph["nodes"] as Array).size(), 20, "刷新后节点不重复")
	assert_true(bool((view.graph["by_id"][3] as Dictionary)["selected"]), "刷新后保持选中状态")
	# 死亡状态刷新
	var dead2 := sim.find_agent(18)
	dead2.alive = false
	sim.genealogy.set_alive(18, false)
	view.refresh()
	assert_true(bool((view.graph["by_id"][18] as Dictionary)["dead"]), "刷新后死亡标记更新")
	_free_node(view)


func test_genealogy_view_filters_zoom_pan_and_input() -> void:
	var sim := _prepare_sim_with_edges()
	var view := _make_view(sim)
	var society := sim.society_system()
	var clan_of_1 := sim.find_agent(1).clan_id
	view.set_filter("clan", clan_of_1)
	assert_true((view.graph["nodes"] as Array).size() > 0, "按氏族筛选有节点")
	for node_v in view.graph["nodes"]:
		assert_eq(int((node_v as Dictionary)["clan_id"]), clan_of_1, "筛选后仅包含该氏族成员")
	var tribe_of_1 := (society.clans[clan_of_1] as Clan).tribe_id
	view.set_filter("tribe", tribe_of_1)
	assert_true((view.graph["nodes"] as Array).size() > 0, "按部落筛选有节点")
	for node_v in view.graph["nodes"]:
		assert_eq(int((node_v as Dictionary)["tribe_id"]), tribe_of_1, "筛选后仅包含该部落成员")
	view.set_filter("all")
	assert_eq((view.graph["nodes"] as Array).size(), 20, "清除筛选后显示全部居民")
	view.cycle_filter()
	assert_eq(view.filter_kind, "tribe", "循环筛选切换到部落筛选")
	assert_true((view.get_node("Toolbar/FilterButton") as Button).text.contains("部落"), "筛选按钮文本更新")
	view.set_filter("all")
	# 缩放
	view.reset_view()
	assert_almost_eq(view.zoom, 1.0, 0.0001, "重置缩放")
	assert_eq(view.pan, Vector2.ZERO, "重置平移")
	view.zoom_by(1.5)
	assert_almost_eq(view.zoom, 1.5, 0.0001, "放大")
	view.zoom_by(100.0)
	assert_almost_eq(view.zoom, 3.0, 0.0001, "缩放上限")
	view.zoom_by(0.0001)
	assert_almost_eq(view.zoom, 0.25, 0.0001, "缩放下限")
	view.reset_view()
	view.pan_by(Vector2(12, -8))
	assert_eq(view.pan, Vector2(12, -8), "平移画布")
	# 滚轮缩放
	view.reset_view()
	var wheel := InputEventMouseButton.new()
	wheel.button_index = MOUSE_BUTTON_WHEEL_UP
	wheel.pressed = true
	wheel.position = Vector2(360, 600)
	view._gui_input(wheel)
	assert_true(view.zoom > 1.0, "滚轮向上放大")
	# 拖动平移且不误选
	view.reset_view()
	var before_pan := view.pan
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	press.position = Vector2(300, 500)
	view._gui_input(press)
	var motion := InputEventMouseMotion.new()
	motion.position = Vector2(340, 530)
	motion.button_mask = MOUSE_BUTTON_MASK_LEFT
	view._gui_input(motion)
	var release := InputEventMouseButton.new()
	release.button_index = MOUSE_BUTTON_LEFT
	release.pressed = false
	release.position = Vector2(340, 530)
	view._gui_input(release)
	assert_true(view.pan != before_pan, "拖动改变平移")
	assert_eq(view.selected_id, -1, "拖动不会误选节点")
	# 点击节点选中
	view.reset_view()
	var n5: Dictionary = view.graph["by_id"][5]
	var p5 := view.world_to_screen(Vector2(float(n5["x"]), float(n5["y"])))
	var click_press := InputEventMouseButton.new()
	click_press.button_index = MOUSE_BUTTON_LEFT
	click_press.pressed = true
	click_press.position = p5
	view._gui_input(click_press)
	var click_release := InputEventMouseButton.new()
	click_release.button_index = MOUSE_BUTTON_LEFT
	click_release.pressed = false
	click_release.position = p5
	view._gui_input(click_release)
	assert_eq(view.selected_id, 5, "点击节点选中对应居民")
	_free_node(view)


func test_genealogy_view_performance_many_nodes() -> void:
	var sim := _new_sim(20261226, "abundant")
	var view := _make_view(sim)
	for i in range(120):
		var a := Agent.new()
		a.id = 1000 + i
		a.x = 10 + (i % 20)
		a.y = 10 + (i / 20)
		a.age = 25.0
		a.birth_tick = -500
		a.alive = true
		a.sex = "female" if i % 2 == 0 else "male"
		a.clan_id = 1 + (i % 4)
		sim.agents.append(a)
		sim.genealogy.register_node(a.id, true)
	sim._rebuild_population_index()
	var t0 := Time.get_ticks_msec()
	view.refresh()
	var elapsed := Time.get_ticks_msec() - t0
	assert_eq((view.graph["nodes"] as Array).size(), sim.agents.size(), "120+ 名居民全部布局为节点")
	assert_true(elapsed < 3000, "大量居民谱系构建保持可用（%d ms）" % elapsed)
	var seen: Dictionary = {}
	for node_v in view.graph["nodes"]:
		var nid := int((node_v as Dictionary)["id"])
		assert_false(seen.has(nid), "大规模节点不重复")
		seen[nid] = true
	_free_node(view)


func _first_alive_in_clan(sim: WorldSimulator, clan_id: int) -> Agent:
	var society := sim.society_system()
	var clan: Clan = society.clans.get(clan_id, null)
	if clan == null:
		return null
	for aid in clan.member_ids:
		var a := sim.find_agent(int(aid))
		if a != null and a.alive:
			return a
	return null


func test_society_panel_data_and_labels() -> void:
	var sim := _new_sim(20261226, "abundant")
	var society := sim.society_system()
	var a1 := _first_alive_in_clan(sim, 1)
	var a2 := _first_alive_in_clan(sim, 2)
	assert_true(a1 != null and a2 != null, "两个氏族各有存活成员")
	assert_true(sim.execute_command({"action": "form_partnership", "a": a1.id, "b": a2.id}).get("ok", false), "建立跨氏族伴侣关系")
	assert_true(sim.execute_command({"action": "add_intergroup_relation", "type": "trade", "clan_a": 1, "clan_b": 2, "count": 2}).get("ok", false), "建立贸易关系")
	var panel := SocietyPanel.new()
	_tree().root.add_child(panel)
	panel.size = Vector2(720, 1280)
	panel.open(sim, 1)
	var d: Dictionary = panel.data
	var clan_d: Dictionary = d["clan"]
	assert_eq(str(clan_d["name"]), "赤鹿氏族", "面板显示氏族名称")
	assert_eq(str(clan_d["tribe_name"]), "河谷部落", "面板显示所属部落")
	assert_eq(int(clan_d["population"]), society.clan_population(1, sim.agents), "面板当前人口与模拟一致")
	var inst: Dictionary = d["institution"]
	assert_eq(str(inst["partnership_system"]), "group_marriage", "伴侣制度单独字段（初始群婚制）")
	assert_eq(int(inst["max_active_partnerships"]), 2, "伴侣数量上限单独字段")
	assert_eq(str(inst["descent_rule"]), "bilateral", "继嗣方式单独字段")
	assert_eq(str(inst["residence_rule"]), "ambilocal", "居住方式单独字段")
	assert_eq(str(inst["marriage_rule"]), "bilateral_open", "婚配规则单独字段")
	assert_eq(str(inst["social_parent_rule"]), "adoption_allowed", "社会亲子规则单独字段")
	assert_eq(str(inst["care_rule"]), "communal", "照料规则单独字段")
	assert_eq(str(inst["inheritance_rule"]), "clan", "财产继承规则单独字段")
	var rel: Dictionary = d["relations"]
	var marriage: Array = rel["marriage"]
	assert_eq(marriage.size(), 1, "显示跨氏族婚姻联系")
	assert_eq(int((marriage[0] as Dictionary)["clan_id"]), 2, "婚姻联系对象氏族")
	assert_eq(int((marriage[0] as Dictionary)["count"]), 1, "婚姻联系数量")
	assert_eq(int((rel["other"] as Dictionary)["trade"]), 2, "贸易关系数量")
	assert_eq(int((rel["other"] as Dictionary)["alliance"]), 0, "尚未建立的联盟关系为 0")
	var totem_d: Dictionary = d["totem"]
	assert_eq(str(totem_d["name"]), "鹿", "图腾名称")
	assert_true((totem_d["taboos"] as Array).has("不可猎鹿"), "图腾禁忌")
	assert_true((d["history"] as Array).size() >= 1, "面板包含氏族历史事件")
	var info_text := (panel.get_node("InfoLabel") as Label).text
	assert_true(info_text.contains("赤鹿氏族"), "群体信息显示氏族名")
	assert_true(info_text.contains("河谷部落"), "群体信息显示部落")
	var inst_text := (panel.get_node("InstitutionLabel") as Label).text
	assert_true(inst_text.contains("继嗣方式：双系（双边亲属）"), "单独显示继嗣方式")
	assert_true(inst_text.contains("婚后居住：从双方居（可选）"), "单独显示婚后居住")
	assert_true(inst_text.contains("伴侣制度：群婚（多伴侣共同结伴）"), "显示伴侣制度")
	assert_true(inst_text.contains("财产继承规则：氏族共有"), "显示继承规则")
	assert_true(inst_text.contains("照料规则：群体共同照料"), "显示照料规则")
	var rel_text := (panel.get_node("RelationsLabel") as Label).text
	assert_true(rel_text.contains("青鹭氏族（1 段）"), "群体关系显示婚姻联系")
	assert_true(rel_text.contains("贸易：2 项"), "群体关系显示贸易")
	assert_true(rel_text.contains("政治联盟：尚未建立"), "未建立的关系明确标注")
	var totem_text := (panel.get_node("TotemLabel") as Label).text
	assert_true(totem_text.contains("鹿（animal）"), "图腾与仪式显示图腾")
	assert_true(totem_text.contains("仪式：尚未建立"), "尚未发生的仪式不伪造")
	# 无图腾氏族
	panel.open(sim, 3)
	assert_true((panel.data["totem"] as Dictionary).is_empty(), "无图腾氏族返回空图腾")
	assert_true((panel.get_node("TotemLabel") as Label).text.contains("无图腾"), "面板显示无图腾")
	# 切换氏族与关闭
	var before_id := panel.current_clan_id
	panel.cycle_clan()
	assert_true(panel.current_clan_id != before_id, "切换氏族")
	panel.close()
	assert_false(panel.visible, "关闭面板")
	_free_node(panel)


func test_world_scene_overlay_views_integration() -> void:
	GameManager.new_game("abundant", 20261226)
	var scene: Node = (load("res://scenes/world_scene.tscn") as PackedScene).instantiate()
	_tree().root.add_child(scene)
	await _tree().process_frame
	await _tree().process_frame
	scene.call("_set_paused", true)
	var hud: Control = scene.get_node("%HudRoot")
	var overlay_box: Node = hud.find_child("OverlayButtons", true, false)
	var gen_button: Button = overlay_box.get_node_or_null("GenealogyButton") if overlay_box != null else null
	var soc_button: Button = overlay_box.get_node_or_null("SocietyButton") if overlay_box != null else null
	assert_true(gen_button != null, "HUD 提供谱系按钮")
	assert_true(soc_button != null, "HUD 提供社会按钮")
	scene.call("_on_genealogy_pressed")
	var view: GenealogyView = hud.get_node("GenealogyView")
	assert_true(view.visible, "点击谱系按钮打开谱系图")
	assert_eq((view.graph["nodes"] as Array).size(), GameManager.simulator.agents.size(), "谱系图显示当前世界全部居民")
	scene.call("_on_society_pressed")
	var panel: SocietyPanel = hud.get_node("SocietyPanel")
	assert_false(view.visible, "打开社会面板时关闭谱系图")
	assert_true(panel.visible, "点击社会按钮打开社会面板")
	assert_true((panel.get_node("InstitutionLabel") as Label).text.contains("继嗣方式"), "社会面板显示亲属制度维度")
	# 实时刷新：推进模拟并通知场景
	var before_tick := int(panel._last_layout_tick)
	GameManager.step(12, false)
	scene.call("_after_steps")
	assert_true(int(panel._last_layout_tick) > before_tick, "模拟运行后社会面板按 tick 间隔刷新")
	# 谱系图同样实时刷新
	scene.call("_on_genealogy_pressed")
	var view_before := int(view._last_layout_tick)
	GameManager.step(12, false)
	scene.call("_after_steps")
	assert_true(int(view._last_layout_tick) > view_before, "模拟运行后谱系图按 tick 间隔刷新")
	# 暂停后不刷新（保持稳定）
	var stable_tick := int(view._last_layout_tick)
	scene.call("_after_steps")
	assert_eq(int(view._last_layout_tick), stable_tick, "无新 tick 时谱系图不重建")
	view.close()
	assert_false(view.visible, "谱系图可关闭")
	_free_node(scene)
	GameManager.abandon_game()
