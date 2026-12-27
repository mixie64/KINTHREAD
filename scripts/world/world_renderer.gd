class_name WorldRenderer
extends Node2D
## 世界渲染层：程序化像素图块（TileMapLayer）+ 居民自绘层（家族色标识）。
## 只读取 WorldSimulator 状态，不修改任何模拟数据。

const TILE_SIZE := 16
const VARIANTS := 4

var _sim: WorldSimulator = null
var _terrain_layer: TileMapLayer = null
## 氏族活动区域层：位于地形之上、房屋与人物之下，半透明填充不遮挡地形/建筑/人物
var _territory_layer: Node2D = null
var _territory_data: Dictionary = {}
var _territory_visible: bool = false
var _territory_focus_clan_id: int = -1
var _house_layer: Node2D = null
var _agent_layer: Node2D = null
var _selected_agent_id: int = -1
## 上帝之手连线的第一位对象（右键选中，等待左键点击另一位）
var _link_source_id: int = -1
var _highlight_cell: Vector2i = Vector2i(-1, -1)
var _child_age: float = 14.0
## 建筑/农田/设施层只在结构状态变化时重绘，避免每 tick 重复绘制大量静态图元
var _last_structure_sig: int = -1


func setup(sim: WorldSimulator) -> void:
	_sim = sim
	_child_age = float(sim.effective_sim_section("agent").get("child_age", 14))
	_sprite_cache.clear()
	_last_structure_sig = -1
	_territory_data = {}
	_territory_visible = false
	_territory_focus_clan_id = -1
	for child in get_children():
		remove_child(child)
		child.queue_free()
	_terrain_layer = TileMapLayer.new()
	_terrain_layer.tile_set = _build_tileset()
	add_child(_terrain_layer)
	_territory_layer = Node2D.new()
	add_child(_territory_layer)
	_territory_layer.draw.connect(_draw_territory)
	_house_layer = Node2D.new()
	add_child(_house_layer)
	_house_layer.draw.connect(_draw_houses)
	_agent_layer = Node2D.new()
	add_child(_agent_layer)
	_agent_layer.draw.connect(_draw_agents)
	_paint_terrain()
	refresh_agents()


## 更新氏族活动区域数据（由世界场景低频/事件触发计算后传入）。
func set_territory(data: Dictionary, focus_clan_id: int = -1) -> void:
	_territory_data = data
	_territory_focus_clan_id = focus_clan_id
	if _territory_layer != null:
		_territory_layer.queue_redraw()


func set_territory_visible(enabled: bool) -> void:
	_territory_visible = enabled
	if _territory_layer != null:
		_territory_layer.queue_redraw()


func set_territory_focus(clan_id: int) -> void:
	_territory_focus_clan_id = clan_id
	if _territory_layer != null:
		_territory_layer.queue_redraw()


## 绘制氏族活动区域：半透明填充（核心略深、边缘略浅）+ 柔和边界线 + 小氏族标记。
func _draw_territory() -> void:
	if not _territory_visible or _territory_layer == null or _territory_data.is_empty():
		return
	var clans: Dictionary = _territory_data.get("clans", {})
	var ids: Array = clans.keys()
	ids.sort()
	for cid_v in ids:
		var cid := int(cid_v)
		var cdata: Dictionary = clans[cid_v]
		var color: Color = cdata.get("color", Color(0.72, 0.72, 0.72))
		var dim := 1.0
		if _territory_focus_clan_id >= 0:
			dim = 1.15 if cid == _territory_focus_clan_id else 0.26
		var weights: Dictionary = cdata.get("cell_weights", {})
		for cell_v in weights.keys():
			var cell: Vector2i = cell_v
			var w := float(weights[cell_v])
			var alpha := clampf((0.15 + 0.22 * w) * dim, 0.0, 0.72)
			_territory_layer.draw_rect(
				Rect2(cell.x * TILE_SIZE, cell.y * TILE_SIZE, TILE_SIZE, TILE_SIZE),
				Color(color.r, color.g, color.b, alpha), true
			)
		# 区域外边界：只画与非本区域相邻的边，形成柔和但清晰的轮廓
		var edge_col := Color(color.r, color.g, color.b, clampf(0.68 * dim, 0.0, 0.92))
		for cell_v2 in weights.keys():
			var c2: Vector2i = cell_v2
			var x0 := float(c2.x * TILE_SIZE)
			var y0 := float(c2.y * TILE_SIZE)
			if not weights.has(Vector2i(c2.x, c2.y - 1)):
				_territory_layer.draw_line(Vector2(x0, y0), Vector2(x0 + TILE_SIZE, y0), edge_col, 1.5)
			if not weights.has(Vector2i(c2.x, c2.y + 1)):
				_territory_layer.draw_line(Vector2(x0, y0 + TILE_SIZE), Vector2(x0 + TILE_SIZE, y0 + TILE_SIZE), edge_col, 1.5)
			if not weights.has(Vector2i(c2.x - 1, c2.y)):
				_territory_layer.draw_line(Vector2(x0, y0), Vector2(x0, y0 + TILE_SIZE), edge_col, 1.5)
			if not weights.has(Vector2i(c2.x + 1, c2.y)):
				_territory_layer.draw_line(Vector2(x0 + TILE_SIZE, y0), Vector2(x0 + TILE_SIZE, y0 + TILE_SIZE), edge_col, 1.5)
		# 小氏族 / 孤立成员：小型圆形标记
		var markers: Array = cdata.get("markers", [])
		for m_v in markers:
			var m: Vector2i = m_v
			var center := Vector2(m.x * TILE_SIZE + TILE_SIZE * 0.5, m.y * TILE_SIZE + TILE_SIZE * 0.5)
			_territory_layer.draw_circle(center, 4.2, Color(color.r, color.g, color.b, clampf(0.82 * dim, 0.0, 1.0)))
			_territory_layer.draw_arc(center, 5.4, 0.0, TAU, 16, Color(0.08, 0.07, 0.06, clampf(0.72 * dim, 0.0, 1.0)), 1.5)


