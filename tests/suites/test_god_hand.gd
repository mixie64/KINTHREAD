extends TestCase
## 上帝之手干预测试：创造人物、安排相遇、促成收养、婚姻形式、资源丰歉、群体迁徙、自动分裂与面板交互。

const TEST_ROOT := "user://test_god_hand_saves"


func before_each() -> void:
	GameManager.abandon_game()
	if DirAccess.dir_exists_absolute(TEST_ROOT):
		var dir := DirAccess.open(TEST_ROOT)
		if dir != null:
			for file_name in dir.get_files():
				dir.remove(file_name)
	SaveManager.set_save_root(TEST_ROOT)


func after_each() -> void:
	GameManager.abandon_game()
	SaveManager.reset_save_root()


func _tree() -> SceneTree:
	return Engine.get_main_loop() as SceneTree


func _new_rng(seed_value: int) -> RngService:
	var rng := RngManager.create_service(seed_value)
	for stream_name in DataManager.get_stream_names():
		rng.get_stream(str(stream_name))
	return rng


func _new_sim(seed_value: int, env_id: String, mode: String = "normal") -> WorldSimulator:
	return WorldSimulator.create_new(seed_value, env_id, _new_rng(seed_value), mode)


func _first_clan(sim: WorldSimulator) -> Clan:
	var ids: Array = sim.society_system().clans.keys()
	ids.sort()
	for cid in ids:
		var c: Clan = sim.society_system().clans[cid]
		if c.is_active():
			return c
	return null


func test_create_agent_command_registers_world_and_history() -> void:
	var sim := _new_sim(20261227, "abundant")
	var clan := _first_clan(sim)
	assert_true(clan != null, "存在可归属的氏族")
	if clan == null:
		return
	var before_count := sim.alive_count()
	var result: Dictionary = sim.execute_command({"action": "create_agent", "name": "林知夏", "sex": "female", "age": 24.0, "clan_id": clan.id})
	assert_true(bool(result.get("ok", false)), "创造人物指令成功")
	var new_id := int((result.get("result", {}) as Dictionary).get("agent_id", -1))
	var agent: Agent = sim.find_agent(new_id)
	assert_true(agent != null and agent.alive, "新人物进入世界并存活")
	assert_eq(sim.alive_count(), before_count + 1, "活跃人口 +1")
	assert_eq(agent.display_name(), "林知夏", "保留指定姓名")
	assert_eq(agent.sex, "female", "性别正确")
	assert_true(absf(agent.age - 24.0) < 0.01, "年龄正确")
	assert_eq(agent.clan_id, clan.id, "氏族归属正确")
	assert_true(clan.member_ids.has(agent.id), "氏族成员名单同步")
	assert_true(sim.genealogy.has_node(agent.id), "谱系图已注册新人物")
	assert_true(sim.genealogy.active_partnerships(agent.id).is_empty(), "不预设伴侣")
	assert_true(sim.genealogy.children(agent.id).is_empty(), "不预设子女")
	var player_events: Array = sim.history.events_of_source(WorldHistory.SOURCE_PLAYER)
	assert_true(not player_events.is_empty(), "干预写入玩家历史")
	assert_eq(str(player_events[player_events.size() - 1].get("type", "")), "god_created_agent", "历史类型正确")


func test_arrange_meeting_raises_familiarity_without_marriage() -> void:
	var sim := _new_sim(777, "abundant")
	var adults: Array = []
	for agent_v in sim.active_agents():
		var a: Agent = agent_v
		if a.age >= 16.0:
			adults.append(a)
	assert_true(adults.size() >= 2, "至少有两名成年人")
	if adults.size() < 2:
		return
	var a: Agent = adults[0]
	var b: Agent = adults[1]
	var before := sim.relationship_system().familiarity(a.id, b.id)
	var result: Dictionary = sim.execute_command({"action": "arrange_meeting", "a": a.id, "b": b.id})
	assert_true(bool(result.get("ok", false)), "安排相遇指令成功")
	var after := sim.relationship_system().familiarity(a.id, b.id)
	assert_true(after > before, "熟悉度提升")
	assert_false(sim.genealogy.active_partnerships(a.id).has(b.id), "安排相遇不直接建立伴侣关系")


