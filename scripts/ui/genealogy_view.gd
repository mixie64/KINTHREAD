class_name GenealogyView
extends Control
## 实时谱系图查看器（B5 起同时承载「亲属谱系 / 婚姻网络 / 部落关系」三个切换入口）。
## 视觉规范：三角形节点=男性，圆形节点=女性；节点填充=世系群颜色，外环=当前部落（灰=无/已解体），图案=氏族图腾；
## 已死亡居民保留节点（降低透明度、灰色姓名、叉形标记），悬停可查看完整信息；悬停/点击某一代可高亮并显示该代统计。
## 关系线：实线=生物学亲子，虚线=社会亲子，点划线=收养，玫红实线=活跃伴侣，灰色虚线=已结束伴侣。

signal closed

const NODE_R := 16.0
const ROW_GAP := 190.0
const COL_GAP := 140.0
const NEUTRAL_COLOR := Color("9a9a9a")
const REFRESH_INTERVAL_TICKS := 10
## Ego 模式右侧亲属面板占用的宽度
const EGO_PANEL_WIDTH := 360.0
const LEGEND_TEXT := "△ 男 ○ 女 □ 未知 · 填充=世系色 · 外环=部落（灰=无/已解体） · 图案=图腾 · 双横线=婚姻 · 灰虚线+斜线=已终止婚姻 · 实线竖线=生物亲子 · 虚线=社会亲子 · 点划线=收养 · 横分支=兄弟姐妹（非婚姻） · 彩色框=群婚集团 · 叉形=已死亡 · 金框=选中（蓝环=亲属） · 悬停线/代际查看详情 · 工具栏可逐类勾选/禁用关系线"
const SIMPLE_LEGEND_TEXT := "△男 ○女 · 填充=世系色 · 外环=部落 · 图案=图腾 · 斜线=亲子（实线生物/虚线社会/点划线收养） · 粉线=婚姻 · 悬停节点高亮父母连线 · 叉形=已死亡 · 金框=选中 · 工具栏可逐类勾选/禁用关系线"

var sim: WorldSimulator = null
var graph: Dictionary = {"nodes": [], "edges": [], "by_id": {}, "generations": {}}
var zoom: float = 1.0
var pan: Vector2 = Vector2.ZERO
var selected_id: int = -1
var focus_scope: String = "all"
var filter_kind: String = "all"
var filter_id: int = -1
## 当前页面：genealogy / clan_network / tribe_network
var page: String = "genealogy"
var hovered_agent_id: int = -1
var hovered_gen: int = -1
var locked_gen: int = -1
var show_care: bool = false
## 关系线显示开关：每种线都可以在工具栏独立勾选/禁用（只影响可视化，不改动任何关系数据）
var show_bio_parent: bool = true
var show_social_parent: bool = true
var show_adoptive_parent: bool = true
var show_active_marriage: bool = true
var show_ended_marriage: bool = true
var _line_toggles: Dictionary = {}
var tracking_selected: bool = false
var _hovered_relation: Dictionary = {}
var _highlight_ids: Dictionary = {}
var _pan_velocity: Vector2 = Vector2.ZERO
var _drag_velocity: Vector2 = Vector2.ZERO
var _drag_last_msec: int = 0
var _camera_anim_active: bool = false
var _camera_target_pan: Vector2 = Vector2.ZERO
var _camera_target_zoom: float = 1.0
var _camera_anim_speed: float = 14.0

## Ego 中心观察模式（只改变可视化布局与观察方式，不修改 Genealogy 数据）
var _ego_mode: bool = false
var _ego_id: int = -1
var _ego_network: Dictionary = {}
var _ego_focus_id: int = -1
var _ego_highlight_path: Array = []
var _ego_panel: PanelContainer = null
var _ego_title: Label = null
var _ego_back_button: Button = null
var _ego_info_label: Label = null
var _ego_set_button: Button = null
var _ego_list: VBoxContainer = null
var _ego_scroll: ScrollContainer = null
var _ego_hint_label: Label = null

var _info_panel_height: float = 40.0
var _last_layout_tick: int = -1
var _last_org_revision: int = -1
var _dragging: bool = false
var _drag_moved: bool = false
var _press_pos: Vector2 = Vector2.ZERO
var _last_mouse: Vector2 = Vector2.ZERO
var _last_mouse_screen: Vector2 = Vector2.ZERO
var _title: Label
var _toolbar: HFlowContainer
var _filter_button: Button
var _focus_button: Button
var _focus_selected_button: Button
var _track_button: Button
var _zoom_in_button: Button
var _zoom_out_button: Button
var _reset_button: Button
var _help_button: Button
var _close_button: Button
var _tutorial_overlay: TutorialOverlay = null
var _legend: Label
var _info_label: Label
var _tab_bar: HBoxContainer
var _tab_buttons: Dictionary = {}
var _network_view: MarriageNetworkView = null
var _institution_view: InstitutionView = null
var _tooltip_panel: PanelContainer = null
var _tooltip_label: Label = null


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
	b.custom_minimum_size = Vector2(min_width, 48)
	b.add_theme_font_size_override("font_size", 16)
	b.focus_mode = Control.FOCUS_NONE
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.pressed.connect(callback)
	_toolbar.add_child(b)
	return b


func _build_ui() -> void:
	_title = Label.new()
	_title.name = "Title"
	_title.text = "谱系图"
	_title.position = Vector2(24, 10)
	_title.add_theme_font_size_override("font_size", 30)
	_title.add_theme_color_override("font_color", Color(0.96, 0.86, 0.64))
	add_child(_title)

	_toolbar = HFlowContainer.new()
	_toolbar.name = "Toolbar"
	_toolbar.position = Vector2(16, 62)
	_toolbar.custom_minimum_size = Vector2(1248, 0)
	_toolbar.size = Vector2(1248, 50)
	_toolbar.add_theme_constant_override("h_separation", 4)
	_toolbar.add_theme_constant_override("v_separation", 4)
	add_child(_toolbar)
	_filter_button = _make_button("FilterButton", "筛选：全部", cycle_filter, 112)
	_focus_button = _make_button("FocusButton", "范围：全部谱系", cycle_focus, 118)
	_focus_selected_button = _make_button("FocusSelectedButton", "聚焦选中", func() -> void: focus_selected(true, false), 96)
	_track_button = _make_button("TrackButton", "追踪：关", toggle_tracking, 92)
	_zoom_in_button = _make_button("ZoomInButton", "＋", zoom_in, 48)
	_zoom_out_button = _make_button("ZoomOutButton", "－", zoom_out, 48)
	_reset_button = _make_button("ResetButton", "重置", reset_view, 58)
	_help_button = _make_button("HelpButton", "指引", show_tutorial, 58)
	_close_button = _make_button("CloseButton", "关闭", close, 58)
	# 关系线开关：每种线都可独立勾选/禁用
	var toggle_specs := [
		["LineBioToggle", "生物", "生物亲子线（实线）", show_bio_parent, "bio"],
		["LineSocialToggle", "社会", "社会亲子线（虚线）", show_social_parent, "social"],
		["LineAdoptionToggle", "收养", "收养关系线（点划线）", show_adoptive_parent, "adoption"],
		["LineMarriageToggle", "婚姻", "当前伴侣/婚姻线（双横线）", show_active_marriage, "marriage"],
		["LineEndedMarriageToggle", "离异", "已终止婚姻线（灰虚线+斜线）", show_ended_marriage, "ended"],
		["LineCareToggle", "照料", "照料关系线（绿色虚线）", show_care, "care"],
	]
	for ts in toggle_specs:
		var cb := CheckBox.new()
		cb.name = str(ts[0])
		cb.text = str(ts[1])
		cb.tooltip_text = str(ts[2])
		cb.button_pressed = bool(ts[3])
		cb.focus_mode = Control.FOCUS_NONE
		cb.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		cb.custom_minimum_size = Vector2(0, 48)
		cb.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		cb.add_theme_font_size_override("font_size", 13)
		cb.add_theme_constant_override("h_separation", 2)
		# 谱系图为深色背景：覆盖主题中面向浅色面板的深色勾选文字
		cb.add_theme_color_override("font_color", Color(0.90, 0.86, 0.78))
		cb.add_theme_color_override("font_hover_color", Color(1.0, 0.92, 0.75))
		cb.add_theme_color_override("font_pressed_color", Color(0.90, 0.86, 0.78))
		cb.add_theme_color_override("font_hover_pressed_color", Color(1.0, 0.92, 0.75))
		cb.add_theme_color_override("font_focus_color", Color(0.90, 0.86, 0.78))
		cb.toggled.connect(_on_line_toggle_toggled.bind(str(ts[4])))
		_toolbar.add_child(cb)
		_line_toggles[str(ts[4])] = cb

	_legend = Label.new()
	_legend.name = "Legend"
	_legend.position = Vector2(16, 114)
	_legend.size = Vector2(1248, 42)
	_legend.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_legend.add_theme_font_size_override("font_size", 14)
	_legend.add_theme_color_override("font_color", Color(0.85, 0.82, 0.74))
	_legend.text = LEGEND_TEXT
	add_child(_legend)

	_info_label = Label.new()
	_info_label.name = "InfoLabel"
	_info_label.anchor_left = 0.0
	_info_label.anchor_right = 0.0
	_info_label.anchor_top = 1.0
	_info_label.anchor_bottom = 1.0
	_info_label.offset_left = 24
	_info_label.offset_right = 524
	_info_label.offset_top = -214
	_info_label.offset_bottom = -16
	_info_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_info_label.clip_text = true
	_info_label.add_theme_font_size_override("font_size", 15)
	_info_label.add_theme_color_override("font_color", Color(0.95, 0.92, 0.85))
	_info_label.text = "左键查看 · 拖动平移 · 滚轮缩放"
	add_child(_info_label)

	# 婚姻网络 / 部落关系页面（B5）
	_network_view = MarriageNetworkView.new()
	_network_view.name = "MarriageNetworkView"
	_network_view.anchor_left = 0.0
	_network_view.anchor_right = 1.0
	_network_view.anchor_top = 0.0
	_network_view.anchor_bottom = 1.0
	_network_view.offset_left = 0.0
	_network_view.offset_right = 0.0
	_network_view.offset_top = 64.0
	_network_view.offset_bottom = 0.0
	_network_view.visible = false
	_network_view.close_requested.connect(close)
	add_child(_network_view)

	_institution_view = InstitutionView.new()
	_institution_view.name = "InstitutionView"
	_institution_view.anchor_left = 0.0
	_institution_view.anchor_right = 1.0
	_institution_view.anchor_top = 0.0
	_institution_view.anchor_bottom = 1.0
	_institution_view.offset_left = 0.0
	_institution_view.offset_right = 0.0
	_institution_view.offset_top = 64.0
	_institution_view.offset_bottom = 0.0
	_institution_view.visible = false
	_institution_view.close_requested.connect(close)
	add_child(_institution_view)

	# 顶部三个切换入口：亲属谱系 / 婚姻网络 / 部落关系
	_tab_bar = HBoxContainer.new()
	_tab_bar.name = "PageTabs"
	_tab_bar.position = Vector2(240, 8)
	_tab_bar.add_theme_constant_override("separation", 6)
	add_child(_tab_bar)
	var tabs := [
		["TabGenealogyButton", "亲属谱系", "genealogy"],
		["TabStandardGenealogyButton", "标准谱系", "standard_genealogy"],
		["TabClanNetworkButton", "婚姻网络", "clan_network"],
		["TabTribeNetworkButton", "部落关系", "tribe_network"],
		["TabInstitutionButton", "社会制度", "institution"]
	]
	for spec in tabs:
		var tb := Button.new()
		tb.name = str(spec[0])
		tb.text = str(spec[1])
		tb.theme_type_variation = &"HeaderButton"
		tb.custom_minimum_size = Vector2(108, 46)
		tb.add_theme_font_size_override("font_size", 15)
		tb.focus_mode = Control.FOCUS_NONE
		tb.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		var target_page := str(spec[2])
		tb.pressed.connect(func() -> void: show_page(target_page))
		_tab_bar.add_child(tb)
		_tab_buttons[target_page] = tb

	# 悬停信息浮框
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
	_build_ego_panel()
	# 谱系页专项指引遮罩（置于最上层，覆盖工具栏、图例与图谱）
	_tutorial_overlay = TutorialOverlay.new()
	_tutorial_overlay.name = "TutorialOverlay"
	_tutorial_overlay.z_index = 80
	add_child(_tutorial_overlay)
	_tutorial_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_tutorial_overlay.visible = false