func set_selected(agent_id: int) -> void:
	_selected_agent_id = agent_id
	refresh_agents()


func set_link_source(agent_id: int) -> void:
	_link_source_id = agent_id
	refresh_agents()


func set_highlight_cell(cell: Vector2i) -> void:
	_highlight_cell = cell
	refresh_agents()


func refresh_agents() -> void:
	if _agent_layer != null:
		_agent_layer.queue_redraw()
	if _house_layer != null:
		var sig := _structure_signature()
		if sig != _last_structure_sig:
			_last_structure_sig = sig
			_house_layer.queue_redraw()


## 结构层签名：房屋/粮仓的建成与建造进度、农田状态与生长、设施状态、氏族与图腾变化。
## 状态不变时跳过重绘，建造/生长变化时立即刷新（无需按固定 tick 节流）。
func _structure_signature() -> int:
	if _sim == null:
		return 0
	var sig := 17
	var society := _sim.society_system()
	if society != null:
		sig = (sig * 31 + society.clans.size()) & 0x7fffffff
		for cid_v in society.clans.keys():
			var c: Clan = society.clans[cid_v]
			var val := int(cid_v) * 7 + c.totem_id * 13 + (c.tribe_id + 1)
			sig = (sig * 31 + val) & 0x7fffffff
	var org := _sim.organization_system()
	if org != null:
		sig = (sig * 31 + org.revision) & 0x7fffffff
	if _sim.house_system() != null:
		var houses: Dictionary = _sim.house_system().houses
		sig = (sig * 31 + houses.size()) & 0x7fffffff
		for hid_v in houses.keys():
			var h: House = houses[hid_v]
			var prog := 0 if h.is_complete() else int(round(h.build_progress() * 100.0))
			sig = (sig * 31 + int(hid_v) * 3 + prog + (1000 if h.is_complete() else 0)) & 0x7fffffff
	if _sim.granary_system() != null:
		var granaries: Dictionary = _sim.granary_system().granaries
		sig = (sig * 31 + granaries.size()) & 0x7fffffff
		for gid_v in granaries.keys():
			var g: Granary = granaries[gid_v]
			var gprog := 0 if g.is_complete() else int(round(g.build_progress() * 100.0))
			sig = (sig * 31 + int(gid_v) * 3 + gprog + (1000 if g.is_complete() else 0)) & 0x7fffffff
	if _sim.farm_system() != null:
		var farms: Dictionary = _sim.farm_system().farms
		sig = (sig * 31 + farms.size()) & 0x7fffffff
		for fid_v in farms.keys():
			var f: Farm = farms[fid_v]
			var fstate := 0 if f.state == Farm.STATE_EMPTY else (1 if f.state == Farm.STATE_GROWING else 2)
			var fgrowth := int(round(f.growth * 100.0)) if f.state == Farm.STATE_GROWING else 0
			sig = (sig * 31 + int(fid_v) * 5 + fstate * 1000 + fgrowth) & 0x7fffffff
	if _sim.facility_system() != null:
		var facilities: Dictionary = _sim.facility_system().facilities
		sig = (sig * 31 + facilities.size()) & 0x7fffffff
		for fac_id_v in facilities.keys():
			var fac: Facility = facilities[fac_id_v]
			var fprog := 0 if fac.is_complete() else int(round(fac.build_progress() * 100.0))
			sig = (sig * 31 + int(fac_id_v) * 3 + fprog + (1000 if fac.is_complete() else 0)) & 0x7fffffff
	return sig


