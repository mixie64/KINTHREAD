class_name SettlementScreen
extends Control
## 文明结算页面：一份可滚动的文明历史档案。
## 核心模块为亲属制度史（婚姻、继嗣、生育抚养、婚姻边界、亲属网络），
## 并以「最后，关于爱」终章收束；所有数据来自 CivilizationArchive 的只读统计。

signal continue_requested
signal return_to_menu_requested

const COL_BG := Color(0.055, 0.05, 0.043, 1.0)
const COL_BAR := Color(0.072, 0.064, 0.054, 0.98)
const COL_CARD := Color(0.105, 0.094, 0.08, 0.95)
const COL_CARD_DEEP := Color(0.085, 0.076, 0.065, 0.96)
const COL_BORDER := Color(0.4, 0.33, 0.22, 0.55)
const COL_BORDER_SOFT := Color(0.35, 0.29, 0.2, 0.38)
const COL_TEXT := Color(0.93, 0.89, 0.8)
const COL_MUTED := Color(0.68, 0.62, 0.51)
const COL_GOLD := Color(0.88, 0.71, 0.4)
const COL_GOLD_SOFT := Color(0.78, 0.64, 0.42)
const COL_ACCENT := Color(0.76, 0.4, 0.3)
const COL_TEAL := Color(0.46, 0.7, 0.72)
const COL_GREEN := Color(0.58, 0.74, 0.52)

var sim: WorldSimulator = null
var archive: Dictionary = {}
var _serif: SystemFont = null
var _header_title: Label = null
var _header_sub: Label = null
var _continue_button: Button = null
var _scroll: ScrollContainer = null
var _content: VBoxContainer = null
var _ego_view: GenealogyView = null
var _built := false


func _ready() -> void:
	UiTheme.apply(self)
	_serif = SystemFont.new()
	_serif.font_names = PackedStringArray(["Noto Serif SC", "Source Han Serif SC", "Songti SC", "STSong", "SimSun", "serif"])
	_serif.allow_system_fallback = true
	_serif.font_weight = 500
	_build_shell()
	hide()


func _build_shell() -> void:
	if _built:
		return
	_built = true
	var bg := ColorRect.new()
	bg.color = COL_BG
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)
	# 顶栏
	var bar := PanelContainer.new()
	bar.add_theme_stylebox_override("panel", _flat(COL_BAR, COL_BORDER_SOFT, 0, 26, 10, 0))
	bar.anchor_left = 0.0
	bar.anchor_right = 1.0
	bar.anchor_top = 0.0
	bar.anchor_bottom = 0.0
	bar.offset_left = 0.0
	bar.offset_right = 0.0
	bar.offset_top = 0.0
	bar.offset_bottom = 78.0
	add_child(bar)
	var bar_row := HBoxContainer.new()
	bar_row.add_theme_constant_override("separation", 18)
	bar.add_child(bar_row)
	var bar_left := VBoxContainer.new()
	bar_left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar_left.add_theme_constant_override("separation", 0)
	bar_row.add_child(bar_left)
	_header_title = _label("文明档案", 26, COL_TEXT, true)
	bar_left.add_child(_header_title)
	_header_sub = _label("", 13, COL_MUTED)
	bar_left.add_child(_header_sub)
	var bar_right := HBoxContainer.new()
	bar_right.add_theme_constant_override("separation", 10)
	bar_right.alignment = BoxContainer.ALIGNMENT_END
	bar_row.add_child(bar_right)
	_continue_button = Button.new()
	_continue_button.text = "继续观察"
	_continue_button.custom_minimum_size = Vector2(128, 44)
	_continue_button.theme_type_variation = &"PrimaryButton"
	_continue_button.add_theme_font_size_override("font_size", 18)
	_continue_button.focus_mode = Control.FOCUS_NONE
	_continue_button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_continue_button.pressed.connect(func() -> void: continue_requested.emit())
	bar_right.add_child(_continue_button)
	var menu_btn := Button.new()
	menu_btn.text = "返回主菜单"
	menu_btn.custom_minimum_size = Vector2(138, 44)
	menu_btn.theme_type_variation = &"HeaderButton"
	menu_btn.add_theme_font_size_override("font_size", 18)
	menu_btn.focus_mode = Control.FOCUS_NONE
	menu_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	menu_btn.pressed.connect(func() -> void: return_to_menu_requested.emit())
	bar_right.add_child(menu_btn)
	# 滚动区域
	_scroll = ScrollContainer.new()
	_scroll.anchor_left = 0.0
	_scroll.anchor_right = 1.0
	_scroll.anchor_top = 0.0
	_scroll.anchor_bottom = 1.0
	_scroll.offset_left = 0.0
	_scroll.offset_right = 0.0
	_scroll.offset_top = 78.0
	_scroll.offset_bottom = 0.0
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.follow_focus = true
	add_child(_scroll)
	var margin := MarginContainer.new()
	margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	margin.add_theme_constant_override("margin_left", 72)
	margin.add_theme_constant_override("margin_right", 72)
	margin.add_theme_constant_override("margin_top", 28)
	margin.add_theme_constant_override("margin_bottom", 64)
	_scroll.add_child(margin)
	_content = VBoxContainer.new()
	_content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_content.add_theme_constant_override("separation", 26)
	margin.add_child(_content)


func open(simulator: WorldSimulator, settlement_mode: String = "manual") -> void:
	sim = simulator
	archive = CivilizationArchive.build(sim, settlement_mode)
	if not archive.is_empty():
		var summary: Dictionary = archive.get("summary", {})
		summary["seed_value"] = GameManager.state.seed_value if GameManager.has_active_game() and GameManager.state != null else 0
		archive["summary"] = summary
	if _ego_view != null:
		_ego_view.visible = false
	_rebuild()
	show()
	_scroll.set_deferred("scroll_vertical", 0)


