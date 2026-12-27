class_name OrganizationRelation
extends RefCounted
## 组织关系（多对多）：descended_from / merged_from / absorbed_from / allied_with / split_from / dissolved_into。
## 独立于 Genealogy：组织关系不改变任何生物或社会亲属事实。

const TYPE_DESCENDED_FROM := "descended_from"
const TYPE_MERGED_FROM := "merged_from"
const TYPE_ABSORBED_FROM := "absorbed_from"
const TYPE_ALLIED_WITH := "allied_with"
const TYPE_SPLIT_FROM := "split_from"
const TYPE_DISSOLVED_INTO := "dissolved_into"
const ALL_TYPES := [
	TYPE_DESCENDED_FROM, TYPE_MERGED_FROM, TYPE_ABSORBED_FROM,
	TYPE_ALLIED_WITH, TYPE_SPLIT_FROM, TYPE_DISSOLVED_INTO,
]

var id: int = 0
var type: String = ""
var source_type: String = ""  # "lineage" / "clan" / "tribe"
var source_id: int = -1
var target_type: String = ""
var target_id: int = -1
var since_tick: int = 0
var data: Dictionary = {}


func to_dict() -> Dictionary:
	return {
		"id": id,
		"type": type,
		"source_type": source_type,
		"source_id": source_id,
		"target_type": target_type,
		"target_id": target_id,
		"since_tick": since_tick,
		"data": data.duplicate(true),
	}


static func from_dict(raw: Dictionary) -> OrganizationRelation:
	var r := OrganizationRelation.new()
	r.id = int(raw.get("id", 0))
	r.type = str(raw.get("type", ""))
	r.source_type = str(raw.get("source_type", ""))
	r.source_id = int(raw.get("source_id", -1))
	r.target_type = str(raw.get("target_type", ""))
	r.target_id = int(raw.get("target_id", -1))
	r.since_tick = int(raw.get("since_tick", 0))
	var d: Variant = raw.get("data", {})
	if d is Dictionary:
		r.data = (d as Dictionary).duplicate(true)
	return r
