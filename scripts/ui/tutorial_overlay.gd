class_name TutorialOverlay
extends Control
## 新手指引遮罩：高亮当前要介绍的界面区域，其余部分蒙黑，并在目标旁显示说明卡片。
## 步骤由世界场景传入：{"title": String, "body": String, "targets": Array[Control]} 或 {"rect_provider": Callable}。

signal finished
signal skipped

const DIM_COLOR := Color(0.03, 0.025, 0.02, 0.78)
const GOLD := Color(0.96, 0.82, 0.52)
const CREAM := Color(0.965, 0.933, 0.863)
const CARD_WIDTH := 480.0

var _steps: Array = []
var _index: int = 0
var _hole: Rect2 = Rect2()
var _card: PanelContainer = null
var _step_label: Label = null
var _title_label: Label = null
var _body_label: Label = null
var _prev_button: Button = null
var _next_button: Button = null
var _skip_button: Button = null
var _spot_style: StyleBoxFlat = null
var _tween: Tween = null


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	theme = UiTheme.get_theme()
	_spot_style = StyleBoxFlat.new()
	_spot_style.bg_color = Color(1.0, 0.9, 0.6, 0.035)
	_spot_style.border_color = Color(0.96, 0.82, 0.52, 0.95)
	_spot_style.set_border_width_all(2)
	_spot_style.set_corner_radius_all(10)
	_spot_style.shadow_color = Color(0.96, 0.80, 0.45, 0.30)
	_spot_style.shadow_size = 16
	_build_card()
	visible = false
	set_process(false)


func _build_card() -> void:
	_card = PanelContainer.new()
	_card.name = "TutorialCard"
	_card.custom_minimum_size = Vector2(CARD_WIDTH, 0)
	_card.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_card)
	var card_sb := StyleBoxFlat.new()
	card_sb.bg_color = Color(0.095, 0.079, 0.063, 0.97)
	card_sb.border_color = Color(0.78, 0.60, 0.34, 0.85)
	card_sb.set_border_width_all(1)
	card_sb.set_corner_radius_all(8)
	card_sb.shadow_color = Color(0, 0, 0, 0.55)
	card_sb.shadow_size = 20
	_card.add_theme_stylebox_override("panel", card_sb)
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 26)
	margin.add_theme_constant_override("margin_right", 26)
	margin.add_theme_constant_override("margin_top", 18)
	margin.add_theme_constant_override("margin_bottom", 18)
	_card.add_child(margin)
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 10)
	margin.add_child(vbox)

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 8)
	vbox.add_child(header)
	_step_label = Label.new()
	_step_label.name = "StepLabel"
	_step_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_step_label.add_theme_font_size_override("font_size", 15)
	_step_label.add_theme_color_override("font_color", Color(0.80, 0.68, 0.46, 0.95))
	header.add_child(_step_label)
	_skip_button = Button.new()
	_skip_button.name = "SkipButton"
	_skip_button.text = "跳过指引"
	_skip_button.focus_mode = Control.FOCUS_NONE
	_skip_button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_skip_button.add_theme_font_size_override("font_size", 15)
	_style_ghost_button(_skip_button)
	_skip_button.pressed.connect(_on_skip_pressed)
	header.add_child(_skip_button)

	_title_label = Label.new()
	_title_label.name = "TitleLabel"
	_title_label.add_theme_font_size_override("font_size", 27)
	_title_label.add_theme_color_override("font_color", GOLD)
	vbox.add_child(_title_label)

	_body_label = Label.new()
	_body_label.name = "BodyLabel"
	_body_label.custom_minimum_size = Vector2(CARD_WIDTH - 52.0, 0)
	_body_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_body_label.add_theme_font_size_override("font_size", 19)
	_body_label.add_theme_color_override("font_color", Color(0.92, 0.885, 0.81, 0.96))
	_body_label.add_theme_constant_override("line_spacing", 6)
	vbox.add_child(_body_label)

	var footer := HBoxContainer.new()
	footer.add_theme_constant_override("separation", 10)
	vbox.add_child(footer)
	_prev_button = Button.new()
	_prev_button.name = "PrevButton"
	_prev_button.text = "上一步"
	_prev_button.custom_minimum_size = Vector2(112, 44)
	_prev_button.focus_mode = Control.FOCUS_NONE
	_prev_button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_prev_button.add_theme_font_size_override("font_size", 19)
	_style_secondary_button(_prev_button)
	_prev_button.pressed.connect(_on_prev_pressed)
	footer.add_child(_prev_button)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	footer.add_child(spacer)
	_next_button = Button.new()
	_next_button.name = "NextButton"
	_next_button.text = "下一步"
	_next_button.custom_minimum_size = Vector2(136, 44)
	_next_button.focus_mode = Control.FOCUS_NONE
	_next_button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_next_button.add_theme_font_size_override("font_size", 20)
	_style_primary_button(_next_button)
	_next_button.pressed.connect(_on_next_pressed)
	footer.add_child(_next_button)


