class_name WorldSimulator
extends RefCounted
## 世界模拟器：持有地图、居民、家族与系统调度，按固定时间步推进。
## 不依赖场景树，可在无头测试中运行；渲染层只读取其状态。

const STAT_KEYS: Array[String] = [
	"initial_food", "initial_wood",
	"total_food", "total_wood",
	"cumulative_food_regenerated", "cumulative_food_consumed",
	"cumulative_wood_regenerated", "cumulative_wood_consumed",
	"total_food_gathered", "total_wood_gathered",
	"house_wood", "total_wood_built",
	"partnerships_formed", "partnerships_ended",
	"spatial_contacts", "effective_interactions", "familiarity_gained", "familiarity_decayed",
	"partnership_candidates",
	"conceptions", "births", "pregnancy_losses", "deaths", "newborn_food_consumed",
	"care_food_consumed", "care_relationships_formed", "care_reassignments", "social_parent_edges_formed",
	"granary_food_stored", "granary_food_deposited", "granary_food_withdrawn", "granary_wood", "granaries_built",
	"farm_food_harvested", "farm_seed_used", "farm_labor_ticks", "farms_created", "farms_harvested",
	"facilities_built", "gatherings_held", "rituals_held", "facility_wood",
	"clans_formed", "clans_split", "tribes_formed", "org_merges", "orgs_split", "orgs_dissolved", "orgs_absorbed",
]

var map: WorldMap = null
## 历史人口：所有曾经出生的居民（含死亡），供 Genealogy、历史与谱系图查询
var agents: Array = []
## 活跃人口：仅当前存活、参与实时模拟的居民；由 _rebuild_population_index / 出生 / 死亡统一维护
var _active_agents: Array = []
var _agent_index: Dictionary = {}
var _processed_deaths: Dictionary = {}
var families: Dictionary = {}
var tick: int = 0
var next_agent_id: int = 1
var environment_id: String = ""
## 世界级「允许的婚姻形式」：限制新婚姻可采用的形式，不改变具体氏族制度与实际伴侣上限。
var _allowed_marriage_forms: Array = ["monogamy"]
## 演化模式预设（normal / fast）：决定生命周期与活动频率，与运行速度倍率无关
var evolution_mode: String = "normal"
var rng: RngService = null
## 资源统计账目（只读观察与守恒核算用，不反向决定资源数量）
var stats: Dictionary = {}
## 谱系图：亲属关系事实的唯一数据源（P1-2A 起随世界存档）
var genealogy: Genealogy = Genealogy.new()
## 世界历史事件（P1-2A 起随世界存档）
var history: WorldHistory = WorldHistory.new()

var _pathfinder: Pathfinder = null
var _agent_system: AgentSystem = null
var _resource_system: ResourceSystem = null
var _house_system: HouseSystem = null
var _relationship_system: RelationshipSystem = null
var _kinship_system: KinshipSystem = null
var _society_system: SocietySystem = null
var _command_system: CommandSystem = null
var _reproduction_system: ReproductionSystem = null
var _care_system: CareSystem = null
var _residence_system: ResidenceSystem = null
var _achievement_system: AchievementSystem = null
var _granary_system: GranarySystem = null
var _farm_system: FarmSystem = null
var _facility_system: FacilitySystem = null
var _organization_system: OrganizationSystem = null
## 玩家干预版本号（仅内存，用于通知只读图层刷新；不影响模拟与存档）
var intervention_revision: int = 0
var _world_cfg: Dictionary = {}
var _sim_cfg: Dictionary = {}
var _society_cfg: Dictionary = {}
var _terrain_defs: Array = []


static func create_new(seed_value: int, env_id: String, rng_service: RngService, mode: String = "normal", world_options: Dictionary = {}) -> WorldSimulator:
	var sim := WorldSimulator.new()
	if not sim._load_configs(env_id, mode, world_options):
		return null
	sim.rng = rng_service
	var map_defs: Dictionary = sim._world_cfg.get("map", {})
	var env_cfg: Dictionary = sim._env_cfg()
	sim.map = WorldGenerator.generate(seed_value, env_id, map_defs, env_cfg, sim._terrain_defs)
	if sim.map == null:
		return null
	sim._spawn_initial_population()
	sim._rebuild_population_index()
	sim._bind_systems()
	sim._init_stats()
	sim._init_genealogy_and_history(seed_value)
	sim._init_society()
	if sim._organization_system != null:
		sim._organization_system.initialize_from_world()
	if sim._achievement_system != null:
		sim._achievement_system.rebuild_from_history(sim.history)
	return sim


