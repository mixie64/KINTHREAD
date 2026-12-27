extends Node
## 全局数据管理：加载并校验 data/ 下的 JSON 配置，供模拟层与 UI 只读访问。

signal data_reloaded

const GAME_CONFIG_PATH := "res://data/config/game_config.json"
const WORLD_TEMPLATES_PATH := "res://data/config/world_templates.json"
const WORLD_CONFIG_PATH := "res://data/config/world_config.json"
const SIM_CONFIG_PATH := "res://data/config/sim_config.json"

var game_config: Dictionary = {}
var environments: Array = []
var world_config: Dictionary = {}
var sim_config: Dictionary = {}
var load_errors: Array[String] = []


func _ready() -> void:
	load_all()


func load_all() -> bool:
	load_errors.clear()
	game_config = {}
	environments = []
	world_config = {}
	sim_config = {}

	var config_data: Variant = _read_json(GAME_CONFIG_PATH)
	if config_data is Dictionary:
		game_config = config_data
	var template_data: Variant = _read_json(WORLD_TEMPLATES_PATH)
	if template_data is Dictionary:
		var envs: Variant = template_data.get("environments", [])
		if envs is Array:
			environments = envs
		else:
			load_errors.append("世界模板的 environments 字段必须是数组")
	var world_data: Variant = _read_json(WORLD_CONFIG_PATH)
	if world_data is Dictionary:
		world_config = world_data
	var sim_data: Variant = _read_json(SIM_CONFIG_PATH)
	if sim_data is Dictionary:
		sim_config = sim_data

	_validate()
	for err in load_errors:
		push_error("DataManager: %s" % err)
	data_reloaded.emit()
	return load_errors.is_empty()


func _read_json(path: String) -> Variant:
	if not FileAccess.file_exists(path):
		load_errors.append("文件不存在：%s" % path)
		return null
	var text := FileAccess.get_file_as_string(path)
	var json := JSON.new()
	var err := json.parse(text)
	if err != OK:
		load_errors.append("JSON 解析失败：%s 第 %d 行：%s" % [path, json.get_error_line(), json.get_error_message()])
		return null
	return json.data


func _validate() -> void:
	if game_config.is_empty():
		load_errors.append("游戏配置为空：%s" % GAME_CONFIG_PATH)
	else:
		var game: Variant = game_config.get("game", null)
		if not (game is Dictionary):
			load_errors.append("游戏配置缺少 game 对象")
		else:
			_validate_game_config(game)

	if environments.is_empty():
		load_errors.append("世界环境列表为空：%s" % WORLD_TEMPLATES_PATH)
	var seen_ids: Dictionary = {}
	for i in range(environments.size()):
		var env: Variant = environments[i]
		if not (env is Dictionary):
			load_errors.append("第 %d 个世界环境不是对象" % (i + 1))
			continue
		for key in ["id", "name", "description", "challenge", "food_yield_multiplier"]:
			if not env.has(key):
				load_errors.append("世界环境缺少字段 %s" % key)
		var env_id := str(env.get("id", ""))
		if env_id != "" and seen_ids.has(env_id):
			load_errors.append("世界环境 id 重复：%s" % env_id)
		seen_ids[env_id] = true
		var multiplier: Variant = env.get("food_yield_multiplier", 0.0)
		if not (multiplier is float or multiplier is int) or float(multiplier) <= 0.0:
			load_errors.append("世界环境 %s 的 food_yield_multiplier 必须大于 0" % env_id)


func _validate_game_config(game: Dictionary) -> void:
	var required: Array[String] = [
		"title", "version", "start_year", "years_per_turn", "total_years",
		"initial_population", "population_cap", "initial_divine_points",
		"max_divine_points", "save_slot_count",
	]
	for key in required:
		if not game.has(key):
			load_errors.append("游戏配置缺少字段 game.%s" % key)
	if not load_errors.is_empty():
		return
	var years_per_turn := int(game["years_per_turn"])
	var total_years := int(game["total_years"])
	if years_per_turn <= 0:
		load_errors.append("game.years_per_turn 必须大于 0")
	elif total_years <= 0 or total_years % years_per_turn != 0:
		load_errors.append("game.total_years 必须大于 0 且能被 years_per_turn 整除")
	if int(game["initial_population"]) < 0:
		load_errors.append("game.initial_population 不能为负数")
	if int(game["population_cap"]) < int(game["initial_population"]):
		load_errors.append("game.population_cap 不能小于 initial_population")
	if int(game["initial_divine_points"]) < 0:
		load_errors.append("game.initial_divine_points 不能为负数")
	if int(game["max_divine_points"]) < int(game["initial_divine_points"]):
		load_errors.append("game.max_divine_points 不能小于 initial_divine_points")
	if int(game["save_slot_count"]) < 1:
		load_errors.append("game.save_slot_count 至少为 1")
	if not game_config.get("random", {}) is Dictionary:
		load_errors.append("游戏配置的 random 字段必须是对象")

	if world_config.is_empty():
		load_errors.append("世界配置为空：%s" % WORLD_CONFIG_PATH)
	else:
		_validate_world_config()
	if sim_config.is_empty():
		load_errors.append("模拟配置为空：%s" % SIM_CONFIG_PATH)
	else:
		_validate_sim_config()


