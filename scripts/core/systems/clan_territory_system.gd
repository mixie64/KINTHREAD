class_name ClanTerritorySystem
extends RefCounted
## 氏族活动区域（Clan Territory）：基于存活氏族成员所在网格的空间密度统计。
## 只读 Clan / Agent / 地图坐标数据，不新增土地所有权或领土主权，也不修改任何模拟规则。
## 算法：成员网格计数 → 3×3 核平滑 → 密度阈值 → 4 邻域连通区域（可多个分离区域）；
## 成员过少时只生成小型标记；同一氏族远离主体区域的孤立成员也以标记补充。

## 存活成员少于该数量时不生成色块区域，只显示小型标记
const SMALL_CLAN_MEMBERS := 3
## 平滑后的密度阈值：单个孤立成员中心为 0.25，达不到阈值；相邻成员聚落可达到
const MIN_DENSITY := 0.32

const _DIRS := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]


## 计算所有活跃氏族的活动区域，返回可直接交给渲染层与交互层使用的数据。
func compute(sim: WorldSimulator) -> Dictionary:
	var out := {"tick": 0, "clans": {}, "cell_owners": {}}
	if sim == null or sim.map == null or sim.society_system() == null:
		return out
	out["tick"] = sim.tick
	var society := sim.society_system()
	var org := sim.organization_system()
	var map := sim.map
	var w := map.width
	var h := map.height
	var clans_out: Dictionary = {}
	var cell_owners: Dictionary = {}
	var clan_ids: Array = society.clans.keys()
	clan_ids.sort()
	for cid_v in clan_ids:
		var cid := int(cid_v)
		var clan: Clan = society.clans.get(cid, null)
		if clan == null or not clan.is_active():
			continue
		var members: Array = []
		for mid_v in clan.member_ids:
			var a: Agent = sim.find_agent(int(mid_v))
			if a != null and a.alive:
				members.append(a)
		if members.is_empty():
			continue
		var entry := {
			"clan_id": cid,
			"clan_name": clan.name,
			"color": _clan_color(clan, org),
			"member_count": members.size(),
			"regions": [],
			"markers": [],
			"cell_weights": {},
		}
		# 成员过少：不生成大面积色块，只记录小型标记
		if members.size() < SMALL_CLAN_MEMBERS:
			var seen_small: Dictionary = {}
			for a_v in members:
				var a_small: Agent = a_v
				var cell_small := Vector2i(clampi(a_small.x, 0, w - 1), clampi(a_small.y, 0, h - 1))
				if seen_small.has(cell_small):
					continue
				seen_small[cell_small] = true
				(entry["markers"] as Array).append(cell_small)
				_add_owner(cell_owners, map.idx(cell_small.x, cell_small.y), cid)
			clans_out[cid] = entry
			continue

		# 1. 成员所在网格计数
		var raw := PackedFloat32Array()
		raw.resize(w * h)
		raw.fill(0.0)
		var member_cells: Dictionary = {}
		for a_v2 in members:
			var a: Agent = a_v2
			var cx := clampi(a.x, 0, w - 1)
			var cy := clampi(a.y, 0, h - 1)
			raw[map.idx(cx, cy)] += 1.0
			member_cells[Vector2i(cx, cy)] = true
		# 2. 3×3 核平滑，使区域边缘自然过渡
		var density := _smooth(raw, w, h)
		# 3. 阈值识别高密度网格（仅可通行地形）
		var active: Dictionary = {}
		var peak := MIN_DENSITY
		for y in range(h):
			for x in range(w):
				if not map.is_passable(x, y):
					continue
				var d := density[map.idx(x, y)]
				if d >= MIN_DENSITY:
					active[Vector2i(x, y)] = true
					if d > peak:
						peak = d
		# 4. 4 邻域连通分量：支持同一氏族存在多个彼此分离的活动区域
		var visited: Dictionary = {}
		var region_cells_all: Dictionary = {}
		var regions: Array = []
		var active_keys: Array = active.keys()
		active_keys.sort()
		for start_v in active_keys:
			var start: Vector2i = start_v
			if visited.has(start):
				continue
			var queue: Array = [start]
			visited[start] = true
			var cells: Array = []
			var sum_x := 0.0
			var sum_y := 0.0
			var member_hits := 0
			var min_x := start.x
			var min_y := start.y
			var max_x := start.x
			var max_y := start.y
			var qi := 0
			while qi < queue.size():
				var cur: Vector2i = queue[qi]
				qi += 1
				cells.append(cur)
				sum_x += float(cur.x) + 0.5
				sum_y += float(cur.y) + 0.5
				if member_cells.has(cur):
					member_hits += 1
				if cur.x < min_x:
					min_x = cur.x
				if cur.y < min_y:
					min_y = cur.y
				if cur.x > max_x:
					max_x = cur.x
				if cur.y > max_y:
					max_y = cur.y
				for dir in _DIRS:
					var nb: Vector2i = cur + dir
					if active.has(nb) and not visited.has(nb):
						visited[nb] = true
						queue.append(nb)
			# 纯平滑扩散、没有成员支撑的碎片丢弃
			if cells.is_empty() or member_hits <= 0:
				continue
			cells.sort()
			for c_v in cells:
				region_cells_all[c_v] = true
			regions.append({
				"cells": cells,
				"centroid": Vector2(sum_x / float(cells.size()), sum_y / float(cells.size())),
				"bounds": Rect2i(min_x, min_y, max_x - min_x + 1, max_y - min_y + 1),
				"cell_count": cells.size(),
				"member_cells": member_hits,
			})
		# 5. 归一化密度权重，供渲染层做柔和边缘（核心更深、边缘更浅）
		var weights: Dictionary = {}
		var denom := maxf(peak - MIN_DENSITY, 0.0001)
		for cell_v in region_cells_all.keys():
			var cell: Vector2i = cell_v
			var d2 := density[map.idx(cell.x, cell.y)]
			weights[cell] = clampf((d2 - MIN_DENSITY) / denom, 0.0, 1.0)
			_add_owner(cell_owners, map.idx(cell.x, cell.y), cid)
		entry["regions"] = regions
		entry["cell_weights"] = weights
		# 6. 远离主体、未被区域覆盖的孤立成员以小型标记补充
		var seen_markers: Dictionary = {}
		for a_v3 in members:
			var a3: Agent = a_v3
			var mc := Vector2i(clampi(a3.x, 0, w - 1), clampi(a3.y, 0, h - 1))
			if region_cells_all.has(mc) or seen_markers.has(mc):
				continue
			seen_markers[mc] = true
			(entry["markers"] as Array).append(mc)
			_add_owner(cell_owners, map.idx(mc.x, mc.y), cid)
		clans_out[cid] = entry
	out["clans"] = clans_out
	out["cell_owners"] = cell_owners
	return out