func _style_primary_button(btn: Button) -> void:
	var normal := StyleBoxFlat.new()
	normal.bg_color = Color(0.62, 0.43, 0.22, 0.96)
	normal.border_color = Color(0.96, 0.80, 0.48, 0.95)
	normal.set_border_width_all(1)
	normal.set_corner_radius_all(5)
	var hover := normal.duplicate()
	hover.bg_color = Color(0.75, 0.53, 0.28, 0.98)
	hover.border_color = Color(1.0, 0.89, 0.63, 1.0)
	var pressed := hover.duplicate()
	pressed.bg_color = Color(0.48, 0.33, 0.17, 0.98)
	btn.add_theme_stylebox_override("normal", normal)
	btn.add_theme_stylebox_override("hover", hover)
	btn.add_theme_stylebox_override("pressed", pressed)
	btn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	btn.add_theme_color_override("font_color", Color(0.99, 0.95, 0.86))
	btn.add_theme_color_override("font_hover_color", Color(1.0, 0.97, 0.90))
	btn.add_theme_color_override("font_pressed_color", Color(1.0, 0.94, 0.82))


func _style_secondary_button(btn: Button) -> void:
	var normal := StyleBoxFlat.new()
	normal.bg_color = Color(0.15, 0.125, 0.10, 0.92)
	normal.border_color = Color(0.62, 0.51, 0.34, 0.80)
	normal.set_border_width_all(1)
	normal.set_corner_radius_all(5)
	var hover := normal.duplicate()
	hover.bg_color = Color(0.22, 0.185, 0.145, 0.96)
	hover.border_color = Color(0.88, 0.72, 0.44, 0.95)
	var disabled := normal.duplicate()
	disabled.bg_color = Color(0.12, 0.105, 0.09, 0.55)
	disabled.border_color = Color(0.40, 0.35, 0.28, 0.45)
	btn.add_theme_stylebox_override("normal", normal)
	btn.add_theme_stylebox_override("hover", hover)
	btn.add_theme_stylebox_override("pressed", hover)
	btn.add_theme_stylebox_override("disabled", disabled)
	btn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	btn.add_theme_color_override("font_color", Color(0.92, 0.87, 0.78))
	btn.add_theme_color_override("font_hover_color", Color(1.0, 0.95, 0.86))
	btn.add_theme_color_override("font_disabled_color", Color(0.62, 0.56, 0.46, 0.55))


func _style_ghost_button(btn: Button) -> void:
	var empty := StyleBoxEmpty.new()
	for sb_name in ["normal", "hover", "pressed", "focus"]:
		btn.add_theme_stylebox_override(sb_name, empty)
	btn.add_theme_color_override("font_color", Color(0.78, 0.70, 0.58, 0.85))
	btn.add_theme_color_override("font_hover_color", Color(1.0, 0.90, 0.70, 1.0))
	btn.add_theme_color_override("font_pressed_color", Color(0.96, 0.82, 0.52, 1.0))


func open(steps: Array) -> void:
	if steps.is_empty():
		return
	_steps = steps
	_index = 0
	visible = true
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_process(true)
	_apply_step()
	modulate.a = 0.0
	if _tween != null and _tween.is_valid():
		_tween.kill()
	_tween = create_tween()
	_tween.tween_property(self, "modulate:a", 1.0, 0.25).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)


func is_open() -> bool:
	return visible


func current_step_index() -> int:
	return _index


func step_count() -> int:
	return _steps.size()


func _apply_step() -> void:
	if _steps.is_empty():
		return
	var step: Dictionary = _steps[_index]
	_step_label.text = "新手指引 · %d / %d" % [_index + 1, _steps.size()]
	_title_label.text = str(step.get("title", ""))
	_body_label.text = str(step.get("body", ""))
	_prev_button.disabled = _index <= 0
	_next_button.text = "完成" if _index >= _steps.size() - 1 else "下一步"
	_hole = Rect2()
	_update_geometry(true)