static func from_dict(data: Dictionary, rng_service: RngService) -> WorldSimulator:
	var env_id := str(data.get("environment_id", ""))
	var mode := str(data.get("evolution_mode", "normal"))
	var sim := WorldSimulator.new()
	if not sim._load_configs(env_id, mode):
		return null
	# 读档以存档中的世界配置为准；缺少该字段的旧存档按一夫一妻制兼容。
	var saved_forms: Variant = data.get("allowed_marriage_forms", null)
	if saved_forms is Array and not (saved_forms as Array).is_empty():
		sim._allowed_marriage_forms = KinshipInstitution.normalize_allowed_marriage_forms(saved_forms)
	else:
		sim._allowed_marriage_forms = [KinshipInstitution.PARTNERSHIP_MONOGAMY]
	sim._world_cfg["allowed_marriage_forms"] = sim._allowed_marriage_forms.duplicate()
	sim.rng = rng_service
	sim.map = WorldMap.from_dict(data.get("map", {}), sim._terrain_defs)
	if sim.map == null:
		return null
	sim.tick = int(data.get("tick", 0))
	sim.next_agent_id = int(data.get("next_agent_id", 1))
	var fam_data: Variant = data.get("families", {})
	if fam_data is Dictionary:
		for key in fam_data.keys():
			var family := Family.from_dict(fam_data[key])
			sim.families[family.id] = family
	var agent_list: Variant = data.get("agents", [])
	if agent_list is Array:
		for entry in agent_list:
			if entry is Dictionary:
				sim.agents.append(Agent.from_dict(entry))
	sim.agents.sort_custom(func(a: Agent, b: Agent) -> bool: return a.id < b.id)
	sim._rebuild_population_index()
	var stats_data: Variant = data.get("stats", null)
	var had_stats := stats_data is Dictionary and not (stats_data as Dictionary).is_empty()
	if had_stats:
		for key in (stats_data as Dictionary).keys():
			sim.stats[str(key)] = float((stats_data as Dictionary)[key])
	sim._bind_systems()
	var houses_data: Variant = data.get("houses", null)
	if houses_data is Dictionary:
		sim._house_system.load_from_dict(houses_data)
	var granaries_data: Variant = data.get("granaries", null)
	if granaries_data is Dictionary:
		sim._granary_system.from_dict(granaries_data)
	var farms_data: Variant = data.get("farms", null)
	if farms_data is Dictionary:
		sim._farm_system.from_dict(farms_data)
	var facilities_data: Variant = data.get("facilities", null)
	if facilities_data is Dictionary:
		sim._facility_system.from_dict(facilities_data)
	# 谱系图与世界历史（旧存档缺失时为空）
	var genealogy_data: Variant = data.get("genealogy", null)
	if genealogy_data is Dictionary:
		sim.genealogy.from_dict(genealogy_data)
	sim.history.configure(sim.ticks_per_year())
	var history_data: Variant = data.get("history", null)
	if history_data is Dictionary:
		sim.history.from_dict(history_data)
	if sim._kinship_system != null:
		sim._kinship_system.rebuild_love_announced(sim.history)
	# 同步谱系节点与 Agent 存活状态（缺失的 Agent 自动注册）；补齐旧档的 clan_ids
	for agent_v in sim.agents:
		var a: Agent = agent_v
		if a.clan_ids.is_empty() and a.clan_id >= 0:
			a.clan_ids = [a.clan_id]
		if not sim.genealogy.has_node(a.id):
			sim.genealogy.register_node(a.id, a.alive)
		else:
			sim.genealogy.set_alive(a.id, a.alive)
	var rel_data: Variant = data.get("relationships", null)
	if rel_data is Dictionary:
		sim._relationship_system.from_dict(rel_data)
	# 社会组织与亲属制度（旧存档缺失时按配置初始化默认氏族/部落/图腾）
	var soc_data: Variant = data.get("society", null)
	if soc_data is Dictionary and not (soc_data as Dictionary).is_empty() and (soc_data as Dictionary).has("clans"):
		sim._society_system.load_from_dict(soc_data)
	else:
		sim._society_system.initialize_world(sim.families, sim.agents)
	# 生育数据（旧存档缺失时为空：不重复创建妊娠或出生事件）
	var rep_data: Variant = data.get("reproduction", null)
	if rep_data is Dictionary and not (rep_data as Dictionary).is_empty():
		sim._reproduction_system.from_dict(rep_data)
		sim.next_agent_id = maxi(sim.next_agent_id, sim._reproduction_system.next_agent_id)
		sim._reproduction_system.next_agent_id = sim.next_agent_id
	else:
		sim._reproduction_system.next_agent_id = sim.next_agent_id
	# 照料运行时状态（旧存档缺失时从 Genealogy 照料边重建）
	var care_data: Variant = data.get("care", null)
	if care_data is Dictionary and not (care_data as Dictionary).is_empty():
		sim._care_system.from_dict(care_data)
	else:
		sim._care_system.rebuild_from_edges()
	# B3 社会组织（世系群/组织关系/叙事）；旧存档缺失时由现有氏族与成员初始化
	var org_data: Variant = data.get("organizations", null)
	if org_data is Dictionary and not (org_data as Dictionary).is_empty() and (org_data as Dictionary).has("lineages"):
		sim._organization_system.from_dict(org_data)
	else:
		sim._organization_system.initialize_from_world()
	if sim._achievement_system != null:
		var ach_data: Variant = data.get("achievements", null)
		if ach_data is Dictionary:
			sim._achievement_system.from_dict(ach_data)
		sim._achievement_system.rebuild_from_history(sim.history)
	if had_stats:
		sim._normalize_stats()
	else:
		sim._init_stats()
	return sim


func _load_configs(env_id: String, mode: String = "normal", world_options: Dictionary = {}) -> bool:
	_world_cfg = DataManager.get_world_config()
	_terrain_defs = DataManager.get_terrain_defs()
	var resolved_mode := mode
	if not DataManager.has_evolution_profile(resolved_mode):
		resolved_mode = DataManager.get_default_evolution_mode()
	evolution_mode = resolved_mode
	_sim_cfg = DataManager.resolve_sim_config(evolution_mode)
	_society_cfg = DataManager.get_society_config()
	environment_id = env_id
	if _world_cfg.is_empty() or _sim_cfg.is_empty() or _terrain_defs.is_empty():
		push_error("WorldSimulator: 世界或模拟配置缺失")
		return false
	if not (_world_cfg.get("environments", {}) as Dictionary).has(env_id):
		push_error("WorldSimulator: 未知环境：%s" % env_id)
		return false
	_allowed_marriage_forms = KinshipInstitution.normalize_allowed_marriage_forms(_world_cfg.get("allowed_marriage_forms", ["monogamy"]))
	_world_cfg["allowed_marriage_forms"] = _allowed_marriage_forms.duplicate()
	_apply_world_options(world_options)
	return true


## 当前世界允许的婚姻形式（副本）。
func allowed_marriage_forms() -> Array:
	return _allowed_marriage_forms.duplicate()


## 应用创世自定义设定：地图尺寸、地形与资源倍率、部落/氏族数量、每氏族初始人口、允许的婚姻形式。
func _apply_world_options(options: Dictionary) -> void:
	if options.is_empty():
		return
	if options.has("allowed_marriage_forms"):
		_allowed_marriage_forms = KinshipInstitution.normalize_allowed_marriage_forms(options["allowed_marriage_forms"])
		_world_cfg["allowed_marriage_forms"] = _allowed_marriage_forms.duplicate()
	var map_size := int(options.get("map_size", 0))
	if map_size > 0:
		if not (_world_cfg.get("map", null) is Dictionary):
			_world_cfg["map"] = {}
		# 地图统一为 16:9 长方形：map_size 表示宽度，高度按 16:9 计算
		var map_w := clampi(map_size, 32, 128)
		var map_h := maxi(int(round(float(map_w) * 9.0 / 16.0)), 18)
		_world_cfg["map"]["width"] = map_w
		_world_cfg["map"]["height"] = map_h
	var envs: Dictionary = _world_cfg.get("environments", {})
	if not (envs.get(environment_id, null) is Dictionary):
		envs[environment_id] = {}
	var ec: Dictionary = envs[environment_id]
	for key in ["forest_fraction", "mountain_fraction", "river_fraction", "ocean_fraction", "food_multiplier", "wood_multiplier", "fertility_multiplier"]:
		if options.has(key):
			ec[key] = float(options[key])
	var clan_count := int(options.get("clans", 0))
	var tribe_count := int(options.get("tribes", 0))
	var per_clan := int(options.get("clan_population", 0))
	if clan_count > 0:
		clan_count = clampi(clan_count, 1, 12)
		if tribe_count <= 0:
			tribe_count = maxi((_society_cfg.get("initial_tribes", []) as Array).size(), 1)
		tribe_count = clampi(tribe_count, 1, clan_count)
		if per_clan <= 0:
			per_clan = 5
		per_clan = clampi(per_clan, 1, 20)
		_rebuild_custom_society(tribe_count, clan_count, per_clan)
		var total := clan_count * per_clan
		if not (_sim_cfg.get("population", null) is Dictionary):
			_sim_cfg["population"] = {}
		(_sim_cfg["population"] as Dictionary)["initial_population"] = total
		var rep: Dictionary = _sim_section("reproduction")
		if not rep.is_empty():
			rep["population_soft_cap"] = maxi(int(rep.get("population_soft_cap", 0)), int(ceil(float(total) * 1.3)))
			rep["population_hard_cap"] = maxi(int(rep.get("population_hard_cap", 0)), int(ceil(float(total) * 1.7)))


