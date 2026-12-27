class_name Facility
extends RefCounted
## 社会基础设施（E 阶段最小版）：公共场所（plaza）、工坊（workshop）、祭祀场所（ritual_site）。
## 产权归氏族；完工后分别提供集体活动、采集工具加成、图腾仪式等最基础实际用途。

const TYPE_PLAZA := "plaza"
const TYPE_WORKSHOP := "workshop"
const TYPE_RITUAL_SITE := "ritual_site"

const TYPE_NAMES := {
	TYPE_PLAZA: "公共场所",
	TYPE_WORKSHOP: "工坊",
	TYPE_RITUAL_SITE: "祭祀场所",
}

const STATE_UNDER_CONSTRUCTION := "under_construction"
const STATE_COMPLETE := "complete"

var id: int = 0
var x: int = 0
var y: int = 0
var type: String = TYPE_PLAZA
var owner_clan_id: int = -1
var state: String = STATE_UNDER_CONSTRUCTION
var wood_invested: float = 0.0
var build_cost_wood: float = 6.0
var created_tick: int = 0
var completed_tick: int = -1
var gatherings_held: int = 0
var total_attendees: int = 0


func cell() -> Vector2i:
	return Vector2i(x, y)


func is_complete() -> bool:
	return state == STATE_COMPLETE


func type_name() -> String:
	return str(TYPE_NAMES.get(type, type))


func build_progress() -> float:
	if build_cost_wood <= 0.0:
		return 1.0 if is_complete() else 0.0
	return clampf(wood_invested / build_cost_wood, 0.0, 1.0)


func to_dict() -> Dictionary:
	return {
		"id": id,
		"x": x,
		"y": y,
		"type": type,
		"owner_clan_id": owner_clan_id,
		"state": state,
		"wood_invested": wood_invested,
		"build_cost_wood": build_cost_wood,
		"created_tick": created_tick,
		"completed_tick": completed_tick,
		"gatherings_held": gatherings_held,
		"total_attendees": total_attendees,
	}


static func from_dict(data: Dictionary) -> Facility:
	var f := Facility.new()
	f.id = int(data.get("id", 0))
	f.x = int(data.get("x", 0))
	f.y = int(data.get("y", 0))
	f.type = str(data.get("type", TYPE_PLAZA))
	f.owner_clan_id = int(data.get("owner_clan_id", -1))
	f.state = str(data.get("state", STATE_UNDER_CONSTRUCTION))
	f.wood_invested = float(data.get("wood_invested", 0.0))
	f.build_cost_wood = float(data.get("build_cost_wood", 6.0))
	f.created_tick = int(data.get("created_tick", 0))
	f.completed_tick = int(data.get("completed_tick", -1))
	f.gatherings_held = int(data.get("gatherings_held", 0))
	f.total_attendees = int(data.get("total_attendees", 0))
	return f
