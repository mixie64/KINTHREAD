class_name Pregnancy
extends RefCounted
## 妊娠记录：独立于 Genealogy 的关系边，记录从受孕到结束的完整生命周期。
## 结束的妊娠记录保留在 ReproductionSystem 中作为历史，不删除。

const STATUS_ONGOING := "ongoing"
const STATUS_DELIVERED := "delivered"
const STATUS_ENDED := "ended"

var id: int = 0
## 承担妊娠的居民
var gestational_agent_id: int = -1
## 生物学亲本（由实际受孕决定记录，不等于伴侣关系）
var biological_parent_ids: Array[int] = []
var conception_tick: int = 0
var due_tick: int = 0
var status: String = STATUS_ONGOING
var end_tick: int = -1
var end_reason: String = ""


func is_active() -> bool:
	return status == STATUS_ONGOING


func to_dict() -> Dictionary:
	return {
		"id": id,
		"gestational_agent_id": gestational_agent_id,
		"biological_parent_ids": biological_parent_ids.duplicate(),
		"conception_tick": conception_tick,
		"due_tick": due_tick,
		"status": status,
		"end_tick": end_tick,
		"end_reason": end_reason,
	}


static func from_dict(data: Dictionary) -> Pregnancy:
	var p := Pregnancy.new()
	p.id = int(data.get("id", 0))
	p.gestational_agent_id = int(data.get("gestational_agent_id", -1))
	var parents: Variant = data.get("biological_parent_ids", [])
	if parents is Array:
		for item in parents:
			p.biological_parent_ids.append(int(item))
	p.conception_tick = int(data.get("conception_tick", 0))
	p.due_tick = int(data.get("due_tick", 0))
	p.status = str(data.get("status", STATUS_ONGOING))
	p.end_tick = int(data.get("end_tick", -1))
	p.end_reason = str(data.get("end_reason", ""))
	return p
