class_name House
extends RefCounted
## 单栋房屋的数据对象：产权（owner_family_id）与实际居住（resident_ids）分离。
## 居民通过 Agent.house_id 记录当前住所；死亡居民保留最后住所作为历史信息。

const STATE_UNDER_CONSTRUCTION := "under_construction"
const STATE_COMPLETE := "complete"

var id: int = 0
var x: int = 0
var y: int = 0
## 产权归属家族（-1 表示无主）
var owner_family_id: int = -1
## 实际居住者（只包含存活且已入住的居民 id，按入住顺序/Agent id 升序）
var resident_ids: Array[int] = []
var state: String = STATE_UNDER_CONSTRUCTION
## 已投入建造的木材（属于世界木材总量的一部分，不是消耗）
var wood_invested: float = 0.0
var build_cost_wood: float = 8.0
var capacity: int = 6
var durability: float = 100.0
var max_durability: float = 100.0
var created_tick: int = 0
var completed_tick: int = -1


func cell() -> Vector2i:
	return Vector2i(x, y)


func is_complete() -> bool:
	return state == STATE_COMPLETE


func build_progress() -> float:
	if build_cost_wood <= 0.0:
		return 1.0 if is_complete() else 0.0
	return clampf(wood_invested / build_cost_wood, 0.0, 1.0)


func to_dict() -> Dictionary:
	return {
		"id": id,
		"x": x,
		"y": y,
		"owner_family_id": owner_family_id,
		"resident_ids": resident_ids.duplicate(),
		"state": state,
		"wood_invested": wood_invested,
		"build_cost_wood": build_cost_wood,
		"capacity": capacity,
		"durability": durability,
		"max_durability": max_durability,
		"created_tick": created_tick,
		"completed_tick": completed_tick,
	}


static func from_dict(data: Dictionary) -> House:
	var house := House.new()
	house.id = int(data.get("id", 0))
	house.x = int(data.get("x", 0))
	house.y = int(data.get("y", 0))
	house.owner_family_id = int(data.get("owner_family_id", -1))
	var residents: Variant = data.get("resident_ids", [])
	if residents is Array:
		for rid in residents:
			house.resident_ids.append(int(rid))
	house.state = str(data.get("state", STATE_UNDER_CONSTRUCTION))
	house.wood_invested = float(data.get("wood_invested", 0.0))
	house.build_cost_wood = float(data.get("build_cost_wood", 8.0))
	house.capacity = int(data.get("capacity", 6))
	house.durability = float(data.get("durability", 100.0))
	house.max_durability = float(data.get("max_durability", 100.0))
	house.created_tick = int(data.get("created_tick", 0))
	house.completed_tick = int(data.get("completed_tick", -1))
	return house
