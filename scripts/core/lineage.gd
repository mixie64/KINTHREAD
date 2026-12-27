class_name Lineage
extends RefCounted
## 世系群：可以追溯共同祖先的亲属群体（B3）。成员资格独立于 Genealogy 事实边；
## 分裂后保留原世系历史，新世系记录 parent_lineage_id。

const STATUS_ACTIVE := "active"
const STATUS_SPLIT := "split"
const STATUS_DISSOLVED := "dissolved"

var id: int = 0
var name: String = ""
var founding_ancestor_id: int = -1
var parent_lineage_id: int = -1
var member_ids: Array[int] = []
var founding_generation: int = 0
var identity_strength: float = 0.5
var continuity: float = 0.5
var political_autonomy: float = 0.3
var status: String = STATUS_ACTIVE
var created_tick: int = 0
var dissolved_tick: int = -1
## 稳定的世系群颜色（十六进制 RGB；由 lineage_id 确定性分配，分裂时新世系获得新颜色，原世系颜色不变）
var color: String = ""


func is_active() -> bool:
	return status == STATUS_ACTIVE and dissolved_tick < 0


static func _q(value: float) -> float:
	return round(value * 10000.0) / 10000.0


func to_dict() -> Dictionary:
	return {
		"id": id,
		"name": name,
		"founding_ancestor_id": founding_ancestor_id,
		"parent_lineage_id": parent_lineage_id,
		"member_ids": member_ids.duplicate(),
		"founding_generation": founding_generation,
		"identity_strength": _q(identity_strength),
		"continuity": _q(continuity),
		"political_autonomy": _q(political_autonomy),
		"status": status,
		"created_tick": created_tick,
		"dissolved_tick": dissolved_tick,
		"color": color,
	}


static func from_dict(data: Dictionary) -> Lineage:
	var l := Lineage.new()
	l.id = int(data.get("id", 0))
	l.name = str(data.get("name", ""))
	l.founding_ancestor_id = int(data.get("founding_ancestor_id", -1))
	l.parent_lineage_id = int(data.get("parent_lineage_id", -1))
	var members: Variant = data.get("member_ids", [])
	if members is Array:
		for m in (members as Array):
			l.member_ids.append(int(m))
	l.founding_generation = int(data.get("founding_generation", 0))
	l.identity_strength = _q(float(data.get("identity_strength", 0.5)))
	l.continuity = _q(float(data.get("continuity", 0.5)))
	l.political_autonomy = _q(float(data.get("political_autonomy", 0.3)))
	l.status = str(data.get("status", STATUS_ACTIVE))
	l.created_tick = int(data.get("created_tick", 0))
	l.dissolved_tick = int(data.get("dissolved_tick", -1))
	l.color = str(data.get("color", ""))
	if l.color == "":
		l.color = color_for_id(l.id)
	return l


## 稳定颜色分配器：按 id 黄金角分布色相，避免颜色过近且不依赖组织列表排序或随机数。
static func color_for_id(lineage_id: int) -> String:
	var hue := fmod(float(lineage_id) * 0.61803398875, 1.0)
	var sat := 0.52 + 0.16 * float(posmod(lineage_id * 3, 3))
	var val := 0.82
	return Color.from_hsv(hue, sat, val).to_html(false)
