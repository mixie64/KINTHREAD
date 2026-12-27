class_name GodHandPanel
extends Control
## 「上帝之手」干预面板：世界 / 生命 / 关系 / 制度 / 社会 五类干预。
## 玩家负责创造条件，世界负责产生历史：每次干预都展示对象、内容与预期影响，
## 执行后写入世界历史并在面板底部回显；不保证结果，后续演化仍由模拟系统决定。

signal closed

const REFRESH_INTERVAL_TICKS := 10
const ADULT_AGE := 16.0

const CATEGORIES := [
	["world", "世界"],
	["life", "生命"],
	["relation", "关系"],
	["institution", "制度"],
	["society", "社会"],
]

const REGION_OPTIONS := [
	["center", "中央"],
	["north", "北方"],
	["south", "南方"],
	["west", "西方"],
	["east", "东方"],
]

const ACTIONS := [
	{
		"id": "adjust_resources",
		"category": "world",
		"label": "资源丰歉",
		"desc": "调整全图食物或木材的丰沛程度，改变人口生存与群体竞争的条件。",
		"effect": "预期影响：资源条件改变后，人口增长、迁徙与群体竞争会随之变化；具体后果由世界自行演化。",
		"fields": [
			{"key": "kind", "label": "干预对象", "type": "choice", "default": "food", "options": [["food", "全图食物"], ["wood", "全图木材"]]},
			{"key": "ratio", "label": "干预内容", "type": "choice", "default": "0.5", "options": [["1.0", "丰沛"], ["0.5", "平常"], ["0.15", "枯竭"]]},
		],
	},
	{
		"id": "create_agent",
		"category": "life",
		"label": "创造人物",
		"desc": "创造一个指定姓名、性别、年龄与氏族归属的新个体；选择「无氏族」则作为外来者出现。",
		"effect": "预期影响：增加人口，并带来新的亲属关系可能。你不能决定他未来的伴侣与子女，后续关系留给世界。",
		"fields": [
			{"key": "name", "label": "姓名", "type": "text", "placeholder": "留空则按氏族自动取名"},
			{"key": "sex", "label": "性别", "type": "choice", "default": "female", "options": [["female", "女性"], ["male", "男性"]]},
			{"key": "age", "label": "年龄", "type": "choice", "default": "20", "options": [["8", "孩童 8 岁"], ["20", "青年 20 岁"], ["30", "成年 30 岁"], ["55", "长者 55 岁"]]},
			{"key": "clan", "label": "氏族", "type": "clan_optional"},
		],
	},
	{
		"id": "arrange_meeting",
		"category": "relation",
		"label": "安排相遇",
		"desc": "让两个人相遇，提高彼此熟悉的机会。",
		"effect": "预期影响：两人熟悉度提升，但能否走近仍取决于年龄、现有伴侣、亲属禁忌与社会规则。",
		"fields": [
			{"key": "a", "label": "干预对象一", "type": "agent", "filter": "any"},
			{"key": "b", "label": "干预对象二", "type": "agent", "filter": "any", "default_index": 1},
		],
	},
	{
		"id": "form_partnership",
		"category": "relation",
		"label": "促成伴侣关系",
		"desc": "直接促成两个人成为伴侣，并安排婚后居住。",
		"effect": "预期影响：两人建立伴侣关系，可能改变氏族归属与后代继嗣；已有的亲属关系事实保留。",
		"fields": [
			{"key": "a", "label": "干预对象一", "type": "agent", "filter": "adult"},
			{"key": "b", "label": "干预对象二", "type": "agent", "filter": "adult", "default_index": 1},
		],
	},
	{
		"id": "adopt",
		"category": "relation",
		"label": "促成收养",
		"desc": "促成一位成年人收养一个未成年人。",
		"effect": "预期影响：建立社会亲子关系，孩子成长中的照料与归属可能随之改变。",
		"fields": [
			{"key": "parent", "label": "收养人", "type": "agent", "filter": "adult"},
			{"key": "child", "label": "被收养人", "type": "agent", "filter": "minor"},
		],
	},
	{
		"id": "end_partnership",
		"category": "relation",
		"label": "解除伴侣关系",
		"desc": "解除两个人之间现有的伴侣关系。",
		"effect": "预期影响：伴侣关系结束，既有的子女与亲属关系事实保留。",
		"fields": [
			{"key": "a", "label": "干预对象一", "type": "agent", "filter": "any"},
			{"key": "b", "label": "干预对象二", "type": "agent", "filter": "any", "default_index": 1},
		],
	},
	{
		"id": "set_marriage_forms",
		"category": "institution",
		"label": "婚姻形式",
		"desc": "调整整个世界允许的婚姻形式。",
		"effect": "预期影响：改变之后形成的伴侣关系与生育结构；已经形成的亲属关系不会被重新计算。",
		"fields": [
			{"key": "forms", "label": "干预内容", "type": "choice", "default": "monogamy", "options": [["monogamy", "一夫一妻"], ["polygyny", "一夫多妻"], ["polyandry", "一妻多夫"], ["mixed", "多偶并存"]]},
		],
	},
	{
		"id": "set_clan_marriage_rule",
		"category": "institution",
		"label": "婚配规则",
		"desc": "为某个氏族制定婚配范围规则。",
		"effect": "预期影响：之后该氏族成员寻找伴侣时受此规则约束；现有婚姻保持不变。",
		"fields": [
			{"key": "clan", "label": "干预对象", "type": "clan"},
			{"key": "rule", "label": "干预内容", "type": "choice", "default": "bilateral_open", "options": [["bilateral_open", "双边开放"], ["clan_exogamy", "氏族外婚"], ["clan_endogamy", "氏族内婚"]]},
		],
	},
	{
		"id": "set_clan_descent_rule",
		"category": "institution",
		"label": "继嗣规则",
		"desc": "调整某个氏族的继嗣规则。",
		"effect": "预期影响：改变之后出生后代的氏族与世系归属；已有成员的归属不被重新计算。",
		"fields": [
			{"key": "clan", "label": "干预对象", "type": "clan"},
			{"key": "rule", "label": "干预内容", "type": "choice", "default": "bilateral", "options": [["bilateral", "双系"], ["patrilineal", "父系"], ["matrilineal", "母系"], ["ambilineal", "双可继嗣"]]},
		],
	},
	{
		"id": "migrate_clan",
		"category": "society",
		"label": "氏族迁徙",
		"desc": "指定一个氏族迁往地图的另一片区域。",
		"effect": "预期影响：改变空间分布、住所与交往机会，可能带来新的婚姻联系或群体分化。",
		"fields": [
			{"key": "org", "label": "干预对象", "type": "clan"},
			{"key": "region", "label": "迁往区域", "type": "choice", "default": "center", "options": REGION_OPTIONS},
		],
	},
	{
		"id": "migrate_tribe",
		"category": "society",
		"label": "部落迁徙",
		"desc": "指定一个部落迁往地图的另一片区域。",
		"effect": "预期影响：改变空间分布、住所与交往机会，可能带来新的婚姻联系或群体分化。",
		"fields": [
			{"key": "org", "label": "干预对象", "type": "tribe"},
			{"key": "region", "label": "迁往区域", "type": "choice", "default": "center", "options": REGION_OPTIONS},
		],
	},
	{
		"id": "split_clan",
		"category": "society",
		"label": "氏族分裂",
		"desc": "让一个氏族分裂成两个新氏族（约半数较年轻的成员分出）。",
		"effect": "预期影响：形成新的组织与身份认同；共同的祖先记忆仍可能延续，两个群体将逐渐走上不同的道路。",
		"fields": [
			{"key": "org", "label": "干预对象", "type": "clan"},
		],
	},
	{
		"id": "unite_clans",
		"category": "society",
		"label": "氏族联合",
		"desc": "促成两个氏族联合成一个部落。",
		"effect": "预期影响：改变组织规模与群体关系，新部落需要处理各自的传统与成员关系。",
		"fields": [
			{"key": "a", "label": "氏族一", "type": "clan"},
			{"key": "b", "label": "氏族二", "type": "clan", "default_index": 1},
		],
	},
	{
		"id": "form_alliance",
		"category": "society",
		"label": "群体联盟",
		"desc": "促成两个氏族结为联盟。",
		"effect": "预期影响：两个群体建立合作关系，改变群体间关系与互助机会。",
		"fields": [
			{"key": "a", "label": "氏族一", "type": "clan"},
			{"key": "b", "label": "氏族二", "type": "clan", "default_index": 1},
		],
	},
]