func _validate_world_config() -> void:
	var forms: Variant = world_config.get("allowed_marriage_forms", null)
	if not (forms is Array) or (forms as Array).is_empty():
		load_errors.append("世界配置的 allowed_marriage_forms 必须是非空数组")
	elif forms is Array:
		for form_v in forms:
			if not KinshipInstitution.VALID_MARRIAGE_FORMS.has(str(form_v)):
				load_errors.append("世界配置的 allowed_marriage_forms 含无效婚姻形式：%s" % str(form_v))
	var map_cfg: Variant = world_config.get("map", null)
	if not (map_cfg is Dictionary):
		load_errors.append("世界配置缺少 map 对象")
	else:
		var w := int((map_cfg as Dictionary).get("width", 0))
		var h := int((map_cfg as Dictionary).get("height", 0))
		var tile := int((map_cfg as Dictionary).get("tile_size", 0))
		if w <= 0 or h <= 0 or tile <= 0:
			load_errors.append("world.map 的 width/height/tile_size 必须大于 0")
	var terrains: Variant = world_config.get("terrains", null)
	if not (terrains is Array) or (terrains as Array).is_empty():
		load_errors.append("世界配置的 terrains 必须是非空数组")
	else:
		for i in range((terrains as Array).size()):
			var t: Variant = (terrains as Array)[i]
			if not (t is Dictionary):
				load_errors.append("第 %d 个地形定义不是对象" % (i + 1))
				continue
			for key in ["id", "key", "name", "passable", "move_cost", "food_max", "wood_max", "color"]:
				if not (t as Dictionary).has(key):
					load_errors.append("地形定义缺少字段 %s" % key)
	var envs: Variant = world_config.get("environments", null)
	if not (envs is Dictionary):
		load_errors.append("世界配置的 environments 必须是对象")
	else:
		for env_id in (envs as Dictionary).keys():
			var env_cfg: Variant = (envs as Dictionary)[env_id]
			if not (env_cfg is Dictionary):
				load_errors.append("环境 %s 的生成参数不是对象" % str(env_id))
				continue
			for key in ["ocean_fraction", "mountain_fraction", "river_fraction", "forest_fraction", "food_multiplier"]:
				if not (env_cfg as Dictionary).has(key):
					load_errors.append("环境 %s 缺少生成参数 %s" % [str(env_id), key])


