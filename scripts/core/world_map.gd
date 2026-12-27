class_name WorldMap
extends RefCounted
## 世界地图：网格地形、资源、肥沃度与占有状态（纯数据，不依赖场景树）。

const STRUCTURE_NONE := 0
const STRUCTURE_HOUSE := 1
const STRUCTURE_GRANARY := 2
const STRUCTURE_FARM := 3
const STRUCTURE_FACILITY := 4

var width: int = 0
var height: int = 0
var terrain: PackedByteArray = PackedByteArray()
var food: PackedFloat32Array = PackedFloat32Array()
var wood: PackedFloat32Array = PackedFloat32Array()
var fertility: PackedFloat32Array = PackedFloat32Array()
var structure: PackedByteArray = PackedByteArray()
var crop_progress: PackedFloat32Array = PackedFloat32Array()
var owner_house: PackedInt32Array = PackedInt32Array()
var owner_granary: PackedInt32Array = PackedInt32Array()
var owner_farm: PackedInt32Array = PackedInt32Array()
var owner_facility: PackedInt32Array = PackedInt32Array()
var owner_settlement: PackedInt32Array = PackedInt32Array()
## 按地形 id 索引的地形定义（来自 world_config.json）
var terrain_defs: Array = []


func setup(w: int, h: int, defs: Array) -> void:
	width = w
	height = h
	terrain_defs = defs
	var n := w * h
	terrain.resize(n)
	food.resize(n)
	wood.resize(n)
	fertility.resize(n)
	structure.resize(n)
	crop_progress.resize(n)
	owner_house.resize(n)
	owner_granary.resize(n)
	owner_farm.resize(n)
	owner_facility.resize(n)
	owner_settlement.resize(n)
	terrain.fill(0)
	food.fill(0.0)
	wood.fill(0.0)
	fertility.fill(0.0)
	structure.fill(0)
	crop_progress.fill(0.0)
	owner_house.fill(-1)
	owner_granary.fill(-1)
	owner_farm.fill(-1)
	owner_facility.fill(-1)
	owner_settlement.fill(-1)


func idx(x: int, y: int) -> int:
	return y * width + x


func in_bounds(x: int, y: int) -> bool:
	return x >= 0 and y >= 0 and x < width and y < height


func terrain_at(x: int, y: int) -> int:
	return int(terrain[idx(x, y)])


func terrain_def_at(x: int, y: int) -> Dictionary:
	var tid := terrain_at(x, y)
	if tid >= 0 and tid < terrain_defs.size():
		return terrain_defs[tid]
	return {}


func is_passable(x: int, y: int) -> bool:
	if not in_bounds(x, y):
		return false
	var def := terrain_def_at(x, y)
	return bool(def.get("passable", false))


func move_cost(x: int, y: int) -> float:
	var def := terrain_def_at(x, y)
	return float(def.get("move_cost", 0.0))


func has_structure(x: int, y: int) -> bool:
	if not in_bounds(x, y):
		return false
	return int(structure[idx(x, y)]) != STRUCTURE_NONE


## 该格上的房屋 id；没有房屋时返回 -1。
func house_id_at(x: int, y: int) -> int:
	if not in_bounds(x, y):
		return -1
	return int(owner_house[idx(x, y)])


## 该格上的粮仓 id；没有粮仓时返回 -1。
func granary_id_at(x: int, y: int) -> int:
	if not in_bounds(x, y):
		return -1
	return int(owner_granary[idx(x, y)])


## 该格上的农田 id；没有农田时返回 -1。
func farm_id_at(x: int, y: int) -> int:
	if not in_bounds(x, y):
		return -1
	return int(owner_farm[idx(x, y)])


## 该格上的公共设施 id；没有设施时返回 -1。
func facility_id_at(x: int, y: int) -> int:
	if not in_bounds(x, y):
		return -1
	return int(owner_facility[idx(x, y)])


func terrain_count(terrain_id: int) -> int:
	var count := 0
	for i in range(terrain.size()):
		if int(terrain[i]) == terrain_id:
			count += 1
	return count


func total_food() -> float:
	var sum := 0.0
	for i in range(food.size()):
		sum += food[i]
	return sum


func total_wood() -> float:
	var sum := 0.0
	for i in range(wood.size()):
		sum += wood[i]
	return sum


## 序列化：Packed 数组按原始字节 base64 保存，保证 JSON 往返不损失精度。
func to_dict() -> Dictionary:
	return {
		"width": width,
		"height": height,
		"terrain": Marshalls.raw_to_base64(terrain),
		"food": Marshalls.raw_to_base64(food.to_byte_array()),
		"wood": Marshalls.raw_to_base64(wood.to_byte_array()),
		"fertility": Marshalls.raw_to_base64(fertility.to_byte_array()),
		"structure": Marshalls.raw_to_base64(structure),
		"crop_progress": Marshalls.raw_to_base64(crop_progress.to_byte_array()),
		"owner_house": Marshalls.raw_to_base64(owner_house.to_byte_array()),
		"owner_granary": Marshalls.raw_to_base64(owner_granary.to_byte_array()),
		"owner_farm": Marshalls.raw_to_base64(owner_farm.to_byte_array()),
		"owner_facility": Marshalls.raw_to_base64(owner_facility.to_byte_array()),
		"owner_settlement": Marshalls.raw_to_base64(owner_settlement.to_byte_array()),
	}


static func from_dict(data: Dictionary, defs: Array) -> WorldMap:
	var w := int(data.get("width", 0))
	var h := int(data.get("height", 0))
	if w <= 0 or h <= 0:
		return null
	var map := WorldMap.new()
	map.setup(w, h, defs)
	map.terrain = Marshalls.base64_to_raw(str(data.get("terrain", "")))
	map.food = Marshalls.base64_to_raw(str(data.get("food", ""))).to_float32_array()
	map.wood = Marshalls.base64_to_raw(str(data.get("wood", ""))).to_float32_array()
	map.fertility = Marshalls.base64_to_raw(str(data.get("fertility", ""))).to_float32_array()
	map.structure = Marshalls.base64_to_raw(str(data.get("structure", "")))
	map.crop_progress = Marshalls.base64_to_raw(str(data.get("crop_progress", ""))).to_float32_array()
	map.owner_house = Marshalls.base64_to_raw(str(data.get("owner_house", ""))).to_int32_array()
	var granary_raw: Variant = data.get("owner_granary", null)
	if granary_raw is String and str(granary_raw) != "":
		map.owner_granary = Marshalls.base64_to_raw(str(granary_raw)).to_int32_array()
	if map.owner_granary.size() != w * h:
		map.owner_granary.resize(w * h)
		map.owner_granary.fill(-1)
	var farm_raw: Variant = data.get("owner_farm", null)
	if farm_raw is String and str(farm_raw) != "":
		map.owner_farm = Marshalls.base64_to_raw(str(farm_raw)).to_int32_array()
	if map.owner_farm.size() != w * h:
		map.owner_farm.resize(w * h)
		map.owner_farm.fill(-1)
	var facility_raw: Variant = data.get("owner_facility", null)
	if facility_raw is String and str(facility_raw) != "":
		map.owner_facility = Marshalls.base64_to_raw(str(facility_raw)).to_int32_array()
	if map.owner_facility.size() != w * h:
		map.owner_facility.resize(w * h)
		map.owner_facility.fill(-1)
	map.owner_settlement = Marshalls.base64_to_raw(str(data.get("owner_settlement", ""))).to_int32_array()
	var n := w * h
	if map.terrain.size() != n or map.food.size() != n or map.wood.size() != n:
		return null
	return map
