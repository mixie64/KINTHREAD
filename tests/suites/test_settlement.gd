extends TestCase
## 文明结算页面验证：只读档案统计、婚姻形式分类、社会亲子与近亲边界、动态终章文案、两种结算入口。


func before_each() -> void:
	GameManager.abandon_game()


func after_each() -> void:
	GameManager.abandon_game()


func _tree() -> SceneTree:
	return Engine.get_main_loop() as SceneTree


func _new_rng(seed_value: int) -> RngService:
	var rng := RngManager.create_service(seed_value)
	for stream_name in DataManager.get_stream_names():
		rng.get_stream(str(stream_name))
	return rng


func _free_node(node: Node) -> void:
	if node != null and is_instance_valid(node):
		var parent := node.get_parent()
		if parent != null:
			parent.remove_child(node)
		node.free()


func _add_scene(path: String) -> Node:
	var scene: PackedScene = load(path)
	assert_true(scene != null, "场景应能加载：%s" % path)
	if scene == null:
		return null
	var node: Node = scene.instantiate()
	_tree().root.add_child(node)
	return node


func _pick_agents(sim: WorldSimulator, count: int) -> Array:
	var out: Array = []
	for agent_v in sim.agents:
		out.append(agent_v)
		if out.size() >= count:
			break
	return out


func _form_by_id(archive: Dictionary, form_id: String) -> Dictionary:
	for form_v in (archive["marriage"]["forms"] as Array):
		var form: Dictionary = form_v
		if str(form.get("id", "")) == form_id:
			return form
	return {}


func test_archive_statistics_and_read_only() -> void:
	var sim := WorldSimulator.create_new(20261226, "abundant", _new_rng(20261226))
	for i in range(140):
		sim.step()
	var tick_before := sim.tick
	var edges_before := sim.genealogy.edges.size()
	var groups_before := sim.genealogy.marriage_groups.size()
	var agents_before := sim.agents.size()
	var alive_before := sim.alive_count()
	var archive := CivilizationArchive.build(sim, "manual")
	var summary: Dictionary = archive["summary"]
	assert_eq(str(archive["title"]), "一段文明史的回顾", "存活人口大于 0 时为文明史回顾")
	assert_eq(int(summary["alive"]), alive_before, "当前存活人口与模拟一致")
	assert_eq(int(summary["ticks"]), tick_before, "存续 tick 与模拟一致")
	var born_expected := 0
	for a_v in sim.agents:
		if (a_v as Agent).birth_tick >= 0:
			born_expected += 1
	assert_eq(int(summary["total_born"]), born_expected, "历史出生人数按模拟开始后出生的居民统计")
	assert_true(int(summary["peak_population"]) >= alive_before, "历史人口峰值不低于当前人口")
	assert_true(int(summary["generations"]) >= 1, "至少经历 1 代")
	# 婚姻形式统计口径：两两伴侣边 + 群婚集团
	var marriage: Dictionary = archive["marriage"]
	var partner_edge_count := 0
	for edge_v in sim.genealogy.edges:
		if str((edge_v as Dictionary).get("type", "")) == Genealogy.TYPE_PARTNERSHIP:
			partner_edge_count += 1
	assert_eq(int(marriage["pair_edges"]), partner_edge_count, "两两伴侣边数量与 Genealogy 一致")
	assert_eq(int(marriage["total_records"]), partner_edge_count + sim.genealogy.marriage_groups.size(), "婚姻记录总数为伴侣边加群婚集团")
	var form_sum := 0
	for form_v in marriage["forms"]:
		form_sum += int((form_v as Dictionary)["count"])
	assert_eq(form_sum, int(marriage["total_records"]), "各婚姻形式次数之和等于婚姻记录总数")
	assert_eq(marriage["allowed_forms"], sim.allowed_marriage_forms(), "允许的婚姻形式来自模拟设定")
	# 继嗣与世系
	var descent: Dictionary = archive["descent"]
	assert_eq(int(descent["lineage_stats"]["total"]), sim.organization_system().lineages.size(), "世系总数与组织系统一致")
	assert_true(int(descent["lineage_stats"]["max_generations"]) >= 1, "世系延续代数至少为 1")
	# 生育抚养
	var care: Dictionary = archive["care"]
	assert_eq(int(care["births"]), born_expected, "抚养统计中的出生人数口径一致")
	assert_eq(int(care["adoptions"]) + int(care["step_relations"]) <= int(care["social_edges"]), true, "收养与继亲数量不超过社会亲子边总数")
	# 时间轴与快照
	var timeline: Array = archive["timeline"]
	assert_true(not timeline.is_empty(), "历史时间轴包含节点")
	var snap_ok := true
	for node_v in timeline:
		var snap: Dictionary = (node_v as Dictionary).get("snapshot", {})
		if not snap.has("population") or int(snap["population"]) < 0 or int(snap["population"]) > agents_before:
			snap_ok = false
			break
	assert_true(snap_ok, "时间轴节点快照的人口数在合法范围内")
	assert_true(not (archive["networks"] as Array).is_empty(), "生成代表性亲属网络")
	assert_true(not (archive["people"] as Array).is_empty(), "生成代表性人物")
	assert_true(not (archive["finale"]["paragraphs"] as Array).is_empty(), "生成终章文案")
	var finale_text := "\n".join(archive["finale"]["paragraphs"])
	assert_true(finale_text.contains("爱构成了人类社会的基石"), "终章包含主题总结")
	# 只读：不改变世界状态
	assert_eq(sim.tick, tick_before, "结算统计不推进世界")
	assert_eq(sim.genealogy.edges.size(), edges_before, "结算统计不修改 Genealogy 边")
	assert_eq(sim.genealogy.marriage_groups.size(), groups_before, "结算统计不修改群婚集团")
	assert_eq(sim.agents.size(), agents_before, "结算统计不增删居民")
	assert_eq(sim.alive_count(), alive_before, "结算统计不改变存活人口")


