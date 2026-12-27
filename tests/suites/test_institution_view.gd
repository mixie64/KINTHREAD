extends TestCase
## B6 精简测试：制度面板读取现有字段、统计与实际数据一致、制度修改命令与历史记录、可视化不修改底层数据。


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
	var clan: Clan = sim.society_system().clans.get(clan_id, null)
	if clan == null:
		return out
	for mid in clan.member_ids:
		var a := sim.find_agent(int(mid))
		if a != null and a.alive:
			out.append(a)
			if out.size() >= count:
				break
	return out


func _find_row(rows: Array, key: String) -> Dictionary:
	for rv in rows:
		var r: Dictionary = rv
		if str(r.get("key", "")) == key:
			return r
	return {}


func _make_view(sim: WorldSimulator) -> InstitutionView:
	var view := InstitutionView.new()
	_tree().root.add_child(view)
	view.size = Vector2(720, 1280)
	view.open(sim, "clan", 1)
	return view


func test_panel_reads_existing_clan_and_tribe_institution_fields() -> void:
	var sim := _new_sim()
	var society := sim.society_system()
	var clan: Clan = society.clans[1]
	var inst: KinshipInstitution = society.institution_for_clan(1)
	var view := _make_view(sim)
	var st: Dictionary = view.stats
	assert_eq(str(st.get("org_type", "")), "clan", "面板对象为氏族")
	assert_eq(str(st.get("name", "")), clan.name, "读取氏族名称")
	var eff: Dictionary = st["effective"]
	assert_eq(str(eff.get("institution_name", "")), inst.name, "读取氏族当前制度名称")
	assert_eq(str(eff.get("partnership_system", "")), inst.partnership_system, "读取伴侣制度")
	assert_eq(int(eff.get("max_active_partnerships", 0)), inst.max_active_partnerships, "读取活跃伴侣上限")
	assert_eq(str(eff.get("descent_rule", "")), clan.descent_rule, "读取氏族继嗣规则")
	assert_eq(str(eff.get("marriage_rule", "")), inst.marriage_rule, "读取婚姻规则")
	assert_eq(str(eff.get("residence_rule", "")), inst.residence_rule, "读取居住规则配置")
	assert_eq(str(eff.get("social_parent_rule", "")), inst.social_parent_rule, "读取社会亲子规则")
	assert_eq(str(eff.get("care_rule", "")), inst.care_rule, "读取照料规则")
	assert_eq(str(eff.get("inheritance_rule", "")), inst.inheritance_rule, "读取继承规则")
	assert_eq(str((st["membership"] as Dictionary).get("rule", "")), clan.membership_rule, "读取成员资格字段")
	assert_eq(int((st["membership"] as Dictionary).get("alive_members", -1)), society.clan_population(1, sim.agents), "成员统计与模拟一致")
	var impl: Dictionary = st["implementation"]
	assert_eq(str(impl.get("marriage_rule", "")), "implemented", "婚姻规则已参与模拟")
	assert_eq(str(impl.get("descent_rule", "")), "implemented", "继嗣规则已参与模拟")
	assert_eq(str(impl.get("residence_rule", "")), "implemented", "居住规则已参与模拟")
	assert_eq(str(impl.get("inheritance_rule", "")), "display_only", "继承规则仅配置展示")
	assert_true(view._content.get_child_count() >= 6, "总览渲染五类制度与干预入口")
	# 部落对象
	view.select_org("tribe", 1)
	var tst: Dictionary = view.stats
	assert_eq(str(tst.get("org_type", "")), "tribe", "切换到部落对象")
	assert_eq(str(tst.get("name", "")), "河谷部落", "读取部落名称")
	assert_true((tst.get("clan_rows", []) as Array).size() >= 2, "部落列出成员氏族制度")
	assert_false((tst.get("institution_distribution", {}) as Dictionary).is_empty(), "部落显示成员氏族制度分布")
	# 制度比较：让氏族 2 采用不同制度
	assert_true(sim.execute_command({"action": "set_clan_institution", "clan_id": 2, "institution_id": "clan_exogamy_polygamy"}).get("ok", false), "氏族 2 切换为外婚多偶制")
	view.select_org("clan", 1)
	view.compare_a = 1
	view.compare_b = 2
	view.set_view_mode("compare")
	var rows: Array = (view.compare_data as Dictionary).get("rows", [])
	assert_true(rows.size() >= 7, "制度比较生成对照行")
	var inst_row := _find_row(rows, "institution")
	assert_true(not inst_row.is_empty() and str(inst_row["a"]) != str(inst_row["b"]), "比较显示制度名称差异")
	var descent_row := _find_row(rows, "descent_rule")
	assert_true(not descent_row.is_empty() and str(descent_row["a"]) != str(descent_row["b"]), "比较显示继嗣制度差异")
	var marriage_row := _find_row(rows, "marriage_rule")
	assert_true(not marriage_row.is_empty() and str(marriage_row["a"]) != str(marriage_row["b"]), "比较显示婚姻制度差异")
	assert_true(not _find_row(rows, "care_rule").is_empty(), "比较包含照料结构")
	assert_true(not _find_row(rows, "membership_rule").is_empty(), "比较包含成员资格")
	_free_node(view)


