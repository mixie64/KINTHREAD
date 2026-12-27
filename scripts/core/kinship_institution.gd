class_name KinshipInstitution
extends RefCounted
## 亲属制度：一个社会（或氏族）认可和执行的规则集合，独立于谱系事实（Genealogy）。
## 每个维度单独配置，不合并为单一"母系/父系社会"开关。

const PARTNERSHIP_MONOGAMY := "monogamy"
const PARTNERSHIP_POLYGAMY := "polygamy"
const PARTNERSHIP_POLYGYNY := "polygyny"
const PARTNERSHIP_POLYANDRY := "polyandry"
## 群婚（多伴侣共同结伴）：早期社会形态，由 max_active_partnerships 控制实际伴侣上限
const PARTNERSHIP_GROUP_MARRIAGE := "group_marriage"
const VALID_PARTNERSHIP := [PARTNERSHIP_MONOGAMY, PARTNERSHIP_POLYGAMY, PARTNERSHIP_POLYGYNY, PARTNERSHIP_POLYANDRY, PARTNERSHIP_GROUP_MARRIAGE]
## 世界级「允许的婚姻形式」：与具体氏族制度、实际伴侣上限分开处理。
## group_marriage 需要婚姻集团实体，当前只作为配置项记录，不生成两两多配偶关系。
const VALID_MARRIAGE_FORMS := [PARTNERSHIP_MONOGAMY, PARTNERSHIP_POLYGYNY, PARTNERSHIP_POLYANDRY, PARTNERSHIP_GROUP_MARRIAGE]


## 规范化允许的婚姻形式列表：去重、按固定顺序、过滤非法值；为空时回退一夫一妻制。
static func normalize_allowed_marriage_forms(forms: Variant) -> Array:
	var out: Array = []
	if forms is Array:
		for id in VALID_MARRIAGE_FORMS:
			if (forms as Array).has(id):
				out.append(id)
	if out.is_empty():
		out.append(PARTNERSHIP_MONOGAMY)
	return out

const DESCENT_BILATERAL := "bilateral"
const DESCENT_PATRILINEAL := "patrilineal"
const DESCENT_MATRILINEAL := "matrilineal"
const DESCENT_AMBILINEAL := "ambilineal"
const VALID_DESCENT := [DESCENT_BILATERAL, DESCENT_PATRILINEAL, DESCENT_MATRILINEAL, DESCENT_AMBILINEAL]

const RESIDENCE_VIRILOCAL := "virilocal"
const RESIDENCE_UXORILOCAL := "uxorilocal"
const RESIDENCE_NEOLOCAL := "neolocal"
const RESIDENCE_AMBILOCAL := "ambilocal"
const VALID_RESIDENCE := [RESIDENCE_VIRILOCAL, RESIDENCE_UXORILOCAL, RESIDENCE_NEOLOCAL, RESIDENCE_AMBILOCAL]

const MARRIAGE_BILATERAL_OPEN := "bilateral_open"
const MARRIAGE_CLAN_EXOGAMY := "clan_exogamy"
const MARRIAGE_CLAN_ENDOGAMY := "clan_endogamy"
const VALID_MARRIAGE := [MARRIAGE_BILATERAL_OPEN, MARRIAGE_CLAN_EXOGAMY, MARRIAGE_CLAN_ENDOGAMY]

const SOCIAL_PARENT_BIOLOGICAL_ONLY := "biological_only"
const SOCIAL_PARENT_ADOPTION_ALLOWED := "adoption_allowed"
const SOCIAL_PARENT_STEP_ALLOWED := "step_allowed"
const VALID_SOCIAL_PARENT := [SOCIAL_PARENT_BIOLOGICAL_ONLY, SOCIAL_PARENT_ADOPTION_ALLOWED, SOCIAL_PARENT_STEP_ALLOWED]