var sim: WorldSimulator = null
var current_category: String = "world"
var _current_action: Dictionary = {}
var _values: Dictionary = {}
var _indices: Dictionary = {}
var _option_lists: Dictionary = {}
var _choice_rows: Dictionary = {}
var _selector_labels: Dictionary = {}
var _last_refresh_tick: int = -1

var _tab_buttons: Dictionary = {}
var _action_buttons: Dictionary = {}
var _action_list: VBoxContainer = null
var _detail_title: Label = null
var _desc_label: Label = null
var _fields_box: VBoxContainer = null
var _effect_label: Label = null
var _execute_button: Button = null
var _feedback_label: Label = null
var _history_label: Label = null


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = true
	_build_ui()
	visible = false


func _build_ui() -> void:
	var title := Label.new()
	title.name = "Title"
	title.text = "上帝之手"
	title.position = Vector2(24, 10)
	title.add_theme_font_size_override("font_size", 30)
	title.add_theme_color_override("font_color", Color(0.96, 0.86, 0.64))
	add_child(title)

	var subtitle := Label.new()
	subtitle.name = "Subtitle"
	subtitle.text = "玩家负责创造条件，世界负责产生历史。"
	subtitle.position = Vector2(24, 52)
	subtitle.add_theme_font_size_override("font_size", 14)
	subtitle.add_theme_color_override("font_color", Color(0.78, 0.72, 0.6))
	add_child(subtitle)

	var close_button := Button.new()
	close_button.name = "CloseButton"
	close_button.text = "关闭"
	close_button.theme_type_variation = &"HeaderButton"
	close_button.position = Vector2(1148, 18)
	close_button.custom_minimum_size = Vector2(108, 40)
	close_button.focus_mode = Control.FOCUS_NONE
	close_button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	close_button.add_theme_font_size_override("font_size", 16)
	close_button.pressed.connect(close)
	add_child(close_button)

	# 五类干预标签页
	var tab_x := 24.0
	for cat_v in CATEGORIES:
		var cat: Array = cat_v
		var b := Button.new()
		b.name = "Tab_%s" % str(cat[0])
		b.text = str(cat[1])
		b.theme_type_variation = &"HeaderButton"
		b.position = Vector2(tab_x, 84)
		b.custom_minimum_size = Vector2(104, 38)
		b.focus_mode = Control.FOCUS_NONE
		b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		b.add_theme_font_size_override("font_size", 16)
		b.pressed.connect(_on_tab_pressed.bind(str(cat[0])))
		add_child(b)
		_tab_buttons[str(cat[0])] = b
		tab_x += 112.0

	# 左栏：当前分类的干预动作列表
	_action_list = VBoxContainer.new()
	_action_list.name = "ActionList"
	_action_list.position = Vector2(30, 156)
	_action_list.size = Vector2(272, 520)
	_action_list.add_theme_constant_override("separation", 8)
	add_child(_action_list)

	# 右栏：动作详情
	_detail_title = Label.new()
	_detail_title.name = "DetailTitle"
	_detail_title.position = Vector2(352, 150)
	_detail_title.size = Vector2(892, 34)
	_detail_title.add_theme_font_size_override("font_size", 24)
	_detail_title.add_theme_color_override("font_color", Color(0.96, 0.86, 0.64))
	add_child(_detail_title)

	_desc_label = Label.new()
	_desc_label.name = "DescLabel"
	_desc_label.position = Vector2(352, 188)
	_desc_label.size = Vector2(892, 44)
	_desc_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_desc_label.add_theme_font_size_override("font_size", 15)
	_desc_label.add_theme_color_override("font_color", Color(0.9, 0.88, 0.82))
	add_child(_desc_label)

	_fields_box = VBoxContainer.new()
	_fields_box.name = "FieldsBox"
	_fields_box.position = Vector2(352, 240)
	_fields_box.size = Vector2(892, 200)
	_fields_box.add_theme_constant_override("separation", 8)
	add_child(_fields_box)

	_effect_label = Label.new()
	_effect_label.name = "EffectLabel"
	_effect_label.position = Vector2(352, 446)
	_effect_label.size = Vector2(892, 70)
	_effect_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_effect_label.add_theme_font_size_override("font_size", 15)
	_effect_label.add_theme_color_override("font_color", Color(0.93, 0.82, 0.62))
	add_child(_effect_label)

	_execute_button = Button.new()
	_execute_button.name = "ExecuteButton"
	_execute_button.text = "执行干预"
	_execute_button.theme_type_variation = &"HeaderButton"
	_execute_button.position = Vector2(352, 550)
	_execute_button.custom_minimum_size = Vector2(210, 46)
	_execute_button.focus_mode = Control.FOCUS_NONE
	_execute_button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_execute_button.add_theme_font_size_override("font_size", 17)
	_execute_button.pressed.connect(_on_execute_pressed)
	add_child(_execute_button)

	_feedback_label = Label.new()
	_feedback_label.name = "FeedbackLabel"
	_feedback_label.position = Vector2(586, 556)
	_feedback_label.size = Vector2(658, 50)
	_feedback_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_feedback_label.add_theme_font_size_override("font_size", 15)
	_feedback_label.add_theme_color_override("font_color", Color(0.8, 0.78, 0.7))
	add_child(_feedback_label)

	_history_label = Label.new()
	_history_label.name = "HistoryLabel"
	_history_label.position = Vector2(352, 618)
	_history_label.size = Vector2(892, 78)
	_history_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_history_label.add_theme_font_size_override("font_size", 13)
	_history_label.add_theme_color_override("font_color", Color(0.72, 0.68, 0.6))
	add_child(_history_label)


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.07, 0.06, 0.05, 1.0))
	if size.y > 500.0:
		var cards := [
			[Rect2(16, 136, 300, 568), Color(0.14, 0.12, 0.1, 0.92)],
			[Rect2(332, 136, 932, 568), Color(0.125, 0.11, 0.095, 0.92)],
		]
		for card in cards:
			draw_rect(card[0], card[1], true)
			draw_rect(card[0], Color(0.42, 0.35, 0.24, 0.55), false, 1.0)
		draw_line(Vector2(352, 606), Vector2(1244, 606), Color(0.42, 0.35, 0.24, 0.45), 1.0)


