class_name Settlement
extends RefCounted
## 聚落：实际的地理居住区域（与氏族、部落、家庭独立）。
## 一个聚落可以包含多个氏族的成员；一个氏族也可以分布在多个聚落。
## 成员与氏族构成通过房屋居住者与所属氏族派生查询。

var id: int = 0
var name: String = ""
var x: int = 0
var y: int = 0
var house_ids: Array[int] = []
var created_tick: int = 0
var dissolved_tick: int = -1


func to_dict() -> Dictionary:
	return {
		"id": id,
		"name": name,
		"x": x,
		"y": y,
		"house_ids": house_ids.duplicate(),
		"created_tick": created_tick,
		"dissolved_tick": dissolved_tick,
	}


static func from_dict(data: Dictionary) -> Settlement:
	var s := Settlement.new()
	s.id = int(data.get("id", 0))
	s.name = str(data.get("name", ""))
	s.x = int(data.get("x", 0))
	s.y = int(data.get("y", 0))
	var hs: Variant = data.get("house_ids", [])
	if hs is Array:
		for h in hs:
			s.house_ids.append(int(h))
	s.created_tick = int(data.get("created_tick", 0))
	s.dissolved_tick = int(data.get("dissolved_tick", -1))
	return s
