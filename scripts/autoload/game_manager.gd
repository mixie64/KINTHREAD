extends Node
## 游戏状态管理：新游戏、世界模拟推进、存档/读档、状态变更通知。
## UI 只能通过本管理器读取或改变游戏状态，不直接修改 GameState 或 WorldSimulator。

signal game_started(state: GameState)
signal game_loaded(state: GameState)
signal state_changed(state: GameState)
signal game_saved(slot: int)

## 传入该值表示由系统随机生成种子；其余负数一律视为非法输入。
const RANDOM_SEED := -1

var state: GameState = null
var rng: RngService = RngService.new(0)
var simulator: WorldSimulator = null
## 新游戏创建时勾选了新手指引：由世界场景首次进入时消费一次
var pending_tutorial: bool = false
## 完成（未跳过）新手指引后，首次打开谱系页时展示谱系专项指引
var pending_genealogy_tutorial: bool = false


func has_active_game() -> bool:
	return state != null


## 创建新游戏。seed_value == RANDOM_SEED（-1）表示随机生成种子；evolution_mode 为演化模式预设；
## world_options 为可选的创世自定义设定（地图、地形、资源、部落/氏族与初始人口）。
func new_game(environment_id: String, seed_value: int = RANDOM_SEED, evolution_mode: String = "normal", world_options: Dictionary = {}) -> Dictionary:
	var env: Dictionary = DataManager.get_environment(environment_id)
	if env.is_empty():
		return {"ok": false, "error": "未知的环境：%s" % environment_id}
	if DataManager.get_world_environment(environment_id).is_empty():
		return {"ok": false, "error": "环境缺少世界生成参数：%s" % environment_id}
	if not DataManager.has_evolution_profile(evolution_mode):
		return {"ok": false, "error": "未知的演化模式：%s" % evolution_mode}

	var actual_seed := seed_value
	if actual_seed == RANDOM_SEED:
		actual_seed = RngManager.generate_seed()
	if not RngManager.is_valid_seed(actual_seed):
		return {"ok": false, "error": "种子必须在 0 到 %d 之间" % RngService.MAX_SEED}

	var new_rng: RngService = RngManager.create_service(actual_seed)
	for stream_name in DataManager.get_stream_names():
		new_rng.get_stream(str(stream_name))
	var new_sim := WorldSimulator.create_new(actual_seed, environment_id, new_rng, evolution_mode, world_options)
	if new_sim == null:
		return {"ok": false, "error": "世界生成失败，请检查世界与模拟配置"}

	rng = new_rng
	simulator = new_sim
	var new_state := GameState.new()
	new_state.game_id = "game_%d_%d" % [int(Time.get_unix_time_from_system()), actual_seed]
	new_state.created_at = Time.get_datetime_string_from_system()
	new_state.seed_value = actual_seed
	new_state.environment_id = environment_id
	new_state.year = int(DataManager.get_game_value("start_year", 0))
	new_state.tick = 0
	new_state.turn = 0
	new_state.divine_points = int(DataManager.get_game_value("initial_divine_points", 0))
	new_state.status = GameState.STATUS_ONGOING
	new_state.add_log("founding", "创世：在%s创造了一个新的世界（种子 %d），%d 位居民踏入这片土地。" % [
		env.get("name", environment_id), actual_seed, simulator.agents.size(),
	])
	_sync_rng_to_state(new_state)
	state = new_state
	pending_tutorial = bool(world_options.get("tutorial", false))
	pending_genealogy_tutorial = pending_tutorial
	game_started.emit(state)
	state_changed.emit(state)
	return {"ok": true, "state": state}