const CARE_PARENTAL := "parental"
const CARE_MATRILINEAL_KIN := "matrilineal_kin"
const CARE_PATRILINEAL_KIN := "patrilineal_kin"
const CARE_COMMUNAL := "communal"
const VALID_CARE := [CARE_PARENTAL, CARE_MATRILINEAL_KIN, CARE_PATRILINEAL_KIN, CARE_COMMUNAL]

const INHERITANCE_CHILDREN := "children"
const INHERITANCE_CLAN := "clan"
const INHERITANCE_MATRILINEAL := "matrilineal"
const INHERITANCE_PATRILINEAL := "patrilineal"
const INHERITANCE_NONE := "none"
const VALID_INHERITANCE := [INHERITANCE_CHILDREN, INHERITANCE_CLAN, INHERITANCE_MATRILINEAL, INHERITANCE_PATRILINEAL, INHERITANCE_NONE]

var id: String = ""
var name: String = ""
var partnership_system: String = PARTNERSHIP_MONOGAMY
var max_active_partnerships: int = 1
var descent_rule: String = DESCENT_BILATERAL
var residence_rule: String = RESIDENCE_NEOLOCAL
var marriage_rule: String = MARRIAGE_BILATERAL_OPEN
var social_parent_rule: String = SOCIAL_PARENT_BIOLOGICAL_ONLY
var care_rule: String = CARE_PARENTAL
var inheritance_rule: String = INHERITANCE_CHILDREN


## 校验一份制度配置；合法返回空字符串，否则返回错误说明。
static func validate_def(inst_id: String, data: Dictionary) -> String:
	if inst_id == "":
		return "制度 id 不能为空"
	if not (data is Dictionary):
		return "制度 %s 的配置不是对象" % inst_id
	if str(data.get("name", "")) == "":
		return "制度 %s 缺少 name" % inst_id
	var checks := [
		["partnership_system", VALID_PARTNERSHIP],
		["descent_rule", VALID_DESCENT],
		["residence_rule", VALID_RESIDENCE],
		["marriage_rule", VALID_MARRIAGE],
		["social_parent_rule", VALID_SOCIAL_PARENT],
		["care_rule", VALID_CARE],
		["inheritance_rule", VALID_INHERITANCE],
	]
	for item in checks:
		var key := str(item[0])
		var allowed: Array = item[1]
		var value := str(data.get(key, ""))
		if not allowed.has(value):
			return "制度 %s 的 %s 取值无效：%s" % [inst_id, key, value]
	if int(data.get("max_active_partnerships", 0)) < 1:
		return "制度 %s 的 max_active_partnerships 必须大于等于 1" % inst_id
	return ""


func to_dict() -> Dictionary:
	return {
		"id": id,
		"name": name,
		"partnership_system": partnership_system,
		"max_active_partnerships": max_active_partnerships,
		"descent_rule": descent_rule,
		"residence_rule": residence_rule,
		"marriage_rule": marriage_rule,
		"social_parent_rule": social_parent_rule,
		"care_rule": care_rule,
		"inheritance_rule": inheritance_rule,
	}


static func from_dict(inst_id: String, data: Dictionary) -> KinshipInstitution:
	var inst := KinshipInstitution.new()
	inst.id = inst_id
	inst.name = str(data.get("name", inst_id))
	inst.partnership_system = str(data.get("partnership_system", PARTNERSHIP_MONOGAMY))
	inst.max_active_partnerships = maxi(int(data.get("max_active_partnerships", 1)), 1)
	inst.descent_rule = str(data.get("descent_rule", DESCENT_BILATERAL))
	inst.residence_rule = str(data.get("residence_rule", RESIDENCE_NEOLOCAL))
	inst.marriage_rule = str(data.get("marriage_rule", MARRIAGE_BILATERAL_OPEN))
	inst.social_parent_rule = str(data.get("social_parent_rule", SOCIAL_PARENT_BIOLOGICAL_ONLY))
	inst.care_rule = str(data.get("care_rule", CARE_PARENTAL))
	inst.inheritance_rule = str(data.get("inheritance_rule", INHERITANCE_CHILDREN))
	return inst
