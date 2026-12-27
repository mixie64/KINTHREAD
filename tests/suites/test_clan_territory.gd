extends TestCase
## 氏族活动区域测试：集中分布、多氏族相邻、同氏族多个分离区域、小氏族标记、迁徙与分裂后的变化、图层交互。

func _tree() -> SceneTree:
	return Engine.get_main_loop() as SceneTree


func _new_rng(seed_value: int) -> RngService:
	var rng := RngManager.create_service(seed_value)
	for stream_name in DataManager.get_stream_names():
		rng.get_stream(str(stream_name))
	return rng


func _new_sim(seed_value: int, env_id: String, mode: String = "normal") -> WorldSimulator:
	return WorldSimulator.create_new(seed_value, env_id, _new_rng(seed_value), mode)


func _first_active_clan(sim: WorldSimulator, exclude_id: int = -1) -> Clan:
	var ids: Array = sim.society_system().clans.keys()
	ids.sort()
	for cid_v in ids:
		var cid := int(cid_v)
		if cid == exclude_id:
			continue
		var c: Clan = sim.society_system().clans.get(cid, null)
		if c != null and c.is_active():
			return c
	return null


func _ensure_members(sim: WorldSimulator, clan: Clan, min_count: int) -> Array:
	var alive: Array = []
	for mid_v in clan.member_ids:
		var a: Agent = sim.find_agent(int(mid_v))
		if a != null and a.alive:
			alive.append(a)
	var idx := 0
	while alive.size() < min_count:
		sim.god_create_agent("区域测试%d" % idx, "male" if idx % 2 == 0 else "female", 25.0, clan.id)
		idx += 1
		alive.clear()
		for mid_v in clan.member_ids:
			var a2: Agent = sim.find_agent(int(mid_v))
			if a2 != null and a2.alive:
				alive.append(a2)
	return alive


func _find_passable_cells(sim: WorldSimulator, cx: int, cy: int, count: int) -> Array:
	var out: Array = []
	var map := sim.map
	for radius in range(0, 12):
		for dy in range(-radius, radius + 1):
			for dx in range(-radius, radius + 1):
				if maxi(absi(dx), absi(dy)) != radius:
					continue
				var x := cx + dx
				var y := cy + dy
				if x < 0 or y < 0 or x >= map.width or y >= map.height:
					continue
				if map.is_passable(x, y):
					out.append(Vector2i(x, y))
					if out.size() >= count:
						return out
	return out


func _place_agents(agents: Array, cells: Array, start: int = 0) -> void:
	for i in range(agents.size()):
		var a: Agent = agents[i]
		var c: Vector2i = cells[(start + i) % cells.size()]
		a.x = c.x
		a.y = c.y
		a.anchor_x = c.x
		a.anchor_y = c.y


func test_clan_territory_concentrated_adjacent_and_small_marker() -> void:
	var sim := _new_sim(2026, "abundant")
	var clan_a := _first_active_clan(sim)
	assert_true(clan_a != null, "存在活跃氏族")
	if clan_a == null:
		return
	var alive_a := _ensure_members(sim, clan_a, 4)
	assert_true(alive_a.size() >= 4, "氏族 A 至少 4 名存活成员")
	var cells_a := _find_passable_cells(sim, sim.map.width / 4, sim.map.height / 3, 4)
	assert_true(cells_a.size() >= 4, "找到可通行落点")
	_place_agents(alive_a, cells_a)
	var sys := ClanTerritorySystem.new()
	var data := sys.compute(sim)
	var entry_a: Dictionary = (data["clans"] as Dictionary).get(clan_a.id, {})
	assert_true(not entry_a.is_empty(), "集中分布的氏族生成活动区域")
	assert_eq((entry_a["regions"] as Array).size(), 1, "集中分布只生成一个连通区域")
	assert_true(not (entry_a["cell_weights"] as Dictionary).is_empty(), "区域包含半透明填充网格")
	assert_true(int(entry_a.get("member_count", 0)) >= 4, "记录存活成员数量")

	# 多个氏族相邻分布：另一个氏族放在紧邻位置，各自独立成区
	var clan_b := _first_active_clan(sim, clan_a.id)
	assert_true(clan_b != null, "存在第二个活跃氏族")
	if clan_b != null:
		var alive_b := _ensure_members(sim, clan_b, 4)
		var center_b := cells_a[0] as Vector2i + Vector2i(2, 0)
		var cells_b := _find_passable_cells(sim, center_b.x, center_b.y, 4)
		_place_agents(alive_b, cells_b)
		data = sys.compute(sim)
		var entry_b: Dictionary = (data["clans"] as Dictionary).get(clan_b.id, {})
		assert_true(not entry_b.is_empty(), "相邻的第二个氏族也生成活动区域")
		assert_true((entry_b["regions"] as Array).size() >= 1, "相邻氏族区域与第一氏族互不合并")

	# 成员过少：新建氏族只有 2 人，只显示小型标记，不生成大面积色块
	var created: Dictionary = sim.execute_command({"action": "create_clan", "name": "小型测试氏族"})
	assert_true(bool(created.get("ok", false)), "可创建测试氏族")
	var small_id := int((created.get("result", {}) as Dictionary).get("clan_id", -1))
	var small_clan: Clan = sim.society_system().clans.get(small_id, null)
	if small_clan != null:
		sim.god_create_agent("小型甲", "male", 24.0, small_id)
		sim.god_create_agent("小型乙", "female", 22.0, small_id)
		var small_alive: Array = []
		for mid_v in small_clan.member_ids:
			var a3: Agent = sim.find_agent(int(mid_v))
			if a3 != null and a3.alive:
				small_alive.append(a3)
		var small_cells := _find_passable_cells(sim, sim.map.width * 3 / 4, sim.map.height * 2 / 3, 2)
		_place_agents(small_alive, small_cells)
		var data2 := sys.compute(sim)
		var small_entry: Dictionary = (data2["clans"] as Dictionary).get(small_id, {})
		assert_true(not small_entry.is_empty(), "小氏族也进入区域数据")
		assert_true((small_entry["regions"] as Array).is_empty(), "小氏族不生成大面积色块")
		assert_true((small_entry["markers"] as Array).size() >= 1, "小氏族显示小型标记")


