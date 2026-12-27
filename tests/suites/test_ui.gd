extends TestCase
## 界面测试：主菜单、新游戏对话框、存档对话框、沙盒世界 HUD/控制/点选与存读档流程。

const TEST_ROOT := "user://test_saves_ui"
const TILE := 16.0


func before_each() -> void:
	GameManager.abandon_game()
	_clean_test_root()
	SaveManager.set_save_root(TEST_ROOT)


func after_each() -> void:
	GameManager.abandon_game()
	_clean_test_root()
	SaveManager.reset_save_root()


func _clean_test_root() -> void:
	if DirAccess.dir_exists_absolute(TEST_ROOT):
		var dir := DirAccess.open(TEST_ROOT)
		if dir != null:
			for file_name in dir.get_files():
				dir.remove(file_name)


func _tree() -> SceneTree:
	return Engine.get_main_loop() as SceneTree


func _add_scene(path: String) -> Node:
	var scene: PackedScene = load(path)
	assert_true(scene != null, "场景应能加载：%s" % path)
	if scene == null:
		return null
	var node: Node = scene.instantiate()
	_tree().root.add_child(node)
	return node


func _free_node(node: Node) -> void:
	if node != null and is_instance_valid(node):
		var parent := node.get_parent()
		if parent != null:
			parent.remove_child(node)
		node.free()


func test_main_menu_builds() -> void:
	var menu: Control = _add_scene("res://scenes/main_menu.tscn")
	assert_eq((menu.get_node("%Title") as Label).text, "KINTHREAD", "主菜单主标题为 KINTHREAD")
	assert_eq((menu.get_node("%Subtitle") as Label).text, "A Story of Love and Generations", "主菜单副标题文案正确")
	assert_true(menu.get_node("%NewGameButton") is Button, "主菜单有创建新世界按钮")
	assert_true(menu.get_node("%LoadGameButton") is Button, "主菜单有读取存档按钮")
	assert_true(menu.get_node("%QuitButton") is Button, "主菜单有退出按钮")
	var version_label: Label = menu.get_node("%VersionLabel")
	assert_true(version_label.text.begins_with("v"), "版本标签显示版本号")
	var dialog: Control = menu.get_node("%NewGameDialog")
	menu.call("_on_new_game_pressed")
	# 对话框延迟到当前输入事件结束后打开，这里等待一帧
	await _tree().process_frame
	assert_true(dialog.visible, "点击创建新世界后对话框打开")
	var org_options: VBoxContainer = dialog.get_node("%OrgOptions")
	assert_true(org_options.get_child_count() >= 3, "对话框提供部落/氏族/人口等自定义滑块")
	var world_options: VBoxContainer = dialog.get_node("%WorldOptions")
	assert_true(world_options.get_child_count() >= 5, "对话框提供地图与地形自定义滑块")
	# 开场叙事弹窗：主菜单内默认隐藏且文案完整
	var intro: Control = menu.get_node("%IntroOverlay")
	assert_false(intro.visible, "开场弹窗默认隐藏")
	assert_eq((intro.get_node("%Lead") as Label).text, "每一个生命，都源于一场温柔的联结。", "开场弹窗首句文案正确")
	assert_true((intro.get_node("%Body") as Label).text.begins_with("去创造一个世界吧。"), "开场弹窗正文完整")
	assert_eq((intro.get_node("%ThemeLine") as Label).text, "这是一个关于爱、家人与时光延续的故事。", "开场弹窗主题句正确")
	assert_eq((intro.get_node("%Closing") as Label).text, "而你，将亲眼见证，并写下属于它的篇章。", "开场弹窗结句正确")
	_free_node(menu)


func test_intro_overlay_opens_and_confirms() -> void:
	var intro: Control = _add_scene("res://scenes/ui/dialogs/intro_overlay.tscn")
	var finished_count := [0]
	intro.connect("finished", func() -> void: finished_count[0] += 1)
	assert_false(intro.visible, "开场弹窗初始隐藏")
	intro.call("open")
	assert_true(intro.visible, "开场弹窗可正常打开")
	(intro.get_node("%IntroStartButton") as Button).pressed.emit()
	assert_false(intro.visible, "点击开始后开场弹窗关闭")
	assert_eq(finished_count[0], 1, "开场弹窗确认后发出 finished 信号")
	_free_node(intro)


