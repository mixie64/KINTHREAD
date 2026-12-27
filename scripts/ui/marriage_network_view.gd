class_name MarriageNetworkView
extends Control
## B5 婚姻网络 / 部落关系可视化页面。
## 氏族页：关系框图（节点大小=存活人口，外框颜色=所属部落，连线粗细=婚姻数量）+ 通婚矩阵。
## 部落页：部落总览（内部氏族通婚 / 跨部落通婚 / 氏族内部婚姻分开统计），点击部落展开内部氏族网络。
## 只读统计，不修改 Genealogy / Lineage / Clan / Tribe；统计按数据签名缓存，悬停只重绘不重算。

signal close_requested

const WINDOWS := [0, 1, 3, 5]
const NEUTRAL := Color(0.55, 0.55, 0.55)

var sim: WorldSimulator = null
var page_mode: String = "clan"  # clan / tribe
var view_mode: String = "diagram"  # diagram / matrix
var window_gens: int = 0
var selected_tribe_id: int = -1
var selected_clan_id: int = -1
var selected_pair_key: String = ""
var hovered_node_key: String = ""
var hovered_edge_key: String = ""
var zoom: float = 1.0
var pan: Vector2 = Vector2.ZERO

var stats: Dictionary = {}
var _generations: Dictionary = {}
var _nodes: Array = []
var _edges: Array = []
var _node_by_key: Dictionary = {}
var _edge_by_key: Dictionary = {}
var _node_positions: Dictionary = {}
var _layout_key: String = ""
var _last_signature: String = ""
var _last_refresh_tick: int = -1

var _dragging: bool = false
var _drag_moved: bool = false
var _press_pos: Vector2 = Vector2.ZERO
var _last_mouse: Vector2 = Vector2.ZERO
var _last_mouse_pos: Vector2 = Vector2.ZERO
var _toolbar: HFlowContainer
var _window_button: Button
var _view_button: Button
var _back_button: Button
var _reset_button: Button
var _close_button: Button
var _detail_label: Label
var _tooltip_panel: PanelContainer
var _tooltip_label: Label
var _matrix_scroll: ScrollContainer
var _matrix: MarriageMatrixView


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = true
	_build_ui()
	mouse_exited.connect(_on_mouse_exited)
	visible = false


func _make_button(node_name: String, text: String, callback: Callable, min_width: float = 0.0) -> Button:
	var b := Button.new()
	b.name = node_name
	b.text = text
	b.theme_type_variation = &"HeaderButton"
	b.custom_minimum_size = Vector2(min_width, 44)
	b.add_theme_font_size_override("font_size", 15)
	b.focus_mode = Control.FOCUS_NONE
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.pressed.connect(callback)
	_toolbar.add_child(b)
	return b


func _build_ui() -> void:
	_toolbar = HFlowContainer.new()
	_toolbar.name = "Toolbar"
	_toolbar.position = Vector2(12, 8)
	_toolbar.custom_minimum_size = Vector2(1256, 0)
	_toolbar.size = Vector2(1256, 48)
	_toolbar.add_theme_constant_override("h_separation", 4)
	_toolbar.add_theme_constant_override("v_separation", 4)
	add_child(_toolbar)
	_window_button = _make_button("WindowButton", "范围：全部历史", cycle_window, 140)
	_view_button = _make_button("ViewButton", "视图：关系框图", toggle_view_mode, 140)
	_back_button = _make_button("BackButton", "返回全部部落", show_all_tribes, 140)
	_reset_button = _make_button("ResetButton", "重置", reset_view, 68)
	_close_button = _make_button("CloseButton", "关闭", func() -> void: close_requested.emit(), 68)

	_detail_label = Label.new()
	_detail_label.name = "DetailLabel"
	_detail_label.anchor_left = 1.0
	_detail_label.anchor_right = 1.0
	_detail_label.anchor_top = 0.0
	_detail_label.anchor_bottom = 1.0
	_detail_label.offset_left = -368
	_detail_label.offset_right = -16
	_detail_label.offset_top = 74
	_detail_label.offset_bottom = -16
	_detail_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_detail_label.clip_text = true
	_detail_label.add_theme_font_size_override("font_size", 14)
	_detail_label.add_theme_color_override("font_color", Color(0.95, 0.92, 0.85))
	_detail_label.text = "点击节点或连线查看详情；拖动画布平移，滚轮缩放。"
	add_child(_detail_label)

	_matrix_scroll = ScrollContainer.new()
	_matrix_scroll.name = "MatrixScroll"
	_matrix_scroll.anchor_left = 0.0
	_matrix_scroll.anchor_right = 1.0
	_matrix_scroll.anchor_top = 0.0
	_matrix_scroll.anchor_bottom = 1.0
	_matrix_scroll.offset_left = 12
	_matrix_scroll.offset_right = -392
	_matrix_scroll.offset_top = 66
	_matrix_scroll.offset_bottom = -12
	_matrix_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	_matrix_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	_matrix_scroll.visible = false
	add_child(_matrix_scroll)
	_matrix = MarriageMatrixView.new()
	_matrix.name = "MarriageMatrix"
	_matrix.cell_clicked.connect(_on_matrix_cell_clicked)
	_matrix_scroll.add_child(_matrix)

	_tooltip_panel = PanelContainer.new()
	_tooltip_panel.name = "TooltipPanel"
	_tooltip_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tooltip_panel.z_index = 30
	_tooltip_panel.visible = false
	var tip_style := StyleBoxFlat.new()
	tip_style.bg_color = Color(0.1, 0.09, 0.08, 0.96)
	tip_style.border_color = Color(0.62, 0.52, 0.34, 0.95)
	tip_style.set_border_width_all(1)
	tip_style.set_corner_radius_all(6)
	tip_style.content_margin_left = 10
	tip_style.content_margin_right = 10
	tip_style.content_margin_top = 8
	tip_style.content_margin_bottom = 8
	_tooltip_panel.add_theme_stylebox_override("panel", tip_style)
	add_child(_tooltip_panel)
	_tooltip_label = Label.new()
	_tooltip_label.custom_minimum_size = Vector2(250, 0)
	_tooltip_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_tooltip_label.add_theme_font_size_override("font_size", 15)
	_tooltip_label.add_theme_color_override("font_color", Color(0.96, 0.93, 0.86))
	_tooltip_panel.add_child(_tooltip_label)


