class_name WorldHistory
extends RefCounted
## 世界历史：记录重要世界事件（出生、死亡、伴侣、收养、房屋等），供观察、测试与未来时间轴使用。
## 纯数据，不参与任何数值计算。

## 事件来源：区分自然事件、居民自主行为、制度执行与玩家干预
const SOURCE_NATURAL := "natural"
const SOURCE_AGENT := "agent"
const SOURCE_INSTITUTION := "institution"
const SOURCE_PLAYER := "player_intervention"

var next_event_id: int = 1
var ticks_per_year: int = 20
var events: Array = []


func configure(tps: int) -> void:
	ticks_per_year = maxi(tps, 1)


func year_of(tick: int) -> int:
	return tick / maxi(ticks_per_year, 1)


## 追加事件并返回事件字典。
## x, y 为事件发生地（无则 -1）；agent_ids 为涉及人物；family_id 为涉及家族（无则 -1）。
func add_event(tick: int, type: String, text: String, x: int = -1, y: int = -1, agent_ids: Array = [], family_id: int = -1, settlement_id: int = -1, data: Dictionary = {}, source: String = SOURCE_NATURAL) -> Dictionary:
	var ids: Array[int] = []
	for a in agent_ids:
		ids.append(int(a))
	var event := {
		"id": next_event_id,
		"tick": tick,
		"year": year_of(tick),
		"type": type,
		"text": text,
		"x": x,
		"y": y,
		"agent_ids": ids,
		"family_id": family_id,
		"settlement_id": settlement_id,
		"source": source if source != "" else SOURCE_NATURAL,
		"data": _normalize_data(data) if data is Dictionary else {},
	}
	next_event_id += 1
	events.append(event)
	return event


func count() -> int:
	return events.size()


func events_of_type(type: String) -> Array:
	var out: Array = []
	for ev in events:
		if str((ev as Dictionary).get("type", "")) == type:
			out.append(ev)
	return out


func events_involving(agent_id: int) -> Array:
	var out: Array = []
	for ev in events:
		var ids: Variant = (ev as Dictionary).get("agent_ids", [])
		if ids is Array and (ids as Array).has(agent_id):
			out.append(ev)
	return out


func events_of_source(source: String) -> Array:
	var out: Array = []
	for ev in events:
		if str((ev as Dictionary).get("source", SOURCE_NATURAL)) == source:
			out.append(ev)
	return out


## 与某氏族相关的历史事件（data 中记录 clan_id / clan_a / clan_b / old_clan_id 等）。
func events_for_clan(clan_id: int) -> Array:
	var out: Array = []
	for ev in events:
		var d: Variant = (ev as Dictionary).get("data", {})
		if not (d is Dictionary):
			continue
		var dd: Dictionary = d
		if int(dd.get("clan_id", -2)) == clan_id or int(dd.get("clan_a", -2)) == clan_id or int(dd.get("clan_b", -2)) == clan_id or int(dd.get("old_clan_id", -2)) == clan_id:
			out.append(ev)
	return out


## 最近 limit 条事件（按发生顺序，返回最后 limit 条）。
func recent(limit: int) -> Array:
	if limit <= 0:
		return []
	var start := maxi(events.size() - limit, 0)
	var out: Array = []
	for i in range(start, events.size()):
		out.append(events[i])
	return out


func to_dict() -> Dictionary:
	return {
		"next_event_id": next_event_id,
		"events": events.duplicate(true),
	}


func from_dict(data: Dictionary) -> void:
	events.clear()
	var max_id := 0
	var raw_events: Variant = data.get("events", [])
	if raw_events is Array:
		for entry in raw_events:
			if not (entry is Dictionary):
				continue
			var raw: Dictionary = entry
			var ids: Array[int] = []
			var raw_ids: Variant = raw.get("agent_ids", [])
			if raw_ids is Array:
				for a in raw_ids:
					ids.append(int(a))
			var data_in: Variant = raw.get("data", {})
			var event := {
				"id": int(raw.get("id", 0)),
				"tick": int(raw.get("tick", 0)),
				"year": int(raw.get("year", 0)),
				"type": str(raw.get("type", "")),
				"text": str(raw.get("text", "")),
				"x": int(raw.get("x", -1)),
				"y": int(raw.get("y", -1)),
				"agent_ids": ids,
				"family_id": int(raw.get("family_id", -1)),
				"settlement_id": int(raw.get("settlement_id", -1)),
				"source": str(raw.get("source", SOURCE_NATURAL)),
				"data": _normalize_data(data_in) if data_in is Dictionary else {},
			}
			events.append(event)
			if int(event["id"]) > max_id:
				max_id = int(event["id"])
	next_event_id = maxi(int(data.get("next_event_id", 1)), max_id + 1)


## JSON 解析会把整数值变成浮点，这里递归还原 data 中的整数，保证读档后世界快照与存档前逐字段一致。
func _normalize_data(value: Variant) -> Variant:
	if value is Dictionary:
		var out: Dictionary = {}
		for key in (value as Dictionary).keys():
			out[key] = _normalize_data((value as Dictionary)[key])
		return out
	if value is Array:
		var arr: Array = []
		for item in (value as Array):
			arr.append(_normalize_data(item))
		return arr
	if typeof(value) == TYPE_FLOAT:
		var f := float(value)
		if is_equal_approx(f, round(f)):
			return int(round(f))
	return value
