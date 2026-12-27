class_name RelationshipSystem
extends RefCounted
## 接触与熟悉度：分两层记录居民之间的关系基础。
## 第一层「空间接触」：仅记录两人是否有机会接近（contacts / first_tick / last_tick），不增加熟悉度。
## 第二层「有效互动」：只有实际发生的共同劳动等互动才增加熟悉度（interactions / last_interaction_tick / familiarity）。
## 独立于谱系边表：每对居民只保留累计数据，不记录每次事件；过期记录会被清理。
## 身份关系（同家族、同房屋、亲子）不会直接增加熟悉度，必须通过实际互动。

const QUANT := 10000.0
const PAIR_KEY_FACTOR := 100000

var _agents: Array
var _cfg: Dictionary
var _stats: Dictionary = {}
## pair_key(int) -> {a, b, first_tick, last_tick, contacts, interactions,
##                   familiarity, last_interaction_tick, last_update_tick}
var records: Dictionary = {}
## agent_id -> Array[pair_key]（内存索引，不序列化）
var _by_agent: Dictionary = {}
## 衰减/过期扫描用的紧凑槽位数组（不序列化）：避免每次扫描逐条访问嵌套 Dictionary
var _rec_keys: PackedInt32Array = PackedInt32Array()
var _rec_last_tick: PackedInt32Array = PackedInt32Array()
var _rec_last_inter: PackedInt32Array = PackedInt32Array()
var _rec_fam: PackedFloat32Array = PackedFloat32Array()
var _rec_slot: Dictionary = {}
var _rec_free: PackedInt32Array = PackedInt32Array()


func _clear_slots() -> void:
	_rec_keys.clear()
	_rec_last_tick.clear()
	_rec_last_inter.clear()
	_rec_fam.clear()
	_rec_slot.clear()
	_rec_free.clear()


func _register_slot(key: int, rec: Dictionary) -> int:
	var slot := 0
	if not _rec_free.is_empty():
		slot = _rec_free[_rec_free.size() - 1]
		_rec_free.remove_at(_rec_free.size() - 1)
		_rec_keys[slot] = key
		_rec_last_tick[slot] = int(rec["last_tick"])
		_rec_last_inter[slot] = int(rec["last_interaction_tick"])
		_rec_fam[slot] = float(rec["familiarity"])
	else:
		slot = _rec_keys.size()
		_rec_keys.append(key)
		_rec_last_tick.append(int(rec["last_tick"]))
		_rec_last_inter.append(int(rec["last_interaction_tick"]))
		_rec_fam.append(float(rec["familiarity"]))
	_rec_slot[key] = slot
	return slot


func setup(agents: Array, cfg: Dictionary, stats: Dictionary = {}) -> void:
	_agents = agents
	_cfg = cfg
	_stats = stats
	records.clear()
	_by_agent.clear()
	_clear_slots()


## 刷新接触/互动配置（切换演化模式时调用；不清空已有记录）。
func set_config(cfg: Dictionary) -> void:
	_cfg = cfg


func _q(value: float) -> float:
	return round(value * QUANT) / QUANT


func _bump(key: String, amount: float) -> void:
	if _stats.is_empty() and amount == 0.0:
		return
	_stats[key] = _q(float(_stats.get(key, 0.0)) + amount)


func _pair_key(a: int, b: int) -> int:
	var lo := mini(a, b)
	var hi := maxi(a, b)
	return lo * PAIR_KEY_FACTOR + hi


func contact_interval_ticks() -> int:
	return maxi(int(_cfg.get("contact_interval_ticks", 2)), 1)


func interaction_interval_ticks() -> int:
	return maxi(int(_cfg.get("interaction_interval_ticks", 2)), 1)


func _index_agent(agent_id: int, key: int) -> void:
	if not _by_agent.has(agent_id):
		_by_agent[agent_id] = []
	_by_agent[agent_id].append(key)


func _new_record(lo: int, hi: int, tick: int) -> Dictionary:
	return {
		"a": lo,
		"b": hi,
		"first_tick": tick,
		"last_tick": -1,
		"contacts": 0,
		"interactions": 0,
		"familiarity": 0.0,
		"last_interaction_tick": -1,
		"last_update_tick": tick,
	}