# ============ 打开 / 刷新 ============

func open(simulator: WorldSimulator, mode: String = "clan") -> void:
	sim = simulator
	page_mode = mode
	view_mode = "diagram"
	window_gens = 0
	selected_tribe_id = -1
	selected_clan_id = -1
	selected_pair_key = ""
	hovered_node_key = ""
	hovered_edge_key = ""
	zoom = 1.0
	pan = Vector2.ZERO
	_layout_key = ""
	_last_signature = ""
	_last_refresh_tick = -1
	visible = true
	refresh(true)
	_fit_view()
	_update_toolbar()
	_hide_tooltip()


func _compute_signature() -> String:
	if sim == null:
		return ""
	var org := sim.organization_system()
	var rev := org.revision if org != null else 0
	return "%s|%d|%d|%d|%d|%d" % [page_mode, window_gens, selected_tribe_id, rev, sim.genealogy.edges.size(), sim.alive_count()]


func maybe_refresh(simulator: WorldSimulator) -> void:
	if not visible or simulator == null:
		return
	if sim != simulator:
		open(simulator, page_mode)
		return
	var sig := _compute_signature()
	if sig != _last_signature:
		refresh(false)


func refresh(force_layout: bool = false) -> void:
	if sim == null:
		stats = {}
		_nodes = []
		_edges = []
		_node_by_key = {}
		_edge_by_key = {}
		_update_detail()
		_update_toolbar()
		queue_redraw()
		return
	var sig := _compute_signature()
	if not force_layout and sig == _last_signature and not stats.is_empty():
		_update_detail()
		return
	_generations = VisualizationData.compute_generations(sim)
	if page_mode == "clan":
		stats = VisualizationData.build_marriage_stats(sim, window_gens, _generations)
	else:
		stats = VisualizationData.build_tribe_stats(sim, window_gens, _generations)
	_build_graph_data()
	if page_mode == "clan" and view_mode == "matrix":
		_rebuild_matrix()
	_last_signature = sig
	_last_refresh_tick = sim.tick
	_update_detail()
	_update_toolbar()
	queue_redraw()


# ============ 图数据构建 ============

func _layout_if_needed(layout_key: String, keys: Array) -> void:
	if layout_key == _layout_key and not _node_positions.is_empty():
		var ok := true
		for k in keys:
			if not _node_positions.has(str(k)):
				ok = false
				break
		if ok:
			return
	_layout_key = layout_key
	_node_positions.clear()
	var n := keys.size()
	var radius := 0.0
	if n > 1:
		radius = clampf(90.0 + float(n) * 34.0, 170.0, 380.0)
	for i in range(n):
		var angle := -PI * 0.5 + TAU * float(i) / float(maxi(n, 1))
		_node_positions[str(keys[i])] = Vector2(cos(angle), sin(angle)) * radius


func _build_graph_data() -> void:
	_nodes = []
	_edges = []
	_node_by_key = {}
	_edge_by_key = {}
	if page_mode == "clan":
		_build_clan_graph()
	elif selected_tribe_id < 0:
		_build_tribe_overview()
	else:
		_build_tribe_expanded()


func _add_clan_node(cid: int) -> void:
	var clans: Dictionary = stats.get("clans", {})
	var info: Dictionary = clans.get(cid, {})
	if info.is_empty():
		return
	var key := "clan_%d" % cid
	var pos: Vector2 = _node_positions.get(key, Vector2.ZERO)
	var pop := int(info.get("alive_population", 0))
	var r := clampf(18.0 + float(pop) * 1.7, 20.0, 44.0)
	var tcol: Color = info.get("tribe_color", NEUTRAL)
	var active := bool(info.get("active", false))
	var has_tribe := int(info.get("tribe_id", -1)) >= 0
	var ring: Color = tcol if (active and has_tribe) else NEUTRAL
	var totem_id := int(info.get("totem_id", -1))
	var totem_name := ""
	var society := sim.society_system() if sim != null else null
	if society != null and totem_id >= 0:
		var totem: Totem = society.totems.get(totem_id, null)
		if totem != null:
			totem_name = totem.name
	var node := {
		"key": key,
		"kind": "clan",
		"id": cid,
		"name": str(info.get("name", "氏族 %d" % cid)),
		"x": pos.x,
		"y": pos.y,
		"radius": r,
		"color": tcol,
		"ring_color": ring,
		"active": active,
		"status": str(info.get("status", "")),
		"tribe_id": int(info.get("tribe_id", -1)),
		"tribe_name": str(info.get("tribe_name", "无部落")),
		"alive_population": pop,
		"totem_id": totem_id,
		"totem_name": totem_name,
	}
	_nodes.append(node)
	_node_by_key[key] = node


