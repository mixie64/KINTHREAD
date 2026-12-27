extends TestCase
## 数据管理测试：配置加载、校验与访问接口。


func test_config_loaded_without_errors() -> void:
	assert_true(DataManager.load_errors.is_empty(), "配置应无加载错误：%s" % str(DataManager.load_errors))
	assert_eq(str(DataManager.get_game_value("title")), "KINTHREAD", "游戏标题来自配置")
	assert_eq(str(DataManager.get_game_value("subtitle")), "A Story of Love and Generations", "游戏副标题来自配置")
	assert_eq(int(DataManager.get_game_value("years_per_turn")), 5, "每回合 5 年")
	assert_eq(int(DataManager.get_game_value("total_years")), 60, "单局 60 年")
	assert_eq(DataManager.get_total_turns(), 12, "共 12 回合")
	assert_eq(int(DataManager.get_game_value("initial_population")), 20, "初始人口 20")
	assert_eq(int(DataManager.get_game_value("population_cap")), 50, "人口上限 50")
	assert_eq(int(DataManager.get_game_value("initial_divine_points")), 10, "初始神恩 10")
	assert_eq(int(DataManager.get_game_value("save_slot_count")), 3, "3 个存档位")
	assert_eq(DataManager.get_game_value("not_exist_key", "fallback"), "fallback", "缺失键返回默认值")


func test_environments_from_config() -> void:
	var envs: Array = DataManager.get_environments()
	assert_true(envs.size() >= 4, "应有预设环境与自定义环境")
	var ids: Array = []
	for env in envs:
		ids.append(str(env.get("id", "")))
		assert_true(env.has("name") and env.has("description") and env.has("challenge"), "环境字段完整")
	assert_true(ids.has("abundant") and ids.has("arid") and ids.has("island") and ids.has("custom"), "环境 id 正确")
	var abundant: Dictionary = DataManager.get_environment("abundant")
	assert_almost_eq(float(abundant.get("food_yield_multiplier", 0.0)), 1.25, 0.0001, "丰饶之地倍率")
	assert_true(DataManager.get_environment("not_exist").is_empty(), "未知环境返回空字典")


func test_stream_names_configured() -> void:
	var names: Array = DataManager.get_stream_names()
	for required in ["population", "marriage", "birth", "death", "economy", "events", "crisis", "world", "agent"]:
		assert_true(names.has(required), "缺少随机流配置：%s" % required)


func test_world_config_loaded() -> void:
	var world: Dictionary = DataManager.get_world_config()
	assert_false(world.is_empty(), "世界配置已加载")
	var map_cfg: Dictionary = world.get("map", {})
	assert_eq(int(map_cfg.get("width", 0)), 64, "地图宽 64 格")
	assert_eq(int(map_cfg.get("height", 0)), 36, "地图高 36 格")
	assert_eq(int(map_cfg.get("width", 0)) * 9, int(map_cfg.get("height", 0)) * 16, "地图保持 16:9 长方形")
	assert_eq(int(map_cfg.get("tile_size", 0)), 16, "图块 16 像素")
	var defs: Array = DataManager.get_terrain_defs()
	assert_eq(defs.size(), 5, "地形定义按 id 排列")
	var keys: Array = []
	for d in defs:
		keys.append(str((d as Dictionary).get("key", "")))
	assert_true(keys.has("plain") and keys.has("forest") and keys.has("river") and keys.has("mountain"), "包含平原、森林、河流、山地")
	assert_true(bool(DataManager.get_terrain_def(0).get("passable", false)), "平原可通行")
	assert_true(bool(DataManager.get_terrain_def(1).get("passable", false)), "森林可通行")
	assert_false(bool(DataManager.get_terrain_def(2).get("passable", true)), "河流不可通行")
	assert_false(bool(DataManager.get_terrain_def(3).get("passable", true)), "山地不可通行")
	assert_true(float(DataManager.get_terrain_def(1).get("move_cost", 0.0)) > float(DataManager.get_terrain_def(0).get("move_cost", 0.0)), "森林移动代价高于平原")
	for env_id in ["abundant", "arid", "island"]:
		var env_cfg: Dictionary = DataManager.get_world_environment(env_id)
		assert_false(env_cfg.is_empty(), "环境 %s 有生成参数" % env_id)
		assert_has_key(env_cfg, "ocean_fraction", "环境 %s 有海洋占比参数" % env_id)
		assert_has_key(env_cfg, "river_fraction", "环境 %s 有河流占比参数" % env_id)
	assert_true(DataManager.get_world_environment("not_exist").is_empty(), "未知环境生成参数为空")