func _build_ego_panel() -> void:
	_ego_panel = PanelContainer.new()
	_ego_panel.name = "EgoPanel"
	_ego_panel.anchor_left = 1.0
	_ego_panel.anchor_right = 1.0
	_ego_panel.anchor_top = 0.0
	_ego_panel.anchor_bottom = 1.0
	_ego_panel.offset_left = -EGO_PANEL_WIDTH
	_ego_panel.offset_right = -14.0
	_ego_panel.offset_top = 122.0
	_ego_panel.offset_bottom = -16.0
	_ego_panel.z_index = 20
	_ego_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_ego_panel.visible = false
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.075, 0.068, 0.06, 0.97)
	style.border_color = Color(0.58, 0.47, 0.29, 0.85)
	style.set_border_width_all(1)
	style.set_corner_radius_all(10)
	style.shadow_color = Color(0, 0, 0, 0.45)
	style.shadow_size = 12
	style.content_margin_left = 14
	style.content_margin_right = 14
	style.content_margin_top = 12
	style.content_margin_bottom = 12
	_ego_panel.add_theme_stylebox_override("panel", style)
	add_child(_ego_panel)
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 9)
	_ego_panel.add_child(vbox)
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 8)
	vbox.add_child(header)
	_ego_title = Label.new()
	_ego_title.name = "EgoTitle"
	_ego_title.text = "Ego 亲属视角"
	_ego_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_ego_title.add_theme_font_size_override("font_size", 20)
	_ego_title.add_theme_color_override("font_color", Color(1.0, 0.84, 0.42))
	header.add_child(_ego_title)
	_ego_back_button = Button.new()
	_ego_back_button.name = "EgoBackButton"
	_ego_back_button.text = "返回谱系图"
	_ego_back_button.custom_minimum_size = Vector2(104, 32)
	_ego_back_button.add_theme_font_size_override("font_size", 13)
	_ego_back_button.focus_mode = Control.FOCUS_NONE
	_ego_back_button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_style_ego_button(_ego_back_button, false)
	_ego_back_button.pressed.connect(exit_ego_mode)
	header.add_child(_ego_back_button)
	var info_box := PanelContainer.new()
	info_box.name = "EgoInfoBox"
	var info_style := StyleBoxFlat.new()
	info_style.bg_color = Color(0.13, 0.115, 0.095, 0.9)
	info_style.border_color = Color(0.30, 0.26, 0.20, 0.8)
	info_style.set_border_width_all(1)
	info_style.set_corner_radius_all(6)
	info_style.content_margin_left = 10
	info_style.content_margin_right = 10
	info_style.content_margin_top = 8
	info_style.content_margin_bottom = 8
	info_box.add_theme_stylebox_override("panel", info_style)
	vbox.add_child(info_box)
	_ego_info_label = Label.new()
	_ego_info_label.name = "EgoInfoLabel"
	_ego_info_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_ego_info_label.add_theme_font_size_override("font_size", 14)
	_ego_info_label.add_theme_color_override("font_color", Color(0.88, 0.84, 0.76))
	_ego_info_label.add_theme_constant_override("line_spacing", 5)
	info_box.add_child(_ego_info_label)
	_ego_set_button = Button.new()
	_ego_set_button.name = "EgoSetButton"
	_ego_set_button.text = "将选中亲属设为 Ego"
	_ego_set_button.custom_minimum_size = Vector2(0, 34)
	_ego_set_button.add_theme_font_size_override("font_size", 14)
	_ego_set_button.focus_mode = Control.FOCUS_NONE
	_ego_set_button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_ego_set_button.disabled = true
	_style_ego_button(_ego_set_button, true)
	_ego_set_button.pressed.connect(_on_ego_set_pressed)
	vbox.add_child(_ego_set_button)
	var sep := HSeparator.new()
	sep.add_theme_constant_override("separation", 4)
	vbox.add_child(sep)
	_ego_scroll = ScrollContainer.new()
	_ego_scroll.name = "EgoScroll"
	_ego_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_ego_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	vbox.add_child(_ego_scroll)
	_ego_list = VBoxContainer.new()
	_ego_list.name = "EgoList"
	_ego_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_ego_list.add_theme_constant_override("separation", 4)
	_ego_scroll.add_child(_ego_list)
	# Ego 模式底部操作提示（替代普通图例，避免遮挡面板）
	_ego_hint_label = Label.new()
	_ego_hint_label.name = "EgoHint"
	_ego_hint_label.anchor_left = 0.0
	_ego_hint_label.anchor_right = 0.0
	_ego_hint_label.anchor_top = 1.0
	_ego_hint_label.anchor_bottom = 1.0
	_ego_hint_label.offset_left = 22.0
	_ego_hint_label.offset_right = EGO_PANEL_WIDTH + 300.0
	_ego_hint_label.offset_top = -34.0
	_ego_hint_label.offset_bottom = -12.0
	_ego_hint_label.add_theme_font_size_override("font_size", 13)
	_ego_hint_label.add_theme_color_override("font_color", Color(0.78, 0.72, 0.58, 0.9))
	_ego_hint_label.text = "金环 Ego  ·  金线 生父母  ·  青虚线 养父母"
	_ego_hint_label.visible = false
	add_child(_ego_hint_label)


## 统一 Ego 面板内深色按钮样式（accent=true 时使用金色强调，如「设为 Ego」）。
func _style_ego_button(btn: Button, accent: bool) -> void:
	var normal := StyleBoxFlat.new()
	normal.bg_color = Color(0.16, 0.135, 0.095, 0.95) if accent else Color(0.14, 0.125, 0.105, 0.95)
	normal.border_color = Color(0.62, 0.50, 0.30, 0.9) if accent else Color(0.32, 0.28, 0.22, 0.9)
	normal.set_border_width_all(1)
	normal.set_corner_radius_all(6)
	normal.content_margin_left = 10
	normal.content_margin_right = 10
	var hover := normal.duplicate()
	hover.bg_color = Color(0.24, 0.195, 0.12, 0.98)
	hover.border_color = Color(0.86, 0.68, 0.36, 0.95)
	var pressed := normal.duplicate()
	pressed.bg_color = Color(0.28, 0.22, 0.13, 0.98)
	pressed.border_color = Color(0.95, 0.78, 0.42, 1.0)
	var disabled := normal.duplicate()
	disabled.bg_color = Color(0.12, 0.11, 0.10, 0.7)
	disabled.border_color = Color(0.24, 0.22, 0.19, 0.7)
	btn.add_theme_stylebox_override("normal", normal)
	btn.add_theme_stylebox_override("hover", hover)
	btn.add_theme_stylebox_override("pressed", pressed)
	btn.add_theme_stylebox_override("disabled", disabled)
	btn.add_theme_color_override("font_color", Color(0.95, 0.88, 0.74) if accent else Color(0.88, 0.84, 0.76))
	btn.add_theme_color_override("font_hover_color", Color(1.0, 0.92, 0.72))
	btn.add_theme_color_override("font_pressed_color", Color(1.0, 0.88, 0.55))
	btn.add_theme_color_override("font_disabled_color", Color(0.55, 0.51, 0.44))


func open(simulator: WorldSimulator) -> void:
	sim = simulator
	selected_id = -1
	focus_scope = "all"
	filter_kind = "all"
	filter_id = -1
	zoom = 1.0
	pan = Vector2.ZERO
	page = "genealogy"
	if _title != null:
		_title.text = "谱系图"
	if _legend != null:
		_legend.text = SIMPLE_LEGEND_TEXT
	hovered_agent_id = -1
	hovered_gen = -1
	locked_gen = -1
	_ego_mode = false
	_ego_id = -1
	_ego_network = {}
	_ego_focus_id = -1
	_ego_highlight_path.clear()
	if _ego_panel != null:
		_ego_panel.visible = false
	tracking_selected = false
	_pan_velocity = Vector2.ZERO
	_drag_velocity = Vector2.ZERO
	_camera_anim_active = false
	visible = true
	_show_page_ui()
	refresh()
	_fit_view()
	_update_toolbar()


func close() -> void:
	if _tutorial_overlay != null:
		_tutorial_overlay.dismiss()
	visible = false
	tracking_selected = false
	_camera_anim_active = false
	_pan_velocity = Vector2.ZERO
	_dragging = false
	_hide_tooltip()
	_ego_mode = false
	_ego_id = -1
	_ego_network = {}
	_ego_focus_id = -1
	_ego_highlight_path.clear()
	if _ego_panel != null:
		_ego_panel.visible = false
	if _network_view != null:
		_network_view.visible = false
	if _institution_view != null:
		_institution_view.visible = false
	closed.emit()


func maybe_refresh(simulator: WorldSimulator) -> void:
	if not visible or simulator == null:
		return
	if sim != simulator:
		sim = simulator
		if _is_genealogy_page():
			refresh()
		elif page == "institution":
			if _institution_view != null:
				_institution_view.open(simulator)
		elif _network_view != null:
			_network_view.open(simulator, "clan" if page == "clan_network" else "tribe")
		return
	if page == "institution":
		if _institution_view != null:
			_institution_view.maybe_refresh(simulator)
		return
	if not _is_genealogy_page():
		if _network_view != null:
			_network_view.maybe_refresh(simulator)
		return
	var org := simulator.organization_system()
	var org_rev := org.revision if org != null else 0
	if org_rev != _last_org_revision or simulator.tick - _last_layout_tick >= REFRESH_INTERVAL_TICKS:
		refresh()


func refresh() -> void:
	if sim == null:
		graph = {"nodes": [], "edges": [], "by_id": {}, "generations": {}, "bounds": Rect2()}
		_last_layout_tick = -1
		_update_info()
		queue_redraw()
		return
	graph = build_graph(sim)
	_last_layout_tick = sim.tick
	var org_now := sim.organization_system()
	_last_org_revision = org_now.revision if org_now != null else 0
	if _ego_mode and _ego_id >= 0:
		_ego_network = KinshipTermResolver.build_ego_view(sim, _ego_id, 2, 2)
		_refresh_ego_panel()
	_update_info()
	_update_toolbar()
	queue_redraw()


func network_view() -> MarriageNetworkView:
	return _network_view


func institution_view() -> InstitutionView:
	return _institution_view


## 谱系页专项指引：逐块介绍页面切换、筛选、聚焦、缩放、图例、右键 Ego 聚焦与信息区。
func _on_line_toggle_toggled(enabled: bool, key: String) -> void:
	match key:
		"bio":
			show_bio_parent = enabled
		"social":
			show_social_parent = enabled
		"adoption":
			show_adoptive_parent = enabled
		"marriage":
			show_active_marriage = enabled
		"ended":
			show_ended_marriage = enabled
		"care":
			show_care = enabled
	_hovered_relation = {}
	_hide_tooltip()
	queue_redraw()


func _parent_style_visible(style: String) -> bool:
	if style == "solid":
		return show_bio_parent
	if style == "adoption":
		return show_adoptive_parent
	return show_social_parent


func _partnership_visible(active: bool) -> bool:
	return show_active_marriage if active else show_ended_marriage


## 简洁谱系页关系边是否可见（与标准谱系页的开关保持一致）。
func _simple_edge_visible(e: Dictionary) -> bool:
	var etype := str(e.get("type", ""))
	if etype == "care":
		return show_care
	if etype == "parent":
		return _parent_style_visible(str(e.get("style", "solid")))
	if etype == "partnership":
		return _partnership_visible(bool(e.get("active", false)))
	return true


func show_tutorial() -> void:
	if _tutorial_overlay == null:
		return
	if _ego_mode:
		exit_ego_mode()
	if not _is_genealogy_page():
		show_page("genealogy")
	_hide_tooltip()
	_tutorial_overlay.open(_build_tutorial_steps())


func is_tutorial_open() -> bool:
	return _tutorial_overlay != null and _tutorial_overlay.is_open()


func tutorial_overlay() -> TutorialOverlay:
	return _tutorial_overlay


func _tutorial_graph_rect() -> Rect2:
	var top := 160.0
	var bottom := maxf(size.y - 226.0, top + 160.0)
	return Rect2(16.0, top, maxf(size.x - 32.0, 200.0), bottom - top)


func _build_tutorial_steps() -> Array:
	var graph_provider := Callable(self, "_tutorial_graph_rect")
	var line_targets: Array = []
	for key in ["bio", "social", "adoption", "marriage", "ended", "care"]:
		var cb: CheckBox = _line_toggles.get(key, null)
		if cb != null:
			line_targets.append(cb)
	return [
		{
			"title": "五个观察页面",
			"body": "顶部标签可以在「亲属谱系」「标准谱系」「婚姻网络」「部落关系」和「社会制度」之间切换，从不同角度观察同一个社会。",
			"targets": [_tab_bar],
		},
		{
			"title": "筛选与范围",
			"body": "「筛选」只保留某类亲属关系或某个氏族、世系；「范围」切换查看全部谱系、当前选中人物或特定群体。",
			"targets": [_filter_button, _focus_button],
		},
		{
			"title": "聚焦与追踪",
			"body": "左键选中一位居民后，点「聚焦选中」把画面移到他身边；开启「追踪」后，即使世界继续演化，画面也会跟着他走。",
			"targets": [_focus_selected_button, _track_button],
		},
		{
			"title": "缩放与拖动",
			"body": "用 ＋ / － 或滚轮缩放，按住左键拖动平移视角；点「重置」回到完整谱系图。",
			"targets": [_zoom_in_button, _zoom_out_button, _reset_button],
		},
		{
			"title": "图例与节点",
			"body": "三角形代表男性、圆形代表女性；填充色表示世系，外环颜色表示部落，内部图案是氏族图腾。实线是生物亲子，虚线是社会亲子，点划线是收养，双横线是婚姻。",
			"targets": [_legend],
		},
		{
			"title": "关系线开关",
			"body": "工具栏右侧的勾选框可以逐类开启或关闭关系线：生物亲子、社会亲子、收养、婚姻、已终止婚姻和照料关系。取消勾选只会隐藏对应线条，不会删除任何亲属关系数据。",
			"targets": line_targets,
		},
		{
			"title": "右键聚焦：以一个人为中心",
			"body": "在任意居民节点上点右键，即可进入 Ego 中心观察模式：只保留他上下两代的亲属，右侧列出父母、伴侣、子女与照料关系。在 Ego 中右键其他节点还能切换中心，点「返回谱系图」退出。",
			"rect_provider": graph_provider,
		},
		{
			"title": "选中居民的信息",
			"body": "左键点击节点后，左下角会显示这位居民的生平、亲属关系与婚姻记录；悬停节点可快速查看简要信息，悬停某一代还能高亮同代成员。",
			"targets": [_info_label],
		},
		{
			"title": "随时再看这份指引",
			"body": "点工具栏的「指引」可以重新打开这份说明；点「关闭」回到世界。记住：在任意居民节点上点右键，就能以他为中心查看亲属网络。",
			"targets": [_help_button, _close_button],
		},
	]


## 在入口间切换：亲属谱系（斜线直连）/ 标准谱系 / 婚姻网络 / 部落关系 / 社会制度。
func show_page(target_page: String) -> void:
	if target_page != "genealogy" and target_page != "standard_genealogy" and target_page != "clan_network" and target_page != "tribe_network" and target_page != "institution":
		return
	page = target_page
	_show_page_ui()
	_update_tab_styles()
	if _is_genealogy_page():
		if _title != null:
			_title.text = "谱系图" if page == "genealogy" else "标准谱系图"
		if _legend != null:
			_legend.text = SIMPLE_LEGEND_TEXT if page == "genealogy" else LEGEND_TEXT
		_hide_tooltip()
		refresh()
	elif page == "institution":
		if _title != null:
			_title.text = "社会制度"
		_hide_tooltip()
		if _institution_view != null and sim != null:
			_institution_view.open(sim)
	else:
		if _title != null:
			_title.text = "婚姻网络" if page == "clan_network" else "部落关系"
		_hide_tooltip()
		if _network_view != null and sim != null:
			_network_view.open(sim, "clan" if page == "clan_network" else "tribe")