func _build_clan_graph() -> void:
	var ids: Array = stats.get("clan_visible_ids", [])
	var keys: Array = []
	for cid_v in ids:
		keys.append("clan_%d" % int(cid_v))
	_layout_if_needed("clan|%s" % str(ids), keys)
	for cid_v in ids:
		_add_clan_node(int(cid_v))
	var pairs: Dictionary = stats.get("pairs", {})
	for key_v in stats.get("pair_order", []):
		var p: Dictionary = pairs.get(key_v, {})
		if p.is_empty() or int(p.get("total", 0)) <= 0:
			continue
		var a_id := int(p["a"])
		var b_id := int(p["b"])
		var a_key := "clan_%d" % a_id
		var b_key := "clan_%d" % b_id
		if not _node_by_key.has(a_key) or not _node_by_key.has(b_key):
			continue
		var e := {
			"key": "pair_%s" % str(key_v),
			"pair_key": str(key_v),
			"kind": "clan_pair",
			"a_key": a_key,
			"b_key": b_key,
			"a_id": a_id,
			"b_id": b_id,
			"count": int(p["total"]),
			"active": int(p["active"]),
			"alive": int(p["alive"]),
		}
		_edges.append(e)
		_edge_by_key[e["key"]] = e


func _build_tribe_overview() -> void:
	var tribes: Dictionary = stats.get("tribes", {})
	var ids: Array = stats.get("tribe_ids", [])
	var keys: Array = []
	for tid_v in ids:
		keys.append("tribe_%d" % int(tid_v))
	_layout_if_needed("tribe|%s" % str(ids), keys)
	for tid_v in ids:
		var tid := int(tid_v)
		var info: Dictionary = tribes.get(tid, {})
		if info.is_empty():
			continue
		var key := "tribe_%d" % tid
		var pos: Vector2 = _node_positions.get(key, Vector2.ZERO)
		var pop := int(info.get("alive_population", 0))
		var r := clampf(28.0 + float(pop) * 0.7, 32.0, 58.0)
		var col: Color = info.get("color", NEUTRAL)
		var node := {
			"key": key,
			"kind": "tribe",
			"id": tid,
			"name": str(info.get("name", "部落 %d" % tid)),
			"x": pos.x,
			"y": pos.y,
			"radius": r,
			"color": col,
			"ring_color": col,
			"active": true,
			"alive_population": pop,
			"clan_count": int(info.get("clan_count", 0)),
			"same_tribe_marriages": int(info.get("same_tribe_marriages", 0)),
			"cross_tribe_marriages": int(info.get("cross_tribe_marriages", 0)),
			"clan_internal_marriages": int(info.get("clan_internal_marriages", 0)),
			"main_affines": info.get("main_affines", []),
		}
		_nodes.append(node)
		_node_by_key[key] = node
	var pairs: Dictionary = stats.get("tribe_pairs", {})
	for key_v in stats.get("tribe_pair_order", []):
		var p: Dictionary = pairs.get(key_v, {})
		if p.is_empty() or int(p.get("total", 0)) <= 0:
			continue
		var a_id := int(p["a"])
		var b_id := int(p["b"])
		var a_key := "tribe_%d" % a_id
		var b_key := "tribe_%d" % b_id
		if not _node_by_key.has(a_key) or not _node_by_key.has(b_key):
			continue
		var e := {
			"key": "tribepair_%s" % str(key_v),
			"pair_key": str(key_v),
			"kind": "tribe_pair",
			"a_key": a_key,
			"b_key": b_key,
			"a_id": a_id,
			"b_id": b_id,
			"count": int(p["total"]),
			"active": int(p["active"]),
			"alive": int(p["alive"]),
		}
		_edges.append(e)
		_edge_by_key[e["key"]] = e


func _build_tribe_expanded() -> void:
	var tribes: Dictionary = stats.get("tribes", {})
	var info: Dictionary = tribes.get(selected_tribe_id, {})
	if info.is_empty():
		selected_tribe_id = -1
		_build_tribe_overview()
		return
	var ids: Array = info.get("clan_ids", [])
	var keys: Array = []
	for cid_v in ids:
		keys.append("clan_%d" % int(cid_v))
	_layout_if_needed("tribe_clans_%d|%s" % [selected_tribe_id, str(ids)], keys)
	var id_set: Dictionary = {}
	for cid_v in ids:
		var cid := int(cid_v)
		id_set[cid] = true
		_add_clan_node(cid)
	var pairs: Dictionary = stats.get("clan_pairs", {})
	var pair_order: Array = pairs.keys()
	pair_order.sort()
	for key_v in pair_order:
		var p: Dictionary = pairs.get(key_v, {})
		if p.is_empty() or int(p.get("total", 0)) <= 0:
			continue
		var a_id := int(p["a"])
		var b_id := int(p["b"])
		if not id_set.has(a_id) or not id_set.has(b_id):
			continue
		var a_key := "clan_%d" % a_id
		var b_key := "clan_%d" % b_id
		if not _node_by_key.has(a_key) or not _node_by_key.has(b_key):
			continue
		var e := {
			"key": "pair_%s" % str(key_v),
			"pair_key": str(key_v),
			"kind": "clan_pair",
			"a_key": a_key,
			"b_key": b_key,
			"a_id": a_id,
			"b_id": b_id,
			"count": int(p["total"]),
			"active": int(p["active"]),
			"alive": int(p["alive"]),
		}
		_edges.append(e)
		_edge_by_key[e["key"]] = e


func _rebuild_matrix() -> void:
	if _matrix == null or page_mode != "clan":
		return
	_matrix.configure(stats.get("clan_visible_ids", []), stats.get("clans", {}), stats, window_gens)


# ============ 工具栏操作 ============

func _update_toolbar() -> void:
	if _toolbar == null:
		return
	if _window_button != null:
		_window_button.text = "范围：%s" % VisualizationData.window_label(window_gens)
	if _view_button != null:
		_view_button.visible = page_mode == "clan"
		_view_button.text = "视图：%s" % ("关系框图" if view_mode == "diagram" else "通婚矩阵")
	if _back_button != null:
		_back_button.visible = page_mode == "tribe" and selected_tribe_id >= 0
	if _matrix_scroll != null:
		_matrix_scroll.visible = page_mode == "clan" and view_mode == "matrix"