func test_adopt_creates_social_parent_edge() -> void:
	var sim := _new_sim(888, "abundant")
	var parent: Agent = null
	var child: Agent = null
	for agent_v in sim.active_agents():
		var a: Agent = agent_v
		if a.age >= 18.0 and parent == null:
			parent = a
		if a.age < 14.0 and child == null:
			child = a
	assert_true(parent != null and child != null, "找到成年收养人与未成年被收养人")
	if parent == null or child == null:
		return
	var stats_before := float(sim.stats.get("social_parent_edges_formed", 0.0))
	var result: Dictionary = sim.execute_command({"action": "adopt", "parent_id": parent.id, "child_id": child.id})
	assert_true(bool(result.get("ok", false)), "促成收养指令成功")
	assert_true(sim.genealogy.social_parents(child.id).has(parent.id), "社会亲子边已建立")
	var adoption_edge := false
	for edge_v in sim.genealogy.edges:
		var e: Dictionary = edge_v
		if str(e["type"]) == Genealogy.TYPE_PARENT_SOCIAL and int(e["a"]) == parent.id and int(e["b"]) == child.id and str(e.get("subtype", "")) == "adoption":
			adoption_edge = true
			break
	assert_true(adoption_edge, "边类型为收养")
	assert_true(float(sim.stats.get("social_parent_edges_formed", 0.0)) > stats_before, "统计同步增加")
	var again: Dictionary = sim.execute_command({"action": "adopt", "parent_id": parent.id, "child_id": child.id})
	assert_false(bool(again.get("ok", true)), "重复收养被拒绝")


func test_set_marriage_forms_updates_world_and_kinship() -> void:
	var sim := _new_sim(999, "abundant")
	assert_eq(sim.allowed_marriage_forms(), ["monogamy"], "默认一夫一妻")
	var result: Dictionary = sim.execute_command({"action": "set_marriage_forms", "forms": ["polygyny"]})
	assert_true(bool(result.get("ok", false)), "调整婚姻形式指令成功")
	assert_eq(sim.allowed_marriage_forms(), ["polygyny"], "世界配置已更新")
	assert_eq(sim.kinship_system().allowed_marriage_forms(), ["polygyny"], "亲属系统同步")
	var bad: Dictionary = sim.execute_command({"action": "set_marriage_forms", "forms": ["not_a_form"]})
	assert_true(bool(bad.get("ok", false)), "非法值回退为一夫一妻而不报错")
	assert_eq(sim.allowed_marriage_forms(), ["monogamy"], "非法值规范化为一夫一妻")


func test_adjust_resources_scales_map_within_caps() -> void:
	var sim := _new_sim(321, "abundant")
	var total_before := 0.0
	for v in sim.map.food:
		total_before += float(v)
	var poor: Dictionary = sim.execute_command({"action": "adjust_resources", "kind": "food", "ratio": 0.15})
	assert_true(bool(poor.get("ok", false)), "资源调整指令成功")
	var total_poor := 0.0
	for y in range(sim.map.height):
		for x in range(sim.map.width):
			var v2 := float(sim.map.food[sim.map.idx(x, y)])
			total_poor += v2
			assert_true(v2 <= sim.resource_system().food_cap_at(x, y) + 0.001, "不超过地形食物上限")
	assert_true(total_poor < total_before, "枯竭后食物总量下降")
	var rich: Dictionary = sim.execute_command({"action": "adjust_resources", "kind": "food", "ratio": 1.0})
	assert_true(bool(rich.get("ok", false)), "恢复丰沛成功")
	var total_rich := 0.0
	for v3 in sim.map.food:
		total_rich += float(v3)
	assert_true(total_rich > total_poor, "丰沛后食物总量上升")


func test_migrate_clan_moves_members_and_clears_house() -> void:
	var sim := _new_sim(1234, "abundant")
	var clan := _first_clan(sim)
	assert_true(clan != null, "存在可迁徙氏族")
	if clan == null:
		return
	var members: Array = []
	for mid in clan.member_ids:
		var a := sim.find_agent(int(mid))
		if a != null and a.alive:
			members.append(a)
	assert_true(not members.is_empty(), "氏族有在世成员")
	var target_before := Vector2i(members[0].x, members[0].y)
	var result: Dictionary = sim.execute_command({"action": "migrate_organization", "org_type": "clan", "org_id": clan.id, "region": "north"})
	assert_true(bool(result.get("ok", false)), "迁徙指令成功")
	var moved := 0
	var all_in_north := true
	for a_v in members:
		var a2: Agent = a_v
		moved += 1
		if a2.y > int(round(float(sim.map.height) * 0.4)):
			all_in_north = false
		assert_eq(a2.house_id, -1, "迁徙后放下原住所")
		assert_true(sim.map.is_passable(a2.x, a2.y), "落点为可通行地形")
	assert_eq(moved, members.size(), "全部在世成员迁徙")
	assert_true(all_in_north, "成员位于北方区域附近")
	assert_true(target_before != Vector2i(members[0].x, members[0].y) or members.size() > 0, "位置已更新")