func _rebuild_custom_society(tribe_count: int, clan_count: int, per_clan: int) -> void:
	var tribe_names := ["河谷部落", "山麓部落", "林间部落", "高地部落"]
	var tribe_colors := ["#3f6f73", "#a9793a", "#4f7a52", "#7a5a8c"]
	var clan_names := ["赤鹿氏族", "青鹭氏族", "金穗氏族", "紫藤氏族", "灰狼氏族", "白鹤氏族", "青松氏族", "赤霞氏族", "黑石氏族", "碧水氏族", "长风氏族", "明月氏族"]
	var family_names := ["赤鹿家族", "青鹭家族", "金穗家族", "紫藤家族", "灰狼家族", "白鹤家族", "青松家族", "赤霞家族", "黑石家族", "碧水家族", "长风家族", "明月家族"]
	var family_colors := ["#c84b4b", "#3f7fb5", "#d4a017", "#8a5bb0", "#6b7d8a", "#d9d4c5", "#4f8a5b", "#d06a4a", "#555a60", "#3f9aa8", "#8a7a5c", "#c9b45a"]
	var base_inst := "group_marriage"
	var base_clans: Array = _society_cfg.get("initial_clans", [])
	if not base_clans.is_empty() and base_clans[0] is Dictionary:
		var inst := str((base_clans[0] as Dictionary).get("institution_id", ""))
		if inst != "":
			base_inst = inst
	var tribes: Array = []
	for i in range(tribe_count):
		tribes.append({
			"id": i + 1,
			"name": tribe_names[i % tribe_names.size()] if i < tribe_names.size() else "第 %d 部落" % (i + 1),
			"color": tribe_colors[i % tribe_colors.size()],
		})
	var clans: Array = []
	var families: Array = []
	for i in range(clan_count):
		clans.append({
			"id": i + 1,
			"name": clan_names[i % clan_names.size()] if i < clan_names.size() else "第 %d 氏族" % (i + 1),
			"family_id": i,
			"tribe_id": (i % tribe_count) + 1,
			"institution_id": base_inst,
			"totem_id": (i + 1) if i < 2 else -1,
		})
		families.append({
			"id": i,
			"name": family_names[i % family_names.size()] if i < family_names.size() else "第 %d 家族" % (i + 1),
			"color": family_colors[i % family_colors.size()],
			"size": per_clan,
		})
	_society_cfg["initial_tribes"] = tribes
	_society_cfg["initial_clans"] = clans
	_sim_cfg["families"] = families


## 当前生效的配置段（已合并演化模式预设）。
func effective_sim_section(section: String) -> Dictionary:
	return _sim_section(section)


func evolution_mode_label() -> String:
	return DataManager.get_evolution_profile_label(evolution_mode)


## 切换演化模式：重新解析生效配置并刷新各系统配置，不重置世界状态、不消耗随机数。
func set_evolution_mode(mode: String) -> bool:
	if not DataManager.has_evolution_profile(mode):
		return false
	evolution_mode = mode
	_sim_cfg = DataManager.resolve_sim_config(mode)
	if _agent_system != null:
		_agent_system.set_configs(_sim_section("agent"), _sim_section("reproduction"))
	if _reproduction_system != null:
		_reproduction_system.set_config(_sim_section("reproduction"))
	if _kinship_system != null:
		_kinship_system.set_config(_sim_section("kinship"))
	if _relationship_system != null:
		_relationship_system.set_config(_sim_section("kinship"))
	if _house_system != null:
		_house_system.set_config(_sim_section("house"))
	if _care_system != null:
		_care_system.set_configs(_sim_section("care"), _sim_section("kinship"), _sim_section("agent"), _sim_section("reproduction"))
	if _granary_system != null:
		_granary_system.set_config(_sim_section("granary"))
	if _farm_system != null:
		_farm_system.set_config(_sim_section("agriculture"))
	if _facility_system != null:
		_facility_system.set_config(_sim_section("facilities"))
	if _organization_system != null:
		_organization_system.set_config(_sim_section("organization"))
	return true


func _env_cfg() -> Dictionary:
	var envs: Dictionary = _world_cfg.get("environments", {})
	return envs.get(environment_id, {})


func _sim_section(section: String) -> Dictionary:
	var value: Variant = _sim_cfg.get(section, {})
	return value if value is Dictionary else {}


func _rebuild_population_index() -> void:
	_active_agents.clear()
	_agent_index.clear()
	_processed_deaths.clear()
	for agent_v in agents:
		var a: Agent = agent_v
		_agent_index[a.id] = a
		if a.alive:
			_active_agents.append(a)
		else:
			_processed_deaths[a.id] = true