func cycle_window() -> void:
	var idx := WINDOWS.find(window_gens)
	window_gens = int(WINDOWS[(idx + 1) % WINDOWS.size()])
	set_window(window_gens)


func set_window(gens: int) -> void:
	window_gens = gens
	selected_pair_key = ""
	_last_signature = ""
	refresh(true)
	_update_toolbar()


func toggle_view_mode() -> void:
	view_mode = "matrix" if view_mode == "diagram" else "diagram"
	_hide_tooltip()
	_update_toolbar()
	if view_mode == "matrix":
		_rebuild_matrix()
		_matrix_scroll.visible = true
	else:
		_fit_view()
	queue_redraw()


func show_all_tribes() -> void:
	selected_tribe_id = -1
	selected_clan_id = -1
	selected_pair_key = ""
	_layout_key = ""
	_last_signature = ""
	refresh(true)
	_fit_view()
	_update_toolbar()


func reset_view() -> void:
	if view_mode == "matrix":
		return
	_fit_view()
	queue_redraw()


func select_clan(cid: int) -> void:
	selected_clan_id = cid
	selected_pair_key = ""
	_update_detail()
	queue_redraw()


func select_pair(pair_key: String) -> void:
	selected_pair_key = pair_key
	selected_clan_id = -1
	_update_detail()
	queue_redraw()


func _on_matrix_cell_clicked(a: int, b: int) -> void:
	select_pair("%d_%d" % [mini(a, b), maxi(a, b)])


func _on_mouse_exited() -> void:
	if hovered_node_key != "" or hovered_edge_key != "":
		hovered_node_key = ""
		hovered_edge_key = ""
		_hide_tooltip()
		queue_redraw()


# ============ 详情文本 ============

func _attribution_note() -> String:
	var hist := int(stats.get("historical_attribution_count", 0))
	var cur := int(stats.get("current_fallback_count", 0))
	if cur <= 0 and hist > 0:
		return "氏族归属取婚姻发生时的历史记录。"
	if hist > 0 and cur > 0:
		return "氏族归属优先取婚姻发生时的记录，%d 段无历史记录按当前归属（标 *）。" % cur
	return "现有数据未记录婚姻发生时的归属，本页按当前归属统计（当前归属口径）。"


func _default_detail_text() -> String:
	var cats: Dictionary = stats.get("category_totals", {})
	var total := int(stats.get("total_marriages", 0))
	if page_mode == "clan":
		return "婚姻网络 · %s · 共 %d 段婚姻（当前有效 %d · 双方存活 %d）\n同氏族 %d · 同部落不同氏族 %d · 跨部落 %d · 无归属 %d\n口径：每段伴侣关系计 1 次；%s\n点击氏族节点或连线查看详情；拖动画布平移，滚轮缩放。" % [
			str(stats.get("window_label", "")), total,
			int(stats.get("active_marriages", 0)), int(stats.get("alive_marriages", 0)),
			int(cats.get("same_clan", 0)), int(cats.get("same_tribe", 0)), int(cats.get("cross_tribe", 0)), int(cats.get("unaffiliated", 0)),
			_attribution_note(),
		]
	var unaff: Array = stats.get("unaffiliated_clans", [])
	return "部落关系 · %s · 共 %d 段婚姻\n同氏族内部 %d · 同部落不同氏族 %d · 跨部落 %d · 无归属 %d\n无部落氏族 %d 个（存活 %d 人）\n点击部落节点展开内部氏族网络；点击氏族节点查看详情；%s" % [
		str(stats.get("window_label", "")), total,
		int(cats.get("same_clan", 0)), int(cats.get("same_tribe", 0)), int(cats.get("cross_tribe", 0)), int(cats.get("unaffiliated", 0)),
		unaff.size(), int(stats.get("unaffiliated_population", 0)),
		_attribution_note(),
	]


func _format_record_line(rec: Dictionary) -> String:
	var status_text := "有效" if bool(rec.get("active", false)) else ("结束于第 %d 年" % int(rec.get("until_year", 0)))
	var attr_mark := "" if str(rec.get("attribution", "current")) == "historical" else " · 当前归属*"
	return "第 %d 年 · %s（%s）与 %s（%s）· %s%s" % [
		int(rec.get("since_year", 0)),
		str(rec.get("name_a", "")), str(rec.get("clan_name_a", "")),
		str(rec.get("name_b", "")), str(rec.get("clan_name_b", "")),
		status_text, attr_mark,
	]


