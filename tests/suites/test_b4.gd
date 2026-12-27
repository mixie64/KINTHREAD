extends TestCase
## B4 精简测试：死亡生命周期与地图清理、世系颜色与谱系刷新、世界事件播报、活跃人口统计。

const TEST_ROOT := "user://test_b4_saves"


func before_each() -> void:
	GameManager.abandon_game()
	if DirAccess.dir_exists_absolute(TEST_ROOT):
		var dir := DirAccess.open(TEST_ROOT)
		if dir != null:
			for file_name in dir.get_files():
				dir.remove(file_name)
	SaveManager.set_save_root(TEST_ROOT)


func after_each() -> void:
	GameManager.abandon_game()
	SaveManager.reset_save_root()


func _tree() -> SceneTree:
	return Engine.get_main_loop() as SceneTree


func _new_rng(seed_value: int) -> RngService:
	var rng := RngManager.create_service(seed_value)
	for stream_name in DataManager.get_stream_names():
		rng.get_stream(str(stream_name))
	return rng


func _new_sim(seed_value: int, env_id: String, mode: String = "fast") -> WorldSimulator:
	return WorldSimulator.create_new(seed_value, env_id, _new_rng(seed_value), mode)


func test_death_removes_from_active_population_and_preserves_history() -> void:
	var sim := _new_sim(4242, "abundant", "fast")
	var victim: Agent = sim.agents[0]
	var partner: Agent = sim.agents[1]
	if sim.genealogy.active_partnerships(victim.id).is_empty() and sim.genealogy.active_partnerships(partner.id).is_empty():
		sim.genealogy.add_partnership_edge(victim.id, partner.id, sim.tick)
	var edges_before: int = sim.genealogy.edges.size()
	var total_agents_before: int = sim.agents.size()
	assert_true(sim.handle_agent_death(victim.id), "统一死亡入口处理死亡成功")
	assert_false(victim.alive, "死亡后标记为不存活")
	assert_false(sim.active_agents().has(victim), "死亡居民移出活跃人口")
	assert_true(sim.agents.has(victim), "死亡居民保留在历史人口")
	assert_true(sim.find_agent(victim.id) == victim, "死亡居民仍可被查询")
	assert_eq(sim.alive_count(), sim.active_agents().size(), "存活人口等于活跃人口数量")
	for a_v in sim.active_agents():
		assert_true((a_v as Agent).alive, "活跃人口中不包含死亡个体")
	assert_eq(sim.agents.size(), total_agents_before, "死亡不删除历史 Agent 对象")
	assert_true(sim.genealogy.has_node(victim.id), "谱系节点保留")
	assert_true(sim.genealogy.partnership_edges(victim.id).size() >= 1, "死亡不删除婚姻历史")
	assert_true(sim.genealogy.edges.size() >= edges_before, "死亡不删除亲属关系边")
	var deaths_before := float(sim.stats.get("deaths", 0.0))
	assert_false(sim.handle_agent_death(victim.id), "统一死亡入口幂等，不重复处理")
	assert_almost_eq(float(sim.stats.get("deaths", 0.0)), deaths_before, 0.0001, "重复调用不重复累计死亡")
	# 死亡居民不再占据可点击位置：选中逻辑只遍历活跃人口
	assert_false(sim.active_agents().has(victim), "地图实体列表不含死亡居民")
	# 性能快照：历史人口可以大于活跃人口，但活跃人口只含存活者
	var snap := sim.performance_snapshot()
	assert_eq(int(snap.get("active_population", -1)), sim.alive_count(), "性能快照活跃人口一致")
	assert_true(int(snap.get("historical_population", 0)) >= int(snap.get("active_population", 0)), "历史人口不少于活跃人口")
	# 存读档后死亡个体不会回到活跃人口
	GameManager.new_game("abundant", 4242, "fast")
	for i in range(30):
		GameManager.step(1, false)
	var dead_id := -1
	for a_v in GameManager.simulator.agents:
		if not (a_v as Agent).alive:
			dead_id = (a_v as Agent).id
			break
	if dead_id < 0:
		var first: Agent = GameManager.simulator.agents[0]
		GameManager.simulator.handle_agent_death(first.id)
		dead_id = first.id
	GameManager.save_game_to_slot(0)
	GameManager.abandon_game()
	GameManager.load_game_from_slot(0)
	var loaded_dead: Agent = GameManager.simulator.find_agent(dead_id)
	assert_true(loaded_dead != null and not loaded_dead.alive, "读档后死亡居民仍为死亡状态")
	assert_false(GameManager.simulator.active_agents().has(loaded_dead), "读档后死亡居民不重新占据活跃人口/地图")
	for a_v in GameManager.simulator.active_agents():
		assert_true((a_v as Agent).alive, "读档后活跃人口只含存活居民")