func test_new_game_dialog_parses_environment_and_seed() -> void:
	var dialog: Control = _add_scene("res://scenes/ui/dialogs/new_game_dialog.tscn")
	dialog.call("open")
	var received: Array = []
	dialog.connect("confirmed", func(env_id: String, seed_value: int, evolution_mode: String) -> void:
		received.append([env_id, seed_value, evolution_mode])
	)
	var seed_input: LineEdit = dialog.get_node("%SeedInput")
	var confirm_button: Button = dialog.get_node("%ConfirmButton")
	var error_label: Label = dialog.get_node("%ErrorLabel")
	seed_input.text = "123456"
	seed_input.text_changed.emit(seed_input.text)
	confirm_button.pressed.emit()
	assert_eq(received.size(), 1, "有效输入应发出确认信号")
	assert_eq(received[0][0], "custom", "使用自定义世界环境")
	assert_eq(received[0][1], 123456, "种子解析正确")
	assert_eq(received[0][2], "normal", "默认演化模式为正常演化")

	received.clear()
	seed_input.text = "abc"
	seed_input.text_changed.emit(seed_input.text)
	confirm_button.pressed.emit()
	assert_eq(received.size(), 0, "非法种子不应发出确认信号")
	assert_true(error_label.visible, "非法种子显示错误提示")

	received.clear()
	seed_input.text = ""
	seed_input.text_changed.emit(seed_input.text)
	confirm_button.pressed.emit()
	assert_eq(received.size(), 1, "留空种子应发出确认信号")
	assert_eq(received[0][1], -1, "留空种子以 -1 表示随机生成")
	# 新手指引勾选框：默认开启，可取消，并随创世选项传入游戏
	var tutorial_check: CheckBox = dialog.get_node("%TutorialCheck")
	assert_true(tutorial_check.button_pressed, "新手指引默认勾选")
	assert_true(bool(dialog.call("get_world_options").get("tutorial", false)), "创世选项包含新手指引开关")
	tutorial_check.button_pressed = false
	assert_false(bool(dialog.call("get_world_options").get("tutorial", true)), "取消勾选后不启用新手指引")
	_free_node(dialog)


func test_tutorial_overlay_steps_and_navigation() -> void:
	var overlay: Control = _add_scene("res://scenes/ui/tutorial_overlay.tscn")
	var done := [0]
	overlay.connect("finished", func() -> void: done[0] += 1)
	var provider := func() -> Rect2: return Rect2(100, 100, 240, 80)
	overlay.call("open", [
		{"title": "第一步", "body": "说明一", "rect_provider": provider},
		{"title": "第二步", "body": "说明二", "rect_provider": provider},
	])
	assert_true(overlay.visible, "新手指引打开")
	assert_eq(overlay.call("step_count"), 2, "步骤数量正确")
	assert_eq(overlay.call("current_step_index"), 0, "从第一步开始")
	var step_label: Label = overlay.find_child("StepLabel", true, false)
	var title_label: Label = overlay.find_child("TitleLabel", true, false)
	var prev_button: Button = overlay.find_child("PrevButton", true, false)
	var next_button: Button = overlay.find_child("NextButton", true, false)
	var skip_button: Button = overlay.find_child("SkipButton", true, false)
	assert_true(step_label.text.contains("1 / 2"), "显示步骤进度")
	assert_eq(title_label.text, "第一步", "显示当前步骤标题")
	assert_true(prev_button.disabled, "第一步的上一步不可用")
	assert_eq(next_button.text, "下一步", "非末步显示下一步")
	next_button.pressed.emit()
	assert_eq(overlay.call("current_step_index"), 1, "点击下一步进入第二步")
	assert_false(prev_button.disabled, "第二步可返回上一步")
	assert_eq(next_button.text, "完成", "最后一步按钮显示完成")
	prev_button.pressed.emit()
	assert_eq(overlay.call("current_step_index"), 0, "点击上一步返回")
	next_button.pressed.emit()
	next_button.pressed.emit()
	assert_false(overlay.visible, "完成后指引关闭")
	assert_eq(done[0], 1, "完成时发出 finished 信号")
	overlay.call("open", [
		{"title": "一", "body": "一", "rect_provider": provider},
		{"title": "二", "body": "二", "rect_provider": provider},
	])
	skip_button.pressed.emit()
	assert_false(overlay.visible, "跳过指引立即关闭")
	assert_eq(done[0], 2, "跳过也发出 finished 信号")
	_free_node(overlay)


