extends Node2D
## 沙盒世界主场景：把 WorldSimulator 的状态渲染为可观察、可缩放的像素世界，
## 并提供 HUD（年份/人口/速度控制/菜单）、点选信息卡与存读档入口。

const MAIN_MENU_SCENE := "res://scenes/main_menu.tscn"
const STATE_NAMES := {
	"idle": "空闲",
	"moving": "移动中",
	"working": "停留观察",
	"gathering": "采集中",
	"building": "建造中",
	"caring": "照料幼童中",
	"farming": "耕作中",
	"socializing": "参与集体活动",
	"eating": "进食中",
	"resting": "休息",
	"urgent": "紧急响应",
	"dependent": "幼年（临时生存保障）",
	"dead": "已死亡",
}
const GOAL_NAMES := {
	"gather_food": "采集食物",
	"gather_wood": "采集木材",
	"seek_food": "紧急寻找食物",
	"build_house": "建造房屋",
	"build_granary": "建造粮仓",
	"deposit_food": "运送粮食入仓",
	"withdraw_food": "前往粮仓取粮",
	"farm_plant": "播种农田",
	"farm_harvest": "收获作物",
	"build_facility": "建造公共设施",
	"attend_gathering": "前往集会/仪式",
	"care_return": "返回照料幼童",
	"home": "返回住所",
	"rest": "休息恢复",
	"idle": "原地停留",
	"eat": "进食",
	"explore": "探索",
}

@onready var _renderer: WorldRenderer = %WorldRenderer
@onready var _camera: WorldCamera = %WorldCamera
@onready var _hud_root: Control = %HudRoot
@onready var _env_label: Label = %EnvLabel
@onready var _year_label: Label = %YearLabel
@onready var _pop_label: Label = %PopLabel
@onready var _tick_label: Label = %TickLabel
@onready var _metric_bar: Control = %MetricBar
@onready var _menu_button: Button = %MenuButton
@onready var _pause_button: Button = %PauseButton
@onready var _step_button: Button = %StepButton
@onready var _speed_bar: HBoxContainer = %SpeedBar
@onready var _info_card: PanelContainer = %InfoCard
@onready var _info_title: Label = %InfoTitle
@onready var _info_body: Label = %InfoBody
@onready var _info_close: Button = %InfoClose
@onready var _pause_menu: Control = %PauseMenu
@onready var _slot_dialog: SlotDialog = %SlotDialog

var _paused := false
var _speed_mult := 1.0
var _accumulator := 0.0
var _base_tps := 4.0
var _max_steps := 16
var _selected_agent_id := -1
## 上帝之手快速连线：右键选中第一位对象，左键点击第二位即结为伴侣；右键双击同一人则让其与所有异性成婚
var _god_link_source_id := -1
var _god_link_hint: Label = null
var _god_link_hint_until_msec: int = 0
var _last_right_click_agent_id := -1
var _last_right_click_msec := 0
const RIGHT_DOUBLE_CLICK_MSEC := 420
var _speed_options: Array[float] = []
var _speed_slider: HSlider = null
var _speed_value_label: Label = null
var _tile_size := 16
var _genealogy_view: GenealogyView = null
var _society_panel: SocietyPanel = null
var _god_hand_panel: GodHandPanel = null
## 氏族活动区域图层（只读空间可视化，不影响模拟）
const TERRITORY_REFRESH_TICKS := 12
var _territory_button: Button = null
var _god_hand_button: Button = null
var _territory_enabled := false
var _territory_system: ClanTerritorySystem = null
var _territory_data: Dictionary = {}
var _territory_focus_clan_id := -1
var _territory_last_tick := -1
var _territory_last_sig := -1
var _territory_legend: PanelContainer = null
var _territory_legend_list: VBoxContainer = null
var _territory_tooltip: PanelContainer = null
var _territory_tooltip_label: Label = null
var _event_feed: WorldEventFeed = null
var _achievement_notification: AchievementNotification = null
var _overlay_buttons: HBoxContainer = null
var _evolution_button: Button = null
var _settlement_screen: SettlementScreen = null
var _settlement_open := false
var _tutorial_overlay: TutorialOverlay = null
var _tutorial_active := false


func _ready() -> void:
	_build_map_backdrop()
	UiTheme.apply(_hud_root)
	var sim_sec: Dictionary = DataManager.get_sim_section("simulation")
	_base_tps = float(sim_sec.get("base_ticks_per_second", 4.0))
	_max_steps = int(sim_sec.get("max_steps_per_frame", 16))
	_tile_size = int(DataManager.get_world_config().get("map", {}).get("tile_size", 16))
	_build_speed_slider(sim_sec.get("speed_options", [1, 2, 4, 8]))
	_apply_compact_control_button(_pause_button)
	_apply_compact_control_button(_step_button)
	_apply_compact_control_button(_menu_button)

	_pause_menu.z_index = 100
	_slot_dialog.z_index = 110
	_menu_button.pressed.connect(_on_menu_pressed)
	_pause_button.pressed.connect(_toggle_pause)
	_step_button.pressed.connect(_on_step_pressed)
	_info_close.pressed.connect(_on_info_close)
	_pause_menu.resume_requested.connect(func() -> void: _set_paused(false))
	_pause_menu.save_requested.connect(func() -> void: _slot_dialog.call_deferred("open", SlotDialog.MODE_SAVE))
	_pause_menu.load_requested.connect(func() -> void: _slot_dialog.call_deferred("open", SlotDialog.MODE_LOAD))
	_pause_menu.settlement_requested.connect(func() -> void: _open_settlement("manual"))
	_pause_menu.main_menu_requested.connect(_on_main_menu_requested)
	_slot_dialog.slot_chosen.connect(_on_slot_chosen)
	_camera.tapped.connect(_on_world_tapped)
	_camera.right_clicked.connect(_on_world_right_clicked)
	_build_overlay_views()
	_bind_simulator()
	call_deferred("_maybe_start_tutorial")


## 地图外画布：位于世界层之下的纯中性灰背景，摄像机移出地图边界时显示，不生成任何地图对象。
func _build_map_backdrop() -> void:
	var layer := CanvasLayer.new()
	layer.name = "BackdropLayer"
	layer.layer = -10
	add_child(layer)
	var backdrop := ColorRect.new()
	backdrop.name = "GrayBackdrop"
	backdrop.color = Color(0.42, 0.42, 0.42, 1.0)
	backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	layer.add_child(backdrop)


## ============ 氏族活动区域图层（只读可视化） ============

