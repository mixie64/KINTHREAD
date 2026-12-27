class_name WorldEventFeed
extends Control
## 右上角世界事件滚动消息（B4）：从 WorldHistory 读取重要事件，用真实居民名字生成自然中文文本。
## 只保留最近 MAX_VISIBLE 条用于显示，历史事件仍完整保存在 WorldHistory；支持暂停/恢复播报。

const MAX_VISIBLE := 3
const ALLOWED_TYPES := {
	"love_started": true,
	"partnership_formed": true,
	"partnership_ended": true,
	"conception": true,
	"birth": true,
	"death": true,
	"adoption": true,
	"step_parent": true,
	"clan_formed": true,
	"org_split": true,
	"tribe_formed": true,
	"org_merged": true,
	"org_alliance": true,
	"org_absorbed": true,
	"org_dissolved": true,
	"residence_moved": true,
	"residence_new_house": true,
	"residence_dual": true,
	"residence_capacity_fallback": true,
	"residence_same_house": true,
	"clan_institution_changed": true,
	"tribe_expanded": true,
}
const IMPORTANT_TYPES := {"partnership_formed": true, "birth": true, "death": true, "adoption": true, "step_parent": true}
const MAJOR_TYPES := {"clan_formed": true, "org_split": true, "tribe_formed": true, "org_merged": true, "org_dissolved": true}

var _sim: WorldSimulator = null
var _event_cursor: int = 0
var _items: Array = []  # 最新在前：{text, time_text, importance}
var _paused: bool = false
var _panel: PanelContainer
var _list: VBoxContainer
var _pause_button: Button
var _title_label: Label


func _ready() -> void:
	anchor_left = 1.0
	anchor_right = 1.0
	anchor_top = 0.0
	anchor_bottom = 0.0
	offset_left = -364.0
	offset_right = -6.0
	offset_top = 104.0
	offset_bottom = 104.0 + 198.0
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel = PanelContainer.new()
	_panel.name = "FeedPanel"
	_panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.07, 0.06, 0.05, 0.82)
	style.border_color = Color(0.45, 0.38, 0.26, 0.85)
	style.set_border_width_all(1)
	style.set_corner_radius_all(8)
	style.content_margin_left = 12
	style.content_margin_right = 12
	style.content_margin_top = 8
	style.content_margin_bottom = 8
	_panel.add_theme_stylebox_override("panel", style)
	add_child(_panel)
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 6)
	_panel.add_child(root)
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 8)
	root.add_child(header)
	_title_label = Label.new()
	_title_label.text = "见闻"
	_title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_title_label.add_theme_font_size_override("font_size", 16)
	_title_label.add_theme_color_override("font_color", Color(1.0, 0.88, 0.62))
	header.add_child(_title_label)
	_pause_button = Button.new()
	_pause_button.name = "FeedPauseButton"
	_pause_button.text = "暂停"
	_pause_button.focus_mode = Control.FOCUS_NONE
	_pause_button.add_theme_font_size_override("font_size", 14)
	_pause_button.custom_minimum_size = Vector2(64, 32)
	_pause_button.pressed.connect(_on_pause_pressed)
	header.add_child(_pause_button)
	_list = VBoxContainer.new()
	_list.name = "FeedMessages"
	_list.add_theme_constant_override("separation", 4)
	_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(_list)


func _on_pause_pressed() -> void:
	_paused = not _paused
	if _pause_button != null:
		_pause_button.text = "继续" if _paused else "暂停"


func is_paused() -> bool:
	return _paused


func set_paused_feed(value: bool) -> void:
	_paused = value
	if _pause_button != null:
		_pause_button.text = "继续" if _paused else "暂停"


## 绑定或切换世界：显示最近几条相关事件，之后增量同步。
func bind(simulator: WorldSimulator) -> void:
	_sim = simulator
	_items.clear()
	if _sim == null:
		_event_cursor = 0
		_rebuild_labels()
		return
	var events: Array = _sim.history.events
	_event_cursor = events.size()
	var recent: Array = []
	for i in range(events.size() - 1, -1, -1):
		var ev: Dictionary = events[i]
		if not ALLOWED_TYPES.has(str(ev.get("type", ""))):
			continue
		var item := _make_item(ev, _sim)
		if item.is_empty():
			continue
		recent.append(item)
		if recent.size() >= MAX_VISIBLE:
			break
	_items = recent
	_rebuild_labels()


