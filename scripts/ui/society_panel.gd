class_name SocietyPanel
extends Control
## 氏族与亲属制度观察面板：群体信息、亲属制度（各维度分开）、群体关系、图腾与仪式。
## 仅展示模拟中真实存在的数据；尚未实现的机制明确显示为"尚未建立"，不伪造统计。

signal closed

const REFRESH_INTERVAL_TICKS := 10
const DIMENSIONS := [
	["partnership_system", "伴侣制度"],
	["max_active_partnerships", "活跃伴侣上限"],
	["descent_rule", "继嗣方式"],
	["residence_rule", "婚后居住"],
	["marriage_rule", "婚配规则"],
	["social_parent_rule", "社会亲子规则"],
	["care_rule", "照料规则"],
	["inheritance_rule", "财产继承规则"],
]
const PARTNERSHIP_LABELS := {
	"monogamy": "一夫一妻（一人一段活跃伴侣）",
	"polygamy": "多配偶（允许一人多段活跃伴侣）",
	"polygyny": "一夫多妻（允许一人多段活跃伴侣）",
	"polyandry": "一妻多夫（允许一人多段活跃伴侣）",
	"group_marriage": "群婚（多伴侣共同结伴）",
}
const DESCENT_LABELS := {
	"bilateral": "双系（双边亲属）",
	"patrilineal": "父系继嗣",
	"matrilineal": "母系继嗣",
	"ambilineal": "双可继嗣（可选父系或母系）",
}
const RESIDENCE_LABELS := {
	"virilocal": "从夫居",
	"uxorilocal": "从妻居",
	"neolocal": "独立居住（新居）",
	"ambilocal": "从双方居（可选）",
}
const MARRIAGE_LABELS := {
	"bilateral_open": "双边开放（仅排除近亲）",
	"clan_exogamy": "氏族外婚",
	"clan_endogamy": "氏族内婚",
}
const SOCIAL_PARENT_LABELS := {
	"biological_only": "仅生物学父母",
	"adoption_allowed": "允许收养（社会父母）",
	"step_allowed": "允许继亲（社会父母）",
}
const CARE_LABELS := {
	"parental": "父母承担照料",
	"matrilineal_kin": "母系亲属承担照料",
	"patrilineal_kin": "父系亲属承担照料",
	"communal": "群体共同照料",
}
const INHERITANCE_LABELS := {
	"children": "子女继承",
	"clan": "氏族共有",
	"matrilineal": "母系亲属继承",
	"patrilineal": "父系亲属继承",
	"none": "尚未规定",
}
const RELATION_LABELS := {
	"marriage_exchange": "婚姻交换",
	"mutual_aid": "互助",
	"trade": "贸易",
	"ritual": "仪式",
	"alliance": "政治联盟",
	"conflict": "冲突",
}

var sim: WorldSimulator = null
var current_clan_id: int = -1
var data: Dictionary = {}
var _last_layout_tick: int = -1

var _title: Label
var _clan_button: Button
var _close_button: Button
var _info_label: Label
var _institution_label: Label
var _relations_label: Label
var _totem_label: Label


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = true
	_build_ui()
	visible = false


func _build_ui() -> void:
	_title = Label.new()
	_title.name = "Title"
	_title.text = "氏族与亲属制度"
	_title.position = Vector2(24, 10)
	_title.add_theme_font_size_override("font_size", 30)
	_title.add_theme_color_override("font_color", Color(0.96, 0.86, 0.64))
	add_child(_title)

	_clan_button = Button.new()
	_clan_button.name = "ClanButton"
	_clan_button.text = "切换氏族"
	_clan_button.theme_type_variation = &"HeaderButton"
	_clan_button.position = Vector2(24, 64)
	_clan_button.custom_minimum_size = Vector2(220, 46)
	_clan_button.focus_mode = Control.FOCUS_NONE
	_clan_button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_clan_button.pressed.connect(cycle_clan)
	add_child(_clan_button)

	_close_button = Button.new()
	_close_button.name = "CloseButton"
	_close_button.text = "关闭"
	_close_button.theme_type_variation = &"HeaderButton"
	_close_button.position = Vector2(256, 64)
	_close_button.custom_minimum_size = Vector2(96, 46)
	_close_button.focus_mode = Control.FOCUS_NONE
	_close_button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_close_button.pressed.connect(close)
	add_child(_close_button)

	_info_label = _make_section_label("InfoLabel", Vector2(26, 128), Vector2(590, 300))
	_institution_label = _make_section_label("InstitutionLabel", Vector2(638, 128), Vector2(616, 316))
	_relations_label = _make_section_label("RelationsLabel", Vector2(26, 438), Vector2(590, 140))
	_totem_label = _make_section_label("TotemLabel", Vector2(638, 454), Vector2(616, 130))