func test_world_scene_starts_tutorial_when_enabled() -> void:
	GameManager.new_game("abundant", 2026, "normal", {"tutorial": true})
	var scene: Node = _add_scene("res://scenes/world_scene.tscn")
	await _tree().process_frame
	await _tree().process_frame
	var overlay: Control = scene.get_node("%HudRoot").get_node_or_null("TutorialOverlay")
	assert_true(overlay != null, "世界场景包含新手指引遮罩")
	assert_true(overlay.visible, "勾选新手指引后进入世界自动打开")
	assert_eq(overlay.call("step_count"), 10, "新手指引覆盖主要界面功能")
	var steps: Array = scene.call("_build_tutorial_steps")
	var step_titles: Array = []
	for step_v in steps:
		step_titles.append(str((step_v as Dictionary).get("title", "")))
	assert_true(step_titles.has("上帝之手"), "新手指引包含上帝之手入口说明")
	assert_true(step_titles.has("氏族活动区域"), "新手指引包含氏族活动区域图层说明")
	var all_body := ""
	for step_v2 in steps:
		all_body += str((step_v2 as Dictionary).get("body", ""))
	assert_true(all_body.contains("右键双击"), "新手指引说明右键双击批量成婚")
	assert_true(all_body.contains("灰色画布"), "新手指引说明地图灰色画布与自由镜头")
	assert_true(all_body.contains("新制度发现"), "新手指引说明新制度发现通知")
	assert_true(all_body.contains("爱心"), "新手指引说明已婚居民头顶爱心")
	assert_false(GameManager.pending_tutorial, "新手指引只触发一次")
	assert_true(GameManager.pending_genealogy_tutorial, "新游戏指引开启时记录待展示的谱系指引")
	var next_button: Button = overlay.find_child("NextButton", true, false)
	next_button.pressed.emit()
	assert_eq(overlay.call("current_step_index"), 1, "可逐步前进")
	(overlay.find_child("SkipButton", true, false) as Button).pressed.emit()
	assert_false(overlay.visible, "跳过指引后关闭遮罩")
	assert_false(GameManager.pending_genealogy_tutorial, "跳过主指引时不再自动弹出谱系指引")
	await _tree().process_frame
	_free_node(scene)


func test_genealogy_tutorial_auto_opens_after_main_tutorial() -> void:
	GameManager.new_game("abundant", 2026, "normal", {"tutorial": true})
	var scene: Node = _add_scene("res://scenes/world_scene.tscn")
	await _tree().process_frame
	await _tree().process_frame
	var overlay: Control = scene.get_node("%HudRoot").get_node("TutorialOverlay")
	var next_button: Button = overlay.find_child("NextButton", true, false)
	for i in range(9):
		next_button.pressed.emit()
	assert_eq(overlay.call("current_step_index"), 9, "到达主指引最后一步")
	next_button.pressed.emit()
	assert_false(overlay.visible, "完成主指引后关闭遮罩")
	assert_true(GameManager.pending_genealogy_tutorial, "完成主指引后保留谱系专项指引")
	var gen_button: Button = scene.get_node("%HudRoot").find_child("GenealogyButton", true, false)
	gen_button.pressed.emit()
	await _tree().process_frame
	await _tree().process_frame
	var gen_view: GenealogyView = scene.get("_genealogy_view") as GenealogyView
	assert_true(gen_view.visible, "点击谱系打开谱系页")
	assert_true(gen_view.is_tutorial_open(), "首次进入谱系自动打开专项指引")
	assert_false(GameManager.pending_genealogy_tutorial, "谱系指引只自动触发一次")
	gen_view.close()
	_free_node(scene)


