extends Control
## 主菜单标题装饰：细金线 + 中央菱形纹章，呼应「家族与延续」的古典书籍扉页风格。

const LINE_COLOR := Color(0.847, 0.663, 0.404, 0.88)
const LINE_SOFT := Color(0.847, 0.663, 0.404, 0.0)
const DIAMOND_COLOR := Color(0.949, 0.796, 0.518, 0.96)


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	resized.connect(queue_redraw)


func _draw() -> void:
	if size.x < 40.0 or size.y < 8.0:
		return
	var cy := floorf(size.y * 0.5)
	var cx := size.x * 0.5
	# 两侧渐隐细线
	var gap := 18.0
	_draw_fading_line(Vector2(0.0, cy), Vector2(cx - gap, cy), false)
	_draw_fading_line(Vector2(cx + gap, cy), Vector2(size.x, cy), true)
	# 中央菱形
	var d := 5.0
	draw_colored_polygon(PackedVector2Array([
		Vector2(cx, cy - d), Vector2(cx + d, cy), Vector2(cx, cy + d), Vector2(cx - d, cy),
	]), DIAMOND_COLOR)
	# 菱形内侧小点与两端小饰点
	draw_rect(Rect2(cx - 1.0, cy - 1.0, 2.0, 2.0), Color(0.42, 0.29, 0.14, 0.9), true)
	for side in [-1.0, 1.0]:
		var px: float = cx + side * 12.0
		draw_colored_polygon(PackedVector2Array([
			Vector2(px, cy - 2.5), Vector2(px + 2.5, cy), Vector2(px, cy + 2.5), Vector2(px - 2.5, cy),
		]), Color(0.847, 0.663, 0.404, 0.85))


func _draw_fading_line(from: Vector2, to: Vector2, fade_out_to_right: bool) -> void:
	var steps := 28
	for i in range(steps):
		var t0 := float(i) / float(steps)
		var t1 := float(i + 1) / float(steps)
		var a := (1.0 - t0) if fade_out_to_right else t0
		a = 0.25 + a * 0.75
		var p0 := from.lerp(to, t0)
		var p1 := from.lerp(to, t1)
		draw_line(p0, p1, Color(LINE_COLOR.r, LINE_COLOR.g, LINE_COLOR.b, LINE_COLOR.a * a), 1.0, true)