func _make_section_label(node_name: String, pos: Vector2, sz: Vector2) -> Label:
	var label := Label.new()
	label.name = node_name
	label.position = pos
	label.size = sz
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.clip_text = true
	label.add_theme_font_size_override("font_size", 16)
	label.add_theme_color_override("font_color", Color(0.95, 0.92, 0.85))
	label.add_theme_constant_override("line_spacing", 4)
	add_child(label)
	return label


func open(simulator: WorldSimulator, clan_id: int = -1) -> void:
	sim = simulator
	current_clan_id = clan_id
	if sim != null:
		var society := sim.society_system()
		if not society.clans.has(current_clan_id):
			var ids: Array = society.clans.keys()
			ids.sort()
			current_clan_id = int(ids[0]) if not ids.is_empty() else -1
	visible = true
	refresh()


func close() -> void:
	visible = false
	closed.emit()


func maybe_refresh(simulator: WorldSimulator) -> void:
	if not visible or simulator == null:
		return
	if sim != simulator:
		sim = simulator
		refresh()
		return
	if simulator.tick - _last_layout_tick >= REFRESH_INTERVAL_TICKS:
		refresh()


func cycle_clan() -> void:
	if sim == null:
		return
	var ids: Array = sim.society_system().clans.keys()
	ids.sort()
	if ids.is_empty():
		return
	var idx := ids.find(current_clan_id)
	current_clan_id = int(ids[(idx + 1) % ids.size()])
	refresh()


func refresh() -> void:
	if sim == null or current_clan_id < 0:
		data = {}
		_info_label.text = "尚无氏族数据"
		_institution_label.text = ""
		_relations_label.text = ""
		_totem_label.text = ""
		queue_redraw()
		return
	data = build_panel_data(sim, current_clan_id)
	_last_layout_tick = sim.tick
	_render_data()
	queue_redraw()