func open(simulator: WorldSimulator) -> void:
	sim = simulator
	visible = true
	_feedback_label.text = ""
	_select_category(current_category if current_category != "" else "world")
	_refresh_history()


func close() -> void:
	visible = false
	closed.emit()


func maybe_refresh(simulator: WorldSimulator) -> void:
	if not visible or simulator == null:
		return
	if sim != simulator:
		sim = simulator
		_refresh_history()
		return
	if simulator.tick - _last_refresh_tick >= REFRESH_INTERVAL_TICKS:
		_refresh_history()


func _on_tab_pressed(category: String) -> void:
	_select_category(category)


func _select_category(category: String) -> void:
	current_category = category
	for cat_v in CATEGORIES:
		var cat: Array = cat_v
		var key := str(cat[0])
		var b: Button = _tab_buttons.get(key, null)
		if b != null:
			var selected := key == category
			b.text = ("● " if selected else "") + str(cat[1])
			b.modulate = Color(1, 1, 1) if selected else Color(0.76, 0.76, 0.76)
	for child in _action_list.get_children():
		_action_list.remove_child(child)
		child.queue_free()
	_action_buttons = {}
	var first: Dictionary = {}
	for action_v in ACTIONS:
		var action: Dictionary = action_v
		if str(action.get("category", "")) != category:
			continue
		if first.is_empty():
			first = action
		var b := Button.new()
		b.name = "Action_%s" % str(action.get("id", ""))
		b.text = str(action.get("label", ""))
		b.theme_type_variation = &"HeaderButton"
		b.custom_minimum_size = Vector2(272, 44)
		b.focus_mode = Control.FOCUS_NONE
		b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		b.add_theme_font_size_override("font_size", 16)
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.set_meta("label", str(action.get("label", "")))
		b.pressed.connect(_select_action.bind(action))
		_action_list.add_child(b)
		_action_buttons[str(action.get("id", ""))] = b
	if not first.is_empty():
		_select_action(first)


