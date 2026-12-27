class_name InstitutionView
extends Control
## B6 社会制度观察面板：五类亲属制度（婚姻/继嗣/居住/照料与收养/成员资格）、氏族与部落制度比较、制度历史与已有命令的玩家干预。
## 只读统计来自 VisualizationData；修改仅通过 CommandSystem 已支持的 set_clan_institution / set_organization_rule 执行。

signal close_requested

const VIEW_MODES := ["overview", "compare", "history", "achievements"]
const VIEW_LABELS := {"overview": "制度总览", "compare": "制度比较", "history": "制度历史", "achievements": "制度发现"}
const ACH_CATEGORIES := [
	["all", "全部发现"], ["descent", "继嗣 Descent"], ["marriage", "婚姻 Marriage"],
	["residence", "居住 Residence"], ["care", "照料 Care"], ["alliance", "联盟 Alliance"], ["composite", "复合 Composite"],
]

var sim: WorldSimulator = null
var org_type: String = "clan"
var org_id: int = -1
var compare_a: int = -1
var compare_b: int = -1
var view_mode: String = "overview"
var ach_filter: String = "all"
var stats: Dictionary = {}
var compare_data: Dictionary = {}
var history_entries: Array = []
var pending_change: Dictionary = {}

var _last_signature: String = ""
var _toolbar: HFlowContainer
var _org_type_button: Button
var _org_button: Button
var _compare_a_button: Button
var _compare_b_button: Button
var _view_button: Button
var _ach_button: Button
var _close_button: Button
var _scroll: ScrollContainer
var _content: VBoxContainer
var _confirm_panel: PanelContainer
var _confirm_label: Label
var _confirm_ok: Button
var _confirm_cancel: Button


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = true
	_build_ui()
	visible = false


func _make_button(node_name: String, text: String, callback: Callable, min_width: float = 0.0) -> Button:
	var b := Button.new()
	b.name = node_name
	b.text = text
	b.theme_type_variation = &"HeaderButton"
	b.custom_minimum_size = Vector2(min_width, 44)
	b.add_theme_font_size_override("font_size", 14)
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
	_org_type_button = _make_button("OrgTypeButton", "对象：氏族", cycle_org_type, 104)
	_org_button = _make_button("OrgButton", "组织：—", cycle_org, 140)
	_compare_a_button = _make_button("CompareAButton", "甲：—", func() -> void: cycle_compare(0), 118)
	_compare_b_button = _make_button("CompareBButton", "乙：—", func() -> void: cycle_compare(1), 118)
	_view_button = _make_button("ViewButton", "视图：制度总览", cycle_view_mode, 132)
	_ach_button = _make_button("AchievementsButton", "制度发现", open_achievements, 96)
	_close_button = _make_button("CloseButton", "关闭", func() -> void: close_requested.emit(), 60)

	_scroll = ScrollContainer.new()
	_scroll.name = "ContentScroll"
	_scroll.anchor_left = 0.0
	_scroll.anchor_right = 1.0
	_scroll.anchor_top = 0.0
	_scroll.anchor_bottom = 1.0
	_scroll.offset_left = 12
	_scroll.offset_right = -12
	_scroll.offset_top = 66
	_scroll.offset_bottom = -12
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	add_child(_scroll)
	_content = VBoxContainer.new()
	_content.name = "Content"
	_content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_content.add_theme_constant_override("separation", 8)
	_scroll.add_child(_content)

	_confirm_panel = PanelContainer.new()
	_confirm_panel.name = "ConfirmPanel"
	_confirm_panel.anchor_left = 0.5
	_confirm_panel.anchor_right = 0.5
	_confirm_panel.anchor_top = 1.0
	_confirm_panel.anchor_bottom = 1.0
	_confirm_panel.offset_left = -390.0
	_confirm_panel.offset_right = 390.0
	_confirm_panel.offset_top = -242.0
	_confirm_panel.offset_bottom = -18.0
	_confirm_panel.z_index = 40
	_confirm_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_confirm_panel.visible = false
	var cstyle := StyleBoxFlat.new()
	cstyle.bg_color = Color(0.12, 0.1, 0.08, 0.98)
	cstyle.border_color = Color(0.85, 0.68, 0.36, 0.95)
	cstyle.set_border_width_all(2)
	cstyle.set_corner_radius_all(8)
	cstyle.content_margin_left = 14
	cstyle.content_margin_right = 14
	cstyle.content_margin_top = 10
	cstyle.content_margin_bottom = 10
	_confirm_panel.add_theme_stylebox_override("panel", cstyle)
	add_child(_confirm_panel)
	var cbox := VBoxContainer.new()
	cbox.add_theme_constant_override("separation", 8)
	_confirm_panel.add_child(cbox)
	_confirm_label = Label.new()
	_confirm_label.name = "ConfirmLabel"
	_confirm_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_confirm_label.add_theme_font_size_override("font_size", 16)
	_confirm_label.add_theme_color_override("font_color", Color(0.96, 0.93, 0.86))
	cbox.add_child(_confirm_label)
	var crow := HBoxContainer.new()
	crow.add_theme_constant_override("separation", 10)
	cbox.add_child(crow)
	_confirm_ok = Button.new()
	_confirm_ok.name = "ConfirmChangeButton"
	_confirm_ok.text = "确认修改"
	_confirm_ok.theme_type_variation = &"PrimaryButton"
	_confirm_ok.custom_minimum_size = Vector2(160, 46)
	_confirm_ok.focus_mode = Control.FOCUS_NONE
	_confirm_ok.pressed.connect(confirm_pending_change)
	crow.add_child(_confirm_ok)
	_confirm_cancel = Button.new()
	_confirm_cancel.name = "CancelChangeButton"
	_confirm_cancel.text = "取消"
	_confirm_cancel.theme_type_variation = &"HeaderButton"
	_confirm_cancel.custom_minimum_size = Vector2(120, 46)
	_confirm_cancel.focus_mode = Control.FOCUS_NONE
	_confirm_cancel.pressed.connect(cancel_pending_change)
	crow.add_child(_confirm_cancel)


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.07, 0.06, 0.05, 1.0))