func _render_data() -> void:
	var d: Dictionary = data
	var clan: Dictionary = d.get("clan", {})
	var inst: Dictionary = d.get("institution", {})
	var rel: Dictionary = d.get("relations", {})
	var totem: Dictionary = d.get("totem", {})
	_clan_button.text = "氏族：%s" % str(clan.get("name", "无"))
	var settlement_text := "、".join(d.get("settlements", [])) if not (d.get("settlements", []) as Array).is_empty() else "尚未建立"
	var granaries: Dictionary = d.get("granaries", {})
	var farms: Dictionary = d.get("farms", {})
	var facility_info: Dictionary = d.get("facilities", {})
	var facility_names: Array = facility_info.get("names", [])
	var facility_text := "、".join(facility_names) if not facility_names.is_empty() else "尚未建立"
	_info_label.text = "【群体信息】\n氏族：%s · 所属部落：%s\n当前人口：%d（登记成员 %d）· 存续 %d 年（建立于第 %d 年）\n所属聚落：%s · 图腾：%s\n粮仓：%d 座 · 存粮 %.1f · 农田：%d 块（累计收获 %.1f）\n设施：%s\n历史事件：%s" % [
		str(clan.get("name", "无")), str(clan.get("tribe_name", "无部落")),
		int(clan.get("population", 0)), int(clan.get("total_members", 0)),
		int(clan.get("age_years", 0)), int(clan.get("founded_year", 0)),
		settlement_text, str(totem.get("name", "无")),
		int(granaries.get("count", 0)), float(granaries.get("stored_food", 0.0)),
		int(farms.get("count", 0)), float(farms.get("harvested", 0.0)),
		facility_text,
		"；".join(d.get("history", [])) if not (d.get("history", []) as Array).is_empty() else "暂无记录",
	]
	var inst_lines: Array[String] = ["【亲属制度】%s" % str(inst.get("name", ""))]
	for item in DIMENSIONS:
		var key := str(item[0])
		inst_lines.append("%s：%s" % [str(item[1]), _dimension_text(key, inst.get(key, ""))])
	_institution_label.text = "\n".join(inst_lines)
	var marriage_text := "无"
	var marriage_list: Array = rel.get("marriage", [])
	if not marriage_list.is_empty():
		var parts: Array[String] = []
		for m in marriage_list:
			parts.append("%s（%d 段）" % [str((m as Dictionary).get("clan_name", "")), int((m as Dictionary).get("count", 0))])
		marriage_text = "、".join(parts)
	var other_lines: Array[String] = []
	var other: Dictionary = rel.get("other", {})
	for rtype in IntergroupRelation.ALL_TYPES:
		if rtype == IntergroupRelation.TYPE_MARRIAGE_EXCHANGE:
			continue
		var label := str(RELATION_LABELS.get(rtype, rtype))
		var count := int(other.get(rtype, 0))
		other_lines.append("%s：%s" % [label, ("%d 项" % count) if count > 0 else "尚未建立"])
	_relations_label.text = "【群体关系】\n婚姻联系（由跨氏族伴侣关系派生）：%s\n%s" % [marriage_text, " · ".join(other_lines)]
	var totem_text := "无图腾"
	if not totem.is_empty():
		var taboos: Array = totem.get("taboos", [])
		totem_text = "%s（%s）· 象征：%s · 禁忌：%s" % [
			str(totem.get("name", "")), str(totem.get("category", "")),
			str(totem.get("symbolic_meaning", "")),
			"、".join(taboos) if not taboos.is_empty() else "无",
		]
	_totem_label.text = "【图腾与仪式】\n图腾：%s\n仪式：尚未建立（后续阶段）· 参与者：无" % totem_text


func _dimension_text(key: String, value: Variant) -> String:
	if key == "max_active_partnerships":
		return "%d 段" % int(value)
	var s := str(value)
	match key:
		"partnership_system":
			return str(PARTNERSHIP_LABELS.get(s, s))
		"descent_rule":
			return str(DESCENT_LABELS.get(s, s))
		"residence_rule":
			return str(RESIDENCE_LABELS.get(s, s))
		"marriage_rule":
			return str(MARRIAGE_LABELS.get(s, s))
		"social_parent_rule":
			return str(SOCIAL_PARENT_LABELS.get(s, s))
		"care_rule":
			return str(CARE_LABELS.get(s, s))
		"inheritance_rule":
			return str(INHERITANCE_LABELS.get(s, s))
	return s