func _build_territory_ui() -> void:
	# 图例与高亮选择面板（右侧，位于见闻栏下方）
	_territory_legend = PanelContainer.new()
	_territory_legend.name = "TerritoryLegend"
	_territory_legend.anchor_left = 1.0
	_territory_legend.anchor_right = 1.0
	_territory_legend.offset_left = -276.0
	_territory_legend.offset_right = -12.0
	_territory_legend.offset_top = 316.0
	_territory_legend.offset_bottom = 578.0
	_territory_legend.mouse_filter = Control.MOUSE_FILTER_STOP
	_territory_legend.z_index = 40
	var legend_style := StyleBoxFlat.new()
	legend_style.bg_color = Color(0.09, 0.075, 0.06, 0.92)
	legend_style.border_color = Color(0.85, 0.68, 0.36, 0.6)
	legend_style.set_border_width_all(1)
	legend_style.set_corner_radius_all(8)
	legend_style.content_margin_left = 10
	legend_style.content_margin_right = 10
	legend_style.content_margin_top = 8
	legend_style.content_margin_bottom = 8
	_territory_legend.add_theme_stylebox_override("panel", legend_style)
	var legend_box := VBoxContainer.new()
	legend_box.add_theme_constant_override("separation", 4)
	_territory_legend.add_child(legend_box)
	var legend_title := Label.new()
	legend_title.text = "氏族活动区域"
	legend_title.add_theme_font_size_override("font_size", 15)
	legend_title.add_theme_color_override("font_color", Color(0.96, 0.86, 0.64))
	legend_box.add_child(legend_title)
	var legend_hint := Label.new()
	legend_hint.text = "点击氏族单独高亮 · 再点取消"
	legend_hint.add_theme_font_size_override("font_size", 11)
	legend_hint.add_theme_color_override("font_color", Color(0.72, 0.68, 0.6))
	legend_box.add_child(legend_hint)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	legend_box.add_child(scroll)
	_territory_legend_list = VBoxContainer.new()
	_territory_legend_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_territory_legend_list.add_theme_constant_override("separation", 3)
	scroll.add_child(_territory_legend_list)
	_territory_legend.visible = false
	_hud_root.add_child(_territory_legend)
	# 悬停提示：氏族名称与成员数量
	_territory_tooltip = PanelContainer.new()
	_territory_tooltip.name = "TerritoryTooltip"
	_territory_tooltip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_territory_tooltip.z_index = 80
	_territory_tooltip.visible = false
	var tip_style := StyleBoxFlat.new()
	tip_style.bg_color = Color(0.08, 0.07, 0.06, 0.94)
	tip_style.border_color = Color(0.9, 0.8, 0.55, 0.7)
	tip_style.set_border_width_all(1)
	tip_style.set_corner_radius_all(6)
	tip_style.content_margin_left = 9
	tip_style.content_margin_right = 9
	tip_style.content_margin_top = 5
	tip_style.content_margin_bottom = 5
	_territory_tooltip.add_theme_stylebox_override("panel", tip_style)
	_territory_tooltip_label = Label.new()
	_territory_tooltip_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_territory_tooltip_label.add_theme_font_size_override("font_size", 14)
	_territory_tooltip_label.add_theme_color_override("font_color", Color(1.0, 0.94, 0.82))
	_territory_tooltip.add_child(_territory_tooltip_label)
	_hud_root.add_child(_territory_tooltip)


func _on_territory_pressed() -> void:
	_set_territory_enabled(not _territory_enabled)


func _set_territory_enabled(enabled: bool) -> void:
	_territory_enabled = enabled
	if _territory_button != null:
		_territory_button.text = "● 氏族区域" if enabled else "氏族区域"
	_renderer.set_territory_visible(enabled)
	if not enabled:
		_territory_focus_clan_id = -1
		_territory_data = {}
		_territory_last_tick = -1
		_territory_last_sig = -1
		_renderer.set_territory({}, -1)
		_hide_territory_tooltip()
		if _territory_legend_list != null:
			for child in _territory_legend_list.get_children():
				_territory_legend_list.remove_child(child)
				child.queue_free()
	else:
		_maybe_refresh_territory(true)
	_on_overlay_closed()


func _territory_signature(sim: WorldSimulator) -> int:
	var sig := 7
	var society := sim.society_system()
	if society != null:
		sig = (sig * 31 + society.clans.size()) & 0x7fffffff
		var members := 0
		for cid_v in society.clans.keys():
			var c: Clan = society.clans[cid_v]
			if c == null or not c.is_active():
				continue
			members += c.member_ids.size()
			sig = (sig * 31 + int(cid_v)) & 0x7fffffff
		sig = (sig * 31 + members) & 0x7fffffff
	var org := sim.organization_system()
	if org != null:
		sig = (sig * 31 + org.revision) & 0x7fffffff
	sig = (sig * 31 + sim.alive_count()) & 0x7fffffff
	sig = (sig * 31 + sim.intervention_revision) & 0x7fffffff
	return sig


## 低频（每 12 tick）或事件触发（人口/氏族成员/组织版本/玩家干预变化）刷新区域计算，不逐帧计算。
func _maybe_refresh_territory(force: bool = false) -> void:
	if not _territory_enabled or not GameManager.has_active_game() or GameManager.simulator == null:
		return
	var sim: WorldSimulator = GameManager.simulator
	if _territory_system == null:
		_territory_system = ClanTerritorySystem.new()
	var sig := _territory_signature(sim)
	var due := force or _territory_last_tick < 0 or sim.tick - _territory_last_tick >= TERRITORY_REFRESH_TICKS or sig != _territory_last_sig
	if not due:
		return
	_territory_last_tick = sim.tick
	_territory_last_sig = sig
	_territory_data = _territory_system.compute(sim)
	var clans: Dictionary = _territory_data.get("clans", {})
	if _territory_focus_clan_id >= 0 and not clans.has(_territory_focus_clan_id):
		_territory_focus_clan_id = -1
	_renderer.set_territory(_territory_data, _territory_focus_clan_id)
	_rebuild_territory_legend()


func _rebuild_territory_legend() -> void:
	if _territory_legend_list == null:
		return
	for child in _territory_legend_list.get_children():
		_territory_legend_list.remove_child(child)
		child.queue_free()
	var clans: Dictionary = _territory_data.get("clans", {})
	var ids: Array = clans.keys()
	ids.sort()
	var all_text := "● 全部氏族" if _territory_focus_clan_id < 0 else "全部氏族"
	_territory_legend_list.add_child(_make_territory_legend_button(all_text, Color(0.92, 0.88, 0.78), -1))
	if ids.is_empty():
		var empty_label := Label.new()
		empty_label.text = "暂无活跃氏族"
		empty_label.add_theme_font_size_override("font_size", 13)
		empty_label.add_theme_color_override("font_color", Color(0.72, 0.68, 0.6))
		_territory_legend_list.add_child(empty_label)
		return
	for cid_v in ids:
		var cid := int(cid_v)
		var cdata: Dictionary = clans[cid_v]
		var color: Color = cdata.get("color", Color(0.8, 0.8, 0.8))
		var prefix := "● " if cid == _territory_focus_clan_id else "■ "
		var text := "%s%s · %d 人" % [prefix, str(cdata.get("clan_name", "氏族")), int(cdata.get("member_count", 0))]
		_territory_legend_list.add_child(_make_territory_legend_button(text, color, cid))


func _make_territory_legend_button(text: String, color: Color, clan_id: int) -> Button:
	var b := Button.new()
	b.text = text
	b.theme_type_variation = &"HeaderButton"
	b.focus_mode = Control.FOCUS_NONE
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_apply_compact_control_button(b, 0.0)
	b.custom_minimum_size = Vector2(0, 30)
	b.clip_text = true
	b.add_theme_font_size_override("font_size", 14)
	b.add_theme_color_override("font_color", color.lightened(0.2))
	b.add_theme_color_override("font_hover_color", color.lightened(0.38))
	b.add_theme_color_override("font_pressed_color", color.lightened(0.48))
	b.pressed.connect(_on_territory_legend_pressed.bind(clan_id))
	return b


func _on_territory_legend_pressed(clan_id: int) -> void:
	if clan_id >= 0 and _territory_focus_clan_id == clan_id:
		_territory_focus_clan_id = -1
	else:
		_territory_focus_clan_id = clan_id
	_renderer.set_territory_focus(_territory_focus_clan_id)
	_rebuild_territory_legend()


func _pick_territory_clan(owners: Array) -> int:
	if owners.is_empty():
		return -1
	if _territory_focus_clan_id >= 0 and owners.has(_territory_focus_clan_id):
		return _territory_focus_clan_id
	return int(owners[owners.size() - 1])


func _territory_clan_at(sim: WorldSimulator, world_pos: Vector2) -> int:
	if not _territory_enabled or _territory_data.is_empty():
		return -1
	var ts := float(_tile_size)
	var cell := Vector2i(int(floor(world_pos.x / ts)), int(floor(world_pos.y / ts)))
	if cell.x < 0 or cell.y < 0 or cell.x >= sim.map.width or cell.y >= sim.map.height:
		return -1
	var owners: Array = (_territory_data.get("cell_owners", {}) as Dictionary).get(sim.map.idx(cell.x, cell.y), [])
	return _pick_territory_clan(owners)