# ============ 打开与切换 ============

func open(simulator: WorldSimulator, type: String = "clan", id: int = -1) -> void:
	sim = simulator
	org_type = "tribe" if type == "tribe" else "clan"
	org_id = id
	compare_a = -1
	compare_b = -1
	view_mode = "overview"
	ach_filter = "all"
	pending_change = {}
	if _confirm_panel != null:
		_confirm_panel.visible = false
	_last_signature = ""
	visible = true
	_ensure_selection()
	refresh(true)
	_update_toolbar()


func _org_ids() -> Array:
	var out: Array = []
	if sim == null:
		return out
	var society := sim.society_system()
	if society == null:
		return out
	if org_type == "clan":
		out = society.clans.keys()
	else:
		out = society.tribes.keys()
	out.sort()
	return out


func _ensure_selection() -> void:
	var ids := _org_ids()
	if not ids.has(org_id):
		org_id = int(ids[0]) if not ids.is_empty() else -1
	if not ids.has(compare_a):
		compare_a = org_id
	if not ids.has(compare_b) or compare_b == compare_a:
		compare_b = org_id
		for id_v in ids:
			if int(id_v) != compare_a:
				compare_b = int(id_v)
				break


func select_org(type: String, id: int) -> void:
	org_type = "tribe" if type == "tribe" else "clan"
	org_id = id
	compare_a = id
	compare_b = -1
	view_mode = "overview"
	_last_signature = ""
	_ensure_selection()
	refresh(true)
	_update_toolbar()


func set_view_mode(mode: String) -> void:
	if not VIEW_MODES.has(mode):
		return
	view_mode = mode
	pending_change = {}
	if _confirm_panel != null:
		_confirm_panel.visible = false
	_last_signature = ""
	refresh(true)
	_update_toolbar()


func cycle_view_mode() -> void:
	var idx := VIEW_MODES.find(view_mode)
	set_view_mode(str(VIEW_MODES[(idx + 1) % VIEW_MODES.size()]))


func open_achievements() -> void:
	ach_filter = "all"
	set_view_mode("achievements")


func set_achievement_filter(category: String) -> void:
	ach_filter = category
	if view_mode != "achievements":
		view_mode = "achievements"
	_last_signature = ""
	refresh(true)
	_update_toolbar()


func cycle_org_type() -> void:
	org_type = "tribe" if org_type == "clan" else "clan"
	org_id = -1
	compare_a = -1
	compare_b = -1
	_last_signature = ""
	_ensure_selection()
	refresh(true)
	_update_toolbar()


func cycle_org() -> void:
	var ids := _org_ids()
	if ids.is_empty():
		return
	var idx := ids.find(org_id)
	org_id = int(ids[(idx + 1) % ids.size()])
	compare_a = org_id
	compare_b = -1
	_ensure_selection()
	_last_signature = ""
	refresh(true)
	_update_toolbar()


func cycle_compare(side: int) -> void:
	var ids := _org_ids()
	if ids.is_empty():
		return
	if side == 0:
		var idx := ids.find(compare_a)
		compare_a = int(ids[(idx + 1) % ids.size()])
	else:
		var idx2 := ids.find(compare_b)
		compare_b = int(ids[(idx2 + 1) % ids.size()])
	_last_signature = ""
	refresh(true)
	_update_toolbar()


func _org_label(id: int) -> String:
	if sim == null or id < 0:
		return "—"
	var society := sim.society_system()
	if org_type == "clan":
		var c: Clan = society.clans.get(id, null)
		return c.name if c != null else "氏族 #%d" % id
	var t: Tribe = society.tribes.get(id, null)
	return t.name if t != null else "部落 #%d" % id


func _clan_rules_sig(id: int) -> String:
	if sim == null or id < 0:
		return ""
	var society := sim.society_system()
	if society == null or not society.clans.has(id):
		return ""
	var c: Clan = society.clans[id]
	return "%s|%s|%s|%s|%s" % [c.institution_id, c.descent_rule, c.marriage_rule_override, c.membership_rule, str(c.is_active())]


func _compute_signature() -> String:
	if sim == null:
		return ""
	var org := sim.organization_system()
	var rev := org.revision if org != null else 0
	var parts: Array[String] = [
		org_type, str(org_id), str(compare_a), str(compare_b), view_mode,
		str(rev), str(sim.genealogy.edges.size()), str(sim.alive_count()),
	]
	if org_type == "clan":
		parts.append(_clan_rules_sig(org_id))
		if view_mode == "compare":
			parts.append(_clan_rules_sig(compare_a))
			parts.append(_clan_rules_sig(compare_b))
	else:
		var society := sim.society_system()
		if society != null:
			var t: Tribe = society.tribes.get(org_id, null)
			parts.append(str(t.is_active()) if t != null else "none")
			parts.append(str((t.clan_ids as Array).size()) if t != null else "0")
		if view_mode == "compare":
			for cid_v in [compare_a, compare_b]:
				var t2: Tribe = society.tribes.get(int(cid_v), null) if society != null else null
				parts.append(str(t2.is_active()) if t2 != null else "none")
	if view_mode == "history":
		parts.append(str(sim.history.events.size()))
	else:
		# 居住/成员历史统计随事件增长；只在事件发生时刷新，不按帧重算
		parts.append(str(sim.history.events.size()))
	var ach := sim.achievement_system()
	if ach != null:
		parts.append(str(ach.unlocked_count()))
	return "|".join(parts)