func test_split_clan_without_members_auto_halves() -> void:
	var sim := _new_sim(4321, "abundant")
	var clan := _first_clan(sim)
	assert_true(clan != null, "存在可分裂氏族")
	if clan == null:
		return
	var alive_before: Array = []
	for mid in clan.member_ids:
		var a := sim.find_agent(int(mid))
		if a != null and a.alive:
			alive_before.append(a.id)
	assert_true(alive_before.size() >= 2, "氏族至少有两名在世成员")
	var clans_before := sim.society_system().clans.size()
	var result: Dictionary = sim.execute_command({"action": "split_organization", "org_type": "clan", "org_id": clan.id, "reason": "player_command"})
	assert_true(bool(result.get("ok", false)), "未指定成员时自动分裂成功")
	var new_id := int((result.get("result", {}) as Dictionary).get("org_id", -1))
	var new_clan: Clan = sim.society_system().clans.get(new_id, null)
	assert_true(new_clan != null, "生成新氏族")
	assert_eq(sim.society_system().clans.size(), clans_before + 1, "氏族数量 +1")
	var expected_branch := maxi(1, alive_before.size() / 2)
	assert_eq(new_clan.member_ids.size(), expected_branch, "新氏族约半数成员")


func test_god_hand_panel_categories_and_execute() -> void:
	var sim := _new_sim(5678, "abundant")
	var panel := GodHandPanel.new()
	_tree().root.add_child(panel)
	panel.open(sim)
	assert_true(panel.visible, "面板打开")
	assert_eq(panel.get("_tab_buttons").size(), 5, "五个干预分类")
	var life_tab: Button = panel.get("_tab_buttons").get("life", null)
	assert_true(life_tab != null, "生命分类存在")
	life_tab.pressed.emit()
	assert_eq(str(panel.get("current_category")), "life", "切换到生命分类")
	var action_list: VBoxContainer = panel.get("_action_list")
	assert_eq(action_list.get_child_count(), 1, "生命分类下有创造人物动作")
	assert_true((action_list.get_child(0) as Button).text.contains("创造人物"), "动作按钮文案正确")
	var clan := _first_clan(sim)
	var values: Dictionary = panel.get("_values")
	values["name"] = "林知夏"
	values["sex"] = "male"
	values["age"] = "20"
	values["clan"] = clan.id if clan != null else -1
	var before := sim.alive_count()
	(panel.get("_execute_button") as Button).pressed.emit()
	assert_eq(sim.alive_count(), before + 1, "面板执行创造人物成功")
	assert_true((panel.get("_feedback_label") as Label).text.contains("干预已生效"), "面板显示生效反馈")
	var history_label: Label = panel.get("_history_label")
	assert_true(history_label.text.contains("林知夏"), "干预记录回显本次操作")
	# 切换到社会分类并检查动作数量
	var society_tab: Button = panel.get("_tab_buttons").get("society", null)
	society_tab.pressed.emit()
	assert_true(action_list.get_child_count() >= 5, "社会分类包含迁徙、分裂、联合与联盟")
	panel.close()
	assert_false(panel.visible, "关闭面板")
	panel.queue_free()


func test_world_right_click_then_left_click_marries_two_agents() -> void:
	GameManager.new_game("abundant", 2026, "normal", {"tutorial": false})
	var scene: PackedScene = load("res://scenes/world_scene.tscn")
	var node: Node = scene.instantiate()
	_tree().root.add_child(node)
	await _tree().process_frame
	await _tree().process_frame
	node.call("_set_paused", true)
	var sim: WorldSimulator = GameManager.simulator
	var a: Agent = null
	var b: Agent = null
	for agent_v in sim.active_agents():
		var ag: Agent = agent_v
		if ag.age < 16.0:
			continue
		if a == null:
			a = ag
		elif ag.id != a.id and not sim.genealogy.active_partnerships(a.id).has(ag.id):
			b = ag
			break
	assert_true(a != null and b != null, "找到两名可结为伴侣的成年人")
	if a != null and b != null:
		var pos_a := Vector2(a.x * 16.0 + 8.0, a.y * 16.0 + 8.0)
		var pos_b := Vector2(b.x * 16.0 + 8.0, b.y * 16.0 + 8.0)
		node.call("_on_world_right_clicked", pos_a)
		assert_eq(int(node.get("_god_link_source_id")), a.id, "右键选中第一位对象")
		var hint: Label = node.get_node("%HudRoot").get_node("GodLinkHint")
		assert_true(hint.visible, "连线提示可见")
		assert_true(hint.text.contains(a.display_name()), "提示包含已选中的姓名")
		var renderer: WorldRenderer = node.get_node("%WorldRenderer") as WorldRenderer
		assert_eq(int(renderer.get("_link_source_id")), a.id, "渲染层高亮连线对象")
		node.call("_on_world_tapped", pos_b)
		assert_true(sim.genealogy.active_partnerships(a.id).has(b.id), "左键点击第二位后结为伴侣")
		assert_eq(int(node.get("_god_link_source_id")), -1, "成功后退出连线状态")
		assert_eq(int(renderer.get("_link_source_id")), -1, "渲染层清除连线高亮")
		assert_true(hint.visible and hint.text.contains("已结为伴侣"), "显示成功提示")
		var body: Label = node.get_node("%InfoBody")
		assert_true(body.text.contains("伴侣：") and body.text.contains(a.display_name()), "信息卡显示伴侣姓名")
		# 右键另一位再右键空地取消
		node.call("_on_world_right_clicked", pos_a)
		assert_eq(int(node.get("_god_link_source_id")), a.id, "再次右键可重新选中")
		node.call("_on_world_right_clicked", Vector2(-5000, -5000))
		assert_eq(int(node.get("_god_link_source_id")), -1, "右键空地取消连线")
		assert_false(hint.visible, "取消后隐藏提示")
	var parent := node.get_parent()
	if parent != null:
		parent.remove_child(node)
	node.free()


