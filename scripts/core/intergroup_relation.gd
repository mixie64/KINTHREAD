class_name IntergroupRelation
extends RefCounted
## 群体间关系：不同氏族之间的跨群体社会联系（婚姻交换、互助、贸易、仪式、联盟、冲突）。
## 不能塞进 Genealogy：群体关系不等于所有成员之间都有亲属关系。
## 婚姻联系可由真实发生的跨氏族个体伴侣关系派生；其他类型由群体事件/玩家干预建立。

const TYPE_MARRIAGE_EXCHANGE := "marriage_exchange"
const TYPE_MUTUAL_AID := "mutual_aid"
const TYPE_TRADE := "trade"
const TYPE_RITUAL := "ritual"
const TYPE_ALLIANCE := "alliance"
const TYPE_CONFLICT := "conflict"
const ALL_TYPES := [TYPE_MARRIAGE_EXCHANGE, TYPE_MUTUAL_AID, TYPE_TRADE, TYPE_RITUAL, TYPE_ALLIANCE, TYPE_CONFLICT]

var id: int = 0
var type: String = ""
var clan_a: int = -1
var clan_b: int = -1
var since_tick: int = 0
var until_tick: int = -1
var count: int = 1
var data: Dictionary = {}


func is_active() -> bool:
	return until_tick < 0


func to_dict() -> Dictionary:
	return {
		"id": id,
		"type": type,
		"clan_a": clan_a,
		"clan_b": clan_b,
		"since_tick": since_tick,
		"until_tick": until_tick,
		"count": count,
		"data": data.duplicate(true),
	}


static func from_dict(raw: Dictionary) -> IntergroupRelation:
	var r := IntergroupRelation.new()
	r.id = int(raw.get("id", 0))
	r.type = str(raw.get("type", ""))
	r.clan_a = int(raw.get("clan_a", -1))
	r.clan_b = int(raw.get("clan_b", -1))
	r.since_tick = int(raw.get("since_tick", 0))
	r.until_tick = int(raw.get("until_tick", -1))
	r.count = int(raw.get("count", 1))
	var d: Variant = raw.get("data", {})
	if d is Dictionary:
		r.data = (d as Dictionary).duplicate(true)
	return r