func test_institution_statistics_match_actual_marriage_descent_care_data() -> void:
	var sim := _new_sim()
	var society := sim.society_system()
	var g := sim.genealogy
	assert_true(sim.execute_command({"action": "set_clan_institution", "clan_id": 1, "institution_id": "clan_exogamy_polygamy"}).get("ok", false), "氏族 1 切换为外婚多偶制")
	var c1 := _alive_in_clan(sim, 1, 4)
	var c2 := _alive_in_clan(sim, 2, 2)
	var c3 := _alive_in_clan(sim, 3, 2)
	assert_true(c1.size() >= 3 and c2.size() >= 1 and c3.size() >= 1, "初始氏族有足够存活成员")
	if c1.size() < 3 or c2.size() < 1 or c3.size() < 1:
		return
	var a1: Agent = c1[0]
	var a2: Agent = c1[1]
	var a3: Agent = c1[2]
	var b1: Agent = c2[0]
	var c_agent: Agent = c3[0]
	# 同氏族婚姻（违反外婚规则）、跨氏族、跨部落
	var e_same := g.add_partnership_edge(a1.id, a2.id, 1)
	var e_cross := g.add_partnership_edge(a1.id, b1.id, 2)
	var e_tribe := g.add_partnership_edge(a2.id, c_agent.id, 3)
	assert_true(e_same > 0 and e_cross > 0 and e_tribe > 0, "建立测试婚姻边")
	# 居住实际数据
	a1.house_id = 1
	b1.house_id = 1
	a1.settlement_id = 1
	b1.settlement_id = 1
	# 照料、收养、继亲
	assert_true(g.add_care_edge(b1.id, a3.id, Genealogy.CARE_CHILDCARE, 0) > 0, "跨氏族照料边")
	assert_true(g.add_care_edge(a1.id, a3.id, Genealogy.CARE_CHILDCARE, 0) > 0, "同氏族照料边")
	assert_true(g.add_parent_edge(b1.id, a3.id, false, 0, "adoption") > 0, "收养社会亲子边")
	assert_true(g.add_parent_edge(a2.id, a3.id, false, 0, "step") > 0, "继亲社会亲子边")
	var st := VisualizationData.build_institution_stats(sim, "clan", 1)
	var m: Dictionary = st["marriage"]
	assert_eq(int(m["total"]), 3, "历史婚姻数量正确")
	assert_eq(int(m["active"]), 3, "当前有效婚姻数量正确")
	assert_eq(int(m["same_clan"]), 1, "同氏族婚姻统计正确")
	assert_eq(int(m["cross_clan"]), 2, "跨氏族婚姻统计正确")
	assert_eq(int(m["cross_tribe"]), 1, "跨部落婚姻统计正确")
	assert_eq(int(m["violations"]), 1, "外婚规则下同氏族婚姻计为违规")
	assert_almost_eq(float(m["same_clan_ratio"]), 1.0 / 3.0, 0.001, "同氏族婚姻比例正确")
	assert_almost_eq(float(m["cross_clan_ratio"]), 2.0 / 3.0, 0.001, "跨氏族婚姻比例正确")
	assert_true(int(m["current_fallback_count"]) >= 3, "无历史归属记录时标记当前归属口径")
	var d: Dictionary = st["descent"]
	assert_eq(str(d["clan_descent_rule"]), "patrilineal", "继嗣制度读取父系规则")
	var rows: Array = d["lineage_rows"]
	var sum_clan := 0
	for rv in rows:
		sum_clan += int((rv as Dictionary)["clan_alive"])
	assert_eq(sum_clan, int((st["membership"] as Dictionary)["alive_members"]), "世系分布合计与存活成员一致")
	assert_true((d["lineage_status"] as Dictionary).has("active"), "统计世系延续状态")
	assert_true((d["recent_generations"] as Array).size() >= 1, "统计近几代世系延续")
	assert_true((d["descent_distribution"] as Dictionary).has("patrilineal"), "全社继嗣规则分布包含父系")
	var r: Dictionary = st["residence"]
	assert_eq(int(r["active_couples"]), 3, "实际居住统计当前有效婚姻对数")
	assert_eq(int(r["same_house"]), 1, "统计同住一屋的对数")
	assert_eq(int(r["no_house"]), 2, "统计无住所的对数")
	assert_eq(int(r["cross_clan_couples"]), 2, "统计跨氏族婚姻对数")
	assert_eq(int(r["cross_clan_same_house"]), 1, "统计跨氏族同住一屋对数")
	var c: Dictionary = st["care"]
	assert_eq(int(c["children_with_caregivers"]), 1, "统计有照料关系的儿童数量")
	assert_almost_eq(float(c["avg_caregivers"]), 2.0, 0.001, "平均照料者数量正确")
	assert_eq(int(c["multiple_caregivers_children"]), 1, "统计多人共同照料")
	assert_eq(int(c["non_bio_caregivers"]), 2, "统计非生物父母照料人次")
	assert_eq(int(c["adopted_children"]), 1, "统计收养儿童数量")
	assert_eq(int(c["step_children"]), 1, "统计继亲儿童数量")
	assert_eq(int(c["cross_clan_care_links"]), 1, "统计跨氏族照料关系")
	var mem: Dictionary = st["membership"]
	assert_eq(int(mem["alive_members"]), 6, "成员资格存活成员数正确")
	assert_true(int(mem["total_members"]) >= 6, "成员资格登记成员数正确")
	assert_true((mem["lineage_sources"] as Array).size() >= 1, "成员资格显示世系来源")