func _find_by_sex(sim: WorldSimulator, sex: String, exclude: Array = []) -> Agent:
	for agent_v in sim.agents:
		var a: Agent = agent_v
		if a.sex == sex and not exclude.has(a.id):
			return a
	return null


func test_marriage_form_classification_and_allowed_distinction() -> void:
	var sim := WorldSimulator.create_new(20261227, "abundant", _new_rng(20261227))
	var g := sim.genealogy
	var used: Array = []
	var m := _find_by_sex(sim, "male", used)
	used.append(m.id)
	var f1 := _find_by_sex(sim, "female", used)
	used.append(f1.id)
	var f2 := _find_by_sex(sim, "female", used)
	used.append(f2.id)
	var f3 := _find_by_sex(sim, "female", used)
	used.append(f3.id)
	var m2 := _find_by_sex(sim, "male", used)
	used.append(m2.id)
	var m3 := _find_by_sex(sim, "male", used)
	used.append(m3.id)
	var x := _find_by_sex(sim, "male", used)
	used.append(x.id)
	var y := _find_by_sex(sim, "female", used)
	used.append(y.id)
	# 一夫一妻：双方此前都无伴侣
	g.add_partnership_edge(x.id, y.id, 0)
	# 一夫多妻：男方已有活跃伴侣后再建立关系
	g.add_partnership_edge(m.id, f1.id, 0)
	g.add_partnership_edge(m.id, f2.id, 10)
	# 一妻多夫：女方已有活跃伴侣后再建立关系
	g.add_partnership_edge(f3.id, m2.id, 0)
	g.add_partnership_edge(f3.id, m3.id, 10)
	sim._allowed_marriage_forms = ["monogamy"]
	var archive := CivilizationArchive.build(sim, "manual")
	assert_eq(int(_form_by_id(archive, "monogamy")["count"]), 3, "3 段关系在双方无其他伴侣时建立，归为一夫一妻")
	assert_eq(int(_form_by_id(archive, "polygyny")["count"]), 1, "男方已有伴侣时建立的关系归为一夫多妻")
	assert_eq(int(_form_by_id(archive, "polyandry")["count"]), 1, "女方已有伴侣时建立的关系归为一妻多夫")
	var group_form := _form_by_id(archive, "group_marriage")
	assert_eq(int(group_form["count"]), 0, "未发生的群婚制不虚构次数")
	assert_eq(str(group_form["status"]), "not_allowed", "未开放且未发生的群婚制标记为未开放")
	# 开放但未发生：明确区分
	sim._allowed_marriage_forms = ["monogamy", "group_marriage"]
	var archive2 := CivilizationArchive.build(sim, "manual")
	var group_form2 := _form_by_id(archive2, "group_marriage")
	assert_eq(int(group_form2["count"]), 0, "开放但未发生的群婚制次数仍为 0")
	assert_eq(str(group_form2["status"]), "allowed_unused", "开放但未发生的群婚制标记为已允许未发生")
	var poly_form := _form_by_id(archive2, "polygyny")
	assert_eq(str(poly_form["status"]), "occurred", "实际发生过的婚姻形式标记为实际发生")
	var poly: Dictionary = archive2["marriage"]["polygamy"]
	assert_true(int(poly["multi_people"]) >= 2, "多配偶分布统计到拥有多位同时伴侣的居民")