func _bind_systems() -> void:
	_pathfinder = Pathfinder.new()
	_pathfinder.build(map)
	_resource_system = ResourceSystem.new()
	_resource_system.setup(map, agents, _env_cfg(), _terrain_defs, _sim_section("resources"), stats)
	_resource_system.bind_active_agents(_active_agents, agents)
	_house_system = HouseSystem.new()
	_house_system.setup(map, _active_agents, families, _resource_system, _pathfinder, _sim_section("house"))
	_house_system.bind_history(history)
	# 实时系统只持有活跃人口（存活居民）引用；历史人口仍保留在 agents 供 Genealogy/历史/谱系图查询
	_agent_system = AgentSystem.new()
	_agent_system.setup(map, _active_agents, families, rng.get_stream("agent"), _pathfinder, _sim_section("agent"), _resource_system, _house_system, _sim_section("reproduction"))
	_society_system = SocietySystem.new()
	_society_system.setup(DataManager.get_institutions_config(), _society_cfg, DataManager.get_totems_config())
	_relationship_system = RelationshipSystem.new()
	_relationship_system.setup(_active_agents, _sim_section("kinship"), stats)
	_kinship_system = KinshipSystem.new()
	_kinship_system.setup(_active_agents, families, genealogy, _relationship_system, history, stats, _sim_section("kinship"), rng.get_master_seed(), _society_system)
	_kinship_system.set_allowed_marriage_forms(_allowed_marriage_forms)
	_command_system = CommandSystem.new()
	_command_system.setup(agents, families, genealogy, _society_system, history, _house_system, stats)
	_command_system.bind_simulator(self)
	_command_system.bind_relationships(_relationship_system)
	_reproduction_system = ReproductionSystem.new()
	_reproduction_system.setup(agents, families, genealogy, _society_system, history, stats, _house_system, rng.get_stream("birth"), _sim_section("reproduction"), _sim_section("kinship"), _sim_section("agent"), next_agent_id)
	_reproduction_system.bind_active_agents(_active_agents)
	_care_system = CareSystem.new()
	_care_system.setup(_active_agents, families, genealogy, _society_system, history, stats, _resource_system, _sim_section("care"), _sim_section("kinship"), _sim_section("agent"), _sim_section("reproduction"))
	_agent_system.bind_care(_care_system)
	_residence_system = ResidenceSystem.new()
	_residence_system.setup(agents, families, genealogy, _society_system, _house_system, _care_system, history, stats, _sim_section("residence"))
	_residence_system.bind_active_agents(_active_agents)
	_residence_system.bind_agent_lookup(_agent_index)
	if _command_system != null:
		_command_system.bind_residence(_residence_system)
	_granary_system = GranarySystem.new()
	_granary_system.setup(map, _active_agents, _society_system, _resource_system, _pathfinder, history, stats, rng.get_stream("economy"), _sim_section("granary"))
	_agent_system.bind_granary(_granary_system, _society_system)
	_farm_system = FarmSystem.new()
	_farm_system.setup(map, _active_agents, _society_system, _resource_system, _pathfinder, history, stats, rng.get_stream("economy"), _sim_section("agriculture"), float(_env_cfg().get("food_multiplier", 1.0)))
	_agent_system.bind_farm(_farm_system)
	_facility_system = FacilitySystem.new()
	_facility_system.setup(map, _active_agents, _society_system, _resource_system, _pathfinder, history, stats, rng.get_stream("economy"), _sim_section("facilities"))
	_facility_system.bind_relationships(_relationship_system)
	_agent_system.bind_facility(_facility_system)
	_organization_system = OrganizationSystem.new()
	_organization_system.setup(agents, families, genealogy, _society_system, history, stats, _relationship_system, _house_system, rng.get_stream("events"), _sim_section("organization"))
	_organization_system.bind_active_agents(_active_agents)
	if _reproduction_system != null:
		_reproduction_system.bind_organization(_organization_system)
	if _command_system != null:
		_command_system.bind_organization(_organization_system)
	_achievement_system = AchievementSystem.new()
	_achievement_system.setup(agents, genealogy, _society_system, _organization_system, _care_system, history, stats, _sim_section("achievements"))
	# 统一绑定 id → Agent 索引，避免系统在每 tick 循环中线性查找居民
	_house_system.bind_agent_lookup(_agent_index)
	_agent_system.bind_agent_lookup(_agent_index)
	_society_system.bind_agent_lookup(_agent_index)
	_kinship_system.bind_agent_lookup(_agent_index)
	_reproduction_system.bind_agent_lookup(_agent_index)
	_care_system.bind_agent_lookup(_agent_index)
	_organization_system.bind_agent_lookup(_agent_index)
	_achievement_system.bind_agent_lookup(_agent_index)


func _quantize(value: float) -> float:
	return round(value * 10000.0) / 10000.0


func _init_genealogy_and_history(seed_value: int) -> void:
	history.configure(ticks_per_year())
	for agent_v in agents:
		var a: Agent = agent_v
		genealogy.register_node(a.id, a.alive)
	var env: Dictionary = DataManager.get_environment(environment_id)
	var env_name := str(env.get("name", environment_id))
	history.add_event(0, "world_created", "创世：在%s创造了一个新的世界（种子 %d），%d 位居民踏入这片土地。" % [env_name, seed_value, agents.size()])


func _init_society() -> void:
	_society_system.initialize_world(families, agents)
	var ids: Array = _society_system.clans.keys()
	ids.sort()
	for cid in ids:
		var clan: Clan = _society_system.clans[cid]
		history.add_event(0, "clan_founded", "氏族「%s」建立。" % clan.name, -1, -1, [], -1, -1, {"clan_id": clan.id})
	_assign_initial_surnames(ids)


## 初始人口取姓：同一氏族共用一姓，不同氏族尽量取不同姓氏；无氏族者按自身 id 取姓。
func _assign_initial_surnames(clan_ids: Array) -> void:
	var clan_surname: Dictionary = {}
	var used: Dictionary = {}
	for cid_v in clan_ids:
		var cid := int(cid_v)
		var idx := posmod(cid * 17 + 5, Agent.SURNAMES.size())
		var guard := 0
		while used.has(Agent.SURNAMES[idx]) and guard < Agent.SURNAMES.size():
			idx = (idx + 1) % Agent.SURNAMES.size()
			guard += 1
		var s := Agent.SURNAMES[idx]
		used[s] = true
		clan_surname[cid] = s
	for agent_v in agents:
		var a: Agent = agent_v
		if a.surname != "":
			continue
		var cid2 := a.clan_id
		if cid2 < 0 and not a.clan_ids.is_empty():
			cid2 = int(a.clan_ids[0])
		var surname := str(clan_surname.get(cid2, ""))
		if surname == "":
			surname = Agent.pick_surname(a.id)
		a.assign_surname(surname)


## 婚姻与继嗣/婚后居住结合：单系继嗣或从夫居/从妻居下，迁入方婚后加入配偶的氏族与世系，
## 从而改变其部落归属、外环颜色与图腾；双系/新居/双居等制度保持原有归属不变。
func _apply_marriage_affiliation(a_id: int, b_id: int, tick: int) -> void:
	if _society_system == null:
		return
	var a := find_agent(a_id)
	var b := find_agent(b_id)
	if a == null or b == null or not a.alive or not b.alive:
		return
	var inst := _society_system.institution_for_agent(a)
	if inst == null:
		return
	var move_to_husband := false
	var move_to_wife := false
	var rule_text := ""
	if inst.descent_rule == "patrilineal":
		move_to_husband = true
		rule_text = "父系继嗣"
	elif inst.descent_rule == "matrilineal":
		move_to_wife = true
		rule_text = "母系继嗣"
	elif inst.residence_rule == "virilocal":
		move_to_husband = true
		rule_text = "从夫居"
	elif inst.residence_rule == "uxorilocal":
		move_to_wife = true
		rule_text = "从妻居"
	if not move_to_husband and not move_to_wife:
		return
	var stayer: Agent = a
	var mover: Agent = b
	if move_to_husband:
		if a.sex == "male" and b.sex == "female":
			stayer = a
			mover = b
		elif b.sex == "male" and a.sex == "female":
			stayer = b
			mover = a
	elif move_to_wife:
		if a.sex == "female" and b.sex == "male":
			stayer = a
			mover = b
		elif b.sex == "female" and a.sex == "male":
			stayer = b
			mover = a
	if stayer.clan_id < 0 or mover.clan_id == stayer.clan_id:
		return
	if not _society_system.clans.has(stayer.clan_id):
		return
	var old_clan_id := mover.clan_id
	var old_clan: Clan = _society_system.clans.get(old_clan_id, null)
	var new_clan: Clan = _society_system.clans[stayer.clan_id]
	var old_tribe: Tribe = _society_system.tribe_of_clan(old_clan_id) if old_clan_id >= 0 else null
	var new_tribe: Tribe = _society_system.tribe_of_clan(new_clan.id)
	var old_totem: Totem = _society_system.totems.get(old_clan.totem_id, null) if old_clan != null else null
	var new_totem: Totem = _society_system.totems.get(new_clan.totem_id, null)
	_society_system.set_agent_clan(mover, new_clan.id)
	if _organization_system != null:
		_organization_system.reassign_agent_lineage(mover, stayer, tick)
	if history != null:
		history.add_event(
			tick, "marriage_affiliation_changed",
			"%s 婚后依%s加入氏族「%s」，部落改为「%s」，图腾改为「%s」。" % [
				mover.display_name(), rule_text,
				new_clan.name,
				new_tribe.name if new_tribe != null else "无",
				new_totem.name if new_totem != null else "无",
			],
			mover.x, mover.y, [mover.id, stayer.id], -1, new_clan.id,
			{
				"agent_id": mover.id, "spouse_id": stayer.id, "rule": rule_text,
				"from_clan": old_clan_id, "to_clan": new_clan.id,
				"from_tribe": old_tribe.id if old_tribe != null else -1,
				"to_tribe": new_tribe.id if new_tribe != null else -1,
				"from_totem": old_clan.totem_id if old_clan != null else -1,
				"to_totem": new_clan.totem_id,
			},
			WorldHistory.SOURCE_INSTITUTION
		)