func _rebuild() -> void:
	for child in _content.get_children():
		_content.remove_child(child)
		child.queue_free()
	if archive.is_empty():
		return
	var summary: Dictionary = archive["summary"]
	var extinct := bool(archive.get("extinct", false))
	_header_title.text = str(archive.get("title", "文明档案"))
	_header_sub.text = "%s · 种子 %d · 存续 %d 年" % [str(summary.get("environment_name", "")), int(summary.get("seed_value", 0)), int(summary.get("years", 0))]
	_continue_button.visible = not extinct
	_content.add_child(_build_hero(archive))
	_content.add_child(_build_kinship_section(archive))
	_content.add_child(_build_timeline_section(archive))
	_content.add_child(_build_people_section(archive))
	_content.add_child(_build_finale_section(archive))
	_content.add_child(_build_methodology(archive))


# ============ 样式辅助 ============

func _flat(bg: Color, border: Color, radius: int = 10, mx: int = 18, my: int = 16, bw: int = 1) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(bw)
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = mx
	sb.content_margin_right = mx
	sb.content_margin_top = my
	sb.content_margin_bottom = my
	return sb


func _card(bg: Color = COL_CARD, mx: int = 20, my: int = 18, border: Color = COL_BORDER) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", _flat(bg, border, 10, mx, my, 1))
	return p


func _label(text: String, size: int, color: Color = COL_TEXT, serif: bool = false, wrap: bool = false) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	if serif and _serif != null:
		l.add_theme_font_override("font", _serif)
	if wrap:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return l


func _vbox(sep: int = 10) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", sep)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return v


func _hbox(sep: int = 14) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", sep)
	h.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return h


func _stat_tile(value: String, caption: String, value_color: Color = COL_GOLD, min_w: float = 120.0) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", _flat(Color(0.13, 0.115, 0.095, 0.9), COL_BORDER_SOFT, 8, 14, 10, 1))
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	p.custom_minimum_size = Vector2(min_w, 0)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 2)
	p.add_child(v)
	var vl := _label(value, 26, value_color, true)
	vl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(vl)
	var cl := _label(caption, 13, COL_MUTED)
	cl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(cl)
	return p


func _stat_row(items: Array, min_w: float = 120.0) -> HBoxContainer:
	var row := _hbox(10)
	for item in items:
		var arr: Array = item
		row.add_child(_stat_tile(str(arr[0]), str(arr[1]), arr[2] if arr.size() > 2 else COL_GOLD, min_w))
	return row


func _section_header(kicker: String, title: String, lead: String = "") -> VBoxContainer:
	var v := _vbox(6)
	var k := _label(kicker, 13, COL_GOLD_SOFT)
	v.add_child(k)
	v.add_child(_label(title, 36, COL_TEXT, true))
	if lead != "":
		var lead_l := _label(lead, 16, COL_MUTED, false, true)
		lead_l.add_theme_constant_override("line_spacing", 4)
		v.add_child(lead_l)
	return v


func _sub_heading(text: String, note: String = "") -> VBoxContainer:
	var v := _vbox(3)
	v.add_child(_label(text, 24, COL_GOLD, true))
	if note != "":
		v.add_child(_label(note, 14, COL_MUTED, false, true))
	return v


func _bar_row(label_text: String, value_text: String, ratio: float, color: Color) -> HBoxContainer:
	var row := _hbox(10)
	var l := _label(label_text, 15, COL_TEXT)
	l.custom_minimum_size = Vector2(132, 0)
	row.add_child(l)
	var bar := ProgressBar.new()
	bar.show_percentage = false
	bar.min_value = 0.0
	bar.max_value = 100.0
	bar.value = clampf(ratio, 0.0, 100.0)
	bar.custom_minimum_size = Vector2(0, 14)
	bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	bar.add_theme_stylebox_override("background", _flat(Color(1, 1, 1, 0.06), Color(1, 1, 1, 0.05), 4, 0, 0, 0))
	bar.add_theme_stylebox_override("fill", _flat(Color(color.r, color.g, color.b, 0.85), Color(color.r, color.g, color.b, 0.9), 4, 0, 0, 0))
	row.add_child(bar)
	var v := _label(value_text, 14, COL_MUTED)
	v.custom_minimum_size = Vector2(86, 0)
	v.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(v)
	return row


# ============ 总览 ============

func _build_hero(data: Dictionary) -> Control:
	var summary: Dictionary = data["summary"]
	var extinct := bool(data.get("extinct", false))
	var card := _card(Color(0.085, 0.076, 0.065, 0.96), 32, 26)
	var v := _vbox(14)
	card.add_child(v)
	var kicker := _label("文 明 档 案", 14, COL_GOLD_SOFT)
	v.add_child(kicker)
	var title := _label(str(data.get("title", "文明档案")), 48, COL_TEXT, true)
	v.add_child(title)
	var sub := _label("种子 %d · %s · %s · 存续 %d 年" % [
		int(summary.get("seed_value", 0)), str(summary.get("environment_name", "")),
		str(summary.get("evolution_mode", "")), int(summary.get("years", 0)),
	], 15, COL_MUTED)
	v.add_child(sub)
	var line := ColorRect.new()
	line.color = Color(COL_GOLD.r, COL_GOLD.g, COL_GOLD.b, 0.45)
	line.custom_minimum_size = Vector2(0, 1)
	v.add_child(line)
	var stats: Array = [
		["%d 年" % int(summary.get("years", 0)), "文明存续时间"],
		["%d 人" % int(summary.get("peak_population", 0)), "历史人口峰值"],
		["%d 人" % int(summary.get("total_born", 0)), "历史总出生"],
		["%d 人" % int(summary.get("total_deaths", 0)), "历史总死亡"],
		["%d 代" % int(summary.get("generations", 0)), "经历世代"],
		["%d 人" % int(summary.get("alive", 0)), "当前存活人口"],
	]
	v.add_child(_stat_row(stats, 96.0))
	var narrative := _vbox(4)
	if extinct:
		var last: Dictionary = summary.get("last_survivor", {})
		var text := "文明的人口最终归零。"
		if not last.is_empty():
			text += "最后一位居民是 %s，%s。" % [str(last.get("name", "")), str(last.get("life_text", ""))]
		if summary.has("last_clan_name"):
			text += "最后的氏族「%s」%s。" % [str(summary.get("last_clan_name", "")), ("在第 %d 年解体" % int(summary.get("last_clan_dissolved_year", 0))) if int(summary.get("last_clan_dissolved_year", -1)) >= 0 else "成为历史"]
		narrative.add_child(_label(text, 16, COL_TEXT, true, true))
		var causes: Dictionary = summary.get("death_causes", {})
		if not causes.is_empty():
			var parts: Array = []
			for k in causes.keys():
				parts.append("%s %d 人" % [_cause_label(str(k)), int(causes[k])])
			narrative.add_child(_label("记录的离世原因：" + " · ".join(parts), 14, COL_MUTED, false, true))
	else:
		var text2 := "文明仍在延续。此刻有 %d 位居民生活在这里，%d 个氏族、%d 个部落、%d 个世系仍在延续。" % [
			int(summary.get("alive", 0)), int(summary.get("clans_active", 0)),
			int(summary.get("tribes_active", 0)), int(summary.get("lineages_active", 0)),
		]
		narrative.add_child(_label(text2, 16, COL_TEXT, true, true))
		narrative.add_child(_label("你结束了这一次观察，但他们的历史还没有结束。", 14, COL_MUTED, false, true))
	v.add_child(narrative)
	return card