## 房屋层：建成房屋为家族色屋顶的像素小屋；在建房屋为地基 + 脚手架 + 按进度增长的墙体。
func _draw_houses() -> void:
	if _sim == null or _sim.house_system() == null:
		return
	var society := _sim.society_system()
	# 家族 → 氏族映射（用于把房屋屋顶按所属部落上色并印上氏族图腾）
	var fam_clan: Dictionary = {}
	if society != null:
		var clan_ids: Array = society.clans.keys()
		clan_ids.sort()
		for cid_v in clan_ids:
			var c: Clan = society.clans[cid_v]
			for mid in c.member_ids:
				var ma: Agent = _sim.find_agent(int(mid))
				if ma != null and not fam_clan.has(ma.family_id):
					fam_clan[ma.family_id] = c
	var houses: Dictionary = _sim.house_system().houses
	var ids: Array = houses.keys()
	ids.sort()
	for hid in ids:
		var house: House = houses[hid]
		var family: Family = _sim.families.get(house.owner_family_id, null)
		var hclan: Clan = fam_clan.get(house.owner_family_id, null)
		var htribe: Tribe = society.tribes.get(hclan.tribe_id, null) if society != null and hclan != null and hclan.tribe_id >= 0 else null
		var col: Color = htribe.color if htribe != null else (family.color if family != null else Color(0.72, 0.72, 0.72))
		var base := Vector2(house.x * TILE_SIZE, house.y * TILE_SIZE)
		if house.is_complete():
			# 阴影与石基
			_house_layer.draw_rect(Rect2(base.x + 1.5, base.y + 14.0, 13.0, 2.0), Color(0.06, 0.05, 0.04, 0.35), true)
			_house_layer.draw_rect(Rect2(base.x + 2.0, base.y + 13.0, 12.0, 2.0), Color(0.36, 0.32, 0.27), true)
			# 墙体：木框架 + 浅色泥墙
			_house_layer.draw_rect(Rect2(base.x + 2.0, base.y + 6.0, 12.0, 8.0), Color(0.58, 0.42, 0.27), true)
			_house_layer.draw_rect(Rect2(base.x + 3.0, base.y + 7.0, 10.0, 6.0), Color(0.66, 0.50, 0.33), true)
			_house_layer.draw_rect(Rect2(base.x + 2.0, base.y + 6.0, 12.0, 8.0), Color(0.22, 0.15, 0.09), false, 1.0)
			# 部落色屋顶：分层瓦片 + 屋脊高光
			_house_layer.draw_rect(Rect2(base.x + 1.0, base.y + 3.0, 14.0, 4.0), col.darkened(0.10), true)
			_house_layer.draw_rect(Rect2(base.x + 3.0, base.y + 1.0, 10.0, 3.0), col, true)
			_house_layer.draw_rect(Rect2(base.x + 4.0, base.y + 0.5, 8.0, 1.0), col.lightened(0.28), true)
			_house_layer.draw_rect(Rect2(base.x + 1.0, base.y + 4.0, 14.0, 1.0), col.darkened(0.30), true)
			for tx in range(3, 14, 3):
				_house_layer.draw_rect(Rect2(base.x + float(tx), base.y + 2.0, 1.0, 1.0), col.lightened(0.14), true)
			_house_layer.draw_rect(Rect2(base.x + 1.0, base.y + 3.0, 14.0, 4.0), Color(0.18, 0.12, 0.08), false, 1.0)
			if hclan != null:
				var htotem: Totem = society.totems.get(hclan.totem_id, null)
				Totem.draw_mark(_house_layer, Vector2(base.x + 8.0, base.y + 3.8), 3.4, hclan.totem_id, htotem.name if htotem != null else "", hclan.id, Color(1.0, 0.97, 0.85, 0.95))
			# 门与暖光小窗
			_house_layer.draw_rect(Rect2(base.x + 6.0, base.y + 9.5, 4.0, 5.5), Color(0.18, 0.12, 0.08), true)
			_house_layer.draw_rect(Rect2(base.x + 7.0, base.y + 10.5, 2.0, 4.5), Color(0.34, 0.23, 0.14), true)
			_house_layer.draw_rect(Rect2(base.x + 9.0, base.y + 8.0, 3.0, 3.0), Color(0.95, 0.72, 0.34), true)
			_house_layer.draw_rect(Rect2(base.x + 10.0, base.y + 8.0, 1.0, 3.0), Color(0.40, 0.26, 0.14), true)
		else:
			# 在建工地：泥地基、石基、木料堆与随进度长高的墙体
			_house_layer.draw_rect(Rect2(base.x + 1.0, base.y + 8.0, 14.0, 7.0), Color(0.38, 0.30, 0.19), true)
			_house_layer.draw_rect(Rect2(base.x + 2.0, base.y + 12.0, 12.0, 2.0), Color(0.46, 0.42, 0.36), true)
			_house_layer.draw_rect(Rect2(base.x + 2.0, base.y + 12.0, 12.0, 1.0), Color(0.58, 0.54, 0.47), true)
			var prog: float = house.build_progress()
			var wall_h := roundf(prog * 8.0)
			if wall_h > 0.5:
				_house_layer.draw_rect(Rect2(base.x + 3.0, base.y + 12.0 - wall_h, 10.0, wall_h), Color(0.58, 0.42, 0.27), true)
				_house_layer.draw_rect(Rect2(base.x + 3.0, base.y + 12.0 - wall_h, 10.0, wall_h), Color(0.22, 0.15, 0.09), false, 1.0)
			# 木料堆
			_house_layer.draw_rect(Rect2(base.x + 10.0, base.y + 9.0, 4.0, 2.0), Color(0.62, 0.45, 0.26), true)
			_house_layer.draw_rect(Rect2(base.x + 11.0, base.y + 7.5, 3.0, 1.5), Color(0.72, 0.54, 0.32), true)
			# 脚手架
			var stake := Color(0.32, 0.22, 0.13)
			var stake_hi := Color(0.48, 0.34, 0.20)
			_house_layer.draw_rect(Rect2(base.x + 1.5, base.y + 2.0, 1.5, 11.0), stake, true)
			_house_layer.draw_rect(Rect2(base.x + 13.0, base.y + 2.0, 1.5, 11.0), stake, true)
			_house_layer.draw_rect(Rect2(base.x + 1.5, base.y + 4.0, 13.0, 1.5), stake_hi, true)
			_house_layer.draw_rect(Rect2(base.x + 1.5, base.y + 8.0, 13.0, 1.0), stake, true)
	# 粮仓：建成后为土色仓身 + 部落色顶 + 金色谷粒；在建为地基与脚手架
	if _sim.granary_system() == null:
		return
	var granaries: Dictionary = _sim.granary_system().granaries
	var gids: Array = granaries.keys()
	gids.sort()
	for gid in gids:
		var g: Granary = granaries[gid]
		var gbase := Vector2(g.x * TILE_SIZE, g.y * TILE_SIZE)
		var gcol := Color(0.82, 0.66, 0.28)
		if society != null:
			var clan: Clan = society.clans.get(g.owner_clan_id, null)
			if clan != null:
				var tribe: Tribe = society.tribes.get(clan.tribe_id, null)
				if tribe != null:
					gcol = tribe.color
		if g.is_complete():
			_house_layer.draw_rect(Rect2(gbase.x + 2.0, gbase.y + 5.0, 12.0, 10.0), Color(0.62, 0.48, 0.28), true)
			_house_layer.draw_rect(Rect2(gbase.x + 2.0, gbase.y + 5.0, 12.0, 10.0), Color(0.22, 0.15, 0.08), false, 1.0)
			_house_layer.draw_rect(Rect2(gbase.x + 1.0, gbase.y + 2.0, 14.0, 4.0), gcol, true)
			_house_layer.draw_rect(Rect2(gbase.x + 4.0, gbase.y + 8.0, 8.0, 4.0), Color(0.95, 0.82, 0.35), true)
			if society != null:
				var gclan: Clan = society.clans.get(g.owner_clan_id, null)
				if gclan != null:
					var gtotem: Totem = society.totems.get(gclan.totem_id, null)
					Totem.draw_mark(_house_layer, Vector2(gbase.x + 8.0, gbase.y + 4.0), 4.0, gclan.totem_id, gtotem.name if gtotem != null else "", gclan.id, Color(1.0, 0.97, 0.85, 0.95))
		else:
			_house_layer.draw_rect(Rect2(gbase.x + 2.0, gbase.y + 11.0, 12.0, 3.0), Color(0.48, 0.35, 0.22), true)
			var gprog: float = g.build_progress()
			var gwall := roundf(gprog * 8.0)
			if gwall > 0.5:
				_house_layer.draw_rect(Rect2(gbase.x + 3.0, gbase.y + 14.0 - gwall, 10.0, gwall), gcol.darkened(0.1), true)
			var gstake := Color(0.30, 0.21, 0.12)
			_house_layer.draw_line(Vector2(gbase.x + 2.0, gbase.y + 3.0), Vector2(gbase.x + 2.0, gbase.y + 13.0), gstake, 1.0)
			_house_layer.draw_line(Vector2(gbase.x + 13.0, gbase.y + 3.0), Vector2(gbase.x + 13.0, gbase.y + 13.0), gstake, 1.0)
			_house_layer.draw_line(Vector2(gbase.x + 2.0, gbase.y + 4.0), Vector2(gbase.x + 13.0, gbase.y + 4.0), gstake, 1.0)
	# 农田：翻耕土地 + 按生长进度绘制作物（生长中绿→黄，成熟金色）
	if _sim.farm_system() == null:
		return
	var farms: Dictionary = _sim.farm_system().farms
	var fids: Array = farms.keys()
	fids.sort()
	for fid in fids:
		var f: Farm = farms[fid]
		var fbase := Vector2(f.x * TILE_SIZE, f.y * TILE_SIZE)
		_house_layer.draw_rect(Rect2(fbase.x + 1.0, fbase.y + 1.0, 14.0, 14.0), Color(0.42, 0.30, 0.18), true)
		_house_layer.draw_rect(Rect2(fbase.x + 1.0, fbase.y + 1.0, 14.0, 14.0), Color(0.24, 0.16, 0.10), false, 1.0)
		if f.state == Farm.STATE_GROWING:
			var crop_col := Color(0.45, 0.72, 0.32).lerp(Color(0.85, 0.75, 0.30), f.growth)
			var ch := 2.0 + f.growth * 8.0
			_house_layer.draw_rect(Rect2(fbase.x + 4.0, fbase.y + 13.0 - ch, 8.0, ch), crop_col, true)
		elif f.state == Farm.STATE_RIPE:
			_house_layer.draw_rect(Rect2(fbase.x + 3.0, fbase.y + 4.0, 10.0, 9.0), Color(0.92, 0.78, 0.30), true)
			_house_layer.draw_rect(Rect2(fbase.x + 3.0, fbase.y + 4.0, 10.0, 9.0), Color(0.42, 0.30, 0.12), false, 1.0)
	# 社会基础设施：公共场所（石台）、工坊（锤砧）、祭祀场所（图腾柱）；在建为脚手架
	if _sim.facility_system() == null:
		return
	var facilities: Dictionary = _sim.facility_system().facilities
	var fac_ids: Array = facilities.keys()
	fac_ids.sort()
	for fid in fac_ids:
		var fac: Facility = facilities[fid]
		var cbase := Vector2(fac.x * TILE_SIZE, fac.y * TILE_SIZE)
		var ccol := Color(0.78, 0.72, 0.58)
		var soc := _sim.society_system()
		if soc != null:
			var fclan: Clan = soc.clans.get(fac.owner_clan_id, null)
			if fclan != null:
				var ftribe: Tribe = soc.tribes.get(fclan.tribe_id, null)
				if ftribe != null:
					ccol = ftribe.color
		if fac.is_complete():
			if fac.type == Facility.TYPE_PLAZA:
				_house_layer.draw_rect(Rect2(cbase.x + 2.0, cbase.y + 2.0, 12.0, 12.0), Color(0.62, 0.58, 0.48), true)
				_house_layer.draw_rect(Rect2(cbase.x + 2.0, cbase.y + 2.0, 12.0, 12.0), ccol, false, 2.0)
				_house_layer.draw_rect(Rect2(cbase.x + 6.0, cbase.y + 6.0, 4.0, 4.0), Color(0.85, 0.55, 0.35), true)
			elif fac.type == Facility.TYPE_WORKSHOP:
				_house_layer.draw_rect(Rect2(cbase.x + 2.0, cbase.y + 7.0, 12.0, 7.0), Color(0.45, 0.40, 0.36), true)
				_house_layer.draw_rect(Rect2(cbase.x + 2.0, cbase.y + 3.0, 12.0, 4.0), ccol, true)
				_house_layer.draw_rect(Rect2(cbase.x + 6.0, cbase.y + 2.0, 4.0, 3.0), Color(0.80, 0.80, 0.82), true)
				_house_layer.draw_rect(Rect2(cbase.x + 2.0, cbase.y + 7.0, 12.0, 7.0), Color(0.18, 0.14, 0.10), false, 1.0)
			else:
				# 祭祀场所：图腾柱 + 部落色顶
				_house_layer.draw_rect(Rect2(cbase.x + 6.0, cbase.y + 2.0, 4.0, 12.0), Color(0.50, 0.36, 0.22), true)
				_house_layer.draw_rect(Rect2(cbase.x + 3.0, cbase.y + 2.0, 10.0, 4.0), ccol, true)
				_house_layer.draw_rect(Rect2(cbase.x + 5.0, cbase.y + 8.0, 6.0, 4.0), Color(0.90, 0.80, 0.40), true)
				_house_layer.draw_rect(Rect2(cbase.x + 2.0, cbase.y + 13.0, 12.0, 2.0), Color(0.36, 0.26, 0.16), true)
			if soc != null:
				var ffclan: Clan = soc.clans.get(fac.owner_clan_id, null)
				if ffclan != null:
					var fftotem: Totem = soc.totems.get(ffclan.totem_id, null)
					Totem.draw_mark(_house_layer, Vector2(cbase.x + 8.0, cbase.y + 4.5), 4.5, ffclan.totem_id, fftotem.name if fftotem != null else "", ffclan.id, Color(1.0, 0.97, 0.85, 0.95))
		else:
			_house_layer.draw_rect(Rect2(cbase.x + 2.0, cbase.y + 11.0, 12.0, 3.0), Color(0.48, 0.35, 0.22), true)
			var fprog: float = fac.build_progress()
			var fwall := roundf(fprog * 8.0)
			if fwall > 0.5:
				_house_layer.draw_rect(Rect2(cbase.x + 3.0, cbase.y + 14.0 - fwall, 10.0, fwall), ccol.darkened(0.1), true)
			var fstake := Color(0.30, 0.21, 0.12)
			_house_layer.draw_line(Vector2(cbase.x + 2.0, cbase.y + 3.0), Vector2(cbase.x + 2.0, cbase.y + 13.0), fstake, 1.0)
			_house_layer.draw_line(Vector2(cbase.x + 13.0, cbase.y + 3.0), Vector2(cbase.x + 13.0, cbase.y + 13.0), fstake, 1.0)