## 增量同步新事件；暂停时仍推进游标但不更新显示（恢复后从新事件继续）。
func sync(simulator: WorldSimulator) -> void:
	if simulator == null:
		return
	if simulator != _sim:
		bind(simulator)
		return
	var events: Array = simulator.history.events
	if _event_cursor > events.size():
		_event_cursor = 0
	# 暂停播报时只推进游标，不为新事件构造文本与控件，避免无意义开销
	if _paused:
		_event_cursor = events.size()
		return
	var new_items: Array = []
	for i in range(_event_cursor, events.size()):
		var ev: Dictionary = events[i]
		if not ALLOWED_TYPES.has(str(ev.get("type", ""))):
			continue
		var item := _make_item(ev, simulator)
		if not item.is_empty():
			new_items.append(item)
	_event_cursor = events.size()
	if new_items.is_empty():
		return
	# 新事件插入到最前，只保留最近 MAX_VISIBLE 条
	var merged: Array = []
	for i in range(new_items.size() - 1, -1, -1):
		merged.append(new_items[i])
		if merged.size() >= MAX_VISIBLE:
			break
	for item in _items:
		if merged.size() >= MAX_VISIBLE:
			break
		merged.append(item)
	_items = merged
	_rebuild_labels(true)


func _rebuild_labels(animate_new: bool = false) -> void:
	if _list == null:
		return
	for child in _list.get_children():
		_list.remove_child(child)
		child.queue_free()
	for idx in range(_items.size()):
		var item: Dictionary = _items[idx]
		var label := Label.new()
		label.text = "%s  %s" % [str(item.get("time_text", "")), str(item.get("text", ""))]
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		label.add_theme_font_size_override("font_size", 14)
		label.add_theme_constant_override("line_spacing", 1)
		var imp := str(item.get("importance", "normal"))
		var col := Color(0.92, 0.90, 0.84)
		if imp == "important":
			col = Color(1.0, 0.90, 0.62)
		elif imp == "major":
			col = Color(1.0, 0.68, 0.42)
		label.add_theme_color_override("font_color", col)
		_list.add_child(label)
		if animate_new and idx < 2:
			label.modulate.a = 0.0
			var tw := label.create_tween()
			tw.tween_property(label, "modulate:a", 1.0, 0.25)


func _make_item(ev: Dictionary, sim: WorldSimulator) -> Dictionary:
	var ev_type := str(ev.get("type", ""))
	var text := _format_event(ev, sim)
	if text == "":
		return {}
	var tick := int(ev.get("tick", 0))
	var tps := maxi(sim.ticks_per_year(), 1)
	var year := tick / tps
	var imp := "normal"
	if MAJOR_TYPES.has(ev_type):
		imp = "major"
	elif IMPORTANT_TYPES.has(ev_type):
		imp = "important"
	return {"text": text, "time_text": "第%d年" % year, "importance": imp, "type": ev_type}


func _name_of(sim: WorldSimulator, agent_id: int) -> String:
	var a := sim.find_agent(agent_id)
	if a != null:
		return a.display_name()
	return "一位居民"


func _org_name(sim: WorldSimulator, org_type: String, org_id: int) -> String:
	var org := sim.organization_system()
	if org_type == "lineage":
		var l: Lineage = org.lineages.get(org_id, null) if org != null else null
		return "世系「%s」" % (l.name if l != null else str(org_id))
	if org_type == "clan":
		var c: Clan = sim.society_system().clans.get(org_id, null)
		return "氏族「%s」" % (c.name if c != null else str(org_id))
	if org_type == "tribe":
		var t: Tribe = sim.society_system().tribes.get(org_id, null)
		return "部落「%s」" % (t.name if t != null else str(org_id))
	return "%s #%d" % [org_type, org_id]


func _reason_text(reason: String) -> String:
	match reason:
		"Migration":
			return "迁徙与地理分隔"
		"ResourceConflict":
			return "长期的资源争端"
		"IdentitySeparation":
			return "身份认同分离"
		"PoliticalConflict":
			return "内部政治冲突"
		"InheritanceDispute":
			return "继承争端"
		"Alliance":
			return "长期联盟"
		"DeclineAndMembershipLoss":
			return "组织衰退与成员流失"
		"PopulationExtinction":
			return "人口消亡"
		"CohesionOrPopulationLoss":
			return "凝聚力与人口下降"
		"Conflict":
			return "利益冲突"
		"MembersLeftForNewTribe":
			return "成员转投新部落"
		"player_command":
			return "神谕干预"
		_:
			return reason if reason != "" else "内部变化"