func _try_open_territory_at(sim: WorldSimulator, world_pos: Vector2) -> bool:
	var cid := _territory_clan_at(sim, world_pos)
	if cid < 0:
		return false
	_selected_agent_id = -1
	_renderer.set_selected(-1)
	_renderer.set_highlight_cell(Vector2i(-1, -1))
	_hide_territory_tooltip()
	_open_society_for_clan(cid)
	return true


func _open_society_for_clan(clan_id: int) -> void:
	if not GameManager.has_active_game() or GameManager.simulator == null:
		return
	_cancel_god_link()
	if _genealogy_view != null and _genealogy_view.visible:
		_genealogy_view.close()
	if _god_hand_panel != null and _god_hand_panel.visible:
		_god_hand_panel.close()
	_society_panel.open(GameManager.simulator, clan_id)
	_sync_overlay_hud()


func _input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		_update_territory_hover((event as InputEventMouseMotion).position)


func _update_territory_hover(screen_pos: Vector2) -> void:
	if not _territory_enabled or _territory_data.is_empty() or _camera == null or GameManager.simulator == null:
		_hide_territory_tooltip()
		return
	if _settlement_open or _tutorial_active:
		_hide_territory_tooltip()
		return
	if (_genealogy_view != null and _genealogy_view.visible) or (_society_panel != null and _society_panel.visible) or (_god_hand_panel != null and _god_hand_panel.visible):
		_hide_territory_tooltip()
		return
	if _is_point_over_hud(screen_pos):
		_hide_territory_tooltip()
		return
	var sim: WorldSimulator = GameManager.simulator
	var cid := _territory_clan_at(sim, _camera.screen_to_world(screen_pos))
	if cid < 0:
		_hide_territory_tooltip()
		return
	var cdata: Dictionary = (_territory_data.get("clans", {}) as Dictionary).get(cid, {})
	if cdata.is_empty():
		_hide_territory_tooltip()
		return
	_territory_tooltip_label.text = "%s · %d 人" % [str(cdata.get("clan_name", "氏族")), int(cdata.get("member_count", 0))]
	_territory_tooltip.visible = true
	_territory_tooltip.reset_size()
	var vp_size := get_viewport_rect().size
	var pos := screen_pos + Vector2(16, 18)
	pos.x = clampf(pos.x, 8.0, maxf(8.0, vp_size.x - _territory_tooltip.size.x - 8.0))
	pos.y = clampf(pos.y, 8.0, maxf(8.0, vp_size.y - _territory_tooltip.size.y - 8.0))
	_territory_tooltip.position = pos


func _is_point_over_hud(screen_pos: Vector2) -> bool:
	if _hud_root == null:
		return false
	for child in _hud_root.get_children():
		if child is Control:
			var c: Control = child
			if c.visible and c.mouse_filter != Control.MOUSE_FILTER_IGNORE and c.get_global_rect().has_point(screen_pos):
				return true
	return false


func _hide_territory_tooltip() -> void:
	if _territory_tooltip != null:
		_territory_tooltip.visible = false


func _build_overlay_views() -> void:
	# 观察入口并入顶部工具栏第二行右侧，与时间控制保持统一高度与对齐
	var row2: HBoxContainer = _hud_root.get_node_or_null("TopBar/Margin/VBox/Row2")
	var divider := ColorRect.new()
	divider.name = "ToolbarDivider"
	divider.custom_minimum_size = Vector2(1, 22)
	divider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	divider.color = Color(0.96, 0.82, 0.52, 0.28)
	divider.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if row2 != null:
		row2.add_child(divider)
	_overlay_buttons = HBoxContainer.new()
	_overlay_buttons.name = "OverlayButtons"
	_overlay_buttons.add_theme_constant_override("separation", 8)
	if row2 != null:
		row2.add_child(_overlay_buttons)
	else:
		_overlay_buttons.position = Vector2(16, 126)
		_hud_root.add_child(_overlay_buttons)
	var specs := [
		["GenealogyButton", "谱系", _on_genealogy_pressed, 66.0, "查看亲属与婚姻网络"],
		["SocietyButton", "社会", _on_society_pressed, 66.0, "查看氏族、世系与亲属制度"],
		["TerritoryButton", "氏族区域", _on_territory_pressed, 88.0, "显示 / 隐藏氏族活动区域"],
		["GodHandButton", "上帝之手", _on_god_hand_pressed, 96.0, "创造人物、制定规则、介入关系与社会"],
		["EvolutionButton", "演化 · 正常", _on_evolution_pressed, 118.0, "切换正常 / 快速演化节奏"],
	]
	for spec in specs:
		var b := Button.new()
		b.name = str(spec[0])
		b.text = str(spec[1])
		b.tooltip_text = str(spec[4])
		b.theme_type_variation = &"HeaderButton"
		b.focus_mode = Control.FOCUS_NONE
		b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		_apply_compact_control_button(b, float(spec[3]))
		b.pressed.connect(spec[2])
		_overlay_buttons.add_child(b)
		if str(spec[0]) == "EvolutionButton":
			_evolution_button = b
		elif str(spec[0]) == "TerritoryButton":
			_territory_button = b
		elif str(spec[0]) == "GodHandButton":
			_god_hand_button = b
	_god_link_hint = Label.new()
	_god_link_hint.name = "GodLinkHint"
	_god_link_hint.position = Vector2(280, 678)
	_god_link_hint.size = Vector2(720, 30)
	_god_link_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_god_link_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_god_link_hint.add_theme_font_size_override("font_size", 16)
	_god_link_hint.add_theme_color_override("font_color", Color(1.0, 0.72, 0.8))
	_god_link_hint.add_theme_color_override("font_outline_color", Color(0.06, 0.05, 0.04, 0.95))
	_god_link_hint.add_theme_constant_override("outline_size", 5)
	_god_link_hint.visible = false
	_hud_root.add_child(_god_link_hint)
	_build_territory_ui()
	_genealogy_view = GenealogyView.new()
	_genealogy_view.name = "GenealogyView"
	_hud_root.add_child(_genealogy_view)
	_genealogy_view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_genealogy_view.visible = false
	_genealogy_view.closed.connect(_on_overlay_closed)
	_society_panel = SocietyPanel.new()
	_society_panel.name = "SocietyPanel"
	_hud_root.add_child(_society_panel)
	_society_panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_society_panel.visible = false
	_society_panel.closed.connect(_on_overlay_closed)
	_god_hand_panel = GodHandPanel.new()
	_god_hand_panel.name = "GodHandPanel"
	_hud_root.add_child(_god_hand_panel)
	_god_hand_panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_god_hand_panel.visible = false
	_god_hand_panel.closed.connect(_on_overlay_closed)
	_event_feed = WorldEventFeed.new()
	_event_feed.name = "WorldEventFeed"
	_hud_root.add_child(_event_feed)
	_achievement_notification = AchievementNotification.new()
	_achievement_notification.name = "AchievementNotification"
	_hud_root.add_child(_achievement_notification)
	_tutorial_overlay = TutorialOverlay.new()
	_tutorial_overlay.name = "TutorialOverlay"
	_hud_root.add_child(_tutorial_overlay)
	_tutorial_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_tutorial_overlay.z_index = 140
	_tutorial_overlay.visible = false
	_tutorial_overlay.finished.connect(_on_tutorial_finished)
	_tutorial_overlay.skipped.connect(_on_tutorial_skipped)


func _maybe_start_tutorial() -> void:
	if not GameManager.pending_tutorial or not GameManager.has_active_game() or GameManager.simulator == null:
		return
	GameManager.pending_tutorial = false
	_start_tutorial()