func _on_prev_pressed() -> void:
	if _index <= 0:
		return
	_index -= 1
	_apply_step()


func _on_next_pressed() -> void:
	if _index >= _steps.size() - 1:
		_finish()
		return
	_index += 1
	_apply_step()


func _on_skip_pressed() -> void:
	skipped.emit()
	_finish()


func dismiss() -> void:
	if _tween != null and _tween.is_valid():
		_tween.kill()
	modulate.a = 1.0
	visible = false
	set_process(false)


func _finish() -> void:
	dismiss()
	finished.emit()


func _process(_delta: float) -> void:
	if not visible:
		return
	_update_geometry(false)


func _viewport_size() -> Vector2:
	if size.x > 0.0 and size.y > 0.0:
		return size
	return get_viewport_rect().size


func _resolve_hole() -> Rect2:
	if _steps.is_empty():
		return Rect2()
	var step: Dictionary = _steps[_index]
	if step.has("rect_provider"):
		var provider: Variant = step["rect_provider"]
		if provider is Callable:
			var result: Variant = (provider as Callable).call()
			if result is Rect2:
				return (result as Rect2).grow(6.0)
	var rect := Rect2()
	var first := true
	var targets: Variant = step.get("targets", [])
	if targets is Array:
		for node_v in (targets as Array):
			var c: Control = node_v
			if c == null or not is_instance_valid(c) or not c.is_visible_in_tree():
				continue
			var r := c.get_global_rect()
			if first:
				rect = r
				first = false
			else:
				rect = rect.merge(r)
	if first:
		return Rect2()
	return rect.grow(6.0)


func _update_geometry(force: bool) -> void:
	var new_hole := _resolve_hole()
	if force or new_hole != _hole:
		_hole = new_hole
		queue_redraw()
	if _card == null:
		return
	var vp := _viewport_size()
	var min_size := _card.get_combined_minimum_size()
	var card_w := maxf(min_size.x, CARD_WIDTH)
	var card_h := min_size.y
	_card.size = Vector2(card_w, card_h)
	var x := 16.0
	var y := 16.0
	if _hole.size.x > 0.0 and _hole.size.y > 0.0:
		var gap := 18.0
		x = clampf(_hole.get_center().x - card_w * 0.5, 16.0, maxf(16.0, vp.x - card_w - 16.0))
		y = _hole.end.y + gap
		if y + card_h > vp.y - 16.0:
			y = _hole.position.y - card_h - gap
		if y < 16.0:
			# 目标占据大半屏幕时（如世界全景），卡片停靠在底部中央
			y = clampf(vp.y - card_h - 28.0, 16.0, maxf(16.0, vp.y - card_h - 16.0))
			x = clampf(vp.x * 0.5 - card_w * 0.5, 16.0, maxf(16.0, vp.x - card_w - 16.0))
	else:
		x = clampf(vp.x * 0.5 - card_w * 0.5, 16.0, maxf(16.0, vp.x - card_w - 16.0))
		y = clampf(vp.y * 0.5 - card_h * 0.5, 16.0, maxf(16.0, vp.y - card_h - 16.0))
	_card.position = Vector2(x, y)


func _draw() -> void:
	if not visible:
		return
	var vp := _viewport_size()
	var h := _hole
	if h.size.x <= 0.0 or h.size.y <= 0.0:
		draw_rect(Rect2(Vector2.ZERO, vp), DIM_COLOR, true)
		return
	# 目标之外的四块蒙黑区域
	var top_h := maxf(h.position.y, 0.0)
	draw_rect(Rect2(0.0, 0.0, vp.x, top_h), DIM_COLOR, true)
	var bottom_y := maxf(h.end.y, 0.0)
	draw_rect(Rect2(0.0, bottom_y, vp.x, maxf(vp.y - bottom_y, 0.0)), DIM_COLOR, true)
	var mid_y := maxf(h.position.y, 0.0)
	var mid_h := minf(h.end.y, vp.y) - mid_y
	if mid_h > 0.0:
		var left_w := maxf(h.position.x, 0.0)
		draw_rect(Rect2(0.0, mid_y, left_w, mid_h), DIM_COLOR, true)
		var right_x := maxf(h.end.x, 0.0)
		draw_rect(Rect2(right_x, mid_y, maxf(vp.x - right_x, 0.0), mid_h), DIM_COLOR, true)
	# 高亮区域金边与柔光
	draw_style_box(_spot_style, h)