func _build_tileset() -> TileSet:
	var defs: Array = _sim.map.terrain_defs
	var tex := _build_atlas_texture(defs)
	var source := TileSetAtlasSource.new()
	source.texture = tex
	source.texture_region_size = Vector2i(TILE_SIZE, TILE_SIZE)
	for t in range(defs.size()):
		for v in range(VARIANTS):
			source.create_tile(Vector2i(v, t))
	var tile_set := TileSet.new()
	tile_set.tile_size = Vector2i(TILE_SIZE, TILE_SIZE)
	tile_set.add_source(source, 0)
	return tile_set


func _build_atlas_texture(defs: Array) -> ImageTexture:
	var img := Image.create(VARIANTS * TILE_SIZE, defs.size() * TILE_SIZE, false, Image.FORMAT_RGBA8)
	for t in range(defs.size()):
		var def: Dictionary = defs[t]
		var base := Color(str(def.get("color", "#888888")))
		var key := str(def.get("key", "plain"))
		for v in range(VARIANTS):
			for py in range(TILE_SIZE):
				for px in range(TILE_SIZE):
					img.set_pixel(v * TILE_SIZE + px, t * TILE_SIZE + py, _pixel_color(base, key, px, py, t, v))
	return ImageTexture.create_from_image(img)


func _pixel_color(base: Color, key: String, px: int, py: int, terrain_id: int, variant: int) -> Color:
	var h := (px * 374761393 + py * 668265263 + terrain_id * 1442695041 + variant * 1013904223) & 0x7FFFFFFF
	h = (h ^ (h >> 13)) * 1274126177
	h = h & 0x7FFFFFFF
	var n := (h >> 8) % 256
	var col := base
	match key:
		"plain":
			if n < 26:
				col = base.darkened(0.12)
			elif n > 238:
				col = base.lightened(0.10)
		"forest":
			if n < 78:
				col = base.darkened(0.22)
			elif n > 236:
				col = base.lightened(0.16)
			elif (px + py * 3 + variant) % 11 == 0:
				col = base.darkened(0.30)
		"river":
			var wave := (py + int(sin(float(px) * 0.9 + float(variant) * 1.7))) % 5
			if wave == 0:
				col = base.lightened(0.22)
			elif n < 20:
				col = base.darkened(0.12)
		"mountain":
			if px + py < 11:
				col = base.lightened(0.18)
			elif px + py > 21:
				col = base.darkened(0.20)
			elif n < 30:
				col = base.darkened(0.10)
		"ocean":
			var wave := (py + variant) % 6
			if wave == 0:
				col = base.lightened(0.16)
			elif n < 18:
				col = base.darkened(0.12)
		_:
			if n < 20:
				col = base.darkened(0.10)
	if n % 97 == 0:
		col = col.darkened(0.06)
	return col