func test_slot_dialog_lists_slots_and_emits_selection() -> void:
	GameManager.new_game("arid", 555)
	assert_true(GameManager.save_game_to_slot(0).get("ok", false), "准备存档数据")
	var dialog: Control = _add_scene("res://scenes/ui/dialogs/slot_dialog.tscn")
	dialog.call("open", SlotDialog.MODE_LOAD)
	var slot_list: VBoxContainer = dialog.get_node("%SlotList")
	assert_eq(slot_list.get_child_count(), 3, "读取对话框列出 3 个存档位")
	var first_button: Button = slot_list.get_child(0)
	var second_button: Button = slot_list.get_child(1)
	assert_false(first_button.disabled, "已有存档的存档位可读取")
	assert_true(second_button.disabled, "空存档位在读取模式下禁用")
	assert_true(first_button.text.contains("干旱之地"), "存档位显示环境名称")
	assert_true(first_button.text.contains("555"), "存档位显示种子")

	var chosen: Array = []
	dialog.connect("slot_chosen", func(slot: int, mode: int) -> void:
		chosen.append([slot, mode])
	)
	first_button.pressed.emit()
	assert_eq(chosen.size(), 1, "点击存档位发出选择信号")
	assert_eq(chosen[0][0], 0, "存档位索引为 0")
	assert_eq(chosen[0][1], SlotDialog.MODE_LOAD, "模式为读取")
	_free_node(dialog)


func test_world_scene_builds_hud_from_simulator() -> void:
	GameManager.new_game("abundant", 2026)
	var scene: Node = _add_scene("res://scenes/world_scene.tscn")
	assert_true(scene.get_node("%WorldRenderer") != null, "世界场景包含渲染层")
	assert_true(scene.get_node("%WorldCamera") is Camera2D, "世界场景包含镜头")
	var backdrop_layer: CanvasLayer = scene.get_node_or_null("BackdropLayer")
	assert_true(backdrop_layer != null, "世界场景包含地图外画布层")
	if backdrop_layer != null:
		var backdrop: ColorRect = backdrop_layer.get_node_or_null("GrayBackdrop")
		assert_true(backdrop != null, "地图外画布包含灰色背景")
		if backdrop != null:
			assert_true(backdrop.color.r > 0.2 and backdrop.color.r < 0.7, "地图外画布为中性灰而非黑/白")
			assert_true(absf(backdrop.color.r - backdrop.color.g) < 0.01 and absf(backdrop.color.g - backdrop.color.b) < 0.01, "灰色画布无偏色")
	assert_true((scene.get_node("%EnvLabel") as Label).text.contains("丰饶之地"), "HUD 显示环境名称")
	assert_true((scene.get_node("%PopLabel") as Label).text.contains("20"), "HUD 显示初始人口 20")
	assert_true((scene.get_node("%YearLabel") as Label).text.contains("第 0 年"), "HUD 显示初始年份")
	var speed_bar: HBoxContainer = scene.get_node("%SpeedBar")
	var speed_slider: HSlider = speed_bar.get_node_or_null("SpeedSlider")
	assert_true(speed_slider != null, "倍速改为滑块控件")
	assert_eq(int(speed_slider.max_value), 5, "滑块档位数量来自配置（含 16×、32×）")
	assert_eq(int(speed_slider.value), 0, "初始速度为 1×")
	assert_eq((speed_bar.get_node("SpeedValue") as Label).text, "1×", "滑块旁显示当前倍速")
	speed_slider.value = 2.0
	assert_almost_eq(float(scene.get("_speed_mult")), 4.0, 0.001, "拖动滑块切换为 4×")
	assert_eq((speed_bar.get_node("SpeedValue") as Label).text, "4×", "倍速标签同步更新")
	speed_slider.value = 5.0
	assert_almost_eq(float(scene.get("_speed_mult")), 32.0, 0.001, "滑块最右为 32×")
	assert_false((scene.get_node("%InfoCard") as Control).visible, "初始不显示信息卡")
	_free_node(scene)