## 年龄以 birth_tick 为权威记录，每 tick 由 (tick - birth_tick) / ticks_per_year 推导。
func _update_ages() -> void:
	var tps := float(ticks_per_year())
	for agent_v in _active_agents:
		var a: Agent = agent_v
		a.age = _quantize(float(tick - a.birth_tick) / tps)


## 统一死亡处理入口：标记死亡、移出活跃人口、清理实时引用、触发死亡事件并保留历史/谱系数据。
## 幂等：同一居民重复调用不会重复计数或重复写入历史。
func handle_agent_death(agent_id: int) -> bool:
	if _processed_deaths.has(agent_id):
		return false
	var a := find_agent(agent_id)
	if a == null:
		return false
	_processed_deaths[agent_id] = true
	if a.alive:
		a.alive = false
		if a.death_tick < 0:
			a.death_tick = tick
		if a.death_cause == "":
			a.death_cause = "unknown"
		a.state = Agent.STATE_DEAD
		a.long_term_goal = {}
		a.urgent_goal = {}
		a.gather_progress = 0.0
		a.move_progress = 0.0
		a.farm_progress = 0.0
	# 移出活跃人口与地图实时索引（历史 agents 保留）
	_active_agents.erase(a)
	if _resource_system != null:
		_resource_system.on_agent_death(a)
	# 谱系节点标记死亡，但所有亲子/伴侣/照料/组织历史继续保留
	genealogy.set_alive(a.id, false)
	stats["deaths"] = _quantize(float(stats.get("deaths", 0.0)) + 1.0)
	var fam := family_of(a)
	var fam_name := fam.name if fam != null else "无家族"
	var cause_text := "衰老" if a.death_cause == "old_age" else ("饥饿" if a.death_cause == "starvation" else a.death_cause)
	history.add_event(tick, "death", "%s（%s）因%s去世。" % [a.display_name(), fam_name, cause_text], a.x, a.y, [a.id], a.family_id, -1, {"cause": a.death_cause})
	if _care_system != null:
		_care_system.on_death(a, tick)
	if _kinship_system != null:
		_kinship_system.handle_death(a, tick)
	if _house_system != null:
		_house_system.prune_dead_residents()
	return true


## 每 tick 检查活跃人口中是否出现死亡（包括外部直接设置 alive=false），逐个走统一死亡处理。
func _record_deaths() -> void:
	for i in range(_active_agents.size() - 1, -1, -1):
		var a: Agent = _active_agents[i]
		if not a.alive:
			handle_agent_death(a.id)


## 初始化资源账目：初始总量 = 地图资源 + Agent 携带资源。
func _world_wood_total() -> float:
	var granary_wood := _granary_system.wood_in_granaries() if _granary_system != null else 0.0
	var facility_wood := _facility_system.wood_in_facilities() if _facility_system != null else 0.0
	return _resource_system.map_wood_total() + _resource_system.agents_wood_total() + _house_system.wood_in_houses() + granary_wood + facility_wood


func _init_stats() -> void:
	var f := _quantize(_resource_system.map_food_total() + _resource_system.agents_food_total() + (_granary_system.total_stored_food() if _granary_system != null else 0.0))
	var w := _quantize(_world_wood_total())
	stats["initial_food"] = f
	stats["initial_wood"] = w
	stats["total_food"] = f
	stats["total_wood"] = w
	for key in STAT_KEYS:
		if not stats.has(key):
			stats[key] = 0.0


func _normalize_stats() -> void:
	for key in STAT_KEYS:
		if not stats.has(key):
			stats[key] = 0.0
		else:
			stats[key] = _quantize(float(stats[key]))


func _update_stats() -> void:
	var granary_food := _granary_system.total_stored_food() if _granary_system != null else 0.0
	stats["total_food"] = _quantize(_resource_system.map_food_total() + _resource_system.agents_food_total() + granary_food)
	stats["granary_food_stored"] = _quantize(granary_food)
	stats["granary_wood"] = _quantize(_granary_system.wood_in_granaries() if _granary_system != null else 0.0)
	stats["facility_wood"] = _quantize(_facility_system.wood_in_facilities() if _facility_system != null else 0.0)
	stats["house_wood"] = _quantize(_house_system.wood_in_houses())
	stats["total_wood"] = _quantize(_world_wood_total())