func _is_genealogy_page() -> bool:
	return page == "genealogy" or page == "standard_genealogy"


func _show_page_ui() -> void:
	var is_gen := _is_genealogy_page()
	if _toolbar != null:
		_toolbar.visible = is_gen
	if _legend != null:
		_legend.visible = is_gen and not _ego_mode
	if _info_label != null:
		_info_label.visible = is_gen and not _ego_mode
	if _network_view != null:
		_network_view.visible = page == "clan_network" or page == "tribe_network"
	if _institution_view != null:
		_institution_view.visible = page == "institution"
	if _ego_panel != null:
		_ego_panel.visible = is_gen and _ego_mode
	if _ego_hint_label != null:
		_ego_hint_label.visible = is_gen and _ego_mode
	_update_tab_styles()


func _update_tab_styles() -> void:
	if _tab_buttons.is_empty():
		return
	var active_key := page
	if page == "clan_network":
		active_key = "clan_network"
	elif page == "tribe_network":
		active_key = "tribe_network"
	elif page == "institution":
		active_key = "institution"
	for key in _tab_buttons.keys():
		var btn: Button = _tab_buttons[key]
		if btn == null:
			continue
		btn.theme_type_variation = &"PrimaryButton" if str(key) == active_key else &"HeaderButton"


# ============ 图谱构建（供绘制与测试共用） ============

func _compute_gen(g: Genealogy, agent_id: int, cache: Dictionary, visiting: Dictionary) -> int:
	if cache.has(agent_id):
		return int(cache[agent_id])
	if visiting.has(agent_id):
		return 0
	visiting[agent_id] = true
	var ps: Array[int] = g.parents(agent_id)
	if ps.is_empty():
		cache[agent_id] = 0
		visiting.erase(agent_id)
		return 0
	var m := 0
	for p in ps:
		m = maxi(m, _compute_gen(g, int(p), cache, visiting) + 1)
	cache[agent_id] = m
	visiting.erase(agent_id)
	return m


func _passes_filter(a: Agent, society: SocietySystem) -> bool:
	if filter_kind == "tribe":
		var clan: Clan = society.clans.get(a.clan_id, null)
		return clan != null and clan.tribe_id == filter_id
	if filter_kind == "clan":
		return a.clan_id == filter_id
	return true


func build_graph(simulator: WorldSimulator) -> Dictionary:
	var opts := {
		"filter_kind": filter_kind, "filter_id": filter_id,
		"focus_scope": focus_scope, "selected_id": selected_id,
	}
	var center_id := -1
	if _ego_mode and _ego_id >= 0:
		opts["ego_mode"] = true
		opts["ego_id"] = _ego_id
		opts["filter_kind"] = "all"
		opts["filter_id"] = -1
		opts["focus_scope"] = "all"
		center_id = _ego_id
	var built := KinshipGraphBuilder.build(simulator, opts)
	return KinshipGraphLayout.layout(built, center_id)


# ============ 视图控制 ============

func _view_center() -> Vector2:
	return Vector2(size.x * 0.5, 164.0 + maxf(size.y - 164.0 - 224.0, 100.0) * 0.5)


func world_to_screen(world_pos: Vector2) -> Vector2:
	return _view_center() + (world_pos - pan) * zoom


func screen_to_world(screen_pos: Vector2) -> Vector2:
	return (screen_pos - _view_center()) / maxf(zoom, 0.0001) + pan


func _fit_view() -> void:
	_camera_anim_active = false
	_pan_velocity = Vector2.ZERO
	if size.x < 10.0 or size.y < 10.0:
		return
	var bounds: Rect2 = graph.get("bounds", Rect2())
	if (graph.get("nodes", []) as Array).is_empty():
		return
	var w := maxf(bounds.size.x, 1.0)
	var h := maxf(bounds.size.y, 1.0)
	var zx := (size.x - 120.0) / (w + 80.0)
	var zy := maxf(size.y - 164.0 - 224.0 - 20.0, 120.0) / (h + 80.0)
	zoom = clampf(minf(zx, zy), 0.3, 1.5)
	pan = bounds.position + bounds.size * 0.5


## 缩放；传入 anchor_screen 时以鼠标位置为锚点缩放，保持鼠标下的世界位置不动。
func zoom_by(factor: float, anchor_screen: Variant = null) -> void:
	var old_zoom := zoom
	var new_zoom := clampf(zoom * factor, 0.25, 3.0)
	if is_equal_approx(old_zoom, new_zoom):
		return
	var anchor: Vector2 = _view_center()
	if anchor_screen is Vector2:
		anchor = anchor_screen
	var world_anchor := screen_to_world(anchor)
	if tracking_selected:
		tracking_selected = false
	_camera_anim_active = false
	_pan_velocity = Vector2.ZERO
	zoom = new_zoom
	pan = world_anchor - (anchor - _view_center()) / zoom
	_update_toolbar()
	queue_redraw()


func zoom_in() -> void:
	zoom_by(1.2)


func zoom_out() -> void:
	zoom_by(1.0 / 1.2)


func pan_by(delta_world: Vector2) -> void:
	if tracking_selected:
		tracking_selected = false
	_camera_anim_active = false
	pan += delta_world
	_update_toolbar()
	queue_redraw()


func reset_view() -> void:
	if _ego_mode:
		_camera_anim_active = false
		_pan_velocity = Vector2.ZERO
		_fit_ego_view()
		_update_toolbar()
		queue_redraw()
		return
	zoom = 1.0
	pan = Vector2.ZERO
	tracking_selected = false
	_camera_anim_active = false
	_pan_velocity = Vector2.ZERO
	_update_toolbar()
	queue_redraw()


## 聚焦选中居民：平滑居中并把缩放提升到可读级别；enable_tracking 为真时持续追踪。
func focus_selected(animate: bool = true, enable_tracking: bool = false) -> bool:
	if selected_id < 0 or graph.is_empty():
		return false
	var by_id: Dictionary = graph.get("by_id", {})
	var node: Dictionary = by_id.get(selected_id, {})
	if node.is_empty():
		refresh()
		node = (graph.get("by_id", {}) as Dictionary).get(selected_id, {})
	if node.is_empty():
		return false
	if enable_tracking:
		tracking_selected = true
	_pan_velocity = Vector2.ZERO
	var target_pan := Vector2(float(node["x"]), float(node["y"]))
	var target_zoom := clampf(maxf(zoom, 0.95), 0.25, 2.0)
	if animate:
		_camera_target_pan = target_pan
		_camera_target_zoom = target_zoom
		_camera_anim_active = true
	else:
		pan = target_pan
		zoom = target_zoom
		_camera_anim_active = false
	_update_toolbar()
	queue_redraw()
	return true


func toggle_tracking() -> void:
	if tracking_selected:
		tracking_selected = false
		_update_toolbar()
		queue_redraw()
		return
	if selected_id < 0:
		# 未选中居民时自动选中当前图中的第一个存活节点
		for node_v in graph.get("nodes", []):
			var node: Dictionary = node_v
			if not bool(node.get("dead", false)):
				select_agent(int(node["id"]))
				break
		if selected_id < 0 and not (graph.get("nodes", []) as Array).is_empty():
			select_agent(int(((graph.get("nodes", []) as Array)[0] as Dictionary)["id"]))
	if selected_id < 0:
		return
	tracking_selected = true
	focus_selected(true, false)
	_update_toolbar()
	queue_redraw()


func _process(delta: float) -> void:
	if not visible or not _is_genealogy_page():
		return
	var moved := false
	if _camera_anim_active:
		var k := 1.0 - exp(-delta * _camera_anim_speed)
		pan = pan.lerp(_camera_target_pan, k)
		zoom = lerpf(zoom, _camera_target_zoom, k)
		if pan.distance_to(_camera_target_pan) < 0.35 and absf(zoom - _camera_target_zoom) < 0.002:
			pan = _camera_target_pan
			zoom = _camera_target_zoom
			_camera_anim_active = false
		moved = true
	elif tracking_selected and selected_id >= 0 and not _dragging:
		var node2: Dictionary = (graph.get("by_id", {}) as Dictionary).get(selected_id, {})
		if not node2.is_empty():
			var target := Vector2(float(node2["x"]), float(node2["y"]))
			if pan.distance_to(target) > 0.25:
				pan = pan.lerp(target, 1.0 - exp(-delta * 10.0))
				moved = true
	elif not _dragging and _pan_velocity.length() > 3.0:
		pan += _pan_velocity * delta
		_pan_velocity = _pan_velocity.lerp(Vector2.ZERO, clampf(delta * 9.0, 0.0, 1.0))
		if _pan_velocity.length() < 3.0:
			_pan_velocity = Vector2.ZERO
		moved = true
	if moved:
		queue_redraw()


func select_agent(agent_id: int) -> void:
	selected_id = agent_id
	_highlight_ids.clear()
	if agent_id >= 0 and sim != null:
		_highlight_ids[agent_id] = true
		var g := sim.genealogy
		for p in g.parents(agent_id):
			_highlight_ids[int(p)] = true
		for c in g.children(agent_id, true):
			_highlight_ids[int(c)] = true
		for partner_id in g.partnerships(agent_id, true):
			_highlight_ids[int(partner_id)] = true
		for sib in g.siblings(agent_id, "any"):
			_highlight_ids[int(sib)] = true
	for node_v in graph.get("nodes", []):
		var node: Dictionary = node_v
		node["selected"] = int(node["id"]) == agent_id
	if tracking_selected and agent_id >= 0:
		focus_selected(true, false)
	_update_info()
	_update_toolbar()
	queue_redraw()


func clear_selection() -> void:
	selected_id = -1
	tracking_selected = false
	_highlight_ids.clear()
	for node_v in graph.get("nodes", []):
		var node: Dictionary = node_v
		node["selected"] = false
	_update_info()
	_update_toolbar()
	queue_redraw()


func _node_at_screen(screen_pos: Vector2) -> Dictionary:
	var best: Dictionary = {}
	var best_dist := maxf(22.0, NODE_R * zoom + 8.0)
	for node_v in graph.get("nodes", []):
		var node: Dictionary = node_v
		var p := world_to_screen(Vector2(float(node["x"]), float(node["y"])))
		var d := p.distance_to(screen_pos)
		if d <= best_dist:
			best_dist = d
			best = node
	return best


func select_at(screen_pos: Vector2) -> bool:
	var node := _node_at_screen(screen_pos)
	if not node.is_empty():
		select_agent(int(node["id"]))
		return true
	return false


# ============ Ego 中心观察模式 ============

## 进入 Ego 视角：以该居民为中心重建三代亲属图；不修改任何 Genealogy 数据。
func enter_ego_mode(agent_id: int) -> bool:
	if sim == null or sim.find_agent(agent_id) == null:
		return false
	if page != "genealogy" and page != "standard_genealogy":
		show_page("genealogy")
	_ego_mode = true
	_ego_id = agent_id
	selected_id = agent_id
	focus_scope = "all"
	filter_kind = "all"
	filter_id = -1
	_ego_focus_id = -1
	_ego_highlight_path.clear()
	hovered_agent_id = -1
	locked_gen = -1
	tracking_selected = false
	_camera_anim_active = false
	_pan_velocity = Vector2.ZERO
	_drag_velocity = Vector2.ZERO
	_ego_network = KinshipTermResolver.build_ego_view(sim, agent_id, 2, 2)
	_show_page_ui()
	# 近亲保持正常亮度，其他范围内亲属适度降低视觉权重
	_highlight_ids.clear()
	_highlight_ids[agent_id] = true
	var g := sim.genealogy
	for pid in g.parents(agent_id, true):
		_highlight_ids[int(pid)] = true
	for cid in g.children(agent_id, true):
		_highlight_ids[int(cid)] = true
	for sib in g.siblings(agent_id, "any"):
		_highlight_ids[int(sib)] = true
	for partner_id in g.partnerships(agent_id, true):
		_highlight_ids[int(partner_id)] = true
	var grp := g.marriage_group_of(agent_id)
	if not grp.is_empty():
		for mid in grp.get("member_ids", []):
			_highlight_ids[int(mid)] = true
	refresh()
	pan = Vector2.ZERO
	_fit_ego_view()
	_update_info()
	_update_toolbar()
	queue_redraw()
	return true


## 退出 Ego 视角，恢复普通系谱图。
func exit_ego_mode() -> void:
	if not _ego_mode:
		return
	_ego_mode = false
	_ego_id = -1
	_ego_network = {}
	_ego_focus_id = -1
	_ego_highlight_path.clear()
	if _ego_panel != null:
		_ego_panel.visible = false
	selected_id = -1
	_highlight_ids.clear()
	_show_page_ui()
	refresh()
	_fit_view()
	_update_info()
	_update_toolbar()
	queue_redraw()


## Ego 模式下图谱可见区域的中心（左侧画布，避开右侧 Ego 面板）。
func _ego_view_center() -> Vector2:
	var top_y := 122.0
	var bottom_y := size.y - 18.0
	return Vector2(maxf((size.x - EGO_PANEL_WIDTH - 14.0) * 0.5, 180.0), (top_y + bottom_y) * 0.5)


## 让世界坐标 world_pos 显示在 Ego 可见区域中心时所需的 pan。
func _ego_pan_for_world(world_pos: Vector2, z: float) -> Vector2:
	return world_pos + (_view_center() - _ego_view_center()) / maxf(z, 0.0001)