func _cause_label(cause: String) -> String:
	match cause:
		"old_age":
			return "寿终正寝"
		"starvation":
			return "长期饥饿"
		"unknown", "":
			return "未记录"
		_:
			return cause


# ============ 亲属制度史核心模块 ============

func _build_kinship_section(data: Dictionary) -> Control:
	var root := _vbox(22)
	root.add_child(_section_header(
		"亲 属 制 度 史",
		"他们如何成为一家人",
		"婚姻把两个人联系在一起，继嗣决定孩子属于哪个群体，抚养让没有血缘的人也成为亲人。以下统计来自这个文明真实发生过的历史。"
	))
	root.add_child(_build_marriage_block(data))
	root.add_child(_build_descent_block(data))
	root.add_child(_build_care_block(data))
	root.add_child(_build_boundaries_block(data))
	root.add_child(_build_networks_block(data))
	return root


func _build_marriage_block(data: Dictionary) -> Control:
	var marriage: Dictionary = data["marriage"]
	var card := _card()
	var v := _vbox(14)
	card.add_child(v)
	v.add_child(_sub_heading("婚姻制度史", "哪些婚姻形式被允许，又有哪些真正发生；每一种形式按实际发生的婚姻记录统计。"))
	# 四种婚姻形式卡片
	var forms_row := _hbox(12)
	for form_v in marriage.get("forms", []):
		var form: Dictionary = form_v
		var fc := PanelContainer.new()
		fc.add_theme_stylebox_override("panel", _flat(Color(0.13, 0.115, 0.095, 0.92), COL_BORDER_SOFT, 8, 16, 12, 1))
		fc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var fv := VBoxContainer.new()
		fv.add_theme_constant_override("separation", 4)
		fc.add_child(fv)
		var fname := _label(str(form.get("label", "")), 18, COL_TEXT, true)
		fv.add_child(fname)
		var status := str(form.get("status", ""))
		var status_color := COL_GREEN if status == "occurred" else (COL_GOLD_SOFT if status == "allowed_unused" else COL_MUTED)
		fv.add_child(_label(str(form.get("status_text", "")), 13, status_color))
		var cnt_row := HBoxContainer.new()
		cnt_row.add_theme_constant_override("separation", 4)
		cnt_row.alignment = BoxContainer.ALIGNMENT_BEGIN
		fv.add_child(cnt_row)
		cnt_row.add_child(_label(str(int(form.get("count", 0))), 34, COL_GOLD, true))
		var unit := _label("次记录", 13, COL_MUTED)
		unit.size_flags_vertical = Control.SIZE_SHRINK_END
		cnt_row.add_child(unit)
		var share_text := "占历史婚姻记录 %.1f%%" % float(form.get("share", 0.0)) if int(form.get("count", 0)) > 0 else ("在初始设定中开放" if bool(form.get("allowed", false)) else "未在初始设定中开放")
		fv.add_child(_label(share_text, 13, COL_MUTED))
		forms_row.add_child(fc)
	v.add_child(forms_row)
	# 图表 + 关系统计
	var mid := _hbox(14)
	v.add_child(mid)
	var chart_card := _card(COL_CARD_DEEP, 18, 14, COL_BORDER_SOFT)
	chart_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	chart_card.size_flags_stretch_ratio = 1.55
	var cv := _vbox(8)
	chart_card.add_child(cv)
	cv.add_child(_label("婚姻形式的历史分布", 18, COL_TEXT, true))
	var chart := MarriageFormChart.new()
	chart.set_data(marriage.get("year_buckets", []), sim.ticks_per_year() if sim != null else 20)
	cv.add_child(chart)
	var legend := HFlowContainer.new()
	legend.add_theme_constant_override("h_separation", 14)
	legend.add_theme_constant_override("v_separation", 4)
	for s in MarriageFormChart.SERIES:
		var item := HBoxContainer.new()
		item.add_theme_constant_override("separation", 5)
		var dot := ColorRect.new()
		dot.color = s[2]
		dot.custom_minimum_size = Vector2(10, 10)
		dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		item.add_child(dot)
		item.add_child(_label(str(s[1]), 12, COL_MUTED))
		legend.add_child(item)
	cv.add_child(legend)
	mid.add_child(chart_card)
	# 右侧统计
	var stat_card := _card(COL_CARD_DEEP, 18, 14, COL_BORDER_SOFT)
	stat_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var sv := _vbox(7)
	stat_card.add_child(sv)
	sv.add_child(_label("关系持续时间与多配偶分布", 18, COL_TEXT, true))
	var duration: Dictionary = marriage.get("duration", {})
	sv.add_child(_info_line("平均持续时间", "%.1f 年" % float(duration.get("avg_years", 0.0))))
	sv.add_child(_info_line("最长持续时间", "%.1f 年" % float(duration.get("max_years", 0.0))))
	sv.add_child(_info_line("仍在延续", "%d 段" % int(duration.get("active", 0))))
	sv.add_child(_info_line("持续十年以上", "%d 段" % int(duration.get("long_lasting", 0))))
	var poly: Dictionary = marriage.get("polygamy", {})
	sv.add_child(_info_line("曾拥有多位伴侣", "%d 人（男 %d · 女 %d）" % [int(poly.get("multi_people", 0)), int(poly.get("men_multi", 0)), int(poly.get("women_multi", 0))]))
	sv.add_child(_info_line("同时伴侣数峰值", "%d 位" % int(poly.get("max_partners", 0))))
	var dist_text := _distribution_text(poly.get("distribution", {}))
	if dist_text != "":
		var dl := _label("同时伴侣数分布：" + dist_text, 13, COL_MUTED, false, true)
		sv.add_child(dl)
	var groups: Dictionary = marriage.get("groups", {})
	if int(groups.get("total", 0)) > 0 or marriage.get("allowed_forms", []).has("group_marriage"):
		sv.add_child(_info_line("群婚集团", "历史 %d 个 · 延续中 %d 个 · 最大 %d 人" % [int(groups.get("total", 0)), int(groups.get("active", 0)), int(groups.get("max_members", 0))]))
		sv.add_child(_info_line("集团成员变化", "形成 %d · 扩大 %d · 缩减 %d · 解散 %d" % [int(groups.get("formed_events", 0)), int(groups.get("expanded_events", 0)), int(groups.get("shrunk_events", 0)), int(groups.get("dissolved_events", 0))]))
	mid.add_child(stat_card)
	# 婚姻制度历史时间轴
	v.add_child(_build_marriage_timeline(data))
	return card


