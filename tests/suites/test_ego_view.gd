extends TestCase
## Ego 中心观察模式与亲属称谓解析的最小验证：称谓计算、父母/社会父母区分、右键进入 Ego、面板联动、不改数据。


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


func _find_by_sex(sim: WorldSimulator, sex: String, exclude: Array = []) -> Agent:
	for agent_v in sim.agents:
		var a: Agent = agent_v
		if a.alive and a.sex == sex and not exclude.has(a.id):
			return a
	return null


func _build_family_sim() -> Dictionary:
	var sim := WorldSimulator.create_new(20261227, "abundant", _new_rng(20261227))
	var g := sim.genealogy
	var father := _find_by_sex(sim, "male")
	var mother := _find_by_sex(sim, "female", [father.id])
	var ego := _find_by_sex(sim, "female", [father.id, mother.id])
	var sib := _find_by_sex(sim, "male", [father.id, mother.id, ego.id])
	var half := _find_by_sex(sim, "female", [father.id, mother.id, ego.id, sib.id])
	var other_mother := _find_by_sex(sim, "female", [father.id, mother.id, ego.id, sib.id, half.id])
	var step_parent := _find_by_sex(sim, "male", [father.id, mother.id, ego.id, sib.id, half.id, other_mother.id])
	var grandpa := _find_by_sex(sim, "male", [father.id, mother.id, ego.id, sib.id, half.id, other_mother.id, step_parent.id])
	var grandma := _find_by_sex(sim, "female", [father.id, mother.id, ego.id, sib.id, half.id, other_mother.id, step_parent.id, grandpa.id])
	var uncle := _find_by_sex(sim, "male", [father.id, mother.id, ego.id, sib.id, half.id, other_mother.id, step_parent.id, grandpa.id, grandma.id])
	var cousin := _find_by_sex(sim, "female", [father.id, mother.id, ego.id, sib.id, half.id, other_mother.id, step_parent.id, grandpa.id, grandma.id, uncle.id])
	g.add_parent_edge(grandpa.id, father.id, true, 0)
	g.add_parent_edge(grandma.id, father.id, true, 0)
	g.add_parent_edge(grandpa.id, uncle.id, true, 0)
	g.add_parent_edge(grandma.id, uncle.id, true, 0)
	g.add_parent_edge(father.id, ego.id, true, 0)
	g.add_parent_edge(mother.id, ego.id, true, 0)
	g.add_parent_edge(father.id, sib.id, true, 0)
	g.add_parent_edge(mother.id, sib.id, true, 0)
	g.add_parent_edge(father.id, half.id, true, 0)
	g.add_parent_edge(other_mother.id, half.id, true, 0)
	g.add_parent_edge(step_parent.id, ego.id, false, 0, "step")
	g.add_parent_edge(uncle.id, cousin.id, true, 0)
	return {
		"sim": sim, "father": father.id, "mother": mother.id, "ego": ego.id,
		"sib": sib.id, "half": half.id, "step": step_parent.id, "uncle": uncle.id,
		"cousin": cousin.id, "grandpa": grandpa.id,
	}


func _terms_for(sim: WorldSimulator, ego_id: int, target_id: int) -> Array:
	var out: Array = []
	for it_v in KinshipTermResolver.resolve(sim, ego_id, target_id):
		out.append(str((it_v as Dictionary)["term"]))
	return out


func test_kinship_term_resolver_core_terms() -> void:
	var d := _build_family_sim()
	var sim: WorldSimulator = d["sim"]
	var ego := int(d["ego"])
	assert_true(_terms_for(sim, ego, int(d["father"])).has("父亲"), "生物父亲称谓")
	assert_true(_terms_for(sim, ego, int(d["mother"])).has("母亲"), "生物母亲称谓")
	var sib_terms := _terms_for(sim, ego, int(d["sib"]))
	assert_true(sib_terms.has("哥哥") or sib_terms.has("弟弟"), "男性同辈按年龄区分哥哥/弟弟")
	var half_terms := _terms_for(sim, ego, int(d["half"]))
	assert_true(half_terms.has("同父异母姐姐") or half_terms.has("同父异母妹妹") or half_terms.has("同父异母哥哥") or half_terms.has("同父异母弟弟"), "同父异母兄弟姐妹称谓")
	var step_terms := _terms_for(sim, ego, int(d["step"]))
	assert_true(step_terms.has("继父"), "继父归入社会亲属且不混入生物父亲")
	var uncle_terms := _terms_for(sim, ego, int(d["uncle"]))
	assert_true(uncle_terms.has("伯父") or uncle_terms.has("叔叔"), "父系伯父/叔叔称谓")
	var cousin_terms := _terms_for(sim, ego, int(d["cousin"]))
	assert_true(cousin_terms.has("堂哥") or cousin_terms.has("堂弟") or cousin_terms.has("堂姐") or cousin_terms.has("堂妹"), "父系堂亲称谓")
	var gp_terms := _terms_for(sim, ego, int(d["grandpa"]))
	assert_true(gp_terms.has("祖父"), "父系祖父称谓")
	# 社会亲子关系不能混入生物血亲类别
	var social_only := false
	for it_v in KinshipTermResolver.resolve(sim, ego, int(d["step"])):
		var it: Dictionary = it_v
		if str(it["term"]) == "继父":
			social_only = str(it["category"]) == KinshipTermResolver.CAT_SOCIAL and str(it["nature"]) == "social"
	assert_true(social_only, "继父类别为社会亲属关系且 nature=social")