func _fit_ego_view() -> void:
	if size.x < 10.0 or size.y < 10.0:
		return
	var bounds: Rect2 = graph.get("bounds", Rect2())
	# Ego 位于世界原点，按原点四周最大范围计算缩放，避免不对称亲属网络被裁切
	var half_w := maxf(maxf(absf(bounds.position.x), absf(bounds.end.x)), 40.0)
	var half_h := maxf(maxf(absf(bounds.position.y), absf(bounds.end.y)), 40.0)
	var avail_w := maxf(size.x - EGO_PANEL_WIDTH - 30.0, 360.0)
	var avail_h := maxf(size.y - 122.0 - 34.0, 240.0)
	zoom = clampf(minf((avail_w * 0.5) / (half_w + 40.0), (avail_h * 0.5) / (half_h + 40.0)), 0.4, 1.5)
	pan = _ego_pan_for_world(Vector2.ZERO, zoom)


func _refresh_ego_panel() -> void:
	if _ego_panel == null:
		return
	_ego_panel.visible = _ego_mode
	if not _ego_mode or sim == null:
		return
	var ego := sim.find_agent(_ego_id)
	if ego == null:
		return
	var sex_text := "男" if ego.sex == "male" else ("女" if ego.sex == "female" else "未知")
	var status_text := "存活" if ego.alive else "已死亡"
	_ego_title.text = "Ego · %s" % ego.display_name()
	_ego_info_label.text = "姓名：%s\n性别：%s · 年龄：%d 岁 · %s\n右键任意节点可切换 Ego" % [
		ego.display_name(), sex_text, int(ego.age), status_text,
	]
	for child_v in _ego_list.get_children():
		var child: Node = child_v
		_ego_list.remove_child(child)
		child.queue_free()
	var entries: Array = _ego_network.get("entries", [])
	if entries.is_empty():
		var empty_l := Label.new()
		empty_l.text = "三代内暂无可推导的亲属关系。"
		empty_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		empty_l.add_theme_font_size_override("font_size", 14)
		empty_l.add_theme_color_override("font_color", Color(0.78, 0.74, 0.66))
		_ego_list.add_child(empty_l)
	else:
		for cat_v in KinshipTermResolver.CATEGORY_ORDER:
			var cat := str(cat_v)
			var cat_entries: Array = []
			for entry_v in entries:
				if str((entry_v as Dictionary).get("category", "")) == cat:
					cat_entries.append(entry_v)
			if cat_entries.is_empty():
				continue
			var head_row := HBoxContainer.new()
			head_row.add_theme_constant_override("separation", 7)
			var bar := ColorRect.new()
			bar.color = Color(0.86, 0.68, 0.36, 0.9)
			bar.custom_minimum_size = Vector2(3, 14)
			bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			head_row.add_child(bar)
			var header_l := Label.new()
			header_l.text = "%s  ·  %d" % [cat, cat_entries.size()]
			header_l.add_theme_font_size_override("font_size", 14)
			header_l.add_theme_color_override("font_color", Color(0.95, 0.80, 0.46))
			head_row.add_child(header_l)
			_ego_list.add_child(head_row)
			for entry_v2 in cat_entries:
				var entry: Dictionary = entry_v2
				var btn := Button.new()
				var alive_txt := "" if bool(entry.get("alive", true)) else " · 已故"
				var side_txt := ""
				if str(entry.get("side", "")) == "paternal":
					side_txt = " [父系]"
				elif str(entry.get("side", "")) == "maternal":
					side_txt = " [母系]"
				var uncertain_txt := "（待确认）" if bool(entry.get("uncertain", false)) else ""
				var nature_txt := ""
				if str(entry.get("nature", "")) == "social":
					nature_txt = "（社会）"
				elif str(entry.get("nature", "")) == "affinal" or str(entry.get("nature", "")) == "group_marriage":
					nature_txt = "（姻亲）"
				var side_badge := ""
				if str(entry.get("side", "")) == "paternal":
					side_badge = " · 父系"
				elif str(entry.get("side", "")) == "maternal":
					side_badge = " · 母系"
				btn.text = "%s%s%s%s  ·  %s（%d岁%s）" % [str(entry.get("term", "")), nature_txt, uncertain_txt, side_badge, str(entry.get("name", "")), int(entry.get("age", 0)), alive_txt]
				btn.tooltip_text = "%s · %s%s" % [cat, _ego_nature_text(str(entry.get("nature", ""))), side_txt]
				btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
				btn.custom_minimum_size = Vector2(0, 34)
				btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				btn.add_theme_font_size_override("font_size", 14)
				btn.focus_mode = Control.FOCUS_NONE
				btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
				var selected := int(entry.get("agent_id", -1)) == _ego_focus_id
				_style_ego_button(btn, selected)
				if selected:
					btn.add_theme_color_override("font_color", Color(1.0, 0.86, 0.45))
				btn.pressed.connect(_on_ego_entry_pressed.bind(entry))
				_ego_list.add_child(btn)
	if _ego_set_button != null:
		_ego_set_button.disabled = _ego_focus_id < 0
		var focus_agent := sim.find_agent(_ego_focus_id) if _ego_focus_id >= 0 else null
		if focus_agent != null:
			_ego_set_button.text = "以 %s 为新 Ego" % focus_agent.display_name()
		else:
			_ego_set_button.text = "将选中亲属设为 Ego"


func _ego_nature_text(nature: String) -> String:
	if nature == "biological":
		return "生物血亲"
	if nature == "social":
		return "社会亲属"
	if nature == "affinal":
		return "姻亲"
	if nature == "group_marriage":
		return "群婚集团"
	return "亲属"


func _on_ego_entry_pressed(entry: Dictionary) -> void:
	var target_id := int(entry.get("agent_id", -1))
	if target_id < 0 or sim == null:
		return
	_ego_focus_id = target_id
	_ego_highlight_path = (entry.get("path", []) as Array).duplicate()
	var node: Dictionary = (graph.get("by_id", {}) as Dictionary).get(target_id, {})
	if not node.is_empty():
		var target_zoom := clampf(maxf(zoom, 0.95), 0.4, 2.0)
		_camera_target_zoom = target_zoom
		_camera_target_pan = _ego_pan_for_world(Vector2(float(node["x"]), float(node["y"])), target_zoom)
		_camera_anim_active = true
		_pan_velocity = Vector2.ZERO
	_refresh_ego_panel()
	_update_info()
	queue_redraw()


func _on_ego_set_pressed() -> void:
	if _ego_focus_id >= 0:
		enter_ego_mode(_ego_focus_id)


## 供测试或外部直接高亮某个亲属条目（不触发按钮）。
func select_ego_relative(agent_id: int) -> bool:
	if not _ego_mode or sim == null:
		return false
	var paths: Dictionary = _ego_network.get("paths_by_target", {})
	if not paths.has(agent_id):
		return false
	var list: Array = paths[agent_id]
	if list.is_empty():
		return false
	var entry: Dictionary = (list[0] as Dictionary).duplicate(true)
	entry["agent_id"] = agent_id
	_on_ego_entry_pressed(entry)
	return true


func _gen_row_at_screen(screen_pos: Vector2) -> int:
	var gens: Dictionary = graph.get("generations", {})
	var best_gen := -1
	var best_dy := 1e9
	var band := maxf(30.0, NODE_R * zoom + 14.0)
	for g_v in gens.keys():
		var g := int(g_v)
		var row_screen_y := world_to_screen(Vector2(0.0, float(g) * ROW_GAP)).y
		var dy := absf(screen_pos.y - row_screen_y)
		if dy <= band and dy < best_dy:
			best_dy = dy
			best_gen = g
	return best_gen


func active_gen() -> int:
	return locked_gen if locked_gen >= 0 else hovered_gen


## 锁定/解除某一代高亮（点击代际行或再次点击同一代）。
func lock_generation(gen: int) -> void:
	if gen < 0:
		locked_gen = -1
	else:
		locked_gen = -1 if locked_gen == gen else gen
	if locked_gen >= 0:
		hovered_gen = locked_gen
	_update_tooltip(_last_mouse_screen)
	queue_redraw()


func update_hover(screen_pos: Vector2) -> void:
	_last_mouse_screen = screen_pos
	if not visible or not _is_genealogy_page():
		return
	if _dragging and _drag_moved:
		return
	var node := _node_at_screen(screen_pos)
	var new_agent := -1
	var new_gen := -1
	var new_rel: Dictionary = {}
	if not node.is_empty():
		new_agent = int(node.get("id", -1))
		new_gen = int(node.get("gen", -1))
	else:
		if page == "standard_genealogy":
			new_rel = _relation_at_screen(screen_pos)
		if new_rel.is_empty():
			new_gen = _gen_row_at_screen(screen_pos)
			if new_gen < 0 and locked_gen >= 0:
				new_gen = locked_gen
	if new_agent != hovered_agent_id or new_gen != hovered_gen or new_rel != _hovered_relation:
		hovered_agent_id = new_agent
		hovered_gen = new_gen
		_hovered_relation = new_rel
		_update_tooltip(screen_pos)
		queue_redraw()
	else:
		_position_tooltip(screen_pos)


func _update_tooltip(screen_pos: Vector2) -> void:
	if _tooltip_panel == null or sim == null:
		return
	var text := ""
	if hovered_agent_id >= 0:
		text = build_hover_text(sim, hovered_agent_id)
	elif not _hovered_relation.is_empty():
		text = build_relation_hover_text(_hovered_relation)
	elif hovered_gen >= 0:
		text = build_gen_hover_text(hovered_gen)
	if text == "":
		_tooltip_panel.visible = false
		return
	_tooltip_label.text = text
	_tooltip_panel.visible = true
	_position_tooltip(screen_pos)


func _dist_to_segment(p: Vector2, a: Vector2, b: Vector2) -> float:
	var ab := b - a
	var l2 := ab.length_squared()
	if l2 <= 0.0001:
		return p.distance_to(a)
	var t := clampf((p - a).dot(ab) / l2, 0.0, 1.0)
	return p.distance_to(a + ab * t)


func _relation_at_screen(screen_pos: Vector2) -> Dictionary:
	var threshold := maxf(10.0, 8.0 * zoom)
	for me_v in graph.get("marriage_edges", []):
		var me: Dictionary = me_v
		if not _partnership_visible(bool(me.get("active", false))):
			continue
		for seg_v in me.get("segments", []):
			var seg: Array = seg_v
			var a := world_to_screen(seg[0] as Vector2)
			var b := world_to_screen(seg[1] as Vector2)
			if _dist_to_segment(screen_pos, a, b) <= threshold:
				return {"type": "marriage", "edge": me}
	for pg_v in graph.get("parent_groups", []):
		var pg: Dictionary = pg_v
		if not _parent_style_visible(str(pg.get("style", "solid"))):
			continue
		for seg_v2 in pg.get("segments", []):
			var seg2: Array = seg_v2
			var a2 := world_to_screen(seg2[0] as Vector2)
			var b2 := world_to_screen(seg2[1] as Vector2)
			if _dist_to_segment(screen_pos, a2, b2) <= threshold:
				return {"type": "parent", "group": pg}
	return {}


func build_relation_hover_text(rel: Dictionary) -> String:
	if sim == null or rel.is_empty():
		return ""
	var rtype := str(rel.get("type", ""))
	if rtype == "marriage":
		var me: Dictionary = rel.get("edge", {})
		var a := sim.find_agent(int(me.get("a", -1)))
		var b := sim.find_agent(int(me.get("b", -1)))
		if a == null or b == null:
			return ""
		var tps := maxi(sim.history.ticks_per_year, 1)
		var active := bool(me.get("active", false))
		var lines: Array[String] = []
		lines.append("婚姻关系：%s — %s" % [a.display_name(), b.display_name()])
		lines.append("开始时间：第 %d 年" % (int(me.get("since_tick", 0)) / tps))
		if active:
			lines.append("婚姻状态：当前有效")
		else:
			var end_tick := int(me.get("until_tick", -1))
			lines.append("婚姻状态：已终止%s" % (("（第 %d 年）" % (end_tick / tps)) if end_tick >= 0 else ""))
		var common: Array[String] = []
		for cid in sim.genealogy.children(a.id, true):
			var cid_i := int(cid)
			if sim.genealogy.biological_parents(cid_i).has(b.id) or sim.genealogy.social_parents(cid_i).has(b.id):
				var c := sim.find_agent(cid_i)
				common.append(c.display_name() if c != null else "一位居民")
		lines.append("共同子女：%s" % ("、".join(common) if not common.is_empty() else "无"))
		var ca: Clan = sim.society_system().clans.get(a.clan_id, null)
		var cb: Clan = sim.society_system().clans.get(b.clan_id, null)
		lines.append("当前氏族：%s / %s" % [ca.name if ca != null else "无氏族", cb.name if cb != null else "无氏族"])
		return "\n".join(lines)
	if rtype == "parent":
		var pg: Dictionary = rel.get("group", {})
		var pnames: Array[String] = []
		for pid in pg.get("parent_ids", []):
			var pa := sim.find_agent(int(pid))
			if pa != null:
				pnames.append(pa.display_name())
		var cnames: Array[String] = []
		for cid2 in pg.get("child_ids", []):
			var ca2 := sim.find_agent(int(cid2))
			if ca2 != null:
				cnames.append(ca2.display_name())
		var kind := str(pg.get("kind", ""))
		var kind_label := "生物亲子"
		if kind == KinshipGraphBuilder.EDGE_ADOPTIVE_PARENT:
			kind_label = "收养关系"
		elif kind == KinshipGraphBuilder.EDGE_SOCIAL_PARENT:
			kind_label = "社会亲子"
		var lines2: Array[String] = []
		lines2.append("亲子关系：%s" % kind_label)
		lines2.append("父母：%s" % ("、".join(pnames) if not pnames.is_empty() else "无"))
		lines2.append("子女：%s" % ("、".join(cnames) if not cnames.is_empty() else "无"))
		return "\n".join(lines2)
	return ""


func _position_tooltip(screen_pos: Vector2) -> void:
	if _tooltip_panel == null or not _tooltip_panel.visible:
		return
	var min_size := _tooltip_panel.get_combined_minimum_size()
	var x := clampf(screen_pos.x + 18.0, 8.0, maxf(size.x - min_size.x - 8.0, 8.0))
	var y := clampf(screen_pos.y + 18.0, 8.0, maxf(size.y - min_size.y - 8.0, 8.0))
	_tooltip_panel.position = Vector2(x, y)