func _distribution_text(dist: Dictionary) -> String:
	var keys: Array = dist.keys()
	keys.sort()
	var parts: Array = []
	for k in keys:
		parts.append("%d 位：%d 人" % [int(k), int(dist[k])])
	return " · ".join(parts)


func _info_line(caption: String, value: String) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	var l := _label(caption, 14, COL_MUTED)
	l.custom_minimum_size = Vector2(128, 0)
	row.add_child(l)
	var v := _label(value, 14, COL_TEXT)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	row.add_child(v)
	return row


func _build_marriage_timeline(data: Dictionary) -> Control:
	var all_nodes: Array = data.get("timeline", [])
	var filtered: Array = []
	for node_v in all_nodes:
		var node: Dictionary = node_v
		var cat := str(node.get("category", ""))
		if cat == "marriage" or cat == "group_marriage" or cat == "institution":
			filtered.append(node)
	var box := _card(COL_CARD_DEEP, 18, 14, COL_BORDER_SOFT)
	var v := _vbox(8)
	box.add_child(v)
	v.add_child(_label("婚姻制度历史时间轴", 18, COL_TEXT, true))
	v.add_child(_label("按真实发生时间排列婚姻形成、群婚集团变化与亲属制度演变。点击节点可查看当时的人口与组织状况。", 13, COL_MUTED, false, true))
	var tl := SettlementTimeline.new()
	tl.set_meta("ticks_per_year", sim.ticks_per_year() if sim != null else 20)
	tl.set_nodes(filtered, maxi(int(data["summary"].get("ticks", 0)), 1))
	v.add_child(tl)
	var info := _label("", 14, COL_TEXT, false, true)
	v.add_child(info)
	_update_timeline_info(info, filtered, tl.selected_index)
	tl.node_selected.connect(_on_timeline_selected.bind(info, filtered))
	if filtered.is_empty():
		info.text = "这段历史中尚未出现婚姻或制度节点。"
	return box


func _on_timeline_selected(idx: int, info: Label, nodes: Array) -> void:
	_update_timeline_info(info, nodes, idx)


func _update_timeline_info(info: Label, nodes: Array, idx: int) -> void:
	if idx < 0 or idx >= nodes.size():
		info.text = ""
		return
	var node: Dictionary = nodes[idx]
	var snap: Dictionary = node.get("snapshot", {})
	info.text = "第 %d 年 · %s\n%s\n当时：人口 %d · 氏族 %d · 部落 %d · 世系 %d · 婚姻关系 %d · 亲属关系边 %d" % [
		int(node.get("year", 0)), str(node.get("label", "")), str(node.get("text", "")),
		int(snap.get("population", 0)), int(snap.get("clans", 0)), int(snap.get("tribes", 0)),
		int(snap.get("lineages", 0)), int(snap.get("marriages", 0)), int(snap.get("kin_edges", 0)),
	]