func test_ego_mode_right_click_panel_and_no_mutation() -> void:
	var d := _build_family_sim()
	var sim: WorldSimulator = d["sim"]
	var ego := int(d["ego"])
	var edge_count := sim.genealogy.edges.size()
	var group_count := sim.genealogy.marriage_groups.size()
	var view := GenealogyView.new()
	_tree().root.add_child(view)
	view.size = Vector2(1280, 720)
	view.open(sim)
	var net := KinshipTermResolver.build_ego_view(sim, ego, 2, 2)
	assert_true((net["included_ids"] as Dictionary).has(ego), "Ego 网络包含 Ego 自身")
	assert_true((net["included_ids"] as Dictionary).has(int(d["father"])) and (net["included_ids"] as Dictionary).has(int(d["mother"])), "Ego 网络包含生物父母")
	assert_true((net["included_ids"] as Dictionary).has(int(d["sib"])) and (net["included_ids"] as Dictionary).has(int(d["uncle"])), "Ego 网络包含兄弟姐妹与旁系亲属")
	# 模拟右键点击 Ego 节点进入视角
	var ego_node: Dictionary = view.graph["by_id"][ego]
	var screen_pos := view.world_to_screen(Vector2(float(ego_node["x"]), float(ego_node["y"])))
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_RIGHT
	ev.pressed = true
	ev.position = screen_pos
	view._gui_input(ev)
	assert_true(view._ego_mode, "右键节点进入 Ego 视角")
	assert_eq(view._ego_id, ego, "Ego 为右键点击的居民")
	assert_true(bool((view.graph["by_id"][ego] as Dictionary).get("ego", false)), "Ego 节点带明确 Ego 标记")
	assert_eq(float((view.graph["by_id"][ego] as Dictionary)["x"]), 0.0, "Ego 节点位于布局原点 X")
	assert_eq(float((view.graph["by_id"][ego] as Dictionary)["y"]), 0.0, "Ego 节点位于布局原点 Y")
	assert_eq(int((view.graph["by_id"][ego] as Dictionary)["gen"]), 0, "Ego 所在代际编号为 0")
	assert_true(view.graph["generations"].has(0) and view.graph["generations"].has(-1), "Ego 代际统计按相对 Ego 重新编号")
	var father_node: Dictionary = view.graph["by_id"][int(d["father"])]
	assert_eq(int(father_node["gen"]), -1, "Ego 的父母位于上一代")
	assert_eq(float(father_node["y"]), -GenealogyView.ROW_GAP, "上一代节点的行坐标与代际参考线一致")
	assert_true(view.gen_label(-1).contains("上一代") and view.gen_label(0).contains("同代"), "Ego 模式代际标签使用相对称谓")
	var panel: PanelContainer = view.get_node("EgoPanel")
	assert_true(panel.visible, "Ego 视角显示亲属关系面板")
	assert_true((view.get_node("EgoPanel").find_child("EgoList", true, false) as VBoxContainer).get_child_count() > 0, "亲属关系面板包含亲属条目")
	assert_true(view.select_ego_relative(int(d["father"])), "点击亲属条目可联动高亮父亲")
	assert_true(view._ego_highlight_path.has(ego) and view._ego_highlight_path.has(int(d["father"])), "高亮 Ego 与父亲的关系路径")
	# 切换 Ego 后重新计算，且不修改任何亲属数据
	assert_true(view.enter_ego_mode(int(d["father"])), "可切换 Ego 为其他亲属")
	assert_eq(view._ego_id, int(d["father"]), "Ego 已切换")
	assert_eq(sim.genealogy.edges.size(), edge_count, "Ego 视角不修改 Genealogy 边")
	assert_eq(sim.genealogy.marriage_groups.size(), group_count, "Ego 视角不修改群婚集团")
	view.exit_ego_mode()
	assert_false(view._ego_mode, "可返回普通谱系图")
	assert_false(panel.visible, "返回后隐藏 Ego 面板")
	_free_node(view)