func _hide_tooltip() -> void:
	if _tooltip_panel != null:
		_tooltip_panel.visible = false
	hovered_agent_id = -1
	hovered_gen = -1
	_hovered_relation = {}


func build_hover_text(simulator: WorldSimulator, agent_id: int) -> String:
	var a := simulator.find_agent(agent_id)
	if a == null:
		return ""
	var g := simulator.genealogy
	var society := simulator.society_system()
	var lines: Array[String] = []
	lines.append(a.display_name())
	lines.append("年龄：%d 岁" % int(a.age))
	lines.append("状态：%s" % ("存活" if a.alive else "已死亡"))
	var bp := g.biological_parents(a.id)
	var sp := g.social_parents(a.id)
	if not bp.is_empty():
		lines.append("父母：%s" % _fmt_names(simulator, bp))
	elif not sp.is_empty():
		lines.append("父母：%s" % _fmt_names(simulator, sp))
	if not sp.is_empty() and not bp.is_empty():
		lines.append("社会父母：%s" % _fmt_names(simulator, sp))
	var active_p := g.active_partnerships(a.id)
	var all_p := g.partnerships(a.id, true)
	if not active_p.is_empty():
		lines.append("配偶：%s" % _fmt_names(simulator, active_p))
	elif not all_p.is_empty():
		lines.append("配偶：%s（已结束）" % _fmt_names(simulator, all_p))
	var kids := g.children(a.id, true)
	if not kids.is_empty():
		lines.append("子女：%d 人" % kids.size())
	var org := simulator.organization_system()
	var lineage: Lineage = org.lineages.get(a.lineage_id, null) if org != null and a.lineage_id >= 0 else null
	if lineage != null:
		lines.append("世系：%s" % lineage.name)
	var clan: Clan = society.clans.get(a.clan_id, null) if society != null else null
	if clan != null:
		lines.append("氏族：%s%s" % [clan.name, "" if clan.is_active() else "（已解体）"])
	var tribe: Tribe = society.tribe_of_clan(a.clan_id) if (society != null and clan != null and clan.is_active()) else null
	if tribe != null:
		lines.append("部落：%s" % tribe.name)
	return "\n".join(lines)


func gen_label(gen: int) -> String:
	if not _ego_mode:
		return "第 %d 代" % gen
	if gen == 0:
		return "同代（Ego 所在代）"
	if gen == -1:
		return "上一代"
	if gen == -2:
		return "上两代"
	if gen == 1:
		return "下一代"
	if gen == 2:
		return "下两代"
	if gen < 0:
		return "上 %d 代" % -gen
	return "下 %d 代" % gen


func build_gen_hover_text(gen: int) -> String:
	var gens: Dictionary = graph.get("generations", {})
	var st: Dictionary = gens.get(gen, {})
	if st.is_empty():
		return ""
	var lock_text := "已锁定 · 点击该代解除" if locked_gen == gen else "点击该代锁定高亮"
	return "%s\n出生 %d 人 · 存活 %d · 死亡 %d\n形成家庭 %d 个 · 世系分支 %d 个\n%s" % [
		gen_label(gen), int(st.get("births", 0)), int(st.get("alive", 0)), int(st.get("dead", 0)),
		int(st.get("families", 0)), int(st.get("lineages", 0)), lock_text,
	]


func _fmt_names(simulator: WorldSimulator, ids: Array) -> String:
	var parts: Array[String] = []
	for id_v in ids:
		var other := simulator.find_agent(int(id_v))
		parts.append(other.display_name() if other != null else "一位居民")
	return "、".join(parts)


func _handle_click(screen_pos: Vector2) -> void:
	var node := _node_at_screen(screen_pos)
	if not node.is_empty():
		select_agent(int(node["id"]))
		return
	var gen := _gen_row_at_screen(screen_pos)
	if gen >= 0:
		lock_generation(gen)
	else:
		if locked_gen >= 0:
			lock_generation(-1)
		if selected_id >= 0:
			clear_selection()


func set_filter(kind: String, id: int = -1) -> void:
	filter_kind = kind
	filter_id = id
	refresh()


## 切换显示范围（"all" 全部谱系 / "ego" 聚焦选中居民）；避免与 Control.set_focus_scope 冲突而改名。
func set_focus_scope(mode: String) -> void:
	focus_scope = mode
	if mode == "ego" and selected_id < 0 and sim != null:
		var first_id := -1
		for agent_v in sim.agents:
			var a: Agent = agent_v
			if a.alive:
				first_id = a.id
				break
		selected_id = first_id
	refresh()


func cycle_filter() -> void:
	var options: Array = [["all", -1]]
	if sim != null:
		var society := sim.society_system()
		var tids: Array = society.tribes.keys()
		tids.sort()
		for tid in tids:
			options.append(["tribe", int(tid)])
		var cids: Array = society.clans.keys()
		cids.sort()
		for cid in cids:
			options.append(["clan", int(cid)])
	var idx := 0
	for i in range(options.size()):
		if str(options[i][0]) == filter_kind and int(options[i][1]) == filter_id:
			idx = i
			break
	var next: Array = options[(idx + 1) % options.size()]
	set_filter(str(next[0]), int(next[1]))


func cycle_focus() -> void:
	set_focus_scope("ego" if focus_scope == "all" else "all")


func _update_toolbar() -> void:
	if _filter_button == null:
		return
	var show_nav := not _ego_mode
	_filter_button.visible = show_nav
	_focus_button.visible = show_nav
	if _focus_selected_button != null:
		_focus_selected_button.visible = show_nav
	if _track_button != null:
		_track_button.visible = show_nav
	var filter_text := "筛选：全部"
	if filter_kind == "tribe" and sim != null:
		var t: Tribe = sim.society_system().tribes.get(filter_id, null)
		filter_text = "筛选：%s" % (t.name if t != null else "部落%d" % filter_id)
	elif filter_kind == "clan" and sim != null:
		var c: Clan = sim.society_system().clans.get(filter_id, null)
		filter_text = "筛选：%s" % (c.name if c != null else "氏族%d" % filter_id)
	_filter_button.text = filter_text
	_focus_button.text = "范围：聚焦选中" if focus_scope == "ego" else "范围：全部谱系"
	if _focus_selected_button != null:
		_focus_selected_button.disabled = selected_id < 0
	if _track_button != null:
		_track_button.text = "追踪：开" if tracking_selected else "追踪：关"
		_track_button.theme_type_variation = &"PrimaryButton" if tracking_selected else &"HeaderButton"


func _update_info() -> void:
	if _info_label == null:
		return
	if sim == null or selected_id < 0:
		_info_label.text = "左键查看 · 拖动平移 · 滚轮缩放"
	else:
		_info_label.text = build_info_text(sim, selected_id)
	_refresh_info_layout()


## 信息面板按文本内容自适应高度：未选中居民时只占一行高，避免大块空框遮挡谱系图。
func _refresh_info_layout() -> void:
	if _info_label == null:
		return
	var panel_w := minf(420.0, size.x - 28.0)
	var font := _info_label.get_theme_default_font()
	if font == null:
		font = ThemeDB.fallback_font
	var text_w := maxf(panel_w - 20.0, 80.0)
	var text_size := font.get_multiline_string_size(_info_label.text, HORIZONTAL_ALIGNMENT_LEFT, text_w, 15)
	var panel_h := clampf(text_size.y + 18.0, 40.0, 280.0)
	_info_panel_height = panel_h
	_info_label.offset_left = 24.0
	_info_label.offset_right = 14.0 + panel_w - 10.0
	_info_label.offset_top = -panel_h - 7.0
	_info_label.offset_bottom = -21.0


func build_info_text(simulator: WorldSimulator, agent_id: int) -> String:
	var a := simulator.find_agent(agent_id)
	if a == null:
		return ""
	var g := simulator.genealogy
	var society := simulator.society_system()
	var clan: Clan = society.clans.get(a.clan_id, null)
	var tribe: Tribe = society.tribe_of_clan(a.clan_id)
	var lines: Array[String] = []
	var totem_text := "无氏族"
	if clan != null:
		var totem: Totem = society.totems.get(clan.totem_id, null)
		totem_text = "氏族「%s」（图腾：%s）" % [clan.name, totem.name if totem != null else "无"]
	lines.append("%s · %s · %s · %s · %d 岁" % [
		a.display_name(), "女" if a.sex == "female" else "男",
		"存活" if a.alive else "已死亡",
		totem_text,
		int(a.age),
	])
	lines.append("部落：%s" % (tribe.name if tribe != null else "无"))
	var active_p: Array[int] = g.active_partnerships(a.id)
	var all_p: Array[int] = g.partnerships(a.id, true)
	lines.append("伴侣：%s%s" % [
		_fmt_ids(active_p),
		("（历史：%s）" % _fmt_ids(_diff_ids(all_p, active_p))) if not _diff_ids(all_p, active_p).is_empty() else "",
	])
	lines.append("生物父母：%s · 社会父母：%s" % [_fmt_ids(g.biological_parents(a.id)), _fmt_ids(g.social_parents(a.id))])
	lines.append("照料者：%s · 被照料者：%s" % [_fmt_ids(g.caregivers(a.id)), _fmt_ids(g.dependents(a.id))])
	lines.append("子女：%s · 兄弟姐妹：%s" % [_fmt_ids(g.children(a.id, true)), _fmt_ids(g.siblings(a.id, "any"))])
	lines.append("祖先：%d 人 · 后代：%d 人" % [g.ancestors(a.id).size(), g.descendants(a.id).size()])
	# 跨氏族亲属（2 步内且氏族不同）
	var cross: Array[String] = []
	for kin_id in g.kin_of(a.id, 2):
		var other := simulator.find_agent(int(kin_id))
		if other == null or other.clan_id < 0 or other.clan_id == a.clan_id:
			continue
		var oclan: Clan = society.clans.get(other.clan_id, null)
		cross.append("%s（%s）" % [other.display_name(), oclan.name if oclan != null else "未知"])
		if cross.size() >= 6:
			break
	lines.append("跨氏族亲属：%s" % ("、".join(cross) if not cross.is_empty() else "无"))
	return "\n".join(lines)


func _diff_ids(all_ids: Array[int], active: Array[int]) -> Array[int]:
	var out: Array[int] = []
	for x in all_ids:
		if not active.has(x):
			out.append(x)
	return out


func _fmt_ids(ids: Array[int]) -> String:
	if ids.is_empty():
		return "无"
	var parts: Array[String] = []
	for x in ids:
		var a := sim.find_agent(int(x)) if sim != null else null
		parts.append(a.display_name() if a != null else "一位居民")
	return "、".join(parts)


# ============ 绘制 ============

func _with_alpha(c: Color, factor: float) -> Color:
	return Color(c.r, c.g, c.b, clampf(c.a * factor, 0.0, 1.0))


func _triangle_points(p: Vector2, r: float) -> PackedVector2Array:
	return PackedVector2Array([
		p + Vector2(0.0, -r * 1.15),
		p + Vector2(r * 1.08, r * 0.85),
		p + Vector2(-r * 1.08, r * 0.85),
	])


## 从中心沿 dir 到形状边界的距离（用于把连线裁剪到节点外部，避免连线穿过贴图）。
func _shape_extent(p: Vector2, r: float, shape: String, dir: Vector2) -> float:
	if shape == "square":
		var tx := r / maxf(absf(dir.x), 0.0001)
		var ty := r / maxf(absf(dir.y), 0.0001)
		return minf(tx, ty)
	if shape != "triangle":
		return r
	var pts := _triangle_points(p, r)
	var best := 1e9
	for i in range(3):
		var a := pts[i]
		var b := pts[(i + 1) % 3]
		var e := b - a
		var denom := dir.x * e.y - dir.y * e.x
		if absf(denom) < 0.00001:
			continue
		var diff := a - p
		var t := (diff.x * e.y - diff.y * e.x) / denom
		var u := (diff.x * dir.y - diff.y * dir.x) / denom
		if t > 0.0 and u >= 0.0 and u <= 1.0 and t < best:
			best = t
	return best if best < 1e8 else r


func _draw_shape(p: Vector2, r: float, shape: String, fill: Color, outline: Color, outline_w: float) -> void:
	if shape == "square":
		var rect := Rect2(p - Vector2(r, r), Vector2(r * 2.0, r * 2.0))
		if fill.a > 0.0:
			draw_rect(rect, fill, true)
		if outline_w > 0.0 and outline.a > 0.0:
			draw_rect(rect, outline, false, outline_w)
		return
	if shape == "triangle":
		var pts := _triangle_points(p, r)
		if fill.a > 0.0:
			draw_colored_polygon(pts, fill)
		if outline_w > 0.0:
			draw_polyline(PackedVector2Array([pts[0], pts[1], pts[2], pts[0]]), outline, outline_w, true)
	else:
		if fill.a > 0.0:
			draw_circle(p, r, fill)
		if outline_w > 0.0:
			draw_arc(p, r, 0.0, TAU, 28, outline, outline_w)


func _draw_shape_ring(p: Vector2, r: float, shape: String, color: Color, width: float, dashed: bool) -> void:
	var gap_r := r + 2.6
	if shape != "triangle":
		if not dashed:
			draw_arc(p, gap_r, 0.0, TAU, 28, color, width)
		else:
			var seg := 0
			while seg < 12:
				draw_arc(p, gap_r, TAU * float(seg) / 12.0, TAU * (float(seg) + 0.55) / 12.0, 6, color, width)
				seg += 1
		return
	var pts := _triangle_points(p, gap_r)
	if not dashed:
		draw_polyline(PackedVector2Array([pts[0], pts[1], pts[2], pts[0]]), color, width, true)
		return
	for i in range(3):
		var a := pts[i]
		var b := pts[(i + 1) % 3]
		var total := a.distance_to(b)
		if total <= 0.01:
			continue
		var dir := (b - a) / total
		var pos := 0.0
		while pos < total:
			var seg_end := minf(pos + 7.0, total)
			draw_line(a + dir * pos, a + dir * seg_end, color, width, true)
			pos = seg_end + 5.0


func _rect_overlaps_any(rect: Rect2, list: Array) -> bool:
	for item_v in list:
		if rect.intersects(item_v as Rect2):
			return true
	return false