func _build_descent_block(data: Dictionary) -> Control:
	var descent: Dictionary = data["descent"]
	var card := _card()
	var v := _vbox(14)
	card.add_child(v)
	v.add_child(_sub_heading("继嗣与血缘认定史", "一个孩子出生以后，社会如何确定他属于哪个群体？"))
	var cols := _hbox(14)
	v.add_child(cols)
	# 出生时的继嗣规则
	var left := _card(COL_CARD_DEEP, 18, 14, COL_BORDER_SOFT)
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var lv := _vbox(8)
	left.add_child(lv)
	lv.add_child(_label("出生时实际采用的继嗣规则", 17, COL_TEXT, true))
	var births_rules: Array = descent.get("births_by_rule", [])
	if births_rules.is_empty():
		lv.add_child(_label("尚无出生记录。", 14, COL_MUTED))
	else:
		for br_v in births_rules:
			var br: Dictionary = br_v
			lv.add_child(_bar_row(str(br.get("label", "")), "%d 人 · %.1f%%" % [int(br.get("count", 0)), float(br.get("share", 0.0))], float(br.get("share", 0.0)), COL_GOLD))
	cols.add_child(left)
	# 当前氏族继嗣规则
	var right := _card(COL_CARD_DEEP, 18, 14, COL_BORDER_SOFT)
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var rv := _vbox(8)
	right.add_child(rv)
	rv.add_child(_label("当前氏族实行的继嗣规则", 17, COL_TEXT, true))
	var current_rules: Array = descent.get("current_clans_by_rule", [])
	if current_rules.is_empty():
		rv.add_child(_label("当前没有活跃氏族。", 14, COL_MUTED))
	else:
		var total_clans := 0
		for cr_v in current_rules:
			total_clans += int((cr_v as Dictionary).get("count", 0))
		for cr_v2 in current_rules:
			var cr: Dictionary = cr_v2
			var ratio := float(int(cr.get("count", 0))) * 100.0 / float(maxi(total_clans, 1))
			rv.add_child(_bar_row(str(cr.get("label", "")), "%d 个氏族" % int(cr.get("count", 0)), ratio, COL_TEAL))
	cols.add_child(right)
	# 世系统计
	var ls: Dictionary = descent.get("lineage_stats", {})
	v.add_child(_stat_row([
		["%d 个" % int(ls.get("total", 0)), "世系总数"],
		["%d 个" % int(ls.get("active", 0)), "仍在延续", COL_GREEN],
		["%d 个" % int(ls.get("split", 0)), "已分裂"],
		["%d 个" % int(ls.get("dissolved", 0)), "已消亡", COL_MUTED],
		["%d 代" % int(ls.get("max_generations", 0)), "最长延续"],
		["%d 人" % int(ls.get("max_members", 0)), "最大世系规模"],
	], 96.0))
	# 世系列表
	var lins: Array = descent.get("lineages", [])
	if not lins.is_empty():
		var list_card := _card(COL_CARD_DEEP, 18, 12, COL_BORDER_SOFT)
		var list_v := _vbox(6)
		list_card.add_child(list_v)
		list_v.add_child(_label("世系档案", 17, COL_TEXT, true))
		var head := _hbox(10)
		head.add_child(_fixed_label("世系", 15, COL_MUTED, 230))
		head.add_child(_fixed_label("状态", 15, COL_MUTED, 80))
		head.add_child(_fixed_label("成员", 15, COL_MUTED, 64))
		head.add_child(_fixed_label("延续代数", 15, COL_MUTED, 84))
		head.add_child(_fixed_label("存续年代", 15, COL_MUTED, 200))
		list_v.add_child(head)
		var shown := mini(lins.size(), 10)
		for i in range(shown):
			var l: Dictionary = lins[i]
			var row := _hbox(10)
			var name_text := str(l.get("name", ""))
			if int(l.get("generations", 0)) == int(ls.get("max_generations", 0)) and i == 0:
				name_text += "  · 延续最久"
			row.add_child(_fixed_label(name_text, 15, COL_TEXT, 230))
			var status_text := str(l.get("status_text", ""))
			var status_color := COL_GREEN if bool(l.get("active", false)) else COL_MUTED
			row.add_child(_fixed_label(status_text, 15, status_color, 80))
			row.add_child(_fixed_label("%d 人" % int(l.get("members", 0)), 15, COL_TEXT, 64))
			row.add_child(_fixed_label("%d 代" % int(l.get("generations", 0)), 15, COL_GOLD, 84))
			var years_text := "第 %d 年" % int(l.get("created_year", 0))
			if int(l.get("dissolved_year", -1)) >= 0:
				years_text += " – 第 %d 年" % int(l.get("dissolved_year", 0))
			else:
				years_text += " – 至今"
			row.add_child(_fixed_label(years_text, 15, COL_MUTED, 200))
			list_v.add_child(row)
		if lins.size() > shown:
			list_v.add_child(_label("仅列出前 %d 个世系（按延续代数与成员规模排序）。" % shown, 13, COL_MUTED))
		v.add_child(list_card)
	# 继嗣规则变化历史
	var history: Array = descent.get("rules_history", [])
	if not history.is_empty():
		var h_card := _card(COL_CARD_DEEP, 18, 12, COL_BORDER_SOFT)
		var hv := _vbox(6)
		h_card.add_child(hv)
		hv.add_child(_label("继嗣规则的历次变化", 17, COL_TEXT, true))
		for ev_v in history:
			var ev: Dictionary = ev_v
			var text := str(ev.get("text", ""))
			if bool(ev.get("descent_changed", false)):
				text = "第 %d 年 · 氏族「%s」的继嗣规则由「%s」变为「%s」。" % [int(ev.get("year", 0)), str(ev.get("clan_name", "")), str(ev.get("old_label", "")), str(ev.get("new_label", ""))]
			hv.add_child(_label(text, 14, COL_MUTED, false, true))
		v.add_child(h_card)
	return card


func _fixed_label(text: String, size: int, color: Color, width: float) -> Label:
	var l := _label(text, size, color)
	l.custom_minimum_size = Vector2(width, 0)
	l.clip_text = true
	return l