func maybe_refresh(simulator: WorldSimulator) -> void:
	if not visible or simulator == null:
		return
	if sim != simulator:
		open(simulator, org_type, org_id)
		return
	var sig := _compute_signature()
	if sig != _last_signature:
		refresh(false)


func refresh(force_layout: bool = false) -> void:
	if sim == null:
		stats = {}
		compare_data = {}
		history_entries = []
		_rebuild_content()
		_update_toolbar()
		queue_redraw()
		return
	var sig := _compute_signature()
	if not force_layout and sig == _last_signature and not stats.is_empty():
		return
	stats = VisualizationData.build_institution_stats(sim, org_type, org_id)
	if view_mode == "compare":
		compare_data = VisualizationData.build_institution_comparison(sim, org_type, compare_a, compare_b)
	else:
		compare_data = {}
	if view_mode == "history":
		history_entries = VisualizationData.build_institution_history(sim, org_type, org_id)
	else:
		history_entries = []
	_last_signature = sig
	_rebuild_content()
	_update_toolbar()
	queue_redraw()


func _update_toolbar() -> void:
	if _toolbar == null:
		return
	if _org_type_button != null:
		_org_type_button.text = "对象：%s" % ("氏族" if org_type == "clan" else "部落")
		_org_type_button.visible = view_mode != "achievements"
	if _org_button != null:
		_org_button.text = "组织：%s" % _org_label(org_id)
		_org_button.visible = view_mode != "compare" and view_mode != "achievements"
	if _compare_a_button != null:
		_compare_a_button.text = "甲：%s" % _org_label(compare_a)
		_compare_a_button.visible = view_mode == "compare"
	if _compare_b_button != null:
		_compare_b_button.text = "乙：%s" % _org_label(compare_b)
		_compare_b_button.visible = view_mode == "compare"
	if _view_button != null:
		_view_button.text = "视图：%s" % str(VIEW_LABELS.get(view_mode, view_mode))
	if _ach_button != null:
		_ach_button.theme_type_variation = &"PrimaryButton" if view_mode == "achievements" else &"HeaderButton"


# ============ 内容构建 ============

func _clear_content() -> void:
	if _content == null:
		return
	for child in _content.get_children():
		_content.remove_child(child)
		child.queue_free()


func _add_section(title: String, body: String) -> PanelContainer:
	var panel := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.12, 0.11, 0.1, 0.92)
	style.border_color = Color(0.45, 0.38, 0.26, 0.7)
	style.set_border_width_all(1)
	style.set_corner_radius_all(6)
	style.content_margin_left = 12
	style.content_margin_right = 12
	style.content_margin_top = 10
	style.content_margin_bottom = 10
	panel.add_theme_stylebox_override("panel", style)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.add_child(box)
	var title_label := Label.new()
	title_label.text = title
	title_label.add_theme_font_size_override("font_size", 19)
	title_label.add_theme_color_override("font_color", Color(1.0, 0.86, 0.55))
	title_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(title_label)
	var body_label := Label.new()
	body_label.text = body
	body_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body_label.add_theme_font_size_override("font_size", 15)
	body_label.add_theme_color_override("font_color", Color(0.93, 0.9, 0.83))
	body_label.add_theme_constant_override("line_spacing", 3)
	box.add_child(body_label)
	_content.add_child(panel)
	return panel


func _add_intervention_section() -> void:
	if org_type != "clan":
		_add_section("制度干预（神谕）", "部落层面暂无可修改的制度字段；请切换对象为氏族后再进行修改。")
		return
	var society := sim.society_system()
	var clan: Clan = society.clans.get(org_id, null) if society != null else null
	if clan == null:
		return
	if not clan.is_active():
		_add_section("制度干预（神谕）", "该氏族已解体，不能修改制度。")
		return
	var panel := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.13, 0.1, 0.08, 0.94)
	style.border_color = Color(0.65, 0.48, 0.25, 0.8)
	style.set_border_width_all(1)
	style.set_corner_radius_all(6)
	style.content_margin_left = 12
	style.content_margin_right = 12
	style.content_margin_top = 10
	style.content_margin_bottom = 10
	panel.add_theme_stylebox_override("panel", style)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.add_child(box)
	var title_label := Label.new()
	title_label.text = "制度干预（神谕）"
	title_label.add_theme_font_size_override("font_size", 19)
	title_label.add_theme_color_override("font_color", Color(1.0, 0.86, 0.55))
	box.add_child(title_label)
	var note := Label.new()
	note.text = "更换氏族制度、继嗣规则或婚姻规则，确认后生效。"
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note.add_theme_font_size_override("font_size", 14)
	note.add_theme_color_override("font_color", Color(0.82, 0.78, 0.7))
	box.add_child(note)
	var row := HFlowContainer.new()
	row.add_theme_constant_override("h_separation", 6)
	row.add_theme_constant_override("v_separation", 6)
	box.add_child(row)
	var inst_next := _next_institution_id()
	var b1 := Button.new()
	b1.name = "ChangeInstitutionButton"
	b1.text = "更换氏族制度 → %s" % _institution_label(inst_next)
	b1.theme_type_variation = &"HeaderButton"
	b1.custom_minimum_size = Vector2(210, 44)
	b1.add_theme_font_size_override("font_size", 14)
	b1.focus_mode = Control.FOCUS_NONE
	b1.pressed.connect(request_institution_change)
	row.add_child(b1)
	var descent_next := _next_rule(KinshipInstitution.VALID_DESCENT, clan.descent_rule)
	var b2 := Button.new()
	b2.name = "ChangeDescentButton"
	b2.text = "修改继嗣规则 → %s" % VisualizationData.rule_label("descent_rule", descent_next)
	b2.theme_type_variation = &"HeaderButton"
	b2.custom_minimum_size = Vector2(190, 44)
	b2.add_theme_font_size_override("font_size", 14)
	b2.focus_mode = Control.FOCUS_NONE
	b2.pressed.connect(func() -> void: request_rule_change("descent_rule"))
	row.add_child(b2)
	var eff_marriage := clan.marriage_rule_override
	if eff_marriage == "":
		var inst: KinshipInstitution = society.institution_for_clan(clan.id)
		eff_marriage = inst.marriage_rule if inst != null else KinshipInstitution.MARRIAGE_BILATERAL_OPEN
	var marriage_next := _next_rule(KinshipInstitution.VALID_MARRIAGE, eff_marriage)
	var b3 := Button.new()
	b3.name = "ChangeMarriageButton"
	b3.text = "修改婚姻规则 → %s" % VisualizationData.rule_label("marriage_rule", marriage_next)
	b3.theme_type_variation = &"HeaderButton"
	b3.custom_minimum_size = Vector2(190, 44)
	b3.add_theme_font_size_override("font_size", 14)
	b3.focus_mode = Control.FOCUS_NONE
	b3.pressed.connect(func() -> void: request_rule_change("marriage_rule"))
	row.add_child(b3)
	_content.add_child(panel)


