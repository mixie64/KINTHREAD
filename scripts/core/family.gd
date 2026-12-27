class_name Family
extends RefCounted
## 家族：由亲属关系构成的社会群体（与住所产权、地理聚落分离）。

var id: int = 0
var name: String = ""
var color: Color = Color.WHITE
var member_ids: Array[int] = []
## 家族拥有的房屋（产权索引，与房屋实际居住者 resident_ids 分离）
var house_ids: Array[int] = []
var wealth: float = 0.0


func to_dict() -> Dictionary:
	return {
		"id": id,
		"name": name,
		"color": color.to_html(false),
		"member_ids": member_ids.duplicate(),
		"house_ids": house_ids.duplicate(),
		"wealth": wealth,
	}


static func from_dict(data: Dictionary) -> Family:
	var family := Family.new()
	family.id = int(data.get("id", 0))
	family.name = str(data.get("name", ""))
	family.color = Color(str(data.get("color", "#ffffff")))
	family.wealth = float(data.get("wealth", 0.0))
	var members: Variant = data.get("member_ids", [])
	if members is Array:
		for m in members:
			family.member_ids.append(int(m))
	var owned: Variant = data.get("house_ids", [])
	if owned is Array:
		for h in owned:
			family.house_ids.append(int(h))
	return family
