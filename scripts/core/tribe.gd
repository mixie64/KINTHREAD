class_name Tribe
extends RefCounted
## 部落：由多个氏族组成的更大社会组织。氏族不必属于任何部落；部落与氏族边界可以变化。
## 成员通过其氏族的 member_ids 派生查询，不重复存储。

var id: int = 0
var name: String = ""
var color: Color = Color("808080")
var clan_ids: Array[int] = []
var created_tick: int = 0
var dissolved_tick: int = -1
# ===== B3 组织演化字段 =====
var founding_ancestor_id: int = -1
var ancestor_narrative_id: int = -1
var ancestor_narrative: String = ""
var identity_strength: float = 0.5
var common_defense_strength: float = 0.5
var ritual_cohesion: float = 0.5
var political_authority: float = 0.4
var resource_sharing: float = 0.3
## independent / contact / alliance / confederation / integrated / declining / dissolved
var status: String = "independent"
var parent_tribe_ids: Array[int] = []


func is_active() -> bool:
	return dissolved_tick < 0 and status != "dissolved"


static func _q(value: float) -> float:
	return round(value * 10000.0) / 10000.0


func to_dict() -> Dictionary:
	return {
		"id": id,
		"name": name,
		"color": color.to_html(false),
		"clan_ids": clan_ids.duplicate(),
		"created_tick": created_tick,
		"dissolved_tick": dissolved_tick,
		"founding_ancestor_id": founding_ancestor_id,
		"ancestor_narrative_id": ancestor_narrative_id,
		"ancestor_narrative": ancestor_narrative,
		"identity_strength": _q(identity_strength),
		"common_defense_strength": _q(common_defense_strength),
		"ritual_cohesion": _q(ritual_cohesion),
		"political_authority": _q(political_authority),
		"resource_sharing": _q(resource_sharing),
		"status": status,
		"parent_tribe_ids": parent_tribe_ids.duplicate(),
	}


static func from_dict(data: Dictionary) -> Tribe:
	var t := Tribe.new()
	t.id = int(data.get("id", 0))
	t.name = str(data.get("name", ""))
	t.color = Color(str(data.get("color", "#808080")))
	var clans: Variant = data.get("clan_ids", [])
	if clans is Array:
		for c in clans:
			t.clan_ids.append(int(c))
	t.created_tick = int(data.get("created_tick", 0))
	t.dissolved_tick = int(data.get("dissolved_tick", -1))
	t.founding_ancestor_id = int(data.get("founding_ancestor_id", -1))
	t.ancestor_narrative_id = int(data.get("ancestor_narrative_id", -1))
	t.ancestor_narrative = str(data.get("ancestor_narrative", ""))
	t.identity_strength = _q(float(data.get("identity_strength", 0.5)))
	t.common_defense_strength = _q(float(data.get("common_defense_strength", 0.5)))
	t.ritual_cohesion = _q(float(data.get("ritual_cohesion", 0.5)))
	t.political_authority = _q(float(data.get("political_authority", 0.4)))
	t.resource_sharing = _q(float(data.get("resource_sharing", 0.3)))
	t.status = str(data.get("status", "independent" if t.dissolved_tick < 0 else "dissolved"))
	var pts: Variant = data.get("parent_tribe_ids", [])
	if pts is Array:
		for pid in (pts as Array):
			t.parent_tribe_ids.append(int(pid))
	return t