func _start_tutorial() -> void:
	if _tutorial_overlay == null:
		return
	_tutorial_active = true
	_accumulator = 0.0
	if _info_card != null:
		_info_card.visible = false
	_tutorial_overlay.open(_build_tutorial_steps())


func _on_tutorial_finished() -> void:
	_tutorial_active = false
	_accumulator = 0.0


func _on_tutorial_skipped() -> void:
	GameManager.pending_genealogy_tutorial = false


func _tutorial_map_rect() -> Rect2:
	var top_bar: Control = _hud_root.get_node_or_null("TopBar")
	var top := top_bar.get_global_rect().end.y + 8.0 if top_bar != null else 110.0
	var vp := _hud_root.size
	return Rect2(10.0, top, maxf(vp.x - 20.0, 100.0), maxf(vp.y - top - 12.0, 100.0))


func _build_tutorial_steps() -> Array:
	var top_bar: Control = _hud_root.get_node_or_null("TopBar")
	var map_provider := Callable(self, "_tutorial_map_rect")
	return [
		{
			"title": "这是你的世界",
			"body": "你创造的世界就在这里。按住左键拖动可以自由移动镜头，镜头能移到地图边界之外；滚轮缩放不会小于 1:1 原始比例，地图之外是灰色画布。",
			"rect_provider": map_provider,
		},
		{
			"title": "世界状态",
			"body": "顶部显示当前环境与年份，右侧指标记录人口、房屋、粮仓、农田和设施的变化。",
			"targets": [top_bar],
		},
		{
			"title": "暂停与单步",
			"body": "「暂停」让时间停下，慢慢观察每个人；「单步」每次只推进一个 tick，适合细看某个瞬间。",
			"targets": [_pause_button, _step_button],
		},
		{
			"title": "调整时间流速",
			"body": "拖动滑块即可切换 1× 到 32× 的演化速度，想快些看世代更替时往右拉。",
			"targets": [_speed_bar],
		},
		{
			"title": "菜单与存档",
			"body": "点「菜单」可以保存或读取进度、结束观察进入文明结算，或返回主菜单。",
			"targets": [_menu_button],
		},
		{
			"title": "观察社会的窗口",
			"body": "「谱系」查看亲属与婚姻网络；「社会」查看氏族、世系与制度；「演化」切换正常或快速的生命节奏。",
			"targets": [_overlay_buttons],
		},
		{
			"title": "上帝之手",
			"body": "点「上帝之手」可以创造人物、制定婚姻与继嗣规则、促成收养、迁徙氏族，以及促成氏族分裂或联合。在地图上右键一位居民，再左键点另一位即可结为伴侣；右键双击同一位居民，会让他与世界中的所有异性成婚。",
			"targets": [_god_hand_button],
		},
		{
			"title": "氏族活动区域",
			"body": "点「氏族区域」显示各氏族的空间活动范围：悬停可查看氏族名称与人数，点击区域打开氏族信息界面，右侧图例可单独高亮某个氏族；再次点击按钮即可关闭。",
			"targets": [_territory_button],
		},
		{
			"title": "世界见闻",
			"body": "这里实时记录出生、婚姻、收养与离别，重要的事件都会在这里留下痕迹；右下角的「新制度发现」小通知会提示重要制度变化，点击即可查看完整详情。",
			"targets": [_event_feed],
		},
		{
			"title": "走近每一个人",
			"body": "点击地图上的居民、房屋、农田或设施，就能打开信息卡，了解名字、伴侣、氏族与正在做的事；已婚居民头顶会显示爱心。现在，开始观察吧。",
			"rect_provider": map_provider,
		},
	]


## 打开全屏观察面板时隐藏世界事件栏与成就通知，避免遮挡内容；关闭后恢复。
func _on_overlay_closed() -> void:
	var overlay_open := (_genealogy_view != null and _genealogy_view.visible) or (_society_panel != null and _society_panel.visible) or (_god_hand_panel != null and _god_hand_panel.visible) or _settlement_open
	if _event_feed != null:
		_event_feed.visible = not overlay_open
	if _achievement_notification != null:
		_achievement_notification.visible = not overlay_open
	if _territory_legend != null:
		_territory_legend.visible = _territory_enabled and not overlay_open
	if overlay_open:
		_hide_territory_tooltip()


## 打开文明结算页面：manual 为玩家主动结束观察，extinct 为人口归零后的终章。
## 结算页面只读，不修改世界状态；主动结算后可以继续观察。
func _open_settlement(settlement_mode: String) -> void:
	if _settlement_open or not GameManager.has_active_game() or GameManager.simulator == null:
		return
	_settlement_open = true
	_set_paused(true)
	_cancel_god_link()
	if _pause_menu != null:
		_pause_menu.hide()
	if _genealogy_view != null and _genealogy_view.visible:
		_genealogy_view.close()
	if _society_panel != null and _society_panel.visible:
		_society_panel.close()
	if _god_hand_panel != null and _god_hand_panel.visible:
		_god_hand_panel.close()
	_info_card.visible = false
	if _settlement_screen == null:
		_settlement_screen = SettlementScreen.new()
		_settlement_screen.name = "SettlementScreen"
		_hud_root.add_child(_settlement_screen)
		_settlement_screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_settlement_screen.z_index = 150
		_settlement_screen.continue_requested.connect(_on_settlement_continue)
		_settlement_screen.return_to_menu_requested.connect(_on_main_menu_requested)
	_settlement_screen.open(GameManager.simulator, settlement_mode)
	_on_overlay_closed()


func _on_settlement_continue() -> void:
	if not _settlement_open:
		return
	_settlement_open = false
	if _settlement_screen != null:
		_settlement_screen.hide()
	_set_paused(false)
	_on_overlay_closed()


func _sync_overlay_hud() -> void:
	_on_overlay_closed()


func _on_genealogy_pressed() -> void:
	if not GameManager.has_active_game() or GameManager.simulator == null:
		return
	_cancel_god_link()
	if _society_panel != null and _society_panel.visible:
		_society_panel.close()
	if _god_hand_panel != null and _god_hand_panel.visible:
		_god_hand_panel.close()
	_genealogy_view.open(GameManager.simulator)
	_sync_overlay_hud()
	if GameManager.pending_genealogy_tutorial:
		GameManager.pending_genealogy_tutorial = false
		_genealogy_view.call_deferred("show_tutorial")


func _on_society_pressed() -> void:
	if not GameManager.has_active_game() or GameManager.simulator == null:
		return
	_cancel_god_link()
	if _genealogy_view != null and _genealogy_view.visible:
		_genealogy_view.close()
	if _god_hand_panel != null and _god_hand_panel.visible:
		_god_hand_panel.close()
	_society_panel.open(GameManager.simulator)
	_sync_overlay_hud()


func _on_god_hand_pressed() -> void:
	if not GameManager.has_active_game() or GameManager.simulator == null:
		return
	_cancel_god_link()
	if _genealogy_view != null and _genealogy_view.visible:
		_genealogy_view.close()
	if _society_panel != null and _society_panel.visible:
		_society_panel.close()
	_god_hand_panel.open(GameManager.simulator)
	_sync_overlay_hud()


## 切换演化模式（正常 / 快速）：只改变生命周期与活动频率，不改变每秒 tick 的运行速度。
func _on_evolution_pressed() -> void:
	if not GameManager.has_active_game() or GameManager.simulator == null:
		return
	var ids := DataManager.get_evolution_profile_ids()
	if ids.size() <= 1:
		return
	var current := GameManager.simulator.evolution_mode
	var idx := ids.find(current)
	var next := ids[(idx + 1) % ids.size()]
	if not GameManager.set_evolution_mode(next).get("ok", false):
		return
	_update_hud()
	if _info_card.visible and _selected_agent_id >= 0:
		var agent: Agent = GameManager.simulator.find_agent(_selected_agent_id)
		if agent != null:
			_show_agent_info(agent)


