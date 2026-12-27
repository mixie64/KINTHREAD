class_name AchievementNotification
extends Control
## B8 右下角新制度发现通知：队列依次展示，滑入停留淡出；点击通知打开详细介绍。
## 只展示 AchievementSystem 自然解锁的记录，不自行判定成就。

const MAX_QUEUE := 5
const BASE_LEFT := -292.0
const BASE_RIGHT := -14.0
const ENTER_DURATION := 0.3
const HOLD_DURATION := 6.0
const LEAVE_DURATION := 0.5

var _sim: WorldSimulator = null
var _queue: Array = []
var _current: Dictionary = {}
var _phase: String = "idle"
var _elapsed: float = 0.0
var _panel: PanelContainer
var _tag_label: Label
var _title_label: Label
var _hint_label: Label
var _detail_panel: PanelContainer
var _detail_label: Label
var _detail_close: Button
var _detail_id: String = ""


func _ready() -> void:
	anchor_left = 0.0
	anchor_right = 1.0
	anchor_top = 0.0
	anchor_bottom = 1.0
	offset_left = 0.0
	offset_right = 0.0
	offset_top = 0.0
	offset_bottom = 0.0
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build_ui()
	visible = true


func _build_ui() -> void:
	_panel = PanelContainer.new()
	_panel.name = "AchievementToast"
	_panel.anchor_left = 1.0
	_panel.anchor_right = 1.0
	_panel.anchor_top = 1.0
	_panel.anchor_bottom = 1.0
	_panel.offset_left = BASE_LEFT
	_panel.offset_right = BASE_RIGHT
	_panel.offset_top = -92.0
	_panel.offset_bottom = -14.0
	_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_panel.visible = false
	_panel.z_index = 60
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.1, 0.085, 0.07, 0.96)
	style.border_color = Color(0.85, 0.68, 0.36, 0.95)
	style.set_border_width_all(2)
	style.set_corner_radius_all(8)
	style.content_margin_left = 12
	style.content_margin_right = 12
	style.content_margin_top = 8
	style.content_margin_bottom = 8
	_panel.add_theme_stylebox_override("panel", style)
	_panel.gui_input.connect(_on_panel_input)
	add_child(_panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 2)
	_panel.add_child(box)
	_tag_label = Label.new()
	_tag_label.text = "新制度发现"
	_tag_label.add_theme_font_size_override("font_size", 12)
	_tag_label.add_theme_color_override("font_color", Color(1.0, 0.82, 0.42))
	box.add_child(_tag_label)
	_title_label = Label.new()
	_title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_title_label.add_theme_font_size_override("font_size", 17)
	_title_label.add_theme_color_override("font_color", Color(1.0, 0.94, 0.82))
	_title_label.clip_text = true
	box.add_child(_title_label)
	_hint_label = Label.new()
	_hint_label.text = "点击查看详情"
	_hint_label.add_theme_font_size_override("font_size", 11)
	_hint_label.add_theme_color_override("font_color", Color(0.78, 0.73, 0.63))
	box.add_child(_hint_label)
	_detail_panel = PanelContainer.new()
	_detail_panel.name = "AchievementDetailPanel"
	_detail_panel.anchor_left = 0.05
	_detail_panel.anchor_right = 0.95
	_detail_panel.anchor_top = 0.12
	_detail_panel.anchor_bottom = 0.88
	_detail_panel.offset_left = 0.0
	_detail_panel.offset_right = 0.0
	_detail_panel.offset_top = 0.0
	_detail_panel.offset_bottom = 0.0
	_detail_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_detail_panel.z_index = 80
	_detail_panel.visible = false
	var dstyle := StyleBoxFlat.new()
	dstyle.bg_color = Color(0.09, 0.08, 0.07, 0.98)
	dstyle.border_color = Color(0.85, 0.68, 0.36, 0.95)
	dstyle.set_border_width_all(2)
	dstyle.set_corner_radius_all(8)
	dstyle.content_margin_left = 18
	dstyle.content_margin_right = 18
	dstyle.content_margin_top = 14
	dstyle.content_margin_bottom = 14
	_detail_panel.add_theme_stylebox_override("panel", dstyle)
	add_child(_detail_panel)
	var dbox := VBoxContainer.new()
	dbox.add_theme_constant_override("separation", 10)
	_detail_panel.add_child(dbox)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	dbox.add_child(scroll)
	_detail_label = Label.new()
	_detail_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_detail_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_detail_label.add_theme_font_size_override("font_size", 16)
	_detail_label.add_theme_color_override("font_color", Color(0.95, 0.92, 0.85))
	_detail_label.add_theme_constant_override("line_spacing", 4)
	scroll.add_child(_detail_label)
	_detail_close = Button.new()
	_detail_close.name = "AchievementDetailClose"
	_detail_close.text = "关闭"
	_detail_close.theme_type_variation = &"HeaderButton"
	_detail_close.custom_minimum_size = Vector2(120, 46)
	_detail_close.focus_mode = Control.FOCUS_NONE
	_detail_close.pressed.connect(close_detail)
	dbox.add_child(_detail_close)


