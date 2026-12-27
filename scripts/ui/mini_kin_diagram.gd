class_name MiniKinDiagram
extends Control
## 简化系谱图：以某人为中心绘制生物父母、社会父母、伴侣与子女，用于结算页卡片。

const COL_BIO := Color(0.86, 0.72, 0.42)
const COL_SOCIAL := Color(0.42, 0.7, 0.72)
const COL_PARTNER := Color(0.78, 0.46, 0.42)
const COL_CHILD := Color(0.82, 0.78, 0.68)
const COL_EGO := Color(0.95, 0.86, 0.64)
const COL_TEXT := Color(0.88, 0.84, 0.74)

var sim: WorldSimulator = null
var agent_id: int = -1


func _ready() -> void:
	custom_minimum_size = Vector2(250, 150)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func set_agent(simulator: WorldSimulator, target_id: int) -> void:
	sim = simulator
	agent_id = target_id
	queue_redraw()


func _draw() -> void:
	var font := get_theme_default_font()
	if font == null:
		font = ThemeDB.fallback_font
	if sim == null or agent_id < 0 or sim.find_agent(agent_id) == null:
		return
	var g := sim.genealogy
	var ego := sim.find_agent(agent_id)
	var center := Vector2(size.x * 0.5, size.y * 0.42)
	var bio: Array = g.biological_parents(agent_id)
	var soc: Array = g.social_parents(agent_id)
	var partners: Array = g.partnerships(agent_id, true)
	var kids: Array = g.children(agent_id, true)
	# 父母（上方）：生物父母靠内，社会父母靠外
	var parent_slots: Array = []
	for pid in bio:
		parent_slots.append({"id": int(pid), "social": false})
	for pid2 in soc:
		if not bio.has(pid2):
			parent_slots.append({"id": int(pid2), "social": true})
	var p_count := mini(parent_slots.size(), 4)
	for i in range(p_count):
		var slot: Dictionary = parent_slots[i]
		var px := center.x + (float(i) - float(p_count - 1) * 0.5) * 58.0
		var p := Vector2(px, center.y - 40.0)
		var col := COL_SOCIAL if bool(slot["social"]) else COL_BIO
		_draw_link(p, center, col, bool(slot["social"]))
		_draw_node(p, col, _name_of(int(slot["id"])))
	# 伴侣（右侧）
	var pt_count := mini(partners.size(), 3)
	for i in range(pt_count):
		var pt := Vector2(center.x + 88.0, center.y + (float(i) - float(pt_count - 1) * 0.5) * 34.0)
		_draw_link(center, pt, COL_PARTNER, false)
		_draw_node(pt, COL_PARTNER, _name_of(int(partners[i])))
	# 子女（下方）
	var k_count := mini(kids.size(), 5)
	for i in range(k_count):
		var kx := center.x + (float(i) - float(k_count - 1) * 0.5) * 42.0
		var kp := Vector2(kx, center.y + 44.0)
		_draw_link(center, kp, COL_CHILD, false)
		_draw_node(kp, COL_CHILD, _name_of(int(kids[i])))
	# 中心 Ego
	draw_circle(center, 12.0, Color(0.95, 0.86, 0.64, 0.16))
	draw_circle(center, 8.5, COL_EGO)
	_draw_name(center + Vector2(0, 24.0), ego.display_name(), COL_EGO, font)
	if parent_slots.is_empty() and partners.is_empty() and kids.is_empty():
		var txt := "尚无亲属记录"
		var tw := font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
		draw_string(font, Vector2(center.x - tw * 0.5, center.y + 48.0), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(0.62, 0.57, 0.47))


func _name_of(id: int) -> String:
	var a := sim.find_agent(id)
	return a.display_name() if a != null else "#%d" % id


func _draw_link(a: Vector2, b: Vector2, col: Color, dashed: bool) -> void:
	if dashed:
		draw_dashed_line(a, b, Color(col.r, col.g, col.b, 0.7), 1.4, 4.0, true)
	else:
		draw_line(a, b, Color(col.r, col.g, col.b, 0.7), 1.4, true)


func _draw_node(pos: Vector2, col: Color, label: String) -> void:
	draw_circle(pos, 5.5, col)
	var font := get_theme_default_font()
	if font == null:
		font = ThemeDB.fallback_font
	var tw := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x
	draw_string(font, Vector2(pos.x - tw * 0.5, pos.y + 18.0), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, COL_TEXT)


func _draw_name(pos: Vector2, label: String, col: Color, font: Font) -> void:
	var tw := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
	draw_string(font, Vector2(pos.x - tw * 0.5, pos.y), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, col)


func _draw_caption(pos: Vector2, label: String, col: Color, font: Font) -> void:
	var tw := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x
	draw_string(font, Vector2(pos.x - tw * 0.5, pos.y), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color(col.r, col.g, col.b, 0.85))