## 构建面板数据（供显示与测试使用；只读模拟状态，不修改世界）。
func build_panel_data(simulator: WorldSimulator, clan_id: int) -> Dictionary:
	var society := simulator.society_system()
	var clan: Clan = society.clans.get(clan_id, null)
	if clan == null:
		return {}
	var tribe := society.tribe_of_clan(clan_id)
	var inst := society.institution_for_clan(clan_id)
	var totem: Totem = society.totems.get(clan.totem_id, null)
	var tps := maxi(simulator.ticks_per_year(), 1)
	var settlements: Array = []
	for s_v in society.settlements_of_clan(clan_id, simulator.agents, simulator.house_system()):
		settlements.append((s_v as Settlement).name)
	var history_texts: Array = []
	var events: Array = simulator.history.events_for_clan(clan_id)
	var start := maxi(events.size() - 4, 0)
	for i in range(start, events.size()):
		var ev: Dictionary = events[i]
		history_texts.append("第 %d 年：%s" % [int(ev.get("year", 0)), str(ev.get("text", ""))])
	var marriage_links: Dictionary = society.cross_clan_marriage_links(simulator.genealogy, simulator.agents).get(clan_id, {})
	var marriage_list: Array = []
	var link_ids: Array = marriage_links.keys()
	link_ids.sort()
	for other_id in link_ids:
		var other_clan: Clan = society.clans.get(int(other_id), null)
		marriage_list.append({"clan_id": int(other_id), "clan_name": other_clan.name if other_clan != null else "未知", "count": int(marriage_links[other_id])})
	var other_counts: Dictionary = {}
	for rtype in IntergroupRelation.ALL_TYPES:
		other_counts[rtype] = 0
	for rel_v in society.relations_of_clan(clan_id):
		var r: IntergroupRelation = rel_v
		if r.type == IntergroupRelation.TYPE_MARRIAGE_EXCHANGE:
			continue
		if other_counts.has(r.type):
			other_counts[r.type] = int(other_counts[r.type]) + r.count
	var totem_data: Dictionary = {}
	if totem != null:
		totem_data = {
			"id": totem.id,
			"name": totem.name,
			"category": totem.category,
			"symbolic_meaning": totem.symbolic_meaning,
			"taboos": totem.taboos.duplicate(),
		}
	var inst_data: Dictionary = {
		"id": inst.id if inst != null else "",
		"name": inst.name if inst != null else "",
		"partnership_system": inst.partnership_system if inst != null else "",
		"max_active_partnerships": inst.max_active_partnerships if inst != null else 1,
		"descent_rule": inst.descent_rule if inst != null else "",
		"residence_rule": inst.residence_rule if inst != null else "",
		"marriage_rule": inst.marriage_rule if inst != null else "",
		"social_parent_rule": inst.social_parent_rule if inst != null else "",
		"care_rule": inst.care_rule if inst != null else "",
		"inheritance_rule": inst.inheritance_rule if inst != null else "",
	}
	var granary_count := 0
	var granary_food := 0.0
	if simulator.granary_system() != null:
		for g_v in simulator.granary_system().granaries_owned_by_clan(clan_id):
			var g: Granary = g_v
			if g.is_complete():
				granary_count += 1
				granary_food += g.stored_food
	var farm_count := 0
	var farm_harvested := 0.0
	if simulator.farm_system() != null:
		for f_v in simulator.farm_system().farms_owned_by_clan(clan_id):
			var f: Farm = f_v
			farm_count += 1
			farm_harvested += f.total_harvested
	var facility_names: Array = []
	if simulator.facility_system() != null:
		for fac_v in simulator.facility_system().facilities_owned_by_clan(clan_id):
			var fac: Facility = fac_v
			if fac.is_complete():
				facility_names.append(fac.type_name())
	return {
		"granaries": {"count": granary_count, "stored_food": granary_food},
		"farms": {"count": farm_count, "harvested": farm_harvested},
		"facilities": {"names": facility_names},
		"clan": {
			"id": clan.id,
			"name": clan.name,
			"tribe_id": clan.tribe_id,
			"tribe_name": tribe.name if tribe != null else "无部落",
			"population": society.clan_population(clan_id, simulator.agents),
			"total_members": clan.member_ids.size(),
			"founded_tick": clan.created_tick,
			"founded_year": clan.created_tick / tps,
			"age_years": maxi(simulator.tick - clan.created_tick, 0) / tps,
		},
		"institution": inst_data,
		"relations": {"marriage": marriage_list, "other": other_counts},
		"totem": totem_data,
		"settlements": settlements,
		"history": history_texts,
		"rituals": [],
	}


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.07, 0.06, 0.05, 1.0))
	if size.y > 500.0:
		# 横屏双栏分区卡片，帮助阅读
		var cards := [
			[Rect2(16, 118, 610, 318), Color(0.14, 0.12, 0.1, 0.92)],
			[Rect2(628, 118, 636, 336), Color(0.125, 0.11, 0.095, 0.92)],
			[Rect2(16, 438, 610, 148), Color(0.14, 0.12, 0.1, 0.92)],
			[Rect2(628, 454, 636, 138), Color(0.125, 0.11, 0.095, 0.92)],
		]
		for card in cards:
			draw_rect(card[0], card[1], true)
			draw_rect(card[0], Color(0.42, 0.35, 0.24, 0.55), false, 1.0)
