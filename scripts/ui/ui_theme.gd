class_name UiTheme
extends RefCounted
## 统一的界面主题（羊皮纸与朱砂色系）。所有页面通过 UiTheme.apply(self) 应用。

const COLOR_BG := Color("efe3ca")
const COLOR_PANEL := Color("fbf4e4")
const COLOR_PANEL_ALT := Color("e6d6b8")
const COLOR_INK := Color("2b2118")
const COLOR_INK_SOFT := Color("6b5b4a")
const COLOR_ACCENT := Color("9c3d2e")
const COLOR_ACCENT_LIGHT := Color("b3503d")
const COLOR_ACCENT_DARK := Color("7c2e22")
const COLOR_GOLD := Color("a9793a")
const COLOR_TEAL := Color("3f6f73")
const COLOR_LINE := Color("c9b48f")
const COLOR_HEADER_BG := Color("2f2a24")
const COLOR_HEADER_TEXT := Color("f6ecd8")
const COLOR_HEADER_SOFT := Color("cdbfa5")

static var _cached: Theme = null


static func get_theme() -> Theme:
	if _cached == null:
		_cached = _build()
	return _cached


static func apply(root: Control) -> void:
	root.theme = get_theme()


static func _build() -> Theme:
	var theme := Theme.new()
	var font := SystemFont.new()
	font.font_names = PackedStringArray([
		"Noto Sans SC", "Noto Sans CJK SC", "Microsoft YaHei",
		"PingFang SC", "Source Han Sans SC", "sans-serif",
	])
	font.allow_system_fallback = true
	font.font_weight = 500
	theme.default_font = font
	theme.default_font_size = 28

	theme.set_color("font_color", "Label", COLOR_INK)

	# 按钮
	_configure_button(theme, "Button", "Button", COLOR_PANEL_ALT, Color("efe1c8"), Color("d9c7a4"), COLOR_LINE, COLOR_INK, 28)
	_configure_button(theme, "PrimaryButton", "Button", COLOR_ACCENT, COLOR_ACCENT_LIGHT, COLOR_ACCENT_DARK, COLOR_ACCENT_DARK, COLOR_HEADER_TEXT, 32)
	_configure_button(theme, "SecondaryButton", "Button", COLOR_PANEL_ALT, Color("efe1c8"), Color("d6c29c"), COLOR_LINE, COLOR_INK, 30)
	_configure_button(theme, "GhostButton", "Button", Color(0.2, 0.15, 0.1, 0.04), Color(0.2, 0.15, 0.1, 0.1), Color(0.2, 0.15, 0.1, 0.16), Color(0.55, 0.44, 0.31, 0.55), Color(0.36, 0.29, 0.22), 28)
	_configure_button(theme, "HeaderButton", "Button", Color(1, 1, 1, 0.06), Color(1, 1, 1, 0.16), Color(1, 1, 1, 0.24), Color(0.96, 0.93, 0.85, 0.35), COLOR_HEADER_TEXT, 26)
	_configure_button(theme, "OverlayButton", "Button", Color(0.12, 0.11, 0.09, 0.88), Color(0.22, 0.19, 0.15, 0.95), Color(0.3, 0.25, 0.18, 0.98), Color(0.62, 0.52, 0.34, 0.9), COLOR_HEADER_TEXT, 24)
	_configure_button(theme, "ChoiceButton", "Button", COLOR_PANEL, Color("f6ecd7"), COLOR_PANEL_ALT, COLOR_LINE, COLOR_INK, 26)
	_configure_button(theme, "ChoiceButtonSelected", "Button", Color("f1e0c2"), Color("f1e0c2"), Color("ead6b4"), COLOR_ACCENT, COLOR_ACCENT_DARK, 26)
	_configure_button(theme, "TabButton", "Button", Color(0, 0, 0, 0), Color(0.17, 0.13, 0.09, 0.07), Color(0.17, 0.13, 0.09, 0.12), Color(0, 0, 0, 0), COLOR_INK_SOFT, 26)
	_configure_button(theme, "TabButtonActive", "Button", COLOR_ACCENT, COLOR_ACCENT, COLOR_ACCENT, COLOR_ACCENT_DARK, COLOR_HEADER_TEXT, 28)

	# 面板
	_configure_panel(theme, "CardPanel", _flat(COLOR_PANEL, COLOR_LINE, 20, 24, 22, 2))
	_configure_panel(theme, "NoticePanel", _flat(Color("f3e3c3"), COLOR_GOLD, 16, 22, 16, 2))
	_configure_panel(theme, "HeaderPanel", _flat(COLOR_HEADER_BG, COLOR_HEADER_BG, 0, 0, 0, 0))
	_configure_panel(theme, "NavPanel", _flat(Color("e2d1b1"), COLOR_LINE, 0, 0, 0, 0))
	_configure_panel(theme, "ToastPanel", _flat(COLOR_HEADER_BG, COLOR_GOLD, 14, 24, 12, 2))

	# 标签变体
	_configure_label(theme, "TitleLabel", COLOR_ACCENT, 46)
	_configure_label(theme, "SectionLabel", COLOR_ACCENT_DARK, 30)
	_configure_label(theme, "CaptionLabel", COLOR_INK_SOFT, 22)
	_configure_label(theme, "CreamLabel", COLOR_HEADER_TEXT, 28)
	_configure_label(theme, "CreamSoftLabel", COLOR_HEADER_SOFT, 22)
	_configure_label(theme, "GoldLabel", COLOR_GOLD, 26)
	_configure_label(theme, "ToastLabel", COLOR_HEADER_TEXT, 24)

	# 输入框
	var input_normal := _flat(COLOR_PANEL, COLOR_LINE, 14, 20, 14, 2)
	var input_focus := _flat(COLOR_PANEL, COLOR_ACCENT, 14, 20, 14, 3)
	theme.set_stylebox("normal", "LineEdit", input_normal)
	theme.set_stylebox("focus", "LineEdit", input_focus)
	theme.set_stylebox("read_only", "LineEdit", input_normal)
	theme.set_color("font_color", "LineEdit", COLOR_INK)
	theme.set_color("font_placeholder_color", "LineEdit", Color(0.55, 0.48, 0.4, 0.8))
	theme.set_color("caret_color", "LineEdit", COLOR_ACCENT)
	theme.set_color("selection_color", "LineEdit", Color(0.61, 0.24, 0.18, 0.3))
	theme.set_font_size("font_size", "LineEdit", 30)

	# 复选框：透明底 + 自绘勾选图标，避免继承按钮的胶囊样式导致点击后显示异常
	var empty_sb := StyleBoxEmpty.new()
	for sb_name in ["normal", "hover", "pressed", "hover_pressed", "disabled", "focus"]:
		theme.set_stylebox(sb_name, "CheckBox", empty_sb)
	theme.set_color("font_color", "CheckBox", COLOR_INK)
	theme.set_color("font_hover_color", "CheckBox", COLOR_ACCENT)
	theme.set_color("font_pressed_color", "CheckBox", COLOR_INK)
	theme.set_color("font_hover_pressed_color", "CheckBox", COLOR_ACCENT)
	theme.set_color("font_focus_color", "CheckBox", COLOR_INK)
	theme.set_color("font_disabled_color", "CheckBox", Color(0.76, 0.72, 0.65, 0.62))
	theme.set_icon("checked", "CheckBox", _make_check_icon(true, false))
	theme.set_icon("unchecked", "CheckBox", _make_check_icon(false, false))
	theme.set_icon("checked_disabled", "CheckBox", _make_check_icon(true, true))
	theme.set_icon("unchecked_disabled", "CheckBox", _make_check_icon(false, true))
	theme.set_constant("h_separation", "CheckBox", 8)

	return theme