func test_institution_change_command_history_and_split_inheritance() -> void:
	var sim := _new_sim()
	var society := sim.society_system()
	var clan: Clan = society.clans[1]
	var view := _make_view(sim)
	# 修改继嗣规则：确认前不执行
	view.request_rule_change("descent_rule")
	assert_false(view.pending_change.is_empty(), "请求修改继嗣规则后进入待确认状态")
	assert_true(view._confirm_panel.visible, "显示确认面板")
	assert_true(str(view.pending_change.get("old_text", "")).contains("双系"), "确认信息显示原有规则")
	assert_true(str(view.pending_change.get("new_text", "")).contains("父系"), "确认信息显示新规则")
	assert_true(str(view.pending_change.get("scope", "")) != "", "确认信息显示影响范围")
	assert_true(view._confirm_label.text.contains("可能影响"), "确认面板显示影响范围说明")
	assert_eq(clan.descent_rule, "bilateral", "确认前不修改氏族规则")
	var r1 := view.confirm_pending_change()
	assert_true(r1.get("ok", false), "确认后继嗣规则修改成功")
	assert_eq(clan.descent_rule, "patrilineal", "继嗣规则已更新为父系")
	assert_true(view.pending_change.is_empty(), "确认后清空待确认状态")
	var evs: Array = sim.history.events_of_type("org_rule_changed")
	assert_eq(evs.size(), 1, "写入规则修改历史事件")
	assert_eq(str((evs[0] as Dictionary)["data"]["old_value"]), "bilateral", "历史事件记录旧值")
	assert_eq(str((evs[0] as Dictionary)["data"]["value"]), "patrilineal", "历史事件记录新值")
	assert_eq(str((evs[0] as Dictionary)["source"]), WorldHistory.SOURCE_PLAYER, "历史事件标记为玩家干预")
	# 更换氏族制度
	var old_inst_id := clan.institution_id
	view.request_institution_change()
	assert_false(view.pending_change.is_empty(), "请求更换氏族制度进入待确认状态")
	var target_inst := str(view.pending_change["cmd"]["institution_id"])
	assert_ne(target_inst, old_inst_id, "待更换制度不同于当前制度")
	var r2 := view.confirm_pending_change()
	assert_true(r2.get("ok", false), "确认后更换氏族制度成功")
	assert_eq(clan.institution_id, target_inst, "氏族制度已更新")
	assert_eq(clan.descent_rule, (society.institutions[target_inst] as KinshipInstitution).descent_rule, "继嗣标注随制度更新")
	var inst_evs: Array = sim.history.events_of_type("clan_institution_changed")
	assert_eq(inst_evs.size(), 1, "写入制度更换历史事件")
	var idata: Dictionary = (inst_evs[0] as Dictionary)["data"]
	assert_eq(str(idata.get("old_institution_id", "")), old_inst_id, "制度事件记录旧制度")
	assert_true(idata.has("old_rules") and idata.has("new_rules"), "制度事件保存旧/新规则快照")
	# 历史面板按维度列出变化
	view.set_view_mode("history")
	var entries: Array = view.history_entries
	assert_true(entries.size() >= 2, "历史列表包含规则修改与制度更换")
	var found_descent := false
	var found_inst := false
	for ev_v in entries:
		var e: Dictionary = ev_v
		if str(e.get("event_type", "")) == "org_rule_changed" and str(e.get("dimension", "")) == "descent_rule":
			found_descent = true
			assert_eq(str(e.get("old_value", "")), "bilateral", "历史条目记录继嗣旧规则")
			assert_eq(str(e.get("new_value", "")), "patrilineal", "历史条目记录继嗣新规则")
			assert_true(bool(e.get("player", false)), "历史条目标记玩家干预")
		if str(e.get("event_type", "")) == "clan_institution_changed" and str(e.get("dimension", "")) == "descent_rule":
			found_inst = true
			assert_eq(str(e.get("new_value", "")), (society.institutions[target_inst] as KinshipInstitution).descent_rule, "制度更换历史条目记录新继嗣值")
	assert_true(found_descent, "历史列表包含继嗣规则修改条目")
	assert_true(found_inst, "历史列表包含制度更换带来的继嗣变化条目")
	# 取消修改不执行
	var before_override := clan.marriage_rule_override
	view.request_rule_change("marriage_rule")
	assert_false(view.pending_change.is_empty(), "请求修改婚姻规则进入待确认")
	view.cancel_pending_change()
	assert_true(view.pending_change.is_empty(), "取消后清空待确认")
	assert_false(view._confirm_panel.visible, "取消后隐藏确认面板")
	assert_eq(clan.marriage_rule_override, before_override, "取消不修改婚姻规则")
	# 组织分裂继承制度并写入历史
	var org: OrganizationSystem = sim.organization_system()
	var member_id := int(clan.member_ids[0])
	var new_clan := org.split_clan(clan.id, [member_id], "Migration", sim.tick)
	assert_true(new_clan != null, "氏族分裂成功")
	if new_clan != null:
		assert_eq(new_clan.institution_id, clan.institution_id, "分裂出的新氏族继承原制度")
		assert_eq(new_clan.descent_rule, clan.descent_rule, "分裂出的新氏族继承继嗣规则")
		var split_entries := VisualizationData.build_institution_history(sim, "clan", new_clan.id)
		var found_split := false
		for sv in split_entries:
			var se: Dictionary = sv
			if str(se.get("kind", "")) == "split":
				found_split = true
				assert_true(str(se.get("new_text", "")).contains("继承制度"), "分裂历史记录制度继承")
		assert_true(found_split, "新氏族历史包含分裂继承条目")
	_free_node(view)