func test_world_scene_controls_step_pause_and_selection() -> void:
	GameManager.new_game("island", 42)
	var scene: Node = _add_scene("res://scenes/world_scene.tscn")
	scene.call("_set_paused", true)
	var step_button: Button = scene.get_node("%StepButton")
	step_button.pressed.emit()
	assert_eq(GameManager.state.tick, 1, "单步推进 1 tick")
	assert_true((scene.get_node("%TickLabel") as Label).text.contains("1"), "HUD tick 更新")

	var sim: WorldSimulator = GameManager.simulator
	var agent: Agent = sim.agents[0]
	scene.call("_on_world_tapped", Vector2(agent.x * TILE + TILE * 0.5, agent.y * TILE + TILE * 0.5))
	assert_true((scene.get_node("%InfoCard") as Control).visible, "点击居民显示信息卡")
	assert_true((scene.get_node("%InfoTitle") as Label).text.contains(agent.display_name()), "信息卡显示被选中居民的姓名")
	assert_true((scene.get_node("%InfoBody") as Label).text.contains("性别："), "居民信息卡显示性别")
	assert_true((scene.get_node("%InfoBody") as Label).text.contains("出生："), "居民信息卡显示出生时间")

	var blocked := Vector2i(-1, -1)
	for y in range(sim.map.height):
		for x in range(sim.map.width):
			if not sim.map.is_passable(x, y):
				blocked = Vector2i(x, y)
				break
		if blocked.x >= 0:
			break
	scene.call("_on_world_tapped", Vector2(blocked.x * TILE + TILE * 0.5, blocked.y * TILE + TILE * 0.5))
	var terrain_name := str(sim.map.terrain_def_at(blocked.x, blocked.y).get("name", ""))
	assert_true((scene.get_node("%InfoTitle") as Label).text.contains(terrain_name), "点击格子显示地形名称")
	assert_true((scene.get_node("%InfoBody") as Label).text.contains("不可通行"), "格子信息显示通行属性")

	var pause_button: Button = scene.get_node("%PauseButton")
	assert_eq(pause_button.text, "继续", "暂停状态下按钮显示继续")
	pause_button.pressed.emit()
	assert_eq(pause_button.text, "暂停", "点击继续后恢复运行")
	pause_button.pressed.emit()
	assert_eq(pause_button.text, "继续", "再次点击后暂停")
	scene.call("_set_speed", 4.0)
	assert_almost_eq(float(scene.get("_speed_mult")), 4.0, 0.001, "速度档位切换为 4×")
	var speed_slider: HSlider = (scene.get_node("%SpeedBar") as HBoxContainer).get_node("SpeedSlider")
	assert_eq(int(speed_slider.value), 2, "切换倍速时滑块位置同步")
	_free_node(scene)


func test_world_scene_house_hud_and_info_card() -> void:
	GameManager.new_game("abundant", 20261226)
	var scene: Node = _add_scene("res://scenes/world_scene.tscn")
	scene.call("_set_paused", true)
	var sim: WorldSimulator = GameManager.simulator
	var hs: HouseSystem = sim.house_system()
	assert_true((scene.get_node("%PopLabel") as Label).text.contains("房屋 0"), "HUD 初始显示房屋数 0")
	var family: Family = sim.families[0]
	var site := Vector2i(-1, -1)
	for y in range(sim.map.height):
		for x in range(sim.map.width):
			if not sim.map.is_passable(x, y) or sim.map.has_structure(x, y):
				continue
			var occupied := false
			for agent_v in sim.agents:
				var a: Agent = agent_v
				if a.x == x and a.y == y:
					occupied = true
					break
			if not occupied:
				site = Vector2i(x, y)
				break
		if site.x >= 0:
			break
	assert_true(site.x >= 0, "应找到无人的可建房格")
	var house: House = hs.start_project(family, site, 1)
	assert_true(house != null, "项目应创建成功")
	scene.call("_after_steps")
	assert_true((scene.get_node("%PopLabel") as Label).text.contains("房屋 0"), "在建项目不计入已建成房屋数")
	scene.call("_on_world_tapped", Vector2(site.x * TILE + TILE * 0.5, site.y * TILE + TILE * 0.5))
	assert_true((scene.get_node("%InfoCard") as Control).visible, "点击房屋格显示信息卡")
	assert_true((scene.get_node("%InfoTitle") as Label).text.contains("房屋 #1"), "信息卡显示房屋编号")
	assert_true((scene.get_node("%InfoBody") as Label).text.contains("建造中"), "信息卡显示建造状态")
	assert_true((scene.get_node("%InfoBody") as Label).text.contains("产权"), "信息卡显示产权信息")

	var builder: Agent = null
	for agent_v in sim.agents:
		var a: Agent = agent_v
		if a.alive and a.family_id == family.id and a.age >= 16.0:
			builder = a
			break
	assert_true(builder != null, "应存在成年建造者")
	builder.carrying_wood = house.build_cost_wood
	var guard := 0
	while not house.is_complete() and guard < 100:
		hs.contribute_wood(house, builder, 1.0, 2)
		guard += 1
	scene.call("_after_steps")
	assert_true((scene.get_node("%PopLabel") as Label).text.contains("房屋 1"), "完工后 HUD 房屋数为 1")
	scene.call("_on_world_tapped", Vector2(site.x * TILE + TILE * 0.5, site.y * TILE + TILE * 0.5))
	assert_true((scene.get_node("%InfoBody") as Label).text.contains("已建成"), "信息卡显示已建成")
	assert_true((scene.get_node("%InfoBody") as Label).text.contains("居住"), "信息卡显示居住人数")
	var resident: Agent = null
	for rid in house.resident_ids:
		var cand: Agent = sim.find_agent(int(rid))
		if cand == null:
			continue
		var shared := false
		for other_v in sim.agents:
			var other: Agent = other_v
			if other.id != cand.id and other.x == cand.x and other.y == cand.y:
				shared = true
				break
		if not shared:
			resident = cand
			break
	assert_true(resident != null, "应找到位置唯一的入住居民")
	if resident != null:
		scene.call("_on_world_tapped", Vector2(resident.x * TILE + TILE * 0.5, resident.y * TILE + TILE * 0.5))
		assert_true((scene.get_node("%InfoBody") as Label).text.contains("住所：房屋 #1"), "居民信息卡显示住所")
	_free_node(scene)


