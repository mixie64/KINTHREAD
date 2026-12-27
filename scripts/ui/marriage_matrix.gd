class_name MarriageMatrixView
extends Control
## B5 通婚矩阵：横纵轴为氏族，对角线为氏族内部婚姻，非对角线为两氏族间婚姻数量。
## 放在 ScrollContainer 中，氏族较多时可滚动；颜色深浅表示婚姻数量；点击格子发出 cell_clicked(lo, hi)。

signal cell_clicked(clan_a: int, clan_b: int)

const CELL := 88.0
const HEADER_COL := 116.0
const HEADER_ROW := 48.0

var clan_ids: Array = []
var clans: Dictionary = {}
var cells: Dictionary = {}  # "lo_hi" -> int
var max_count: int = 1
var _hover_cell: Vector2i = Vector2i(-1, -1)


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	mouse_exited.connect(func() -> void:
		if _hover_cell != Vector2i(-1, -1):
			_hover_cell = Vector2i(-1, -1)
			queue_redraw()
	)


func configure(clan_ids_in: Array, clans_in: Dictionary, stats: Dictionary, _window_gens: int = 0) -> void:
	clan_ids = clan_ids_in.duplicate()
	clans = clans_in
	cells.clear()
	max_count = 1
	var internal: Dictionary = stats.get("internal", {})
	for cid_v in clan_ids:
		var cid := int(cid_v)
		var v := int((internal.get(cid, {}) as Dictionary).get("total", 0))
		cells["%d_%d" % [cid, cid]] = v
		max_count = maxi(max_count, v)
	var pairs: Dictionary = stats.get("pairs", {})
	for key_v in pairs.keys():
		var p: Dictionary = pairs[key_v]
		var v2 := int(p.get("total", 0))
		cells["%d_%d" % [mini(int(p["a"]), int(p["b"])), maxi(int(p["a"]), int(p["b"]))]] = v2
		max_count = maxi(max_count, v2)
	var n := clan_ids.size()
	custom_minimum_size = Vector2(HEADER_COL + CELL * float(n), HEADER_ROW + CELL * float(n))
	_hover_cell = Vector2i(-1, -1)
	queue_redraw()


func cell_value(a: int, b: int) -> int:
	return int(cells.get("%d_%d" % [mini(a, b), maxi(a, b)], 0))


func _cell_at(pos: Vector2) -> Vector2i:
	if pos.x < HEADER_COL or pos.y < HEADER_ROW:
		return Vector2i(-1, -1)
	var col := int((pos.x - HEADER_COL) / CELL)
	var row := int((pos.y - HEADER_ROW) / CELL)
	if col < 0 or row < 0 or col >= clan_ids.size() or row >= clan_ids.size():
		return Vector2i(-1, -1)
	return Vector2i(col, row)


func _short_name(cid: int) -> String:
	var info: Dictionary = clans.get(cid, {})
	var n := str(info.get("name", "氏族%d" % cid))
	return n.replace("氏族", "")


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		var c := _cell_at(mm.position)
		if c != _hover_cell:
			_hover_cell = c
			queue_redraw()
	elif event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
			var c2 := _cell_at(mb.position)
			if c2.x >= 0 and c2.y >= 0:
				var a := int(clan_ids[c2.x])
				var b := int(clan_ids[c2.y])
				cell_clicked.emit(mini(a, b), maxi(a, b))
				accept_event()


func _draw() -> void:
	var w := custom_minimum_size.x
	var h := custom_minimum_size.y
	draw_rect(Rect2(Vector2.ZERO, Vector2(w, h)), Color(0.09, 0.08, 0.07, 0.96))
	var font := get_theme_default_font()
	if font == null:
		font = ThemeDB.fallback_font
	var n := clan_ids.size()
	if n <= 0:
		draw_string(font, Vector2(16, 36), "尚无氏族数据", HORIZONTAL_ALIGNMENT_LEFT, -1, 18, Color(0.85, 0.82, 0.74))
		return
	# 表头列
	draw_rect(Rect2(0, 0, w, HEADER_ROW), Color(0.16, 0.14, 0.12, 0.98))
	draw_rect(Rect2(0, 0, HEADER_COL, h), Color(0.14, 0.12, 0.1, 0.98))
	for i in range(n):
		var cid := int(clan_ids[i])
		var info: Dictionary = clans.get(cid, {})
		var name := _short_name(cid)
		var fs := 14
		var tw := font.get_string_size(name, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		var cx := HEADER_COL + CELL * (float(i) + 0.5)
		draw_string(font, Vector2(cx - tw * 0.5, HEADER_ROW * 0.5 + 5.0), name, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(0.95, 0.9, 0.8))
		var cy := HEADER_ROW + CELL * (float(i) + 0.5)
		draw_string(font, Vector2(8.0, cy + 5.0), name, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(0.95, 0.9, 0.8))
		# 已解体标记
		if not bool(info.get("active", false)):
			draw_string(font, Vector2(8.0, cy + 22.0), "已解体", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(0.62, 0.6, 0.56))
	# 单元格
	for row in range(n):
		for col in range(n):
			var a := int(clan_ids[col])
			var b := int(clan_ids[row])
			var v := cell_value(a, b)
			var rect := Rect2(HEADER_COL + CELL * float(col), HEADER_ROW + CELL * float(row), CELL, CELL)
			var ratio := clampf(float(v) / float(maxi(max_count, 1)), 0.0, 1.0)
			var bg := Color(0.12, 0.11, 0.1, 1.0).lerp(Color(0.78, 0.38, 0.28, 1.0), ratio)
			if a == b:
				bg = bg.lerp(Color(0.55, 0.44, 0.22, 1.0), 0.25)
			draw_rect(rect, bg, true)
			draw_rect(rect, Color(0.28, 0.24, 0.2, 0.9), false, 1.0)
			if a == b:
				draw_rect(rect.grow(-2.0), Color(0.85, 0.72, 0.38, 0.55), false, 1.5)
			var txt := str(v)
			var fs2 := 18 if v > 0 else 14
			var tw2 := font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs2).x
			var tc := Color(1.0, 0.95, 0.86) if v > 0 else Color(0.5, 0.46, 0.4, 0.7)
			draw_string(font, Vector2(rect.position.x + (CELL - tw2) * 0.5, rect.position.y + CELL * 0.5 + fs2 * 0.35), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs2, tc)
			if _hover_cell.x == col and _hover_cell.y == row:
				draw_rect(rect.grow(-1.0), Color(1.0, 0.88, 0.5, 0.95), false, 2.5)
	# 外框
	draw_rect(Rect2(0, 0, w, h), Color(0.45, 0.38, 0.26, 0.9), false, 2.0)