func _add_owner(cell_owners: Dictionary, idx: int, clan_id: int) -> void:
	if not cell_owners.has(idx):
		cell_owners[idx] = []
	var owners: Array = cell_owners[idx]
	if not owners.has(clan_id):
		owners.append(clan_id)


## 3×3 高斯式权重核（中心 4、正交 2、对角 1，总和 16），适度平滑区域边缘。
func _smooth(raw: PackedFloat32Array, w: int, h: int) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(w * h)
	for y in range(h):
		for x in range(w):
			var total := 0.0
			for dy in range(-1, 2):
				var ny := y + dy
				if ny < 0 or ny >= h:
					continue
				for dx in range(-1, 2):
					var nx := x + dx
					if nx < 0 or nx >= w:
						continue
					var weight := 4.0 if (dx == 0 and dy == 0) else (2.0 if (dx == 0 or dy == 0) else 1.0)
					total += raw[ny * w + nx] * weight
			out[y * w + x] = total / 16.0
	return out


## 氏族颜色：优先沿用系谱图中该氏族世系的颜色，没有时按 Lineage.color_for_id 稳定分配。
func _clan_color(clan: Clan, org: OrganizationSystem) -> Color:
	if org != null:
		for lid_v in clan.constituent_lineages:
			var l: Lineage = org.lineages.get(int(lid_v), null)
			if l != null and l.color != "":
				return Color.from_string(l.color, "#d0a060")
	return Color.from_string(Lineage.color_for_id(clan.id), "#d0a060")
