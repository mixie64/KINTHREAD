class_name GameState
extends RefCounted
## 一局游戏的完整状态数据模型（纯数据，不依赖场景树与 UI）。
## tick 与 year 为世界模拟的日历；world 为保存时写入的世界快照（运行期由 WorldSimulator 持有）。

const STATUS_ONGOING := "ongoing"
const STATUS_FINISHED := "finished"

var game_id: String = ""
var created_at: String = ""
var seed_value: int = 0
var environment_id: String = ""
var year: int = 0
var tick: int = 0
var turn: int = 0
var divine_points: int = 0
var status: String = STATUS_ONGOING
var rng_streams: Dictionary = {}
var world: Dictionary = {}
var log: Array = []


func to_dict() -> Dictionary:
	return {
		"game_id": game_id,
		"created_at": created_at,
		"seed_value": seed_value,
		"environment_id": environment_id,
		"year": year,
		"tick": tick,
		"turn": turn,
		"divine_points": divine_points,
		"status": status,
		"rng_streams": rng_streams.duplicate(true),
		"world": world.duplicate(true),
		"log": log.duplicate(true),
	}


## 从字典还原状态；缺少必要字段时返回 null，避免损坏存档进入模拟层。
static func from_dict(data: Dictionary) -> GameState:
	var required: Array[String] = [
		"game_id", "seed_value", "environment_id", "year", "turn", "divine_points", "status",
	]
	for key in required:
		if not data.has(key):
			push_error("GameState.from_dict: 缺少字段 %s" % key)
			return null
	var state := GameState.new()
	state.game_id = str(data["game_id"])
	state.created_at = str(data.get("created_at", ""))
	state.seed_value = int(data["seed_value"])
	state.environment_id = str(data["environment_id"])
	state.year = int(data["year"])
	state.tick = int(data.get("tick", 0))
	state.turn = int(data["turn"])
	state.divine_points = int(data["divine_points"])
	state.status = str(data["status"])
	var streams: Variant = data.get("rng_streams", {})
	if streams is Dictionary:
		state.rng_streams = streams.duplicate(true)
	var world_data: Variant = data.get("world", {})
	if world_data is Dictionary:
		state.world = world_data.duplicate(true)
	# JSON 解析后数字会变成浮点数，这里统一还原为整数，保证读档后的状态与存档前一致。
	var entries: Variant = data.get("log", [])
	if entries is Array:
		var normalized_log: Array = []
		for entry in entries:
			if entry is Dictionary:
				normalized_log.append({
					"turn": int(entry.get("turn", 0)),
					"year": int(entry.get("year", 0)),
					"type": str(entry.get("type", "")),
					"text": str(entry.get("text", "")),
				})
		state.log = normalized_log
	return state


func add_log(entry_type: String, text: String) -> void:
	log.append({
		"turn": turn,
		"year": year,
		"type": entry_type,
		"text": text,
	})


func is_ongoing() -> bool:
	return status == STATUS_ONGOING