func _bind_simulator() -> void:
	if not GameManager.has_active_game() or GameManager.simulator == null:
		get_tree().change_scene_to_file.call_deferred(MAIN_MENU_SCENE)
		return
	var sim: WorldSimulator = GameManager.simulator
	_renderer.setup(sim)
	var bounds := Rect2(Vector2.ZERO, Vector2(sim.map.width * _tile_size, sim.map.height * _tile_size))
	_camera.configure(bounds, _initial_center(sim))
	_camera.make_current()
	_selected_agent_id = -1
	_cancel_god_link()
	_info_card.visible = false
	_accumulator = 0.0
	# 切换世界/读档时重置氏族区域图层状态
	_territory_enabled = false
	_territory_data = {}
	_territory_focus_clan_id = -1
	_territory_last_tick = -1
	_territory_last_sig = -1
	if _territory_button != null:
		_territory_button.text = "氏族区域"
	if _territory_legend != null:
		_territory_legend.visible = false
	if _territory_legend_list != null:
		for child in _territory_legend_list.get_children():
			_territory_legend_list.remove_child(child)
			child.queue_free()
	_hide_territory_tooltip()
	_update_hud()
	if _event_feed != null:
		_event_feed.bind(sim)
	if _achievement_notification != null:
		_achievement_notification.bind(sim)
	if _genealogy_view != null and _genealogy_view.visible:
		_genealogy_view.refresh()
	if _society_panel != null and _society_panel.visible:
		_society_panel.refresh()
	if _god_hand_panel != null and _god_hand_panel.visible:
		_god_hand_panel.open(sim)


func _initial_center(sim: WorldSimulator) -> Vector2:
	# 镜头对准成员最多的家族的生活区域，让玩家一进入世界就能看到居民活动
	var largest_family_id := -1
	var largest_size := 0
	for key in sim.families.keys():
		var family: Family = sim.families[key]
		var alive_members := 0
		for member_id in family.member_ids:
			var member: Agent = sim.find_agent(int(member_id))
			if member != null and member.alive:
				alive_members += 1
		if alive_members > largest_size:
			largest_size = alive_members
			largest_family_id = int(key)
	var sum := Vector2.ZERO
	var count := 0
	for agent in sim.active_agents():
		var a: Agent = agent
		if largest_family_id >= 0 and a.family_id != largest_family_id:
			continue
		sum += Vector2(a.x + 0.5, a.y + 0.5) * float(_tile_size)
		count += 1
	if count == 0:
		return Vector2(sim.map.width, sim.map.height) * float(_tile_size) * 0.5
	return sum / float(count)


## 工具栏按钮统一使用紧凑尺寸与内边距，两行按钮保持一致的视觉高度。
func _apply_compact_control_button(btn: Button, min_width: float = 66.0) -> void:
	if btn == null:
		return
	btn.custom_minimum_size = Vector2(min_width, 32)
	btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	btn.add_theme_font_size_override("font_size", 15)
	var border := Color(0.96, 0.93, 0.85, 0.35)
	for spec in [
		["normal", Color(1, 1, 1, 0.06), border],
		["hover", Color(1, 1, 1, 0.16), border.lightened(0.22)],
		["pressed", Color(1, 1, 1, 0.24), border],
		["disabled", Color(0.86, 0.82, 0.75, 0.35), Color(0.80, 0.75, 0.67, 0.45)],
	]:
		var sb := StyleBoxFlat.new()
		sb.bg_color = spec[1]
		sb.border_color = spec[2]
		sb.set_border_width_all(2)
		sb.set_corner_radius_all(10)
		sb.content_margin_left = 12.0
		sb.content_margin_right = 12.0
		sb.content_margin_top = 4.0
		sb.content_margin_bottom = 4.0
		sb.shadow_color = Color(0.04, 0.03, 0.02, 0.22)
		sb.shadow_size = 2
		sb.shadow_offset = Vector2(0, 1)
		btn.add_theme_stylebox_override(spec[0], sb)


func _build_speed_slider(options: Variant) -> void:
	for child in _speed_bar.get_children():
		_speed_bar.remove_child(child)
		child.queue_free()
	_speed_options.clear()
	var mults: Array = []
	if options is Array and not (options as Array).is_empty():
		for opt in options:
			mults.append(float(opt))
	else:
		mults = [1.0, 2.0, 4.0, 8.0]
	for mult_v in mults:
		_speed_options.append(float(mult_v))
	var caption := Label.new()
	caption.name = "SpeedCaption"
	caption.text = "速度"
	caption.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	caption.add_theme_font_size_override("font_size", 16)
	caption.add_theme_color_override("font_color", UiTheme.COLOR_HEADER_SOFT)
	_speed_bar.add_child(caption)
	_speed_slider = HSlider.new()
	_speed_slider.name = "SpeedSlider"
	_speed_slider.min_value = 0.0
	_speed_slider.max_value = float(maxi(_speed_options.size() - 1, 0))
	_speed_slider.step = 1.0
	_speed_slider.value = 0.0
	_speed_slider.custom_minimum_size = Vector2(184, 28)
	_speed_slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_speed_slider.focus_mode = Control.FOCUS_NONE
	_speed_slider.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_style_speed_slider(_speed_slider)
	_speed_slider.value_changed.connect(_on_speed_slider_changed)
	_speed_bar.add_child(_speed_slider)
	_speed_value_label = Label.new()
	_speed_value_label.name = "SpeedValue"
	_speed_value_label.custom_minimum_size = Vector2(48, 0)
	_speed_value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_speed_value_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_speed_value_label.add_theme_font_size_override("font_size", 19)
	_speed_value_label.add_theme_color_override("font_color", Color(0.96, 0.82, 0.52))
	_speed_bar.add_child(_speed_value_label)
	_set_speed(_speed_options[0] if not _speed_options.is_empty() else 1.0)


func _style_speed_slider(slider: HSlider) -> void:
	var track := StyleBoxFlat.new()
	track.bg_color = Color(1.0, 1.0, 1.0, 0.16)
	track.set_corner_radius_all(3)
	track.content_margin_top = 3.0
	track.content_margin_bottom = 3.0
	var fill := StyleBoxFlat.new()
	fill.bg_color = Color(0.78, 0.60, 0.34, 0.95)
	fill.set_corner_radius_all(3)
	fill.content_margin_top = 3.0
	fill.content_margin_bottom = 3.0
	var fill_hi: StyleBoxFlat = fill.duplicate()
	fill_hi.bg_color = Color(0.92, 0.74, 0.44, 1.0)
	slider.add_theme_stylebox_override("slider", track)
	slider.add_theme_stylebox_override("grabber_area", fill)
	slider.add_theme_stylebox_override("grabber_area_highlight", fill_hi)
	slider.add_theme_icon_override("grabber", _make_slider_grabber(false))
	slider.add_theme_icon_override("grabber_highlight", _make_slider_grabber(true))
	slider.add_theme_icon_override("grabber_disabled", _make_slider_grabber(false))


