extends TestCase
## B3 社会组织演化精简测试：世系继嗣、世系/氏族分裂、氏族形成、部落联合、吸纳、解体、叙事、确定性与存档迁移。

const TEST_ROOT := "user://test_org_saves"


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


func _new_rng(seed_value: int) -> RngService:
	var rng := RngManager.create_service(seed_value)
	for stream_name in DataManager.get_stream_names():
		rng.get_stream(str(stream_name))
	return rng


func _new_sim(seed_value: int, env_id: String, mode: String = "normal") -> WorldSimulator:
	return WorldSimulator.create_new(seed_value, env_id, _new_rng(seed_value), mode)


func _find_active_clans(society: SocietySystem, agents: Array) -> Array:
	var out: Array = []
	var ids: Array = society.clans.keys()
	ids.sort()
	for cid in ids:
		var c: Clan = society.clans[cid]
		if c.is_active() and society.clan_population(c.id, agents) > 0:
			out.append(c)
	return out


func _clan_members(sim: WorldSimulator, clan: Clan) -> Array:
	var out: Array = []
	for mid in clan.member_ids:
		var a := sim.find_agent(int(mid))
		if a != null and a.alive:
			out.append(a)
	return out


func test_lineage_descent_rules_do_not_touch_genealogy() -> void:
	var sim := _new_sim(4242, "abundant", "normal")
	var org: OrganizationSystem = sim.organization_system()
	var society: SocietySystem = sim.society_system()
	var gest: Agent = null
	var co: Agent = null
	for agent_v in sim.agents:
		var a: Agent = agent_v
		if a.alive and a.clan_id >= 0 and a.gestation_capable and a.lineage_id >= 0:
			gest = a
			break
	assert_true(gest != null, "找到有世系归属的妊娠者")
	if gest == null:
		return
	for agent_v in sim.agents:
		var a: Agent = agent_v
		if a.alive and a.id != gest.id and a.gamete_capable and a.clan_id >= 0 and a.lineage_id >= 0 and a.lineage_id != gest.lineage_id:
			co = a
			break
	assert_true(co != null, "找到与妊娠者世系不同的共同亲本")
	if co == null:
		return
	var gclan: Clan = society.clans[gest.clan_id]
	var old_rule := gclan.descent_rule
	var gen_before: Dictionary = sim.genealogy.to_dict()
	var next_id := 9000
	# 父系
	gclan.descent_rule = KinshipInstitution.DESCENT_PATRILINEAL
	var c1 := Agent.new()
	c1.id = next_id
	next_id += 1
	org.on_birth(c1, gest, co, sim.tick)
	assert_eq(c1.lineage_id, co.lineage_id, "父系继嗣：新生儿随父亲世系")
	# 母系
	gclan.descent_rule = KinshipInstitution.DESCENT_MATRILINEAL
	var c2 := Agent.new()
	c2.id = next_id
	next_id += 1
	org.on_birth(c2, gest, co, sim.tick)
	assert_eq(c2.lineage_id, gest.lineage_id, "母系继嗣：新生儿随母亲世系")
	# 双边
	gclan.descent_rule = KinshipInstitution.DESCENT_BILATERAL
	var c3 := Agent.new()
	c3.id = next_id
	next_id += 1
	org.on_birth(c3, gest, co, sim.tick)
	assert_eq(c3.lineage_id, gest.lineage_id, "双边继嗣：主归属随妊娠者")
	assert_true(c3.lineage_ids.has(gest.lineage_id) and c3.lineage_ids.has(co.lineage_id), "双边继嗣：同时保留父母双方世系关联")
	# 两可
	gclan.descent_rule = KinshipInstitution.DESCENT_AMBILINEAL
	var gl: Lineage = org.lineages.get(gest.lineage_id, null)
	var cl: Lineage = org.lineages.get(co.lineage_id, null)
	var gp := org._alive_members(gl.member_ids).size() if gl != null else 0
	var cp := org._alive_members(cl.member_ids).size() if cl != null else 0
	var expected := co.lineage_id if cp < gp else gest.lineage_id
	var c4 := Agent.new()
	c4.id = next_id
	next_id += 1
	org.on_birth(c4, gest, co, sim.tick)
	assert_eq(c4.lineage_id, expected, "两可继嗣：选择存活成员较少的父母世系")
	gclan.descent_rule = old_rule
	assert_true(sim.genealogy.to_dict() == gen_before, "世系归属计算不修改任何 Genealogy 事实")


