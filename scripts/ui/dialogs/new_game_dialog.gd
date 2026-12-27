extends Control
## 创建新世界对话框：用滑块自定义部落/氏族/初始人口、地图大小、地形比例与自然资源。

signal confirmed(environment_id: String, seed_value: int, evolution_mode: String)

const ENV_ID := "custom"
## 四种婚姻形式：默认只勾选一夫一妻制；群婚制需要婚姻集团实体，当前已接入集团记录与谱系框选，
## 但尚未接入两两配对模拟，界面明确标注。
const MARRIAGE_FORMS := [
	{"id": "monogamy", "label": "一夫一妻制", "default": true},
	{"id": "polygyny", "label": "一夫多妻制", "default": false},
	{"id": "polyandry", "label": "一妻多夫制", "default": false},
	{"id": "group_marriage", "label": "群婚制", "default": false},
]
const SLIDER_DEFS := [
	{"group": "org", "key": "tribes", "label": "部落数量", "min": 1, "max": 4, "step": 1, "value": 2, "fmt": "%d 个"},
	{"group": "org", "key": "clans", "label": "氏族数量", "min": 1, "max": 8, "step": 1, "value": 4, "fmt": "%d 个"},
	{"group": "org", "key": "clan_population", "label": "每个氏族初始人数", "min": 2, "max": 10, "step": 1, "value": 5, "fmt": "%d 人"},
	{"group": "world", "key": "map_size", "label": "地图大小", "min": 48, "max": 128, "step": 4, "value": 64, "fmt": "%d × %d 格"},
	{"group": "world", "key": "forest_fraction", "label": "森林比例", "min": 0, "max": 70, "step": 1, "value": 38, "fmt": "%d%%", "scale": 0.01},
	{"group": "world", "key": "mountain_fraction", "label": "山地比例", "min": 0, "max": 35, "step": 1, "value": 5, "fmt": "%d%%", "scale": 0.01},
	{"group": "world", "key": "river_fraction", "label": "河流比例", "min": 0, "max": 15, "step": 1, "value": 4, "fmt": "%d%%", "scale": 0.01},
	{"group": "world", "key": "ocean_fraction", "label": "海洋比例", "min": 0, "max": 60, "step": 1, "value": 0, "fmt": "%d%%", "scale": 0.01},
	{"group": "res", "key": "food_multiplier", "label": "食物丰度", "min": 0.4, "max": 2.0, "step": 0.05, "value": 1.3, "fmt": "%.2f×"},
	{"group": "res", "key": "wood_multiplier", "label": "木材丰度", "min": 0.3, "max": 2.0, "step": 0.05, "value": 1.2, "fmt": "%.2f×"},
	{"group": "res", "key": "fertility_multiplier", "label": "土地肥力", "min": 0.5, "max": 2.0, "step": 0.05, "value": 1.15, "fmt": "%.2f×"},
]

@onready var _org_options: VBoxContainer = %OrgOptions
@onready var _world_options: VBoxContainer = %WorldOptions
@onready var _resource_options: VBoxContainer = %ResourceOptions
@onready var _marriage_forms_box: HBoxContainer = %MarriageForms
@onready var _marriage_hint: Label = %MarriageHint
@onready var _seed_input: LineEdit = %SeedInput
@onready var _hint_label: Label = %HintLabel
@onready var _error_label: Label = %ErrorLabel
@onready var _tutorial_check: CheckBox = %TutorialCheck
@onready var _cancel_button: Button = %CancelButton
@onready var _confirm_button: Button = %ConfirmButton

var _selected_mode: String = "normal"
var _mode_buttons: Dictionary = {}
var _sliders: Dictionary = {}
var _value_labels: Dictionary = {}
var _defs: Dictionary = {}
var _marriage_checkboxes: Dictionary = {}


func _ready() -> void:
	UiTheme.apply(self)
	_cancel_button.pressed.connect(hide)
	_confirm_button.pressed.connect(_on_confirm)
	_seed_input.text_changed.connect(_on_seed_changed)
	_seed_input.text_submitted.connect(_on_seed_submitted)
	for btn in [_cancel_button, _confirm_button]:
		btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_build_sliders()
	_build_mode_selector()
	_build_marriage_forms()
	hide()


