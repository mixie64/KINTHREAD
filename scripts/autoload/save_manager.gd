extends Node
## 本地存档系统：JSON 文件、版本号、数据升级迁移、原子写入。
## 存档位为 0 起始索引，展示给玩家时 +1。

const SAVE_FORMAT := "love_royale_save"
const CURRENT_SAVE_VERSION := 14
const DEFAULT_SAVE_ROOT := "user://saves"

var save_root: String = DEFAULT_SAVE_ROOT


func _ready() -> void:
	_ensure_root()


## 测试时可切换到独立目录，避免污染真实存档。
func set_save_root(path: String) -> void:
	save_root = path
	_ensure_root()


func reset_save_root() -> void:
	set_save_root(DEFAULT_SAVE_ROOT)


func get_slot_count() -> int:
	return int(DataManager.get_game_value("save_slot_count", 3))


func slot_path(slot: int) -> String:
	return "%s/slot_%d.json" % [save_root, slot]


func save_game(slot: int, state: GameState) -> Dictionary:
	if not _is_valid_slot(slot):
		return {"ok": false, "error": "无效的存档位：%d" % (slot + 1)}
	if state == null:
		return {"ok": false, "error": "没有可保存的游戏状态"}
	_ensure_root()

	var envelope := {
		"format": SAVE_FORMAT,
		"save_version": CURRENT_SAVE_VERSION,
		"saved_at": Time.get_datetime_string_from_system(),
		"state": state.to_dict(),
	}
	var text := JSON.stringify(envelope, "\t")
	var final_path := slot_path(slot)
	var tmp_path := final_path + ".tmp"

	var file := FileAccess.open(tmp_path, FileAccess.WRITE)
	if file == null:
		return {"ok": false, "error": "无法写入存档文件（错误码 %d）" % FileAccess.get_open_error()}
	file.store_string(text)
	file.close()

	# 先写临时文件再重命名，避免写入中途失败留下半个存档。
	var dir := DirAccess.open(save_root)
	if dir == null:
		return {"ok": false, "error": "无法打开存档目录：%s" % save_root}
	if dir.file_exists(final_path.get_file()):
		dir.remove(final_path.get_file())
	var rename_err := dir.rename(tmp_path.get_file(), final_path.get_file())
	if rename_err != OK:
		return {"ok": false, "error": "存档重命名失败（错误码 %d）" % rename_err}
	return {"ok": true, "path": final_path, "saved_at": envelope["saved_at"]}


func load_game(slot: int) -> Dictionary:
	if not _is_valid_slot(slot):
		return {"ok": false, "error": "无效的存档位：%d" % (slot + 1)}
	var path := slot_path(slot)
	if not FileAccess.file_exists(path):
		return {"ok": false, "error": "存档位 %d 没有存档" % (slot + 1)}
	var text := FileAccess.get_file_as_string(path)
	var json := JSON.new()
	if json.parse(text) != OK:
		return {"ok": false, "error": "存档文件损坏：%s" % json.get_error_message()}
	if not (json.data is Dictionary):
		return {"ok": false, "error": "存档文件格式无效"}

	var migrated: Dictionary = migrate_envelope(json.data)
	if not migrated.get("ok", false):
		return {"ok": false, "error": str(migrated.get("error", "存档升级失败"))}
	var envelope: Dictionary = migrated["data"]
	var state := GameState.from_dict(envelope["state"])
	if state == null:
		return {"ok": false, "error": "存档内容缺少必要字段"}
	return {
		"ok": true,
		"state": state,
		"saved_at": str(envelope.get("saved_at", "")),
		"migrated_from": int(migrated.get("from_version", CURRENT_SAVE_VERSION)),
	}