func test_sim_config_loaded() -> void:
	var sim: Dictionary = DataManager.get_sim_config()
	assert_false(sim.is_empty(), "模拟配置已加载")
	var sim_sec: Dictionary = DataManager.get_sim_section("simulation")
	assert_true(int(sim_sec.get("ticks_per_year", 0)) > 0, "每年 tick 数大于 0")
	assert_true(float(sim_sec.get("base_ticks_per_second", 0.0)) > 0.0, "基础速度大于 0")
	assert_true(sim_sec.get("speed_options", []) is Array and (sim_sec.get("speed_options", []) as Array).size() >= 2, "提供多个速度档位")
	var pop_sec: Dictionary = DataManager.get_sim_section("population")
	assert_eq(int(pop_sec.get("initial_population", 0)), 20, "初始人口 20")
	var families: Variant = sim.get("families", [])
	assert_true(families is Array and (families as Array).size() == 4, "配置 4 个初始家族")
	var agent_sec: Dictionary = DataManager.get_sim_section("agent")
	assert_true(float(agent_sec.get("hunger_urgent", 0.0)) > 0.0, "配置紧急饥饿阈值")
	assert_true(float(agent_sec.get("move_speed", 0.0)) > 0.0, "配置移动速度")
	var house_sec: Dictionary = DataManager.get_sim_section("house")
	assert_true(float(house_sec.get("build_cost_wood", 0.0)) > 0.0, "配置房屋建造成本")
	assert_true(int(house_sec.get("capacity", 0)) > 0, "配置房屋容量")
	assert_true(float(house_sec.get("build_wood_per_tick", 0.0)) > 0.0, "配置建造投入速度")
	assert_true(int(house_sec.get("house_spacing", 0)) > 0, "配置房屋间距")
	var kin_sec: Dictionary = DataManager.get_sim_section("kinship")
	assert_true(float(kin_sec.get("sex_ratio_female", 0.0)) > 0.0 and float(kin_sec.get("sex_ratio_female", 1.0)) < 1.0, "配置性别比例")
	assert_eq(str(kin_sec.get("family_assignment_rule", "")), "temporary_maternal_default", "家族归属规则明确标记为临时默认")
	assert_true(int(kin_sec.get("contact_distance", -1)) >= 0, "配置接触距离")
	assert_true(int(kin_sec.get("contact_interval_ticks", 0)) > 0, "配置接触检测间隔")
	assert_true(int(kin_sec.get("interaction_distance", -1)) >= 0, "配置互动距离")
	assert_true(int(kin_sec.get("interaction_interval_ticks", 0)) > 0, "配置互动检测间隔")
	assert_true(float(kin_sec.get("familiarity_gain_per_interaction", 0.0)) > 0.0, "配置每次有效互动的熟悉度增量")
	assert_true(float(kin_sec.get("familiarity_threshold", 0.0)) <= float(kin_sec.get("familiarity_max", 0.0)), "熟悉度阈值不超过上限")
	assert_true(int(kin_sec.get("partnership_check_interval", 0)) > 0, "配置伴侣检查间隔")
	assert_true(int(kin_sec.get("partnership_recent_interaction_ticks", 0)) > 0, "配置近期互动窗口")
	assert_true(int(kin_sec.get("partnership_max_candidates", 0)) > 0, "配置每人候选上限")
	assert_true(int(kin_sec.get("contact_record_expire_ticks", 0)) > 0, "配置接触记录过期时间")
	# 社会组织与亲属制度配置
	var inst_cfg: Dictionary = DataManager.get_institutions_config()
	assert_true(inst_cfg.has("default"), "配置默认亲属制度")
	var default_inst: Dictionary = inst_cfg.get("default", {})
	assert_true(int(default_inst.get("max_active_partnerships", 0)) >= 1, "制度配置伴侣数量上限")
	for key in ["partnership_system", "descent_rule", "residence_rule", "marriage_rule", "social_parent_rule", "care_rule", "inheritance_rule"]:
		assert_true(str(default_inst.get(key, "")) != "", "制度配置维度 %s 单独存在" % key)
	var totems_cfg: Array = DataManager.get_totems_config()
	assert_true(totems_cfg.size() >= 1, "配置图腾")
	var soc_cfg: Dictionary = DataManager.get_society_config()
	assert_eq(int((soc_cfg.get("initial_clans", []) as Array).size()), 4, "配置初始 4 个氏族")
	assert_eq(int((soc_cfg.get("initial_tribes", []) as Array).size()), 2, "配置初始 2 个部落")
	# 生育配置
	var rep_cfg: Dictionary = DataManager.get_sim_section("reproduction")
	for key in ["conception_interval_ticks", "conception_probability", "gestation_duration_ticks", "reproductive_min_age", "reproductive_max_age", "reproductive_cooldown_ticks", "newborn_growth_age", "population_soft_cap", "population_hard_cap"]:
		assert_true(rep_cfg.has(key), "配置生育参数 %s" % key)
	assert_true(int(rep_cfg.get("population_soft_cap", 0)) <= int(rep_cfg.get("population_hard_cap", 0)), "软上限不超过硬上限")
	assert_true(rep_cfg.has("newborn_subsistence_enabled"), "配置临时新生儿生存规则开关")
	assert_eq(str(rep_cfg.get("clan_assignment_rule", "")), "temporary_gestational_default", "氏族归属规则明确标记为临时默认")