func _spawn_initial_population() -> void:
	var pop_cfg: Dictionary = _sim_section("population")
	var agent_cfg: Dictionary = _sim_section("agent")
	var pop_rng := rng.get_stream("population")
	var family_defs: Array = []
	var fam_value: Variant = _sim_cfg.get("families", [])
	if fam_value is Array:
		family_defs = fam_value
	var anchors: Array = _pick_family_anchors(family_defs.size(), int(agent_cfg.get("family_anchor_spacing", 14)))
	var max_health := float(agent_cfg.get("max_health", 100.0))
	var start_hunger := float(agent_cfg.get("start_hunger", 22.0))
	var child_ratio := float(pop_cfg.get("child_ratio", 0.15))
	var spawn_radius := int(agent_cfg.get("family_spawn_radius", 3))

	for fi in range(family_defs.size()):
		var def: Dictionary = family_defs[fi]
		var family := Family.new()
		family.id = int(def.get("id", fi))
		family.name = str(def.get("name", "家族 %d" % (fi + 1)))
		family.color = Color(str(def.get("color", "#ffffff")))
		families[family.id] = family
		var anchor: Vector2i = anchors[fi] if fi < anchors.size() else Vector2i(map.width / 2, map.height / 2)
		var size := int(def.get("size", 5))
		for m in range(size):
			var cell := _find_spawn_cell(anchor, spawn_radius, pop_rng)
			var agent := Agent.new()
			agent.id = next_agent_id
			next_agent_id += 1
			agent.family_id = family.id
			agent.x = cell.x
			agent.y = cell.y
			agent.anchor_x = cell.x
			agent.anchor_y = cell.y
			agent.age = _roll_initial_age(pop_cfg, pop_rng, child_ratio)
			# 年龄权威记录：初始人口在世界开始前出生
			agent.birth_tick = -int(round(agent.age * float(ticks_per_year())))
			var sex_ratio_female := float(_sim_section("kinship").get("sex_ratio_female", 0.5))
			agent.sex = "female" if pop_rng.randf() < sex_ratio_female else "male"
			agent.name = Agent.generate_name(agent.id, agent.sex)
			var rep_cfg := _sim_section("reproduction")
			var gamete_sexes: Variant = rep_cfg.get("gamete_capable_sexes", ["female", "male"])
			var gestation_sexes: Variant = rep_cfg.get("gestation_capable_sexes", ["female"])
			agent.gamete_capable = gamete_sexes is Array and (gamete_sexes as Array).has(agent.sex)
			agent.gestation_capable = gestation_sexes is Array and (gestation_sexes as Array).has(agent.sex)
			agent.pregnancy_due_tick = -1
			agent.last_birth_tick = -100000
			agent.health = max_health
			agent.hunger = start_hunger
			agents.append(agent)
			family.member_ids.append(agent.id)


func _pick_family_anchors(count: int, spacing: int) -> Array:
	var anchors: Array = []
	if count <= 0:
		return anchors
	var candidates: Array = []
	for y in range(map.height):
		for x in range(map.width):
			if not map.is_passable(x, y):
				continue
			var i := map.idx(x, y)
			var score := map.food[i] * 0.6 + map.wood[i] * 0.15 + map.fertility[i] * 3.0
			candidates.append({"cell": Vector2i(x, y), "score": score})
	candidates.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if absf(float(a["score"]) - float(b["score"])) < 0.0001:
			return a["cell"] < b["cell"]
		return float(a["score"]) > float(b["score"])
	)
	for cand in candidates:
		if anchors.size() >= count:
			break
		var cell: Vector2i = cand["cell"]
		var too_close := false
		for a in anchors:
			var ac: Vector2i = a
			if absi(ac.x - cell.x) + absi(ac.y - cell.y) < spacing:
				too_close = true
				break
		if not too_close:
			anchors.append(cell)
	# 地图过小时放宽间距要求
	if anchors.size() < count:
		for cand in candidates:
			if anchors.size() >= count:
				break
			var cell: Vector2i = cand["cell"]
			if not anchors.has(cell):
				anchors.append(cell)
	return anchors


func _find_spawn_cell(anchor: Vector2i, radius: int, pop_rng: RandomNumberGenerator) -> Vector2i:
	for attempt in range(24):
		var dx := pop_rng.randi_range(-radius, radius)
		var dy := pop_rng.randi_range(-radius, radius)
		var cx := clampi(anchor.x + dx, 0, map.width - 1)
		var cy := clampi(anchor.y + dy, 0, map.height - 1)
		if map.is_passable(cx, cy):
			return Vector2i(cx, cy)
	return anchor


func _roll_initial_age(pop_cfg: Dictionary, pop_rng: RandomNumberGenerator, child_ratio: float) -> float:
	if pop_rng.randf() < child_ratio:
		return float(pop_rng.randi_range(int(pop_cfg.get("child_age_min", 4)), int(pop_cfg.get("child_age_max", 12))))
	return float(pop_rng.randi_range(int(pop_cfg.get("adult_age_min", 17)), int(pop_cfg.get("adult_age_max", 46))))


## 固定时间步。执行顺序（不可随意调整）：
## 1 年龄推导 → 1b 资源再生 → 1c 住房需求维护（取消多余在建项目）→ 2 紧急需求判断 → 3 长期目标决策 → 4 移动
## → 5 采集 → 5b 建造 → 6 进食 → 7 饥饿增长 → 8 健康变化 → 9 死亡检查与房屋居住者清理、谱系死亡同步
## → 9b 伴侣死亡收尾 → 9c 妊娠推进/分娩（新生儿本 tick 不参与行为）→ 9d 接触与熟悉度更新 → 9e 伴侣形成判定 → 10 统计核算
var perf_last_tick_usec: int = 0
var perf_avg_tick_usec: float = 0.0


## 开发/性能观察快照：活跃人口、历史人口与主要组织/事件规模（不参与模拟）
func performance_snapshot() -> Dictionary:
	var org := _organization_system
	return {
		"active_population": _active_agents.size(),
		"historical_population": agents.size(),
		"events": history.events.size() if history != null else 0,
		"lineages": org.lineages.size() if org != null else 0,
		"clans": _society_system.clans.size() if _society_system != null else 0,
		"tribes": _society_system.tribes.size() if _society_system != null else 0,
		"render_entities": _active_agents.size(),
		"last_tick_usec": perf_last_tick_usec,
		"avg_tick_usec": _quantize(perf_avg_tick_usec),
	}


func step() -> void:
	if map == null or _agent_system == null or _resource_system == null or _house_system == null:
		return
	var t_start := Time.get_ticks_usec()
	tick += 1
	_update_ages()
	_resource_system.regenerate(tick)
	_house_system.maintain(tick)
	_reproduction_system.next_agent_id = next_agent_id
	_reproduction_system.update_conceptions(tick)
	_agent_system.decide_and_move(tick)
	_agent_system.gather(tick)
	_agent_system.build(tick)
	_agent_system.farm(tick)
	_granary_system.handle_actions(tick)
	_facility_system.handle_actions(tick)
	_farm_system.update_growth(tick)
	_facility_system.update_use(tick)
	# 有效互动检测：在采集/建造之后、进食之前（此时劳动状态仍保留）
	_relationship_system.update_interactions(tick)
	_agent_system.eat(tick)
	# B2-2 照料：同步照料关系并真实转移食物（在饥饿/健康结算之前）
	_care_system.sync(tick)
	_care_system.feed_dependents(tick)
	_agent_system.update_hunger(tick)
	_agent_system.update_health(tick)
	_agent_system.check_deaths(tick)
	_record_deaths()
	# 妊娠推进与分娩：在行为/生存阶段之后执行，新生儿出生当 tick 不参与行动与饥饿/健康结算
	var prev_agent_count := agents.size()
	_reproduction_system.update_pregnancies(tick)
	# 将本 tick 新出生的居民登记到历史索引与活跃人口
	for i in range(prev_agent_count, agents.size()):
		var newborn: Agent = agents[i]
		_agent_index[newborn.id] = newborn
		if newborn.alive and not _active_agents.has(newborn):
			_active_agents.append(newborn)
	next_agent_id = maxi(next_agent_id, _reproduction_system.next_agent_id)
	_relationship_system.update_contacts(tick)
	_kinship_system.update_partnerships(tick)
	for marriage_v in _kinship_system.take_new_marriages():
		var m: Dictionary = marriage_v
		_apply_marriage_affiliation(int(m["a"]), int(m["b"]), tick)
		if _residence_system != null:
			_residence_system.arrange_after_marriage(int(m["a"]), int(m["b"]), tick, WorldHistory.SOURCE_INSTITUTION)
	# B3 社会组织演化：固定周期评估世系/氏族/部落的形成、分裂、联合、吸纳与解体
	_organization_system.update(tick)
	if _achievement_system != null:
		_achievement_system.update(tick)
	_update_stats()
	perf_last_tick_usec = Time.get_ticks_usec() - t_start
	perf_avg_tick_usec = perf_avg_tick_usec * 0.95 + float(perf_last_tick_usec) * 0.05