func _validate_sim_config() -> void:
	for section in ["simulation", "population", "agent"]:
		if not (sim_config.get(section, null) is Dictionary):
			load_errors.append("模拟配置缺少 %s 对象" % section)
	if sim_config.get("families", null) is Array and (sim_config["families"] as Array).is_empty():
		load_errors.append("模拟配置的 families 不能为空")
	var sim_sec: Variant = sim_config.get("simulation", {})
	if sim_sec is Dictionary:
		if int((sim_sec as Dictionary).get("ticks_per_year", 0)) <= 0:
			load_errors.append("simulation.ticks_per_year 必须大于 0")
		if float((sim_sec as Dictionary).get("base_ticks_per_second", 0.0)) <= 0.0:
			load_errors.append("simulation.base_ticks_per_second 必须大于 0")
	var res_sec: Variant = sim_config.get("resources", null)
	if not (res_sec is Dictionary):
		load_errors.append("模拟配置缺少 resources 对象")
	else:
		if int((res_sec as Dictionary).get("regen_interval_ticks", 0)) <= 0:
			load_errors.append("resources.regen_interval_ticks 必须大于 0")
	var agent_sec: Variant = sim_config.get("agent", {})
	if agent_sec is Dictionary:
		for key in ["move_speed", "carry_cap_food", "carry_cap_wood", "gather_food_speed", "gather_wood_speed", "hunger_rate", "eat_relief"]:
			if float((agent_sec as Dictionary).get(key, 0.0)) <= 0.0:
				load_errors.append("agent.%s 必须大于 0" % key)
	var house_sec: Variant = sim_config.get("house", null)
	if not (house_sec is Dictionary):
		load_errors.append("模拟配置缺少 house 对象")
	else:
		for key in ["build_cost_wood", "capacity", "build_wood_per_tick", "build_min_age", "house_spacing", "site_radius", "site_candidates", "site_scan_radius"]:
			if float((house_sec as Dictionary).get(key, 0.0)) <= 0.0:
				load_errors.append("house.%s 必须大于 0" % key)
	var kin_sec: Variant = sim_config.get("kinship", null)
	if not (kin_sec is Dictionary):
		load_errors.append("模拟配置缺少 kinship 对象")
	else:
		var ratio := float((kin_sec as Dictionary).get("sex_ratio_female", -1.0))
		if ratio <= 0.0 or ratio >= 1.0:
			load_errors.append("kinship.sex_ratio_female 必须在 0 到 1 之间")
		if str((kin_sec as Dictionary).get("family_assignment_rule", "")) == "":
			load_errors.append("kinship.family_assignment_rule 不能为空")
		var kin: Dictionary = kin_sec
		for key in ["contact_distance", "interaction_distance", "familiarity_decay_grace_ticks"]:
			if int(kin.get(key, -1)) < 0:
				load_errors.append("kinship.%s 不能为负数" % key)
		for key in ["contact_interval_ticks", "interaction_interval_ticks", "partnership_check_interval", "partnership_close_kin_depth", "partnership_recent_interaction_ticks", "partnership_max_candidates"]:
			if int(kin.get(key, 0)) <= 0:
				load_errors.append("kinship.%s 必须大于 0" % key)
		for key in ["familiarity_gain_per_interaction", "familiarity_max", "familiarity_threshold", "partnership_min_age", "contact_record_expire_ticks"]:
			if float(kin.get(key, 0.0)) <= 0.0:
				load_errors.append("kinship.%s 必须大于 0" % key)
		if float(kin.get("familiarity_threshold", 0.0)) > float(kin.get("familiarity_max", 0.0)):
			load_errors.append("kinship.familiarity_threshold 不能大于 familiarity_max")
		if float(kin.get("familiarity_decay_per_scan", -1.0)) < 0.0:
			load_errors.append("kinship.familiarity_decay_per_scan 不能为负数")
	_validate_society_config()
	_validate_reproduction_config()
	_validate_evolution_profiles()


## 校验演化模式预设：合并后的生效配置必须满足生命周期与人口约束。
func _validate_evolution_profiles() -> void:
	var ep: Variant = sim_config.get("evolution_profiles", null)
	if ep == null:
		return
	if not (ep is Dictionary):
		load_errors.append("evolution_profiles 必须是对象")
		return
	var profiles: Variant = (ep as Dictionary).get("profiles", null)
	if not (profiles is Dictionary) or (profiles as Dictionary).is_empty():
		load_errors.append("evolution_profiles.profiles 必须是非空对象")
		return
	var default_id := str((ep as Dictionary).get("default", ""))
	if not (profiles as Dictionary).has(default_id):
		load_errors.append("evolution_profiles.default 未在 profiles 中定义：%s" % default_id)
	for pid_v in (profiles as Dictionary).keys():
		var pid := str(pid_v)
		var pdef: Variant = (profiles as Dictionary)[pid_v]
		if not (pdef is Dictionary):
			load_errors.append("演化模式 %s 的配置不是对象" % pid)
			continue
		var p: Dictionary = pdef
		if str(p.get("label", "")) == "":
			load_errors.append("演化模式 %s 缺少 label" % pid)
		var ov: Variant = p.get("overrides", {})
		if not (ov is Dictionary):
			load_errors.append("演化模式 %s 的 overrides 必须是对象" % pid)
			continue
		for section in (ov as Dictionary).keys():
			if not sim_config.get(str(section), null) is Dictionary:
				load_errors.append("演化模式 %s 覆盖了不存在的配置段：%s" % [pid, str(section)])
				continue
			if not (ov as Dictionary)[section] is Dictionary:
				load_errors.append("演化模式 %s 的 %s 覆盖必须是对象" % [pid, str(section)])
		var merged := resolve_sim_config(pid)
		var rep: Dictionary = merged.get("reproduction", {})
		var kin: Dictionary = merged.get("kinship", {})
		var growth := float(rep.get("newborn_growth_age", 0.0))
		var min_age := float(rep.get("reproductive_min_age", 0.0))
		var max_age := float(rep.get("reproductive_max_age", 0.0))
		var partner_min := float(kin.get("partnership_min_age", 0.0))
		if not (growth > 0.0 and min_age > growth and max_age > min_age):
			load_errors.append("演化模式 %s 的成长/生育年龄关系无效" % pid)
		if partner_min > min_age:
			load_errors.append("演化模式 %s 的 partnership_min_age 不能大于 reproductive_min_age" % pid)
		if int(rep.get("population_soft_cap", 0)) > int(rep.get("population_hard_cap", 0)):
			load_errors.append("演化模式 %s 的软上限不能大于硬上限" % pid)