func test_social_parents_care_and_consanguinity_boundaries() -> void:
	var sim := WorldSimulator.create_new(20261228, "abundant", _new_rng(20261228))
	var g := sim.genealogy
	var picked := _pick_agents(sim, 12)
	var father: Agent = picked[0]
	var mother: Agent = picked[1]
	var child: Agent = picked[2]
	var adopter: Agent = picked[3]
	child.birth_tick = 0
	# 生物父母完整 + 收养 + 照料
	g.add_parent_edge(father.id, child.id, true, 0)
	g.add_parent_edge(mother.id, child.id, true, 0)
	g.add_parent_edge(adopter.id, child.id, false, 0, "adoption")
	g.add_care_edge(adopter.id, child.id, "childcare", 0)
	# 近亲婚配：共享生物父母的兄弟姐妹
	var sib_a: Agent = picked[4]
	var sib_b: Agent = picked[5]
	var gp: Agent = picked[6]
	g.add_parent_edge(gp.id, sib_a.id, true, 0)
	g.add_parent_edge(gp.id, sib_b.id, true, 0)
	g.add_partnership_edge(sib_a.id, sib_b.id, 0)
	# 只有社会亲缘的两人：不应被算作血亲婚配
	var soc_a: Agent = picked[7]
	var soc_b: Agent = picked[8]
	var soc_parent: Agent = picked[9]
	g.add_parent_edge(soc_parent.id, soc_a.id, false, 0, "adoption")
	g.add_parent_edge(soc_parent.id, soc_b.id, false, 0, "adoption")
	g.add_partnership_edge(soc_a.id, soc_b.id, 0)
	var archive := CivilizationArchive.build(sim, "manual")
	var care: Dictionary = archive["care"]
	assert_true(int(care["adoptions"]) >= 1, "统计到收养关系")
	assert_true(int(care["social_parents_count"]) >= 1, "统计到社会父母")
	assert_true(int(care["caregivers_count"]) >= 1, "统计到照料者")
	assert_true(int(care["care_edges"]) >= 1, "统计到照料关系")
	assert_true(int(care["bio_complete"]) >= 1, "统计到生物父母完整的出生记录")
	assert_true(not (care["representative"] as Dictionary).is_empty(), "选出同时拥有生物与社会父母的代表个体")
	assert_eq(int((care["representative"] as Dictionary).get("ego_id", -1)), child.id, "代表个体为同时有生物与社会父母的孩子")
	var boundaries: Dictionary = archive["boundaries"]
	assert_eq(int(boundaries["near_kin"]), 1, "仅共享生物祖先的兄弟姐妹婚配计为近亲，社会亲缘不计入")
	assert_eq((boundaries["by_distance"] as Array).size(), 1, "按血缘距离分类统计")
	assert_eq(int((boundaries["by_distance"] as Array)[0]["distance"]), 2, "兄弟姐妹的血缘距离为 2")
	assert_eq(int(boundaries["unrelated"]), 1, "另一段无血缘关系婚姻计入无血缘")


