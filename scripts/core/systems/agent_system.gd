class_name AgentSystem
extends RefCounted
## 居民行动与调度：双层决策（紧急需求中断 + 持久长期目标）+ 有限状态机 + 采集/进食/生存。
## 每个阶段都按 Agent id 顺序处理，保证相同种子下随机序列与结果完全一致。

const GOAL_GATHER_FOOD := "gather_food"
const GOAL_GATHER_WOOD := "gather_wood"
const GOAL_SEEK_FOOD := "seek_food"
const GOAL_BUILD := "build_house"
const GOAL_HOME := "home"
const GOAL_REST := "rest"
const GOAL_IDLE := "idle"
const GOAL_EAT := "eat"
const GOAL_CARE_RETURN := "care_return"
const GOAL_BUILD_GRANARY := "build_granary"
const GOAL_DEPOSIT_FOOD := "deposit_food"
const GOAL_WITHDRAW_FOOD := "withdraw_food"
const GOAL_FARM_PLANT := "farm_plant"
const GOAL_FARM_HARVEST := "farm_harvest"
const GOAL_BUILD_FACILITY := "build_facility"
const GOAL_ATTEND_GATHERING := "attend_gathering"

var _map: WorldMap
var _agents: Array
var _families: Dictionary
var _rng: RandomNumberGenerator
var _pathfinder: Pathfinder
var _cfg: Dictionary
var _resources: ResourceSystem
var _houses: HouseSystem
## 生育配置：幼年成长年龄、临时新生儿生存规则、妊娠移动系数
var _newborn_growth_age: float = 0.0
var _newborn_subsistence_enabled: bool = true
var _newborn_food_per_tick: float = 0.03
var _newborn_subsistence_radius: int = 3
var _pregnancy_speed_factor: float = 1.0
## 最大寿命（年）：>0 时居民到龄自然死亡（快速演化用于人口更替；正常模式为 0 关闭）
var _max_lifespan_years: float = 0.0
## 本 tick 未获得临时生存补给的幼年居民（附近无食物时按普通饥饿规则受损）
var _unsupplied_dependents: Dictionary = {}
## 照料系统引用（B2-2：照料者返回幼童身边、幼年是否已获真实食物补给）
var _care: CareSystem = null
## 粮仓系统引用（C 阶段：建造粮仓、存入/取出食物）
var _granaries: GranarySystem = null
var _society: SocietySystem = null
## 农业系统引用（D 阶段：开垦、播种、收获）
var _farms: FarmSystem = null
## 社会基础设施引用（E 阶段：公共场所/工坊/祭祀场所）
var _facilities: FacilitySystem = null
## 居民 id → Agent 索引（由 WorldSimulator 绑定，避免每 tick 线性查找）
var _agent_lookup: Dictionary = {}


func bind_agent_lookup(lookup: Dictionary) -> void:
	_agent_lookup = lookup


func bind_care(care_system: CareSystem) -> void:
	_care = care_system


func bind_granary(granary_system: GranarySystem, society_system: SocietySystem = null) -> void:
	_granaries = granary_system
	_society = society_system


func bind_farm(farm_system: FarmSystem) -> void:
	_farms = farm_system


func bind_facility(facility_system: FacilitySystem) -> void:
	_facilities = facility_system


func setup(map: WorldMap, agents: Array, families: Dictionary, rng: RandomNumberGenerator, pathfinder: Pathfinder, cfg: Dictionary, resources: ResourceSystem, houses: HouseSystem, reproduction_cfg: Dictionary = {}) -> void:
	_map = map
	_agents = agents
	_families = families
	_rng = rng
	_pathfinder = pathfinder
	_resources = resources
	_houses = houses
	_unsupplied_dependents.clear()
	set_configs(cfg, reproduction_cfg)


## 刷新生效配置（切换演化模式时调用，不重置居民状态）。
func set_configs(agent_cfg: Dictionary, reproduction_cfg: Dictionary = {}) -> void:
	_cfg = agent_cfg
	_newborn_growth_age = float(reproduction_cfg.get("newborn_growth_age", 0.0))
	_newborn_subsistence_enabled = bool(reproduction_cfg.get("newborn_subsistence_enabled", true))
	_newborn_food_per_tick = float(reproduction_cfg.get("newborn_food_per_tick", 0.03))
	_newborn_subsistence_radius = maxi(int(reproduction_cfg.get("newborn_subsistence_radius", 3)), 0)
	_pregnancy_speed_factor = float(reproduction_cfg.get("pregnancy_speed_factor", 1.0))
	_max_lifespan_years = float(agent_cfg.get("max_lifespan_years", 0.0))


## 幼年/新生儿：年龄低于成长年龄，不执行成年行为；生存按临时规则处理（见 update_hunger/update_health）。
func _is_dependent(agent: Agent) -> bool:
	return _newborn_growth_age > 0.0 and agent.age < _newborn_growth_age


# ============ 阶段 2-4：紧急需求判断、长期目标决策与移动 ============

func decide_and_move(tick: int) -> void:
	for agent in _agents:
		if not agent.alive:
			continue
		if _is_dependent(agent):
			# 幼年居民不参与成年目标决策与移动，停留在出生/住所位置
			if agent.state != Agent.STATE_DEPENDENT or not agent.long_term_goal.is_empty() or not agent.urgent_goal.is_empty():
				agent.long_term_goal = {}
				agent.urgent_goal = {}
				agent.gather_progress = 0.0
				agent.move_progress = 0.0
				agent.state = Agent.STATE_DEPENDENT
			continue
		if _needs_urgent(agent):
			_update_urgent(agent, tick)
		else:
			if not agent.urgent_goal.is_empty():
				# 紧急需求解除：丢弃紧急目标，恢复原先保留的长期目标
				agent.urgent_goal = {}
				agent.gather_progress = 0.0
				agent.move_progress = 0.0
				agent.state = Agent.STATE_IDLE
				# 已在目标点的长期目标重新计时停留，避免刚恢复就被判定完成
				if not agent.long_term_goal.is_empty() and int(agent.long_term_goal.get("arrived_tick", -1)) >= 0:
					agent.long_term_goal["arrived_tick"] = tick
			_update_long_term(agent, tick)


func _needs_urgent(agent: Agent) -> bool:
	var urgent_hunger := float(_cfg.get("hunger_urgent", 80.0))
	var danger_health := float(_cfg.get("health_danger", 30.0))
	return agent.hunger >= urgent_hunger or agent.health <= danger_health