## 校验存档信封并按版本逐级升级；不修改传入的数据。
func migrate_envelope(data: Dictionary) -> Dictionary:
	if str(data.get("format", "")) != SAVE_FORMAT:
		return {"ok": false, "error": "不是 KINTHREAD 的存档文件"}
	if not data.has("save_version") or not (data.get("state", null) is Dictionary):
		return {"ok": false, "error": "存档缺少版本号或状态数据"}
	var version := int(data["save_version"])
	if version < 0:
		return {"ok": false, "error": "存档版本号无效：%d" % version}
	if version > CURRENT_SAVE_VERSION:
		return {
			"ok": false,
			"error": "存档版本（%d）高于当前游戏支持的版本（%d）" % [version, CURRENT_SAVE_VERSION],
		}
	var from_version := version
	var working: Dictionary = data.duplicate(true)
	while version < CURRENT_SAVE_VERSION:
		var method_name := "_migrate_%d_to_%d" % [version, version + 1]
		if not has_method(method_name):
			return {"ok": false, "error": "缺少存档升级路径：v%d → v%d" % [version, version + 1]}
		working = call(method_name, working)
		version += 1
		working["save_version"] = version
	return {"ok": true, "data": working, "from_version": from_version}


## v0 → v1：早期原型使用 seed 字段，且没有 status / rng_streams / log。
func _migrate_0_to_1(data: Dictionary) -> Dictionary:
	var state: Dictionary = data["state"]
	if state.has("seed") and not state.has("seed_value"):
		state["seed_value"] = int(state["seed"])
		state.erase("seed")
	if not state.has("status"):
		state["status"] = GameState.STATUS_ONGOING
	if not state.has("rng_streams"):
		state["rng_streams"] = {}
	if not state.has("log"):
		state["log"] = []
	if not state.has("created_at"):
		state["created_at"] = ""
	data["state"] = state
	return data


## v1 → v2：阶段 2 引入世界模拟。旧存档只有历法骨架，没有世界快照；
## 读档时由 GameManager 依据种子与环境重新生成世界，并把日历对齐到旧的 turn。
func _migrate_1_to_2(data: Dictionary) -> Dictionary:
	var state: Dictionary = data["state"]
	if not state.has("tick"):
		state["tick"] = 0
	if not state.has("world"):
		state["world"] = {}
	data["state"] = state
	return data


## v2 → v3：P1-1 引入房屋系统。旧存档的世界快照缺少 houses、家族 house_ids 与房屋账目字段，
## 统一补为空结构；旧 Agent.house_id 保持原值（P0 阶段均为 -1，表示尚无住所）。
func _migrate_2_to_3(data: Dictionary) -> Dictionary:
	var state: Dictionary = data["state"]
	var world: Variant = state.get("world", {})
	if world is Dictionary:
		var w: Dictionary = world
		# 只有包含真实世界快照（有 map）时才补房屋结构；空 world（来自 v1 旧档）保持为空，
		# 由 GameManager 按种子重新生成世界。
		if w.has("map"):
			if not w.has("houses"):
				w["houses"] = {"next_house_id": 1, "houses": {}}
			var fams: Variant = w.get("families", {})
			if fams is Dictionary:
				for key in (fams as Dictionary).keys():
					var fam: Variant = (fams as Dictionary)[key]
					if fam is Dictionary and not (fam as Dictionary).has("house_ids"):
						(fam as Dictionary)["house_ids"] = []
			var stats: Variant = w.get("stats", {})
			if stats is Dictionary:
				if not (stats as Dictionary).has("house_wood"):
					(stats as Dictionary)["house_wood"] = 0.0
				if not (stats as Dictionary).has("total_wood_built"):
					(stats as Dictionary)["total_wood_built"] = 0.0
		state["world"] = w
	data["state"] = state
	return data