func _rebuild_content() -> void:
	_clear_content()
	if sim == null or stats.is_empty():
		_add_section("社会制度", "暂无数据")
		return
	if view_mode == "overview":
		_build_overview_content()
	elif view_mode == "compare":
		_build_compare_content()
	elif view_mode == "achievements":
		_build_achievements_content()
	else:
		_build_history_content()


func _build_overview_content() -> void:
	var s := stats
	var eff: Dictionary = s.get("effective", {})
	var inst: Dictionary = s.get("institution", {})
	var m: Dictionary = s.get("marriage", {})
	var d: Dictionary = s.get("descent", {})
	var r: Dictionary = s.get("residence", {})
	var c: Dictionary = s.get("care", {})
	var mem: Dictionary = s.get("membership", {})
	var is_clan := org_type == "clan"
	# 1. 婚姻制度
	var ml: Array[String] = []
	if is_clan:
		ml.append("制度规定：")
		ml.append("· 亲属制度：%s" % str(inst.get("institution_name", "")))
		ml.append("· 伴侣制度：%s（活跃伴侣上限 %d）· %s" % [VisualizationData.rule_label("partnership_system", str(eff.get("partnership_system", ""))), int(eff.get("max_active_partnerships", 1)), VisualizationData.implementation_label("max_active_partnerships")])
		var override_text := "（氏族覆盖：%s；制度配置：%s）" % [VisualizationData.rule_label("marriage_rule", str(eff.get("marriage_rule", ""))), VisualizationData.rule_label("marriage_rule", str(eff.get("institution_marriage_rule", "")))]
		ml.append("· 婚姻规则：%s %s · %s" % [VisualizationData.rule_label("marriage_rule", str(eff.get("marriage_rule", ""))), override_text, VisualizationData.implementation_label("marriage_rule")])
		ml.append("· 层级限制：氏族外婚/内婚由婚姻规则约束；部落层级未单独设限；近亲禁忌始终生效")
	else:
		ml.append("制度规定：部落层面未设独立婚姻制度，由各成员氏族制度决定。")
		ml.append("· 制度分布：%s" % _institution_dist_text(s))
	ml.append("")
	ml.append("实际婚姻分布（全部历史，每段伴侣关系计 1 次）：")
	ml.append("· 历史婚姻 %d 段 · 当前有效 %d 段 · 双方存活 %d 段" % [int(m.get("total", 0)), int(m.get("active", 0)), int(m.get("alive", 0))])
	ml.append("· 同氏族 %d 段（%.0f%%）· 跨氏族 %d 段（%.0f%%）· 跨部落 %d 段（%.0f%%）· 无氏族/无归属 %d 段" % [
		int(m.get("same_clan", 0)), float(m.get("same_clan_ratio", 0.0)) * 100.0,
		int(m.get("cross_clan", 0)), float(m.get("cross_clan_ratio", 0.0)) * 100.0,
		int(m.get("cross_tribe", 0)), float(m.get("cross_tribe_ratio", 0.0)) * 100.0,
		int(m.get("unaffiliated", 0)),
	])
	if is_clan:
		var rule := str(m.get("rule", ""))
		if rule == KinshipInstitution.MARRIAGE_CLAN_EXOGAMY:
			ml.append("· 违反当前婚姻规则（氏族外婚）的记录：%d 段" % int(m.get("violations", 0)))
		elif rule == KinshipInstitution.MARRIAGE_CLAN_ENDOGAMY:
			ml.append("· 违反当前婚姻规则（氏族内婚）的记录：%d 段" % int(m.get("violations", 0)))
		else:
			ml.append("· 当前规则（双边开放）未对氏族内外婚配作限制，不统计违规")
		var hist := int(m.get("historical_attribution_count", 0))
		var fallback := int(m.get("current_fallback_count", 0))
		if fallback <= 0 and hist > 0:
			ml.append("· 归属口径：氏族归属取婚姻发生时的历史记录")
		elif hist > 0 and fallback > 0:
			ml.append("· 归属口径：优先取婚姻发生时记录，%d 段无历史记录按当前归属（当前归属口径）" % fallback)
		else:
			ml.append("· 归属口径：现有数据未记录婚姻发生时归属，按当前归属统计")
	else:
		ml.append("· 注：%s" % str(m.get("note", "")))
	_add_section("① 婚姻制度", "\n".join(ml))
	# 2. 继嗣制度
	var dl: Array[String] = []
	if is_clan:
		dl.append("制度规定：继嗣方式 = %s（氏族字段：%s；制度配置：%s）· %s" % [
			VisualizationData.rule_label("descent_rule", str(eff.get("descent_rule", ""))),
			VisualizationData.rule_label("descent_rule", str(d.get("clan_descent_rule", ""))),
			VisualizationData.rule_label("descent_rule", str(d.get("institution_descent_rule", ""))),
			VisualizationData.implementation_label("descent_rule"),
		])
		dl.append("说明：继嗣规则决定新生儿氏族与世系归属；不代表财产、权力或居住安排也由同一规则决定。")
		dl.append("")
		dl.append("当前成员世系归属（存活 %d 人）：" % int(d.get("alive_members", 0)))
		var rows: Array = d.get("lineage_rows", [])
		if rows.is_empty():
			dl.append("· 暂无可显示的世系归属")
		else:
			for i in range(mini(rows.size(), 10)):
				var row: Dictionary = rows[i]
				var st_text := "活跃" if bool(row.get("active", false)) else "已分裂/解体"
				dl.append("· 世系「%s」：本氏族 %d 人 / 世系存活 %d 人（%s）" % [str(row.get("name", "")), int(row.get("clan_alive", 0)), int(row.get("lineage_alive", 0)), st_text])
			if rows.size() > 10:
				dl.append("· ……另有 %d 个世系" % (rows.size() - 10))
		var ls: Dictionary = d.get("lineage_status", {})
		dl.append("世系延续：活跃 %d · 已分裂 %d · 已解体 %d · 无存活成员 %d · 分支世系 %d" % [int(ls.get("active", 0)), int(ls.get("split", 0)), int(ls.get("dissolved", 0)), int(ls.get("extinct", 0)), int(ls.get("branches", 0))])
		var recent: Array = d.get("recent_generations", [])
		if not recent.is_empty():
			var rparts: Array[String] = []
			for rv in recent:
				var rd: Dictionary = rv
				rparts.append("第 %d 代：成员 %d（存活 %d）· 世系分支 %d" % [int(rd.get("gen", 0)), int(rd.get("members", 0)), int(rd.get("alive", 0)), int(rd.get("lineages", 0))])
			dl.append("近几代：" + "；".join(rparts))
		var dist: Dictionary = d.get("descent_distribution", {})
		if not dist.is_empty():
			var dparts: Array[String] = []
			for k in dist.keys():
				var dd: Dictionary = dist[k]
				dparts.append("%s：%d 个氏族 / %d 人" % [str(dd.get("label", "")), int(dd.get("clans", 0)), int(dd.get("alive_members", 0))])
			dl.append("全社继嗣规则分布：" + "；".join(dparts))
	else:
		dl.append("制度规定：部落层面未设独立继嗣制度，由各成员氏族决定。")
		var cdist: Dictionary = d.get("clan_distribution", {})
		var cparts: Array[String] = []
		for k in cdist.keys():
			cparts.append("%s：%d 个氏族" % [VisualizationData.rule_label("descent_rule", str(k)), int(cdist[k])])
		dl.append("· 氏族继嗣分布：%s" % ("、".join(cparts) if not cparts.is_empty() else "无"))
		dl.append("· 当前存活人口：%d 人" % int(d.get("alive_members", 0)))
	_add_section("② 继嗣制度", "\n".join(dl))
	# 3. 婚后居住
	var rl: Array[String] = []
	if is_clan:
		rl.append("制度规定：%s（%s）" % [str(r.get("rule_label", "")), VisualizationData.implementation_label("residence_rule")])
		rl.append("说明：婚姻成立后按双方氏族居住规则安排住所；双方制度不同时按居民 id 较小一方氏族规则执行；不改变家族成员资格、氏族归属与亲属关系。")
	else:
		rl.append("制度规定：部落层面未设独立居住制度，由各成员氏族决定。")
		rl.append("说明：婚姻成立后按双方氏族居住规则安排住所；不改变家族成员资格、氏族归属与亲属关系。")
	var rdist: Dictionary = r.get("rule_distribution", {})
	if not rdist.is_empty():
		var rparts: Array[String] = []
		var rkeys: Array = rdist.keys()
		rkeys.sort()
		for rk in rkeys:
			var rd: Dictionary = rdist[rk]
			rparts.append("%s：%d 个氏族 / %d 人" % [str(rd.get("label", rk)), int(rd.get("clans", 0)), int(rd.get("alive_members", 0))])
		rl.append("当前氏族居住制度分布：" + "；".join(rparts))
	rl.append("")
	rl.append("当前实际同住（有效婚姻 %d 对）：同住一屋 %d 对（%.0f%%）· 同聚落不同屋 %d 对 · 不同屋/聚落 %d 对 · 无住所 %d 对" % [
		int(r.get("active_couples", 0)), int(r.get("same_house", 0)), float(r.get("cohabit_ratio", 0.0)) * 100.0, int(r.get("same_settlement_only", 0)), int(r.get("different_house", 0)), int(r.get("no_house", 0)),
	])
	rl.append("夫妻维持双居：%d 对 · 跨氏族婚姻 %d 对（同住一屋 %d 对）" % [int(r.get("dual_pairs", 0)), int(r.get("cross_clan_couples", 0)), int(r.get("cross_clan_same_house", 0))])
	if int(r.get("total_events", 0)) > 0:
		rl.append("婚后居住历史（起始第 %d 年）：迁居事件 %d 次（涉及 %d 人次）· 迁入配偶住所 %d 次 · 建立新住所 %d 次 · 维持双居 %d 次 · 容量/住房回退 %d 次 · 跨氏族迁居 %d 次" % [
			int(r.get("first_year", 0)), int(r.get("moved_events", 0)), int(r.get("moved_members", 0)),
			int(r.get("moved_to_spouse_events", 0)), int(r.get("new_house_events", 0)), int(r.get("dual_events", 0)),
			int(r.get("capacity_fallback_events", 0)), int(r.get("cross_clan_moves", 0)),
		])
	else:
		rl.append("婚后居住历史：暂无历史记录（统计从本功能接入后开始；旧存档不推测迁居历史）")
	_add_section("③ 婚后居住制度", "\n".join(rl))
	# 4. 照料与收养
	var cl: Array[String] = []
	cl.append("制度配置：照料规则 %s（%s）· 社会亲子规则 %s（%s）" % [
		str(c.get("rule_label", "")), VisualizationData.implementation_label("care_rule"),
		VisualizationData.rule_label("social_parent_rule", str(eff.get("social_parent_rule", ""))), VisualizationData.implementation_label("social_parent_rule"),
	])
	cl.append("说明：照料规则影响照料者选择评分；收养/继亲由社会亲子规则控制；照料关系可跨越家庭、世系和氏族。")
	cl.append("")
	cl.append("当前有照料关系的儿童：%d 人 · 平均照料者 %.1f 人 · 多人共同照料 %d 人" % [int(c.get("children_with_caregivers", 0)), float(c.get("avg_caregivers", 0.0)), int(c.get("multiple_caregivers_children", 0))])
	cl.append("非生物父母照料：%d 人次（占全部照料关系 %.0f%%）" % [int(c.get("non_bio_caregivers", 0)), float(c.get("non_bio_share", 0.0)) * 100.0])
	cl.append("收养儿童：%d 人 · 继亲儿童：%d 人 · 当前无照料者的幼年成员：%d 人" % [int(c.get("adopted_children", 0)), int(c.get("step_children", 0)), int(c.get("children_no_caregiver", 0))])
	cl.append("跨氏族照料关系：%d 条 · 跨部落照料关系：%d 条" % [int(c.get("cross_clan_care_links", 0)), int(c.get("cross_tribe_care_links", 0))])
	_add_section("④ 照料与收养制度", "\n".join(cl))
	# 5. 群体成员资格
	var ml2: Array[String] = []
	if is_clan:
		ml2.append("成员资格规则字段：%s（%s）" % [str(mem.get("rule_label", "")), VisualizationData.implementation_label("membership_rule")])
		ml2.append("说明：实际成员资格由继嗣规则（出生归属）、组织吸纳、分裂/联合与解体流程决定；婚姻与收养本身不自动改变氏族归属。")
		ml2.append("")
		ml2.append("当前成员：存活 %d 人 / 登记 %d 人" % [int(mem.get("alive_members", 0)), int(mem.get("total_members", 0))])
		var srcs: Array = mem.get("lineage_sources", [])
		ml2.append("主要世系来源：%s" % ("、".join(srcs) if not srcs.is_empty() else "暂无记录"))
		ml2.append("新成员来源记录：出生 %d · 吸纳外来成员 %d 人 · 由分裂产生 %d 次 · 分裂出新氏族 %d 次 · 合并 %d 次 · 联盟 %d 次" % [
			int(mem.get("births", 0)), int(mem.get("absorbed_members", 0)), int(mem.get("split_from", 0)), int(mem.get("split_created", 0)), int(mem.get("merged_into", 0)), int(mem.get("alliances", 0)),
		])
		ml2.append("婚姻影响成员资格：否 · 收养影响成员资格：否 · 外来人口可被吸纳：是（org_absorbed 事件）")
	else:
		ml2.append("成员资格：由各成员氏族决定；部落包含 %d 个活跃氏族，当前存活人口 %d 人。" % [int(mem.get("clan_count", 0)), int(mem.get("alive_members", 0))])
		var rows2: Array = s.get("clan_rows", [])
		if not rows2.is_empty():
			ml2.append("成员氏族：")
			for i in range(mini(rows2.size(), 10)):
				var cr: Dictionary = rows2[i]
				ml2.append("· 氏族「%s」（存活 %d 人）：制度「%s」· 继嗣 %s · 婚姻 %s" % [str(cr.get("name", "")), int(cr.get("alive_population", 0)), str(cr.get("institution_name", "")), VisualizationData.rule_label("descent_rule", str(cr.get("descent_rule", ""))), VisualizationData.rule_label("marriage_rule", str(cr.get("marriage_rule", "")))])
			if rows2.size() > 10:
				ml2.append("· ……另有 %d 个氏族" % (rows2.size() - 10))
	_add_section("⑤ 群体成员资格", "\n".join(ml2))
	_add_intervention_section()