func test_lineage_and_clan_split_preserve_history_and_marriage() -> void:
	var sim := _new_sim(4242, "abundant", "normal")
	var org: OrganizationSystem = sim.organization_system()
	var society: SocietySystem = sim.society_system()
	var clan: Clan = null
	for c_v in _find_active_clans(society, sim.agents):
		var c: Clan = c_v
		if _clan_members(sim, c).size() >= 3:
			clan = c
			break
	assert_true(clan != null, "找到成员不少于 3 的活跃氏族")
	if clan == null:
		return
	var members := _clan_members(sim, clan)
	var branch_agent: Agent = members[0]
	var rest_agent: Agent = members[1]
	# 在分裂前建立一段伴侣关系，验证分裂不会破坏婚姻关系
	if sim.genealogy.active_partnerships(branch_agent.id).is_empty() and sim.genealogy.active_partnerships(rest_agent.id).is_empty():
		sim.genealogy.add_partnership_edge(branch_agent.id, rest_agent.id, sim.tick)
	var gen_before: Dictionary = sim.genealogy.to_dict()
	var lineage_id := branch_agent.lineage_id
	assert_true(lineage_id >= 0, "成员有世系归属")
	var old_lin: Lineage = org.lineages.get(lineage_id, null)
	assert_true(old_lin != null and old_lin.member_ids.size() >= 2, "世系有足够成员可分裂")
	var new_lin := org.split_lineage(lineage_id, [branch_agent.id], "Migration", sim.tick)
	assert_true(new_lin != null, "世系群分裂成功")
	if new_lin != null:
		assert_eq(new_lin.parent_lineage_id, lineage_id, "新世系记录来源世系")
		assert_true(org.lineages.has(lineage_id), "原世系历史保留")
		assert_eq(branch_agent.lineage_id, new_lin.id, "分支成员归属新世系")
		assert_true(org.relations_of("lineage", new_lin.id).size() >= 1, "记录世系 split_from 关系")
		assert_true(sim.history.events_of_type("org_split").size() >= 1, "世系分裂写入历史")
	var new_clan := org.split_clan(clan.id, [rest_agent.id], "ResourceConflict", sim.tick)
	assert_true(new_clan != null, "氏族分裂成功")
	if new_clan != null:
		assert_eq(new_clan.parent_org_id, clan.id, "新氏族记录原氏族 ID")
		assert_eq(new_clan.tribe_id, -1, "分裂出的新氏族初始为独立组织")
		assert_true(society.clans.has(clan.id) and clan.is_active(), "原氏族历史保留且继续存在")
		assert_eq(rest_agent.clan_id, new_clan.id, "分支成员归属新氏族")
		assert_false(clan.member_ids.has(rest_agent.id), "原氏族不再包含分支成员")
		assert_true(org.relations_of("clan", new_clan.id).size() >= 1, "记录氏族 split_from 关系")
		assert_true(org.org_history("clan", clan.id).size() >= 1, "原氏族可查询组织历史")
	assert_true(sim.genealogy.to_dict() == gen_before, "组织分裂不修改任何婚姻与亲属事实")


func test_clan_formation_from_lineage() -> void:
	var sim := _new_sim(4242, "abundant", "normal")
	var org: OrganizationSystem = sim.organization_system()
	var society: SocietySystem = sim.society_system()
	var free_ids: Array[int] = []
	var free_agents: Array = []
	for agent_v in sim.agents:
		var a: Agent = agent_v
		if a.alive and a.age >= 16.0 and a.clan_id >= 0 and not free_ids.has(a.id):
			free_ids.append(a.id)
			free_agents.append(a)
		if free_ids.size() >= 4:
			break
	assert_eq(free_ids.size(), 4, "找到 4 名成年居民用于组建新世系")
	if free_ids.size() < 4:
		return
	for a_v in free_agents:
		var a: Agent = a_v
		society.set_agent_clans(a, [])
	var l := Lineage.new()
	l.id = org.next_lineage_id
	org.next_lineage_id += 1
	l.name = "测试世系"
	l.founding_ancestor_id = free_ids[0]
	l.member_ids = free_ids.duplicate()
	l.identity_strength = 0.6
	l.status = Lineage.STATUS_ACTIVE
	org.lineages[l.id] = l
	for a_v in free_agents:
		var a: Agent = a_v
		a.lineage_id = l.id
		a.lineage_ids = [l.id]
	var before := society.clans.size()
	org.update(20)
	assert_eq(society.clans.size(), before + 1, "达到规模的世系群形成新氏族")
	var new_clan: Clan = null
	for cid_v in society.clans.keys():
		var c: Clan = society.clans[cid_v]
		if c.constituent_lineages.has(l.id):
			new_clan = c
			break
	assert_true(new_clan != null, "新氏族记录其组成世系")
	if new_clan != null:
		for a_v in free_agents:
			assert_eq((a_v as Agent).clan_id, new_clan.id, "世系成员归属新氏族")
		assert_true(org.relations_of("clan", new_clan.id).size() >= 1, "记录氏族 descended_from 世系关系")
		assert_true(sim.history.events_of_type("clan_formed").size() >= 1, "氏族形成写入历史")