func _make_slider_grabber(highlight: bool) -> ImageTexture:
	var s := 18
	var img := Image.create(s, s, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var center := Vector2(8.5, 8.5)
	for y in range(s):
		for x in range(s):
			var d := Vector2(float(x), float(y)).distance_to(center)
			if d <= 7.0:
				var col := Color(0.96, 0.83, 0.55) if highlight else Color(0.86, 0.68, 0.40)
				if d <= 2.1:
					col = Color(0.34, 0.24, 0.13)
				img.set_pixel(x, y, col)
			elif d <= 8.6:
				img.set_pixel(x, y, Color(0.10, 0.08, 0.06, 0.95))
	return ImageTexture.create_from_image(img)


func _on_speed_slider_changed(value: float) -> void:
	if _speed_options.is_empty():
		return
	var idx := clampi(int(round(value)), 0, _speed_options.size() - 1)
	_set_speed(_speed_options[idx])


func _set_speed(mult: float) -> void:
	_speed_mult = mult
	if _speed_slider != null and not _speed_options.is_empty():
		var best_idx := 0
		var best_diff := absf(_speed_options[0] - mult)
		for i in range(1, _speed_options.size()):
			var diff := absf(_speed_options[i] - mult)
			if diff < best_diff:
				best_diff = diff
				best_idx = i
		_speed_slider.set_value_no_signal(float(best_idx))
	if _speed_value_label != null:
		_speed_value_label.text = "%d×" % int(round(mult))


func _toggle_pause() -> void:
	_set_paused(not _paused)


func _set_paused(paused: bool) -> void:
	_paused = paused
	_pause_button.text = "继续" if paused else "暂停"


func _on_step_pressed() -> void:
	_set_paused(true)
	GameManager.step(1, false)
	_after_steps()


func _process(delta: float) -> void:
	# 上帝之手连线成功提示到时自动隐藏（未处于连线状态时）
	if _god_link_hint_until_msec > 0 and Time.get_ticks_msec() >= _god_link_hint_until_msec:
		_god_link_hint_until_msec = 0
		if _god_link_source_id < 0 and _god_link_hint != null:
			_god_link_hint.visible = false
	if not _tutorial_active and not _settlement_open:
		_maybe_refresh_territory()
	if _paused or _tutorial_active or not GameManager.has_active_game() or GameManager.simulator == null:
		return
	_accumulator += delta * _base_tps * _speed_mult
	var steps := 0
	while _accumulator >= 1.0 and steps < _max_steps:
		_accumulator -= 1.0
		GameManager.step(1, false)
		steps += 1
	if _accumulator > 2.0:
		_accumulator = 0.0
	if steps > 0:
		_after_steps()


func _after_steps() -> void:
	_renderer.refresh_agents()
	_update_hud()
	if _event_feed != null:
		_event_feed.sync(GameManager.simulator)
	if _achievement_notification != null:
		_achievement_notification.sync(GameManager.simulator)
	if _info_card.visible and _selected_agent_id >= 0:
		var agent: Agent = GameManager.simulator.find_agent(_selected_agent_id)
		if agent != null:
			_show_agent_info(agent)
	if _god_link_source_id >= 0:
		var link_src: Agent = GameManager.simulator.find_agent(_god_link_source_id)
		if link_src == null or not link_src.alive:
			_cancel_god_link()
	_maybe_refresh_territory()
	# 实时谱系与制度面板：按 tick 间隔节流刷新，暂停时保持稳定
	if _genealogy_view != null and _genealogy_view.visible:
		_genealogy_view.maybe_refresh(GameManager.simulator)
	if _society_panel != null and _society_panel.visible:
		_society_panel.maybe_refresh(GameManager.simulator)
	if _god_hand_panel != null and _god_hand_panel.visible:
		_god_hand_panel.maybe_refresh(GameManager.simulator)
	# 人口归零：自动进入文明终章结算
	if not _settlement_open and GameManager.simulator != null and GameManager.simulator.alive_count() <= 0:
		_open_settlement("extinct")


func _update_hud() -> void:
	var sim: WorldSimulator = GameManager.simulator
	if sim == null or GameManager.state == null:
		return
	var env: Dictionary = DataManager.get_environment(GameManager.state.environment_id)
	_env_label.text = str(env.get("name", GameManager.state.environment_id))
	if _evolution_button != null:
		var evo_label := sim.evolution_mode_label().replace("演化", "")
		_evolution_button.text = "演化 · %s" % evo_label
	_year_label.text = "第 %d 年" % GameManager.state.year
	var summary := sim.population_summary()
	_pop_label.text = "人口 %d · 新生儿 %d · 妊娠 %d · 死亡 %d · 房屋 %d · 粮仓 %d · 农田 %d · 设施 %d" % [
		int(summary.get("alive", 0)), int(summary.get("newborns", 0)),
		int(summary.get("pregnancies", 0)), int(summary.get("deaths", 0)),
		int(summary.get("houses", 0)), int(summary.get("granaries", 0)), int(summary.get("farms", 0)),
		int(summary.get("facilities", 0)),
	]
	if _metric_bar != null:
		_metric_bar.call("set_summary", summary)
	_tick_label.text = "tick %d" % sim.tick


func _on_menu_pressed() -> void:
	_cancel_god_link()
	_set_paused(true)
	_pause_menu.call_deferred("open")


func _on_main_menu_requested() -> void:
	_settlement_open = false
	GameManager.abandon_game()
	get_tree().change_scene_to_file(MAIN_MENU_SCENE)


func _on_slot_chosen(slot: int, mode: int) -> void:
	if mode == SlotDialog.MODE_SAVE:
		var save_result: Dictionary = GameManager.save_game_to_slot(slot)
		if not save_result.get("ok", false):
			_slot_dialog.show_error(str(save_result.get("error", "保存失败")))
			return
		_slot_dialog.hide()
	else:
		var load_result: Dictionary = GameManager.load_game_from_slot(slot)
		if not load_result.get("ok", false):
			_slot_dialog.show_error(str(load_result.get("error", "读取存档失败")))
			return
		_slot_dialog.hide()
		_settlement_open = false
		if _settlement_screen != null:
			_settlement_screen.hide()
		_bind_simulator()
		_set_paused(false)
		_on_overlay_closed()


func _on_info_close() -> void:
	_info_card.visible = false
	_selected_agent_id = -1
	_renderer.set_selected(-1)
	_renderer.set_highlight_cell(Vector2i(-1, -1))
	_cancel_god_link()


## 世界坐标下最近的可交互居民（13px 内）。
func _agent_at_world_pos(sim: WorldSimulator, world_pos: Vector2) -> Agent:
	if sim == null:
		return null
	var ts := float(_tile_size)
	var best: Agent = null
	var best_dist := 13.0
	for agent_v in sim.active_agents():
		var agent: Agent = agent_v
		var center := Vector2(agent.x * ts + ts * 0.5, agent.y * ts + ts * 0.5)
		var dist := center.distance_to(world_pos)
		if dist < best_dist:
			best_dist = dist
			best = agent
	return best


## 上帝之手快速连线：右键居民选中第一位对象；右键双击同一人则让其与世界中所有异性成婚；
## 右键空地取消。
func _on_world_right_clicked(world_pos: Vector2) -> void:
	if not GameManager.has_active_game() or GameManager.simulator == null:
		return
	if _settlement_open or _tutorial_active:
		return
	var sim: WorldSimulator = GameManager.simulator
	var target := _agent_at_world_pos(sim, world_pos)
	if target == null:
		_last_right_click_agent_id = -1
		_last_right_click_msec = 0
		_cancel_god_link()
		return
	var now := Time.get_ticks_msec()
	# 右键双击同一人：让世界中所有异性与其结为伴侣
	if target.id == _last_right_click_agent_id and now - _last_right_click_msec <= RIGHT_DOUBLE_CLICK_MSEC:
		_last_right_click_agent_id = -1
		_last_right_click_msec = 0
		_marry_all_opposite(target)
		return
	_last_right_click_agent_id = target.id
	_last_right_click_msec = now
	if target.id == _god_link_source_id:
		_cancel_god_link()
		return
	_god_link_source_id = target.id
	_selected_agent_id = target.id
	_renderer.set_selected(target.id)
	_renderer.set_link_source(target.id)
	_renderer.set_highlight_cell(Vector2i(-1, -1))
	_show_agent_info(target)
	_god_link_hint_until_msec = 0
	_god_link_hint.add_theme_color_override("font_color", Color(1.0, 0.72, 0.8))
	_god_link_hint.text = "上帝之手 · 已选中 %s：左键点击另一人与其结为伴侣 · 右键双击让其与所有异性成婚（右键取消）" % target.display_name()
	_god_link_hint.visible = true


## 右键双击：让指定居民与世界中的所有异性（存活、成年）结为伴侣。
func _marry_all_opposite(target: Agent) -> void:
	var sim: WorldSimulator = GameManager.simulator
	if sim == null or target == null:
		return
	var result: Dictionary = sim.execute_command({"action": "marry_all_opposite", "agent_id": target.id})
	_god_link_source_id = -1
	_god_link_hint_until_msec = 0
	_renderer.set_link_source(-1)
	_selected_agent_id = target.id
	_renderer.set_selected(target.id)
	_renderer.set_highlight_cell(Vector2i(-1, -1))
	_show_agent_info(target)
	if bool(result.get("ok", false)):
		var added := int((result.get("result", {}) as Dictionary).get("added", 0))
		_god_link_hint.add_theme_color_override("font_color", Color(0.78, 0.94, 0.72))
		_god_link_hint.text = "上帝之手 · %s 与世界中的 %d 位异性结为伴侣。" % [target.display_name(), added]
		_god_link_hint.visible = true
		_god_link_hint_until_msec = Time.get_ticks_msec() + 2600
	else:
		_god_link_hint.add_theme_color_override("font_color", Color(1.0, 0.6, 0.55))
		_god_link_hint.text = "无法成婚：%s" % str(result.get("error", "没有可结为伴侣的异性"))
		_god_link_hint.visible = true
		_god_link_hint_until_msec = Time.get_ticks_msec() + 2600


func _cancel_god_link() -> void:
	_god_link_source_id = -1
	_god_link_hint_until_msec = 0
	_last_right_click_agent_id = -1
	_last_right_click_msec = 0
	if _renderer != null:
		_renderer.set_link_source(-1)
	if _god_link_hint != null:
		_god_link_hint.visible = false


## 尝试把连线的两位居民结为伴侣；返回是否成功执行。
func _try_god_link_marriage(target: Agent) -> bool:
	var sim: WorldSimulator = GameManager.simulator
	if sim == null or _god_link_source_id < 0 or target == null:
		return false
	# 左键完成连线后清空右键双击计时，避免紧接着右键同一人被误判为双击
	_last_right_click_agent_id = -1
	_last_right_click_msec = 0
	var source: Agent = sim.find_agent(_god_link_source_id)
	if source == null or not source.alive:
		_cancel_god_link()
		return false
	var source_name := source.display_name()
	var result: Dictionary = sim.execute_command({"action": "form_partnership", "a": source.id, "b": target.id})
	if bool(result.get("ok", false)):
		_god_link_source_id = -1
		_renderer.set_link_source(-1)
		_selected_agent_id = target.id
		_renderer.set_selected(target.id)
		_renderer.set_highlight_cell(Vector2i(-1, -1))
		_show_agent_info(target)
		_god_link_hint.add_theme_color_override("font_color", Color(0.78, 0.94, 0.72))
		_god_link_hint.text = "上帝之手 · %s 与 %s 已结为伴侣。" % [source_name, target.display_name()]
		_god_link_hint.visible = true
		_god_link_hint_until_msec = Time.get_ticks_msec() + 2600
		return true
	_god_link_hint.add_theme_color_override("font_color", Color(1.0, 0.6, 0.55))
	_god_link_hint.text = "无法结为伴侣：%s（右键取消）" % str(result.get("error", "未知原因"))
	_god_link_hint.visible = true
	return false


func _on_world_tapped(world_pos: Vector2) -> void:
	var sim: WorldSimulator = GameManager.simulator
	if sim == null:
		return
	var ts := float(_tile_size)
	var best := _agent_at_world_pos(sim, world_pos)
	if _god_link_source_id >= 0:
		if best != null:
			# 左键点击另一位居民：直接结为伴侣
			if best.id != _god_link_source_id:
				_try_god_link_marriage(best)
			return
		# 左键点击空地：取消连线，继续普通点选
		_cancel_god_link()
	if best != null:
		_selected_agent_id = best.id
		_renderer.set_selected(best.id)
		_renderer.set_highlight_cell(Vector2i(-1, -1))
		_show_agent_info(best)
		return
	# 氏族区域图层开启时：点击区域打开对应氏族信息界面
	if _territory_enabled and _try_open_territory_at(sim, world_pos):
		return
	_selected_agent_id = -1
	_renderer.set_selected(-1)
	var cell := Vector2i(int(floor(world_pos.x / ts)), int(floor(world_pos.y / ts)))
	_renderer.set_highlight_cell(cell)
	var house: House = sim.house_system().house_at(cell.x, cell.y) if sim.house_system() != null else null
	if house != null:
		_show_house_info(sim, house)
		return
	var granary: Granary = sim.granary_system().granary_at(cell.x, cell.y) if sim.granary_system() != null else null
	if granary != null:
		_show_granary_info(sim, granary)
		return
	var farm: Farm = sim.farm_system().farm_at(cell.x, cell.y) if sim.farm_system() != null else null
	if farm != null:
		_show_farm_info(sim, farm)
		return
	var facility: Facility = sim.facility_system().facility_at(cell.x, cell.y) if sim.facility_system() != null else null
	if facility != null:
		_show_facility_info(sim, facility)
	else:
		_show_cell_info(sim, cell)


func _show_agent_info(agent: Agent) -> void:
	var sim: WorldSimulator = GameManager.simulator
	var family: Family = sim.family_of(agent)
	var fam_name := family.name if family != null else "无家族"
	var state_name := str(STATE_NAMES.get(agent.state, agent.state))
	_info_title.text = "%s · %s" % [agent.display_name(), fam_name]
	if not agent.alive:
		var last_home := "房屋 #%d（最后住所）" % agent.house_id if agent.house_id >= 0 else "无"
		var cause_text := "衰老" if agent.death_cause == "old_age" else "饥饿"
		_info_body.text = "年龄 %d 岁 · 健康 0 · 饥饿 %d\n已死亡：%s（tick %d）\n住所：%s\n携带：食物 %.2f · 木材 %.2f" % [
			int(agent.age), int(agent.hunger), cause_text, agent.death_tick, last_home, agent.carrying_food, agent.carrying_wood,
		]
		_info_card.visible = true
		return
	var goal_text := "无"
	if not agent.urgent_goal.is_empty():
		goal_text = _format_goal(agent.urgent_goal, "紧急：")
	elif not agent.long_term_goal.is_empty():
		goal_text = _format_goal(agent.long_term_goal, "")
	var home_text := "房屋 #%d" % agent.house_id if agent.house_id >= 0 else "无"
	var sex_text := "女" if agent.sex == "female" else "男"
	var society := sim.society_system()
	var clan: Clan = society.clans.get(agent.clan_id, null) if society != null else null
	var tribe: Tribe = society.tribe_of_clan(agent.clan_id) if society != null else null
	var clan_names: Array[String] = []
	if society != null:
		for cid in society.agent_clan_ids(agent):
			var c: Clan = society.clans.get(cid, null)
			if c == null:
				continue
			var ct: Totem = society.totems.get(c.totem_id, null)
			var label := "%s（图腾：%s）" % [c.name, ct.name if ct != null else "无"]
			if not clan_names.has(label):
				clan_names.append(label)
	var clan_text := "%s · %s" % ["、".join(clan_names) if not clan_names.is_empty() else "无氏族", tribe.name if tribe != null else "无部落"]
	var pregnancy_text := "未妊娠"
	if sim.reproduction_system() != null:
		var pregnancy: Pregnancy = sim.reproduction_system().active_pregnancy_of(agent.id)
		if pregnancy != null:
			var tps := maxi(sim.ticks_per_year(), 1)
			pregnancy_text = "妊娠中 · 预产第 %d 年（tick %d）" % [pregnancy.due_tick / tps, pregnancy.due_tick]
	var care_parts: Array[String] = []
	var cg_id := sim.care_system().caregiver_of(agent.id) if sim.care_system() != null else -1
	if cg_id >= 0:
		var cg_agent: Agent = sim.find_agent(cg_id)
		care_parts.append("照料者 %s" % (cg_agent.display_name() if cg_agent != null else "未知"))
	if sim.care_system() != null:
		var deps: Array[int] = sim.care_system().dependents_of(agent.id)
		if not deps.is_empty():
			var dep_texts: Array[String] = []
			for dep_id in deps:
				var dep_agent: Agent = sim.find_agent(dep_id)
				dep_texts.append(dep_agent.display_name() if dep_agent != null else "未知")
			care_parts.append("照料 %s" % "、".join(dep_texts))
	var care_text := " · ".join(care_parts) if not care_parts.is_empty() else "无"
	var partner_names: Array[String] = []
	if sim.genealogy != null:
		for pid_v in sim.genealogy.active_partnerships(agent.id):
			var pa: Agent = sim.find_agent(int(pid_v))
			if pa != null:
				partner_names.append(pa.display_name())
	var partner_text := "、".join(partner_names) if not partner_names.is_empty() else "无"
	_info_body.text = "年龄 %d 岁 · 健康 %d · 饥饿 %d\n性别：%s · 出生：%s\n伴侣：%s · 妊娠：%s\n氏族：%s\n照料：%s · 住所：%s\n携带：食物 %.2f · 木材 %.2f\n状态：%s · 位置 (%d, %d)\n目标：%s" % [
		int(agent.age), int(agent.health), int(agent.hunger),
		sex_text, _format_birth(agent.birth_tick),
		partner_text, pregnancy_text,
		clan_text,
		care_text, home_text,
		agent.carrying_food, agent.carrying_wood,
		state_name, agent.x, agent.y, goal_text,
	]
	_info_card.visible = true


func _format_birth(birth_tick: int) -> String:
	var tps := maxi(GameManager.simulator.ticks_per_year(), 1)
	if birth_tick < 0:
		return "创世前 %d 年" % int(round(float(-birth_tick) / float(tps)))
	return "第 %d 年" % (birth_tick / tps)


func _show_house_info(sim: WorldSimulator, house: House) -> void:
	var family: Family = sim.families.get(house.owner_family_id, null)
	var fam_name := family.name if family != null else "无主"
	_info_title.text = "房屋 #%d · %s" % [house.id, fam_name]
	var status_text := "已建成"
	if not house.is_complete():
		status_text = "建造中 %d%%" % int(round(house.build_progress() * 100.0))
	_info_body.text = "产权：%s · 居住 %d/%d\n木材：%.1f / %.1f · 耐久 %d/%d\n状态：%s" % [
		fam_name, house.resident_ids.size(), house.capacity,
		house.wood_invested, house.build_cost_wood, int(house.durability), int(house.max_durability),
		status_text,
	]
	_info_card.visible = true


func _show_granary_info(sim: WorldSimulator, granary: Granary) -> void:
	var society := sim.society_system()
	var owner_clan: Clan = society.clans.get(granary.owner_clan_id, null) if society != null else null
	var owner_name := owner_clan.name if owner_clan != null else "无主"
	_info_title.text = "粮仓 #%d · %s" % [granary.id, owner_name]
	var status_text := "已建成"
	if not granary.is_complete():
		status_text = "建造中 %d%%" % int(round(granary.build_progress() * 100.0))
	var user_names: Array[String] = []
	if society != null:
		for cid in granary.user_clan_ids:
			var c: Clan = society.clans.get(cid, null)
			if c != null:
				user_names.append(c.name)
	_info_body.text = "产权：%s · 使用：%s\n库存：%.1f / %.1f\n木材：%.1f / %.1f\n状态：%s\n累计存入 %.1f · 取出 %.1f" % [
		owner_name, "、".join(user_names) if not user_names.is_empty() else owner_name,
		granary.stored_food, granary.capacity,
		granary.wood_invested, granary.build_cost_wood,
		status_text, granary.total_deposited, granary.total_withdrawn,
	]
	_info_card.visible = true


func _show_farm_info(sim: WorldSimulator, farm: Farm) -> void:
	var society := sim.society_system()
	var clan: Clan = society.clans.get(farm.owner_clan_id, null) if society != null else null
	_info_title.text = "农田 #%d · %s" % [farm.id, clan.name if clan != null else "无主"]
	var state_text := "空田（待播种）"
	if farm.state == Farm.STATE_GROWING:
		state_text = "生长中 %d%%" % int(round(farm.growth * 100.0))
	elif farm.state == Farm.STATE_RIPE:
		state_text = "成熟待收（预计 %.1f）" % farm.pending_yield
	var fert := float(sim.map.fertility[sim.map.idx(farm.x, farm.y)])
	_info_body.text = "土壤肥力 %.2f\n状态：%s\n已播种 %.1f · 累计收获 %.1f" % [
		fert, state_text, farm.total_planted, farm.total_harvested,
	]
	_info_card.visible = true


func _show_facility_info(sim: WorldSimulator, facility: Facility) -> void:
	var society := sim.society_system()
	var clan: Clan = society.clans.get(facility.owner_clan_id, null) if society != null else null
	_info_title.text = "%s #%d · %s" % [facility.type_name(), facility.id, clan.name if clan != null else "无主"]
	var status_text := "已建成"
	if not facility.is_complete():
		status_text = "建造中 %d%%" % int(round(facility.build_progress() * 100.0))
	var use_text := "周期性氏族集体活动，参与者相互熟悉"
	if facility.type == Facility.TYPE_WORKSHOP:
		use_text = "氏族成员采集食物/木材效率 +%d%%" % int(round(float(DataManager.get_sim_section("facilities").get("workshop_gather_bonus", 0.25)) * 100.0))
	elif facility.type == Facility.TYPE_RITUAL_SITE:
		use_text = "周期性图腾仪式，增强氏族认同与熟悉度"
	_info_body.text = "产权：%s · 木材 %.1f / %.1f\n状态：%s\n用途：%s\n已举办 %d 次 · 累计参与者 %d" % [
		clan.name if clan != null else "无主",
		facility.wood_invested, facility.build_cost_wood,
		status_text, use_text, facility.gatherings_held, facility.total_attendees,
	]
	_info_card.visible = true


func _format_goal(goal: Dictionary, prefix: String) -> String:
	var gtype := str(goal.get("type", ""))
	var gname := str(GOAL_NAMES.get(gtype, gtype))
	var target: Variant = goal.get("target", null)
	if target is Vector2i and gtype != "rest" and gtype != "idle" and gtype != "eat":
		return "%s%s → (%d, %d)" % [prefix, gname, target.x, target.y]
	return "%s%s" % [prefix, gname]


func _show_cell_info(sim: WorldSimulator, cell: Vector2i) -> void:
	if not sim.map.in_bounds(cell.x, cell.y):
		_info_card.visible = false
		return
	var def: Dictionary = sim.map.terrain_def_at(cell.x, cell.y)
	var i := sim.map.idx(cell.x, cell.y)
	var passable_text := "可通行" if bool(def.get("passable", false)) else "不可通行"
	_info_title.text = "%s · (%d, %d)" % [str(def.get("name", "未知")), cell.x, cell.y]
	_info_body.text = "食物 %.1f · 木材 %.1f · 肥沃度 %.2f\n%s" % [
		sim.map.food[i], sim.map.wood[i], sim.map.fertility[i], passable_text,
	]
	_info_card.visible = true