func _paint_terrain() -> void:
	var map := _sim.map
	for y in range(map.height):
		for x in range(map.width):
			var tid := map.terrain_at(x, y)
			var variant := absi((x * 7 + y * 13 + tid * 5) % VARIANTS)
			_terrain_layer.set_cell(Vector2i(x, y), 0, Vector2i(variant, tid))


func _draw_agents() -> void:
	if _sim == null:
		return
	# 地图边界：在灰色画布与地图之间画出清晰的深灰描边
	if _sim.map != null:
		var map_rect := Rect2(0.0, 0.0, float(_sim.map.width * TILE_SIZE), float(_sim.map.height * TILE_SIZE))
		_agent_layer.draw_rect(map_rect, Color(0.18, 0.18, 0.18, 0.95), false, 2.0)
	if _highlight_cell.x >= 0:
		var hr := Rect2(_highlight_cell.x * TILE_SIZE, _highlight_cell.y * TILE_SIZE, TILE_SIZE, TILE_SIZE)
		_agent_layer.draw_rect(hr, Color(1.0, 0.95, 0.55, 0.9), false, 1.5)
	# 只绘制活跃人口（死亡居民保留在历史与谱系图中，不在地图上占位）
	var visible_agents: Array = _sim.active_agents().duplicate()
	visible_agents.sort_custom(func(a: Agent, b: Agent) -> bool:
		if a.y == b.y:
			return a.x < b.x
		return a.y < b.y
	)
	for agent in visible_agents:
		_draw_agent(agent)