func bind(simulator: WorldSimulator) -> void:
	_sim = simulator
	_queue.clear()
	_current = {}
	_phase = "idle"
	_elapsed = 0.0
	if _panel != null:
		_panel.visible = false
		_panel.modulate.a = 1.0
		_panel.offset_left = BASE_LEFT
		_panel.offset_right = BASE_RIGHT
	if _detail_panel != null:
		_detail_panel.visible = false
	_detail_id = ""


## 拉取 AchievementSystem 中尚未展示的解锁记录并进入通知队列。
func sync(simulator: WorldSimulator) -> void:
	if simulator == null:
		return
	if simulator != _sim:
		bind(simulator)
	var sys := simulator.achievement_system()
	if sys == null:
		return
	var pending: Array = sys.take_pending_notifications()
	for rec_v in pending:
		enqueue(rec_v as Dictionary)


func enqueue(record: Dictionary) -> void:
	if record.is_empty():
		return
	if _queue.size() >= MAX_QUEUE:
		return
	_queue.append(record.duplicate(true))
	if _phase == "idle" or not _panel.visible:
		_show_next()


func queue_size() -> int:
	return _queue.size()


func current_record() -> Dictionary:
	return _current


func is_showing() -> bool:
	return _phase != "idle" and _panel != null and _panel.visible


func _show_next() -> void:
	if _queue.is_empty():
		_phase = "idle"
		_current = {}
		if _panel != null:
			_panel.visible = false
		return
	_current = _queue.pop_front()
	_phase = "enter"
	_elapsed = 0.0
	_title_label.text = str(_current.get("title", "未知制度"))
	_panel.visible = true
	_panel.modulate.a = 0.0
	_panel.offset_left = BASE_LEFT + 44.0
	_panel.offset_right = BASE_RIGHT + 44.0


func _on_panel_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
			if not _current.is_empty():
				open_detail(str(_current.get("achievement_id", "")))
			accept_event()


func open_detail(achievement_id: String) -> void:
	if _sim == null or achievement_id == "":
		return
	var sys := _sim.achievement_system()
	if sys == null:
		return
	_detail_id = achievement_id
	_detail_label.text = sys.build_detail_text(achievement_id, _sim)
	_detail_panel.visible = true


func close_detail() -> void:
	_detail_id = ""
	if _detail_panel != null:
		_detail_panel.visible = false


func detail_text() -> String:
	return _detail_label.text if _detail_label != null else ""


func _process(delta: float) -> void:
	advance(delta)


## 推进通知动画与队列（测试可直接调用）。
func advance(delta: float) -> void:
	if _phase == "idle" or _panel == null:
		return
	if _detail_panel != null and _detail_panel.visible:
		return
	_elapsed += delta
	if _phase == "enter":
		var t := clampf(_elapsed / ENTER_DURATION, 0.0, 1.0)
		var ease := 1.0 - (1.0 - t) * (1.0 - t)
		_panel.modulate.a = ease
		_panel.offset_left = BASE_LEFT + 44.0 * (1.0 - ease)
		_panel.offset_right = BASE_RIGHT + 44.0 * (1.0 - ease)
		if t >= 1.0:
			_phase = "hold"
			_elapsed = 0.0
			_panel.modulate.a = 1.0
			_panel.offset_left = BASE_LEFT
			_panel.offset_right = BASE_RIGHT
	elif _phase == "hold":
		if _elapsed >= HOLD_DURATION:
			_phase = "leave"
			_elapsed = 0.0
	elif _phase == "leave":
		var t2 := clampf(_elapsed / LEAVE_DURATION, 0.0, 1.0)
		_panel.modulate.a = 1.0 - t2
		if t2 >= 1.0:
			_panel.visible = false
			_phase = "idle"
			_show_next()