func _ensure_record(lo: int, hi: int, tick: int) -> Dictionary:
	var key := _pair_key(lo, hi)
	var rec: Dictionary = records.get(key, {})
	if rec.is_empty():
		rec = _new_record(lo, hi, tick)
		records[key] = rec
		_register_slot(key, rec)
		_index_agent(lo, key)
		_index_agent(hi, key)
	return rec


# ============ 第一层：空间接触（只记录机会，不增加熟悉度） ============

## 接触检测：仅在检测间隔 tick 执行；使用本 tick 实际移动完成后的位置。
## 复杂度：O(N × k)，k 为邻域格内居民数（格子分桶，避免全体两两计算）；每对居民每次扫描只计一次。
func update_contacts(tick: int) -> void:
	if tick % contact_interval_ticks() != 0:
		return
	var d := maxi(int(_cfg.get("contact_distance", 1)), 0)
	var grid: Dictionary = {}
	for agent_v in _agents:
		var a: Agent = agent_v
		if not a.alive:
			continue
		var cell := Vector2i(a.x, a.y)
		if not grid.has(cell):
			grid[cell] = []
		(grid[cell] as Array).append(a)
	# 按格子成对处理：同格 i<j 一次，邻格只取「正方向」偏移，避免同一对居民被扫描两次
	var added := 0
	for cell_v in grid.keys():
		var cell: Vector2i = cell_v
		var bucket: Array = grid[cell]
		var bn := bucket.size()
		for i in range(bn):
			var a1: Agent = bucket[i]
			for j in range(i + 1, bn):
				var b1: Agent = bucket[j]
				if _record_contact_pair(a1.id, b1.id, tick):
					added += 1
		for dy in range(0, d + 1):
			var dx_start := 1 if dy == 0 else -d
			for dx in range(dx_start, d + 1):
				var other: Variant = grid.get(Vector2i(cell.x + dx, cell.y + dy), null)
				if other == null:
					continue
				var ob: Array = other
				for a2_v in bucket:
					var a2: Agent = a2_v
					for b2_v in ob:
						var b2: Agent = b2_v
						if _record_contact_pair(a2.id, b2.id, tick):
							added += 1
	if added > 0:
		_bump("spatial_contacts", float(added))
	_decay_and_prune(tick)


## 记录一次空间接触；返回是否为本 tick 新增计数（同一对居民同 tick 只计一次）。
func _record_contact_pair(id_a: int, id_b: int, tick: int) -> bool:
	var lo := mini(id_a, id_b)
	var hi := maxi(id_a, id_b)
	var key := _pair_key(lo, hi)
	var rec: Dictionary = records.get(key, {})
	var slot := -1
	if rec.is_empty():
		rec = _new_record(lo, hi, tick)
		records[key] = rec
		_index_agent(lo, key)
		_index_agent(hi, key)
		slot = _register_slot(key, rec)
	else:
		slot = int(_rec_slot.get(key, -1))
	if int(rec["last_tick"]) == tick:
		return false
	rec["contacts"] = int(rec["contacts"]) + 1
	rec["last_tick"] = tick
	if slot >= 0:
		_rec_last_tick[slot] = tick
	return true


# ============ 第二层：有效互动（实际共同劳动才增加熟悉度） ============

func _is_labor_state(state: String) -> bool:
	return state == Agent.STATE_GATHERING or state == Agent.STATE_BUILDING or state == Agent.STATE_FARMING


## 共同劳动判定：双方都存活、在同一局部区域内、同时处于同一种劳动状态（采集/建造/耕作）；
## 建造与耕作要求在同一格（同一房屋/粮仓/农田）。仅同处一片区域或同家族/同住不构成互动。
func _shared_labor(a: Agent, b: Agent) -> bool:
	if not _is_labor_state(a.state) or a.state != b.state:
		return false
	if (a.state == Agent.STATE_BUILDING or a.state == Agent.STATE_FARMING) and a.cell() != b.cell():
		return false
	return true