func load_game_from_slot(slot: int) -> Dictionary:
	var result: Dictionary = SaveManager.load_game(slot)
	if not result.get("ok", false):
		return result
	var loaded_state: GameState = result["state"]
	var new_rng: RngService = RngManager.create_service(loaded_state.seed_value)
	new_rng.import_states(loaded_state.rng_streams)
	var new_sim: WorldSimulator = null
	if loaded_state.world.is_empty() or not (loaded_state.world.get("map", null) is Dictionary):
		# 旧版本存档没有世界快照：按种子与环境重新生成世界，并把日历对齐到旧的回合进度。
		new_sim = WorldSimulator.create_new(loaded_state.seed_value, loaded_state.environment_id, new_rng)
		if new_sim == null:
			return {"ok": false, "error": "旧存档的世界重建失败"}
		var years_per_turn := maxi(int(DataManager.get_game_value("years_per_turn", 5)), 1)
		new_sim.tick = loaded_state.turn * years_per_turn * new_sim.ticks_per_year()
		loaded_state.tick = new_sim.tick
	else:
		new_sim = WorldSimulator.from_dict(loaded_state.world, new_rng)
		if new_sim == null:
			return {"ok": false, "error": "存档中的世界数据损坏，无法恢复"}
	# 用模拟器的规范序列化结果回填世界快照，避免 JSON 解析后的数字类型差异影响状态一致性
	loaded_state.world = new_sim.to_dict()
	rng = new_rng
	simulator = new_sim
	state = loaded_state
	pending_tutorial = false
	pending_genealogy_tutorial = false
	game_loaded.emit(state)
	state_changed.emit(state)
	return {"ok": true, "state": state}


func save_game_to_slot(slot: int) -> Dictionary:
	if state == null:
		return {"ok": false, "error": "当前没有进行中的游戏"}
	if simulator == null:
		return {"ok": false, "error": "当前没有可保存的世界"}
	_sync_world_to_state(state)
	var result: Dictionary = SaveManager.save_game(slot, state)
	if result.get("ok", false):
		game_saved.emit(slot)
	return result


## 推进世界模拟若干 tick。emit_signal 为 false 时由调用方批量刷新界面。
func step(ticks: int = 1, emit_signal: bool = true) -> Dictionary:
	if state == null:
		return {"ok": false, "error": "当前没有进行中的游戏"}
	if not state.is_ongoing():
		return {"ok": false, "error": "本局游戏已经结束"}
	if simulator == null:
		return {"ok": false, "error": "世界尚未初始化"}
	var count := maxi(ticks, 0)
	for i in range(count):
		simulator.step()
	state.tick = simulator.tick
	state.year = int(DataManager.get_game_value("start_year", 0)) + simulator.year()
	var years_per_turn := maxi(int(DataManager.get_game_value("years_per_turn", 5)), 1)
	state.turn = (state.year - int(DataManager.get_game_value("start_year", 0))) / years_per_turn
	_sync_rng_to_state(state)
	if emit_signal:
		state_changed.emit(state)
	return {"ok": true, "tick": state.tick, "year": state.year}


## 切换当前世界的演化模式（正常 / 快速）；写入世界历史（来源：玩家干预）。
func set_evolution_mode(mode: String) -> Dictionary:
	if state == null or simulator == null:
		return {"ok": false, "error": "当前没有进行中的游戏"}
	if not DataManager.has_evolution_profile(mode):
		return {"ok": false, "error": "未知的演化模式：%s" % mode}
	if simulator.evolution_mode == mode:
		return {"ok": true, "mode": mode, "label": simulator.evolution_mode_label()}
	if not simulator.set_evolution_mode(mode):
		return {"ok": false, "error": "切换演化模式失败"}
	var label := simulator.evolution_mode_label()
	simulator.history.add_event(
		simulator.tick, "evolution_mode_changed",
		"（神谕）演化模式切换为「%s」。" % label,
		-1, -1, [], -1, -1, {"evolution_mode": mode}, WorldHistory.SOURCE_PLAYER
	)
	state_changed.emit(state)
	return {"ok": true, "mode": mode, "label": label}


## 离开当前对局（不删除存档）。
func abandon_game() -> void:
	state = null
	simulator = null
	rng = RngService.new(0)
	pending_tutorial = false
	pending_genealogy_tutorial = false


func _sync_rng_to_state(target: GameState) -> void:
	target.rng_streams = rng.export_states()


func _sync_world_to_state(target: GameState) -> void:
	_sync_rng_to_state(target)
	target.tick = simulator.tick
	target.year = int(DataManager.get_game_value("start_year", 0)) + simulator.year()
	target.world = simulator.to_dict()