func _validate_reproduction_config() -> void:
	var rep: Variant = sim_config.get("reproduction", null)
	if not (rep is Dictionary):
		load_errors.append("模拟配置缺少 reproduction 对象")
		return
	var r: Dictionary = rep
	for key in ["conception_interval_ticks", "gestation_duration_ticks", "reproductive_cooldown_ticks", "population_soft_cap", "population_hard_cap"]:
		if int(r.get(key, 0)) <= 0:
			load_errors.append("reproduction.%s 必须大于 0" % key)
	for key in ["reproductive_min_age", "reproductive_max_age", "newborn_growth_age", "pregnancy_speed_factor"]:
		if float(r.get(key, 0.0)) <= 0.0:
			load_errors.append("reproduction.%s 必须大于 0" % key)
	var prob := float(r.get("conception_probability", 0.0))
	if prob <= 0.0 or prob > 1.0:
		load_errors.append("reproduction.conception_probability 必须在 (0, 1] 之间")
	if float(r.get("reproductive_min_age", 0.0)) >= float(r.get("reproductive_max_age", 0.0)):
		load_errors.append("reproduction.reproductive_min_age 必须小于 reproductive_max_age")
	if int(r.get("population_soft_cap", 0)) > int(r.get("population_hard_cap", 0)):
		load_errors.append("reproduction.population_soft_cap 不能大于 population_hard_cap")
	for key in ["gamete_capable_sexes", "gestation_capable_sexes"]:
		var arr: Variant = r.get(key, null)
		if not (arr is Array) or (arr as Array).is_empty():
			load_errors.append("reproduction.%s 必须是非空数组" % key)
	if float(r.get("pregnancy_speed_factor", 1.0)) > 1.0:
		load_errors.append("reproduction.pregnancy_speed_factor 不能大于 1")
	if str(r.get("clan_assignment_rule", "")) == "":
		load_errors.append("reproduction.clan_assignment_rule 不能为空")
	if float(r.get("newborn_food_per_tick", -1.0)) < 0.0:
		load_errors.append("reproduction.newborn_food_per_tick 不能为负数")
	if int(r.get("newborn_subsistence_radius", -1)) < 0:
		load_errors.append("reproduction.newborn_subsistence_radius 不能为负数")
	if not r.has("newborn_subsistence_enabled"):
		load_errors.append("reproduction 缺少 newborn_subsistence_enabled（临时新生儿生存规则开关）")


