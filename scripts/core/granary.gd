class_name Granary
extends RefCounted
## 粮仓：独立建筑对象，产权归氏族（owner_clan_id），可设置共同使用氏族（user_clan_ids）。
## 只保存结构与库存数据；建造、存取、账目由 GranarySystem 与 ResourceSystem 负责。

const STATE_UNDER_CONSTRUCTION := "under_construction"
const STATE_COMPLETE := "complete"

var id: int = 0
var x: int = 0
var y: int = 0
var owner_clan_id: int = -1
var user_clan_ids: Array[int] = []
var state: String = STATE_UNDER_CONSTRUCTION
var wood_invested: float = 0.0
var build_cost_wood: float = 10.0
var capacity: float = 40.0
var stored_food: float = 0.0
var created_tick: int = 0
var completed_tick: int = -1
var total_deposited: float = 0.0
var total_withdrawn: float = 0.0


func cell() -> Vector2i:
	return Vector2i(x, y)


func is_complete() -> bool:
	return state == STATE_COMPLETE


func build_progress() -> float:
	if build_cost_wood <= 0.0:
		return 1.0 if is_complete() else 0.0
	return clampf(wood_invested / build_cost_wood, 0.0, 1.0)


func free_capacity() -> float:
	return maxf(0.0, capacity - stored_food)


func to_dict() -> Dictionary:
	return {
		"id": id,
		"x": x,
		"y": y,
		"owner_clan_id": owner_clan_id,
		"user_clan_ids": user_clan_ids.duplicate(),
		"state": state,
		"wood_invested": wood_invested,
		"build_cost_wood": build_cost_wood,
		"capacity": capacity,
		"stored_food": stored_food,
		"created_tick": created_tick,
		"completed_tick": completed_tick,
		"total_deposited": total_deposited,
		"total_withdrawn": total_withdrawn,
	}


static func from_dict(data: Dictionary) -> Granary:
	var g := Granary.new()
	g.id = int(data.get("id", 0))
	g.x = int(data.get("x", 0))
	g.y = int(data.get("y", 0))
	g.owner_clan_id = int(data.get("owner_clan_id", -1))
	var users: Variant = data.get("user_clan_ids", [])
	if users is Array:
		for uid in (users as Array):
			if not g.user_clan_ids.has(int(uid)):
				g.user_clan_ids.append(int(uid))
	g.state = str(data.get("state", STATE_UNDER_CONSTRUCTION))
	g.wood_invested = float(data.get("wood_invested", 0.0))
	g.build_cost_wood = float(data.get("build_cost_wood", 10.0))
	g.capacity = float(data.get("capacity", 40.0))
	g.stored_food = float(data.get("stored_food", 0.0))
	g.created_tick = int(data.get("created_tick", 0))
	g.completed_tick = int(data.get("completed_tick", -1))
	g.total_deposited = float(data.get("total_deposited", 0.0))
	g.total_withdrawn = float(data.get("total_withdrawn", 0.0))
	return g