func test_clan_territory_separated_regions_migration_and_split() -> void:
	var sim := _new_sim(2026, "abundant")
	var clan := _first_active_clan(sim)
	assert_true(clan != null, "存在活跃氏族")
	if clan == null:
		return
	var alive := _ensure_members(sim, clan, 6)
	assert_true(alive.size() >= 6, "氏族至少 6 名存活成员")
	var sys := ClanTerritorySystem.new()
	# 分成两簇，相距很远
	var cells1 := _find_passable_cells(sim, sim.map.width / 4, sim.map.height / 4, 3)
	var cells2 := _find_passable_cells(sim, sim.map.width * 3 / 4, sim.map.height * 3 / 4, 3)
	var half := alive.size() / 2
	for i in range(alive.size()):
		var a: Agent = alive[i]
		var c: Vector2i = cells1[i % cells1.size()] if i < half else cells2[i % cells2.size()]
		a.x = c.x
		a.y = c.y
		a.anchor_x = c.x
		a.anchor_y = c.y
	var data := sys.compute(sim)
	var entry: Dictionary = (data["clans"] as Dictionary).get(clan.id, {})
	assert_true((entry["regions"] as Array).size() >= 2, "同一氏族分散时生成多个彼此分离的活动区域")
	var regions: Array = entry["regions"]
	var c0: Vector2 = (regions[0] as Dictionary).get("centroid", Vector2.ZERO)
	var c1: Vector2 = (regions[1] as Dictionary).get("centroid", Vector2.ZERO)
	assert_true(c0.distance_to(c1) > 10.0, "分离区域的质心彼此远离")

	# 迁徙：全员移动到新的区域后，区域中心随之改变
	var before_centroid := Vector2.ZERO
	for r_v in regions:
		before_centroid += (r_v as Dictionary).get("centroid", Vector2.ZERO)
	before_centroid /= float(regions.size())
	var new_cells := _find_passable_cells(sim, sim.map.width / 2, sim.map.height / 5, 4)
	_place_agents(alive, new_cells)
	data = sys.compute(sim)
	entry = (data["clans"] as Dictionary).get(clan.id, {})
	regions = entry["regions"]
	assert_true(regions.size() >= 1, "迁徙后重新计算区域")
	var after_centroid: Vector2 = (regions[0] as Dictionary).get("centroid", Vector2.ZERO)
	assert_true(after_centroid.distance_to(before_centroid) > 5.0, "迁徙后区域位置发生变化")

	# 分裂：自动分裂成两个氏族后，两个氏族都拥有各自的活动区域或标记
	var split_res: Dictionary = sim.execute_command({"action": "split_organization", "org_type": "clan", "org_id": clan.id, "reason": "test"})
	assert_true(bool(split_res.get("ok", false)), "氏族可分裂")
	var new_id := int((split_res.get("result", {}) as Dictionary).get("org_id", -1))
	if new_id >= 0:
		var split_data := sys.compute(sim)
		var clans_out: Dictionary = split_data["clans"]
		assert_true(clans_out.has(clan.id), "分裂后原氏族保留活动区域数据")
		assert_true(clans_out.has(new_id), "分裂后新氏族生成活动区域数据")
		var old_entry: Dictionary = clans_out.get(clan.id, {})
		var new_entry: Dictionary = clans_out.get(new_id, {})
		var old_has := not (old_entry.get("cell_weights", {}) as Dictionary).is_empty() or not (old_entry.get("markers", []) as Array).is_empty()
		var new_has := not (new_entry.get("cell_weights", {}) as Dictionary).is_empty() or not (new_entry.get("markers", []) as Array).is_empty()
		assert_true(old_has and new_has, "分裂后的两个氏族都有可见区域或标记")