func _select_action(action: Dictionary) -> void:
	_current_action = action
	_detail_title.text = str(action.get("label", ""))
	_desc_label.text = str(action.get("desc", ""))
	_effect_label.text = str(action.get("effect", ""))
	_feedback_label.text = ""
	var current_id := str(action.get("id", ""))
	for aid_v in _action_buttons.keys():
		var b: Button = _action_buttons[aid_v]
		var act_label := str(action.get("label", ""))
		if str(aid_v) == current_id:
			b.text = "● " + str(b.get_meta("label", act_label))
			b.modulate = Color(1, 1, 1)
		else:
			b.text = str(b.get_meta("label", b.text))
			b.modulate = Color(0.8, 0.8, 0.8)
	for child in _fields_box.get_children():
		_fields_box.remove_child(child)
		child.queue_free()
	_build_option_lists(action)
	for field_v in action.get("fields", []):
		_fields_box.add_child(_build_field_row(field_v as Dictionary))
	_layout_detail()


func _build_option_lists(action: Dictionary) -> void:
	_option_lists = {}
	_indices = {}
	_values = {}
	_choice_rows = {}
	_selector_labels = {}
	for field_v in action.get("fields", []):
		var field: Dictionary = field_v
		var key := str(field.get("key", ""))
		var ftype := str(field.get("type", "choice"))
		if ftype == "choice":
			var opts: Array = field.get("options", [])
			var def_val := str(field.get("default", ""))
			if def_val == "" and not opts.is_empty():
				def_val = str((opts[0] as Array)[0])
			_values[key] = def_val
		elif ftype == "text":
			_values[key] = ""
		else:
			var selector_opts := _selector_options(ftype, field)
			_option_lists[key] = selector_opts
			var idx := clampi(int(field.get("default_index", 0)), 0, maxi(selector_opts.size() - 1, 0))
			_indices[key] = idx
			if not selector_opts.is_empty():
				_values[key] = int((selector_opts[idx] as Dictionary)["id"])