func _update_urgent(agent: Agent, tick: int) -> void:
	agent.state = Agent.STATE_URGENT
	var eat_min := float(_cfg.get("eat_amount", 1.0)) * 0.25
	if not agent.urgent_goal.is_empty():
		var utype := str(agent.urgent_goal.get("type", ""))
		if utype == GOAL_EAT and agent.carrying_food < eat_min:
			agent.urgent_goal = {}
		elif not _goal_valid(agent, agent.urgent_goal, tick):
			agent.urgent_goal = {}
			agent.gather_progress = 0.0
			agent.move_progress = 0.0
	if agent.urgent_goal.is_empty():
		var goal := _create_urgent_goal(agent, tick)
		if goal.is_empty():
			return
		agent.urgent_goal = goal
		agent.gather_progress = 0.0
		agent.move_progress = 0.0
	if str(agent.urgent_goal.get("type", "")) == GOAL_EAT:
		return
	_advance_goal(agent, tick, true)


func _create_urgent_goal(agent: Agent, tick: int) -> Dictionary:
	var eat_min := float(_cfg.get("eat_amount", 1.0)) * 0.25
	if agent.hunger >= float(_cfg.get("hunger_urgent", 80.0)):
		if agent.carrying_food >= eat_min:
			return {
				"type": GOAL_EAT,
				"target": agent.cell(),
				"path": [],
				"path_index": 0,
				"created_tick": tick,
				"expires_tick": tick + 10,
				"arrived_tick": tick,
				"hold_ticks": 1,
			}
		var granary := _granary_for_withdraw(agent, 0.001)
		if granary != null:
			var g_goal := _make_granary_goal(agent, tick, granary, GOAL_WITHDRAW_FOOD, int(_cfg.get("urgent_expire_ticks", 120)))
			if not g_goal.is_empty():
				return g_goal
		var target := _pick_resource_target(agent, "food", int(_cfg.get("urgent_radius", 14)), int(_cfg.get("urgent_candidates", 12)), true)
		if target == Vector2i(-1, -1):
			return {}
		var path: Array = _pathfinder.find_path(agent.cell(), target)
		if path.is_empty():
			return {}
		return {
			"type": GOAL_SEEK_FOOD,
			"target": target,
			"path": path,
			"path_index": 1 if path.size() > 1 else 0,
			"created_tick": tick,
			"expires_tick": tick + int(_cfg.get("urgent_expire_ticks", 80)),
			"arrived_tick": -1,
		}
	# 健康危险且没有严重饥饿：原地休息
	return _make_stay_goal(agent, tick, GOAL_REST, int(_cfg.get("rest_max_ticks", 80)))


func _update_long_term(agent: Agent, tick: int) -> void:
	if agent.long_term_goal.is_empty() or not _goal_valid(agent, agent.long_term_goal, tick):
		agent.long_term_goal = {}
		agent.gather_progress = 0.0
		agent.move_progress = 0.0
		_choose_long_term_goal(agent, tick)
		if agent.long_term_goal.is_empty():
			agent.state = Agent.STATE_RESTING
			return
	_advance_goal(agent, tick, false)


func _goal_valid(agent: Agent, goal: Dictionary, tick: int) -> bool:
	if goal.is_empty():
		return false
	var expires := int(goal.get("expires_tick", 0))
	if expires > 0 and tick > expires:
		return false
	var target: Variant = goal.get("target", null)
	if not (target is Vector2i):
		return false
	if not _map.in_bounds(target.x, target.y) or not _map.is_passable(target.x, target.y):
		return false
	var gtype := str(goal.get("type", ""))
	var idx := _map.idx(target.x, target.y)
	if gtype == GOAL_GATHER_FOOD or gtype == GOAL_SEEK_FOOD:
		if float(_map.food[idx]) < float(_cfg.get("food_seek_min", 0.08)):
			return false
	elif gtype == GOAL_GATHER_WOOD:
		if float(_map.wood[idx]) < float(_cfg.get("wood_seek_min", 0.2)):
			return false
		if str(goal.get("purpose", "")) == "build":
			# 建造用途的采木目标：家族没有在建项目时失效
			var family: Family = _families.get(agent.family_id, null)
			if family == null or _houses.first_project_of(family.id) == null:
				return false
		elif str(goal.get("purpose", "")) == "build_granary":
			# 粮仓建造用途的采木目标：氏族没有在建粮仓时失效
			if _granaries == null or _granaries.project_of_clan(agent.clan_id) == null:
				return false
		elif str(goal.get("purpose", "")) == "build_facility":
			if _facilities == null or _facilities.project_of_clan(agent.clan_id) == null:
				return false
	elif gtype == GOAL_BUILD:
		var house: House = _houses.house_at(target.x, target.y)
		if house == null or house.is_complete() or house.id != int(goal.get("house_id", -1)):
			return false
	elif gtype == GOAL_HOME:
		if agent.house_id < 0 or _houses.house_by_id(agent.house_id) == null:
			return false
	elif gtype == GOAL_CARE_RETURN:
		var dep_id := int(goal.get("dependent_id", -1))
		var dep := _find_agent(dep_id)
		if dep == null or not dep.alive:
			return false
		if _care == null or _care.caregiver_of(dep_id) != agent.id:
			return false
	elif gtype == GOAL_BUILD_GRANARY:
		if _granaries == null:
			return false
		var g := _granaries.granary_by_id(int(goal.get("granary_id", -1)))
		if g == null or g.is_complete():
			return false
	elif gtype == GOAL_DEPOSIT_FOOD or gtype == GOAL_WITHDRAW_FOOD:
		if _granaries == null:
			return false
		var g2 := _granaries.granary_by_id(int(goal.get("granary_id", -1)))
		if g2 == null or not g2.is_complete():
			return false
	elif gtype == GOAL_FARM_PLANT:
		if _farms == null:
			return false
		var f := _farms.farm_by_id(int(goal.get("farm_id", -1)))
		if f == null or f.state != Farm.STATE_EMPTY:
			return false
		if agent.carrying_food < _farms.seed_food() - 0.0001:
			return false
	elif gtype == GOAL_FARM_HARVEST:
		if _farms == null:
			return false
		var f2 := _farms.farm_by_id(int(goal.get("farm_id", -1)))
		if f2 == null or f2.state != Farm.STATE_RIPE:
			return false
	elif gtype == GOAL_BUILD_FACILITY:
		if _facilities == null:
			return false
		var fac := _facilities.facility_by_id(int(goal.get("facility_id", -1)))
		if fac == null or fac.is_complete():
			return false
	elif gtype == GOAL_ATTEND_GATHERING:
		if _facilities == null or not _facilities.in_gathering_window(tick):
			return false
		var site := _facilities.facility_by_id(int(goal.get("facility_id", -1)))
		if site == null or not site.is_complete():
			return false
	return true