func test_territory_layer_toggle_hover_highlight_and_click() -> void:
	GameManager.new_game("abundant", 2026, "normal", {"tutorial": false})
	var scene: PackedScene = load("res://scenes/world_scene.tscn")
	var node: Node = scene.instantiate()
	_tree().root.add_child(node)
	await _tree().process_frame
	await _tree().process_frame
	node.call("_set_paused", true)
	var sim: WorldSimulator = GameManager.simulator
	var clan := _first_active_clan(sim)
	assert_true(clan != null, "场景中存在活跃氏族")
	if clan == null:
		node.queue_free()
		return
	var alive := _ensure_members(sim, clan, 4)
	var cells := _find_passable_cells(sim, sim.map.width / 2, sim.map.height / 2, 4)
	_place_agents(alive, cells)
	node.call("_on_territory_pressed")
	assert_true(bool(node.get("_territory_enabled")), "点击按钮开启氏族活动区域图层")
	var renderer: WorldRenderer = node.get_node("%WorldRenderer")
	assert_true(bool(renderer.get("_territory_visible")), "渲染层开启氏族区域显示")
	var legend: PanelContainer = node.get("_territory_legend")
	assert_true(legend != null and legend.visible, "显示氏族图例面板")
	var data: Dictionary = node.get("_territory_data")
	var entry: Dictionary = (data.get("clans", {}) as Dictionary).get(clan.id, {})
	assert_true(not entry.is_empty(), "图层开启后完成区域计算")

	# 选一个没有居民站立的区域网格用于悬停与点击
	var click_world := Vector2.ZERO
	var found := false
	for cell_v in (entry.get("cell_weights", {}) as Dictionary).keys():
		var c: Vector2i = cell_v
		var wc := Vector2(c.x * 16 + 8, c.y * 16 + 8)
		if node.call("_agent_at_world_pos", sim, wc) == null:
			click_world = wc
			found = true
			break
	assert_true(found, "找到无居民占用的区域网格")
	if found:
		var cam: WorldCamera = node.get_node("%WorldCamera")
		cam.set("position", click_world)
		var screen_pos := cam.world_to_screen(click_world)
		node.call("_update_territory_hover", screen_pos)
		var tip: PanelContainer = node.get("_territory_tooltip")
		assert_true(tip != null and tip.visible, "悬停区域显示提示框")
		var tip_label: Label = node.get("_territory_tooltip_label")
		assert_true(tip_label.text.contains(clan.name) and tip_label.text.contains("人"), "提示包含氏族名称与成员数量")
		node.call("_on_world_tapped", click_world)
		var society_panel: SocietyPanel = node.get("_society_panel")
		assert_true(society_panel.visible, "点击区域打开现有氏族信息界面")
		society_panel.close()
		node.call("_on_overlay_closed")

	# 单独高亮某个氏族
	node.call("_on_territory_legend_pressed", clan.id)
	assert_eq(int(node.get("_territory_focus_clan_id")), clan.id, "图例可选择单个氏族高亮")
	assert_eq(int(renderer.get("_territory_focus_clan_id")), clan.id, "渲染层同步高亮氏族")
	node.call("_on_territory_legend_pressed", clan.id)
	assert_eq(int(node.get("_territory_focus_clan_id")), -1, "再次点击取消单独高亮")

	# 关闭图层恢复原有地图显示
	node.call("_on_territory_pressed")
	assert_true(not bool(node.get("_territory_enabled")), "再次点击关闭图层")
	assert_true(not bool(renderer.get("_territory_visible")), "关闭后渲染层不再绘制区域")
	assert_true(not legend.visible, "关闭后隐藏图例")
	var parent := node.get_parent()
	if parent != null:
		parent.remove_child(node)
	node.free()
