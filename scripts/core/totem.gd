class_name Totem
extends RefCounted
## 图腾：动物、植物或其他自然与文化象征，与氏族关联（Clan.totem_id）。
## 氏族可以没有图腾；图腾与氏族的对应关系不是固定的动物模板。

var id: int = 0
var name: String = ""
var category: String = ""
var symbolic_meaning: String = ""
var taboos: Array[String] = []
var created_tick: int = 0


func to_dict() -> Dictionary:
	return {
		"id": id,
		"name": name,
		"category": category,
		"symbolic_meaning": symbolic_meaning,
		"taboos": taboos.duplicate(),
		"created_tick": created_tick,
	}


## 在画布上绘制氏族图腾图案（供世界地图居民/建筑与谱系图节点共用）。
## totem_id > 0 时按图腾名称/编号绘制（鹿=分叉鹿角、鹭=翼与长喙、其他=菱形或十字）；
## 无图腾氏族（totem_id < 0）用 fallback_clan_id 的奇偶绘制横/竖短杠作为区分。
static func draw_mark(canvas: CanvasItem, center: Vector2, size: float, totem_id: int, totem_name: String, fallback_clan_id: int = -1, color: Color = Color(1.0, 0.97, 0.85, 0.95)) -> void:
	var r := maxf(size * 0.5, 1.5)
	var w := maxf(1.0, size * 0.16)
	if totem_id > 0:
		if totem_name.contains("鹿") or totem_id == 1:
			# 鹿角：两侧分叉短线 + 中间小脸
			canvas.draw_line(center + Vector2(-r * 0.7, -r * 0.1), center + Vector2(-r * 1.5, -r * 1.1), color, w)
			canvas.draw_line(center + Vector2(-r * 0.9, -r * 0.5), center + Vector2(-r * 1.7, -r * 0.4), color, w)
			canvas.draw_line(center + Vector2(r * 0.7, -r * 0.1), center + Vector2(r * 1.5, -r * 1.1), color, w)
			canvas.draw_line(center + Vector2(r * 0.9, -r * 0.5), center + Vector2(r * 1.7, -r * 0.4), color, w)
			canvas.draw_rect(Rect2(center.x - r * 0.35, center.y + r * 0.05, r * 0.7, r * 0.7), color, true)
		elif totem_name.contains("鹭") or totem_id == 2:
			# 鹭：斜翼与长喙
			canvas.draw_line(center + Vector2(-r * 1.2, r * 0.5), center + Vector2(r * 0.8, -r * 0.8), color, w)
			canvas.draw_line(center + Vector2(-r * 0.3, r * 0.9), center + Vector2(r * 1.3, r * 0.0), color, w)
			canvas.draw_circle(center + Vector2(r * 0.9, -r * 0.85), maxf(1.0, size * 0.16), color)
		elif totem_id % 2 == 0:
			# 其他图腾：菱形
			canvas.draw_line(center + Vector2(-r, 0), center + Vector2(0, -r), color, w)
			canvas.draw_line(center + Vector2(0, -r), center + Vector2(r, 0), color, w)
			canvas.draw_line(center + Vector2(r, 0), center + Vector2(0, r), color, w)
			canvas.draw_line(center + Vector2(0, r), center + Vector2(-r, 0), color, w)
		else:
			# 其他图腾：十字
			canvas.draw_line(center + Vector2(-r, 0), center + Vector2(r, 0), color, w)
			canvas.draw_line(center + Vector2(0, -r), center + Vector2(0, r), color, w)
	elif fallback_clan_id >= 0:
		# 无图腾氏族：按氏族编号奇偶绘制横/竖短杠
		if fallback_clan_id % 2 == 0:
			canvas.draw_line(center + Vector2(-r, 0), center + Vector2(r, 0), color, w)
		else:
			canvas.draw_line(center + Vector2(0, -r), center + Vector2(0, r), color, w)


static func from_dict(data: Dictionary) -> Totem:
	var t := Totem.new()
	t.id = int(data.get("id", 0))
	t.name = str(data.get("name", ""))
	t.category = str(data.get("category", ""))
	t.symbolic_meaning = str(data.get("symbolic_meaning", ""))
	var raw_taboos: Variant = data.get("taboos", [])
	if raw_taboos is Array:
		for item in raw_taboos:
			t.taboos.append(str(item))
	t.created_tick = int(data.get("created_tick", 0))
	return t