## v3 → v4：P1-2A 引入谱系图、世界历史与 Agent 基础字段（性别/出生 tick/妊娠/生育冷却）。
## 旧存档没有谱系与历史时补为空结构；旧 Agent 的 birth_tick 由存档 tick 与 age 反推，
## sex 按 id 奇偶确定性补齐；空 world（来自 v1 旧档）保持为空，由 GameManager 重建世界。
func _migrate_3_to_4(data: Dictionary) -> Dictionary:
	var state: Dictionary = data["state"]
	var world: Variant = state.get("world", {})
	if world is Dictionary:
		var w: Dictionary = world
		if w.has("map"):
			if not w.has("genealogy"):
				w["genealogy"] = {"next_tie_id": 1, "edges": [], "nodes": {}}
			if not w.has("history"):
				w["history"] = {"next_event_id": 1, "events": []}
			var world_tick := int(w.get("tick", 0))
			var tps := maxi(int(DataManager.get_sim_section("simulation").get("ticks_per_year", 20)), 1)
			var agents_list: Variant = w.get("agents", [])
			if agents_list is Array:
				for entry in agents_list:
					if not (entry is Dictionary):
						continue
					var a: Dictionary = entry
					if not a.has("sex"):
						a["sex"] = "female" if int(a.get("id", 0)) % 2 == 0 else "male"
					if not a.has("birth_tick"):
						var age := float(a.get("age", 0.0))
						a["birth_tick"] = world_tick - int(round(age * float(tps)))
					if not a.has("pregnancy_due_tick"):
						a["pregnancy_due_tick"] = -1
					if not a.has("last_birth_tick"):
						a["last_birth_tick"] = -100000
			var gen: Variant = w.get("genealogy", {})
			if gen is Dictionary:
				var nodes: Variant = (gen as Dictionary).get("nodes", null)
				if not (nodes is Dictionary) or (nodes as Dictionary).is_empty():
					var node_map: Dictionary = {}
					if agents_list is Array:
						for entry in agents_list:
							if entry is Dictionary:
								node_map[str(int(entry.get("id", 0)))] = bool(entry.get("alive", true))
					(gen as Dictionary)["nodes"] = node_map
		state["world"] = w
	data["state"] = state
	return data


## v4 → v5：P1-2B1 引入接触/熟悉度记录（relationships）与伴侣统计字段。
## 旧存档没有 relationships 时补为空记录表；空 world（来自 v1 旧档）保持为空。
func _migrate_4_to_5(data: Dictionary) -> Dictionary:
	var state: Dictionary = data["state"]
	var world: Variant = state.get("world", {})
	if world is Dictionary:
		var w: Dictionary = world
		if w.has("map"):
			if not w.has("relationships"):
				w["relationships"] = {"records": {}}
			var stats: Variant = w.get("stats", {})
			if stats is Dictionary:
				if not (stats as Dictionary).has("partnerships_formed"):
					(stats as Dictionary)["partnerships_formed"] = 0.0
				if not (stats as Dictionary).has("partnerships_ended"):
					(stats as Dictionary)["partnerships_ended"] = 0.0
		state["world"] = w
	data["state"] = state
	return data


## v5 → v6：引入社会组织与亲属制度（society：氏族/部落/图腾/聚落/制度/群体关系）与 Agent.clan_id。
## 旧存档缺失 society 时补为空对象，由 WorldSimulator 按当前配置初始化默认氏族结构；
## 旧 Agent 的 clan_id 补为 -1 后再由初始化流程归入对应氏族；空 world（v1 旧档）保持为空。
func _migrate_5_to_6(data: Dictionary) -> Dictionary:
	var state: Dictionary = data["state"]
	var world: Variant = state.get("world", {})
	if world is Dictionary:
		var w: Dictionary = world
		if w.has("map"):
			if not w.has("society"):
				w["society"] = {}
			var agents_list: Variant = w.get("agents", [])
			if agents_list is Array:
				for entry in agents_list:
					if entry is Dictionary and not (entry as Dictionary).has("clan_id"):
						(entry as Dictionary)["clan_id"] = -1
		state["world"] = w
	data["state"] = state
	return data


## v6 → v7：B2-1 引入生育生命周期（妊娠记录、生育能力字段、出生/妊娠/死亡统计）。
## 旧存档没有 reproduction 时补为空妊娠表（不会重复创建妊娠或出生事件）；
## 旧 Agent 的生育能力按配置中的性别能力表确定性补齐；空 world（v1 旧档）保持为空。
func _migrate_6_to_7(data: Dictionary) -> Dictionary:
	var state: Dictionary = data["state"]
	var world: Variant = state.get("world", {})
	if world is Dictionary:
		var w: Dictionary = world
		if w.has("map"):
			if not w.has("reproduction"):
				w["reproduction"] = {
					"next_pregnancy_id": 1,
					"next_agent_id": int(w.get("next_agent_id", 1)),
					"pregnancies": {},
				}
			var rep_cfg: Dictionary = DataManager.get_sim_section("reproduction")
			var gamete_sexes: Variant = rep_cfg.get("gamete_capable_sexes", ["female", "male"])
			var gestation_sexes: Variant = rep_cfg.get("gestation_capable_sexes", ["female"])
			var agents_list: Variant = w.get("agents", [])
			if agents_list is Array:
				for entry in agents_list:
					if not (entry is Dictionary):
						continue
					var a: Dictionary = entry
					var sex := str(a.get("sex", "female"))
					if not a.has("gamete_capable"):
						a["gamete_capable"] = gamete_sexes is Array and (gamete_sexes as Array).has(sex)
					if not a.has("gestation_capable"):
						a["gestation_capable"] = gestation_sexes is Array and (gestation_sexes as Array).has(sex)
					if not a.has("pregnancy_due_tick"):
						a["pregnancy_due_tick"] = -1
					if not a.has("last_birth_tick"):
						a["last_birth_tick"] = -100000
			var stats: Variant = w.get("stats", {})
			if stats is Dictionary:
				for key in ["conceptions", "births", "pregnancy_losses", "deaths", "newborn_food_consumed"]:
					if not (stats as Dictionary).has(key):
						(stats as Dictionary)[key] = 0.0
		state["world"] = w
	data["state"] = state
	return data


