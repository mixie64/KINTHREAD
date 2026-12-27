extends TestCase
## 游戏状态管理测试：新游戏、世界创建、种子复现、tick 推进与边界检查。


func before_each() -> void:
	GameManager.abandon_game()


func after_each() -> void:
	GameManager.abandon_game()


func test_new_game_initial_state() -> void:
	var result: Dictionary = GameManager.new_game("abundant", 12345)
	assert_true(result.get("ok", false), "创建新游戏应成功")
	var state: GameState = GameManager.state
	assert_true(state != null, "应有当前游戏状态")
	assert_eq(state.year, 0, "初始年份来自配置")
	assert_eq(state.tick, 0, "初始 tick 为 0")
	assert_eq(state.divine_points, 10, "初始神恩点数来自配置")
	assert_eq(state.environment_id, "abundant", "环境记录正确")
	assert_eq(state.seed_value, 12345, "种子记录正确")
	assert_eq(state.status, GameState.STATUS_ONGOING, "状态为进行中")
	assert_true(state.game_id != "", "应生成游戏 ID")
	assert_eq(state.log.size(), 1, "创世应写入一条日志")
	assert_eq(str(state.log[0]["type"]), "founding", "日志类型为创世")
	for stream_name in DataManager.get_stream_names():
		assert_true(state.rng_streams.has(str(stream_name)), "状态包含随机流：%s" % stream_name)
	assert_true(GameManager.simulator != null, "新游戏应创建世界模拟器")
	assert_eq(GameManager.simulator.agents.size(), 20, "世界初始有 20 位居民")
	assert_eq(GameManager.simulator.families.size(), 4, "世界初始有 4 个家族")


func test_new_game_rejects_invalid_inputs() -> void:
	assert_false(GameManager.new_game("unknown_env", 1).get("ok", true), "未知环境应被拒绝")
	assert_false(GameManager.new_game("abundant", RngService.MAX_SEED + 1).get("ok", true), "越界种子应被拒绝")
	assert_false(GameManager.new_game("abundant", -2).get("ok", true), "非法负种子应被拒绝")
	assert_true(GameManager.state == null, "失败时不应留下半成品状态")
	assert_true(GameManager.simulator == null, "失败时不应留下世界模拟器")


func test_new_game_random_seed_is_valid() -> void:
	var result: Dictionary = GameManager.new_game("island")
	assert_true(result.get("ok", false), "随机种子创建应成功")
	assert_true(RngManager.is_valid_seed(GameManager.state.seed_value), "随机种子应在合法范围")
	assert_true(GameManager.state.seed_value >= 0, "随机种子非负")


func test_same_seed_reproduces_identical_initial_world() -> void:
	GameManager.new_game("arid", 20261226)
	var first: Dictionary = GameManager.state.to_dict()
	var first_world: Dictionary = GameManager.simulator.to_dict()
	var first_draw: int = GameManager.rng.get_stream("events").randi()
	GameManager.new_game("arid", 20261226)
	var second: Dictionary = GameManager.state.to_dict()
	var second_world: Dictionary = GameManager.simulator.to_dict()
	var second_draw: int = GameManager.rng.get_stream("events").randi()
	first.erase("game_id")
	first.erase("created_at")
	second.erase("game_id")
	second.erase("created_at")
	assert_true(first == second, "相同种子应得到相同初始状态")
	assert_true(first_world == second_world, "相同种子应得到相同初始世界")
	assert_eq(first_draw, second_draw, "相同种子应得到相同随机序列")


func test_step_advances_tick_and_year() -> void:
	GameManager.new_game("abundant", 7)
	var ticks_per_year: int = GameManager.simulator.ticks_per_year()
	var result: Dictionary = GameManager.step(ticks_per_year * 2 + 3)
	assert_true(result.get("ok", false), "推进世界应成功")
	assert_eq(GameManager.state.tick, ticks_per_year * 2 + 3, "tick 正确累加")
	assert_eq(GameManager.state.year, 2, "每 ticks_per_year 个 tick 推进一年")
	assert_eq(GameManager.simulator.tick, ticks_per_year * 2 + 3, "模拟器 tick 与状态同步")
	assert_true(GameManager.step(0).get("ok", true), "推进 0 tick 应允许")
	assert_eq(GameManager.state.tick, ticks_per_year * 2 + 3, "推进 0 tick 不改变状态")


func test_operations_require_active_game() -> void:
	GameManager.abandon_game()
	assert_false(GameManager.has_active_game(), "放弃后没有进行中的游戏")
	assert_false(GameManager.step(1).get("ok", true), "没有对局时不能推进世界")
	assert_false(GameManager.save_game_to_slot(0).get("ok", true), "没有对局时不能保存")