func _group_alpha(node_ids: Array, agen: int) -> float:
	var by_id: Dictionary = graph.get("by_id", {})
	var alpha := 1.0
	var any_dead := false
	var any_in_gen := agen < 0
	var any_highlight := selected_id < 0
	for nid_v in node_ids:
		var nd: Dictionary = by_id.get(int(nid_v), {})
		if nd.is_empty():
			continue
		if bool(nd.get("dead", false)):
			any_dead = true
		if agen >= 0 and int(nd.get("gen", -1)) == agen:
			any_in_gen = true
		if selected_id >= 0 and _highlight_ids.has(int(nid_v)):
			any_highlight = true
	if any_dead:
		alpha *= 0.55
	if not any_in_gen:
		alpha *= 0.22
	if not any_highlight:
		alpha *= 0.28
	return alpha


func _draw_parent_branches(agen: int) -> void:
	for pg_v in graph.get("parent_groups", []):
		var pg: Dictionary = pg_v
		var style := str(pg.get("style", "solid"))
		if not _parent_style_visible(style):
			continue
		var alpha := _group_alpha(pg.get("node_ids", []), agen)
		var hovered: bool = not _hovered_relation.is_empty() and str(_hovered_relation.get("type", "")) == "parent" and _hovered_relation.get("group", {}) == pg
		var child_hover := hovered_agent_id >= 0 and (pg.get("child_ids", []) as Array).has(hovered_agent_id)
		var parent_hover := hovered_agent_id >= 0 and (pg.get("parent_ids", []) as Array).has(hovered_agent_id)
		var col := Color(0.88, 0.83, 0.72, 0.9)
		if style == "adoption":
			col = Color(0.55, 0.75, 1.0, 0.95)
		elif style == "social":
			col = Color(0.72, 0.76, 0.86, 0.9)
		if child_hover:
			# 悬停子女节点：高亮其父母连线
			col = Color(1.0, 0.86, 0.42, 1.0)
			alpha = maxf(alpha, 0.95)
		elif parent_hover:
			col = Color(0.58, 0.9, 0.95, 0.98)
			alpha = maxf(alpha, 0.85)
		elif hovered:
			col = col.lightened(0.25)
		var w := maxf(1.5, (2.0 if (hovered or parent_hover) else 2.2 if child_hover else 2.0) * zoom)
		if child_hover:
			w = maxf(3.0, 3.4 * zoom)
		elif parent_hover:
			w = maxf(2.4, 2.8 * zoom)
		# 收养/社会亲子：不绘制横向分支线（横线跨家庭区域太乱），只画父母到子女的短虚线连接
		if style != "solid":
			var by_id_p: Dictionary = graph.get("by_id", {})
			var r_p := clampf(NODE_R * zoom, 6.0, 26.0)
			for pid_v in pg.get("parent_ids", []):
				var pn_p: Dictionary = by_id_p.get(int(pid_v), {})
				if pn_p.is_empty():
					continue
				var pa_p := world_to_screen(Vector2(float(pn_p["x"]), float(pn_p["y"])))
				for cid_v in pg.get("child_ids", []):
					var cn_p: Dictionary = by_id_p.get(int(cid_v), {})
					if cn_p.is_empty():
						continue
					var pb_p := world_to_screen(Vector2(float(cn_p["x"]), float(cn_p["y"])))
					var start_p := Vector2(pa_p.x, pa_p.y + r_p)
					var end_p := Vector2(pb_p.x, pb_p.y - r_p)
					if start_p.distance_to(end_p) < 4.0:
						continue
					var c_p := _with_alpha(col, alpha)
					if style == "adoption":
						_draw_dashed(start_p, end_p, c_p, w, 9.0, 4.0)
					else:
						_draw_dashed(start_p, end_p, c_p, w, 6.0, 5.0)
			continue
		for seg_v in pg.get("segments", []):
			var seg: Array = seg_v
			var a := world_to_screen(seg[0] as Vector2)
			var b := world_to_screen(seg[1] as Vector2)
			var c := _with_alpha(col, alpha)
			if style == "solid":
				draw_line(a, b, c, w, true)
			elif style == "adoption":
				_draw_dashed(a, b, c, w, 9.0, 4.0)
			else:
				_draw_dashed(a, b, c, w, 6.0, 5.0)
		for j_v in pg.get("junctions", []):
			var jp := world_to_screen(j_v as Vector2)
			draw_circle(jp, maxf(2.0, 2.6 * zoom), _with_alpha(col, alpha))


func _draw_marriage_edges(agen: int) -> void:
	for me_v in graph.get("marriage_edges", []):
		var me: Dictionary = me_v
		if not _partnership_visible(bool(me.get("active", false))):
			continue
		var alpha := _group_alpha([int(me["a"]), int(me["b"])], agen)
		var active := bool(me.get("active", false))
		var hovered: bool = not _hovered_relation.is_empty() and str(_hovered_relation.get("type", "")) == "marriage" and _hovered_relation.get("edge", {}) == me
		var base_col := Color(0.95, 0.55, 0.62, 0.95) if active else Color(0.62, 0.6, 0.6, 0.88)
		if hovered:
			base_col = base_col.lightened(0.25)
		var w := maxf(1.6, (2.8 if active else 2.0) * zoom)
		var c := _with_alpha(base_col, alpha)
		for seg_v in me.get("segments", []):
			var seg: Array = seg_v
			var a := world_to_screen(seg[0] as Vector2)
			var b := world_to_screen(seg[1] as Vector2)
			var horizontal := absf(a.y - b.y) < 0.5
			if active:
				if horizontal:
					# 双横线表示婚姻关系
					draw_line(a + Vector2(0.0, -2.4), b + Vector2(0.0, -2.4), c, w, true)
					draw_line(a + Vector2(0.0, 2.4), b + Vector2(0.0, 2.4), c, w, true)
				else:
					# 跨代婚姻的垂直段同样使用双线
					draw_line(a + Vector2(-2.4, 0.0), b + Vector2(-2.4, 0.0), c, w, true)
					draw_line(a + Vector2(2.4, 0.0), b + Vector2(2.4, 0.0), c, w, true)
			else:
				# 已终止婚姻：单虚线 + 中点斜线
				_draw_dashed(a, b, c, w, 5.0, 5.0)
				var seg_len := a.distance_to(b)
				if seg_len > 16.0:
					var mid := (a + b) * 0.5
					if horizontal:
						draw_line(mid + Vector2(-6.0, 6.0), mid + Vector2(6.0, -6.0), c, w, true)
					else:
						draw_line(mid + Vector2(-6.0, 6.0), mid + Vector2(6.0, -6.0), c, w, true)


func _draw_care_edges(agen: int) -> void:
	if not show_care:
		return
	var by_id: Dictionary = graph.get("by_id", {})
	for ce_v in graph.get("care_edges", []):
		var ce: Dictionary = ce_v
		var na: Dictionary = by_id.get(int(ce["a"]), {})
		var nb: Dictionary = by_id.get(int(ce["b"]), {})
		if na.is_empty() or nb.is_empty():
			continue
		var alpha := _group_alpha([int(ce["a"]), int(ce["b"])], agen)
		var pa := world_to_screen(Vector2(float(na["x"]), float(na["y"])))
		var pb := world_to_screen(Vector2(float(nb["x"]), float(nb["y"])))
		var col := Color(0.55, 0.85, 0.55, 0.9) if bool(ce.get("active", false)) else Color(0.45, 0.6, 0.45, 0.6)
		_draw_dashed(pa, pb, _with_alpha(col, alpha), maxf(1.2, 1.6 * zoom), 4.0, 4.0)


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.07, 0.06, 0.05, 1.0))
	if page == "genealogy":
		_draw_simple()
		return
	if page != "standard_genealogy":
		return
	var font := get_theme_default_font()
	if font == null:
		font = ThemeDB.fallback_font
	var r := clampf(NODE_R * zoom, 6.0, 26.0)
	var agen := active_gen()
	_draw_canvas_grid()
	_draw_generation_guides(font, r, agen)
	_draw_marriage_group_boxes(font, agen)
	# 1. 亲子线 / 兄弟姐妹分支线（生物实线、社会虚线、收养点划线）
	_draw_parent_branches(agen)
	# 2. 婚姻线（每段独立路径；当前双横线、已终止虚线+斜线）
	_draw_marriage_edges(agen)
	# 3. 照料关系默认隐藏
	_draw_care_edges(agen)
	_draw_ego_edge_highlights(r)
	# 4. 个人节点与标签
	_draw_graph_nodes(font, r, agen)
	_draw_ego_overlay(font, r)
	if (graph.get("nodes", []) as Array).is_empty():
		draw_string(font, Vector2(30, size.y * 0.5), "当前筛选条件下没有可显示的居民", HORIZONTAL_ALIGNMENT_LEFT, -1, 22, Color(0.85, 0.82, 0.74))
	_draw_info_backdrop()


## 群婚集团框：不同集团使用不同颜色，半透明填充 + 彩色描边，标题置于框内左上角。
func _draw_marriage_group_boxes(font: Font, agen: int) -> void:
	for box_v in graph.get("group_boxes", []):
		var box: Dictionary = box_v
		var members: Array = box.get("member_ids", [])
		var related := agen < 0
		if not related:
			for mid_v in members:
				var nd: Dictionary = (graph.get("by_id", {}) as Dictionary).get(int(mid_v), {})
				if not nd.is_empty() and int(nd.get("gen", 0)) == agen:
					related = true
					break
		var bounds: Rect2 = box["bounds"]
		var p1 := world_to_screen(bounds.position)
		var p2 := world_to_screen(bounds.position + bounds.size)
		var rect := Rect2(p1, p2 - p1)
		if rect.end.x < 0.0 or rect.position.x > size.x or rect.end.y < 0.0 or rect.position.y > size.y:
			continue
		var col: Color = box.get("color", Color(0.88, 0.42, 0.46))
		var alpha := 1.0 if related else 0.45
		draw_rect(rect, Color(col.r, col.g, col.b, 0.10 * alpha), true)
		draw_rect(rect, Color(col.r, col.g, col.b, 0.85 * alpha), false, 2.0)
		var title := str(box.get("label", "群婚集团"))
		draw_string(font, Vector2(rect.position.x + 10.0, rect.position.y + 20.0), title, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(col.r, col.g, col.b, alpha))


## 画布底纹：低对比度点阵，让大片深色背景更有层次且不干扰关系线。
func _draw_canvas_grid() -> void:
	var step := 68.0
	var alpha := 0.05 if _ego_mode else 0.028
	var col := Color(0.92, 0.84, 0.66, alpha)
	var off_x := fposmod(pan.x * zoom, step)
	var off_y := fposmod(pan.y * zoom, step)
	var x := off_x
	while x < size.x:
		var y := off_y
		while y < size.y:
			draw_circle(Vector2(x, y), 1.15, col)
			y += step
		x += step


func _draw_generation_guides(font: Font, r: float, agen: int) -> void:
	var gens_map: Dictionary = graph.get("generations", {})
	var gen_keys: Array = gens_map.keys()
	gen_keys.sort()
	for gk_v in gen_keys:
		var gk := int(gk_v)
		var gy := world_to_screen(Vector2(0.0, float(gk) * ROW_GAP)).y
		if gy < -20.0 or gy > size.y + 20.0:
			continue
		draw_line(Vector2(0.0, gy), Vector2(size.x, gy), Color(0.75, 0.68, 0.52, 0.09), 1.0)
		var gst: Dictionary = gens_map[gk_v]
		var glabel := "%s · 存活 %d / 死亡 %d" % [gen_label(gk), int(gst.get("alive", 0)), int(gst.get("dead", 0))]
		draw_string(font, Vector2(14.0, gy - r - 8.0), glabel, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(0.78, 0.72, 0.58, 0.55))
	if agen >= 0:
		var row_y := world_to_screen(Vector2(0.0, float(agen) * ROW_GAP)).y
		var band_h := maxf(ROW_GAP * zoom * 0.5, r + 24.0)
		draw_rect(Rect2(0.0, row_y - band_h, size.x, band_h * 2.0), Color(1.0, 0.82, 0.25, 0.07))
		var active_label := "%s%s" % [gen_label(agen), "（已锁定）" if locked_gen == agen else ""]
		draw_string(font, Vector2(18.0, row_y - band_h + 24.0), active_label, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Color(1.0, 0.86, 0.5, 0.9))


func _draw_info_backdrop() -> void:
	if _ego_mode:
		return
	if size.y > 320.0:
		var panel_w := minf(420.0, size.x - 28.0)
		var panel_rect := Rect2(14.0, size.y - 14.0 - _info_panel_height, panel_w, _info_panel_height)
		draw_rect(panel_rect, Color(0.13, 0.11, 0.09, 0.94))
		draw_rect(panel_rect, Color(0.45, 0.38, 0.26, 0.6), false, 1.0)


## Ego 模式连线高亮：生物父母金色实线、社会父母青色虚线/点划线；亲属关系路径金色加粗。
func _draw_ego_edge_highlights(r: float) -> void:
	if not _ego_mode or sim == null or not graph.has("by_id"):
		return
	var by_id: Dictionary = graph.get("by_id", {})
	var g := sim.genealogy
	var gold := Color(1.0, 0.82, 0.30, 0.98)
	var cyan := Color(0.48, 0.86, 1.0, 0.96)
	if show_bio_parent:
		for pid in g.biological_parents(_ego_id):
			_draw_ego_edge(by_id, int(pid), _ego_id, gold, maxf(3.8, 4.2 * zoom), "solid")
	for e_v in g.edges:
		var e: Dictionary = e_v
		if str(e["type"]) != Genealogy.TYPE_PARENT_SOCIAL or int(e["b"]) != _ego_id:
			continue
		var sub := str(e.get("subtype", ""))
		var style := "adoption" if sub == "adoption" else "social"
		if not _parent_style_visible(style):
			continue
		_draw_ego_edge(by_id, int(e["a"]), _ego_id, cyan, maxf(3.0, 3.4 * zoom), style)
	if _ego_highlight_path.size() >= 2:
		for i in range(_ego_highlight_path.size() - 1):
			_draw_ego_edge(by_id, int(_ego_highlight_path[i]), int(_ego_highlight_path[i + 1]), Color(1.0, 0.88, 0.48, 0.95), maxf(3.2, 3.6 * zoom), "solid")