func _validate_society_config() -> void:
	var inst_cfg: Variant = sim_config.get("institutions", null)
	if not (inst_cfg is Dictionary) or (inst_cfg as Dictionary).is_empty():
		load_errors.append("模拟配置缺少 institutions 对象")
		return
	for key in (inst_cfg as Dictionary).keys():
		var err := KinshipInstitution.validate_def(str(key), (inst_cfg as Dictionary)[key] as Dictionary)
		if err != "":
			load_errors.append(err)
	var totems: Variant = sim_config.get("totems", [])
	if not (totems is Array):
		load_errors.append("模拟配置的 totems 必须是数组")
	else:
		var seen_totem: Dictionary = {}
		for entry in (totems as Array):
			if not (entry is Dictionary):
				load_errors.append("图腾定义不是对象")
				continue
			var tid := int((entry as Dictionary).get("id", 0))
			if tid <= 0 or seen_totem.has(tid):
				load_errors.append("图腾 id 无效或重复：%d" % tid)
			seen_totem[tid] = true
			if str((entry as Dictionary).get("name", "")) == "":
				load_errors.append("图腾 %d 缺少 name" % tid)
	var soc: Variant = sim_config.get("society", null)
	if not (soc is Dictionary):
		load_errors.append("模拟配置缺少 society 对象")
		return
	var default_inst := str((soc as Dictionary).get("default_institution_id", ""))
	if not (inst_cfg as Dictionary).has(default_inst):
		load_errors.append("society.default_institution_id 未在 institutions 中定义：%s" % default_inst)
	var tribe_ids: Dictionary = {}
	var tribes: Variant = (soc as Dictionary).get("initial_tribes", [])
	if not (tribes is Array):
		load_errors.append("society.initial_tribes 必须是数组")
	else:
		for entry in (tribes as Array):
			if not (entry is Dictionary):
				continue
			var tid := int((entry as Dictionary).get("id", 0))
			if tid <= 0 or tribe_ids.has(tid):
				load_errors.append("初始部落 id 无效或重复：%d" % tid)
			tribe_ids[tid] = true
			if str((entry as Dictionary).get("name", "")) == "":
				load_errors.append("初始部落 %d 缺少 name" % tid)
	var clan_ids: Dictionary = {}
	var clans: Variant = (soc as Dictionary).get("initial_clans", [])
	if not (clans is Array):
		load_errors.append("society.initial_clans 必须是数组")
	else:
		var totem_ids: Dictionary = {}
		var totems_arr: Variant = sim_config.get("totems", [])
		if totems_arr is Array:
			for entry in (totems_arr as Array):
				if entry is Dictionary:
					totem_ids[int((entry as Dictionary).get("id", 0))] = true
		for entry in (clans as Array):
			if not (entry is Dictionary):
				continue
			var cid := int((entry as Dictionary).get("id", 0))
			if cid <= 0 or clan_ids.has(cid):
				load_errors.append("初始氏族 id 无效或重复：%d" % cid)
			clan_ids[cid] = true
			if str((entry as Dictionary).get("name", "")) == "":
				load_errors.append("初始氏族 %d 缺少 name" % cid)
			var tr := int((entry as Dictionary).get("tribe_id", -1))
			if tr >= 0 and not tribe_ids.has(tr):
				load_errors.append("初始氏族 %d 引用了不存在的部落 %d" % [cid, tr])
			var inst := str((entry as Dictionary).get("institution_id", ""))
			if not (inst_cfg as Dictionary).has(inst):
				load_errors.append("初始氏族 %d 引用了不存在的制度 %s" % [cid, inst])
			var tot := int((entry as Dictionary).get("totem_id", -1))
			if tot >= 0 and not totem_ids.has(tot):
				load_errors.append("初始氏族 %d 引用了不存在的图腾 %d" % [cid, tot])


func get_game_value(key: String, default_value: Variant = null) -> Variant:
	var game: Variant = game_config.get("game", {})
	if game is Dictionary and game.has(key):
		return game[key]
	return default_value


func get_total_turns() -> int:
	var years_per_turn := int(get_game_value("years_per_turn", 1))
	if years_per_turn <= 0:
		return 0
	return int(get_game_value("total_years", 0)) / years_per_turn


func get_environment(env_id: String) -> Dictionary:
	for env in environments:
		if env is Dictionary and str(env.get("id", "")) == env_id:
			return (env as Dictionary).duplicate(true)
	return {}


func get_environments() -> Array:
	return environments.duplicate(true)


func get_world_config() -> Dictionary:
	return world_config.duplicate(true)


func get_sim_config() -> Dictionary:
	return sim_config.duplicate(true)


func get_sim_section(section: String) -> Dictionary:
	var value: Variant = sim_config.get(section, {})
	return (value as Dictionary).duplicate(true) if value is Dictionary else {}


# ============ 演化模式预设（正常 / 快速） ============

func get_evolution_profiles() -> Dictionary:
	var ep: Variant = sim_config.get("evolution_profiles", {})
	return (ep as Dictionary).duplicate(true) if ep is Dictionary else {}