func _institution_dist_text(s: Dictionary) -> String:
	var dist: Dictionary = s.get("institution_distribution", {})
	if dist.is_empty():
		return "无成员氏族"
	var parts: Array[String] = []
	var keys: Array = dist.keys()
	keys.sort()
	for k in keys:
		var d: Dictionary = dist[k]
		parts.append("%s×%d" % [str(d.get("name", k)), int(d.get("clans", 0))])
	return "、".join(parts)


func _build_compare_content() -> void:
	var cd := compare_data
	var rows: Array = cd.get("rows", [])
	var diff_count := 0
	for rv in rows:
		if not bool((rv as Dictionary).get("same", false)):
			diff_count += 1
	_add_section("制度比较", "甲：%s · 乙：%s\n差异项：%d 项不同 / %d 项相同（相同制度也会正常显示）" % [_org_label(compare_a), _org_label(compare_b), diff_count, rows.size() - diff_count])
	var panel := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.12, 0.11, 0.1, 0.92)
	style.border_color = Color(0.45, 0.38, 0.26, 0.7)
	style.set_border_width_all(1)
	style.set_corner_radius_all(6)
	style.content_margin_left = 10
	style.content_margin_right = 10
	style.content_margin_top = 10
	style.content_margin_bottom = 10
	panel.add_theme_stylebox_override("panel", style)
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 8)
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.add_child(grid)
	_content.add_child(panel)
	var headers := ["制度", _org_label(compare_a), _org_label(compare_b)]
	for h in headers:
		var hl := Label.new()
		hl.text = str(h)
		hl.custom_minimum_size = Vector2(120 if str(h) == "制度" else 245, 0)
		hl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		hl.add_theme_font_size_override("font_size", 15)
		hl.add_theme_color_override("font_color", Color(1.0, 0.86, 0.55))
		grid.add_child(hl)
	for rv in rows:
		var row: Dictionary = rv
		var same := bool(row.get("same", false))
		var col := Color(0.78, 0.75, 0.68) if same else Color(0.96, 0.93, 0.86)
		var cells := [str(row.get("label", "")), str(row.get("a", "")), str(row.get("b", ""))]
		for ci in range(3):
			var cell := Label.new()
			cell.text = str(cells[ci])
			cell.custom_minimum_size = Vector2(120 if ci == 0 else 245, 0)
			cell.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			cell.add_theme_font_size_override("font_size", 14)
			cell.add_theme_color_override("font_color", Color(1.0, 0.86, 0.55) if ci == 0 else col)
			grid.add_child(cell)


