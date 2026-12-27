extends TestCase
## B8 精简测试：自然稳定解锁、玩家干预不解锁、去重、成就永久保留与存档、通知队列。


func before_each() -> void:
	GameManager.abandon_game()


func after_each() -> void:
	GameManager.abandon_game()


func _tree() -> SceneTree:
	return Engine.get_main_loop() as SceneTree


func _free_node(node: Node) -> void:
	if node != null and is_instance_valid(node):
		var parent := node.get_parent()
		if parent != null:
			parent.remove_child(node)
		node.free()


func _new_rng(seed_value: int) -> RngService:
	var rng := RngManager.create_service(seed_value)
	for stream_name in DataManager.get_stream_names():
		rng.get_stream(str(stream_name))
	return rng


func _new_sim(seed_value: int = 20261226, env_id: String = "abundant") -> WorldSimulator:
	return WorldSimulator.create_new(seed_value, env_id, _new_rng(seed_value))


func test_natural_stable_institution_unlocks_achievement() -> void:
	var sim := _new_sim()
	var org: OrganizationSystem = sim.organization_system()
	var ach: AchievementSystem = sim.achievement_system()
	assert_true(org.apply_natural_institution_change(1, "clan_exogamy_polygamy", 0), "自然演化路径改变氏族制度")
	ach.update(20)
	assert_false(ach.is_unlocked("marriage_clan_exogamy"), "首次出现只记录候选，不立即解锁")
	ach.update(40)
	assert_false(ach.is_unlocked("marriage_clan_exogamy"), "连续满足两次仍未解锁")
	ach.update(60)
	assert_true(ach.is_unlocked("marriage_clan_exogamy"), "连续稳定三次后解锁氏族外婚")
	assert_true(ach.is_unlocked("descent_patrilineal"), "同一自然演化同时解锁父系继嗣")
	assert_true(ach.is_unlocked("residence_virilocal"), "同一自然演化同时解锁从夫居")
	assert_true(ach.is_unlocked("marriage_polygamy"), "同一自然演化同时解锁多配偶制度")
	var rec := ach.record_of("marriage_clan_exogamy")
	assert_eq(int(rec.get("organization_id", -1)), 1, "记录首次发现组织")
	assert_eq(int(rec.get("unlock_tick", -1)), 60, "记录解锁时间 tick")
	assert_eq(str(rec.get("source", "")), "natural_evolution", "记录发现来源为自然演化")
	assert_true(int(rec.get("discovery_event_id", -1)) > 0, "记录关联的历史事件 id")
	assert_true((rec.get("snapshot", {}) as Dictionary).has("marriage_rule"), "保存首次发现时制度快照")
	assert_true(ach.take_pending_notifications().size() >= 1, "解锁后产生待展示通知")


func test_player_intervention_does_not_unlock_natural_achievements() -> void:
	var sim := _new_sim()
	var ach: AchievementSystem = sim.achievement_system()
	assert_true(sim.execute_command({"action": "set_clan_institution", "clan_id": 1, "institution_id": "clan_exogamy_polygamy"}).get("ok", false), "玩家手动更换氏族制度")
	assert_true(sim.execute_command({"action": "set_organization_rule", "org_type": "clan", "org_id": 1, "rule": "descent_rule", "value": "matrilineal"}).get("ok", false), "玩家手动修改继嗣规则")
	ach.update(20)
	ach.update(40)
	ach.update(60)
	ach.update(80)
	assert_false(ach.is_unlocked("marriage_clan_exogamy"), "玩家修改制度不解锁外婚成就")
	assert_false(ach.is_unlocked("descent_patrilineal"), "玩家修改制度不解锁父系继嗣成就")
	assert_false(ach.is_unlocked("descent_matrilineal"), "玩家修改继嗣规则不解锁母系继嗣成就")
	assert_false(ach.is_unlocked("residence_virilocal"), "玩家修改制度不解锁居住成就")
	assert_eq(ach.unlocked_count(), 0, "纯玩家干预不产生自然发现成就")
	# 玩家强制安排的婚姻也不计入自然婚姻联盟
	var clan1: Clan = sim.society_system().clans[1]
	var ids: Array = []
	for mid in clan1.member_ids:
		var a := sim.find_agent(int(mid))
		if a != null and a.alive:
			ids.append(a.id)
	if ids.size() >= 2:
		var cmd_res := sim.execute_command({"action": "arrange_marriage_residence", "a": int(ids[0]), "b": int(ids[1]), "mode": "dual"})
		assert_false(cmd_res.get("ok", false), "非同氏族有效伴侣的强制居住安排被拒绝")


func test_same_achievement_unlocks_once_and_tracks_adopters() -> void:
	var sim := _new_sim()
	var org: OrganizationSystem = sim.organization_system()
	var ach: AchievementSystem = sim.achievement_system()
	assert_true(org.apply_natural_institution_change(1, "clan_exogamy_polygamy", 0), "氏族 1 自然演化")
	ach.update(20)
	ach.update(40)
	ach.update(60)
	var count_after_first := ach.unlocked_count()
	var first_rec := ach.record_of("marriage_clan_exogamy")
	ach.clear_pending_notifications()
	assert_true(org.apply_natural_institution_change(2, "clan_exogamy_polygamy", 60), "氏族 2 也自然演化到同一制度")
	ach.update(80)
	ach.update(100)
	ach.update(120)
	assert_eq(ach.unlocked_count(), count_after_first, "同一成就不会重复解锁")
	assert_eq(ach.record_of("marriage_clan_exogamy"), first_rec, "首次发现记录保持不变")
	for rec_v in ach.take_pending_notifications():
		assert_ne(str((rec_v as Dictionary).get("achievement_id", "")), "marriage_clan_exogamy", "重复采用不重复弹窗")
	var adopters := ach.current_adopters("marriage_clan_exogamy", sim)
	assert_true(adopters.has("赤鹿氏族") and adopters.has("青鹭氏族"), "详情可列出当前采用该制度的其他氏族")
	var detail := ach.build_detail_text("marriage_clan_exogamy", sim)
	assert_true(detail.contains("氏族外婚"), "详情包含成就名称")
	assert_true(detail.contains("当前仍采用该制度的组织"), "详情展示当前采用组织")
	assert_true(detail.contains("赤鹿氏族") and detail.contains("青鹭氏族"), "详情包含两个采用氏族名称")