func _find_agent(agent_id: int) -> Agent:
	if not _agent_lookup.is_empty():
		return _agent_lookup.get(agent_id, null)
	for agent_v in _agents:
		var a: Agent = agent_v
		if a.id == agent_id:
			return a
	return null


func _clan_alive_count(clan_id: int) -> int:
	if _society == null:
		return 0
	var clan: Clan = _society.clans.get(clan_id, null)
	if clan == null:
		return 0
	var count := 0
	for mid_v in clan.member_ids:
		var a := _find_agent(int(mid_v))
		if a != null and a.alive:
			count += 1
	return count


func _choose_long_term_goal(agent: Agent, tick: int) -> void:
	var food_target := float(_cfg.get("food_gather_target", 4.0))
	var wood_target := float(_cfg.get("wood_gather_target", 2.0))
	var rest_threshold := float(_cfg.get("rest_health_threshold", 50.0))
	var eat_threshold := float(_cfg.get("eat_threshold", 40.0))
	var eat_amount := float(_cfg.get("eat_amount", 1.0))

	# 1. 健康过低且没有紧急饥饿：休息恢复
	if agent.health <= rest_threshold and agent.hunger < float(_cfg.get("hunger_urgent", 80.0)):
		agent.long_term_goal = _make_stay_goal(agent, tick, GOAL_REST, int(_cfg.get("rest_max_ticks", 80)))
		return

	# 1b. 照料职责：有被照料幼童饥饿时，携带食物返回幼童身边；没有食物则先补充食物
	if _care != null and _care.enabled():
		var deps: Array[int] = _care.dependents_of(agent.id)
		if not deps.is_empty():
			var hungry_dep: Agent = null
			var hungry_dist := 999999
			for dep_id in deps:
				var dep := _find_agent(dep_id)
				if dep == null or not dep.alive:
					continue
				var at_same_cell := dep.cell() == agent.cell()
				var needs_feed := dep.hunger >= _care.return_hunger() or (at_same_cell and dep.hunger > _care.feed_done_hunger())
				if needs_feed:
					var d := absi(dep.x - agent.x) + absi(dep.y - agent.y)
					if d < hungry_dist:
						hungry_dist = d
						hungry_dep = dep
			if hungry_dep != null:
				if agent.carrying_food >= 0.2:
					var care_goal := _make_care_goal(agent, tick, hungry_dep)
					if not care_goal.is_empty():
						agent.long_term_goal = care_goal
						return
				else:
					var carry_cap := float(_cfg.get("carry_cap_food", 6.0))
					var reserve := minf(carry_cap, _care.caregiver_food_reserve() * float(deps.size()) + 1.0)
					var care_gather := _make_gather_goal(agent, tick, GOAL_GATHER_FOOD, maxf(food_target, reserve))
					if not care_gather.is_empty():
						agent.long_term_goal = care_gather
						return

	# 1c. 集体活动/仪式窗口：氏族有已建成的公共场所或祭祀场所时优先前往参加
	var attend_goal := _choose_attend_goal(agent, tick)
	if not attend_goal.is_empty():
		agent.long_term_goal = attend_goal
		return

	# 2. 食物需求：携带不足，或已经饥饿却没有可吃的一份食物
	var need_food := agent.carrying_food < food_target - 0.0001
	if agent.hunger >= eat_threshold and agent.carrying_food < eat_amount - 0.0001:
		need_food = true
	# 2a. 饥饿且携带不足时，若氏族粮仓有存粮，先去取粮
	if need_food and agent.hunger >= eat_threshold and agent.carrying_food < eat_amount - 0.0001 and _granaries != null:
		var wg := _granary_for_withdraw(agent, _granaries.withdraw_reserve())
		if wg != null:
			var wgoal := _make_granary_goal(agent, tick, wg, GOAL_WITHDRAW_FOOD, int(_cfg.get("goal_expire_ticks", 100)))
			if not wgoal.is_empty():
				agent.long_term_goal = wgoal
				return
	if need_food:
		var gather_target := food_target
		if _granaries != null and _granary_for_deposit(agent) != null:
			gather_target = minf(float(_cfg.get("carry_cap_food", 6.0)), food_target + _granaries.deposit_extra())
		var food_goal := _make_gather_goal(agent, tick, GOAL_GATHER_FOOD, gather_target)
		if not food_goal.is_empty():
			agent.long_term_goal = food_goal
			return

	# 3. 建房：家族可用容量不足时，成年成员参与建房（采木 → 建造）
	var build_goal := _choose_build_goal(agent, tick)
	if not build_goal.is_empty():
		agent.long_term_goal = build_goal
		return

	# 3b. 粮仓：氏族达到最低人口且尚无粮仓时立项建造（采木 → 建造）
	var granary_build_goal := _choose_granary_goal(agent, tick)
	if not granary_build_goal.is_empty():
		agent.long_term_goal = granary_build_goal
		return

	# 3c. 存粮：携带食物超过自留量且有可用粮仓时运粮入仓
	if _granaries != null and agent.carrying_food > _granaries.deposit_keep() + 0.3:
		var dg := _granary_for_deposit(agent)
		if dg != null:
			var dgoal := _make_granary_goal(agent, tick, dg, GOAL_DEPOSIT_FOOD, int(_cfg.get("goal_expire_ticks", 100)))
			if not dgoal.is_empty():
				agent.long_term_goal = dgoal
				return

	# 3d. 农业：有粮仓的氏族开垦农田、播种与收获
	var farm_goal := _choose_farm_goal(agent, tick)
	if not farm_goal.is_empty():
		agent.long_term_goal = farm_goal
		return

	# 3e. 社会基础设施：公共场所/工坊/祭祀场所的建造与周期性集体活动
	var facility_goal := _choose_facility_goal(agent, tick)
	if not facility_goal.is_empty():
		agent.long_term_goal = facility_goal
		return

	# 4. 木材：无建房需求时的低优先级行为，按概率触发、达到储备目标即停止
	if agent.carrying_wood < wood_target - 0.0001 and _rng.randf() < float(_cfg.get("wood_gather_chance", 0.3)):
		var wood_goal := _make_gather_goal(agent, tick, GOAL_GATHER_WOOD, wood_target)
		if not wood_goal.is_empty():
			agent.long_term_goal = wood_goal
			return

	# 5. 已入住居民返回住所附近；否则原地短时停留
	agent.long_term_goal = _make_home_or_stay_goal(agent, tick)


