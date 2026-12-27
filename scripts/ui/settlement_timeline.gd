class_name SettlementTimeline
extends Control
## 结算页亲属制度历史时间轴：按真实 tick 绘制节点，可点击选择查看当时快照。

signal node_selected(index: int)

const CATEGORY_COLORS := {
	"founding": Color(0.82, 0.74, 0.56),
	"marriage": Color(0.86, 0.62, 0.46),
	"group_marriage": Color(0.62, 0.72, 0.48),
	"birth": Color(0.78, 0.70, 0.52),
	"adoption": Color(0.46, 0.72, 0.74),
	"step": Color(0.52, 0.64, 0.68),
	"institution": Color(0.9, 0.72, 0.36),
	"lineage": Color(0.72, 0.58, 0.78),
	"clan": Color(0.84, 0.56, 0.42),
	"tribe": Color(0.55, 0.68, 0.82),
	"split": Color(0.88, 0.5, 0.42),
	"merge": Color(0.56, 0.76, 0.56),
	"dissolve": Color(0.62, 0.58, 0.54),
}
const LANE_BY_CATEGORY := {
	"marriage": -1, "group_marriage": -1, "birth": -1, "adoption": -1, "step": -1,
	"institution": 0, "lineage": 0, "clan": 0, "tribe": 0, "founding": 0,
	"split": 1, "merge": 1, "dissolve": 1,
}

var nodes: Array = []
var max_tick: int = 1
var selected_index: int = -1
var _hover_index: int = -1


func _ready() -> void:
	custom_minimum_size = Vector2(0, 156)
	mouse_filter = Control.MOUSE_FILTER_STOP
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	mouse_exited.connect(func() -> void:
		_hover_index = -1
		queue_redraw()
	)


func set_nodes(list: Array, tick_max: int) -> void:
	nodes = list
	max_tick = maxi(tick_max, 1)
	selected_index = -1
	if not nodes.is_empty():
		selected_index = 0
		for i in range(nodes.size()):
			if bool((nodes[i] as Dictionary).get("important", false)):
				selected_index = i
				break
	queue_redraw()


func select_index(idx: int, emit_signal: bool = true) -> void:
	if idx < 0 or idx >= nodes.size():
		return
	selected_index = idx
	queue_redraw()
	if emit_signal:
		node_selected.emit(idx)


func _node_position(idx: int) -> Vector2:
	var node: Dictionary = nodes[idx]
	var left := 40.0
	var right := size.x - 28.0
	var axis_y := size.y * 0.5
	var t := clampf(float(int(node.get("tick", 0))) / float(max_tick), 0.0, 1.0)
	var x := left + (right - left) * t
	var lane := int(LANE_BY_CATEGORY.get(str(node.get("category", "")), 0))
	var y := axis_y + float(lane) * 28.0
	return Vector2(x, y)


func _draw() -> void:
	var font := get_theme_default_font()
	if font == null:
		font = ThemeDB.fallback_font
	var left := 40.0
	var right := size.x - 28.0
	var axis_y := size.y * 0.5
	draw_line(Vector2(left, axis_y), Vector2(right, axis_y), Color(0.55, 0.47, 0.34, 0.6), 1.5, true)
	if nodes.is_empty():
		draw_string(font, Vector2(left, axis_y - 12.0), "这段历史还没有留下可标记的制度节点", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(0.72, 0.66, 0.55))
		return
	# 年份刻度（最多约 8 个）
	var span_years := maxi(int(ceil(float(max_tick) / float(maxi(ticks_per_year_hint(), 1)))), 1)
	var step_years := maxi(int(ceil(float(span_years) / 8.0)), 1)
	var tpy := ticks_per_year_hint()
	var tick_step := step_years * tpy
	var tick := 0
	while tick <= max_tick:
		var t := float(tick) / float(max_tick)
		var x := left + (right - left) * t
		draw_line(Vector2(x, axis_y - 5.0), Vector2(x, axis_y + 5.0), Color(0.55, 0.47, 0.34, 0.55), 1.0)
		var label := "第%d年" % (tick / tpy)
		var tw := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x
		draw_string(font, Vector2(x - tw * 0.5, size.y - 4.0), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(0.6, 0.54, 0.44))
		if tick_step <= 0:
			break
		tick += tick_step
	# 节点
	for i in range(nodes.size()):
		var node: Dictionary = nodes[i]
		var pos := _node_position(i)
		var cat := str(node.get("category", ""))
		var col: Color = CATEGORY_COLORS.get(cat, Color(0.8, 0.72, 0.56))
		var important := bool(node.get("important", false))
		var r := 4.2 if important else 3.0
		draw_line(Vector2(pos.x, axis_y), pos, Color(col.r, col.g, col.b, 0.35), 1.0)
		if i == selected_index:
			draw_circle(pos, r + 4.5, Color(1.0, 0.88, 0.58, 0.22))
			draw_arc(pos, r + 3.0, 0.0, TAU, 20, Color(1.0, 0.9, 0.64, 0.95), 1.6, true)
		elif i == _hover_index:
			draw_circle(pos, r + 3.0, Color(col.r, col.g, col.b, 0.22))
		draw_circle(pos, r, col)


func ticks_per_year_hint() -> int:
	return maxi(int(get_meta("ticks_per_year", 20)), 1)


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		var mb := event as InputEventMouseMotion
		var idx := _nearest_index(mb.position)
		if idx != _hover_index:
			_hover_index = idx
			queue_redraw()
	elif event is InputEventMouseButton:
		var click := event as InputEventMouseButton
		if click.button_index == MOUSE_BUTTON_LEFT and click.pressed:
			var idx2 := _nearest_index(click.position)
			if idx2 >= 0:
				select_index(idx2)
				accept_event()


func _nearest_index(pos: Vector2) -> int:
	var best := -1
	var best_dist := 15.0
	for i in range(nodes.size()):
		var d := _node_position(i).distance_to(pos)
		if d < best_dist:
			best_dist = d
			best = i
	return best
