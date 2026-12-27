class_name WorldGenerator
extends RefCounted
## 地图生成器：由种子与环境参数确定性地生成地形、资源与肥沃度。
## 地形占比使用排序分位数而不是绝对阈值，保证不同噪声分布下三种环境都有真实的结构差异。

const TERRAIN_PLAIN := 0
const TERRAIN_FOREST := 1
const TERRAIN_RIVER := 2
const TERRAIN_MOUNTAIN := 3
const TERRAIN_OCEAN := 4


static func generate(seed_value: int, env_id: String, map_defs: Dictionary, env_cfg: Dictionary, terrain_defs: Array) -> WorldMap:
	var w := int(map_defs.get("width", 96))
	var h := int(map_defs.get("height", 96))
	var map := WorldMap.new()
	map.setup(w, h, terrain_defs)
	var n := w * h

	var env_salt := env_id.hash() & 0x7FFFFFFF
	var base_seed := (seed_value + env_salt) & 0x7FFFFFFF

	var elev_noise := _make_noise(base_seed, float(env_cfg.get("elevation_freq", 0.035)))
	var moist_noise := _make_noise((base_seed * 31 + 17) & 0x7FFFFFFF, float(env_cfg.get("moisture_freq", 0.05)))
	var ridge_noise := _make_noise((base_seed * 131 + 7) & 0x7FFFFFFF, float(env_cfg.get("ridge_freq", 0.02)))

	var elev := PackedFloat32Array()
	elev.resize(n)
	var moist := PackedFloat32Array()
	moist.resize(n)
	var ridge := PackedFloat32Array()
	ridge.resize(n)

	var island_falloff := bool(env_cfg.get("island_falloff", false))
	var cx := (w - 1) * 0.5
	var cy := (h - 1) * 0.5
	var half_min := minf(w, h) * 0.5

	for y in range(h):
		for x in range(w):
			var i := y * w + x
			var e := elev_noise.get_noise_2d(float(x), float(y))
			if island_falloff:
				var dist := Vector2(float(x) - cx, float(y) - cy).length() / half_min
				e = (e * 0.5 + 0.5) - dist * 1.05
			elev[i] = e
			moist[i] = moist_noise.get_noise_2d(float(x), float(y))
			ridge[i] = absf(ridge_noise.get_noise_2d(float(x), float(y)))

	# 1. 海洋：最低的 ocean_fraction 格
	var order: Array = []
	order.resize(n)
	for i in range(n):
		order[i] = i
	order.sort_custom(func(a: int, b: int) -> bool: return elev[a] < elev[b])

	var ocean_count := int(round(float(env_cfg.get("ocean_fraction", 0.0)) * float(n)))
	var mountain_count := int(round(float(env_cfg.get("mountain_fraction", 0.05)) * float(n)))
	var land_end := n - mountain_count
	for pos in range(n):
		var cell: int = order[pos]
		if pos < ocean_count:
			map.terrain[cell] = TERRAIN_OCEAN
		elif pos >= land_end:
			map.terrain[cell] = TERRAIN_MOUNTAIN
		else:
			map.terrain[cell] = TERRAIN_PLAIN

	# 2. 河流：剩余陆地上山脊噪声（绝对值最小）的前 river_fraction 格
	var land_cells: Array = []
	for pos in range(ocean_count, land_end):
		land_cells.append(order[pos])
	land_cells.sort_custom(func(a: int, b: int) -> bool: return ridge[a] < ridge[b])
	var river_count := int(round(float(env_cfg.get("river_fraction", 0.03)) * float(land_cells.size())))
	for k in range(river_count):
		map.terrain[land_cells[k]] = TERRAIN_RIVER

	# 3. 森林：剩余可通行陆地上湿度最高的 forest_fraction 格
	var plain_cells: Array = []
	for k in range(river_count, land_cells.size()):
		plain_cells.append(land_cells[k])
	plain_cells.sort_custom(func(a: int, b: int) -> bool: return moist[a] < moist[b])
	var forest_count := int(round(float(env_cfg.get("forest_fraction", 0.3)) * float(plain_cells.size())))
	for k in range(plain_cells.size()):
		if k >= plain_cells.size() - forest_count:
			map.terrain[plain_cells[k]] = TERRAIN_FOREST

	# 4. 资源与肥沃度
	var food_mult := float(env_cfg.get("food_multiplier", 1.0))
	var wood_mult := float(env_cfg.get("wood_multiplier", 1.0))
	var fert_mult := float(env_cfg.get("fertility_multiplier", 1.0))
	for i in range(n):
		var tid := int(map.terrain[i])
		var def: Dictionary = terrain_defs[tid] if tid < terrain_defs.size() else {}
		var m01 := clampf((moist[i] + 1.0) * 0.5, 0.0, 1.0)
		map.food[i] = float(def.get("food_max", 0.0)) * food_mult * (0.6 + 0.4 * m01)
		map.wood[i] = float(def.get("wood_max", 0.0)) * wood_mult * (0.5 + 0.5 * m01)
		map.fertility[i] = clampf(0.25 + float(def.get("fertility_bonus", 0.0)) + 0.35 * m01, 0.0, 1.0) * fert_mult

	# 河岸土地更肥沃，为之后的定居倾向提供自然依据
	for y in range(h):
		for x in range(w):
			var i := y * w + x
			if int(map.terrain[i]) != TERRAIN_PLAIN and int(map.terrain[i]) != TERRAIN_FOREST:
				continue
			if _adjacent_to(map, x, y, TERRAIN_RIVER):
				map.fertility[i] = clampf(map.fertility[i] + 0.15, 0.0, 1.0)
				map.food[i] = map.food[i] * 1.15

	return map


static func _make_noise(noise_seed: int, frequency: float) -> FastNoiseLite:
	var noise := FastNoiseLite.new()
	noise.seed = noise_seed
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.frequency = frequency
	noise.fractal_type = FastNoiseLite.FRACTAL_FBM
	noise.fractal_octaves = 4
	noise.fractal_gain = 0.5
	return noise


static func _adjacent_to(map: WorldMap, x: int, y: int, terrain_id: int) -> bool:
	for dir in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
		var nx: int = x + dir.x
		var ny: int = y + dir.y
		if map.in_bounds(nx, ny) and map.terrain_at(nx, ny) == terrain_id:
			return true
	return false