func test_institution_view_does_not_mutate_underlying_data() -> void:
	var sim := _new_sim(4242, "abundant", "fast")
	for i in range(20):
		sim.step()
	var gen_before: Dictionary = sim.genealogy.to_dict()
	var org_before: Dictionary = sim.organization_system().to_dict()
	var soc_before: Dictionary = sim.society_system().to_dict()
	var hist_before: Dictionary = sim.history.to_dict()
	var view := InstitutionView.new()
	_tree().root.add_child(view)
	view.size = Vector2(720, 1280)
	view.open(sim, "clan", 1)
	view.cycle_org()
	view.cycle_view_mode()
	view.cycle_compare(0)
	view.cycle_view_mode()
	view.cycle_view_mode()
	view.cycle_org_type()
	view.cycle_view_mode()
	view.cycle_compare(0)
	view.select_org("clan", 1)
	view.request_rule_change("descent_rule")
	view.cancel_pending_change()
	view.request_institution_change()
	view.cancel_pending_change()
	view.set_view_mode("history")
	view.refresh(true)
	assert_true(sim.genealogy.to_dict() == gen_before, "制度面板不修改 Genealogy 数据")
	assert_true(sim.organization_system().to_dict() == org_before, "制度面板不修改组织数据")
	assert_true(sim.society_system().to_dict() == soc_before, "制度面板不修改氏族与部落数据")
	assert_true(sim.history.to_dict() == hist_before, "制度面板不修改世界历史")
	_free_node(view)