func year() -> int:
	var tpy := maxi(int(_sim_section("simulation").get("ticks_per_year", 20)), 1)
	return tick / tpy


func ticks_per_year() -> int:
	return maxi(int(_sim_section("simulation").get("ticks_per_year", 20)), 1)


func active_agents() -> Array:
	return _active_agents


func alive_count() -> int:
	return _active_agents.size()


func find_agent(agent_id: int) -> Agent:
	return _agent_index.get(agent_id, null)


func family_of(agent: Agent) -> Family:
	if families.has(agent.family_id):
		return families[agent.family_id]
	return null


func pathfinder() -> Pathfinder:
	return _pathfinder


func resource_system() -> ResourceSystem:
	return _resource_system


func house_system() -> HouseSystem:
	return _house_system


func relationship_system() -> RelationshipSystem:
	return _relationship_system


func kinship_system() -> KinshipSystem:
	return _kinship_system


func society_system() -> SocietySystem:
	return _society_system


func reproduction_system() -> ReproductionSystem:
	return _reproduction_system


func care_system() -> CareSystem:
	return _care_system


func residence_system() -> ResidenceSystem:
	return _residence_system


func achievement_system() -> AchievementSystem:
	return _achievement_system


func granary_system() -> GranarySystem:
	return _granary_system


func farm_system() -> FarmSystem:
	return _farm_system


func facility_system() -> FacilitySystem:
	return _facility_system


func organization_system() -> OrganizationSystem:
	return _organization_system


## 幼年/新生儿数量（存活且年龄低于成长年龄；临时生存规则下的被抚养人）
func dependent_count() -> int:
	var growth := float(_sim_section("reproduction").get("newborn_growth_age", 0.0))
	if growth <= 0.0:
		return 0
	var count := 0
	for agent_v in _active_agents:
		var a: Agent = agent_v
		if a.age < growth:
			count += 1
	return count


func active_pregnancy_count() -> int:
	return _reproduction_system.active_count() if _reproduction_system != null else 0


func death_count() -> int:
	return maxi(agents.size() - _active_agents.size(), 0)


## 人口统计摘要（供 HUD 与测试读取，只读查询）
func population_summary() -> Dictionary:
	return {
		"alive": alive_count(),
		"newborns": dependent_count(),
		"pregnancies": active_pregnancy_count(),
		"deaths": death_count(),
		"houses": _house_system.completed_count() if _house_system != null else 0,
		"granaries": _granary_system.completed_count() if _granary_system != null else 0,
		"farms": _farm_system.completed_count() if _farm_system != null else 0,
		"facilities": _facility_system.completed_count() if _facility_system != null else 0,
	}


## 玩家干预统一入口：所有上帝视角操作经此执行并写入 player_intervention 历史。
func execute_command(cmd: Dictionary) -> Dictionary:
	if _command_system == null:
		return {"ok": false, "error": "模拟尚未就绪"}
	var result := _command_system.execute(cmd, tick)
	if bool(result.get("ok", false)):
		# 供氏族活动区域等只读图层做事件触发刷新，不参与模拟逻辑
		intervention_revision += 1
	return result


## 上帝之手：创造一个指定姓名/性别/年龄/氏族的新个体。不预设伴侣或子女，后续关系交由模拟系统。
func god_create_agent(custom_name: String, sex: String, age: float, clan_id: int) -> Dictionary:
	if _society_system == null or _agent_system == null or map == null:
		return {"ok": false, "error": "模拟尚未就绪"}
	if sex != "female" and sex != "male":
		return {"ok": false, "error": "性别无效：%s" % sex}
	if clan_id >= 0 and not _society_system.clans.has(clan_id):
		return {"ok": false, "error": "氏族不存在：%d" % clan_id}
	var clamped_age := clampf(age, 0.0, 90.0)
	var agent := Agent.new()
	agent.id = next_agent_id
	next_agent_id += 1
	# 落点与家族：优先落在所选氏族现有成员附近，无氏族者落在地图中心区域
	var anchor := Vector2i(map.width / 2, map.height / 2)
	var family_id := -1
	var surname := ""
	if clan_id >= 0:
		var clan: Clan = _society_system.clans[clan_id]
		for mid_v in clan.member_ids:
			var m: Agent = _agent_index.get(int(mid_v), null)
			if m == null or not m.alive:
				continue
			anchor = Vector2i(m.anchor_x, m.anchor_y)
			if family_id < 0:
				family_id = m.family_id
			if surname == "" and m.surname != "":
				surname = m.surname
			if family_id >= 0 and surname != "":
				break
	if family_id < 0 and not families.is_empty():
		var fids: Array = families.keys()
		fids.sort()
		family_id = int(fids[0])
	var pop_rng := rng.get_stream("population")
	var cell := _find_spawn_cell(anchor, int(_sim_section("agent").get("family_spawn_radius", 3)), pop_rng)
	agent.x = cell.x
	agent.y = cell.y
	agent.anchor_x = cell.x
	agent.anchor_y = cell.y
	agent.family_id = family_id
	agent.sex = sex
	agent.age = clamped_age
	agent.birth_tick = tick - int(round(clamped_age * float(ticks_per_year())))
	var rep_cfg := _sim_section("reproduction")
	var gamete_sexes: Variant = rep_cfg.get("gamete_capable_sexes", ["female", "male"])
	var gestation_sexes: Variant = rep_cfg.get("gestation_capable_sexes", ["female"])
	agent.gamete_capable = gamete_sexes is Array and (gamete_sexes as Array).has(sex)
	agent.gestation_capable = gestation_sexes is Array and (gestation_sexes as Array).has(sex)
	agent.health = float(_sim_section("agent").get("max_health", 100.0))
	agent.hunger = float(_sim_section("agent").get("start_hunger", 22.0))
	agent.pregnancy_due_tick = -1
	agent.last_birth_tick = -100000
	agent.alive = true
	agent.state = Agent.STATE_IDLE
	if surname == "":
		surname = Agent.pick_surname(agent.id)
	agent.surname = surname
	var trimmed := custom_name.strip_edges()
	agent.name = trimmed if trimmed != "" else Agent.generate_name(agent.id, sex, surname)
	agents.append(agent)
	_agent_index[agent.id] = agent
	_active_agents.append(agent)
	genealogy.register_node(agent.id, true)
	var fam: Family = families.get(family_id, null)
	if fam != null and not fam.member_ids.has(agent.id):
		fam.member_ids.append(agent.id)
	if clan_id >= 0:
		_society_system.set_agent_clan(agent, clan_id)
	return {"ok": true, "agent": agent}