func _format_event(ev: Dictionary, sim: WorldSimulator) -> String:
	var ev_type := str(ev.get("type", ""))
	var data: Dictionary = ev.get("data", {}) if ev.get("data", {}) is Dictionary else {}
	var tps := maxi(sim.ticks_per_year(), 1)
	match ev_type:
		"love_started":
			return "%s与%s相爱了。" % [_name_of(sim, int(data.get("a", -1))), _name_of(sim, int(data.get("b", -1)))]
		"partnership_formed":
			return "%s与%s结为伴侣。" % [_name_of(sim, int(data.get("a", -1))), _name_of(sim, int(data.get("b", -1)))]
		"partnership_ended":
			var a_id := int(data.get("a", -1))
			var b_id := int(data.get("b", -1))
			if str(data.get("reason", "")) == "death":
				var a := sim.find_agent(a_id)
				var dead_id := a_id if (a != null and not a.alive) else b_id
				return "%s与%s的伴侣关系因%s去世而结束。" % [_name_of(sim, a_id), _name_of(sim, b_id), _name_of(sim, dead_id)]
			return "%s与%s的伴侣关系结束。" % [_name_of(sim, a_id), _name_of(sim, b_id)]
		"conception":
			var g_id := int(data.get("gestational_agent_id", -1))
			var parents: Array = data.get("biological_parent_ids", [])
			var other_id := -1
			for pid in parents:
				if int(pid) != g_id:
					other_id = int(pid)
					break
			if other_id >= 0:
				return "%s与%s迎来了新的生命，%s怀孕了。" % [_name_of(sim, g_id), _name_of(sim, other_id), _name_of(sim, g_id)]
			return "%s怀孕了。" % _name_of(sim, g_id)
		"birth":
			var child_id := int(data.get("child_id", -1))
			var child := sim.find_agent(child_id)
			var gest_id := int(data.get("gestational_agent_id", -1))
			var sex_text := "男孩" if (child != null and child.sex == "male") else "女孩"
			return "%s生下了%s%s。" % [_name_of(sim, gest_id), sex_text, _name_of(sim, child_id)]
		"death":
			var ids: Array = ev.get("agent_ids", [])
			var dead_id := int(ids[0]) if not ids.is_empty() else -1
			var dead := sim.find_agent(dead_id)
			var cause := str(data.get("cause", ""))
			var cause_text := "寿终正寝" if cause == "old_age" else ("长期饥饿" if cause == "starvation" else "意外离世")
			if dead != null:
				var death_t := dead.death_tick if dead.death_tick >= 0 else int(ev.get("tick", 0))
				var age_years := maxi(int(round(float(death_t - dead.birth_tick) / float(tps))), 0)
				return "%s去世，享年 %d 岁（%s）。" % [dead.display_name(), age_years, cause_text]
			return "%s去世。" % _name_of(sim, dead_id)
		"adoption":
			var ids_a: Array = ev.get("agent_ids", [])
			if ids_a.size() >= 2:
				return "%s收养了%s。" % [_name_of(sim, int(ids_a[0])), _name_of(sim, int(ids_a[1]))]
			return "一个孩子被收养。"
		"step_parent":
			var ids_s: Array = ev.get("agent_ids", [])
			if ids_s.size() >= 2:
				return "%s成为%s的继亲。" % [_name_of(sim, int(ids_s[0])), _name_of(sim, int(ids_s[1]))]
			return "一个家庭出现继亲关系。"
		"clan_formed":
			var lid := int(data.get("lineage_id", -1))
			var lname := _org_name(sim, "lineage", lid).trim_prefix("世系「").trim_suffix("」")
			var cshort := _org_name(sim, "clan", int(data.get("org_id", -1))).trim_prefix("氏族「").trim_suffix("」")
			return "世系群「%s」的后裔逐渐形成了新的氏族「%s」。" % [lname, cshort]
		"org_split":
			var ot := str(data.get("org_type", ""))
			var new_name := _org_name(sim, ot, int(data.get("org_id", -1)))
			var src_name := _org_name(sim, str(data.get("source_org_type", ot)), int(data.get("source_org_id", -1)))
			var reason := _reason_text(str(data.get("reason", "")))
			return "由于%s，%s发生分裂，形成了%s。" % [reason, src_name, new_name]
		"tribe_formed":
			var tname := _org_name(sim, "tribe", int(data.get("org_id", -1)))
			var cids: Array = data.get("clan_ids", [])
			if cids.size() >= 2:
				return "%s与%s联合形成了%s。" % [_org_name(sim, "clan", int(cids[0])), _org_name(sim, "clan", int(cids[1])), tname]
			return "多个氏族联合形成了%s。" % tname
		"org_merged":
			var src := _org_name(sim, str(data.get("source_org_type", "")), int(data.get("source_org_id", -1)))
			var dst := _org_name(sim, str(data.get("org_type", "")), int(data.get("org_id", -1)))
			return "%s并入%s。" % [src, dst]
		"org_alliance":
			return "%s与%s建立了联盟。" % [_org_name(sim, "clan", int(data.get("clan_a", -1))), _org_name(sim, "clan", int(data.get("clan_b", -1)))]
		"org_absorbed":
			var cname2 := _org_name(sim, "clan", int(data.get("org_id", -1)))
			var aids: Array = data.get("agent_ids", [])
			if aids.size() == 1:
				return "%s加入了%s。" % [_name_of(sim, int(aids[0])), cname2]
			return "%s吸纳了新的成员。" % cname2
		"org_dissolved":
			var ot2 := str(data.get("org_type", ""))
			var oname := _org_name(sim, ot2, int(data.get("org_id", -1)))
			return "%s解体了（原因：%s）。" % [oname, _reason_text(str(data.get("reason", "")))]
		"residence_moved":
			var ra := int(data.get("a", -1))
			var rb := int(data.get("b", -1))
			var moved_ids: Array = data.get("moved_agent_ids", [])
			if rb >= 0:
				var mover_id := int(moved_ids[0]) if not moved_ids.is_empty() else ra
				var primary_id := rb if mover_id == ra else ra
				return "%s婚后迁入%s的住所，开始共同生活。" % [_name_of(sim, mover_id), _name_of(sim, primary_id)]
			if not moved_ids.is_empty():
				return "%s迁入了新的住所。" % _name_of(sim, int(moved_ids[0]))
			return "%s迁居了。" % _name_of(sim, ra)
		"residence_new_house":
			return "%s与%s婚后建立新住所，开始独立生活。" % [_name_of(sim, int(data.get("a", -1))), _name_of(sim, int(data.get("b", -1)))]
		"residence_dual":
			return "%s与%s婚后维持双居，各自保留原有住所。" % [_name_of(sim, int(data.get("a", -1))), _name_of(sim, int(data.get("b", -1)))]
		"residence_capacity_fallback":
			return "%s与%s因住房限制暂未合并住所。" % [_name_of(sim, int(data.get("a", -1))), _name_of(sim, int(data.get("b", -1)))]
		"residence_same_house":
			return "%s与%s婚后继续同住。" % [_name_of(sim, int(data.get("a", -1))), _name_of(sim, int(data.get("b", -1)))]
		"tribe_expanded":
			var tid := int(data.get("tribe_id", data.get("org_id", -1)))
			var tname := _org_name(sim, "tribe", tid)
			var joiner_ids: Array = data.get("clan_ids", [])
			var joiner := ""
			if joiner_ids.size() >= 2:
				joiner = _org_name(sim, "clan", int(joiner_ids[joiner_ids.size() - 1]))
			if joiner == "":
				joiner = _org_name(sim, "clan", int(data.get("clan_b", -1)))
			return "氏族「%s」加入部落「%s」。" % [joiner, tname]
		"clan_institution_changed":
			var cid := int(data.get("clan_id", -1))
			var society := sim.society_system()
			var clan: Clan = society.clans.get(cid, null) if society != null else null
			var old_id := str(data.get("old_institution_id", ""))
			var new_id := str(data.get("institution_id", ""))
			var old_name := old_id
			var new_name := new_id
			if society != null:
				if society.institutions.has(old_id):
					old_name = (society.institutions[old_id] as KinshipInstitution).name
				if society.institutions.has(new_id):
					new_name = (society.institutions[new_id] as KinshipInstitution).name
			return "氏族「%s」的亲属制度由「%s」演变为「%s」。" % [clan.name if clan != null else "氏族 #%d" % cid, old_name, new_name]
	return ""