func _build_sliders() -> void:
	for def_v in SLIDER_DEFS:
		var def: Dictionary = def_v
		var key := str(def["key"])
		_defs[key] = def
		var parent: VBoxContainer = _org_options
		if str(def["group"]) == "world":
			parent = _world_options
		elif str(def["group"]) == "res":
			parent = _resource_options
		var row := VBoxContainer.new()
		row.name = "Row_%s" % key
		row.add_theme_constant_override("separation", 0)
		parent.add_child(row)
		var header := HBoxContainer.new()
		header.add_theme_constant_override("separation", 8)
		row.add_child(header)
		var label := Label.new()
		label.text = str(def["label"])
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		label.add_theme_font_size_override("font_size", 17)
		label.add_theme_color_override("font_color", UiTheme.COLOR_INK)
		header.add_child(label)
		var value_label := Label.new()
		value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		value_label.add_theme_font_size_override("font_size", 17)
		value_label.add_theme_color_override("font_color", UiTheme.COLOR_ACCENT)
		header.add_child(value_label)
		_value_labels[key] = value_label
		var slider := HSlider.new()
		slider.name = "Slider_%s" % key
		slider.min_value = float(def["min"])
		slider.max_value = float(def["max"])
		slider.step = float(def["step"])
		slider.value = float(def["value"])
		slider.custom_minimum_size = Vector2(0, 26)
		slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		slider.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		slider.value_changed.connect(_on_slider_changed.bind(key))
		row.add_child(slider)
		_sliders[key] = slider
		_update_slider_label(key)


func _update_slider_label(key: String) -> void:
	var slider: HSlider = _sliders[key]
	var def: Dictionary = _defs[key]
	var fmt := str(def.get("fmt", "%d"))
	var v := float(slider.value)
	if fmt == "%d × %d 格":
		var n := int(round(v))
		var h := maxi(int(round(float(n) * 9.0 / 16.0)), 18)
		(_value_labels[key] as Label).text = fmt % [n, h]
	elif fmt.contains("%d"):
		(_value_labels[key] as Label).text = fmt % int(round(v))
	else:
		(_value_labels[key] as Label).text = fmt % v


func _on_slider_changed(value: float, key: String) -> void:
	_update_slider_label(key)
	# 部落数量不能超过氏族数量
	if key == "tribes":
		var clans_slider: HSlider = _sliders["clans"]
		if int(round(clans_slider.value)) < int(round(value)):
			clans_slider.value = int(round(value))
	elif key == "clans":
		var tribes_slider: HSlider = _sliders["tribes"]
		if int(round(tribes_slider.value)) > int(round(value)):
			tribes_slider.value = int(round(value))
	_error_label.visible = false


func _build_mode_selector() -> void:
	var label := Label.new()
	label.name = "ModeLabel"
	label.text = "演化模式"
	label.theme_type_variation = &"SectionLabel"
	label.add_theme_font_size_override("font_size", 21)
	_org_options.add_child(label)
	var box := HBoxContainer.new()
	box.name = "ModeButtons"
	box.add_theme_constant_override("separation", 8)
	_org_options.add_child(box)
	for mode_id in DataManager.get_evolution_profile_ids():
		var button := Button.new()
		button.custom_minimum_size = Vector2(0, 44)
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.add_theme_font_size_override("font_size", 17)
		button.text = DataManager.get_evolution_profile_label(mode_id)
		button.theme_type_variation = &"ChoiceButton"
		button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		button.pressed.connect(_on_mode_pressed.bind(mode_id))
		box.add_child(button)
		_mode_buttons[mode_id] = button


func _build_marriage_forms() -> void:
	for form_v in MARRIAGE_FORMS:
		var form: Dictionary = form_v
		var form_id := str(form["id"])
		var check := CheckBox.new()
		check.name = "MarriageForm_%s" % form_id
		check.text = str(form["label"])
		check.button_pressed = bool(form["default"])
		check.add_theme_font_size_override("font_size", 18)
		check.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		check.toggled.connect(_on_marriage_form_toggled.bind(form_id))
		_marriage_forms_box.add_child(check)
		_marriage_checkboxes[form_id] = check