## 建房决策：只决定居民的目标；房屋项目状态由 HouseSystem 管理。
func _choose_build_goal(agent: Agent, tick: int) -> Dictionary:
	if agent.age < float(_cfg.get("build_min_age", 16)):
		return {}
	var family: Family = _families.get(agent.family_id, null)
	if family == null:
		return {}
	var carry_cap := float(_cfg.get("carry_cap_wood", 8.0))
	var project: House = _houses.first_project_of(family.id)
	if project != null:
		if agent.carrying_wood >= 0.0001:
			var build_goal := _make_build_goal(agent, tick, project)
			if not build_goal.is_empty():
				return build_goal
		var remaining := maxf(project.build_cost_wood - project.wood_invested, 0.0)
		return _make_gather_goal(agent, tick, GOAL_GATHER_WOOD, minf(carry_cap, maxf(remaining, 1.0)), "build")
	if not _houses.family_needs_house(family):
		return {}
	# 家族需要新房屋且没有在建项目：选址并立项
	var site := _houses.find_build_site(agent, family, _rng)
	if site == Vector2i(-1, -1):
		return {}
	var new_house: House = _houses.start_project(family, site, tick)
	if new_house == null:
		return {}
	if agent.carrying_wood >= 0.0001:
		return _make_build_goal(agent, tick, new_house)
	var remaining_new := maxf(new_house.build_cost_wood - new_house.wood_invested, 0.0)
	return _make_gather_goal(agent, tick, GOAL_GATHER_WOOD, minf(carry_cap, maxf(remaining_new, 1.0)), "build")


## 粮仓建造决策：氏族达到最低人口、尚无粮仓/在建时，由氏族内 id 最小的合格成年人立项。
func _choose_granary_goal(agent: Agent, tick: int) -> Dictionary:
	if _granaries == null or _society == null or agent.clan_id < 0:
		return {}
	if agent.age < float(_cfg.get("build_min_age", 16)):
		return {}
	var clan_id := agent.clan_id
	var project := _granaries.project_of_clan(clan_id)
	if project == null:
		if _granaries.complete_of_clan(clan_id) != null:
			return {}
		if _clan_alive_count(clan_id) < _granaries.min_population():
			return {}
		var leader := _clan_builder_leader(clan_id)
		if leader == null or leader.id != agent.id:
			return {}
		var site := _granaries.find_site(agent, clan_id)
		if site == Vector2i(-1, -1):
			return {}
		project = _granaries.start_project(clan_id, site, tick)
		if project == null:
			return {}
	if agent.carrying_wood >= 0.0001:
		var build_goal := _make_granary_build_goal(agent, tick, project)
		if not build_goal.is_empty():
			return build_goal
	var remaining := maxf(project.build_cost_wood - project.wood_invested, 0.0)
	var carry_cap := float(_cfg.get("carry_cap_wood", 8.0))
	return _make_gather_goal(agent, tick, GOAL_GATHER_WOOD, minf(carry_cap, maxf(remaining, 1.0)), "build_granary")


func _clan_builder_leader(clan_id: int) -> Agent:
	var clan: Clan = _society.clans.get(clan_id, null) if _society != null else null
	if clan == null:
		return null
	var min_age := float(_cfg.get("build_min_age", 16))
	var best: Agent = null
	for aid in clan.member_ids:
		var a := _find_agent(int(aid))
		if a != null and a.alive and a.age >= min_age:
			if best == null or a.id < best.id:
				best = a
	return best


func _make_granary_build_goal(agent: Agent, tick: int, granary: Granary) -> Dictionary:
	var path: Array = _pathfinder.find_path(agent.cell(), granary.cell())
	if path.is_empty():
		return {}
	return {
		"type": GOAL_BUILD_GRANARY,
		"target": granary.cell(),
		"granary_id": granary.id,
		"path": path,
		"path_index": 1 if path.size() > 1 else 0,
		"created_tick": tick,
		"expires_tick": tick + int(_cfg.get("goal_expire_ticks", 100)) * 2,
		"arrived_tick": -1,
	}


func _make_granary_goal(agent: Agent, tick: int, granary: Granary, gtype: String, expire_ticks: int) -> Dictionary:
	var target := granary.cell()
	if target == agent.cell():
		return {
			"type": gtype,
			"target": target,
			"granary_id": granary.id,
			"path": [],
			"path_index": 0,
			"created_tick": tick,
			"expires_tick": tick + expire_ticks,
			"arrived_tick": -1,
			"hold_ticks": 20,
		}
	var path: Array = _pathfinder.find_path(agent.cell(), target)
	if path.is_empty():
		return {}
	return {
		"type": gtype,
		"target": target,
		"granary_id": granary.id,
		"path": path,
		"path_index": 1 if path.size() > 1 else 0,
		"created_tick": tick,
		"expires_tick": tick + expire_ticks,
		"arrived_tick": -1,
		"hold_ticks": 20,
	}


func _granary_for_deposit(agent: Agent) -> Granary:
	if _granaries == null:
		return null
	var best: Granary = null
	var best_d := 999999
	for g_v in _granaries.accessible_granaries(agent):
		var g: Granary = g_v
		if g.free_capacity() <= 0.5:
			continue
		var d := absi(g.x - agent.x) + absi(g.y - agent.y)
		if d < best_d:
			best_d = d
			best = g
	return best


func _granary_for_withdraw(agent: Agent, min_stored: float) -> Granary:
	if _granaries == null:
		return null
	var best: Granary = null
	var best_d := 999999
	for g_v in _granaries.accessible_granaries(agent):
		var g: Granary = g_v
		if g.stored_food <= min_stored:
			continue
		var d := absi(g.x - agent.x) + absi(g.y - agent.y)
		if d < best_d:
			best_d = d
			best = g
	return best


## 农业决策：氏族有粮仓后，优先收获成熟作物，其次播种空田（需要种子），最后开垦新农田。
func _choose_farm_goal(agent: Agent, tick: int) -> Dictionary:
	if _farms == null or _society == null or _granaries == null or agent.clan_id < 0:
		return {}
	if agent.age < float(_cfg.get("build_min_age", 16)):
		return {}
	var clan_id := agent.clan_id
	if _granaries.complete_of_clan(clan_id) == null:
		return {}
	var farms := _farms.farms_owned_by_clan(clan_id)
	for f_v in farms:
		var f: Farm = f_v
		if f.state == Farm.STATE_RIPE:
			var hg := _make_farm_goal(agent, tick, f, GOAL_FARM_HARVEST)
			if not hg.is_empty():
				return hg
	if agent.carrying_food >= _farms.seed_food() + 0.5:
		for f_v in farms:
			var f2: Farm = f_v
			if f2.state == Farm.STATE_EMPTY:
				var pg := _make_farm_goal(agent, tick, f2, GOAL_FARM_PLANT)
				if not pg.is_empty():
					return pg
	var max_farms := _farms.max_farms_for_clan(clan_id, _agents)
	if farms.size() < max_farms and _clan_alive_count(clan_id) >= _farms.min_population():
		var leader := _clan_builder_leader(clan_id)
		if leader != null and leader.id == agent.id:
			var site := _farms.find_site(agent, clan_id)
			if site != Vector2i(-1, -1):
				var nf := _farms.create_farm(clan_id, site, tick)
				if nf != null and agent.carrying_food >= _farms.seed_food() + 0.5:
					var ng := _make_farm_goal(agent, tick, nf, GOAL_FARM_PLANT)
					if not ng.is_empty():
						return ng
	return {}