func _source_text(source: String, player: bool) -> String:
	if player:
		return "玩家干预"
	if source == WorldHistory.SOURCE_INSTITUTION:
		return "模拟系统/组织规则"
	if source == WorldHistory.SOURCE_AGENT:
		return "居民行为"
	if source == WorldHistory.SOURCE_NATURAL:
		return "自然/系统"
	return source


func _build_achievements_content() -> void:
	var sys: AchievementSystem = sim.achievement_system() if sim != null else null
	if sys == null:
		_add_section("制度发现", "成就系统尚未就绪")
		return
	var total := sys.total_count()
	var got := sys.unlocked_count()
	_add_section("制度发现", "已解锁 %d 项 · 尚未发现 %d 项 · 共 %d 项\n只有自然演化并连续稳定形成的制度才会解锁；玩家手动修改制度不会解锁。已解锁成就会永久保存，不因制度后来消失而撤销。" % [got, total - got, total])
	var row := HFlowContainer.new()
	row.name = "AchievementFilters"
	row.add_theme_constant_override("h_separation", 6)
	row.add_theme_constant_override("v_separation", 6)
	_content.add_child(row)
	for item_v in ACH_CATEGORIES:
		var item: Array = item_v
		var cat := str(item[0])
		var btn := Button.new()
		btn.name = "AchFilter_%s" % cat
		btn.text = str(item[1])
		btn.theme_type_variation = &"PrimaryButton" if ach_filter == cat else &"HeaderButton"
		btn.custom_minimum_size = Vector2(118, 40)
		btn.add_theme_font_size_override("font_size", 13)
		btn.focus_mode = Control.FOCUS_NONE
		btn.pressed.connect(set_achievement_filter.bind(cat))
		row.add_child(btn)
	var shown := 0
	for def_v in AchievementSystem.DEFINITIONS:
		var def: Dictionary = def_v
		var aid := str(def.get("id", ""))
		var category := str(def.get("category", ""))
		if ach_filter != "all" and category != ach_filter:
			continue
		shown += 1
		if sys.is_unlocked(aid):
			var rec := sys.record_of(aid)
			var body := "已解锁 · 第 %d 年 · 首次发现组织：%s\n\n%s" % [int(rec.get("unlock_year", 0)), str(rec.get("organization_name", "")), sys.build_detail_text(aid, sim)]
			_add_section("★ %s" % str(def.get("title", aid)), body)
		else:
			_add_section("未解锁：%s" % str(def.get("title", aid)), "%s\n（尚未发现，完整介绍将在自然形成后解锁）" % str(def.get("hint", "继续观察社会的自然演化。")))
	if shown == 0:
		_add_section("制度发现", "该分类下暂无成就")