func _draw_ego_edge(by_id: Dictionary, a_id: int, b_id: int, color: Color, width: float, style: String) -> void:
	var na: Dictionary = by_id.get(a_id, {})
	var nb: Dictionary = by_id.get(b_id, {})
	if na.is_empty() or nb.is_empty():
		return
	var pa := world_to_screen(Vector2(float(na["x"]), float(na["y"])))
	var pb := world_to_screen(Vector2(float(nb["x"]), float(nb["y"])))
	var dir := pb - pa
	var dist := dir.length()
	var rr := clampf(NODE_R * zoom, 6.0, 26.0) + 5.0
	if dist <= rr * 2.0 + 2.0:
		return
	var dn := dir / dist
	var start := pa + dn * rr
	var end := pb - dn * rr
	if style == "solid":
		draw_line(start, end, color, width, true)
	elif style == "adoption":
		_draw_dashed(start, end, color, width, 9.0, 4.0)
	else:
		_draw_dashed(start, end, color, width, 6.0, 5.0)


## Ego 节点、生物/社会父母节点与当前聚焦亲属的视觉标识。
func _draw_ego_overlay(font: Font, r: float) -> void:
	if not _ego_mode or sim == null:
		return
	var by_id: Dictionary = graph.get("by_id", {})
	var g := sim.genealogy
	# 聚焦亲属：亮环 + 称谓标签
	if _ego_focus_id >= 0 and by_id.has(_ego_focus_id):
		var fn: Dictionary = by_id[_ego_focus_id]
		var fp := world_to_screen(Vector2(float(fn["x"]), float(fn["y"])))
		var fshape := str(fn.get("shape", "circle"))
		_draw_shape_ring(fp, r + 6.5, fshape, Color(0.55, 0.92, 1.0, 0.98), 3.0, false)
		var term_text := ""
		var interps: Array = _ego_network.get("by_agent", {}).get(_ego_focus_id, [])
		for it_v in interps:
			var t := str((it_v as Dictionary).get("term", ""))
			if t != "":
				term_text = t
				break
		if term_text != "":
			_draw_ego_tag(font, fp + Vector2(0.0, -r - 12.0), term_text, Color(0.55, 0.92, 1.0))
	# 父母节点：生物父母金色、社会父母青色；标注父/母/养父母/继父母
	var bio_roles: Dictionary = {}
	for pid in g.biological_parents(_ego_id):
		bio_roles[int(pid)] = "父" if _is_male_id(int(pid)) else ("母" if _is_female_id(int(pid)) else "父母")
	for pid2_v in bio_roles.keys():
		var pid2 := int(pid2_v)
		if not by_id.has(pid2):
			continue
		var pn: Dictionary = by_id[pid2]
		var pp := world_to_screen(Vector2(float(pn["x"]), float(pn["y"])))
		_draw_shape_ring(pp, r + 6.0, str(pn.get("shape", "circle")), Color(1.0, 0.82, 0.30, 0.98), 3.2, false)
		_draw_ego_tag(font, pp + Vector2(0.0, -r - 12.0), str(bio_roles[pid2]), Color(1.0, 0.82, 0.30))
	for e_v in g.edges:
		var e: Dictionary = e_v
		if str(e["type"]) != Genealogy.TYPE_PARENT_SOCIAL or int(e["b"]) != _ego_id:
			continue
		var spid := int(e["a"])
		if not by_id.has(spid) or bio_roles.has(spid):
			continue
		var sub := str(e.get("subtype", ""))
		var tag := "养父/养母" if sub == "adoption" else ("继父/继母" if sub == "step" else "社会父母")
		var spn: Dictionary = by_id[spid]
		var spp := world_to_screen(Vector2(float(spn["x"]), float(spn["y"])))
		_draw_shape_ring(spp, r + 5.5, str(spn.get("shape", "circle")), Color(0.48, 0.86, 1.0, 0.96), 2.6, false)
		_draw_ego_tag(font, spp + Vector2(0.0, r + 26.0), tag, Color(0.48, 0.86, 1.0))
	# Ego 节点：稳定中心标识（双层金环 + Ego 标签）
	if by_id.has(_ego_id):
		var en: Dictionary = by_id[_ego_id]
		var ep := world_to_screen(Vector2(float(en["x"]), float(en["y"])))
		var eshape := str(en.get("shape", "circle"))
		_draw_shape_ring(ep, r + 8.5, eshape, Color(1.0, 0.82, 0.25, 1.0), 4.0, false)
		_draw_shape_ring(ep, r + 13.0, eshape, Color(1.0, 0.82, 0.25, 0.5), 2.0, false)
		_draw_ego_tag(font, ep + Vector2(0.0, -r - 16.0), "Ego", Color(1.0, 0.86, 0.38))


func _draw_ego_tag(font: Font, pos: Vector2, text: String, color: Color) -> void:
	var fs := 15
	var ts := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs)
	var rect := Rect2(pos.x - ts.x * 0.5 - 5.0, pos.y - fs - 1.0, ts.x + 10.0, fs + 5.0)
	draw_rect(rect, Color(0.06, 0.05, 0.04, 0.9), true)
	draw_rect(rect, Color(color.r, color.g, color.b, 0.65), false, 1.0)
	draw_string(font, Vector2(pos.x - ts.x * 0.5, pos.y), text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, color)


func _is_male_id(aid: int) -> bool:
	var a := sim.find_agent(aid) if sim != null else null
	return a != null and a.sex == "male"


func _is_female_id(aid: int) -> bool:
	var a := sim.find_agent(aid) if sim != null else null
	return a != null and a.sex == "female"


func _draw_graph_nodes(font: Font, r: float, agen: int) -> void:
	var nodes: Array = graph.get("nodes", [])
	var occupied: Array = []
	var forced_labels: Array = []
	var normal_labels: Array = []
	for node_v in nodes:
		var node: Dictionary = node_v
		var p := world_to_screen(Vector2(float(node["x"]), float(node["y"])))
		var shape := str(node.get("shape", "circle"))
		occupied.append(Rect2(p - Vector2(r * 1.22, r * 1.25), Vector2(r * 2.44, r * 2.5)))
		var color: Color = node["color"]
		var dead := bool(node["dead"])
		var nalpha := 1.0
		if dead:
			nalpha *= 0.45
		if agen >= 0 and int(node.get("gen", -1)) != agen:
			nalpha *= 0.26
		var nid := int(node["id"])
		var related := selected_id < 0 or _highlight_ids.has(nid)
		if not related:
			nalpha *= 0.55 if _ego_mode else 0.3
		_draw_shape(p, r + 1.4, shape, Color(0.07, 0.06, 0.05, 0.96), Color(0, 0, 0, 0), 0.0)
		var fill_col := _with_alpha(color, nalpha)
		var outline_col := _with_alpha(Color(0.1, 0.09, 0.08), maxf(nalpha, 0.35))
		_draw_shape(p, r, shape, fill_col, outline_col, maxf(1.5, 2.0 * zoom))
		var org_ring: Color = node.get("org_color", Color(0.55, 0.55, 0.55))
		var ring_w := maxf(2.0, 2.4 * zoom)
		if not bool(node.get("clan_active", false)):
			ring_w = maxf(1.5, 1.8 * zoom)
		_draw_shape_ring(p, r, shape, _with_alpha(org_ring, nalpha), ring_w, not bool(node.get("clan_active", false)))
		if zoom >= 0.45 and int(node.get("clan_id", -1)) >= 0:
			var mark_col := Color(1.0, 0.97, 0.85, 0.95 * maxf(nalpha, 0.3)) if not dead else Color(0.85, 0.82, 0.75, 0.5)
			var mark_center := p
			var mark_size := r * 0.82
			if shape == "triangle":
				mark_center = p + Vector2(0.0, r * 0.18)
				mark_size = r * 0.48
			Totem.draw_mark(self, mark_center, mark_size, int(node.get("totem_id", -1)), str(node.get("totem_name", "")), int(node["clan_id"]), mark_col)
		if dead:
			var cx := p
			var d := r * 0.58
			if shape == "triangle":
				cx = p + Vector2(0.0, r * 0.18)
				d = r * 0.4
			var x_col := _with_alpha(Color(0.12, 0.1, 0.09), maxf(nalpha, 0.35))
			draw_line(cx - Vector2(d, d), cx + Vector2(d, d), x_col, maxf(1.5, 2.0 * zoom), true)
			draw_line(cx - Vector2(d, -d), cx + Vector2(d, -d), x_col, maxf(1.5, 2.0 * zoom), true)
		if selected_id >= 0 and related and nid != selected_id and not _ego_mode:
			_draw_shape_ring(p, r + 3.2, shape, _with_alpha(Color(0.55, 0.85, 1.0, 0.9), nalpha), 2.0, false)
		if nid == hovered_agent_id:
			_draw_shape_ring(p, r + 4.0, shape, Color(1.0, 0.96, 0.85, 0.9), 2.0, false)
		if bool(node["selected"]):
			_draw_shape_ring(p, r + 5.0, shape, Color(1.0, 0.82, 0.25), 3.0, false)
		if zoom >= 0.22:
			var label := str(node.get("name", "#%d" % nid))
			var fs := int(clampf(13.0 * zoom, 10.0, 20.0))
			var text_size := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs)
			var text_col := Color(0.66, 0.64, 0.6, 0.86) if dead else Color(0.96, 0.93, 0.85)
			if agen >= 0 and int(node.get("gen", -1)) != agen:
				text_col.a *= 0.45
			if not related:
				text_col.a *= 0.6 if _ego_mode else 0.35
			var baseline := p.y + r + fs + 8.0
			var rect_below := Rect2(p.x - text_size.x * 0.5 - 3.0, baseline - fs - 1.0, text_size.x + 6.0, fs + 4.0)
			var rect_above := Rect2(p.x - text_size.x * 0.5 - 3.0, p.y - r - fs - 9.0, text_size.x + 6.0, fs + 4.0)
			var job := {
				"text": label, "fs": fs, "color": text_col,
				"pos": Vector2(p.x - text_size.x * 0.5, baseline),
				"rect": rect_below, "pos_alt": Vector2(p.x - text_size.x * 0.5, p.y - r - 8.0), "rect_alt": rect_above,
				"bg": Color(0.06, 0.05, 0.04, 0.78 * text_col.a),
			}
			if bool(node["selected"]) or nid == hovered_agent_id:
				forced_labels.append(job)
			else:
				normal_labels.append(job)
	for job_v in forced_labels:
		var job: Dictionary = job_v
		draw_rect(job["rect"], job["bg"], true)
		draw_string(font, job["pos"], str(job["text"]), HORIZONTAL_ALIGNMENT_LEFT, -1, int(job["fs"]), job["color"])
		occupied.append(job["rect"])
	for job_v in normal_labels:
		var job2: Dictionary = job_v
		if not _rect_overlaps_any(job2["rect"], occupied):
			draw_rect(job2["rect"], job2["bg"], true)
			draw_string(font, job2["pos"], str(job2["text"]), HORIZONTAL_ALIGNMENT_LEFT, -1, int(job2["fs"]), job2["color"])
			occupied.append(job2["rect"])
		elif not _rect_overlaps_any(job2["rect_alt"], occupied):
			draw_rect(job2["rect_alt"], job2["bg"], true)
			draw_string(font, job2["pos_alt"], str(job2["text"]), HORIZONTAL_ALIGNMENT_LEFT, -1, int(job2["fs"]), job2["color"])
			occupied.append(job2["rect_alt"])
## 简洁斜线谱系：亲子、婚姻都用直接斜线连接，谁是谁的父母一目了然；
## 悬停节点时高亮其父母连线（金色加粗），其子女连线用青色辅助提示。
func _draw_simple() -> void:
	var font := get_theme_default_font()
	if font == null:
		font = ThemeDB.fallback_font
	var r := clampf(NODE_R * zoom, 6.0, 26.0)
	var agen := active_gen()
	_draw_canvas_grid()
	_draw_generation_guides(font, r, agen)
	_draw_marriage_group_boxes(font, agen)
	_draw_simple_edges(agen, r, false)
	_draw_simple_edges(agen, r, true)
	_draw_ego_edge_highlights(r)
	_draw_graph_nodes(font, r, agen)
	_draw_ego_overlay(font, r)
	if (graph.get("nodes", []) as Array).is_empty():
		draw_string(font, Vector2(30, size.y * 0.5), "当前筛选条件下没有可显示的居民", HORIZONTAL_ALIGNMENT_LEFT, -1, 22, Color(0.85, 0.82, 0.74))
	_draw_info_backdrop()