## 精修像素人物（16 列；男性 21 行、女性 21 行、儿童 14 行），自动加 1px 深色轮廓并缓存为贴图。
## 男性：短发、宽肩、束腰短袍与长裤；女性：两侧长发、收肩长裙；服色取自部落，胸带/裙边强调色取自氏族。
const SPRITE_MALE := [
	"................",
	".....HHHHHH.....",
	"....HHHHHHHH....",
	"...HHHHHHHHHH...",
	"...HHSSSSSSHH...",
	"...HSSSSSSSSH...",
	"...HSESSSSESH...",
	"...HSSSSSSSSH...",
	"....SSSMMSSS....",
	".....sSSSSs.....",
	"...AAAAAAAAAA...",
	"..AATTTTTTTTAA..",
	"..TTTTTTTTTTTT..",
	"..TTTAAAAAATTT..",
	"..TTTTTTTTTTTT..",
	"..sTTTBBBBTTTs..",
	"...TTTTTTTTTT...",
	"...PPPPPPPPPP...",
	"...PPPP..PPPP...",
	"...PPPP..PPPP...",
	"..FFFF....FFFF..",
]
const SPRITE_FEMALE := [
	"................",
	".....HHHHHH.....",
	"....HHHHHHHH....",
	"...HHHHHHHHHH...",
	"...HHSSSSSSHH...",
	"..HHSSSSSSSSHH..",
	"..HHSESSSSESHH..",
	"..HHSSSSSSSSHH..",
	"..HHSSSMMSSSHH..",
	"..HH.sSSSSs.HH..",
	"..HH.AAAAAA.HH..",
	"...TTTTTTTTTT...",
	"...TTTAAAATTT...",
	"...TTTAAAATTT...",
	"...TTTTTTTTTT...",
	"..TTTTTTTTTTTT..",
	"..TTTTTTTTTTTT..",
	"..TTTTTTTTTTTT..",
	".TTTTTTTTTTTTTT.",
	".AAAAAAAAAAAAAA.",
	"..FFF......FFF..",
]
const SPRITE_CHILD := [
	"................",
	".....HHHHHH.....",
	"....HHHHHHHH....",
	"...HHSSSSSSHH...",
	"...HSESSSSESH...",
	"...HSSSSSSSSH...",
	"....SSSMMSSS....",
	"....AAAAAAAA....",
	"....TTTTTTTT....",
	"...TTTTTTTTTT...",
	"....PPPPPPPP....",
	"...PPPP..PPPP...",
	"...PPPP..PPPP...",
	"..FFFF....FFFF..",
]
const SPRITE_HAIR_COLORS := [Color("241811"), Color("3a2417"), Color("55301c"), Color("1a1512"), Color("6a3d22"), Color("7a4a2a"), Color("4a2a20"), Color("2e2018")]
const SPRITE_SKIN_COLORS := [Color("edc39a"), Color("d9a274"), Color("bd8458"), Color("9a6a48"), Color("7d5438"), Color("e8b88e")]
const SPRITE_OUTLINE := Color(0.07, 0.055, 0.045, 0.95)
## 氏族强调色（胸带、裙边）：与部落服色组合，区分不同部落下的各氏族
const CLAN_ACCENT_COLORS := [
	Color("c94f4f"), Color("d9a441"), Color("3fa7a0"), Color("9b6bc4"),
	Color("4f7fc9"), Color("d9773f"), Color("d76a8f"), Color("7fae4a"),
	Color("b08a5a"), Color("5f9e8f"), Color("b25e8a"), Color("8a9a4a"),
]
var _sprite_cache: Dictionary = {}


