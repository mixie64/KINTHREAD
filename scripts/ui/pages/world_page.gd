extends Control
## 世界页面：展示当前文明状态与环境信息，并提供推进时间入口。
## 只读取 GameManager 的状态，不直接修改 GameState。

signal notify(message: String)

const MAX_LOG_LINES := 8

@onready var _env_name: Label = %EnvName
@onready var _env_challenge: Label = %EnvChallenge
@onready var _env_description: Label = %EnvDescription
@onready var _env_yield: Label = %EnvYield
@onready var _year_value: Label = %YearValue
@onready var _turn_value: Label = %TurnValue
@onready var _divine_value: Label = %DivineValue
@onready var _seed_value: Label = %SeedValue
@onready var _env_value: Label = %EnvValue
@onready var _status_value: Label = %StatusValue
@onready var _advance_button: Button = %AdvanceButton
@onready var _advance_hint: Label = %AdvanceHint
@onready var _log_list: VBoxContainer = %LogList
@onready var _log_empty: Label = %LogEmpty


func _ready() -> void:
	UiTheme.apply(self)
	_advance_button.pressed.connect(_on_advance_pressed)


func refresh(state: GameState) -> void:
	if state == null:
		return
	var env: Dictionary = DataManager.get_environment(state.environment_id)
	var env_name := str(env.get("name", state.environment_id))
	_env_name.text = env_name
	_env_challenge.text = "主要挑战：%s" % str(env.get("challenge", "—"))
	_env_description.text = str(env.get("description", ""))
	_env_yield.text = "食物产量倍率 ×%.2f" % float(env.get("food_yield_multiplier", 1.0))

	var total_turns: int = GameManager.get_total_turns()
	var years_per_turn := int(DataManager.get_game_value("years_per_turn", 5))
	_year_value.text = "第 %d 年" % state.year
	_turn_value.text = "%d / %d" % [state.turn, total_turns]
	_divine_value.text = str(state.divine_points)
	_seed_value.text = str(state.seed_value)
	_env_value.text = env_name
	_status_value.text = "进行中" if state.is_ongoing() else "已结束"

	var reached_end: bool = state.turn >= total_turns or not state.is_ongoing()
	_advance_button.disabled = reached_end
	_advance_button.text = "推进时间（+%d 年）" % years_per_turn
	if reached_end:
		_advance_hint.text = "已抵达第 %d 年。终局灾难与结算将在阶段 8 接入。" % state.year
	else:
		_advance_hint.text = "阶段 1 仅推进历法并写入日志；人口与资源结算将在阶段 2、5 接入。"
	_refresh_log(state)


func _refresh_log(state: GameState) -> void:
	for child in _log_list.get_children():
		_log_list.remove_child(child)
		child.queue_free()
	var total := state.log.size()
	_log_empty.visible = total == 0
	var shown := 0
	for i in range(total - 1, -1, -1):
		if shown >= MAX_LOG_LINES:
			break
		var entry: Variant = state.log[i]
		if not (entry is Dictionary):
			continue
		var label := Label.new()
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		label.add_theme_font_size_override("font_size", 24)
		label.add_theme_color_override("font_color", UiTheme.COLOR_INK)
		label.text = "第 %d 年 · %s" % [int(entry.get("year", 0)), str(entry.get("text", ""))]
		_log_list.add_child(label)
		shown += 1


func _on_advance_pressed() -> void:
	var result: Dictionary = GameManager.advance_turn()
	if not result.get("ok", false):
		notify.emit(str(result.get("error", "无法推进时间")))
		return
	notify.emit("时间推进至第 %d 年。" % GameManager.state.year)