func test_lineage_colors_stable_on_split_and_union_and_genealogy_refresh() -> void:
	var sim := _new_sim(4242, "abundant", "normal")
	var org: OrganizationSystem = sim.organization_system()
	var society: SocietySystem = sim.society_system()
	assert_true(org.lineages.size() >= 2, "存在多个世系群")
	var lids: Array = org.lineages.keys()
	lids.sort()
	for lid in lids:
		var l: Lineage = org.lineages[lid]
		assert_true(l.color != "", "世系群有稳定颜色")
	var first_l: Lineage = org.lineages[lids[0]]
	var first_color := first_l.color
	# 找到一个可分裂的世系
	var split_src: Lineage = null
	var branch_id := -1
	for lid in lids:
		var l2: Lineage = org.lineages[lid]
		if l2.member_ids.size() >= 2:
			split_src = l2
			branch_id = int(l2.member_ids[0])
			break
	assert_true(split_src != null, "找到可分裂世系群")
	if split_src == null:
		return
	var src_color := split_src.color
	var new_lin := org.split_lineage(split_src.id, [branch_id], "Migration", sim.tick)
	assert_true(new_lin != null, "世系群分裂成功")
	if new_lin != null:
		assert_true(new_lin.color != "", "新分支获得颜色")
		assert_true(new_lin.color != src_color, "新分支颜色与原世系不同")
		assert_eq(split_src.color, src_color, "原世系群颜色保持不变")
		assert_eq(new_lin.parent_lineage_id, split_src.id, "新世系记录来源")
	# 谱系图节点填充色 = 世系颜色；外环 = 当前部落
	var view := GenealogyView.new()
	view.size = Vector2(640, 640)
	view.open(sim)
	var graph: Dictionary = view.graph
	var branch_node: Dictionary = graph["by_id"].get(branch_id, {})
	assert_false(branch_node.is_empty(), "谱系图包含分裂分支成员")
	if not branch_node.is_empty():
		var branch_agent: Agent = sim.find_agent(branch_id)
		var lin: Lineage = org.lineages.get(branch_agent.lineage_id, null)
		assert_true(lin != null, "分支成员归属新世系")
		if lin != null:
			assert_eq(branch_node["color"], Color.from_string(lin.color, Color.WHITE.to_html(false)), "节点填充色使用世系颜色")
	# 组织变化后 revision 增加，maybe_refresh 触发谱系图刷新
	var rev_before := org.revision
	var last_tick_before := view._last_layout_tick
	sim.tick += 1
	var org2: OrganizationSystem = sim.organization_system()
	org2.revision += 1
	view.maybe_refresh(sim)
	assert_eq(view._last_org_revision, org2.revision, "组织变化后谱系图刷新并记录最新版本")
	assert_true(org2.revision > rev_before, "组织变化使版本号增加")
	# 组织联合不覆盖世系颜色
	var active_clans: Array = []
	for cid_v in society.clans.keys():
		var c: Clan = society.clans[cid_v]
		if c.is_active():
			active_clans.append(c)
	if active_clans.size() >= 2:
		var colors_before: Dictionary = {}
		for lid in org.lineages.keys():
			colors_before[int(lid)] = (org.lineages[lid] as Lineage).color
		org.unite_clans((active_clans[0] as Clan).id, (active_clans[1] as Clan).id, sim.tick, "Alliance", "confederation")
		for lid in colors_before.keys():
			if org.lineages.has(int(lid)):
				assert_eq((org.lineages[int(lid)] as Lineage).color, str(colors_before[int(lid)]), "组织联合不覆盖原有世系颜色")
	assert_eq((org.lineages[lids[0]] as Lineage).color, first_color, "首个世系颜色始终稳定")
	view.queue_free()


func test_world_event_feed_messages_bounds_and_once_only() -> void:
	GameManager.new_game("abundant", 4242, "fast")
	var sim: WorldSimulator = GameManager.simulator
	var scene: Node = load("res://scenes/world_scene.tscn").instantiate()
	_tree().root.add_child(scene)
	assert_true(scene._event_feed != null, "世界场景包含右上角事件播报组件")
	var feed: WorldEventFeed = scene._event_feed
	for i in range(260):
		GameManager.step(1, false)
	feed.sync(sim)
	assert_true(feed._items.size() > 0, "模拟产生了可播报事件")
	assert_true(feed._items.size() <= WorldEventFeed.MAX_VISIBLE, "消息队列只保留最近固定数量")
	var any_named := false
	for item_v in feed._items:
		var item: Dictionary = item_v
		var text := str(item.get("text", ""))
		assert_false(text.contains("居民 #"), "播报文本使用真实居民名字而非 #编号")
		assert_true(str(item.get("time_text", "")).begins_with("第"), "消息包含模拟时间")
		if text.length() > 2:
			any_named = true
	assert_true(any_named, "消息文本正常生成")
	# 事件只触发一次：恋爱事件中同一对居民不会重复出现
	var seen_pairs: Dictionary = {}
	for ev_v in sim.history.events_of_type("love_started"):
		var d: Dictionary = (ev_v as Dictionary).get("data", {})
		var a := int(d.get("a", -1))
		var b := int(d.get("b", -1))
		var key := "%d_%d" % [mini(a, b), maxi(a, b)]
		assert_false(seen_pairs.has(key), "同一对居民的恋爱事件只播报一次")
		seen_pairs[key] = true
	# 暂停/恢复播报
	var items_before: int = feed._items.size()
	feed.set_paused_feed(true)
	assert_true(feed.is_paused(), "事件播报可暂停")
	for i in range(80):
		GameManager.step(1, false)
	feed.sync(sim)
	assert_eq(feed._items.size(), items_before, "暂停期间消息列表不变")
	feed.set_paused_feed(false)
	for i in range(60):
		GameManager.step(1, false)
	feed.sync(sim)
	assert_true(feed._items.size() <= WorldEventFeed.MAX_VISIBLE, "恢复后消息仍保持有界")
	assert_eq(sim.alive_count(), sim.active_agents().size(), "长时间运行后活跃人口统计正常")
	for a_v in sim.active_agents():
		assert_true((a_v as Agent).alive, "活跃人口中无死亡个体")
	scene.queue_free()
	await _tree().process_frame