func _build_history_content() -> void:
	var head := "对象：%s（%s）· 共 %d 条制度/组织变化记录" % [_org_label(org_id), "氏族" if org_type == "clan" else "部落", history_entries.size()]
	_add_section("制度历史", head + "\n仅显示世界历史中实际记录的条目；缺失的旧值标注为「未记录」，不根据当前状态反推。")
	if history_entries.is_empty():
		_add_section("历史记录", "暂无历史记录")
		return
	var lines: Array[String] = []
	var limit := mini(history_entries.size(), 60)
	for i in range(limit):
		var e: Dictionary = history_entries[i]
		var src_text := _source_text(str(e.get("source", "")), bool(e.get("player", false)))
		lines.append("第 %d 年 · %s · %s：%s → %s（%s）" % [
			int(e.get("year", 0)), str(e.get("org_name", "")), str(e.get("dimension_label", "")),
			str(e.get("old_text", "")), str(e.get("new_text", "")), src_text,
		])
		if str(e.get("description", "")) != "":
			lines.append("　　%s" % str(e.get("description", "")))
	if history_entries.size() > limit:
		lines.append("……另有 %d 条更早记录" % (history_entries.size() - limit))
	_add_section("历史列表（最新在前）", "\n".join(lines))


# ============ 玩家干预（仅调用 CommandSystem 已有命令） ============