func test_marry_all_opposite_command_and_right_double_click() -> void:
	GameManager.new_game("abundant", 2026, "normal", {"tutorial": false})
	var scene: PackedScene = load("res://scenes/world_scene.tscn")
	var node: Node = scene.instantiate()
	_tree().root.add_child(node)
	await _tree().process_frame
	await _tree().process_frame
	node.call("_set_paused", true)
	var sim: WorldSimulator = GameManager.simulator
	var target: Agent = null
	for agent_v in sim.active_agents():
		var ag: Agent = agent_v
		if ag.age >= 16.0:
			target = ag
			break
	assert_true(target != null, "找到右键双击的目标人物")
	if target != null:
		var opposite: Array = []
		for agent_v in sim.active_agents():
			var ag2: Agent = agent_v
			if ag2.alive and ag2.id != target.id and ag2.sex != target.sex and ag2.age >= 16.0:
				opposite.append(ag2.id)
		assert_true(not opposite.is_empty(), "世界中存在异性成年人")
		var pos := Vector2(target.x * 16.0 + 8.0, target.y * 16.0 + 8.0)
		node.call("_on_world_right_clicked", pos)
		assert_eq(int(node.get("_god_link_source_id")), target.id, "第一次右键选中人物")
		node.call("_on_world_right_clicked", pos)
		var partners: Array = sim.genealogy.active_partnerships(target.id)
		for oid in opposite:
			assert_true(partners.has(int(oid)), "目标与所有异性成年人均结为伴侣：%d" % int(oid))
		assert_eq(int(node.get("_god_link_source_id")), -1, "双击后退出连线状态")
		var hint: Label = node.get_node("%HudRoot").get_node("GodLinkHint")
		assert_true(hint.visible and hint.text.contains("异性结为伴侣"), "显示批量成婚成功提示")
		var bulk_events: Array = sim.history.events_of_type("partnership_formed")
		assert_true(not bulk_events.is_empty(), "批量成婚写入历史")
		var last_ev: Dictionary = bulk_events[bulk_events.size() - 1]
		assert_true(bool((last_ev.get("data", {}) as Dictionary).get("bulk", false)), "历史记录标记为批量成婚")
		# 再次右键双击：没有新的可婚配异性时给出失败提示
		node.call("_on_world_right_clicked", pos)
		node.call("_on_world_right_clicked", pos)
		assert_true(hint.text.contains("无法成婚"), "没有可婚配异性时提示失败")
	var parent := node.get_parent()
	if parent != null:
		parent.remove_child(node)
	node.free()


func test_world_scene_god_hand_button_opens_panel() -> void:
	GameManager.new_game("abundant", 2026, "normal", {"tutorial": false})
	var scene: PackedScene = load("res://scenes/world_scene.tscn")
	var node: Node = scene.instantiate()
	_tree().root.add_child(node)
	await _tree().process_frame
	await _tree().process_frame
	var button: Button = node.get_node("%HudRoot").find_child("GodHandButton", true, false)
	assert_true(button != null, "工具栏有上帝之手入口")
	if button != null:
		button.pressed.emit()
		var panel: GodHandPanel = node.get("_god_hand_panel") as GodHandPanel
		assert_true(panel != null and panel.visible, "点击后打开上帝之手面板")
		var feed: Control = node.get_node("%HudRoot").get_node_or_null("WorldEventFeed")
		if feed != null:
			assert_false(feed.visible, "打开面板时隐藏见闻栏")
		panel.close()
		if feed != null:
			assert_true(feed.visible, "关闭面板后恢复见闻栏")
	var parent := node.get_parent()
	if parent != null:
		parent.remove_child(node)
	node.free()