func _draw_agent(agent: Agent) -> void:
	var center := Vector2(agent.x * TILE_SIZE + TILE_SIZE * 0.5, agent.y * TILE_SIZE + TILE_SIZE * 0.5)
	if not agent.alive:
		# 死亡居民不再绘制墓碑（仅保留在数据与谱系图中）
		return
	var fam: Family = _sim.family_of(agent)
	var society := _sim.society_system()
	var clan: Clan = society.clans.get(agent.clan_id, null) if society != null else null
	var tribe: Tribe = society.tribes.get(clan.tribe_id, null) if society != null and clan != null and clan.tribe_id >= 0 else null
	# 服装主色按部落区分（无氏族时退回家族色），氏族强调色用于胸带/裙边，同部落不同氏族也能一眼分辨
	var base_col: Color = tribe.color if tribe != null else (fam.color if fam != null else Color(0.72, 0.70, 0.66))
	base_col = base_col.lightened(0.16).darkened(float(agent.id % 3) * 0.04)
	var accent_col: Color = CLAN_ACCENT_COLORS[posmod(agent.clan_id, CLAN_ACCENT_COLORS.size())] if agent.clan_id >= 0 else Color("b9a582")
	var is_child := agent.age < _child_age
	var is_elder := agent.age >= 55.0
	var rows: Array = SPRITE_CHILD if is_child else (SPRITE_FEMALE if agent.sex == "female" else SPRITE_MALE)
	var hair_idx := agent.id % SPRITE_HAIR_COLORS.size()
	var skin_idx := (agent.id / 3 + agent.id) % SPRITE_SKIN_COLORS.size()
	var tex := _agent_sprite_texture(rows, hair_idx, skin_idx, base_col, accent_col, is_elder, agent.sex == "female")
	var tex_w := float(tex.get_width())
	var tex_h := float(tex.get_height())
	# 脚底对齐格子下沿，阴影落在脚下
	var feet_y := center.y + 8.0
	var top_left := Vector2(center.x - tex_w * 0.5, feet_y - tex_h)
	# 脚下阴影
	_agent_layer.draw_rect(Rect2(center.x - 6.0, feet_y - 1.5, 12.0, 2.5), Color(0.04, 0.035, 0.03, 0.38), true)
	_agent_layer.draw_texture_rect(tex, Rect2(top_left, Vector2(tex_w, tex_h)), false)
	# 怀孕体态
	if agent.pregnancy_due_tick >= 0 and not is_child:
		_agent_layer.draw_rect(Rect2(center.x + 0.5, center.y + 0.5, 4.0, 5.0), base_col.lightened(0.10), true)
		_agent_layer.draw_rect(Rect2(center.x + 0.5, center.y + 0.5, 4.0, 5.0), base_col.darkened(0.30), false, 1.0)
	# 携带物：粮食背篓 / 木柴
	if agent.carrying_food > 0.05:
		_draw_carry_basket(Vector2(center.x + 5.5, center.y + 1.0))
	if agent.carrying_wood > 0.05:
		_draw_carry_wood(Vector2(center.x - 6.5, center.y - 1.0))
	# 氏族胸徽：小菱形徽记（避免复杂图腾在人物胸口形成杂乱白块）
	if society != null and clan != null and not is_child:
		var badge := accent_col.lightened(0.45)
		_agent_layer.draw_rect(Rect2(center.x - 1.0, center.y - 1.5, 2.0, 2.0), badge, true)
	# 婚姻状态：有活跃伴侣者头顶显示爱心
	var married := _sim.genealogy != null and not _sim.genealogy.active_partnerships(agent.id).is_empty()
	if married:
		_draw_heart(Vector2(center.x - 3.5, top_left.y - 7.0))
	# 紧急状态标记（已婚时略向右让开爱心）
	if agent.state == Agent.STATE_URGENT:
		var urgent_x := center.x + 3.5 if married else center.x - 1.5
		_agent_layer.draw_rect(Rect2(urgent_x, top_left.y - 7.0, 3.0, 5.0), Color(0.95, 0.28, 0.22), true)
		_agent_layer.draw_rect(Rect2(urgent_x, top_left.y - 1.0, 3.0, 2.0), Color(0.95, 0.28, 0.22), true)
	if agent.id == _selected_agent_id:
		_agent_layer.draw_arc(center, 12.5, 0.0, TAU, 24, Color(1.0, 0.90, 0.45), 2.0)
	if agent.id == _link_source_id:
		_agent_layer.draw_arc(center, 15.5, 0.0, TAU, 24, Color(1.0, 0.52, 0.66), 2.0)


