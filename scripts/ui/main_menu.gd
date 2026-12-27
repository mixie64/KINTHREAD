extends Control
## 主菜单：创建新世界、读取存档、退出游戏。

const GAME_SCENE_PATH := "res://scenes/world_scene.tscn"
const TITLE_FONT_PATH := "res://assets/fonts/CormorantGaramond-Variable.ttf"

@onready var _title: Label = %Title
@onready var _title_shadow: Label = %TitleShadow
@onready var _subtitle: Label = %Subtitle
@onready var _new_game_button: Button = %NewGameButton
@onready var _load_game_button: Button = %LoadGameButton
@onready var _quit_button: Button = %QuitButton
@onready var _version_label: Label = %VersionLabel
@onready var _new_game_dialog: Control = %NewGameDialog
@onready var _load_dialog: Control = %LoadGameDialog
@onready var _intro_overlay: Control = %IntroOverlay


func _ready() -> void:
	UiTheme.apply(self)
	_style_logo()
	var version := str(DataManager.get_game_value("version", "0.1.0"))
	_version_label.text = "v%s" % version
	_style_menu_button(_new_game_button, 26, true, false)
	_style_menu_button(_load_game_button, 22, false, false)
	_style_menu_button(_quit_button, 18, false, true)
	for btn in [_new_game_button, _load_game_button, _quit_button]:
		(btn as Button).mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_new_game_button.pressed.connect(_on_new_game_pressed)
	_load_game_button.pressed.connect(_on_load_game_pressed)
	_quit_button.pressed.connect(_on_quit_pressed)
	_new_game_dialog.confirmed.connect(_on_new_game_confirmed)
	_load_dialog.slot_chosen.connect(_on_load_slot_chosen)
	_intro_overlay.finished.connect(_on_intro_finished)


## 主标题与副标题字体：古典衬线 Cormorant Garamond，主标题加重并拉开字距，副标题轻量克制。
func _style_logo() -> void:
	var base: FontFile = load(TITLE_FONT_PATH)
	if base == null:
		return
	var title_font := FontVariation.new()
	title_font.base_font = base
	title_font.variation_opentype = {"wght": 700}
	# 在最高字重基础上进一步加粗，并横向拉宽字形，让 KINTHREAD 更宽更厚重
	title_font.variation_embolden = 0.9
	title_font.variation_transform = Transform2D(Vector2(1.16, 0.0), Vector2(0.0, 1.0), Vector2.ZERO)
	title_font.spacing_glyph = 8
	_title.add_theme_font_override("font", title_font)
	_title_shadow.add_theme_font_override("font", title_font)
	var subtitle_font := FontVariation.new()
	subtitle_font.base_font = base
	subtitle_font.variation_opentype = {"wght": 560}
	subtitle_font.variation_embolden = 0.25
	subtitle_font.spacing_glyph = 5
	_subtitle.add_theme_font_override("font", subtitle_font)
	# 阴影与主标题保持相同宽度与字距
	_title_shadow.text = _title.text


## 主菜单深色半透明按钮：主操作金色强调，次操作青铜描边，退出为低干扰幽灵按钮。
func _style_menu_button(btn: Button, font_size: int, primary: bool, ghost: bool) -> void:
	var normal := StyleBoxFlat.new()
	if primary:
		normal.bg_color = Color(0.62, 0.43, 0.22, 0.95)
		normal.border_color = Color(0.96, 0.80, 0.48, 0.95)
	elif ghost:
		normal.bg_color = Color(0.08, 0.07, 0.06, 0.35)
		normal.border_color = Color(0.42, 0.37, 0.30, 0.55)
	else:
		normal.bg_color = Color(0.10, 0.085, 0.07, 0.82)
		normal.border_color = Color(0.55, 0.44, 0.28, 0.85)
	normal.set_border_width_all(1)
	normal.set_corner_radius_all(6)
	normal.content_margin_left = 26
	normal.content_margin_right = 26
	normal.shadow_color = Color(0, 0, 0, 0.35)
	normal.shadow_size = 8
	var hover := normal.duplicate()
	if primary:
		hover.bg_color = Color(0.74, 0.52, 0.27, 0.98)
		hover.border_color = Color(1.0, 0.88, 0.60, 1.0)
	elif ghost:
		hover.bg_color = Color(0.16, 0.13, 0.10, 0.75)
		hover.border_color = Color(0.62, 0.52, 0.38, 0.85)
	else:
		hover.bg_color = Color(0.18, 0.145, 0.105, 0.95)
		hover.border_color = Color(0.85, 0.68, 0.38, 1.0)
	var pressed := hover.duplicate()
	pressed.bg_color = Color(0.46, 0.32, 0.17, 0.98) if primary else Color(0.12, 0.10, 0.08, 0.95)
	btn.add_theme_stylebox_override("normal", normal)
	btn.add_theme_stylebox_override("hover", hover)
	btn.add_theme_stylebox_override("pressed", pressed)
	btn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	btn.add_theme_font_size_override("font_size", font_size)
	btn.add_theme_color_override("font_color", Color(0.99, 0.95, 0.86) if primary else Color(0.90, 0.85, 0.76))
	btn.add_theme_color_override("font_hover_color", Color(1.0, 0.97, 0.90))
	btn.add_theme_color_override("font_pressed_color", Color(1.0, 0.94, 0.82))


func _on_new_game_pressed() -> void:
	# 延迟到本次点击事件处理完成后再打开，避免同一次点击穿透到对话框里的控件
	_new_game_dialog.call_deferred("open")


func _on_load_game_pressed() -> void:
	_load_dialog.call_deferred("open", SlotDialog.MODE_LOAD)


func _on_new_game_confirmed(environment_id: String, seed_value: int, evolution_mode: String) -> void:
	var options: Dictionary = _new_game_dialog.call("get_world_options")
	var result: Dictionary = GameManager.new_game(environment_id, seed_value, evolution_mode, options)
	if not result.get("ok", false):
		_new_game_dialog.show_error(str(result.get("error", "创建新游戏失败")))
		return
	_new_game_dialog.hide()
	# 新世界创建完成后先呈现开场叙事弹窗，玩家确认后再进入世界
	_intro_overlay.call("open")


func _on_intro_finished() -> void:
	get_tree().change_scene_to_file(GAME_SCENE_PATH)


func _on_load_slot_chosen(slot: int, _mode: int) -> void:
	var result: Dictionary = GameManager.load_game_from_slot(slot)
	if not result.get("ok", false):
		_load_dialog.show_error(str(result.get("error", "读取存档失败")))
		return
	_load_dialog.hide()
	get_tree().change_scene_to_file(GAME_SCENE_PATH)


func _on_quit_pressed() -> void:
	get_tree().quit()