## 有效互动检测：仅在互动检测间隔 tick 执行；需在采集/建造阶段之后、进食之前调用（此时劳动状态仍保留）。
## 每对居民每个检测 tick 最多计一次有效互动。
func update_interactions(tick: int) -> void:
	if tick % interaction_interval_ticks() != 0:
		return
	var d := maxi(int(_cfg.get("interaction_distance", 0)), 0)
	var grid: Dictionary = {}
	for agent_v in _agents:
		var a: Agent = agent_v
		if not a.alive or not _is_labor_state(a.state):
			continue
		var cell := Vector2i(a.x, a.y)
		if not grid.has(cell):
			grid[cell] = []
		grid[cell].append(a)
	for agent_v in _agents:
		var a: Agent = agent_v
		if not a.alive or not _is_labor_state(a.state):
			continue
		for dy in range(-d, d + 1):
			for dx in range(-d, d + 1):
				var bucket: Variant = grid.get(Vector2i(a.x + dx, a.y + dy), null)
				if bucket == null:
					continue
				for b_v in (bucket as Array):
					var b: Agent = b_v
					if b.id <= a.id:
						continue
					if not _shared_labor(a, b):
						continue
					_add_interaction(a, b, tick)


## 集体活动/仪式产生的社会互动：直接增加熟悉度（每对居民同一 tick 只计一次），供公共场所与祭祀场所使用。
func record_social_interaction(a_id: int, b_id: int, gain: float, tick: int) -> void:
	if a_id == b_id or gain <= 0.0:
		return
	var lo := mini(a_id, b_id)
	var hi := maxi(a_id, b_id)
	var rec := _ensure_record(lo, hi, tick)
	if int(rec["last_interaction_tick"]) == tick:
		return
	var max_f := float(_cfg.get("familiarity_max", 20.0))
	var old_f := float(rec["familiarity"])
	var new_f := _q(minf(max_f, old_f + gain))
	rec["interactions"] = int(rec["interactions"]) + 1
	rec["last_interaction_tick"] = tick
	rec["familiarity"] = new_f
	rec["last_update_tick"] = tick
	var slot := int(_rec_slot.get(_pair_key(lo, hi), -1))
	if slot >= 0:
		_rec_last_inter[slot] = tick
		_rec_fam[slot] = new_f
	_bump("effective_interactions", 1.0)
	_bump("familiarity_gained", new_f - old_f)


func _add_interaction(a: Agent, b: Agent, tick: int) -> void:
	var lo := mini(a.id, b.id)
	var hi := maxi(a.id, b.id)
	var rec := _ensure_record(lo, hi, tick)
	if int(rec["last_interaction_tick"]) == tick:
		return
	var gain := float(_cfg.get("familiarity_gain_per_interaction", 1.0))
	var max_f := float(_cfg.get("familiarity_max", 20.0))
	var old_f := float(rec["familiarity"])
	var new_f := _q(minf(max_f, old_f + gain))
	rec["interactions"] = int(rec["interactions"]) + 1
	rec["last_interaction_tick"] = tick
	rec["familiarity"] = new_f
	rec["last_update_tick"] = tick
	var slot := int(_rec_slot.get(_pair_key(lo, hi), -1))
	if slot >= 0:
		_rec_last_inter[slot] = tick
		_rec_fam[slot] = new_f
	_bump("effective_interactions", 1.0)
	_bump("familiarity_gained", new_f - old_f)


# ============ 熟悉度衰减与记录过期 ============

func _decay_and_prune(tick: int) -> void:
	var grace := int(_cfg.get("familiarity_decay_grace_ticks", 120))
	var decay := float(_cfg.get("familiarity_decay_per_scan", 0.05))
	var expire := int(_cfg.get("contact_record_expire_ticks", 800))
	# 使用紧凑槽位数组扫描：大多数记录 familiarity 为 0，只读数组即可跳过，无需访问嵌套字典
	var to_remove_slots: Array[int] = []
	var decayed_total := 0.0
	var keys_ref := _rec_keys
	var last_tick_ref := _rec_last_tick
	var last_inter_ref := _rec_last_inter
	var fam_ref := _rec_fam
	var slot_count := keys_ref.size()
	for slot in range(slot_count):
		var key := keys_ref[slot]
		if key < 0:
			continue
		var last_inter := last_inter_ref[slot]
		var last_activity := last_tick_ref[slot]
		if last_inter > last_activity:
			last_activity = last_inter
		if tick - last_activity > expire:
			to_remove_slots.append(slot)
			continue
		var old_f := fam_ref[slot]
		if old_f <= 0.0:
			continue
		if last_inter >= 0 and tick - last_inter > grace:
			var new_f: float = round(maxf(0.0, old_f - decay) * QUANT) / QUANT
			_rec_fam[slot] = new_f
			var rec: Dictionary = records[key]
			rec["familiarity"] = new_f
			rec["last_update_tick"] = tick
			decayed_total += old_f - new_f
	if decayed_total > 0.0:
		_bump("familiarity_decayed", decayed_total)
	for slot2 in to_remove_slots:
		var key2 := _rec_keys[slot2]
		if key2 >= 0:
			_remove_record(key2)