func test_world_scene_save_and_load_flow() -> void:
	GameManager.new_game("island", 9090)
	var scene: Node = _add_scene("res://scenes/world_scene.tscn")
	scene.call("_set_paused", true)
	GameManager.step(10, false)
	scene.call("_after_steps")
	scene.call("_on_slot_chosen", 1, SlotDialog.MODE_SAVE)
	assert_true(FileAccess.file_exists(SaveManager.slot_path(1)), "通过主场景保存成功")
	GameManager.step(5, false)
	scene.call("_after_steps")
	assert_true((scene.get_node("%TickLabel") as Label).text.contains("15"), "推进后 HUD tick 为 15")
	scene.call("_on_slot_chosen", 1, SlotDialog.MODE_LOAD)
	assert_eq(GameManager.state.tick, 10, "通过主场景读取存档恢复 tick 10")
	assert_true((scene.get_node("%TickLabel") as Label).text.contains("10"), "读取后 HUD 刷新")
	assert_true((scene.get_node("%PopLabel") as Label).text.contains("20"), "读取后 HUD 人口刷新")
	_free_node(scene)


func test_world_camera_fixed_scale_and_free_pan() -> void:
	var cam := WorldCamera.new()
	_tree().root.add_child(cam)
	# 16:9 世界（80×45 格，1280×720 像素）
	var bounds := Rect2(Vector2.ZERO, Vector2(80 * TILE, 45 * TILE))
	cam.configure(bounds, Vector2(640, 360))
	assert_almost_eq(cam.zoom.x, 1.0, 0.001, "默认 1:1 比例，不随窗口拉伸地图")
	assert_almost_eq(cam.min_zoom(), WorldCamera.MIN_ZOOM, 0.001, "最小缩放为固定值，不按视口铺满")
	# 继续缩小：不能小于 1:1
	cam.call("_zoom_at", Vector2(640, 360), 0.05)
	assert_almost_eq(cam.zoom.x, 1.0, 0.001, "缩放下限为 1:1，不会被无限缩小")
	cam.call("_zoom_at", Vector2(640, 360), 1.12)
	assert_true(cam.zoom.x > 1.0, "仍可放大查看细节")
	# 拖到地图边界之外：不再强制停止
	cam.position = Vector2(-99999, -99999)
	var vr := cam.visible_world_rect()
	assert_true(vr.position.x < bounds.position.x and vr.position.y < bounds.position.y, "摄像机可移动到地图左上方之外")
	cam.position = Vector2(99999, 99999)
	var vr2 := cam.visible_world_rect()
	assert_true(vr2.end.x > bounds.end.x and vr2.end.y > bounds.end.y, "摄像机可移动到地图右下方之外")
	# 较小地图：比例与最小缩放仍固定，不随地图或窗口自适应
	var small := Rect2(Vector2.ZERO, Vector2(56 * TILE, 32 * TILE))
	cam.configure(small, Vector2(448, 256))
	assert_almost_eq(cam.zoom.x, 1.0, 0.001, "地图尺寸变化时保持 1:1 比例")
	assert_almost_eq(cam.min_zoom(), WorldCamera.MIN_ZOOM, 0.001, "最小缩放不随地图尺寸变化")
	_free_node(cam)