func test_union_absorption_dissolution_and_narrative() -> void:
	var sim := _new_sim(4242, "abundant", "normal")
	var org: OrganizationSystem = sim.organization_system()
	var society: SocietySystem = sim.society_system()
	var active := _find_active_clans(society, sim.agents)
	assert_true(active.size() >= 2, "存在至少两个活跃氏族")
	if active.size() < 2:
		return
	var a: Clan = active[0]
	var b: Clan = active[1]
	for c_v in active:
		var c: Clan = c_v
		if c.id != a.id and c.tribe_id != a.tribe_id:
			b = c
			break
	var gen_before: Dictionary = sim.genealogy.to_dict()
	var t := org.unite_clans(a.id, b.id, sim.tick, "Alliance", "confederation")
	assert_true(t != null, "两个氏族联合形成部落")
	if t != null:
		assert_true(t.clan_ids.has(a.id) and t.clan_ids.has(b.id), "部落包含联合的氏族")
		assert_eq(a.tribe_id, t.id, "氏族 A 归入新部落")
		assert_eq(b.tribe_id, t.id, "氏族 B 归入新部落")
		assert_true(t.ancestor_narrative != "", "部落形成共同祖先叙事")
		assert_true(org.narratives.has(t.ancestor_narrative_id), "叙事对象已保存")
		assert_true(org.relations_of("tribe", t.id).size() >= 1, "记录 tribe merged_from 关系")
		assert_true(sim.history.events_of_type("tribe_formed").size() + sim.history.events_of_type("org_merged").size() + sim.history.events_of_type("tribe_expanded").size() >= 1, "部落形成/合并写入历史")
		assert_true(sim.history.events_of_type("ancestor_narrative_created").size() >= 1, "共同祖先叙事写入历史")
		assert_true(sim.genealogy.to_dict() == gen_before, "部落联合不修改 Genealogy（不要求共同生物祖先）")
		# 外来成员吸纳
		var outsider: Agent = null
		for agent_v in sim.agents:
			var x: Agent = agent_v
			if x.alive and x.clan_id != a.id and x.clan_id != b.id:
				outsider = x
				break
		assert_true(outsider != null, "找到氏族外成员")
		if outsider != null:
			society.set_agent_clans(outsider, [])
			var moved := org.absorb_agents(a.id, [outsider.id], sim.tick, "Marriage")
			assert_eq(moved, 1, "外来成员被吸纳")
			assert_eq(outsider.clan_id, a.id, "被吸纳者获得新氏族成员资格")
			assert_true(a.member_ids.has(outsider.id), "氏族成员名单包含被吸纳者")
		# 解体：保留历史与成员有效归属
		var temp := society.create_clan("临时氏族", -1, society.default_institution_id, -1, sim.tick)
		assert_true(temp != null, "创建临时氏族")
		var subject: Agent = null
		for agent_v in sim.agents:
			var x: Agent = agent_v
			if not x.alive or x.clan_id < 0:
				continue
			if outsider != null and x.id == outsider.id:
				continue
			subject = x
			break
		assert_true(subject != null, "找到用于解体的成员")
		if temp != null and subject != null:
			society.set_agent_clan(subject, temp.id)
			assert_true(org.force_dissolve_clan(temp.id, "Decline", sim.tick), "强制解体氏族成功")
			assert_eq(temp.status, "dissolved", "解体氏族状态为 dissolved")
			assert_true(temp.dissolved_tick >= 0, "记录解体 tick")
			assert_true(society.clans.has(temp.id), "历史组织不被删除")
			assert_true(subject.clan_id >= 0 and society.clans.has(subject.clan_id) and (society.clans[subject.clan_id] as Clan).is_active(), "解体后成员仍有有效归属")
			assert_true(sim.history.events_of_type("org_dissolved").size() >= 1, "解体写入历史")
		# 部落解体
		assert_true(org.force_dissolve_tribe(t.id, "Conflict", sim.tick), "强制解体部落成功")
		assert_eq(t.status, "dissolved", "部落状态为 dissolved")
		assert_eq(a.tribe_id, -1, "部落解体后氏族回到独立状态")
		assert_true(sim.genealogy.to_dict() == gen_before, "解体与联合全程不篡改 Genealogy")
	# 玩家命令：调整继嗣/婚姻规则、指定共同祖先叙事
	var cmd_rule: Dictionary = sim.execute_command({"action": "set_organization_rule", "org_type": "clan", "org_id": a.id, "rule": "descent_rule", "value": "patrilineal"})
	assert_true(cmd_rule.get("ok", false), "玩家命令可调整氏族继嗣规则")
	assert_eq(a.descent_rule, "patrilineal", "继嗣规则已更新")
	var cmd_m: Dictionary = sim.execute_command({"action": "set_organization_rule", "org_type": "clan", "org_id": a.id, "rule": "marriage_rule", "value": "clan_exogamy"})
	assert_true(cmd_m.get("ok", false), "玩家命令可调整氏族婚姻规则")
	assert_eq(a.marriage_rule_override, "clan_exogamy", "婚姻规则覆盖已设置")
	var cmd_n: Dictionary = sim.execute_command({"action": "set_ancestor_narrative", "org_type": "clan", "org_id": a.id, "ancestor_agent_id": a.founding_ancestor_id, "narrative": "共同尊奉的象征先祖"})
	assert_true(cmd_n.get("ok", false), "玩家命令可指定共同祖先叙事")
	assert_true(sim.history.events_of_source(WorldHistory.SOURCE_PLAYER).size() >= 3, "玩家组织干预记录在历史中")


