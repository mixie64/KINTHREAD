extends TestCase
## 初始世界「允许的婚姻形式」最小验证：菜单默认/多选/取消最后一项、配置传递、读档与旧存档兼容、群婚集团框数据。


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


func test_dialog_marriage_forms_defaults_multi_select_and_last_guard() -> void:
	var dialog: Control = (load("res://scenes/ui/dialogs/new_game_dialog.tscn") as PackedScene).instantiate()
	_tree().root.add_child(dialog)
	dialog.call("open")
	var mono: CheckBox = dialog.find_child("MarriageForm_monogamy", true, false)
	var polygyny: CheckBox = dialog.find_child("MarriageForm_polygyny", true, false)
	var polyandry: CheckBox = dialog.find_child("MarriageForm_polyandry", true, false)
	var group: CheckBox = dialog.find_child("MarriageForm_group_marriage", true, false)
	assert_true(mono != null and polygyny != null and polyandry != null and group != null, "四种婚姻形式复选框都存在")
	assert_true(mono.button_pressed, "默认勾选一夫一妻制")
	assert_false(polygyny.button_pressed or polyandry.button_pressed or group.button_pressed, "默认不勾选其他婚姻形式")
	assert_eq(dialog.call("get_world_options")["allowed_marriage_forms"], ["monogamy"], "默认世界配置为仅一夫一妻制")
	# 多选
	polygyny.button_pressed = true
	polyandry.button_pressed = true
	assert_eq(dialog.call("get_world_options")["allowed_marriage_forms"], ["monogamy", "polygyny", "polyandry"], "允许多种婚姻形式同时勾选")
	# 取消最后一个勾选应被阻止并提示
	mono.button_pressed = false
	polygyny.button_pressed = false
	assert_true(polyandry.button_pressed, "仍保留一妻多夫制")
	polyandry.button_pressed = false
	assert_true(polyandry.button_pressed, "取消最后一项时被撤销，仍保持勾选")
	assert_eq(dialog.call("get_world_options")["allowed_marriage_forms"], ["polyandry"], "最后一项婚姻形式不会被清空")
	var hint: Label = dialog.get_node("%MarriageHint")
	assert_true(hint.visible, "取消最后一项时显示必须保留一种婚姻形式的提示")
	assert_eq(mono.text, "一夫一妻制", "婚姻形式只显示中文名称")
	assert_eq(group.text, "群婚制", "群婚制选项只显示中文名称")
	var forms_box: HBoxContainer = dialog.get_node("%MarriageForms")
	assert_eq(forms_box.get_child_count(), 4, "四种婚姻形式横向排列")
	assert_true(forms_box.get_child(0) is CheckBox and forms_box.get_child(3) is CheckBox, "婚姻形式使用复选框")
	_free_node(dialog)


func test_allowed_forms_world_config_save_load_legacy_and_group_box() -> void:
	var opts := {
		"tribes": 2, "clans": 4, "clan_population": 5, "map_size": 56,
		"allowed_marriage_forms": ["monogamy", "polygyny", "polyandry", "group_marriage"],
	}
	var sim := WorldSimulator.create_new(20261226, "custom", _new_rng(20261226), "normal", opts)
	assert_true(sim != null, "自定义世界创建成功")
	assert_eq(sim.allowed_marriage_forms(), ["monogamy", "polygyny", "polyandry", "group_marriage"], "创世菜单选项写入世界配置")
	var saved: Dictionary = sim.to_dict()
	assert_eq(saved["allowed_marriage_forms"], ["monogamy", "polygyny", "polyandry", "group_marriage"], "世界存档包含允许的婚姻形式")
	var restored := WorldSimulator.from_dict(saved, _new_rng(20261226))
	assert_true(restored != null, "读档成功")
	assert_eq(restored.allowed_marriage_forms(), ["monogamy", "polygyny", "polyandry", "group_marriage"], "读档恢复世界原有配置，不被菜单默认值覆盖")
	# 旧存档缺少字段时按一夫一妻制兼容
	var legacy: Dictionary = saved.duplicate(true)
	legacy.erase("allowed_marriage_forms")
	var old_sim := WorldSimulator.from_dict(legacy, _new_rng(20261226))
	assert_true(old_sim != null, "旧存档可读取")
	assert_eq(old_sim.allowed_marriage_forms(), ["monogamy"], "旧存档缺少字段时兼容默认一夫一妻制")
	# 群婚集团成员资格独立保存，并在谱系图中生成带颜色的集团框
	var gid: int = old_sim.genealogy.create_marriage_group([1, 2, 3, 4], 0)
	assert_true(gid > 0, "可创建群婚集团")
	assert_eq(old_sim.genealogy.marriage_group_members(gid), [1, 2, 3, 4], "集团成员资格独立保存")
	var graph := KinshipGraphBuilder.build(old_sim, {})
	graph = KinshipGraphLayout.layout(graph)
	assert_eq((graph.get("group_boxes", []) as Array).size(), 1, "谱系布局生成群婚集团框")
	assert_true((graph["group_boxes"][0] as Dictionary).has("color"), "集团框带颜色标识")