func _build_care_block(data: Dictionary) -> Control:
	var care: Dictionary = data["care"]
	var card := _card()
	var v := _vbox(14)
	card.add_child(v)
	v.add_child(_sub_heading("生育、抚养与社会亲属关系史", "血缘给出出生，照料给出成长。生物父母与社会父母是两种不同的关系，被分别记录。"))
	var survival: Dictionary = care.get("survival", {})
	var tiles1 := _stat_row([
		["%d 人" % int(care.get("births", 0)), "历史出生人数"],
		["%d 人" % int(care.get("bio_complete", 0)), "生物父母完整", COL_GOLD],
		["%d 人" % (int(care.get("bio_partial", 0)) + int(care.get("bio_missing", 0))), "生物父母信息不完整", COL_MUTED],
		["%d 次" % int(care.get("adoptions", 0)), "收养关系", COL_TEAL],
	], 96.0)
	v.add_child(tiles1)
	var tiles2 := _stat_row([
		["%d 段" % int(care.get("step_relations", 0)), "继亲关系", COL_TEAL],
		["%d 人" % int(care.get("social_parents_count", 0)), "社会父母"],
		["%d 人" % int(care.get("caregivers_count", 0)), "承担照料者"],
		["%d 条" % int(care.get("care_edges", 0)), "照料关系"],
	], 96.0)
	v.add_child(tiles2)
	var cols := _hbox(14)
	v.add_child(cols)
	# 左：生物 vs 社会 + 照料持续
	var left := _card(COL_CARD_DEEP, 18, 14, COL_BORDER_SOFT)
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var lv := _vbox(8)
	left.add_child(lv)
	lv.add_child(_label("生物亲缘与社会亲缘", 17, COL_TEXT, true))
	lv.add_child(_label("生物父母：通过出生时的生物亲子关系确定，共 %d 名孩子拥有完整记录，%d 名信息不完整。" % [int(care.get("bio_complete", 0)), int(care.get("bio_partial", 0)) + int(care.get("bio_missing", 0))], 14, COL_TEXT, false, true))
	lv.add_child(_label("社会父母：通过收养或继亲关系承担父母身份，共 %d 人，涉及 %d 条社会亲子关系。" % [int(care.get("social_parents_count", 0)), int(care.get("social_edges", 0))], 14, COL_TEXT, false, true))
	var care_durs: Array = care.get("care_durations", [])
	if care_durs.is_empty():
		lv.add_child(_label("照料关系：尚无记录。", 14, COL_MUTED))
	else:
		var dur_parts: Array = []
		for cd_v in care_durs:
			var cd: Dictionary = cd_v
			dur_parts.append("%s %d 条（平均 %.1f 年，最长 %.1f 年）" % [str(cd.get("label", "")), int(cd.get("count", 0)), float(cd.get("avg_years", 0.0)), float(cd.get("max_years", 0.0))])
		lv.add_child(_label("照料关系持续时间：" + "；".join(dur_parts) + "。", 14, COL_MUTED, false, true))
	cols.add_child(left)
	# 右：子女存活成长
	var right := _card(COL_CARD_DEEP, 18, 14, COL_BORDER_SOFT)
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var rv := _vbox(8)
	right.add_child(rv)
	rv.add_child(_label("子女存活与成长", 17, COL_TEXT, true))
	rv.add_child(_info_line("存活至今", "%d 人" % int(survival.get("alive", 0))))
	rv.add_child(_info_line("已去世", "%d 人" % int(survival.get("dead", 0))))
	rv.add_child(_info_line("成长至成年", "%d 人（%.0f 岁以上）" % [int(survival.get("reached_growth", 0)), float(care.get("growth_age", 14.0))]))
	rv.add_child(_info_line("幼年夭折", "%d 人" % int(survival.get("died_before_growth", 0))))
	cols.add_child(right)
	# 代表性个体
	var rep: Dictionary = care.get("representative", {})
	if not rep.is_empty():
		var rep_card := _card(Color(0.12, 0.105, 0.088, 0.94), 18, 14, Color(0.46, 0.38, 0.25, 0.6))
		var rrow := _hbox(18)
		rep_card.add_child(rrow)
		var diagram := MiniKinDiagram.new()
		diagram.set_agent(sim, int(rep.get("ego_id", -1)))
		rrow.add_child(diagram)
		var info := _vbox(5)
		info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		rrow.add_child(info)
		info.add_child(_label("一个同时拥有生物父母与社会父母的孩子", 17, COL_GOLD, true))
		info.add_child(_label("%s · %s" % [str(rep.get("name", "")), str(rep.get("life_text", ""))], 15, COL_TEXT))
		var rels: Array = rep.get("relations", [])
		if not rels.is_empty():
			info.add_child(_label(" · ".join(rels), 14, COL_MUTED, false, true))
		var btn := _ego_button(int(rep.get("ego_id", -1)))
		var btn_row := HBoxContainer.new()
		btn_row.add_child(btn)
		info.add_child(btn_row)
		v.add_child(rep_card)
	return card


func _build_boundaries_block(data: Dictionary) -> Control:
	var b: Dictionary = data["boundaries"]
	var card := _card()
	var v := _vbox(12)
	card.add_child(v)
	v.add_child(_sub_heading("近亲婚配与婚姻边界", "婚姻是否跨越了血缘、氏族与部落的边界。"))
	if not bool(b.get("has_data", false)):
		v.add_child(_label("这段历史中尚未出现婚姻记录。", 15, COL_MUTED))
		return card
	v.add_child(_stat_row([
		["%d 段" % int(b.get("total_marriages", 0)), "婚姻记录总数"],
		["%d 段" % int(b.get("near_kin", 0)), "近亲婚配（≤4 步）", COL_ACCENT if int(b.get("near_kin", 0)) > 0 else COL_GOLD],
		["%d 段" % int(b.get("cross_clan", 0)), "跨氏族婚姻", COL_TEAL],
		["%d 段" % int(b.get("cross_tribe", 0)), "跨部落婚姻", COL_TEAL],
		["%d 个" % int(b.get("involved_clans", 0)), "涉及的氏族"],
		["%d 个" % int(b.get("involved_lineages", 0)), "涉及的世系"],
	], 96.0))
	var cols := _hbox(14)
	v.add_child(cols)
	var left := _card(COL_CARD_DEEP, 18, 14, COL_BORDER_SOFT)
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var lv := _vbox(8)
	left.add_child(lv)
	lv.add_child(_label("血缘距离分布", 17, COL_TEXT, true))
	var dists: Array = b.get("by_distance", [])
	if dists.is_empty():
		lv.add_child(_label("未发现存在血缘关系的婚配记录。", 14, COL_MUTED))
	else:
		var total := maxi(int(b.get("total_marriages", 0)), 1)
		for d_v in dists:
			var d: Dictionary = d_v
			lv.add_child(_bar_row(str(d.get("label", "")), "%d 段" % int(d.get("count", 0)), float(int(d.get("count", 0))) * 100.0 / float(total), COL_ACCENT))
		lv.add_child(_label("无血缘关系：%d 段" % int(b.get("unrelated", 0)), 13, COL_MUTED))
	cols.add_child(left)
	var right := _card(COL_CARD_DEEP, 18, 14, COL_BORDER_SOFT)
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var rv := _vbox(8)
	right.add_child(rv)
	rv.add_child(_label("氏族与部落边界", 17, COL_TEXT, true))
	rv.add_child(_info_line("同氏族婚姻", "%d 段" % int(b.get("same_clan", 0))))
	rv.add_child(_info_line("跨氏族婚姻", "%d 段" % int(b.get("cross_clan", 0))))
	rv.add_child(_info_line("同部落婚姻", "%d 段" % int(b.get("same_tribe", 0))))
	rv.add_child(_info_line("跨部落婚姻", "%d 段" % int(b.get("cross_tribe", 0))))
	if int(b.get("unknown_clan", 0)) > 0:
		rv.add_child(_label("另有 %d 段婚姻缺少当时的组织归属快照，未计入同/跨氏族与部落统计。" % int(b.get("unknown_clan", 0)), 13, COL_MUTED, false, true))
	cols.add_child(right)
	var near_list: Array = b.get("near_kin_list", [])
	if not near_list.is_empty():
		var nl := _vbox(4)
		nl.add_child(_label("近亲婚配记录", 16, COL_TEXT, true))
		for item_v in near_list.slice(0, 6):
			var item: Dictionary = item_v
			nl.add_child(_label("第 %d 年 · %s 与 %s（%s，%d 步血亲）" % [int(item.get("year", 0)), str(item.get("a", "")), str(item.get("b", "")), str(item.get("relation", "")), int(item.get("distance", 0))], 14, COL_MUTED))
		v.add_child(nl)
	return card