func build_clan_detail_text(clan_id: int) -> String:
	var clans: Dictionary = stats.get("clans", {})
	var info: Dictionary = clans.get(clan_id, {})
	if info.is_empty():
		return ""
	var totals: Dictionary = (stats.get("clan_totals", {}) as Dictionary).get(clan_id, {})
	var internal: Dictionary = (stats.get("internal", {}) as Dictionary).get(clan_id, {})
	var lines: Array[String] = []
	lines.append("氏族「%s」 · %s" % [str(info.get("name", "")), str(info.get("status", ""))])
	lines.append("当前存活人口：%d · 所属部落：%s" % [int(info.get("alive_population", 0)), str(info.get("tribe_name", "无部落"))])
	lines.append("婚姻统计（%s，每段伴侣关系计 1 次）：历史 %d 段 · 当前有效 %d 段 · 双方存活 %d 段" % [
		str(stats.get("window_label", "")), int(totals.get("total", 0)), int(totals.get("active", 0)), int(totals.get("alive", 0)),
	])
	lines.append("氏族内部婚姻 %d 段 · 与其他氏族 %d 段（有效 %d）· 与无氏族 %d 段" % [
		int(internal.get("total", 0)), int(totals.get("external", 0)), int(totals.get("external_active", 0)), int(totals.get("to_unaffiliated", 0)),
	])
	var aff: Array = []
	var pairs: Dictionary = stats.get("pairs", {})
	for key_v in stats.get("pair_order", []):
		var p: Dictionary = pairs.get(key_v, {})
		if p.is_empty():
			continue
		var other := -1
		if int(p.get("a", -1)) == clan_id:
			other = int(p.get("b", -1))
		elif int(p.get("b", -1)) == clan_id:
			other = int(p.get("a", -1))
		if other >= 0:
			var oinfo: Dictionary = clans.get(other, {})
			aff.append({"name": str(oinfo.get("name", "氏族 #%d" % other)), "count": int(p.get("total", 0))})
	aff.sort_custom(func(x: Dictionary, y: Dictionary) -> bool:
		if int(x["count"]) != int(y["count"]):
			return int(x["count"]) > int(y["count"])
		return str(x["name"]) < str(y["name"])
	)
	if not aff.is_empty():
		var parts: Array[String] = []
		for i in range(mini(aff.size(), 5)):
			parts.append("%s（%d 段）" % [str((aff[i] as Dictionary)["name"]), int((aff[i] as Dictionary)["count"])])
		lines.append("主要通婚氏族：%s" % "、".join(parts))
	if not bool(info.get("active", false)):
		lines.append("该氏族已解体：历史婚姻保留在统计中，当前归属不计入活跃组织。")
	lines.append("归属口径：%s" % _attribution_note())
	return "\n".join(lines)


func build_pair_detail_text(pair_key: String) -> String:
	var parts := pair_key.split("_")
	if parts.size() != 2:
		return ""
	var ca := int(parts[0])
	var cb := int(parts[1])
	var clans: Dictionary = stats.get("clans", {})
	var an := str((clans.get(ca, {}) as Dictionary).get("name", "氏族 #%d" % ca))
	var bn := str((clans.get(cb, {}) as Dictionary).get("name", "氏族 #%d" % cb))
	var records: Array = []
	for rec_v in stats.get("records", []):
		var rec: Dictionary = rec_v
		var ra := int(rec["clan_a"])
		var rb := int(rec["clan_b"])
		if ca == cb:
			if ra == ca and rb == ca:
				records.append(rec)
		elif (ra == ca and rb == cb) or (ra == cb and rb == ca):
			records.append(rec)
	var lines: Array[String] = []
	if ca == cb:
		lines.append("氏族「%s」内部婚姻 · %d 段（%s）" % [an, records.size(), str(stats.get("window_label", ""))])
	else:
		lines.append("氏族「%s」与「%s」通婚 · %d 段（%s）" % [an, bn, records.size(), str(stats.get("window_label", ""))])
	if records.is_empty():
		lines.append("该统计范围内没有婚姻记录。")
	else:
		var shown := mini(records.size(), 8)
		for i in range(shown):
			lines.append(_format_record_line(records[i] as Dictionary))
		if records.size() > shown:
			lines.append("……另有 %d 段记录" % (records.size() - shown))
	lines.append("归属口径：%s" % _attribution_note())
	return "\n".join(lines)


func build_tribe_detail_text(tribe_id: int) -> String:
	var tribes: Dictionary = stats.get("tribes", {})
	var info: Dictionary = tribes.get(tribe_id, {})
	if info.is_empty():
		return ""
	var lines: Array[String] = []
	lines.append("部落「%s」 · 存活人口 %d · 氏族 %d 个" % [
		str(info.get("name", "")), int(info.get("alive_population", 0)), int(info.get("clan_count", 0)),
	])
	var clans: Dictionary = stats.get("clans", {})
	var member_names: Array[String] = []
	for cid_v in info.get("clan_ids", []):
		var cid := int(cid_v)
		var cinfo: Dictionary = clans.get(cid, {})
		member_names.append("%s（%d 人）" % [str(cinfo.get("name", "氏族 #%d" % cid)), int(cinfo.get("alive_population", 0))])
	lines.append("内部氏族：%s" % ("、".join(member_names) if not member_names.is_empty() else "无"))
	lines.append("婚姻统计（%s）：" % str(stats.get("window_label", "")))
	lines.append("· 同部落不同氏族通婚：%d 段（有效 %d）" % [int(info.get("same_tribe_marriages", 0)), int(info.get("same_tribe_active", 0))])
	lines.append("· 与其他部落通婚：%d 段（有效 %d）" % [int(info.get("cross_tribe_marriages", 0)), int(info.get("cross_tribe_active", 0))])
	lines.append("· 氏族内部婚姻（同氏族）：%d 段（有效 %d）" % [int(info.get("clan_internal_marriages", 0)), int(info.get("clan_internal_active", 0))])
	var affines: Array = info.get("main_affines", [])
	if not affines.is_empty():
		var parts: Array[String] = []
		for av in affines:
			var ad: Dictionary = av
			parts.append("%s（%d 段）" % [str(ad.get("name", "")), int(ad.get("count", 0))])
		lines.append("主要姻亲部落：%s" % "、".join(parts))
	else:
		lines.append("主要姻亲部落：暂无")
	lines.append("归属口径：%s" % _attribution_note())
	return "\n".join(lines)