## v7 → v8：B2-1.1 引入演化模式（正常/快速）。旧存档默认按正常演化读取；空 world 保持为空。
func _migrate_7_to_8(data: Dictionary) -> Dictionary:
	var state: Dictionary = data["state"]
	var world: Variant = state.get("world", {})
	if world is Dictionary:
		var w: Dictionary = world
		if w.has("map"):
			if not w.has("evolution_mode"):
				w["evolution_mode"] = "normal"
		state["world"] = w
	data["state"] = state
	return data


## v8 → v9：B2-2 引入照料与社会亲子（照料边存于 genealogy，旧档自然没有）与双系继嗣（Agent.clan_ids）。
## 旧档为 Agent 补齐 clan_ids（由 clan_id 推导），统计键由 WorldSimulator 规范化补齐；空 world 保持为空。
func _migrate_8_to_9(data: Dictionary) -> Dictionary:
	var state: Dictionary = data["state"]
	var world: Variant = state.get("world", {})
	if world is Dictionary:
		var w: Dictionary = world
		if w.has("map"):
			var agents_list: Variant = w.get("agents", [])
			if agents_list is Array:
				for entry in agents_list:
					if not (entry is Dictionary):
						continue
					var a: Dictionary = entry
					if not a.has("clan_ids"):
						var cid := int(a.get("clan_id", -1))
						a["clan_ids"] = [cid] if cid >= 0 else []
			var stats: Variant = w.get("stats", {})
			if stats is Dictionary:
				for key in ["care_food_consumed", "care_relationships_formed", "care_reassignments", "social_parent_edges_formed"]:
					if not (stats as Dictionary).has(key):
						(stats as Dictionary)[key] = 0.0
		state["world"] = w
	data["state"] = state
	return data


## v9 → v10：C 阶段引入粮仓。旧存档补空粮仓表；地图 owner_granary 由 WorldMap.from_dict 自动补齐；空 world 保持为空。
func _migrate_9_to_10(data: Dictionary) -> Dictionary:
	var state: Dictionary = data["state"]
	var world: Variant = state.get("world", {})
	if world is Dictionary:
		var w: Dictionary = world
		if w.has("map"):
			if not w.has("granaries"):
				w["granaries"] = {"next_granary_id": 1, "granaries": {}}
		state["world"] = w
	data["state"] = state
	return data


## v10 → v11：D 阶段引入农田。旧存档补空农田表；地图 owner_farm 由 WorldMap.from_dict 自动补齐；空 world 保持为空。
func _migrate_10_to_11(data: Dictionary) -> Dictionary:
	var state: Dictionary = data["state"]
	var world: Variant = state.get("world", {})
	if world is Dictionary:
		var w: Dictionary = world
		if w.has("map"):
			if not w.has("farms"):
				w["farms"] = {"next_farm_id": 1, "farms": {}}
			var stats: Variant = w.get("stats", {})
			if stats is Dictionary:
				for key in ["farm_food_harvested", "farm_seed_used", "farm_labor_ticks", "farms_created", "farms_harvested"]:
					if not (stats as Dictionary).has(key):
						(stats as Dictionary)[key] = 0.0
		state["world"] = w
	data["state"] = state
	return data