func _selector_options(ftype: String, field: Dictionary) -> Array:
	var out: Array = []
	if sim == null:
		return out
	match ftype:
		"agent":
			var filter := str(field.get("filter", "any"))
			var list: Array = sim.active_agents().duplicate()
			list.sort_custom(func(a: Agent, b: Agent) -> bool: return a.id < b.id)
			for agent_v in list:
				var a: Agent = agent_v
				if filter == "adult" and a.age < ADULT_AGE:
					continue
				if filter == "minor" and a.age >= ADULT_AGE:
					continue
				out.append({"id": a.id, "label": "%s（%d 岁）" % [a.display_name(), int(a.age)]})
		"clan", "clan_optional":
			var society := sim.society_system()
			if society != null:
				var ids: Array = society.clans.keys()
				ids.sort()
				for cid_v in ids:
					var c: Clan = society.clans.get(int(cid_v), null)
					if c == null or not c.is_active():
						continue
					out.append({"id": c.id, "label": "%s（%d 人）" % [c.name, society.clan_population(c.id, sim.agents)]})
			if ftype == "clan_optional":
				out.append({"id": -1, "label": "无氏族（外来者）"})
		"tribe":
			var society2 := sim.society_system()
			if society2 != null:
				var tids: Array = society2.tribes.keys()
				tids.sort()
				for tid_v in tids:
					var t: Tribe = society2.tribes.get(int(tid_v), null)
					if t != null and t.is_active():
						out.append({"id": t.id, "label": t.name})
	return out