## 7×6 像素爱心：带 1px 深色底影，保证在草地/土地上都清晰可辨。
func _draw_heart(pos: Vector2) -> void:
	_draw_heart_shape(pos + Vector2(0.0, 1.0), Color(0.10, 0.05, 0.06, 0.85))
	_draw_heart_shape(pos, Color(0.98, 0.42, 0.55))


func _draw_heart_shape(pos: Vector2, col: Color) -> void:
	_agent_layer.draw_rect(Rect2(pos.x + 1.0, pos.y, 2.0, 1.0), col, true)
	_agent_layer.draw_rect(Rect2(pos.x + 4.0, pos.y, 2.0, 1.0), col, true)
	_agent_layer.draw_rect(Rect2(pos.x, pos.y + 1.0, 7.0, 2.0), col, true)
	_agent_layer.draw_rect(Rect2(pos.x + 1.0, pos.y + 3.0, 5.0, 1.0), col, true)
	_agent_layer.draw_rect(Rect2(pos.x + 2.0, pos.y + 4.0, 3.0, 1.0), col, true)
	_agent_layer.draw_rect(Rect2(pos.x + 3.0, pos.y + 5.0, 1.0, 1.0), col, true)


## 生成并缓存角色贴图：字符像素图案 + 调色板 + 自动 1px 轮廓。
func _agent_sprite_texture(rows: Array, hair_idx: int, skin_idx: int, base_col: Color, accent_col: Color, is_elder: bool, is_female: bool) -> ImageTexture:
	var key := "%d|%d|%d|%s|%s|%s|%s" % [rows.size(), hair_idx, skin_idx, base_col.to_html(false), accent_col.to_html(false), str(is_elder), str(is_female)]
	var cached: Variant = _sprite_cache.get(key, null)
	if cached != null:
		return cached
	var hair_col: Color = Color("b4ada2") if is_elder else SPRITE_HAIR_COLORS[hair_idx]
	var skin_col: Color = SPRITE_SKIN_COLORS[skin_idx]
	var palette := {
		"H": hair_col,
		"h": hair_col.lightened(0.24),
		"S": skin_col,
		"s": skin_col.darkened(0.20),
		"E": Color("241610"),
		"M": skin_col.darkened(0.42),
		"T": base_col,
		"C": base_col.lightened(0.16),
		"A": accent_col,
		"B": accent_col.darkened(0.42),
		"P": Color("4a3d31"),
		"p": Color("32281f"),
		"F": Color("241a12"),
	}
	var w := 16
	var h := rows.size()
	var pad := 1
	var img := Image.create(w + pad * 2, h + pad * 2, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	# 轮廓：凡自身透明但四邻有不透明像素的格子
	for ry in range(h):
		var line := str(rows[ry])
		for rx in range(mini(line.length(), w)):
			var ch := line[rx]
			if ch == "." or not palette.has(ch):
				continue
			for oy in range(-1, 2):
				for ox in range(-1, 2):
					if ox == 0 and oy == 0:
						continue
					var nx := rx + ox
					var ny := ry + oy
					var inside := false
					if ny >= 0 and ny < h and nx >= 0 and nx < w:
						var nline := str(rows[ny])
						if nx < nline.length():
							var nch := nline[nx]
							inside = nch != "." and palette.has(nch)
					if not inside:
						img.set_pixel(nx + pad, ny + pad, SPRITE_OUTLINE)
	for ry in range(h):
		var line2 := str(rows[ry])
		for rx in range(mini(line2.length(), w)):
			var ch2 := line2[rx]
			if ch2 == "." or not palette.has(ch2):
				continue
			img.set_pixel(rx + pad, ry + pad, palette[ch2])
	var tex := ImageTexture.create_from_image(img)
	if _sprite_cache.size() > 600:
		_sprite_cache.clear()
	_sprite_cache[key] = tex
	return tex


func _draw_carry_basket(pos: Vector2) -> void:
	_agent_layer.draw_rect(Rect2(pos.x - 3.0, pos.y - 1.0, 6.0, 5.0), Color(0.50, 0.35, 0.18), true)
	_agent_layer.draw_rect(Rect2(pos.x - 3.0, pos.y - 1.0, 6.0, 1.5), Color(0.72, 0.54, 0.28), true)
	_agent_layer.draw_rect(Rect2(pos.x - 2.0, pos.y - 2.5, 1.5, 1.5), Color(0.92, 0.78, 0.32), true)
	_agent_layer.draw_rect(Rect2(pos.x + 0.5, pos.y - 2.5, 1.5, 1.5), Color(0.86, 0.70, 0.28), true)


func _draw_carry_wood(pos: Vector2) -> void:
	var log_col := Color(0.45, 0.30, 0.16)
	var cut_col := Color(0.72, 0.55, 0.32)
	_agent_layer.draw_rect(Rect2(pos.x - 2.0, pos.y - 2.0, 7.0, 2.0), log_col, true)
	_agent_layer.draw_rect(Rect2(pos.x - 2.0, pos.y + 0.5, 6.0, 2.0), log_col.darkened(0.12), true)
	_agent_layer.draw_rect(Rect2(pos.x + 5.0, pos.y - 2.0, 1.5, 2.0), cut_col, true)
	_agent_layer.draw_rect(Rect2(pos.x + 4.0, pos.y + 0.5, 1.5, 2.0), cut_col, true)