func _draw_simple_edges(agen: int, r: float, highlight_pass: bool) -> void:
	var by_id: Dictionary = graph.get("by_id", {})
	var focus_id := hovered_agent_id
	for edge_v in graph.get("edges", []):
		var e: Dictionary = edge_v
		var etype := str(e["type"])
		if not _simple_edge_visible(e):
			continue
		var ea := int(e["a"])
		var eb := int(e["b"])
		var is_parent_of_focus := etype == "parent" and focus_id >= 0 and eb == focus_id
		var is_child_of_focus := etype == "parent" and focus_id >= 0 and ea == focus_id
		var highlighted := is_parent_of_focus or is_child_of_focus
		if highlight_pass != highlighted:
			continue
		var na: Dictionary = by_id.get(ea, {})
		var nb: Dictionary = by_id.get(eb, {})
		if na.is_empty() or nb.is_empty():
			continue
		var pa := world_to_screen(Vector2(float(na["x"]), float(na["y"])))
		var pb := world_to_screen(Vector2(float(nb["x"]), float(nb["y"])))
		var raw_dir := pb - pa
		var raw_dist := raw_dir.length()
		if raw_dist <= 0.01:
			continue
		var dn := raw_dir / raw_dist
		var ea_len := _shape_extent(pa, r, str(na.get("shape", "circle")), dn) + 3.0
		var eb_len := _shape_extent(pb, r, str(nb.get("shape", "circle")), -dn) + 3.0
		if raw_dist <= ea_len + eb_len + 1.0:
			continue
		var start := pa + dn * ea_len
		var end := pb - dn * eb_len
		var alpha := 1.0
		if bool(na.get("dead", false)) or bool(nb.get("dead", false)):
			alpha *= 0.45
		if agen >= 0:
			var ga := int(na.get("gen", -1))
			var gb := int(nb.get("gen", -1))
			if ga != agen and gb != agen:
				alpha *= 0.24
		if selected_id >= 0 and not _highlight_ids.has(ea) and not _highlight_ids.has(eb):
			alpha *= 0.3
		if highlighted:
			alpha = maxf(alpha, 0.9)
		if etype == "parent":
			var style := str(e.get("style", "solid"))
			var col := Color(0.9, 0.86, 0.76, 0.92)
			if style == "adoption":
				col = Color(0.55, 0.75, 1.0, 0.95)
			elif style == "social":
				col = Color(0.72, 0.76, 0.86, 0.9)
			var w := maxf(1.5, 1.9 * zoom)
			if is_parent_of_focus:
				col = Color(1.0, 0.86, 0.42, 1.0)
				w = maxf(3.0, 3.4 * zoom)
			elif is_child_of_focus:
				col = Color(0.58, 0.9, 0.95, 0.98)
				w = maxf(2.4, 2.8 * zoom)
			var c := _with_alpha(col, alpha)
			if style == "solid":
				draw_line(start, end, c, w, true)
			elif style == "adoption":
				_draw_dashed(start, end, c, w, 9.0, 4.0)
			else:
				_draw_dashed(start, end, c, w, 6.0, 5.0)
			if is_parent_of_focus:
				# 父母连线末端加小箭头，明确指向子女
				var side := Vector2(-dn.y, dn.x)
				var tip := end
				draw_colored_polygon(PackedVector2Array([tip, tip - dn * 9.0 + side * 4.5, tip - dn * 9.0 - side * 4.5]), c)
		elif etype == "partnership":
			var active := bool(e.get("active", false))
			if active:
				draw_line(start, end, _with_alpha(Color(0.95, 0.55, 0.62, 0.95), alpha), maxf(2.0, 2.6 * zoom), true)
			else:
				_draw_dashed(start, end, _with_alpha(Color(0.62, 0.6, 0.6, 0.85), alpha), maxf(1.4, 1.8 * zoom), 5.0, 5.0)
		elif etype == "care":
			var c2 := Color(0.55, 0.85, 0.55, 0.9) if bool(e.get("active", false)) else Color(0.45, 0.6, 0.45, 0.6)
			_draw_dashed(start, end, _with_alpha(c2, alpha), maxf(1.2, 1.6 * zoom), 4.0, 4.0)


func _legacy_draw_unused() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.07, 0.06, 0.05, 0.9))
	if page != "genealogy":
		return
	var font := get_theme_default_font()
	if font == null:
		font = ThemeDB.fallback_font
	var nodes: Array = graph.get("nodes", [])
	var by_id: Dictionary = graph.get("by_id", {})
	var r := clampf(NODE_R * zoom, 6.0, 26.0)
	var agen := active_gen()
	# 当前代高亮带
	if agen >= 0:
		var row_y := world_to_screen(Vector2(0.0, float(agen) * ROW_GAP)).y
		var band_h := maxf(ROW_GAP * zoom * 0.5, r + 24.0)
		draw_rect(Rect2(0.0, row_y - band_h, size.x, band_h * 2.0), Color(1.0, 0.82, 0.25, 0.07))
		var gen_label := "第 %d 代%s" % [agen, "（已锁定）" if locked_gen == agen else ""]
		draw_string(font, Vector2(18.0, row_y - band_h + 24.0), gen_label, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Color(1.0, 0.86, 0.5, 0.9))
	# 关系线：裁剪到节点形状外部，避免连线穿过节点贴图
	for edge_v in graph.get("edges", []):
		var e: Dictionary = edge_v
		var na: Dictionary = by_id.get(int(e["a"]), {})
		var nb: Dictionary = by_id.get(int(e["b"]), {})
		if na.is_empty() or nb.is_empty():
			continue
		var pa := world_to_screen(Vector2(float(na["x"]), float(na["y"])))
		var pb := world_to_screen(Vector2(float(nb["x"]), float(nb["y"])))
		var raw_dir := pb - pa
		var raw_dist := raw_dir.length()
		if raw_dist <= 0.01:
			continue
		var dn := raw_dir / raw_dist
		var shape_a := str(na.get("shape", "circle"))
		var shape_b := str(nb.get("shape", "circle"))
		var ea := _shape_extent(pa, r, shape_a, dn) + 4.0
		var eb := _shape_extent(pb, r, shape_b, -dn) + 4.0
		if raw_dist <= ea + eb + 1.0:
			continue
		var start := pa + dn * ea
		var end := pb - dn * eb
		var alpha := 1.0
		if bool(na.get("dead", false)) or bool(nb.get("dead", false)):
			alpha *= 0.42
		if agen >= 0:
			var ga := int(na.get("gen", -1))
			var gb := int(nb.get("gen", -1))
			if ga != agen and gb != agen:
				alpha *= 0.2
		if str(e["type"]) == "parent":
			var style := str(e.get("style", "solid"))
			if style == "solid":
				draw_line(start, end, _with_alpha(Color(0.88, 0.83, 0.72, 0.9), alpha), maxf(1.5, 2.0 * zoom), true)
			elif style == "adoption":
				_draw_dashed(start, end, _with_alpha(Color(0.55, 0.75, 1.0, 0.95), alpha), maxf(1.5, 2.2 * zoom), 9.0, 4.0)
			else:
				_draw_dashed(start, end, _with_alpha(Color(0.72, 0.76, 0.86, 0.9), alpha), maxf(1.5, 2.0 * zoom), 6.0, 5.0)
		elif str(e["type"]) == "partnership":
			if bool(e.get("active", false)):
				draw_line(start, end, _with_alpha(Color(0.95, 0.55, 0.62, 0.95), alpha), maxf(2.0, 3.0 * zoom), true)
			else:
				_draw_dashed(start, end, _with_alpha(Color(0.6, 0.58, 0.58, 0.85), alpha), maxf(1.5, 2.0 * zoom), 5.0, 5.0)
		elif str(e["type"]) == "care":
			if bool(e.get("active", false)):
				_draw_dashed(start, end, _with_alpha(Color(0.55, 0.85, 0.55, 0.9), alpha), maxf(1.2, 1.6 * zoom), 4.0, 4.0)
	# 节点与标签（标签避让：不压到其他节点与已有标签）
	var occupied: Array = []
	var forced_labels: Array = []
	var normal_labels: Array = []
	for node_v in nodes:
		var node: Dictionary = node_v
		var p := world_to_screen(Vector2(float(node["x"]), float(node["y"])))
		var shape := str(node.get("shape", "circle"))
		occupied.append(Rect2(p - Vector2(r * 1.22, r * 1.25), Vector2(r * 2.44, r * 2.5)))
		var color: Color = node["color"]
		var dead := bool(node["dead"])
		var nalpha := 1.0
		if dead:
			nalpha *= 0.45
		if agen >= 0 and int(node.get("gen", -1)) != agen:
			nalpha *= 0.26
		# 不透明底衬：遮住下方连线，避免半透明死亡节点透出连线造成穿模
		_draw_shape(p, r + 1.4, shape, Color(0.07, 0.06, 0.05, 0.96), Color(0, 0, 0, 0), 0.0)
		var fill_col := _with_alpha(color, nalpha)
		var outline_col := _with_alpha(Color(0.1, 0.09, 0.08), maxf(nalpha, 0.35))
		_draw_shape(p, r, shape, fill_col, outline_col, maxf(1.5, 2.0 * zoom))
		# 当前组织外环：颜色 = 当前部落（灰 = 无氏族或组织已解体）
		var org_ring: Color = node.get("org_color", Color(0.55, 0.55, 0.55))
		var ring_w := maxf(2.0, 2.4 * zoom)
		if not bool(node.get("clan_active", false)):
			ring_w = maxf(1.5, 1.8 * zoom)
		_draw_shape_ring(p, r, shape, _with_alpha(org_ring, nalpha), ring_w, not bool(node.get("clan_active", false)))
		# 氏族图腾图案（三角形内缩小，避免超出贴图边缘）
		if zoom >= 0.45 and int(node.get("clan_id", -1)) >= 0:
			var mark_col := Color(1.0, 0.97, 0.85, 0.95 * maxf(nalpha, 0.3)) if not dead else Color(0.85, 0.82, 0.75, 0.5)
			var mark_center := p
			var mark_size := r * 0.82
			if shape == "triangle":
				mark_center = p + Vector2(0.0, r * 0.18)
				mark_size = r * 0.48
			Totem.draw_mark(self, mark_center, mark_size, int(node.get("totem_id", -1)), str(node.get("totem_name", "")), int(node["clan_id"]), mark_col)
		if dead:
			# 非颜色方式标记死亡：叉形（限制在形状内部）
			var cx := p
			var d := r * 0.58
			if shape == "triangle":
				cx = p + Vector2(0.0, r * 0.18)
				d = r * 0.4
			var x_col := _with_alpha(Color(0.12, 0.1, 0.09), maxf(nalpha, 0.35))
			draw_line(cx - Vector2(d, d), cx + Vector2(d, d), x_col, maxf(1.5, 2.0 * zoom), true)
			draw_line(cx - Vector2(d, -d), cx + Vector2(d, -d), x_col, maxf(1.5, 2.0 * zoom), true)
		if int(node.get("id", -1)) == hovered_agent_id:
			_draw_shape_ring(p, r + 4.0, shape, Color(1.0, 0.96, 0.85, 0.9), 2.0, false)
		if bool(node["selected"]):
			_draw_shape_ring(p, r + 5.0, shape, Color(1.0, 0.82, 0.25), 3.0, false)
		if zoom >= 0.45:
			var label := str(node.get("name", "#%d" % int(node["id"])))
			var fs := int(clampf(12.0 * zoom, 9.0, 20.0))
			var text_size := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs)
			var text_col := Color(0.62, 0.6, 0.56, 0.78) if dead else Color(0.93, 0.9, 0.82)
			if agen >= 0 and int(node.get("gen", -1)) != agen:
				text_col.a *= 0.45
			var baseline := p.y + r * 1.05 + fs + 3.0
			var job := {
				"text": label, "fs": fs, "color": text_col,
				"pos": Vector2(p.x - text_size.x * 0.5, baseline),
				"rect": Rect2(p.x - text_size.x * 0.5, baseline - fs, text_size.x, fs + 2.0),
			}
			if bool(node["selected"]) or int(node.get("id", -1)) == hovered_agent_id:
				forced_labels.append(job)
			else:
				normal_labels.append(job)
	for job_v in forced_labels:
		var job: Dictionary = job_v
		draw_string(font, job["pos"], str(job["text"]), HORIZONTAL_ALIGNMENT_LEFT, -1, int(job["fs"]), job["color"])
		occupied.append(job["rect"])
	for job_v in normal_labels:
		var job2: Dictionary = job_v
		if _rect_overlaps_any(job2["rect"], occupied):
			continue
		draw_string(font, job2["pos"], str(job2["text"]), HORIZONTAL_ALIGNMENT_LEFT, -1, int(job2["fs"]), job2["color"])
		occupied.append(job2["rect"])
	if (graph.get("nodes", []) as Array).is_empty():
		draw_string(font, Vector2(30, size.y * 0.5), "当前筛选条件下没有可显示的居民", HORIZONTAL_ALIGNMENT_LEFT, -1, 22, Color(0.85, 0.82, 0.74))
	if size.y > 320.0:
		draw_rect(Rect2(16, size.y - 252.0, size.x - 32.0, 236.0), Color(0.13, 0.11, 0.09, 0.94))


func _draw_dashed(a: Vector2, b: Vector2, color: Color, width: float, dash: float, gap: float) -> void:
	var total := a.distance_to(b)
	if total <= 0.01:
		return
	var dir := (b - a) / total
	var pos := 0.0
	while pos < total:
		var seg_end := minf(pos + dash, total)
		draw_line(a + dir * pos, a + dir * seg_end, color, width)
		pos = seg_end + gap


# ============ 输入 ============

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			zoom_by(1.12, mb.position)
			accept_event()
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			zoom_by(1.0 / 1.12, mb.position)
			accept_event()
		elif mb.button_index == MOUSE_BUTTON_RIGHT:
			if mb.pressed:
				var rnode := _node_at_screen(mb.position)
				if not rnode.is_empty():
					enter_ego_mode(int(rnode["id"]))
					_hide_tooltip()
				accept_event()
		elif mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_dragging = true
				_drag_moved = false
				_press_pos = mb.position
				_last_mouse = mb.position
				_drag_last_msec = Time.get_ticks_msec()
				_drag_velocity = Vector2.ZERO
				_pan_velocity = Vector2.ZERO
				_camera_anim_active = false
				if tracking_selected:
					tracking_selected = false
					_update_toolbar()
				_hide_tooltip()
			else:
				_dragging = false
				if not _drag_moved:
					_handle_click(mb.position)
				else:
					if _drag_velocity.length() > 120.0:
						_pan_velocity = _drag_velocity.limit_length(2200.0)
					_drag_velocity = Vector2.ZERO
					update_hover(mb.position)
			accept_event()
	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if _dragging:
			var delta := mm.position - _last_mouse
			_last_mouse = mm.position
			if (mm.position - _press_pos).length() > 6.0:
				_drag_moved = true
			if _drag_moved:
				var step := -delta / maxf(zoom, 0.0001)
				pan += step
				var now := Time.get_ticks_msec()
				var dt := maxf(float(now - _drag_last_msec) / 1000.0, 0.001)
				_drag_last_msec = now
				_drag_velocity = _drag_velocity.lerp(step / dt, 0.35)
				queue_redraw()
			accept_event()
		else:
			update_hover(mm.position)