func _build_field_row(field: Dictionary) -> Control:
	var key := str(field.get("key", ""))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	var lbl := Label.new()
	lbl.text = str(field.get("label", ""))
	lbl.custom_minimum_size = Vector2(92, 0)
	lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	lbl.add_theme_font_size_override("font_size", 15)
	lbl.add_theme_color_override("font_color", Color(0.82, 0.76, 0.64))
	row.add_child(lbl)
	var ftype := str(field.get("type", "choice"))
	match ftype:
		"choice":
			_build_choice_field(row, key, field.get("options", []))
		"text":
			var edit := LineEdit.new()
			edit.name = "Field_%s" % key
			edit.placeholder_text = str(field.get("placeholder", "留空则自动取名"))
			edit.custom_minimum_size = Vector2(340, 38)
			edit.max_length = 12
			edit.text = str(_values.get(key, ""))
			edit.text_changed.connect(_on_text_changed.bind(key))
			row.add_child(edit)
		_:
			_build_selector_field(row, key, ftype)
	return row


func _on_text_changed(new_text: String, key: String) -> void:
	_values[key] = new_text


func _build_choice_field(row: HBoxContainer, key: String, options: Array) -> void:
	var entries: Array = []
	for opt_v in options:
		var opt: Array = opt_v
		var val := str(opt[0])
		var b := Button.new()
		b.theme_type_variation = &"HeaderButton"
		b.focus_mode = Control.FOCUS_NONE
		b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		b.custom_minimum_size = Vector2(120, 38)
		b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		b.add_theme_font_size_override("font_size", 15)
		b.pressed.connect(_on_choice_pressed.bind(key, val))
		row.add_child(b)
		entries.append({"value": val, "label": str(opt[1]), "button": b})
	_choice_rows[key] = entries
	_refresh_choice_row(key)


func _on_choice_pressed(key: String, value: String) -> void:
	_values[key] = value
	_refresh_choice_row(key)


func _refresh_choice_row(key: String) -> void:
	var entries: Array = _choice_rows.get(key, [])
	var cur := str(_values.get(key, ""))
	for entry_v in entries:
		var entry: Dictionary = entry_v
		var b: Button = entry["button"]
		var selected := str(entry["value"]) == cur
		b.text = ("● " if selected else "") + str(entry["label"])
		b.modulate = Color(1, 1, 1) if selected else Color(0.78, 0.78, 0.78)


func _build_selector_field(row: HBoxContainer, key: String, ftype: String) -> void:
	var opts: Array = _option_lists.get(key, [])
	if opts.is_empty():
		var empty_lbl := Label.new()
		empty_lbl.text = "（暂无可选对象）"
		empty_lbl.add_theme_font_size_override("font_size", 15)
		empty_lbl.add_theme_color_override("font_color", Color(0.72, 0.66, 0.56))
		row.add_child(empty_lbl)
		return
	var prev := _make_step_button("◀", key, -1)
	row.add_child(prev)
	var value_lbl := Label.new()
	value_lbl.custom_minimum_size = Vector2(330, 0)
	value_lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	value_lbl.clip_text = true
	value_lbl.add_theme_font_size_override("font_size", 15)
	value_lbl.add_theme_color_override("font_color", Color(0.95, 0.92, 0.85))
	row.add_child(value_lbl)
	_selector_labels[key] = value_lbl
	var next := _make_step_button("▶", key, 1)
	row.add_child(next)
	_refresh_selector(key)