func build_tribe_pair_detail_text(pair_key: String) -> String:
	var parts := pair_key.split("_")
	if parts.size() != 2:
		return ""
	var ta := int(parts[0])
	var tb := int(parts[1])
	var tribes: Dictionary = stats.get("tribes", {})
	var an := str((tribes.get(ta, {}) as Dictionary).get("name", "部落 #%d" % ta))
	var bn := str((tribes.get(tb, {}) as Dictionary).get("name", "部落 #%d" % tb))
	var pair: Dictionary = (stats.get("tribe_pairs", {}) as Dictionary).get(pair_key, {})
	var records: Array = VisualizationData.tribe_pair_records(sim, ta, tb, window_gens, _generations)
	var lines: Array[String] = []
	lines.append("部落「%s」与「%s」通婚 · %d 段（有效 %d · %s）" % [
		an, bn, int(pair.get("total", records.size())), int(pair.get("active", 0)), str(stats.get("window_label", "")),
	])
	if records.is_empty():
		lines.append("该统计范围内没有跨部落婚姻记录。")
	else:
		var shown := mini(records.size(), 8)
		for i in range(shown):
			lines.append(_format_record_line(records[i] as Dictionary))
		if records.size() > shown:
			lines.append("……另有 %d 段记录" % (records.size() - shown))
	lines.append("归属口径：%s" % _attribution_note())
	return "\n".join(lines)


func _update_detail() -> void:
	if _detail_label == null:
		return
	if sim == null or stats.is_empty():
		_detail_label.text = "暂无氏族或部落数据"
		return
	var text := ""
	if page_mode == "clan":
		if selected_pair_key != "":
			text = build_pair_detail_text(selected_pair_key)
		elif selected_clan_id >= 0:
			text = build_clan_detail_text(selected_clan_id)
	else:
		if selected_pair_key != "":
			if selected_tribe_id >= 0:
				text = build_pair_detail_text(selected_pair_key)
			else:
				text = build_tribe_pair_detail_text(selected_pair_key)
		elif selected_clan_id >= 0:
			text = build_clan_detail_text(selected_clan_id)
		elif selected_tribe_id >= 0:
			text = build_tribe_detail_text(selected_tribe_id)
	if text == "":
		text = _default_detail_text()
	_detail_label.text = text


func _build_hover_text(node: Dictionary) -> String:
	if str(node.get("kind", "")) == "tribe":
		var lines: Array[String] = []
		lines.append("部落「%s」" % str(node.get("name", "")))
		lines.append("存活人口：%d · 氏族 %d 个" % [int(node.get("alive_population", 0)), int(node.get("clan_count", 0))])
		lines.append("内部氏族通婚：%d 段 · 跨部落通婚：%d 段" % [int(node.get("same_tribe_marriages", 0)), int(node.get("cross_tribe_marriages", 0))])
		var aff: Array = node.get("main_affines", [])
		if not aff.is_empty():
			var names: Array[String] = []
			for av in aff:
				names.append("%s（%d）" % [str((av as Dictionary).get("name", "")), int((av as Dictionary).get("count", 0))])
			lines.append("主要姻亲：%s" % "、".join(names))
		lines.append("点击展开内部氏族网络")
		return "\n".join(lines)
	var cid := int(node.get("id", -1))
	var lines2: Array[String] = []
	lines2.append("氏族「%s」" % str(node.get("name", "")))
	lines2.append("状态：%s · 当前存活 %d 人" % [str(node.get("status", "")), int(node.get("alive_population", 0))])
	lines2.append("所属部落：%s" % str(node.get("tribe_name", "无部落")))
	var totals: Dictionary = (stats.get("clan_totals", {}) as Dictionary).get(cid, {})
	lines2.append("历史婚姻：%d 段（有效 %d）" % [int(totals.get("total", 0)), int(totals.get("active", 0))])
	lines2.append("内部 %d 段 · 对外 %d 段" % [int(totals.get("internal", 0)), int(totals.get("external", 0))])
	lines2.append("点击查看详情")
	return "\n".join(lines2)


# ============ 视图变换 ============

func _view_center() -> Vector2:
	return Vector2(maxf(size.x - 380.0, 200.0) * 0.5, 64.0 + maxf(size.y - 64.0 - 12.0, 100.0) * 0.5)


func world_to_screen(world_pos: Vector2) -> Vector2:
	return _view_center() + (world_pos - pan) * zoom


func screen_to_world(screen_pos: Vector2) -> Vector2:
	return (screen_pos - _view_center()) / maxf(zoom, 0.0001) + pan


func _fit_view() -> void:
	if size.x < 10.0 or size.y < 10.0:
		return
	var max_r := 0.0
	for node_v in _nodes:
		var node: Dictionary = node_v
		max_r = maxf(max_r, Vector2(float(node["x"]), float(node["y"])).length() + float(node["radius"]) + 50.0)
	if max_r <= 1.0:
		zoom = 1.0
		pan = Vector2.ZERO
		return
	var avail_w := maxf(size.x - 380.0 - 40.0, 120.0)
	var avail_h := maxf(size.y - 64.0 - 30.0, 120.0)
	var z := minf(avail_w / (max_r * 2.0), avail_h / (max_r * 2.0))
	zoom = clampf(z, 0.35, 1.4)
	pan = Vector2.ZERO


func zoom_by(factor: float) -> void:
	zoom = clampf(zoom * factor, 0.35, 2.5)
	queue_redraw()


# ============ 命中测试与交互 ============

func _node_at(screen_pos: Vector2) -> Dictionary:
	var best: Dictionary = {}
	var best_d := 1e9
	for node_v in _nodes:
		var node: Dictionary = node_v
		var p := world_to_screen(Vector2(float(node["x"]), float(node["y"])))
		var rr := maxf(float(node["radius"]) * zoom, 14.0) + 6.0
		var d := p.distance_to(screen_pos)
		if d <= rr and d < best_d:
			best_d = d
			best = node
	return best


func _dist_point_segment(p: Vector2, a: Vector2, b: Vector2) -> float:
	var ab := b - a
	var t := 0.0
	if ab.length_squared() > 0.0001:
		t = clampf((p - a).dot(ab) / ab.length_squared(), 0.0, 1.0)
	return p.distance_to(a + ab * t)