func _institution_label(inst_id: String) -> String:
	if sim == null or inst_id == "":
		return "—"
	var society := sim.society_system()
	if society != null and society.institutions.has(inst_id):
		return (society.institutions[inst_id] as KinshipInstitution).name
	return inst_id


func _next_institution_id() -> String:
	if sim == null:
		return ""
	var society := sim.society_system()
	if society == null:
		return ""
	var ids: Array = society.institutions.keys()
	ids.sort()
	if ids.is_empty():
		return ""
	var clan: Clan = society.clans.get(org_id, null)
	if clan == null:
		return str(ids[0])
	var idx := ids.find(clan.institution_id)
	return str(ids[(idx + 1) % ids.size()])


func _next_rule(options: Array, current: String) -> String:
	if options.is_empty():
		return ""
	var idx := options.find(current)
	return str(options[(idx + 1) % options.size()])


func request_institution_change() -> void:
	if sim == null or org_type != "clan":
		return
	var society := sim.society_system()
	var clan: Clan = society.clans.get(org_id, null) if society != null else null
	if clan == null or not clan.is_active():
		return
	var next_id := _next_institution_id()
	if next_id == "" or next_id == clan.institution_id:
		return
	var old_inst: KinshipInstitution = society.institution_for_clan(clan.id)
	var new_inst: KinshipInstitution = society.institutions.get(next_id, null)
	if new_inst == null:
		return
	var alive := 0
	for mid in clan.member_ids:
		var a := sim.find_agent(int(mid))
		if a != null and a.alive:
			alive += 1
	pending_change = {
		"kind": "institution",
		"cmd": {"action": "set_clan_institution", "clan_id": clan.id, "institution_id": next_id},
		"title": "更换氏族制度",
		"target": "氏族「%s」" % clan.name,
		"old_text": old_inst.name if old_inst != null else clan.institution_id,
		"new_text": new_inst.name,
		"scope": "该氏族 %d 名存活成员（继嗣标注与制度配置随新制度更新）" % alive,
	}
	_show_confirm()


func request_rule_change(rule: String) -> void:
	if sim == null or org_type != "clan":
		return
	var society := sim.society_system()
	var clan: Clan = society.clans.get(org_id, null) if society != null else null
	if clan == null or not clan.is_active():
		return
	var options: Array = []
	var current := ""
	var old_text := ""
	var next := ""
	var scope := ""
	if rule == "descent_rule":
		options = KinshipInstitution.VALID_DESCENT
		current = clan.descent_rule
		next = _next_rule(options, current)
		old_text = VisualizationData.rule_label("descent_rule", current)
		scope = "该氏族 %d 名存活成员及今后新生儿的世系/氏族归属" % _alive_members_of(clan)
	elif rule == "marriage_rule":
		options = KinshipInstitution.VALID_MARRIAGE
		current = clan.marriage_rule_override
		if current == "":
			var inst: KinshipInstitution = society.institution_for_clan(clan.id)
			current = inst.marriage_rule if inst != null else KinshipInstitution.MARRIAGE_BILATERAL_OPEN
		next = _next_rule(options, current)
		old_text = VisualizationData.rule_label("marriage_rule", current)
		scope = "该氏族 %d 名存活成员的婚配筛选（近亲禁忌不受影响）" % _alive_members_of(clan)
	else:
		return
	if next == "":
		return
	pending_change = {
		"kind": "rule",
		"cmd": {"action": "set_organization_rule", "org_type": "clan", "org_id": clan.id, "rule": rule, "value": next},
		"title": "修改%s" % ("继嗣规则" if rule == "descent_rule" else "婚姻规则"),
		"target": "氏族「%s」" % clan.name,
		"old_text": old_text,
		"new_text": VisualizationData.rule_label(rule, next),
		"scope": scope,
	}
	_show_confirm()


func _alive_members_of(clan: Clan) -> int:
	var n := 0
	for mid in clan.member_ids:
		var a := sim.find_agent(int(mid))
		if a != null and a.alive:
			n += 1
	return n


func _show_confirm() -> void:
	if _confirm_panel == null or pending_change.is_empty():
		return
	_confirm_label.text = "【%s】\n对象：%s\n原有规则：%s\n即将修改为：%s\n可能影响：%s\n确认后执行命令并记录制度历史。" % [
		str(pending_change.get("title", "")),
		str(pending_change.get("target", "")),
		str(pending_change.get("old_text", "")),
		str(pending_change.get("new_text", "")),
		str(pending_change.get("scope", "")),
	]
	_confirm_panel.visible = true


func confirm_pending_change() -> Dictionary:
	if sim == null or pending_change.is_empty():
		return {"ok": false, "error": "没有待确认的修改"}
	var cmd: Dictionary = pending_change.get("cmd", {})
	var result: Dictionary = sim.execute_command(cmd)
	if bool(result.get("ok", false)):
		pending_change = {}
		if _confirm_panel != null:
			_confirm_panel.visible = false
		_last_signature = ""
		refresh(true)
	else:
		if _confirm_label != null:
			_confirm_label.text += "\n执行失败：%s" % str(result.get("error", "未知错误"))
	return result


func cancel_pending_change() -> void:
	pending_change = {}
	if _confirm_panel != null:
		_confirm_panel.visible = false