func _build_networks_block(data: Dictionary) -> Control:
	var networks: Array = data.get("networks", [])
	var card := _card()
	var v := _vbox(12)
	card.add_child(v)
	v.add_child(_sub_heading("亲属网络的历史形态", "从这个文明中挑选出几种有代表性的关系网络。点击任意一张系谱图，进入以该居民为中心的 Ego 观察视角。"))
	if networks.is_empty():
		v.add_child(_label("尚无可以展示的亲属网络。", 14, COL_MUTED))
		return card
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 14)
	grid.add_theme_constant_override("v_separation", 14)
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for net_v in networks:
		var net: Dictionary = net_v
		grid.add_child(_network_card(net))
	v.add_child(grid)
	return card


func _network_card(net: Dictionary) -> PanelContainer:
	var ego_id := int(net.get("ego_id", -1))
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", _flat(COL_CARD_DEEP, COL_BORDER_SOFT, 8, 16, 12, 1))
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	p.mouse_filter = Control.MOUSE_FILTER_STOP
	p.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	p.gui_input.connect(_on_card_gui_input.bind(ego_id))
	var v := _vbox(5)
	p.add_child(v)
	v.add_child(_label(str(net.get("title", "")), 18, COL_GOLD, true))
	v.add_child(_label("%s · %s" % [str(net.get("ego_name", "")), str(net.get("life_text", ""))], 14, COL_MUTED))
	var desc := _label(str(net.get("description", "")), 15, COL_TEXT, false, true)
	v.add_child(desc)
	var body := _hbox(12)
	v.add_child(body)
	var diagram := MiniKinDiagram.new()
	diagram.set_agent(sim, ego_id)
	body.add_child(diagram)
	var side := _vbox(4)
	side.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_child(side)
	side.add_child(_label("亲属关系 %d 人" % int(net.get("kin_count", 0)), 14, COL_GOLD_SOFT))
	side.add_child(_label("以 %s 为中心" % str(net.get("ego_name", "")), 13, COL_MUTED, false, true))
	var btn := _ego_button(ego_id)
	var btn_row := HBoxContainer.new()
	btn_row.add_child(btn)
	side.add_child(btn_row)
	return p


func _ego_button(ego_id: int) -> Button:
	var btn := Button.new()
	btn.text = "进入 Ego 视角"
	btn.custom_minimum_size = Vector2(142, 36)
	btn.theme_type_variation = &"HeaderButton"
	btn.add_theme_font_size_override("font_size", 14)
	btn.focus_mode = Control.FOCUS_NONE
	btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	btn.pressed.connect(func() -> void: _on_ego_requested(ego_id))
	return btn


func _on_card_gui_input(event: InputEvent, ego_id: int) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
			_on_ego_requested(ego_id)


func _on_ego_requested(agent_id: int) -> void:
	if sim == null or agent_id < 0:
		return
	if _ego_view == null:
		_ego_view = GenealogyView.new()
		_ego_view.name = "SettlementEgoView"
		add_child(_ego_view)
		_ego_view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_ego_view.z_index = 200
	_ego_view.open(sim)
	_ego_view.enter_ego_mode(agent_id)


# ============ 亲属制度历史时间轴 ============

func _build_timeline_section(data: Dictionary) -> Control:
	var card := _card()
	var v := _vbox(12)
	card.add_child(v)
	v.add_child(_section_header(
		"时 间 轴",
		"亲属制度历史时间轴",
		"婚姻、出生、收养、继嗣规则变化，以及世系、氏族与部落的形成、分裂、联合和解体，按真实发生时间排列。点击任意节点，查看当时的人口、亲属网络与组织结构。"
	))
	var legend := HFlowContainer.new()
	legend.add_theme_constant_override("h_separation", 14)
	legend.add_theme_constant_override("v_separation", 6)
	var legend_items := [
		["marriage", "婚姻"], ["group_marriage", "群婚"], ["birth", "出生"],
		["adoption", "收养"], ["step", "继亲"], ["institution", "制度"],
		["lineage", "世系"], ["clan", "氏族"], ["tribe", "部落"],
		["split", "分裂"], ["merge", "联合"], ["dissolve", "解体"],
	]
	for item_v in legend_items:
		var item: Array = item_v
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 5)
		var dot := ColorRect.new()
		dot.color = SettlementTimeline.CATEGORY_COLORS.get(str(item[0]), COL_GOLD)
		dot.custom_minimum_size = Vector2(10, 10)
		dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		h.add_child(dot)
		h.add_child(_label(str(item[1]), 13, COL_MUTED))
		legend.add_child(h)
	v.add_child(legend)
	var nodes: Array = data.get("timeline", [])
	var tl := SettlementTimeline.new()
	var ticks := int(data["summary"].get("ticks", 0))
	tl.set_meta("ticks_per_year", sim.ticks_per_year() if sim != null else 20)
	tl.set_nodes(nodes, maxi(ticks, 1))
	v.add_child(tl)
	var info_card := _card(COL_CARD_DEEP, 16, 12, COL_BORDER_SOFT)
	var info := _label("", 15, COL_TEXT, false, true)
	info.add_theme_constant_override("line_spacing", 4)
	info_card.add_child(info)
	v.add_child(info_card)
	_update_timeline_info(info, nodes, tl.selected_index)
	tl.node_selected.connect(_on_timeline_selected.bind(info, nodes))
	return card