func _make_farm_goal(agent: Agent, tick: int, farm: Farm, gtype: String) -> Dictionary:
	var target := farm.cell()
	if target == agent.cell():
		return {
			"type": gtype,
			"target": target,
			"farm_id": farm.id,
			"path": [],
			"path_index": 0,
			"created_tick": tick,
			"expires_tick": tick + 20,
			"arrived_tick": -1,
			"hold_ticks": 20,
		}
	var path: Array = _pathfinder.find_path(agent.cell(), target)
	if path.is_empty():
		return {}
	return {
		"type": gtype,
		"target": target,
		"farm_id": farm.id,
		"path": path,
		"path_index": 1 if path.size() > 1 else 0,
		"created_tick": tick,
		"expires_tick": tick + int(_cfg.get("goal_expire_ticks", 100)) * 2,
		"arrived_tick": -1,
		"hold_ticks": 20,
	}


## 农田劳动：居民在农田格停留并累计劳动 tick，达到播种/收获所需劳动时间后完成动作。
func farm(tick: int) -> void:
	if _farms == null or not _farms.enabled():
		return
	for agent in _agents:
		if not agent.alive or _is_dependent(agent):
			continue
		var goal: Dictionary = agent.long_term_goal
		if goal.is_empty():
			continue
		var gtype := str(goal.get("type", ""))
		if gtype != GOAL_FARM_PLANT and gtype != GOAL_FARM_HARVEST:
			continue
		var target: Variant = goal.get("target", null)
		if not (target is Vector2i) or target != agent.cell():
			continue
		var f: Farm = _farms.farm_by_id(int(goal.get("farm_id", -1)))
		if f == null or f.cell() != agent.cell():
			_finish_goal(agent, false)
			continue
		if gtype == GOAL_FARM_PLANT and f.state != Farm.STATE_EMPTY:
			_finish_goal(agent, false)
			continue
		if gtype == GOAL_FARM_HARVEST and f.state != Farm.STATE_RIPE:
			_finish_goal(agent, false)
			continue
		agent.state = Agent.STATE_FARMING
		agent.farm_progress = _quantize(agent.farm_progress + 1.0)
		_farms.record_labor_tick()
		var need := float(_farms.plant_labor_ticks() if gtype == GOAL_FARM_PLANT else _farms.harvest_labor_ticks())
		if agent.farm_progress >= need - 0.0001:
			agent.farm_progress = 0.0
			if gtype == GOAL_FARM_PLANT:
				_farms.plant(f, agent, tick)
			else:
				_farms.harvest(f, agent, tick)
			_finish_goal(agent, false)


## 集体活动/仪式：窗口内前往氏族最近的公共场所或祭祀场所。
func _choose_attend_goal(agent: Agent, tick: int) -> Dictionary:
	if _facilities == null or _society == null or not _facilities.enabled() or agent.clan_id < 0:
		return {}
	if agent.age < float(_cfg.get("build_min_age", 16)):
		return {}
	if not _facilities.in_gathering_window(tick):
		return {}
	var sites := _facilities.gathering_sites_for(agent)
	if sites.is_empty():
		return {}
	var site: Facility = null
	var best_d := 999999
	for s_v in sites:
		var s: Facility = s_v
		var d := absi(s.x - agent.x) + absi(s.y - agent.y)
		if d < best_d:
			best_d = d
			site = s
	if site == null:
		return {}
	return _make_attend_goal(agent, tick, site)


## 社会基础设施决策：集体活动窗口内前往公共场所/祭祀场所；否则为氏族建造下一种设施。
func _choose_facility_goal(agent: Agent, tick: int) -> Dictionary:
	if _facilities == null or _society == null or not _facilities.enabled() or agent.clan_id < 0:
		return {}
	if agent.age < float(_cfg.get("build_min_age", 16)):
		return {}
	var attend := _choose_attend_goal(agent, tick)
	if not attend.is_empty():
		return attend
	var clan_id := agent.clan_id
	var project := _facilities.project_of_clan(clan_id)
	if project == null:
		if _clan_alive_count(clan_id) < _facilities.min_population():
			return {}
		var next_type := _facilities.next_facility_type_for_clan(clan_id)
		if next_type == "":
			return {}
		var leader := _clan_builder_leader(clan_id)
		if leader == null or leader.id != agent.id:
			return {}
		var site_cell := _facilities.find_site(agent, clan_id)
		if site_cell == Vector2i(-1, -1):
			return {}
		project = _facilities.start_project(clan_id, next_type, site_cell, tick)
		if project == null:
			return {}
	if agent.carrying_wood >= 0.0001:
		var bg := _make_facility_build_goal(agent, tick, project)
		if not bg.is_empty():
			return bg
	var remaining := maxf(project.build_cost_wood - project.wood_invested, 0.0)
	var carry_cap := float(_cfg.get("carry_cap_wood", 8.0))
	return _make_gather_goal(agent, tick, GOAL_GATHER_WOOD, minf(carry_cap, maxf(remaining, 1.0)), "build_facility")


func _make_facility_build_goal(agent: Agent, tick: int, facility: Facility) -> Dictionary:
	var path: Array = _pathfinder.find_path(agent.cell(), facility.cell())
	if path.is_empty():
		return {}
	return {
		"type": GOAL_BUILD_FACILITY,
		"target": facility.cell(),
		"facility_id": facility.id,
		"path": path,
		"path_index": 1 if path.size() > 1 else 0,
		"created_tick": tick,
		"expires_tick": tick + int(_cfg.get("goal_expire_ticks", 100)) * 2,
		"arrived_tick": -1,
		"hold_ticks": 20,
	}