func test_finale_dynamic_text_for_manual_and_extinct() -> void:
	var sim := WorldSimulator.create_new(20261229, "abundant", _new_rng(20261229))
	var g := sim.genealogy
	var picked := _pick_agents(sim, 5)
	var parent: Agent = picked[0]
	var child: Agent = picked[1]
	child.birth_tick = 0
	g.add_parent_edge(parent.id, child.id, false, 0, "adoption")
	var manual := CivilizationArchive.build(sim, "manual")
	var manual_text := "\n".join(manual["finale"]["paragraphs"])
	assert_true(manual_text.contains("收养"), "存在收养关系时终章提及收养")
	assert_true(manual_text.contains("并未终结"), "仍有存活人口时终章强调文明仍在延续")
	assert_true(not manual_text.contains("最后一位居民是"), "未归零时不写入最后一位居民")
	# 人口归零
	for a_v in sim.agents:
		var a: Agent = a_v
		a.alive = false
		if a.death_tick < 0:
			a.death_tick = sim.tick
	sim.call("_rebuild_population_index")
	var extinct := CivilizationArchive.build(sim, "extinct")
	assert_eq(str(extinct["title"]), "一个文明的终章", "人口归零时标题为文明终章")
	assert_true(bool(extinct.get("extinct", false)), "档案标记为人口归零")
	assert_true(not (extinct["summary"]["last_survivor"] as Dictionary).is_empty(), "记录最后一位存活者")
	var extinct_text := "\n".join(extinct["finale"]["paragraphs"])
	assert_true(extinct_text.contains("最后一位居民是"), "人口归零终章写入最后一位居民")
	assert_true((extinct["finale"]["facts"] as Array).has("人口归零"), "终章事实标签包含人口归零")


func test_world_scene_manual_and_extinct_settlement_entries() -> void:
	GameManager.new_game("abundant", 20261230)
	var sim: WorldSimulator = GameManager.simulator
	for i in range(20):
		sim.step()
	var scene := _add_scene("res://scenes/world_scene.tscn")
	scene.call("_set_paused", true)
	await _tree().process_frame
	# 手动结算入口：暂停菜单 -> 结束观察
	var pause_menu: Control = scene.get_node("%PauseMenu")
	pause_menu.call("open")
	await _tree().process_frame
	(pause_menu.get_node("%SettlementButton") as Button).pressed.emit()
	await _tree().process_frame
	await _tree().process_frame
	var screen: SettlementScreen = scene.get_node("HUD/HudRoot/SettlementScreen")
	assert_true(screen.visible, "主动结算打开结算页面")
	assert_true(bool(scene.get("_settlement_open")), "世界场景标记结算页面已打开")
	assert_eq(str(screen.get("archive")["title"]), "一段文明史的回顾", "主动结算显示文明史回顾")
	assert_true((screen.get("_continue_button") as Button).visible, "主动结算可继续观察")
	# 点击亲属网络卡片进入 Ego 视角
	var ego_id := int(((screen.get("archive")["networks"] as Array)[0] as Dictionary)["ego_id"])
	screen.call("_on_ego_requested", ego_id)
	await _tree().process_frame
	assert_true(screen.get("_ego_view") != null and (screen.get("_ego_view") as Control).visible, "结算页可打开 Ego 视角")
	assert_true((screen.get("_ego_view") as GenealogyView).get("_ego_mode"), "进入 Ego 中心观察模式")
	# 继续观察：关闭结算并恢复
	screen.call("_on_ego_requested", ego_id)
	(screen.get("_ego_view") as Control).hide()
	screen.emit_signal("continue_requested")
	await _tree().process_frame
	assert_false(screen.visible, "继续观察关闭结算页面")
	assert_false(bool(scene.get("_settlement_open")), "结算页面已关闭")
	# 人口归零自动入口
	for a_v in sim.agents:
		var a: Agent = a_v
		a.alive = false
		if a.death_tick < 0:
			a.death_tick = sim.tick
	sim.call("_rebuild_population_index")
	scene.call("_after_steps")
	await _tree().process_frame
	await _tree().process_frame
	assert_true(screen.visible, "人口归零后自动打开结算页面")
	assert_eq(str(screen.get("archive")["title"]), "一个文明的终章", "人口归零结算显示文明终章")
	assert_false((screen.get("_continue_button") as Button).visible, "人口归零后不显示继续观察")
	assert_eq(sim.tick, 20, "打开结算页面不推进世界")
	_free_node(scene)