## 上帝之手：调整世界允许的婚姻形式（同步到亲属系统，仅影响之后形成的婚姻）。
func god_set_marriage_forms(forms: Array) -> bool:
	if _kinship_system == null:
		return false
	var normalized := KinshipInstitution.normalize_allowed_marriage_forms(forms)
	_allowed_marriage_forms = normalized
	_world_cfg["allowed_marriage_forms"] = normalized.duplicate()
	_kinship_system.set_allowed_marriage_forms(normalized)
	return true


## 上帝之手：资源丰歉。ratio 为相对地形上限的比例（1.0 丰沛 / 0.5 平常 / 0.15 枯竭）。
func god_adjust_resources(kind: String, ratio: float) -> Dictionary:
	if map == null or _resource_system == null:
		return {"ok": false, "error": "世界尚未就绪"}
	if kind != "food" and kind != "wood":
		return {"ok": false, "error": "未知资源类型：%s" % kind}
	var r := clampf(ratio, 0.0, 1.0)
	var before := 0.0
	var after := 0.0
	var cells := 0
	for y in range(map.height):
		for x in range(map.width):
			var i := map.idx(x, y)
			if kind == "food":
				before += map.food[i]
				var cap := _resource_system.food_cap_at(x, y)
				map.food[i] = maxf(0.0, minf(cap * r, cap))
				after += map.food[i]
			else:
				before += map.wood[i]
				var cap2 := _resource_system.wood_cap_at(x, y)
				map.wood[i] = maxf(0.0, minf(cap2 * r, cap2))
				after += map.wood[i]
			cells += 1
	return {"ok": true, "cells": cells, "before": before, "after": after}


## 上帝之手：指定氏族或部落迁往地图某一区域。成员放下原有住所与聚落归属，在新区域重新生活。
func god_migrate_organization(org_type: String, org_id: int, region: String) -> Dictionary:
	if map == null or _society_system == null:
		return {"ok": false, "error": "世界尚未就绪"}
	var members: Array = []
	var label := ""
	if org_type == "clan":
		var clan: Clan = _society_system.clans.get(org_id, null)
		if clan == null or not clan.is_active():
			return {"ok": false, "error": "氏族不存在或已解散"}
		label = clan.name
		for mid_v in clan.member_ids:
			var a: Agent = _agent_index.get(int(mid_v), null)
			if a != null and a.alive:
				members.append(a)
	elif org_type == "tribe":
		var tribe: Tribe = _society_system.tribes.get(org_id, null)
		if tribe == null or not tribe.is_active():
			return {"ok": false, "error": "部落不存在或已解散"}
		label = tribe.name
		for cid_v in tribe.clan_ids:
			var c: Clan = _society_system.clans.get(int(cid_v), null)
			if c == null:
				continue
			for mid_v in c.member_ids:
				var a2: Agent = _agent_index.get(int(mid_v), null)
				if a2 != null and a2.alive and not members.has(a2):
					members.append(a2)
	else:
		return {"ok": false, "error": "未知组织类型：%s" % org_type}
	if members.is_empty():
		return {"ok": false, "error": "该群体没有在世成员"}
	var target := _region_target_cell(region)
	if target.x < 0:
		return {"ok": false, "error": "目标区域没有可居住的土地"}
	var pop_rng := rng.get_stream("population")
	var moved := 0
	for agent_v in members:
		var a3: Agent = agent_v
		if a3.house_id >= 0 and _house_system != null:
			var old_house: House = _house_system.house_by_id(a3.house_id)
			if old_house != null:
				old_house.resident_ids.erase(a3.id)
		a3.house_id = -1
		a3.settlement_id = -1
		var cell := _find_spawn_cell(target, 3 + moved / 4, pop_rng)
		a3.x = cell.x
		a3.y = cell.y
		a3.anchor_x = cell.x
		a3.anchor_y = cell.y
		a3.long_term_goal = {}
		a3.urgent_goal = {}
		a3.gather_progress = 0.0
		a3.farm_progress = 0.0
		a3.move_progress = 0.0
		a3.state = Agent.STATE_IDLE
		moved += 1
	return {"ok": true, "moved": moved, "target": target, "label": label}


## 目标区域中心点（north / south / west / east / center）附近最近的可通行格；无可用格返回 (-1,-1)。
func _region_target_cell(region: String) -> Vector2i:
	var cx := map.width / 2
	var cy := map.height / 2
	match region:
		"north":
			cy = int(round(float(map.height) * 0.16))
		"south":
			cy = int(round(float(map.height) * 0.84))
		"west":
			cx = int(round(float(map.width) * 0.16))
		"east":
			cx = int(round(float(map.width) * 0.84))
		_:
			pass
	cx = clampi(cx, 0, map.width - 1)
	cy = clampi(cy, 0, map.height - 1)
	if map.is_passable(cx, cy):
		return Vector2i(cx, cy)
	var max_radius := maxi(map.width, map.height)
	for radius in range(1, max_radius + 1):
		for dy in range(-radius, radius + 1):
			for dx in range(-radius, radius + 1):
				if absi(dx) != radius and absi(dy) != radius:
					continue
				var x := cx + dx
				var y := cy + dy
				if map.is_passable(x, y):
					return Vector2i(x, y)
	return Vector2i(-1, -1)


func to_dict() -> Dictionary:
	var fam_out: Dictionary = {}
	for key in families.keys():
		fam_out[str(key)] = (families[key] as Family).to_dict()
	var agent_out: Array = []
	for agent in agents:
		agent_out.append((agent as Agent).to_dict())
	return {
		"tick": tick,
		"next_agent_id": next_agent_id,
		"environment_id": environment_id,
		"evolution_mode": evolution_mode,
		"allowed_marriage_forms": _allowed_marriage_forms.duplicate(),
		"map": map.to_dict(),
		"families": fam_out,
		"agents": agent_out,
		"houses": _house_system.to_dict(),
		"genealogy": genealogy.to_dict(),
		"relationships": _relationship_system.to_dict(),
		"society": _society_system.to_dict(),
		"reproduction": _reproduction_system.to_dict(),
		"care": _care_system.to_dict(),
		"granaries": _granary_system.to_dict(),
		"farms": _farm_system.to_dict(),
		"facilities": _facility_system.to_dict(),
		"organizations": _organization_system.to_dict(),
		"achievements": _achievement_system.to_dict() if _achievement_system != null else {},
		"history": history.to_dict(),
		"stats": stats.duplicate(),
	}