## v11 → v12：E 阶段引入社会基础设施（公共场所/工坊/祭祀场所）。旧存档补空设施表；空 world 保持为空。
func _migrate_11_to_12(data: Dictionary) -> Dictionary:
	var state: Dictionary = data["state"]
	var world: Variant = state.get("world", {})
	if world is Dictionary:
		var w: Dictionary = world
		if w.has("map"):
			if not w.has("facilities"):
				w["facilities"] = {"next_facility_id": 1, "facilities": {}}
			var stats: Variant = w.get("stats", {})
			if stats is Dictionary:
				for key in ["facilities_built", "gatherings_held", "rituals_held", "facility_wood"]:
					if not (stats as Dictionary).has(key):
						(stats as Dictionary)[key] = 0.0
		state["world"] = w
	data["state"] = state
	return data


## v12 → v13：B3 引入社会组织演化（世系群、组织关系、共同祖先叙事、氏族/部落扩展字段）。
## 旧存档补空 organizations（读档时由现有氏族与成员初始化世系群）；空 world 保持为空。
func _migrate_12_to_13(data: Dictionary) -> Dictionary:
	var state: Dictionary = data["state"]
	var world: Variant = state.get("world", {})
	if world is Dictionary:
		var w: Dictionary = world
		if w.has("map"):
			if not w.has("organizations"):
				w["organizations"] = {}
			var stats: Variant = w.get("stats", {})
			if stats is Dictionary:
				for key in ["clans_formed", "clans_split", "tribes_formed", "org_merges", "orgs_split", "orgs_dissolved", "orgs_absorbed"]:
					if not (stats as Dictionary).has(key):
						(stats as Dictionary)[key] = 0.0
		state["world"] = w
	data["state"] = state
	return data


## v13 → v14：B8 新增亲属制度发现成就；旧存档初始化为空，不根据当前制度反推历史解锁。
func _migrate_13_to_14(data: Dictionary) -> Dictionary:
	var state: Dictionary = data["state"]
	var world: Variant = state.get("world", {})
	if world is Dictionary:
		var w: Dictionary = world
		if w.has("map") and not w.has("achievements"):
			w["achievements"] = {}
		state["world"] = w
	data["state"] = state
	return data


func get_slot_info(slot: int) -> Dictionary:
	if not _is_valid_slot(slot):
		return {"slot": slot, "exists": false, "valid": false, "error": "无效的存档位"}
	var path := slot_path(slot)
	if not FileAccess.file_exists(path):
		return {"slot": slot, "exists": false, "valid": false}
	var text := FileAccess.get_file_as_string(path)
	var json := JSON.new()
	if json.parse(text) != OK or not (json.data is Dictionary):
		return {"slot": slot, "exists": true, "valid": false, "error": "存档文件损坏"}
	var data: Dictionary = json.data
	var state: Dictionary = {}
	if data.get("state", null) is Dictionary:
		state = data["state"]
	var seed_value := 0
	if state.has("seed_value"):
		seed_value = int(state["seed_value"])
	elif state.has("seed"):
		seed_value = int(state["seed"])
	return {
		"slot": slot,
		"exists": true,
		"valid": str(data.get("format", "")) == SAVE_FORMAT and state.has("year") and state.has("environment_id"),
		"save_version": int(data.get("save_version", 0)),
		"saved_at": str(data.get("saved_at", "")),
		"year": int(state.get("year", 0)),
		"tick": int(state.get("tick", 0)),
		"turn": int(state.get("turn", 0)),
		"environment_id": str(state.get("environment_id", "")),
		"seed_value": seed_value,
		"game_id": str(state.get("game_id", "")),
	}


func list_slots() -> Array:
	var result: Array = []
	for slot in range(get_slot_count()):
		result.append(get_slot_info(slot))
	return result


func delete_slot(slot: int) -> Dictionary:
	if not _is_valid_slot(slot):
		return {"ok": false, "error": "无效的存档位：%d" % (slot + 1)}
	var path := slot_path(slot)
	if not FileAccess.file_exists(path):
		return {"ok": true}
	var err := DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	if err != OK:
		return {"ok": false, "error": "删除存档失败（错误码 %d）" % err}
	return {"ok": true}


func _is_valid_slot(slot: int) -> bool:
	return slot >= 0 and slot < get_slot_count()


func _ensure_root() -> void:
	if not DirAccess.dir_exists_absolute(save_root):
		DirAccess.make_dir_recursive_absolute(save_root)