## 生成与羊皮纸主题一致的像素风勾选图标（20×20）。
static func _make_check_icon(checked: bool, disabled: bool = false) -> ImageTexture:
	var s := 20
	var img := Image.create(s, s, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var alpha := 0.45 if disabled else 1.0
	var border_col := Color(0.56, 0.46, 0.33, 0.95 * alpha)
	var fill_col := Color(0.99, 0.97, 0.91, alpha)
	if checked:
		border_col = Color(0.49, 0.19, 0.14, alpha)
		fill_col = Color(0.61, 0.24, 0.18, alpha)
	# 外框（圆角矩形）
	for y in range(1, 19):
		for x in range(1, 19):
			if _in_round_rect(x, y, 1, 1, 18, 18, 4):
				img.set_pixel(x, y, border_col)
	# 内层
	for y in range(3, 17):
		for x in range(3, 17):
			if _in_round_rect(x, y, 3, 3, 16, 16, 2):
				img.set_pixel(x, y, fill_col)
	if checked:
		var check_col := Color(0.99, 0.95, 0.86, alpha)
		_draw_icon_line(img, Vector2(5.0, 10.0), Vector2(8.5, 13.5), check_col)
		_draw_icon_line(img, Vector2(8.5, 13.5), Vector2(14.5, 6.5), check_col)
	return ImageTexture.create_from_image(img)


static func _in_round_rect(x: int, y: int, x0: int, y0: int, x1: int, y1: int, r: int) -> bool:
	var cx := clampf(float(x), float(x0 + r), float(x1 - r))
	var cy := clampf(float(y), float(y0 + r), float(y1 - r))
	var dx := float(x) - cx
	var dy := float(y) - cy
	return dx * dx + dy * dy <= float(r * r) + 0.6


static func _draw_icon_line(img: Image, from: Vector2, to: Vector2, col: Color) -> void:
	var dist := from.distance_to(to)
	var steps := maxi(int(ceil(dist * 2.0)), 1)
	for i in range(steps + 1):
		var p := from.lerp(to, float(i) / float(steps))
		for oy in range(-1, 2):
			for ox in range(-1, 2):
				if absi(ox) + absi(oy) > 1:
					continue
				var px := int(round(p.x)) + ox
				var py := int(round(p.y)) + oy
				if px >= 0 and px < img.get_width() and py >= 0 and py < img.get_height():
					img.set_pixel(px, py, col)


static func _configure_button(
	theme: Theme, type_name: String, base_type: String,
	normal_bg: Color, hover_bg: Color, pressed_bg: Color,
	border: Color, font_color: Color, font_size: int
) -> void:
	if type_name != base_type:
		theme.set_type_variation(type_name, base_type)
	var normal := _flat(normal_bg, border, 14, 22, 12, 2)
	var hover := _flat(hover_bg, border.lightened(0.22), 14, 22, 12, 2)
	var pressed := _flat(pressed_bg, border, 14, 22, 12, 2)
	for sb in [normal, hover, pressed]:
		var flat := sb as StyleBoxFlat
		# 幽灵按钮为半透明底，阴影会透出整块灰底，故不投影
		if type_name != "GhostButton":
			flat.shadow_color = Color(0.04, 0.03, 0.02, 0.22)
			flat.shadow_size = 2
			flat.shadow_offset = Vector2(0, 1)
	theme.set_stylebox("normal", type_name, normal)
	theme.set_stylebox("hover", type_name, hover)
	theme.set_stylebox("pressed", type_name, pressed)
	theme.set_stylebox("disabled", type_name, _flat(Color(0.86, 0.82, 0.75, 0.5), Color(0.8, 0.75, 0.67, 0.6), 14, 22, 12, 2))
	theme.set_stylebox("focus", type_name, StyleBoxEmpty.new())
	theme.set_color("font_color", type_name, font_color)
	theme.set_color("font_hover_color", type_name, font_color.lightened(0.12))
	theme.set_color("font_pressed_color", type_name, font_color)
	theme.set_color("font_focus_color", type_name, font_color)
	theme.set_color("font_hover_pressed_color", type_name, font_color)
	theme.set_color("font_disabled_color", type_name, Color(0.76, 0.72, 0.65, 0.62))
	theme.set_font_size("font_size", type_name, font_size)


static func _configure_panel(theme: Theme, type_name: String, style: StyleBox) -> void:
	theme.set_type_variation(type_name, "PanelContainer")
	theme.set_stylebox("panel", type_name, style)


static func _configure_label(theme: Theme, type_name: String, color: Color, font_size: int) -> void:
	theme.set_type_variation(type_name, "Label")
	theme.set_color("font_color", type_name, color)
	theme.set_font_size("font_size", type_name, font_size)


static func _flat(bg: Color, border: Color, radius: int, margin_h: float, margin_v: float, border_width: int = 0) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(border_width)
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = margin_h
	sb.content_margin_right = margin_h
	sb.content_margin_top = margin_v
	sb.content_margin_bottom = margin_v
	return sb