func _edge_at(screen_pos: Vector2) -> Dictionary:
	var best: Dictionary = {}
	var best_d := 14.0
	for edge_v in _edges:
		var e: Dictionary = edge_v
		var na: Dictionary = _node_by_key.get(str(e["a_key"]), {})
		var nb: Dictionary = _node_by_key.get(str(e["b_key"]), {})
		if na.is_empty() or nb.is_empty():
			continue
		var pa := world_to_screen(Vector2(float(na["x"]), float(na["y"])))
		var pb := world_to_screen(Vector2(float(nb["x"]), float(nb["y"])))
		var d := _dist_point_segment(screen_pos, pa, pb)
		if d < best_d:
			best_d = d
			best = e
	return best


func _handle_click(screen_pos: Vector2) -> void:
	if screen_pos.y < 64.0:
		return
	var node := _node_at(screen_pos)
	if not node.is_empty():
		if str(node["kind"]) == "tribe":
			selected_tribe_id = int(node["id"])
			selected_clan_id = -1
			selected_pair_key = ""
			_layout_key = ""
			_last_signature = ""
			refresh(true)
			_fit_view()
			_update_toolbar()
		else:
			select_clan(int(node["id"]))
		return
	var edge := _edge_at(screen_pos)
	if not edge.is_empty():
		select_pair(str(edge.get("pair_key", "")))
		return
	selected_clan_id = -1
	selected_pair_key = ""
	_update_detail()
	queue_redraw()


func update_hover(screen_pos: Vector2) -> void:
	_last_mouse_pos = screen_pos
	if not visible or sim == null or (page_mode == "clan" and view_mode == "matrix"):
		return
	var node := _node_at(screen_pos)
	var edge: Dictionary = {}
	if node.is_empty():
		edge = _edge_at(screen_pos)
	var nkey := str(node.get("key", ""))
	var ekey := str(edge.get("key", ""))
	if nkey != hovered_node_key or ekey != hovered_edge_key:
		hovered_node_key = nkey
		hovered_edge_key = ekey
		_update_tooltip()
		queue_redraw()
	else:
		_position_tooltip(screen_pos)


func _update_tooltip() -> void:
	if _tooltip_panel == null:
		return
	var text := ""
	if hovered_node_key != "":
		var node: Dictionary = _node_by_key.get(hovered_node_key, {})
		if not node.is_empty():
			text = _build_hover_text(node)
	elif hovered_edge_key != "":
		var e: Dictionary = _edge_by_key.get(hovered_edge_key, {})
		if not e.is_empty():
			var a: Dictionary = _node_by_key.get(str(e.get("a_key", "")), {})
			var b: Dictionary = _node_by_key.get(str(e.get("b_key", "")), {})
			text = "%s ↔ %s\n%d 段婚姻（有效 %d）\n点击查看婚姻记录" % [
				str(a.get("name", "")), str(b.get("name", "")), int(e.get("count", 0)), int(e.get("active", 0)),
			]
	if text == "":
		_tooltip_panel.visible = false
		return
	_tooltip_label.text = text
	_tooltip_panel.visible = true
	_position_tooltip(_last_mouse_pos)


func _position_tooltip(screen_pos: Vector2) -> void:
	if _tooltip_panel == null or not _tooltip_panel.visible:
		return
	var min_size := _tooltip_panel.get_combined_minimum_size()
	var x := clampf(screen_pos.x + 18.0, 8.0, maxf(size.x - min_size.x - 8.0, 8.0))
	var y := clampf(screen_pos.y + 18.0, 64.0, maxf(size.y - min_size.y - 8.0, 64.0))
	_tooltip_panel.position = Vector2(x, y)


func _hide_tooltip() -> void:
	if _tooltip_panel != null:
		_tooltip_panel.visible = false
	hovered_node_key = ""
	hovered_edge_key = ""


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			if view_mode == "diagram":
				zoom_by(1.12)
			accept_event()
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			if view_mode == "diagram":
				zoom_by(1.0 / 1.12)
			accept_event()
		elif mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_dragging = true
				_drag_moved = false
				_press_pos = mb.position
				_last_mouse = mb.position
			else:
				_dragging = false
				if not _drag_moved:
					_handle_click(mb.position)
			accept_event()
	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if _dragging:
			var delta := mm.position - _last_mouse
			_last_mouse = mm.position
			if (mm.position - _press_pos).length() > 6.0:
				_drag_moved = true
			if _drag_moved:
				pan -= delta / maxf(zoom, 0.0001)
				_hide_tooltip()
				queue_redraw()
			accept_event()
		else:
			update_hover(mm.position)


# ============ 绘制 ============

