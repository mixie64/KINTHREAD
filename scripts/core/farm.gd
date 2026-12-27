class_name Farm
extends RefCounted
## 农田：最小可用农业的数据对象（单一作物）。状态：empty（空田）→ growing（生长）→ ripe（成熟待收）→ empty。

const STATE_EMPTY := "empty"
const STATE_GROWING := "growing"
const STATE_RIPE := "ripe"

var id: int = 0
var x: int = 0
var y: int = 0
var owner_clan_id: int = -1
var state: String = STATE_EMPTY
var growth: float = 0.0
var pending_yield: float = 0.0
var created_tick: int = 0
var planted_tick: int = -1
var ripe_tick: int = -1
var total_planted: float = 0.0
var total_harvested: float = 0.0


func cell() -> Vector2i:
	return Vector2i(x, y)


func to_dict() -> Dictionary:
	return {
		"id": id,
		"x": x,
		"y": y,
		"owner_clan_id": owner_clan_id,
		"state": state,
		"growth": growth,
		"pending_yield": pending_yield,
		"created_tick": created_tick,
		"planted_tick": planted_tick,
		"ripe_tick": ripe_tick,
		"total_planted": total_planted,
		"total_harvested": total_harvested,
	}


static func from_dict(data: Dictionary) -> Farm:
	var f := Farm.new()
	f.id = int(data.get("id", 0))
	f.x = int(data.get("x", 0))
	f.y = int(data.get("y", 0))
	f.owner_clan_id = int(data.get("owner_clan_id", -1))
	f.state = str(data.get("state", STATE_EMPTY))
	f.growth = float(data.get("growth", 0.0))
	f.pending_yield = float(data.get("pending_yield", 0.0))
	f.created_tick = int(data.get("created_tick", 0))
	f.planted_tick = int(data.get("planted_tick", -1))
	f.ripe_tick = int(data.get("ripe_tick", -1))
	f.total_planted = float(data.get("total_planted", 0.0))
	f.total_harvested = float(data.get("total_harvested", 0.0))
	return f