func _remove_record(key: int) -> void:
	var rec: Dictionary = records.get(key, {})
	if rec.is_empty():
		return
	for aid in [int(rec["a"]), int(rec["b"])]:
		if _by_agent.has(aid):
			(_by_agent[aid] as Array).erase(key)
			if (_by_agent[aid] as Array).is_empty():
				_by_agent.erase(aid)
	records.erase(key)
	var slot := int(_rec_slot.get(key, -1))
	if slot >= 0:
		_rec_slot.erase(key)
		_rec_keys[slot] = -1
		_rec_last_tick[slot] = -1
		_rec_last_inter[slot] = -1
		_rec_fam[slot] = 0.0
		_rec_free.append(slot)


# ============ 查询 ============

func familiarity(a: int, b: int) -> float:
	var rec: Dictionary = records.get(_pair_key(a, b), {})
	return float(rec.get("familiarity", 0.0))


func record(a: int, b: int) -> Dictionary:
	return records.get(_pair_key(a, b), {})


## 返回与某 Agent 相关的全部接触记录，按对方 id 升序（确定性）。
func records_of(agent_id: int) -> Array:
	var out: Array = []
	var keys: Variant = _by_agent.get(agent_id, [])
	for key_v in (keys as Array):
		var rec: Dictionary = records.get(int(key_v), {})
		if rec.is_empty():
			continue
		var other := int(rec["b"]) if int(rec["a"]) == agent_id else int(rec["a"])
		out.append({"other": other, "rec": rec})
	out.sort_custom(func(x: Dictionary, y: Dictionary) -> bool: return int(x["other"]) < int(y["other"]))
	var result: Array = []
	for item in out:
		result.append(item["rec"])
	return result


func record_count() -> int:
	return records.size()


func total_familiarity() -> float:
	var sum := 0.0
	for key in records.keys():
		sum += float((records[key] as Dictionary)["familiarity"])
	return _q(sum)


func max_familiarity() -> float:
	var best := 0.0
	for key in records.keys():
		best = maxf(best, float((records[key] as Dictionary)["familiarity"]))
	return best


# ============ 序列化 ============

func to_dict() -> Dictionary:
	var out: Dictionary = {}
	for key in records.keys():
		out[str(int(key))] = (records[key] as Dictionary).duplicate(true)
	return {"records": out}


func from_dict(data: Dictionary) -> void:
	records.clear()
	_by_agent.clear()
	_clear_slots()
	var raw: Variant = data.get("records", {})
	if not (raw is Dictionary):
		return
	var keys: Array = (raw as Dictionary).keys()
	keys.sort()
	for key_v in keys:
		var entry: Variant = (raw as Dictionary)[key_v]
		if not (entry is Dictionary):
			continue
		var r: Dictionary = entry
		var key := int(str(key_v))
		var rec := {
			"a": int(r.get("a", 0)),
			"b": int(r.get("b", 0)),
			"first_tick": int(r.get("first_tick", 0)),
			"last_tick": int(r.get("last_tick", 0)),
			"contacts": int(r.get("contacts", 0)),
			"interactions": int(r.get("interactions", 0)),
			"familiarity": _q(float(r.get("familiarity", 0.0))),
			"last_interaction_tick": int(r.get("last_interaction_tick", -1)),
			"last_update_tick": int(r.get("last_update_tick", 0)),
		}
		records[key] = rec
		_register_slot(key, rec)
		_index_agent(int(rec["a"]), key)
		_index_agent(int(rec["b"]), key)