func test_organization_determinism_consistency_and_save_migration() -> void:
	var a := _new_sim(777, "abundant", "fast")
	var b := _new_sim(777, "abundant", "fast")
	for i in range(160):
		a.step()
		b.step()
	assert_true(a.to_dict() == b.to_dict(), "同一种子组织演化结果完全一致")
	var org: OrganizationSystem = a.organization_system()
	var society: SocietySystem = a.society_system()
	assert_true(org.lineages.size() > 0, "存在世系群")
	for cid_v in society.clans.keys():
		var c: Clan = society.clans[cid_v]
		var seen: Dictionary = {}
		for mid in c.member_ids:
			assert_false(seen.has(int(mid)), "氏族成员名单无重复")
			seen[int(mid)] = true
	for lid_v in org.lineages.keys():
		var l: Lineage = org.lineages[lid_v]
		var seen_l: Dictionary = {}
		for mid in l.member_ids:
			assert_false(seen_l.has(int(mid)), "世系成员名单无重复")
			seen_l[int(mid)] = true
	GameManager.new_game("abundant", 777, "fast")
	for i in range(120):
		GameManager.step(1, false)
	assert_true(GameManager.save_game_to_slot(0).get("ok", false), "保存含组织演化的世界")
	var snapshot: Dictionary = GameManager.simulator.to_dict()
	GameManager.abandon_game()
	var loaded: Dictionary = GameManager.load_game_from_slot(0)
	assert_true(loaded.get("ok", false), "读取含组织演化的世界")
	assert_true(GameManager.simulator.to_dict() == snapshot, "世系、组织关系与历史随存档完整恢复")
	# 构造 v12 旧档：无 organizations、无 lineage 字段
	GameManager.save_game_to_slot(0)
	var path := SaveManager.slot_path(0)
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	assert_true(data is Dictionary, "存档可解析")
	var envelope: Dictionary = data
	envelope["save_version"] = 12
	var world: Dictionary = envelope["state"]["world"]
	world.erase("organizations")
	for entry in world["agents"]:
		(entry as Dictionary).erase("lineage_id")
		(entry as Dictionary).erase("lineage_ids")
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(JSON.stringify(envelope))
	file.close()
	var loaded_old: Dictionary = SaveManager.load_game(0)
	assert_true(loaded_old.get("ok", false), "v12 存档可升级读取：%s" % str(loaded_old.get("error", "")))
	assert_eq(int(loaded_old.get("migrated_from", -1)), 12, "记录迁移来源版本 v12")
	var result: Dictionary = GameManager.load_game_from_slot(0)
	assert_true(result.get("ok", false), "v12 存档可进入模拟")
	assert_true(GameManager.simulator.organization_system().lineages.size() > 0, "v12 迁移后按现有氏族初始化世系群")
	assert_true(GameManager.step(10).get("ok", false), "v12 迁移后的世界可继续演化")