func _make_attend_goal(agent: Agent, tick: int, facility: Facility) -> Dictionary:
	var target := facility.cell()
	var duration := _facilities.gathering_duration()
	if target == agent.cell():
		return {
			"type": GOAL_ATTEND_GATHERING,
			"target": target,
			"facility_id": facility.id,
			"path": [],
			"path_index": 0,
			"created_tick": tick,
			"expires_tick": tick + duration,
			"arrived_tick": -1,
			"hold_ticks": duration,
		}
	var path: Array = _pathfinder.find_path(agent.cell(), target)
	if path.is_empty():
		return {}
	return {
		"type": GOAL_ATTEND_GATHERING,
		"target": target,
		"facility_id": facility.id,
		"path": path,
		"path_index": 1 if path.size() > 1 else 0,
		"created_tick": tick,
		"expires_tick": tick + duration,
		"arrived_tick": -1,
		"hold_ticks": duration,
	}


func _make_build_goal(agent: Agent, tick: int, house: House) -> Dictionary:
	var path: Array = _pathfinder.find_path(agent.cell(), house.cell())
	if path.is_empty():
		return {}
	return {
		"type": GOAL_BUILD,
		"target": house.cell(),
		"house_id": house.id,
		"path": path,
		"path_index": 1 if path.size() > 1 else 0,
		"created_tick": tick,
		"expires_tick": tick + int(_cfg.get("goal_expire_ticks", 100)) * 2,
		"arrived_tick": -1,
	}


## 照料目标：回到被照料幼童所在格并停留补给。
func _make_care_goal(agent: Agent, tick: int, dep: Agent) -> Dictionary:
	var target := dep.cell()
	if target == agent.cell():
		return {
			"type": GOAL_CARE_RETURN,
			"target": target,
			"dependent_id": dep.id,
			"path": [],
			"path_index": 0,
			"created_tick": tick,
			"expires_tick": tick + 10,
			"arrived_tick": -1,
			"hold_ticks": 4,
		}
	var path: Array = _pathfinder.find_path(agent.cell(), target)
	if path.is_empty():
		return {}
	return {
		"type": GOAL_CARE_RETURN,
		"target": target,
		"dependent_id": dep.id,
		"path": path,
		"path_index": 1 if path.size() > 1 else 0,
		"created_tick": tick,
		"expires_tick": tick + int(_cfg.get("goal_expire_ticks", 100)),
		"arrived_tick": -1,
		"hold_ticks": 4,
	}


func _make_home_or_stay_goal(agent: Agent, tick: int) -> Dictionary:
	if agent.house_id >= 0:
		var house: House = _houses.house_by_id(agent.house_id)
		if house != null and agent.cell() != house.cell():
			var path: Array = _pathfinder.find_path(agent.cell(), house.cell())
			if not path.is_empty():
				return {
					"type": GOAL_HOME,
					"target": house.cell(),
					"path": path,
					"path_index": 1 if path.size() > 1 else 0,
					"created_tick": tick,
					"expires_tick": tick + int(_cfg.get("goal_expire_ticks", 100)),
					"arrived_tick": -1,
				}
	return _make_stay_goal(agent, tick, GOAL_IDLE, int(_cfg.get("idle_hold_ticks", 10)))


func _make_stay_goal(agent: Agent, tick: int, gtype: String, hold_ticks: int) -> Dictionary:
	return {
		"type": gtype,
		"target": agent.cell(),
		"path": [],
		"path_index": 0,
		"created_tick": tick,
		"expires_tick": tick + hold_ticks,
		"arrived_tick": -1,
		"hold_ticks": hold_ticks,
	}


func _make_gather_goal(agent: Agent, tick: int, gtype: String, target_amount: float, purpose: String = "") -> Dictionary:
	var kind := "food" if gtype == GOAL_GATHER_FOOD else "wood"
	var target := _pick_resource_target(
		agent, kind,
		int(_cfg.get("gather_search_radius", 12)),
		int(_cfg.get("gather_search_candidates", 14)),
		false
	)
	if target == Vector2i(-1, -1):
		return {}
	var path: Array = _pathfinder.find_path(agent.cell(), target)
	if path.is_empty():
		return {}
	var goal := {
		"type": gtype,
		"target": target,
		"path": path,
		"path_index": 1 if path.size() > 1 else 0,
		"created_tick": tick,
		"expires_tick": tick + int(_cfg.get("goal_expire_ticks", 100)),
		"arrived_tick": -1,
		"gather_target": _quantize(target_amount),
	}
	if purpose != "":
		goal["purpose"] = purpose
	return goal


## 在附近抽样候选格，综合资源量、距离成本与出生锚点距离评分；找不到时逐步扩大搜索半径。
func _pick_resource_target(agent: Agent, kind: String, base_radius: int, candidates: int, urgent: bool) -> Vector2i:
	var radii: Array[int] = [base_radius, base_radius * 2, base_radius * 3]
	for radius in radii:
		var found := _sample_best_cell(agent, kind, radius, candidates, urgent)
		if found != Vector2i(-1, -1):
			return found
	return Vector2i(-1, -1)


func _sample_best_cell(agent: Agent, kind: String, radius: int, candidates: int, urgent: bool) -> Vector2i:
	var seek_min := float(_cfg.get("food_seek_min" if kind == "food" else "wood_seek_min", 0.08))
	var scored: Array = []
	for i in range(candidates):
		var dx := _rng.randi_range(-radius, radius)
		var dy := _rng.randi_range(-radius, radius)
		var cx := clampi(agent.x + dx, 0, _map.width - 1)
		var cy := clampi(agent.y + dy, 0, _map.height - 1)
		if not _map.is_passable(cx, cy):
			continue
		var idx := _map.idx(cx, cy)
		var amount := float(_map.food[idx]) if kind == "food" else float(_map.wood[idx])
		if amount < seek_min:
			continue
		var dist := float(absi(cx - agent.x) + absi(cy - agent.y))
		var anchor_dist := float(absi(cx - agent.anchor_x) + absi(cy - agent.anchor_y))
		scored.append({"cell": Vector2i(cx, cy), "amount": amount, "manhattan": dist, "anchor_dist": anchor_dist})
	if scored.is_empty():
		return Vector2i(-1, -1)
	scored.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var sa := _target_score(a, 0.0, urgent)
		var sb := _target_score(b, 0.0, urgent)
		if absf(sa - sb) < 0.0001:
			return a["cell"] < b["cell"]
		return sa > sb
	)
	# 对初步评分最高的若干候选按真实路径代价（含地形通行成本）重新评估
	var best_cell := Vector2i(-1, -1)
	var best_score := -INF
	var attempts := 0
	for cand in scored:
		if attempts >= 6:
			break
		var cell: Vector2i = cand["cell"]
		var path: Array = _pathfinder.find_path(agent.cell(), cell)
		attempts += 1
		if path.is_empty():
			continue
		var path_cost := 0.0
		for p in path:
			var pc: Vector2i = p
			path_cost += maxf(_map.move_cost(pc.x, pc.y), 0.01)
		var score := _target_score(cand, path_cost, urgent)
		if score > best_score:
			best_score = score
			best_cell = cell
	return best_cell