func get_evolution_profile_ids() -> Array[String]:
	var out: Array[String] = []
	var profiles: Variant = get_evolution_profiles().get("profiles", {})
	if profiles is Dictionary:
		for key in (profiles as Dictionary).keys():
			out.append(str(key))
	out.sort()
	if out.has("normal"):
		out.erase("normal")
		out.push_front("normal")
	return out


func has_evolution_profile(profile_id: String) -> bool:
	var profiles: Variant = get_evolution_profiles().get("profiles", {})
	return profiles is Dictionary and (profiles as Dictionary).has(profile_id)


func get_default_evolution_mode() -> String:
	var ep := get_evolution_profiles()
	var default_id := str(ep.get("default", "normal"))
	if has_evolution_profile(default_id):
		return default_id
	var ids := get_evolution_profile_ids()
	return ids[0] if not ids.is_empty() else "normal"


func get_evolution_profile_label(profile_id: String) -> String:
	var profiles: Variant = get_evolution_profiles().get("profiles", {})
	if profiles is Dictionary and (profiles as Dictionary).has(profile_id):
		var p: Variant = (profiles as Dictionary)[profile_id]
		if p is Dictionary:
			return str((p as Dictionary).get("label", profile_id))
	return profile_id


func get_evolution_profile_description(profile_id: String) -> String:
	var profiles: Variant = get_evolution_profiles().get("profiles", {})
	if profiles is Dictionary and (profiles as Dictionary).has(profile_id):
		var p: Variant = (profiles as Dictionary)[profile_id]
		if p is Dictionary:
			return str((p as Dictionary).get("description", ""))
	return ""


## 返回指定演化模式的生效配置：基础配置副本 + 该模式 overrides 深合并。normal 不改变任何基础参数。
func resolve_sim_config(profile_id: String = "") -> Dictionary:
	var base: Dictionary = sim_config.duplicate(true)
	var pid := profile_id
	if pid == "" or not has_evolution_profile(pid):
		pid = get_default_evolution_mode()
	var profiles: Variant = get_evolution_profiles().get("profiles", {})
	if not (profiles is Dictionary) or not (profiles as Dictionary).has(pid):
		return base
	var pdef: Variant = (profiles as Dictionary)[pid]
	if not (pdef is Dictionary):
		return base
	var overrides: Variant = (pdef as Dictionary).get("overrides", {})
	if not (overrides is Dictionary):
		return base
	for section in (overrides as Dictionary).keys():
		var ov: Variant = (overrides as Dictionary)[section]
		if base.get(str(section), null) is Dictionary and ov is Dictionary:
			var sec: Dictionary = base[str(section)]
			for key in (ov as Dictionary).keys():
				sec[str(key)] = (ov as Dictionary)[key]
		else:
			base[str(section)] = ov
	return base


func get_institutions_config() -> Dictionary:
	var value: Variant = sim_config.get("institutions", {})
	return (value as Dictionary).duplicate(true) if value is Dictionary else {}


func get_totems_config() -> Array:
	var value: Variant = sim_config.get("totems", [])
	return (value as Array).duplicate(true) if value is Array else []


func get_society_config() -> Dictionary:
	var value: Variant = sim_config.get("society", {})
	return (value as Dictionary).duplicate(true) if value is Dictionary else {}


## 按地形 id 排序后的地形定义数组。
func get_terrain_defs() -> Array:
	var raw: Variant = world_config.get("terrains", [])
	var defs: Array = []
	if not (raw is Array):
		return defs
	var sorted: Array = (raw as Array).duplicate(true)
	sorted.sort_custom(func(a: Variant, b: Variant) -> bool:
		return int((a as Dictionary).get("id", 0)) < int((b as Dictionary).get("id", 0))
	)
	for t in sorted:
		defs.append(t)
	return defs


func get_terrain_def(terrain_id: int) -> Dictionary:
	var defs := get_terrain_defs()
	if terrain_id >= 0 and terrain_id < defs.size():
		return defs[terrain_id]
	return {}


func get_world_environment(env_id: String) -> Dictionary:
	var envs: Variant = world_config.get("environments", {})
	if envs is Dictionary and (envs as Dictionary).has(env_id):
		return ((envs as Dictionary)[env_id] as Dictionary).duplicate(true)
	return {}


func get_stream_names() -> Array:
	var random_cfg: Variant = game_config.get("random", {})
	if random_cfg is Dictionary and random_cfg.get("streams", null) is Array:
		return (random_cfg["streams"] as Array).duplicate()
	return []
