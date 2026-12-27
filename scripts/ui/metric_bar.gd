extends Control
## 顶部世界指标栏：以图标 + 数值的小卡片形式展示人口、出生、妊娠、死亡、房屋、粮仓、农田与设施。

const ITEMS := [
	["alive", "人口", "people"],
	["newborns", "新生", "heart"],
	["pregnancies", "妊娠", "belly"],
	["deaths", "死亡", "cross"],
	["houses", "房屋", "house"],
	["granaries", "粮仓", "granary"],
	["farms", "农田", "sprout"],
	["facilities", "设施", "gear"],
]
const ICON_COLORS := [
	Color(0.95, 0.86, 0.66),
	Color(0.95, 0.62, 0.68),
	Color(0.98, 0.76, 0.56),
	Color(0.72, 0.7, 0.66),
	Color(0.84, 0.66, 0.45),
	Color(0.9, 0.78, 0.45),
	Color(0.62, 0.82, 0.52),
	Color(0.58, 0.8, 0.84),
]

var _summary: Dictionary = {}
var _chip_style: StyleBoxFlat = null


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_chip_style = StyleBoxFlat.new()
	_chip_style.bg_color = Color(1, 1, 1, 0.07)
	_chip_style.border_color = Color(1, 1, 1, 0.14)
	_chip_style.set_border_width_all(1)
	_chip_style.set_corner_radius_all(9)


func set_summary(summary: Dictionary) -> void:
	_summary = summary
	queue_redraw()


func _draw() -> void:
	if _summary.is_empty() or _chip_style == null:
		return
	var font := get_theme_default_font()
	if font == null:
		font = ThemeDB.fallback_font
	var n := ITEMS.size()
	var gap := 6.0
	var chip_w := clampf((size.x - gap * float(n - 1)) / float(n), 58.0, 98.0)
	var chip_h := minf(size.y, 42.0)
	var y := (size.y - chip_h) * 0.5
	for i in range(n):
		var item: Array = ITEMS[i]
		var key := str(item[0])
		var label := str(item[1])
		var icon := str(item[2])
		var value := int(_summary.get(key, 0))
		var x := float(i) * (chip_w + gap)
		draw_style_box(_chip_style, Rect2(x, y, chip_w, chip_h))
		var icon_center := Vector2(x + 16.0, y + chip_h * 0.5)
		_draw_icon(icon, icon_center, ICON_COLORS[i])
		# 图标已表达含义，只显示数值，保持顶栏简洁
		var text := str(value)
		var fs := 16
		var tw := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		draw_string(font, Vector2(x + 30.0 + (chip_w - 38.0 - tw) * 0.5, y + chip_h * 0.5 + 5.5), text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(0.95, 0.92, 0.85))


func _draw_icon(kind: String, c: Vector2, col: Color) -> void:
	match kind:
		"people":
			draw_circle(c + Vector2(-3.5, -4.0), 3.0, col)
			draw_circle(c + Vector2(3.5, -3.0), 2.6, col)
			draw_rect(Rect2(c + Vector2(-7.5, 0.0), Vector2(8.0, 6.5)), col, true)
			draw_rect(Rect2(c + Vector2(0.5, 1.0), Vector2(7.0, 5.5)), col, true)
		"heart":
			var pts := PackedVector2Array([
				c + Vector2(0, 6), c + Vector2(-7, -1), c + Vector2(-4, -6),
				c + Vector2(0, -2), c + Vector2(4, -6), c + Vector2(7, -1),
			])
			draw_colored_polygon(pts, col)
		"belly":
			draw_arc(c, 5.5, 0.0, TAU, 20, col, 2.2)
			draw_circle(c, 2.2, col)
		"cross":
			draw_line(c + Vector2(-5, -5), c + Vector2(5, 5), col, 2.6, true)
			draw_line(c + Vector2(-5, 5), c + Vector2(5, -5), col, 2.6, true)
		"house":
			draw_colored_polygon(PackedVector2Array([c + Vector2(0, -7), c + Vector2(8, 0), c + Vector2(-8, 0)]), col)
			draw_rect(Rect2(c + Vector2(-5.5, 0), Vector2(11.0, 6.5)), col, true)
		"granary":
			draw_colored_polygon(PackedVector2Array([c + Vector2(-7, -2), c + Vector2(0, -7), c + Vector2(7, -2)]), col)
			draw_rect(Rect2(c + Vector2(-5.5, -1), Vector2(11.0, 7.5)), col, true)
			draw_line(c + Vector2(-5.5, 3), c + Vector2(5.5, 3), Color(0.12, 0.1, 0.08, 0.7), 1.4)
		"sprout":
			draw_line(c + Vector2(0, 7), c + Vector2(0, -1), col, 2.0, true)
			draw_colored_polygon(PackedVector2Array([c + Vector2(0, -1), c + Vector2(-6, -5), c + Vector2(-1, -6)]), col)
			draw_colored_polygon(PackedVector2Array([c + Vector2(0, -1), c + Vector2(6, -5), c + Vector2(1, -6)]), col)
		"gear":
			draw_arc(c, 4.5, 0.0, TAU, 18, col, 2.4)
			for i in range(6):
				var ang := TAU * float(i) / 6.0
				var d := Vector2(cos(ang), sin(ang))
				draw_line(c + d * 5.0, c + d * 7.2, col, 2.2, true)