# ============ 重要人物 ============

func _build_people_section(data: Dictionary) -> Control:
	var card := _card()
	var v := _vbox(12)
	card.add_child(v)
	v.add_child(_section_header(
		"重 要 人 物",
		"爱与关系的具体呈现",
		"这些称号全部由真实模拟数据计算：出生时间、寿命、子女与后代数量、照料关系与亲属关系数量。数据记录的是关系与行为，不替任何人断言内心的情感。"
	))
	var people: Array = data.get("people", [])
	if people.is_empty():
		v.add_child(_label("尚无居民记录。", 14, COL_MUTED))
		return card
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 14)
	grid.add_theme_constant_override("v_separation", 14)
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for person_v in people:
		var person: Dictionary = person_v
		grid.add_child(_person_card(person))
	v.add_child(grid)
	return card


func _person_card(person: Dictionary) -> PanelContainer:
	var ego_id := int(person.get("agent_id", -1))
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", _flat(COL_CARD_DEEP, COL_BORDER_SOFT, 8, 16, 12, 1))
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	p.mouse_filter = Control.MOUSE_FILTER_STOP
	p.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	p.gui_input.connect(_on_card_gui_input.bind(ego_id))
	var v := _vbox(5)
	p.add_child(v)
	v.add_child(_label(str(person.get("title", "")), 14, COL_GOLD_SOFT))
	v.add_child(_label(str(person.get("name", "")), 26, COL_TEXT, true))
	v.add_child(_label(str(person.get("life_text", "")), 14, COL_MUTED))
	v.add_child(_label(str(person.get("detail", "")), 15, COL_TEXT, false, true))
	var body := _hbox(12)
	v.add_child(body)
	var diagram := MiniKinDiagram.new()
	diagram.set_agent(sim, ego_id)
	body.add_child(diagram)
	var side := _vbox(4)
	side.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_child(side)
	side.add_child(_label("亲属关系 %d 人" % int(person.get("kin_count", 0)), 14, COL_GOLD_SOFT))
	var main: Array = person.get("main_relations", [])
	if not main.is_empty():
		var rel := _label(" · ".join(main), 13, COL_MUTED, false, true)
		side.add_child(rel)
	var btn_row := HBoxContainer.new()
	btn_row.add_child(_ego_button(ego_id))
	side.add_child(btn_row)
	return p


# ============ 终章 ============

func _build_finale_section(data: Dictionary) -> Control:
	var finale: Dictionary = data["finale"]
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", _flat(Color(0.065, 0.058, 0.048, 0.99), Color(0.62, 0.5, 0.3, 0.65), 12, 46, 40, 2))
	panel.custom_minimum_size = Vector2(0, 0)
	var backdrop := Control.new()
	backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	backdrop.draw.connect(_draw_finale_backdrop.bind(backdrop))
	panel.add_child(backdrop)
	var v := _vbox(18)
	panel.add_child(v)
	v.add_child(_label("终 章", 14, COL_GOLD_SOFT))
	v.add_child(_label(str(finale.get("title", "最后，关于爱")), 46, COL_GOLD, true))
	var line := ColorRect.new()
	line.color = Color(COL_GOLD.r, COL_GOLD.g, COL_GOLD.b, 0.5)
	line.custom_minimum_size = Vector2(76, 2)
	line.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	v.add_child(line)
	for para_v in finale.get("paragraphs", []):
		var para := _label(str(para_v), 20, Color(0.91, 0.88, 0.8), true, true)
		para.add_theme_constant_override("line_spacing", 10)
		v.add_child(para)
	var facts_row := HFlowContainer.new()
	facts_row.add_theme_constant_override("h_separation", 10)
	facts_row.add_theme_constant_override("v_separation", 8)
	for fact_v in finale.get("facts", []):
		var chip := PanelContainer.new()
		chip.add_theme_stylebox_override("panel", _flat(Color(0.16, 0.135, 0.1, 0.8), Color(0.6, 0.48, 0.28, 0.55), 14, 12, 5, 1))
		chip.add_child(_label(str(fact_v), 13, COL_GOLD_SOFT))
		facts_row.add_child(chip)
	v.add_child(facts_row)
	return panel


func _draw_finale_backdrop(ctrl: Control) -> void:
	# 淡化的系谱线条背景：确定性生成，不抢文字
	var w := ctrl.size.x
	var h := ctrl.size.y
	if w <= 1.0 or h <= 1.0:
		return
	var pts: Array = []
	for i in range(22):
		var px := w * (0.04 + 0.92 * fposmod(sin(float(i) * 12.9898) * 43758.5453, 1.0))
		var py := h * (0.06 + 0.88 * fposmod(sin(float(i) * 78.233 + 1.7) * 24634.6345, 1.0))
		pts.append(Vector2(px, py))
	var col_line := Color(0.82, 0.68, 0.42, 0.055)
	var col_dot := Color(0.88, 0.74, 0.46, 0.10)
	for i in range(pts.size()):
		var a: Vector2 = pts[i]
		for j in range(i + 1, pts.size()):
			var b: Vector2 = pts[j]
			if a.distance_to(b) < minf(w, h) * 0.34:
				ctrl.draw_line(a, b, col_line, 1.0, true)
	for p_v in pts:
		ctrl.draw_circle(p_v, 2.2, col_dot)


# ============ 统计口径 ============

func _build_methodology(data: Dictionary) -> Control:
	var card := _card(COL_CARD_DEEP, 22, 16, COL_BORDER_SOFT)
	var v := _vbox(8)
	card.add_child(v)
	v.add_child(_label("统计口径与数据来源", 18, COL_GOLD_SOFT, true))
	v.add_child(_label("数据来源：Genealogy（亲子/伴侣/照料关系边与群婚集团）、WorldHistory（历史事件）、Agent / Family / Lineage / Clan / Tribe 与模拟统计账目。结算页面只读，不改变游戏世界状态。", 13, COL_MUTED, false, true))
	for line_v in data.get("methodology", []):
		var l := _label("· " + str(line_v), 13, COL_MUTED, false, true)
		l.add_theme_constant_override("line_spacing", 3)
		v.add_child(l)
	return card