func test_unlocked_achievement_persists_after_disappearance_and_save_load() -> void:
	var sim := _new_sim()
	var org: OrganizationSystem = sim.organization_system()
	var ach: AchievementSystem = sim.achievement_system()
	assert_true(org.apply_natural_institution_change(1, "clan_exogamy_polygamy", 0), "自然演化解锁前置")
	ach.update(20)
	ach.update(40)
	ach.update(60)
	assert_true(ach.is_unlocked("marriage_clan_exogamy"), "成就已解锁")
	var rec_before := ach.record_of("marriage_clan_exogamy").duplicate(true)
	var unlocked_before := ach.unlocked_count()
	# 制度后来改变，成就仍保留
	assert_true(org.apply_natural_institution_change(1, "default", 60), "氏族 1 后来改为默认制度")
	ach.update(80)
	ach.update(100)
	assert_true(ach.is_unlocked("marriage_clan_exogamy"), "制度消失后已解锁成就仍然保留")
	assert_eq(ach.unlocked_count(), unlocked_before, "已解锁成就数量不减少")
	# 存档读档
	assert_eq(SaveManager.CURRENT_SAVE_VERSION, 14, "存档版本提升到 v14")
	var data := sim.to_dict()
	assert_true(data.has("achievements"), "世界存档包含成就数据")
	var loaded := WorldSimulator.from_dict(data, _new_rng(20261226))
	var ach2: AchievementSystem = loaded.achievement_system()
	assert_true(ach2.is_unlocked("marriage_clan_exogamy"), "读档后成就仍然解锁")
	assert_eq(ach2.record_of("marriage_clan_exogamy"), rec_before, "读档后首次发现记录与快照一致")
	assert_eq(ach2.unlocked_count(), unlocked_before, "读档后已解锁数量一致")
	assert_true(ach2.take_pending_notifications().is_empty(), "读档不重复弹出旧成就通知")
	# 旧存档没有 achievements 字段时初始化为空，不反推历史解锁
	var old_data := data.duplicate(true)
	old_data.erase("achievements")
	var loaded_old := WorldSimulator.from_dict(old_data, _new_rng(20261226))
	assert_eq(loaded_old.achievement_system().unlocked_count(), 0, "旧存档成就初始化为空")
	# v13 → v14 迁移补空 achievements
	var env := {"format": SaveManager.SAVE_FORMAT, "save_version": 13, "state": {"world": {"map": {}}, "year": 0, "environment_id": "abundant", "seed_value": 1}}
	var migrated := SaveManager.migrate_envelope(env)
	assert_true(migrated.get("ok", false), "v13 存档可迁移到 v14")
	if migrated.get("ok", false):
		var w: Dictionary = (migrated["data"] as Dictionary)["state"]["world"]
		assert_true(w.has("achievements") and (w["achievements"] as Dictionary).is_empty(), "迁移后补空成就数据")


func test_notification_queue_order_cap_and_detail() -> void:
	var sim := _new_sim()
	var org: OrganizationSystem = sim.organization_system()
	var ach: AchievementSystem = sim.achievement_system()
	assert_true(org.apply_natural_institution_change(1, "clan_exogamy_polygamy", 0), "自然演化产生多个成就")
	ach.update(20)
	ach.update(40)
	ach.update(60)
	var notif := AchievementNotification.new()
	_tree().root.add_child(notif)
	notif.bind(sim)
	notif.sync(sim)
	assert_true(notif.is_showing(), "同步后显示第一条成就通知")
	assert_eq(ach.take_pending_notifications().size(), 0, "待展示通知被拉取清空")
	var first := notif.current_record()
	assert_false(first.is_empty(), "当前通知包含成就记录")
	assert_true(notif.queue_size() <= AchievementNotification.MAX_QUEUE, "通知队列不超过上限")
	# 队列上限
	for i in range(10):
		notif.enqueue({"achievement_id": "extra_%d" % i, "title": "测试成就%d" % i, "summary": "测试", "organization_name": "测试氏族", "unlock_year": 1})
	assert_true(notif.queue_size() <= AchievementNotification.MAX_QUEUE, "大量通知进入队列时受上限限制")
	# 点击详情
	notif.open_detail(str(first.get("achievement_id", "")))
	assert_true(notif._detail_panel.visible, "点击通知打开详细介绍面板")
	assert_true(notif.detail_text().contains(str(first.get("title", ""))), "详情文本包含成就名称")
	assert_true(notif.detail_text().contains("本世界的发现"), "详情文本包含本世界发现背景")
	notif.close_detail()
	assert_false(notif._detail_panel.visible, "详情面板可关闭")
	# 依次展示：推进动画直到第一条结束
	var before_id := str(first.get("achievement_id", ""))
	notif.advance(0.4)
	notif.advance(6.2)
	notif.advance(0.6)
	var next := notif.current_record()
	assert_true(notif.is_showing(), "第一条通知结束后自动展示下一条")
	assert_ne(str(next.get("achievement_id", "")), before_id, "队列依次展示不同成就")
	_free_node(notif)
