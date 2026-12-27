extends Control
## 新游戏开场叙事弹窗：以书页式排版呈现「爱、家人与时光延续」的序言，点击按钮后进入世界。

signal finished

const TITLE_FONT_PATH := "res://assets/fonts/CormorantGaramond-Variable.ttf"
const GOLD := Color(0.949, 0.796, 0.518)
const CREAM := Color(0.965, 0.929, 0.851)
const WARM_SOFT := Color(0.847, 0.784, 0.663)

@onready var _dim: ColorRect = $Dim
@onready var _card: PanelContainer = $Center/Card
@onready var _wordmark: Label = $Center/Card/Margin/VBox/Wordmark
@onready var _lead: Label = $Center/Card/Margin/VBox/Lead
@onready var _body: Label = $Center/Card/Margin/VBox/Body
@onready var _theme_line: Label = $Center/Card/Margin/VBox/ThemeLine
@onready var _closing: Label = $Center/Card/Margin/VBox/Closing
@onready var _start_button: Button = %IntroStartButton

var _tween: Tween = null


func _ready() -> void:
	UiTheme.apply(self)
	_apply_styles()
	_start_button.pressed.connect(_on_start_pressed)
	visible = false
	modulate.a = 0.0


func _apply_styles() -> void:
	# 主标题小字：与主页 KINTHREAD 同源字体，保持品牌一致
	var base: FontFile = load(TITLE_FONT_PATH)
	if base != null:
		var word_font := FontVariation.new()
		word_font.base_font = base
		word_font.variation_opentype = {"wght": 560}
		word_font.spacing_glyph = 7
		_wordmark.add_theme_font_override("font", word_font)
	# 中文正文采用宋体/衬线优先，突出书页与时光感；缺失时回退到系统字体
	var serif := SystemFont.new()
	serif.font_names = PackedStringArray([
		"Noto Serif SC", "Source Han Serif SC", "Songti SC", "STSong", "SimSun", "serif",
	])
	serif.allow_system_fallback = true
	serif.font_weight = 400
	for label in [_lead, _body, _theme_line, _closing]:
		(label as Label).add_theme_font_override("font", serif)
	_lead.add_theme_font_size_override("font_size", 28)
	_lead.add_theme_color_override("font_color", GOLD)
	_body.add_theme_font_size_override("font_size", 22)
	_body.add_theme_color_override("font_color", Color(0.914, 0.875, 0.796, 0.96))
	_theme_line.add_theme_font_size_override("font_size", 24)
	_theme_line.add_theme_color_override("font_color", CREAM)
	_closing.add_theme_font_size_override("font_size", 23)
	_closing.add_theme_color_override("font_color", GOLD)
	# 深色书封卡片：暗暖底 + 细金边 + 柔和阴影
	var card_sb := StyleBoxFlat.new()
	card_sb.bg_color = Color(0.095, 0.079, 0.063, 0.955)
	card_sb.border_color = Color(0.72, 0.55, 0.32, 0.72)
	card_sb.set_border_width_all(1)
	card_sb.set_corner_radius_all(4)
	card_sb.shadow_color = Color(0, 0, 0, 0.55)
	card_sb.shadow_size = 28
	_card.add_theme_stylebox_override("panel", card_sb)
	# 按钮：暖金主操作
	var normal := StyleBoxFlat.new()
	normal.bg_color = Color(0.62, 0.43, 0.22, 0.96)
	normal.border_color = Color(0.96, 0.80, 0.48, 0.95)
	normal.set_border_width_all(1)
	normal.set_corner_radius_all(5)
	normal.content_margin_left = 44
	normal.content_margin_right = 44
	normal.content_margin_top = 12
	normal.content_margin_bottom = 12
	var hover := normal.duplicate()
	hover.bg_color = Color(0.75, 0.53, 0.28, 0.98)
	hover.border_color = Color(1.0, 0.89, 0.63, 1.0)
	var pressed := hover.duplicate()
	pressed.bg_color = Color(0.48, 0.33, 0.17, 0.98)
	_start_button.add_theme_stylebox_override("normal", normal)
	_start_button.add_theme_stylebox_override("hover", hover)
	_start_button.add_theme_stylebox_override("pressed", pressed)
	_start_button.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	_start_button.add_theme_color_override("font_color", Color(0.99, 0.95, 0.86))
	_start_button.add_theme_color_override("font_hover_color", Color(1.0, 0.97, 0.90))
	_start_button.add_theme_color_override("font_pressed_color", Color(1.0, 0.94, 0.82))
	_start_button.add_theme_font_size_override("font_size", 24)
	_start_button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND


func open() -> void:
	visible = true
	mouse_filter = Control.MOUSE_FILTER_STOP
	modulate.a = 0.0
	# 以卡片中心为轴做轻微放大淡入，不修改容器布局位置，避免居中偏移
	_card.pivot_offset = _card.size * 0.5
	_card.scale = Vector2(0.985, 0.985)
	if _tween != null and _tween.is_valid():
		_tween.kill()
	_tween = create_tween().set_parallel(true)
	_tween.tween_property(self, "modulate:a", 1.0, 0.38).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	_tween.tween_property(_card, "scale", Vector2.ONE, 0.42).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)


func close() -> void:
	if _tween != null and _tween.is_valid():
		_tween.kill()
	visible = false


func _on_start_pressed() -> void:
	close()
	finished.emit()
