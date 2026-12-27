class_name Clan
extends RefCounted
## 氏族：通过共同祖先认同、继嗣规则、社会承认或其他文化规则形成的群体。
## 成员资格由继嗣制度决定（Agent.clan_id 与 member_ids 同步维护），不等同于生物学亲子或居住。
## 一个氏族的成员可以分散在多个聚落，一个聚落也可以有多个氏族成员。

var id: int = 0
var name: String = ""
var member_ids: Array[int] = []
## 该氏族实行的继嗣规则（由所属亲属制度提供，这里保留冗余便于查询/历史）
var descent_rule: String = "bilateral"
var tribe_id: int = -1
var institution_id: String = "default"
var totem_id: int = -1
var created_tick: int = 0
var dissolved_tick: int = -1
# ===== B3 组织演化字段 =====
var constituent_lineages: Array[int] = []
var founding_ancestor_id: int = -1
var ancestor_narrative_id: int = -1
var ancestor_narrative: String = ""
var identity_strength: float = 0.5
var membership_rule: String = "descent"
var marriage_rule_override: String = ""
var internal_cooperation: float = 0.5
var political_autonomy: float = 0.3
## unformed / emerging / established / institutionalized / declining / dissolved
var status: String = "established"
var parent_org_type: String = ""
var parent_org_id: int = -1


func is_active() -> bool:
	return dissolved_tick < 0 and status != "dissolved"


static func _q(value: float) -> float:
	return round(value * 10000.0) / 10000.0


func to_dict() -> Dictionary:
	return {
		"id": id,
		"name": name,
		"member_ids": member_ids.duplicate(),
		"descent_rule": descent_rule,
		"tribe_id": tribe_id,
		"institution_id": institution_id,
		"totem_id": totem_id,
		"created_tick": created_tick,
		"dissolved_tick": dissolved_tick,
		"constituent_lineages": constituent_lineages.duplicate(),
		"founding_ancestor_id": founding_ancestor_id,
		"ancestor_narrative_id": ancestor_narrative_id,
		"ancestor_narrative": ancestor_narrative,
		"identity_strength": _q(identity_strength),
		"membership_rule": membership_rule,
		"marriage_rule_override": marriage_rule_override,
		"internal_cooperation": _q(internal_cooperation),
		"political_autonomy": _q(political_autonomy),
		"status": status,
		"parent_org_type": parent_org_type,
		"parent_org_id": parent_org_id,
	}


static func from_dict(data: Dictionary) -> Clan:
	var c := Clan.new()
	c.id = int(data.get("id", 0))
	c.name = str(data.get("name", ""))
	var members: Variant = data.get("member_ids", [])
	if members is Array:
		for m in members:
			c.member_ids.append(int(m))
	c.descent_rule = str(data.get("descent_rule", "bilateral"))
	c.tribe_id = int(data.get("tribe_id", -1))
	c.institution_id = str(data.get("institution_id", "default"))
	c.totem_id = int(data.get("totem_id", -1))
	c.created_tick = int(data.get("created_tick", 0))
	c.dissolved_tick = int(data.get("dissolved_tick", -1))
	var lin: Variant = data.get("constituent_lineages", [])
	if lin is Array:
		for lid in (lin as Array):
			c.constituent_lineages.append(int(lid))
	c.founding_ancestor_id = int(data.get("founding_ancestor_id", -1))
	c.ancestor_narrative_id = int(data.get("ancestor_narrative_id", -1))
	c.ancestor_narrative = str(data.get("ancestor_narrative", ""))
	c.identity_strength = _q(float(data.get("identity_strength", 0.5)))
	c.membership_rule = str(data.get("membership_rule", "descent"))
	c.marriage_rule_override = str(data.get("marriage_rule_override", ""))
	c.internal_cooperation = _q(float(data.get("internal_cooperation", 0.5)))
	c.political_autonomy = _q(float(data.get("political_autonomy", 0.3)))
	c.status = str(data.get("status", "established" if c.dissolved_tick < 0 else "dissolved"))
	c.parent_org_type = str(data.get("parent_org_type", ""))
	c.parent_org_id = int(data.get("parent_org_id", -1))
	return c