func _make_step_button(text: String, key: String, step: int) -> Button:
	var b := Button.new()
	b.text = text
	b.theme_type_variation = &"HeaderButton"
	b.focus_mode = Control.FOCUS_NONE
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.custom_minimum_size = Vector2(40, 38)
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	b.add_theme_font_size_override("font_size", 14)
	b.pressed.connect(_cycle_selector.bind(key, step))
	return b


func _cycle_selector(key: String, step: int) -> void:
	var opts: Array = _option_lists.get(key, [])
	if opts.is_empty():
		return
	var idx := posmod(int(_indices.get(key, 0)) + step, opts.size())
	_indices[key] = idx
	_values[key] = int((opts[idx] as Dictionary)["id"])
	_refresh_selector(key)


func _refresh_selector(key: String) -> void:
	var opts: Array = _option_lists.get(key, [])
	var lbl: Label = _selector_labels.get(key, null)
	if lbl == null or opts.is_empty():
		return
	var idx := clampi(int(_indices.get(key, 0)), 0, opts.size() - 1)
	lbl.text = str((opts[idx] as Dictionary)["label"])


func _on_execute_pressed() -> void:
	if sim == null or _current_action.is_empty():
		return
	var action_id := str(_current_action.get("id", ""))
	var cmd := _build_command(action_id)
	if cmd.is_empty():
		return
	var result: Dictionary = sim.execute_command(cmd)
	if bool(result.get("ok", false)):
		_feedback_label.add_theme_color_override("font_color", Color(0.72, 0.9, 0.66))
		_feedback_label.text = "干预已生效：%s" % _summarize_result(action_id, result)
		_refresh_history()
		_refresh_fields_after_execute()
	else:
		_feedback_label.add_theme_color_override("font_color", Color(0.95, 0.6, 0.55))
		_feedback_label.text = "干预未生效：%s" % str(result.get("error", "未知原因"))


## 执行成功后刷新可选对象（新人物、新氏族等），保留当前动作与反馈文字。
func _refresh_fields_after_execute() -> void:
	for child in _fields_box.get_children():
		_fields_box.remove_child(child)
		child.queue_free()
	_build_option_lists(_current_action)
	for field_v in _current_action.get("fields", []):
		_fields_box.add_child(_build_field_row(field_v as Dictionary))
	_layout_detail()


## 按当前字段行数动态排布「预期影响」，避免表单较高时与说明文字重叠。
func _layout_detail() -> void:
	var total := 0.0
	for child in _fields_box.get_children():
		var c := child as Control
		if c != null:
			total += c.get_combined_minimum_size().y + 8.0
	_fields_box.size = Vector2(892, total)
	var effect_y := clampf(_fields_box.position.y + total + 6.0, 446.0, 500.0)
	_effect_label.position.y = effect_y