## 目标评分：资源收益（封顶）− 路径代价 × 距离权重 − 距出生锚点距离 × 锚点权重。
## 紧急寻找食物时距离权重更高、收益封顶更低，优先就近获取食物。
func _target_score(cand: Dictionary, path_cost: float, urgent: bool) -> float:
	var amount_cap := float(_cfg.get("urgent_amount_score_cap" if urgent else "amount_score_cap", 2.0 if urgent else 5.0))
	var dist_cost := float(_cfg.get("urgent_distance_cost" if urgent else "target_distance_cost", 0.6 if urgent else 0.35))
	var anchor_w := 0.0 if urgent else float(_cfg.get("anchor_weight", 0.01))
	var cost := path_cost if path_cost > 0.0 else float(cand["manhattan"])
	return minf(float(cand["amount"]), amount_cap) - cost * dist_cost - float(cand["anchor_dist"]) * anchor_w


func _advance_goal(agent: Agent, tick: int, urgent: bool) -> void:
	var goal: Dictionary = agent.urgent_goal if urgent else agent.long_term_goal
	if goal.is_empty():
		return
	var gtype := str(goal.get("type", ""))
	var path: Array = goal.get("path", [])
	var path_index := int(goal.get("path_index", 0))

	if path_index >= path.size():
		if int(goal.get("arrived_tick", -1)) < 0:
			goal["arrived_tick"] = tick
		if urgent:
			agent.state = Agent.STATE_URGENT
		elif gtype == GOAL_REST:
			agent.state = Agent.STATE_RESTING
		elif gtype == GOAL_CARE_RETURN:
			agent.state = Agent.STATE_CARING
		elif gtype == GOAL_ATTEND_GATHERING:
			agent.state = Agent.STATE_SOCIALIZING
		else:
			agent.state = Agent.STATE_WORKING
		var arrived := int(goal["arrived_tick"])
		var hold_ticks := int(goal.get("hold_ticks", int(_cfg.get("goal_hold_ticks", 5))))
		var done := tick >= arrived + hold_ticks
		if gtype == GOAL_REST and agent.health >= float(_cfg.get("rest_exit_health", 75.0)):
			done = true
		if done:
			_finish_goal(agent, urgent)
		return

	agent.state = Agent.STATE_URGENT if urgent else Agent.STATE_MOVING
	var speed := _agent_speed(agent)
	var next_cell: Vector2i = path[path_index]
	var cost := maxf(_map.move_cost(next_cell.x, next_cell.y), 0.01)
	# 移动进度量化到 4 位小数：消除浮点累计误差，保证存档 JSON 往返后逐位一致、演化可复现
	agent.move_progress = _quantize(agent.move_progress + speed / cost)
	while agent.move_progress >= 1.0 and path_index < path.size():
		agent.move_progress = _quantize(agent.move_progress - 1.0)
		var step_cell: Vector2i = path[path_index]
		agent.x = step_cell.x
		agent.y = step_cell.y
		path_index += 1
		if path_index < path.size():
			var upcoming: Vector2i = path[path_index]
			cost = maxf(_map.move_cost(upcoming.x, upcoming.y), 0.01)
	goal["path_index"] = path_index
	if urgent:
		agent.urgent_goal = goal
	else:
		agent.long_term_goal = goal


func _finish_goal(agent: Agent, urgent: bool) -> void:
	if urgent:
		agent.urgent_goal = {}
	else:
		agent.long_term_goal = {}
	agent.gather_progress = 0.0
	agent.move_progress = 0.0
	agent.farm_progress = 0.0
	agent.state = Agent.STATE_IDLE


# ============ 阶段 5：采集（只能采集当前所在格） ============

func gather(tick: int) -> void:
	for agent in _agents:
		if not agent.alive or _is_dependent(agent):
			continue
		var urgent: bool = not agent.urgent_goal.is_empty()
		var goal: Dictionary = agent.urgent_goal if urgent else agent.long_term_goal
		if goal.is_empty():
			continue
		var gtype := str(goal.get("type", ""))
		if gtype != GOAL_GATHER_FOOD and gtype != GOAL_GATHER_WOOD and gtype != GOAL_SEEK_FOOD:
			continue
		if not _at_goal_target(agent, goal):
			continue
		var is_food := gtype != GOAL_GATHER_WOOD
		var idx := _map.idx(agent.x, agent.y)
		var remaining := float(_map.food[idx]) if is_food else float(_map.wood[idx])
		var seek_min := float(_cfg.get("food_seek_min" if is_food else "wood_seek_min", 0.08))
		var carry_cap := float(_cfg.get("carry_cap_food" if is_food else "carry_cap_wood", 6.0))
		var carrying: float = agent.carrying_food if is_food else agent.carrying_wood
		var target_amount := carry_cap
		if not urgent:
			var default_target := float(_cfg.get("food_gather_target" if is_food else "wood_gather_target", 4.0))
			target_amount = minf(carry_cap, float(goal.get("gather_target", default_target)))
		if remaining < seek_min or carrying >= target_amount - 0.0001:
			_finish_goal(agent, urgent)
			continue

		var labor := _labor(agent)
		if _facilities != null:
			labor *= _facilities.gather_speed_multiplier(agent)
		var speed := float(_cfg.get("gather_food_speed" if is_food else "gather_wood_speed", 0.5)) * labor
		agent.gather_progress = _quantize(agent.gather_progress + speed)
		agent.state = Agent.STATE_GATHERING
		var unit := float(_cfg.get("gather_unit", 1.0))
		while agent.gather_progress >= 1.0:
			carrying = agent.carrying_food if is_food else agent.carrying_wood
			remaining = float(_map.food[idx]) if is_food else float(_map.wood[idx])
			var room: float = target_amount - carrying
			if remaining < seek_min or room <= 0.0001:
				break
			var want := minf(unit, minf(remaining, room))
			var got := _resources.gather_food(agent, want) if is_food else _resources.gather_wood(agent, want)
			agent.gather_progress = _quantize(agent.gather_progress - 1.0)
			if got <= 0.0:
				break
		# 目标完成 / 格子耗尽 / 紧急情况下已拿到够吃的一份
		carrying = agent.carrying_food if is_food else agent.carrying_wood
		remaining = float(_map.food[idx]) if is_food else float(_map.wood[idx])
		var eat_amount := float(_cfg.get("eat_amount", 1.0))
		if urgent and is_food and agent.carrying_food >= eat_amount - 0.0001:
			_finish_goal(agent, urgent)
		elif remaining < seek_min or carrying >= target_amount - 0.0001:
			_finish_goal(agent, urgent)