func _on_marriage_form_toggled(pressed: bool, form_id: String) -> void:
	if pressed:
		_marriage_hint.visible = false
		_error_label.visible = false
		return
	var any_checked := false
	for id in _marriage_checkboxes.keys():
		if (_marriage_checkboxes[id] as CheckBox).button_pressed:
			any_checked = true
			break
	if not any_checked:
		# 至少保留一种婚姻形式：撤销本次取消操作并提示
		var cb: CheckBox = _marriage_checkboxes[form_id]
		cb.set_pressed_no_signal(true)
		_marriage_hint.text = "至少需要保留一种婚姻形式。"
		_marriage_hint.visible = true


func get_selected_marriage_forms() -> Array:
	var out: Array = []
	for form_v in MARRIAGE_FORMS:
		var form_id := str((form_v as Dictionary)["id"])
		var cb: CheckBox = _marriage_checkboxes.get(form_id, null)
		if cb != null and cb.button_pressed:
			out.append(form_id)
	if out.is_empty():
		out.append("monogamy")
	return out


func _on_mode_pressed(mode_id: String) -> void:
	_selected_mode = mode_id
	_update_mode_buttons()


func _update_mode_buttons() -> void:
	for id in _mode_buttons.keys():
		var button: Button = _mode_buttons[id]
		button.theme_type_variation = &"ChoiceButtonSelected" if str(id) == _selected_mode else &"ChoiceButton"


func open() -> void:
	_seed_input.text = ""
	_error_label.text = ""
	_error_label.visible = false
	_selected_mode = DataManager.get_default_evolution_mode()
	_update_mode_buttons()
	_marriage_hint.visible = false
	_tutorial_check.set_pressed_no_signal(true)
	for form_v in MARRIAGE_FORMS:
		var form: Dictionary = form_v
		var form_id := str(form["id"])
		var cb: CheckBox = _marriage_checkboxes.get(form_id, null)
		if cb != null:
			cb.set_pressed_no_signal(bool(form["default"]))
	for def_v in SLIDER_DEFS:
		var def: Dictionary = def_v
		var key := str(def["key"])
		(_sliders[key] as HSlider).set_value_no_signal(float(def["value"]))
		_update_slider_label(key)
	_update_seed_hint()
	show()


func show_error(message: String) -> void:
	_error_label.text = message
	_error_label.visible = true


func get_world_options() -> Dictionary:
	var out: Dictionary = {}
	for def_v in SLIDER_DEFS:
		var def: Dictionary = def_v
		var key := str(def["key"])
		var raw := float((_sliders[key] as HSlider).value)
		if def.has("scale"):
			out[key] = raw * float(def["scale"])
		elif str(def.get("fmt", "%d")).contains("%d"):
			out[key] = int(round(raw))
		else:
			out[key] = raw
	if int(out.get("tribes", 0)) > int(out.get("clans", 0)):
		out["tribes"] = int(out.get("clans", 1))
	out["allowed_marriage_forms"] = get_selected_marriage_forms()
	out["tutorial"] = _tutorial_check.button_pressed
	return out


func _on_seed_changed(_new_text: String) -> void:
	_update_seed_hint()
	_error_label.visible = false


func _on_seed_submitted(_text: String) -> void:
	_on_confirm()


func _parse_seed() -> Dictionary:
	var text := _seed_input.text.strip_edges()
	if text == "":
		return {"ok": true, "value": GameManager.RANDOM_SEED, "message": ""}
	if not text.is_valid_int():
		return {"ok": false, "value": -1, "message": "种子需为 0 到 %d 的整数。" % RngService.MAX_SEED}
	var value := int(text)
	if value < 0 or value > RngService.MAX_SEED:
		return {"ok": false, "value": -1, "message": "种子需在 0 到 %d 之间。" % RngService.MAX_SEED}
	return {"ok": true, "value": value, "message": ""}


func _update_seed_hint() -> void:
	var parsed := _parse_seed()
	var message := str(parsed["message"])
	_hint_label.text = message
	_hint_label.visible = message != ""
	_hint_label.add_theme_color_override("font_color", UiTheme.COLOR_INK_SOFT if parsed["ok"] else UiTheme.COLOR_ACCENT)


func _on_confirm() -> void:
	if get_selected_marriage_forms().is_empty():
		_marriage_hint.visible = true
		return
	var parsed := _parse_seed()
	if not parsed["ok"]:
		show_error(str(parsed["message"]))
		return
	confirmed.emit(ENV_ID, int(parsed["value"]), _selected_mode)