func _build_command(action_id: String) -> Dictionary:
	match action_id:
		"adjust_resources":
			return {"action": "adjust_resources", "kind": str(_values.get("kind", "food")), "ratio": float(str(_values.get("ratio", "0.5")))}
		"create_agent":
			return {"action": "create_agent", "name": str(_values.get("name", "")), "sex": str(_values.get("sex", "female")), "age": float(str(_values.get("age", "20"))), "clan_id": int(_values.get("clan", -1))}
		"arrange_meeting":
			return {"action": "arrange_meeting", "a": int(_values.get("a", -1)), "b": int(_values.get("b", -1))}
		"form_partnership":
			return {"action": "form_partnership", "a": int(_values.get("a", -1)), "b": int(_values.get("b", -1))}
		"adopt":
			return {"action": "adopt", "parent_id": int(_values.get("parent", -1)), "child_id": int(_values.get("child", -1))}
		"end_partnership":
			return {"action": "end_partnership", "a": int(_values.get("a", -1)), "b": int(_values.get("b", -1)), "reason": "player_command"}
		"set_marriage_forms":
			var choice := str(_values.get("forms", "monogamy"))
			var forms: Array = [choice]
			if choice == "mixed":
				forms = ["monogamy", "polygyny", "polyandry"]
			return {"action": "set_marriage_forms", "forms": forms}
		"set_clan_marriage_rule":
			return {"action": "set_organization_rule", "org_type": "clan", "org_id": int(_values.get("clan", -1)), "rule": "marriage_rule", "value": str(_values.get("rule", "bilateral_open"))}
		"set_clan_descent_rule":
			return {"action": "set_organization_rule", "org_type": "clan", "org_id": int(_values.get("clan", -1)), "rule": "descent_rule", "value": str(_values.get("rule", "bilateral"))}
		"migrate_clan":
			return {"action": "migrate_organization", "org_type": "clan", "org_id": int(_values.get("org", -1)), "region": str(_values.get("region", "center"))}
		"migrate_tribe":
			return {"action": "migrate_organization", "org_type": "tribe", "org_id": int(_values.get("org", -1)), "region": str(_values.get("region", "center"))}
		"split_clan":
			return {"action": "split_organization", "org_type": "clan", "org_id": int(_values.get("org", -1)), "reason": "player_command"}
		"unite_clans":
			return {"action": "unite_organizations", "org_type": "clan", "a": int(_values.get("a", -1)), "b": int(_values.get("b", -1)), "reason": "player_command"}
		"form_alliance":
			return {"action": "form_alliance", "clan_a": int(_values.get("a", -1)), "clan_b": int(_values.get("b", -1))}
	return {}


func _summarize_result(action_id: String, result: Dictionary) -> String:
	var res: Variant = result.get("result", null)
	match action_id:
		"adjust_resources":
			return "资源已重新分布。"
		"create_agent":
			return "新的生命已踏入世界。"
		"arrange_meeting":
			return "两人被安排相遇，是否走近仍由他们自己决定。"
		"form_partnership":
			return "两人被结为伴侣。"
		"adopt":
			return "收养关系已建立。"
		"end_partnership":
			return "伴侣关系已解除。"
		"set_marriage_forms":
			return "婚姻形式已调整，仅影响之后形成的婚姻。"
		"set_clan_marriage_rule", "set_clan_descent_rule":
			return "规则已调整，将从之后的关系形成中生效。"
		"migrate_clan", "migrate_tribe":
			var moved := 0
			if res is Dictionary:
				moved = int((res as Dictionary).get("moved", 0))
			return "群体已迁往新的区域（%d 人）。" % moved
		"split_clan":
			return "新氏族已从原群体中分出。"
		"unite_clans":
			return "两个氏族已联合为部落。"
		"form_alliance":
			return "两族已结为联盟。"
	return "世界已回应。"


func _refresh_history() -> void:
	if _history_label == null:
		return
	if sim == null:
		_history_label.text = "【干预记录】\n尚无干预记录。"
		return
	_last_refresh_tick = sim.tick
	var events: Array = sim.history.events_of_source(WorldHistory.SOURCE_PLAYER)
	var lines: Array[String] = []
	var start := maxi(events.size() - 3, 0)
	for i in range(start, events.size()):
		var ev: Dictionary = events[i]
		lines.append("第 %d 年 · %s" % [int(ev.get("year", 0)), str(ev.get("text", ""))])
	_history_label.text = "【干预记录】\n" + ("\n".join(lines) if not lines.is_empty() else "尚无干预记录。")