func _at_goal_target(agent: Agent, goal: Dictionary) -> bool:
	var target: Variant = goal.get("target", null)
	if not (target is Vector2i):
		return false
	if target != agent.cell():
		return false
	var path: Variant = goal.get("path", [])
	if path is Array and int(goal.get("path_index", 0)) < (path as Array).size():
		return false
	return true


# ============ 阶段 5b：建造（在房屋格投入木材，房屋状态由 HouseSystem 维护） ============

func build(tick: int) -> void:
	for agent in _agents:
		if not agent.alive or _is_dependent(agent):
			continue
		var goal: Dictionary = agent.long_term_goal
		if goal.is_empty() or str(goal.get("type", "")) != GOAL_BUILD:
			continue
		var target: Variant = goal.get("target", null)
		if not (target is Vector2i) or target != agent.cell():
			continue
		var house: House = _houses.house_at(agent.x, agent.y)
		if house == null or house.is_complete() or house.id != int(goal.get("house_id", -1)):
			_finish_goal(agent, false)
			continue
		var per_tick := float(_cfg.get("build_wood_per_tick", 0.5))
		var moved: float = _houses.contribute_wood(house, agent, per_tick, tick)
		if moved <= 0.0:
			_finish_goal(agent, false)
			continue
		agent.state = Agent.STATE_BUILDING
		if house.is_complete() or agent.carrying_wood <= 0.0001:
			_finish_goal(agent, false)


# ============ 阶段 6：进食（必须在自然饥饿增长之前） ============

func eat(tick: int) -> void:
	_unsupplied_dependents.clear()
	for agent in _agents:
		if not agent.alive:
			continue
		if _is_dependent(agent):
			# 幼年居民不自主进食：B2-2 起由 CareSystem 从照料者携带食物中真实转移补给；
			# 仅当旧配置显式启用临时生存规则时才走附近地图食物补给（保留用于旧存档/兼容）。
			if _newborn_subsistence_enabled:
				var got := _resources.subsistence_consume(agent, _newborn_food_per_tick, _newborn_subsistence_radius)
				if got <= 0.0:
					_unsupplied_dependents[agent.id] = true
			continue
		if agent.carrying_food <= 0.0001:
			continue
		var urgent_eat: bool = not agent.urgent_goal.is_empty() and str(agent.urgent_goal.get("type", "")) == GOAL_EAT
		if agent.hunger < float(_cfg.get("eat_threshold", 40.0)) and not urgent_eat:
			continue
		var consume := minf(agent.carrying_food, float(_cfg.get("eat_amount", 1.0)))
		var eaten := _resources.consume_food(agent, consume)
		if eaten > 0.0:
			agent.hunger = maxf(0.0, _quantize(agent.hunger - eaten * float(_cfg.get("eat_relief", 25.0))))
			agent.state = Agent.STATE_EATING


# ============ 阶段 7：饥饿增长 ============

func update_hunger(tick: int) -> void:
	var rate := float(_cfg.get("hunger_rate", 1.2))
	var max_hunger := float(_cfg.get("max_hunger", 100.0))
	for agent in _agents:
		if not agent.alive:
			continue
		# 幼年居民：获得照料补给（或旧临时规则补给）时不增长饥饿；没有补给则按普通规则增长
		if _is_dependent(agent):
			if _newborn_subsistence_enabled:
				if not _unsupplied_dependents.has(agent.id):
					continue
			elif _care != null and _care.is_fed(agent.id):
				continue
		agent.hunger = minf(max_hunger, _quantize(agent.hunger + rate))


# ============ 阶段 8：健康变化（饥饿损害 / 低饥饿且休息时恢复） ============

func update_health(tick: int) -> void:
	var damage_threshold := float(_cfg.get("hunger_damage_threshold", 85.0))
	var loss := float(_cfg.get("health_loss_rate", 0.6))
	var regen := float(_cfg.get("health_regen_rate", 0.05))
	var rest_regen := float(_cfg.get("rest_health_regen_rate", 0.4))
	var regen_hunger_max := float(_cfg.get("health_regen_hunger_max", 50.0))
	var max_health := float(_cfg.get("max_health", 100.0))
	for agent in _agents:
		if not agent.alive:
			continue
		# 幼年居民：获得照料补给时不受饥饿损害；没有补给则按普通规则受损
		if _is_dependent(agent):
			if _newborn_subsistence_enabled:
				if not _unsupplied_dependents.has(agent.id):
					continue
			elif _care != null and _care.is_fed(agent.id):
				continue
		if agent.hunger >= damage_threshold:
			agent.health = maxf(0.0, _quantize(agent.health - loss))
			continue
		if agent.health >= max_health:
			continue
		var resting: bool = agent.state == Agent.STATE_RESTING or str(agent.urgent_goal.get("type", "")) == GOAL_REST
		if resting and agent.hunger < damage_threshold:
			agent.health = minf(max_health, _quantize(agent.health + rest_regen))
		elif agent.hunger < regen_hunger_max:
			agent.health = minf(max_health, _quantize(agent.health + regen))


# ============ 阶段 9：死亡检查 ============

func check_deaths(tick: int) -> void:
	var death_threshold := float(_cfg.get("death_threshold", 0.0))
	for agent in _agents:
		if not agent.alive:
			continue
		var cause := ""
		if agent.health <= death_threshold:
			cause = "starvation"
		elif _max_lifespan_years > 0.0 and agent.age >= _max_lifespan_years:
			cause = "old_age"
		if cause == "":
			continue
		agent.alive = false
		agent.death_tick = tick
		agent.death_cause = cause
		agent.state = Agent.STATE_DEAD
		agent.long_term_goal = {}
		agent.urgent_goal = {}
		agent.gather_progress = 0.0
		agent.move_progress = 0.0
		agent.farm_progress = 0.0


## 量化为 4 位小数（除以 10000 得到最接近十进制值的浮点数，与 JSON 解析结果逐位一致）
func _quantize(value: float) -> float:
	return round(value * 10000.0) / 10000.0


func _labor(agent: Agent) -> float:
	return agent.labor_factor(
		float(_cfg.get("child_age", 14)),
		float(_cfg.get("old_age", 60)),
		float(_cfg.get("child_speed_factor", 0.75)),
		float(_cfg.get("old_speed_factor", 0.75))
	)


func _agent_speed(agent: Agent) -> float:
	var speed := float(_cfg.get("move_speed", 0.55)) * _labor(agent)
	if agent.pregnancy_due_tick >= 0:
		speed *= _pregnancy_speed_factor
	return speed