func _draw_centered(font: Font, pos: Vector2, text: String, fs: int, color: Color) -> void:
	var tw := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	draw_string(font, Vector2(pos.x - tw * 0.5, pos.y), text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, color)


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.07, 0.06, 0.05, 1.0))
	var font := get_theme_default_font()
	if font == null:
		font = ThemeDB.fallback_font
	if page_mode == "clan" and view_mode == "matrix":
		_draw_detail_backdrop()
		return
	# 连线
	for edge_v in _edges:
		var e: Dictionary = edge_v
		var na: Dictionary = _node_by_key.get(str(e["a_key"]), {})
		var nb: Dictionary = _node_by_key.get(str(e["b_key"]), {})
		if na.is_empty() or nb.is_empty():
			continue
		var pa := world_to_screen(Vector2(float(na["x"]), float(na["y"])))
		var pb := world_to_screen(Vector2(float(nb["x"]), float(nb["y"])))
		var ra := clampf(float(na["radius"]) * zoom, 10.0, 60.0)
		var rb := clampf(float(nb["radius"]) * zoom, 10.0, 60.0)
		var dir := pb - pa
		var dist := dir.length()
		if dist <= ra + rb + 2.0:
			continue
		var dir_n := dir / dist
		var start := pa + dir_n * ra
		var end := pb - dir_n * rb
		var count := int(e.get("count", 0))
		var w := clampf(2.0 + float(count) * 1.2, 2.0, 10.0) * clampf(zoom, 0.6, 1.4)
		var col := Color(0.95, 0.62, 0.55, 0.72) if str(e["kind"]) == "clan_pair" else Color(0.88, 0.78, 0.55, 0.75)
		if selected_pair_key != "" and str(e.get("pair_key", "")) == selected_pair_key:
			col = Color(1.0, 0.84, 0.4, 0.98)
			w = maxf(w, 4.0)
		elif str(e["key"]) == hovered_edge_key:
			col = Color(1.0, 0.94, 0.78, 0.95)
		draw_line(start, end, col, w, true)
		var mid := (start + end) * 0.5
		var br := clampf(11.0 * zoom, 9.0, 16.0)
		draw_circle(mid, br, Color(0.1, 0.09, 0.08, 0.95))
		_draw_centered(font, mid + Vector2(0.0, 4.0), str(count), 12, Color(1.0, 0.93, 0.8))
	# 节点
	for node_v in _nodes:
		var node: Dictionary = node_v
		var p := world_to_screen(Vector2(float(node["x"]), float(node["y"])))
		var r := clampf(float(node["radius"]) * zoom, 10.0, 60.0)
		var key := str(node["key"])
		var col: Color = node.get("color", NEUTRAL)
		var ring: Color = node.get("ring_color", NEUTRAL)
		var active := bool(node.get("active", true))
		if str(node.get("kind", "")) == "tribe":
			var fill_t := Color(col.r * 0.55, col.g * 0.55, col.b * 0.55, 0.96)
			draw_circle(p, r, fill_t)
			draw_arc(p, r, 0.0, TAU, 36, col, maxf(3.0, 4.0 * zoom))
			var name_t := str(node.get("name", ""))
			var fs_t := int(clampf(14.0 * zoom, 10.0, 20.0))
			_draw_centered(font, p + Vector2(0.0, fs_t * 0.35), name_t, fs_t, Color(1.0, 0.96, 0.88))
			_draw_centered(font, p + Vector2(0.0, r + 18.0), "存活 %d · %d 氏族" % [int(node.get("alive_population", 0)), int(node.get("clan_count", 0))], 13, Color(0.92, 0.88, 0.78))
			_draw_centered(font, p + Vector2(0.0, r + 36.0), "内婚 %d · 外婚 %d" % [int(node.get("same_tribe_marriages", 0)), int(node.get("cross_tribe_marriages", 0))], 12, Color(0.78, 0.74, 0.66))
		else:
			var fill := Color(0.14 + col.r * 0.10, 0.13 + col.g * 0.10, 0.11 + col.b * 0.10, 0.98)
			draw_circle(p, r, fill)
			if active and int(node.get("tribe_id", -1)) >= 0:
				draw_arc(p, r + 2.0, 0.0, TAU, 32, ring, maxf(2.5, 3.6 * zoom))
			else:
				var seg := 0
				while seg < 12:
					draw_arc(p, r + 2.0, TAU * float(seg) / 12.0, TAU * (float(seg) + 0.55) / 12.0, 6, NEUTRAL, maxf(2.0, 2.6 * zoom))
					seg += 1
			var nm := str(node.get("name", ""))
			if nm != "":
				var ch := nm.substr(0, 1)
				var fs2 := int(clampf(18.0 * zoom, 11.0, 26.0))
				_draw_centered(font, p + Vector2(0.0, fs2 * 0.35), ch, fs2, Color(1.0, 0.96, 0.88))
			var name_col := Color(0.95, 0.9, 0.8) if active else Color(0.62, 0.6, 0.56)
			_draw_centered(font, p + Vector2(0.0, r + 18.0), nm, 14, name_col)
			var sub := "存活 %d" % int(node.get("alive_population", 0))
			if not active:
				sub += " · 已解体"
			else:
				sub += " · %s" % str(node.get("tribe_name", "无部落"))
			_draw_centered(font, p + Vector2(0.0, r + 35.0), sub, 11, Color(0.78, 0.74, 0.66) if active else Color(0.56, 0.54, 0.5))
		if selected_clan_id >= 0 and str(node.get("kind", "")) == "clan" and int(node.get("id", -1)) == selected_clan_id:
			draw_arc(p, r + 6.0, 0.0, TAU, 32, Color(1.0, 0.82, 0.25), 3.0)
		elif selected_tribe_id >= 0 and str(node.get("kind", "")) == "tribe" and int(node.get("id", -1)) == selected_tribe_id:
			draw_arc(p, r + 6.0, 0.0, TAU, 32, Color(1.0, 0.82, 0.25), 3.0)
		if key == hovered_node_key:
			draw_arc(p, r + 4.5, 0.0, TAU, 32, Color(1.0, 0.96, 0.85, 0.9), 2.0)
	_draw_detail_backdrop()
	if _nodes.is_empty():
		var msg := "当前条件下没有可显示的氏族"
		if page_mode == "tribe":
			msg = "尚未形成部落" if selected_tribe_id < 0 else "该部落没有活跃氏族"
		draw_string(font, Vector2(30, size.y * 0.45), msg, HORIZONTAL_ALIGNMENT_LEFT, -1, 22, Color(0.85, 0.82, 0.74))


func _draw_detail_backdrop() -> void:
	if size.y > 320.0:
		var rect := Rect2(size.x - 380.0, 64.0, 366.0, size.y - 78.0)
		draw_rect(rect, Color(0.13, 0.11, 0.09, 0.94))
		draw_rect(rect, Color(0.45, 0.38, 0.26, 0.6), false, 1.0)
