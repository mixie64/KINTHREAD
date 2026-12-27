extends TestCase
## P1-2A 测试：谱系图数据结构与查询（人工四代谱系）、DAG 与写入约束、照料关系生命周期、
## WorldHistory 事件、Agent 基础字段与年龄推导、确定性与存档续跑。


func _new_rng(seed_value: int) -> RngService:
	var rng := RngManager.create_service(seed_value)
	for stream_name in DataManager.get_stream_names():
		rng.get_stream(str(stream_name))
	return rng


func _new_sim(seed_value: int, env_id: String) -> WorldSimulator:
	return WorldSimulator.create_new(seed_value, env_id, _new_rng(seed_value))


## 构造人工谱系：
##   1&2 伴侣 -> 子女 3、4
##   3&5 伴侣 -> 子女 6、7；后 3&5 关系结束，5&12 结为新伴侣 -> 子女 13（6/7 的同母异父兄弟姐妹）
##   4&8 伴侣 -> 子女 9（跨家族联姻）；9 另有社会父母 5（继亲，生物+社会亲子并存）
##   6&10 伴侣 -> 子女 11（第四代）
##   4&8 收养 14（仅有社会父母，无生物父母记录）
##   照料：3->6、5->6、3->7 的 childcare；后续 6->3 的 eldercare
func _build_synthetic_genealogy() -> Genealogy:
	var g := Genealogy.new()
	for id in range(1, 15):
		g.register_node(id, true)
	# 第一代
	g.add_partnership_edge(1, 2, 0)
	g.add_parent_edge(1, 3, true, 0)
	g.add_parent_edge(2, 3, true, 0)
	g.add_parent_edge(1, 4, true, 0)
	g.add_parent_edge(2, 4, true, 0)
	# 第二代：3 & 5
	g.add_partnership_edge(3, 5, 0)
	g.add_parent_edge(3, 6, true, 0)
	g.add_parent_edge(5, 6, true, 0)
	g.add_parent_edge(3, 7, true, 0)
	g.add_parent_edge(5, 7, true, 0)
	# 第二代：4 & 8（跨家族）
	g.add_partnership_edge(4, 8, 0)
	g.add_parent_edge(4, 9, true, 0)
	g.add_parent_edge(8, 9, true, 0)
	# 9 的社会父母 5（继亲，与生物父母并存）
	g.add_parent_edge(5, 9, false, 0, "step")
	# 收养 14
	g.add_parent_edge(4, 14, false, 0, "adoption")
	g.add_parent_edge(8, 14, false, 0, "adoption")
	# 第三代：6 & 10 -> 11（第四代）
	g.add_partnership_edge(6, 10, 0)
	g.add_parent_edge(6, 11, true, 0)
	g.add_parent_edge(10, 11, true, 0)
	# 伴侣关系变化：3 & 5 结束，5 & 12 新伴侣 -> 13
	for e in g.partnership_edges(3):
		if int(e["until_tick"]) < 0:
			g.end_partnership_edge(int(e["id"]), 1, "dissolved")
	g.add_partnership_edge(5, 12, 2)
	g.add_parent_edge(5, 13, true, 2)
	g.add_parent_edge(12, 13, true, 2)
	# 照料关系（多对多）
	g.add_care_edge(3, 6, Genealogy.CARE_CHILDCARE, 0)
	g.add_care_edge(5, 6, Genealogy.CARE_CHILDCARE, 0)
	g.add_care_edge(3, 7, Genealogy.CARE_CHILDCARE, 0)
	g.add_care_edge(6, 3, Genealogy.CARE_ELDERCARE, 100)
	return g


func test_synthetic_four_generation_genealogy_queries() -> void:
	var g := _build_synthetic_genealogy()
	# 父母：生物 / 社会 / 合并
	assert_eq(g.biological_parents(3), [1, 2], "生物父母")
	assert_eq(g.social_parents(3), [], "无社会父母")
	assert_eq(g.parents(3), [1, 2], "合并父母")
	assert_eq(g.biological_parents(14), [], "收养儿无生物父母记录")
	assert_eq(g.social_parents(14), [4, 8], "收养儿的社会父母")
	assert_eq(g.parents(14), [4, 8], "收养儿合并父母")
	assert_eq(g.biological_parents(9), [4, 8], "9 的生物父母")
	assert_eq(g.social_parents(9), [5], "9 的社会父母（继亲）")
	assert_eq(g.parents(9), [4, 5, 8], "9 的生物与社会父母并存")
	# 子女
	assert_eq(g.children(1), [3, 4], "1 的子女")
	assert_eq(g.children(4, false), [9], "4 仅生物子女")
	assert_eq(g.children(4, true), [9, 14], "4 的生物与社会子女")
	assert_eq(g.children(5, false), [6, 7, 13], "5 仅生物子女")
	assert_eq(g.children(5, true), [6, 7, 9, 13], "5 含社会子女")
	# 兄弟姐妹（派生）
	assert_eq(g.siblings(3, "any"), [4], "3 的兄弟姐妹")
	assert_eq(g.siblings(3, "full"), [4], "3 的全同胞")
	assert_eq(g.siblings(3, "half"), [], "3 无半同胞")
	assert_eq(g.siblings(6, "full"), [7], "6 的全同胞")
	assert_eq(g.siblings(6, "half"), [13], "6 的同母异父半同胞")
	assert_eq(g.siblings(6, "any"), [7, 13], "6 的全部兄弟姐妹")
	assert_eq(g.siblings(13, "full"), [], "13 无全同胞")
	assert_eq(g.siblings(13, "half"), [6, 7], "13 的半同胞")
	assert_eq(g.siblings(14, "social"), [9], "14 通过社会父母形成的兄弟姐妹")
	assert_eq(g.siblings(14, "any"), [9], "14 的全部兄弟姐妹")
	assert_eq(g.siblings(14, "full"), [], "14 无生物全同胞")
	# 祖父母 / 祖先 / 后代
	assert_eq(g.grandparents(6), [1, 2], "6 的祖父母")
	assert_eq(g.grandparents(11), [3, 5], "11 的祖父母")
	assert_eq(g.ancestors(11), [1, 2, 3, 5, 6, 10], "11 的全部祖先")
	assert_eq(g.ancestors(11, -1, true), [1, 2, 3, 5, 6, 10], "11 仅生物祖先")
	assert_eq(g.ancestors(9, -1, true), [1, 2, 4, 8], "9 仅生物祖先（不含继亲 5）")
	assert_eq(g.ancestors(9), [1, 2, 4, 5, 8], "9 全部祖先（含社会父母 5）")
	assert_eq(g.descendants(1), [3, 4, 6, 7, 9, 11, 14], "1 的全部后代（含社会后代 14，不含 5 的其他子女 13）")
	assert_eq(g.descendants(1, -1, true), [3, 4, 6, 7, 9, 11], "1 仅生物后代（排除收养的 14）")
	assert_eq(g.descendants(1, 1), [3, 4], "1 的一代后代")
	assert_eq(g.descendants(1, 2), [3, 4, 6, 7, 9, 14], "1 的两代后代")
	assert_eq(g.descendants(1, 3), [3, 4, 6, 7, 9, 11, 14], "1 的三代后代包含第四代 11")
	assert_eq(g.descendants_of(1), [3, 4, 6, 7, 9, 11, 14], "descendants_of 为纯后代查询（不含创始人）")
	assert_eq(g.descendants_of(1, true), [3, 4, 6, 7, 9, 11], "descendants_of 仅生物后代")
	assert_false(g.descendants_of(1).has(1), "descendants_of 不包含创始人本身")
	assert_eq(g.common_ancestors(6, 13), [5], "6 与 13 的共同祖先")
	assert_eq(g.common_ancestors(11, 13), [5], "11 与 13 的共同祖先")
	assert_true(g.is_ancestor(1, 11), "1 是 11 的祖先")
	assert_false(g.is_ancestor(11, 1), "11 不是 1 的祖先")
	assert_false(g.is_ancestor(1, 1), "严格祖先不含自身")
	assert_true(g.is_descendant(11, 1), "11 是 1 的后代")
	assert_true(g.is_ancestor(4, 14), "社会亲子同样构成祖先关系")
	# 伴侣关系与历史
	assert_eq(g.active_partnerships(1), [2], "1 的活跃伴侣")
	assert_eq(g.partnerships(3, true), [5], "3 的伴侣（含已结束）")
	assert_eq(g.active_partnerships(3), [], "3 当前没有活跃伴侣")
	assert_eq(g.partnerships(5, true), [3, 12], "5 的伴侣历史")
	assert_eq(g.partnerships(5), [12], "5 的当前伴侣")
	assert_eq(g.active_partnerships(5), [12], "5 当前活跃伴侣")
	assert_false(g.has_active_partnership(3), "3 没有活跃伴侣")
	assert_true(g.has_active_partnership(5), "5 有活跃伴侣")
	var ended_edge: Dictionary = {}
	for e in g.partnership_edges(3):
		if int(e["b"]) == 5 or int(e["a"]) == 5:
			ended_edge = e
	assert_eq(int(ended_edge.get("until_tick", -1)), 1, "已结束伴侣边记录结束 tick")
	assert_eq(str(ended_edge.get("end_reason", "")), "dissolved", "已结束伴侣边记录结束原因")
	# 通用关系路径（不承担称谓判定）
	var p6_13 := g.relationship_path(6, 13)
	assert_true(p6_13["found"], "6 与 13 存在关系路径")
	assert_eq(int(p6_13["distance"]), 2, "6 与 13 路径长度 2")
	assert_eq(p6_13["path"], [6, 5, 13], "6 与 13 路径经过母亲 5")
	assert_eq(p6_13["steps"], ["parent", "child"], "6 与 13 路径步骤")
	var p11_1 := g.relationship_path(11, 1)
	assert_eq(p11_1["path"], [11, 6, 3, 1], "11 到 1 的祖先路径")
	assert_eq(p11_1["steps"], ["parent", "parent", "parent"], "11 到 1 的路径步骤")
	var p1_8 := g.relationship_path(1, 8)
	assert_eq(p1_8["path"], [1, 4, 8], "1 到 8 经 4 的姻亲路径")
	assert_eq(p1_8["steps"], ["child", "partnership"], "1 到 8 的步骤含伴侣边")
	var p9_14 := g.relationship_path(9, 14)
	assert_eq(p9_14["path"], [9, 4, 14], "9 与 14 经共同社会父母 4 相连")
	assert_eq(p9_14["steps"], ["parent", "child"], "9 与 14 的步骤")
	var p3_5 := g.relationship_path(3, 5)
	assert_eq(p3_5["distance"], 1, "3 与 5 直接伴侣边")
	assert_eq(p3_5["steps"], ["partnership"], "3 与 5 为伴侣边")
	assert_true(g.related(11, 13, 3), "11 与 13 在 3 步内相关")
	assert_false(g.related(11, 13, 2), "11 与 13 超过 2 步")
	assert_false(g.related(11, 99), "未知节点不相关")
	assert_false(bool(g.relationship_path(99, 1)["found"]), "未知节点关系路径不可达")
	# 亲属网络
	assert_eq(g.kin_of(11, 2), [3, 5, 6, 10], "11 两步内亲属网络")
	var kin3 := g.kin_of(11, 3)
	assert_true(kin3.has(1) and kin3.has(13) and kin3.has(12), "11 三步内亲属网络扩展到祖辈与姑姨")
	assert_false(kin3.has(14), "14 在四步之外")
	# 近亲判定
	assert_true(g.is_close_kin(6, 13, 1), "同母半同胞属于近亲")
	assert_true(g.is_close_kin(6, 11, 1), "亲子属于近亲")
	assert_true(g.is_close_kin(11, 10, 1), "亲子属于近亲（父）")
	assert_true(g.is_close_kin(3, 11, 2), "祖孙在 2 代内属于近亲")
	assert_false(g.is_close_kin(1, 11, 2), "曾祖孙超出 2 代")
	assert_true(g.is_close_kin(1, 11, 3), "曾祖孙在 3 代内")
	assert_true(g.is_close_kin(9, 14, 1), "通过社会父母形成的兄弟姐妹属于近亲")
	assert_true(g.is_close_kin(11, 13, 2), "11 的祖辈 5 是 13 的父母：2 代内近亲")
	assert_false(g.is_close_kin(11, 8, 2), "无共同祖先与直系关系的两人不是近亲")
	# 照料关系
	assert_eq(g.caregivers(6), [3, 5], "6 有多名活跃照料者")
	assert_eq(g.dependents(3), [6, 7], "3 同时照料多个孩子")
	assert_true(g.has_active_dependents(3), "3 有活跃被照料者")
	assert_eq(g.caregivers(3), [6], "3 有 eldercare 照料者")
	assert_eq(g.dependents(6, true), [3], "6 的活跃被照料者（eldercare）")
	# 照料关系生命周期：幼童成年结束 childcare，但亲子边保留
	var ended_childcare := g.end_care_edges_by_caregiver(3, Genealogy.CARE_CHILDCARE, 150, "grown")
	assert_eq(ended_childcare, 2, "结束 3 的两条 childcare 边")
	assert_eq(g.dependents(3), [], "3 不再有活跃 childcare 对象")
	assert_eq(g.caregivers(6), [5], "6 仍有一名活跃照料者")
	assert_eq(g.caregivers(7), [], "7 的照料关系已结束")
	assert_eq(g.parents(6), [3, 5], "照料关系结束后亲子边仍保留")
	assert_eq(g.caregivers(6, false), [3, 5], "含历史照料查询仍可追溯")
	var ended_5 := g.end_care_edges_for_dependent(6, Genealogy.CARE_CHILDCARE, 151, "grown")
	assert_eq(ended_5, 1, "结束 5->6 的 childcare 边")
	assert_eq(g.caregivers(6), [], "6 不再有活跃照料者")
	var ended_of := g.end_care_edges_of(3, 152, "death")
	assert_eq(ended_of, 1, "结束 3 相关的剩余活跃照料边（6->3 eldercare）")
	assert_eq(g.dependents(6), [], "6 的活跃被照料者清空")
	assert_eq(g.caregivers(3, false), [6], "历史照料关系保留")
	# 序列化：JSON 往返后数据与查询一致
	var parsed: Variant = JSON.parse_string(JSON.stringify(g.to_dict()))
	assert_true(parsed is Dictionary, "谱系可序列化为 JSON")
	var restored := Genealogy.new()
	restored.from_dict(parsed)
	assert_true(restored.to_dict() == g.to_dict(), "谱系 JSON 往返逐字段一致")
	assert_eq(restored.ancestors(11), g.ancestors(11), "还原后祖先查询一致")
	assert_eq(restored.descendants(1), g.descendants(1), "还原后后代查询一致")
	assert_eq(restored.siblings(6, "any"), g.siblings(6, "any"), "还原后兄弟姐妹查询一致")
	assert_eq(restored.relationship_path(11, 13)["path"], g.relationship_path(11, 13)["path"], "还原后关系路径一致")
	assert_eq(restored.active_partnerships(5), [12], "还原后伴侣查询一致")
	assert_eq(restored.partnerships(3, true), [5], "还原后伴侣历史一致")
	assert_eq(restored.caregivers(3, false), [6], "还原后照料历史一致")
	assert_true(restored.is_alive(3), "还原后节点存活状态正确")


func test_genealogy_write_constraints() -> void:
	var g := Genealogy.new()
	for id in range(1, 7):
		g.register_node(id, true)
	g.register_node(7, false)
	# 自我亲子
	assert_eq(g.add_parent_edge(1, 1, true, 0), -1, "禁止把自己作为自己的孩子")
	assert_eq(g.last_error, "self_parent", "记录失败原因 self_parent")
	# 未知节点
	assert_eq(g.add_parent_edge(1, 99, true, 0), -1, "未知节点不能建立亲子边")
	assert_eq(g.last_error, "unknown_node", "记录失败原因 unknown_node")
	# 死亡节点不能作为新亲子边的端点
	assert_eq(g.add_parent_edge(7, 1, true, 0), -1, "死亡居民不能成为父母")
	assert_eq(g.last_error, "dead_parent", "记录失败原因 dead_parent")
	assert_eq(g.add_parent_edge(1, 7, true, 0), -1, "死亡居民不能成为子女")
	assert_eq(g.last_error, "dead_child", "记录失败原因 dead_child")
	# 正常亲子边与重复约束
	var e1 := g.add_parent_edge(1, 2, true, 0)
	assert_true(e1 > 0, "生物亲子边建立成功")
	assert_eq(g.add_parent_edge(1, 2, true, 1), -1, "同类型同方向亲子边不得重复")
	assert_eq(g.last_error, "duplicate_parent_edge", "记录失败原因 duplicate_parent_edge")
	var e_social := g.add_parent_edge(1, 2, false, 1, "adoption")
	assert_true(e_social > 0, "生物亲子与社会亲子允许并存")
	assert_eq(g.biological_parents(2), [1], "生物父母查询")
	assert_eq(g.social_parents(2), [1], "社会父母查询")
	# 防环（生物边）
	assert_true(g.add_parent_edge(2, 3, true, 0) > 0, "2 -> 3 建立成功")
	assert_eq(g.add_parent_edge(3, 1, true, 2), -1, "禁止形成祖先环（3 -> 1）")
	assert_eq(g.last_error, "cycle", "记录失败原因 cycle")
	assert_eq(g.add_parent_edge(3, 2, true, 2), -1, "禁止形成祖先环（3 -> 2）")
	assert_eq(g.add_parent_edge(2, 1, true, 2), -1, "禁止形成祖先环（2 -> 1）")
	# 防环（社会边也参与）
	assert_true(g.add_parent_edge(3, 4, false, 2, "adoption") > 0, "3 -> 4 社会亲子建立成功")
	assert_eq(g.add_parent_edge(4, 1, false, 2, "adoption"), -1, "社会亲子也不得形成环（4 -> 1）")
	assert_eq(g.last_error, "cycle", "社会边成环被拒绝")
	assert_eq(g.ancestors(4), [1, 2, 3], "祖先查询不受非法边影响")
	assert_eq(g.descendants(1), [2, 3, 4], "后代查询不受非法边影响")
	# 伴侣边约束
	assert_eq(g.add_partnership_edge(1, 1, 0), -1, "禁止与自己成为伴侣")
	assert_eq(g.last_error, "self_partnership", "记录失败原因 self_partnership")
	assert_eq(g.add_partnership_edge(1, 99, 0), -1, "未知节点不能建立伴侣边")
	assert_eq(g.add_partnership_edge(1, 7, 0), -1, "死亡节点不能建立伴侣边")
	assert_eq(g.last_error, "dead_partner", "记录失败原因 dead_partner")
	var p12 := g.add_partnership_edge(1, 2, 0)
	assert_true(p12 > 0, "伴侣边建立成功")
	assert_eq(g.add_partnership_edge(1, 2, 1), -1, "重复活跃伴侣边被拒绝")
	assert_eq(g.add_partnership_edge(2, 1, 1), -1, "反向重复活跃伴侣边被拒绝")
	assert_eq(g.last_error, "duplicate_active_partnership", "记录失败原因 duplicate_active_partnership")
	var p13 := g.add_partnership_edge(1, 3, 1)
	assert_true(p13 > 0, "数据层允许同一人有多条活跃伴侣边（单偶制策略属于上层规则）")
	assert_true(g.end_partnership_edge(p12, 5, "dissolved"), "结束伴侣边成功")
	assert_false(g.end_partnership_edge(p12, 6, "dissolved"), "重复结束伴侣边返回失败")
	var p12b := g.add_partnership_edge(2, 1, 7)
	assert_true(p12b > 0, "旧伴侣关系结束后可重新建立新边")
	assert_eq(g.partnerships(1), [2, 3], "伴侣查询按 id 升序")
	assert_eq(g.active_partnerships(1), [2, 3], "重新建立后 1 与 2 再次活跃")
	# 照料边约束
	assert_eq(g.add_care_edge(1, 1, Genealogy.CARE_CHILDCARE, 0), -1, "禁止自我照料")
	assert_eq(g.last_error, "self_care", "记录失败原因 self_care")
	assert_eq(g.add_care_edge(1, 7, Genealogy.CARE_CHILDCARE, 0), -1, "死亡节点不能建立照料边")
	var c1 := g.add_care_edge(1, 2, Genealogy.CARE_CHILDCARE, 0)
	assert_true(c1 > 0, "照料边建立成功")
	assert_eq(g.add_care_edge(1, 2, Genealogy.CARE_CHILDCARE, 1), -1, "同类型活跃照料边不得重复")
	assert_eq(g.last_error, "duplicate_active_care", "记录失败原因 duplicate_active_care")
	var c2 := g.add_care_edge(1, 2, Genealogy.CARE_SICKCARE, 1)
	assert_true(c2 > 0, "不同类型照料边允许并存")
	assert_eq(g.add_care_edge(2, 3, Genealogy.CARE_CHILDCARE, 0) > 0, true, "同一照料者可有多个被照料者")
	assert_eq(g.add_care_edge(3, 2, Genealogy.CARE_CHILDCARE, 0) > 0, true, "同一被照料者可有多个照料者")
	assert_eq(g.caregivers(2), [1, 3], "2 的活跃照料者")
	assert_true(g.end_care_edge(c1, 10, "grown"), "结束照料边成功")
	assert_false(g.end_care_edge(c1, 11, "grown"), "重复结束照料边返回失败")
	assert_eq(g.caregivers(2), [1, 3], "1 对 2 仍有另一类活跃照料边（sickcare）")
	assert_true(g.end_care_edge(c2, 10, "recovered"), "结束 sickcare 照料边成功")
	assert_eq(g.caregivers(2), [3], "结束后活跃照料者减少")
	assert_eq(g.caregivers(2, false), [1, 3], "含历史照料者查询保留记录")
	var ended := g.end_care_edges_of(2, 12, "death")
	assert_eq(ended, 2, "结束 2 与 3 之间双向的活跃照料边")
	assert_eq(g.dependents(2), [], "2 无活跃被照料者")
	assert_eq(g.dependents(3), [], "3 对 2 的照料已结束")
	# 未知节点查询安全
	assert_eq(g.parents(99), [], "未知节点父母为空")
	assert_eq(g.children(99), [], "未知节点子女为空")
	assert_eq(g.ancestors(99), [], "未知节点祖先为空")
	assert_eq(g.kin_of(99), [], "未知节点亲属网络为空")
	# 序列化后约束与索引保持
	var restored := Genealogy.new()
	restored.from_dict(JSON.parse_string(JSON.stringify(g.to_dict())))
	assert_eq(restored.ancestors(4), [1, 2, 3], "还原后祖先查询正确")
	assert_eq(restored.caregivers(2, false), [1, 3], "还原后照料历史正确")
	assert_eq(restored.add_parent_edge(4, 1, true, 20), -1, "还原后仍拒绝成环")
	assert_eq(restored.last_error, "cycle", "还原后环检测生效")


func test_world_history_events() -> void:
	var h := WorldHistory.new()
	h.configure(20)
	var e1 := h.add_event(0, "world_created", "创世")
	assert_eq(int(e1["id"]), 1, "事件 id 从 1 递增")
	assert_eq(int(e1["year"]), 0, "事件年份由 tick / ticks_per_year 计算")
	var e2 := h.add_event(45, "birth", "出生", 3, 4, [1, 2], 0, -1, {"sex": "female"})
	assert_eq(int(e2["id"]), 2, "事件 id 递增")
	assert_eq(int(e2["year"]), 2, "tick 45 属于第 2 年")
	assert_eq(h.count(), 2, "事件数量")
	assert_eq(h.events_of_type("birth").size(), 1, "按类型查询")
	assert_eq(h.events_involving(2).size(), 1, "按涉及人物查询")
	assert_eq(int(h.recent(1)[0]["id"]), 2, "recent 返回最近事件")
	assert_eq(h.recent(0).size(), 0, "recent(0) 为空")
	var parsed: Variant = JSON.parse_string(JSON.stringify(h.to_dict()))
	var restored := WorldHistory.new()
	restored.from_dict(parsed)
	assert_true(restored.to_dict() == h.to_dict(), "历史事件 JSON 往返一致")
	assert_eq(restored.events_of_type("birth").size(), 1, "还原后按类型查询一致")
	assert_eq(restored.events_involving(2).size(), 1, "还原后按人物查询一致")

	# 模拟集成：创世事件、房屋事件、死亡事件
	var sim := _new_sim(20261226, "abundant")
	assert_eq(sim.history.events_of_type("world_created").size(), 1, "新世界记录创世事件")
	assert_eq(int(sim.history.events_of_type("world_created")[0]["tick"]), 0, "创世事件发生在 tick 0")
	var house_done := false
	for i in range(600):
		sim.step()
		if sim.house_system().completed_count() >= 1:
			house_done = true
			break
	assert_true(house_done, "丰饶之地应建成房屋")
	assert_true(sim.history.events_of_type("house_started").size() >= 1, "记录房屋开工事件")
	assert_true(sim.history.events_of_type("house_completed").size() >= 1, "记录房屋完工事件")
	var completed_event: Dictionary = sim.history.events_of_type("house_completed")[0]
	assert_true(int(completed_event["tick"]) > 0, "房屋事件带 tick")
	assert_true(int(completed_event["year"]) == int(int(completed_event["tick"]) / sim.ticks_per_year()), "房屋事件年份正确")
	assert_true(int(completed_event["family_id"]) >= 0, "房屋事件记录家族")
	assert_has_key(completed_event["data"], "house_id", "房屋事件数据包含房屋 id")

	# 死亡事件与谱系节点存活同步
	var scarce := _new_sim(99, "arid")
	for i in range(scarce.map.food.size()):
		scarce.map.food[i] = 0.0
	for i in range(420):
		scarce.step()
	var death_events: Array = scarce.history.events_of_type("death")
	assert_eq(death_events.size(), scarce.agents.size(), "每位死亡居民记录一条死亡事件")
	var dead_count := 0
	for agent_v in scarce.agents:
		var a: Agent = agent_v
		if not a.alive:
			dead_count += 1
			assert_false(scarce.genealogy.is_alive(a.id), "死亡居民在谱系节点中标记为死亡")
			assert_true(scarce.genealogy.has_node(a.id), "死亡居民谱系节点保留")
			assert_true(scarce.history.events_involving(a.id).size() >= 1, "死亡事件可按人物查询")
		assert_true(scarce.genealogy.has_node(a.id), "所有居民均已注册为谱系节点")
	assert_eq(dead_count, scarce.agents.size(), "极端环境全员死亡")
	for ev in death_events:
		assert_eq(str((ev as Dictionary)["type"]), "death", "死亡事件类型")
		assert_eq(str((ev as Dictionary)["data"].get("cause", "")), "starvation", "死亡原因记录为饥饿")


func test_agent_fields_sex_birth_and_age_derivation() -> void:
	var sim := _new_sim(20261226, "abundant")
	var tps := sim.ticks_per_year()
	assert_eq(tps, 20, "每年 20 tick")
	var females := 0
	var males := 0
	for agent_v in sim.agents:
		var a: Agent = agent_v
		assert_true(a.sex == "female" or a.sex == "male", "初始居民有合法生物学性别")
		if a.sex == "female":
			females += 1
		else:
			males += 1
		assert_eq(a.birth_tick, -int(round(a.age * float(tps))), "初始居民 birth_tick 与年龄一致")
		assert_eq(a.pregnancy_due_tick, -1, "初始居民未妊娠")
		assert_eq(a.last_birth_tick, -100000, "初始居民生育冷却记录为默认值")
		assert_true(sim.genealogy.has_node(a.id), "初始居民注册为谱系节点")
		assert_true(sim.genealogy.is_alive(a.id), "初始居民节点存活")
	assert_true(females > 0 and males > 0, "初始人口同时包含两种生物学性别")
	# 年龄由 birth_tick 推导：每 ticks_per_year 个 tick 增长 1 岁
	var subject: Agent = sim.agents[0]
	var birth := subject.birth_tick
	var age_before := subject.age
	for i in range(tps):
		sim.step()
	assert_almost_eq(subject.age, age_before + 1.0, 0.0002, "经过一年后年龄增长 1 岁")
	for agent_v in sim.agents:
		var a: Agent = agent_v
		var expected: float = round(float(sim.tick - a.birth_tick) / float(tps) * 10000.0) / 10000.0
		assert_eq(a.age, expected, "所有居民年龄与 birth_tick 推导一致")
	for i in range(tps / 2):
		sim.step()
	assert_almost_eq(subject.age, age_before + 1.5, 0.0002, "经过半年后年龄增长 0.5 岁")
	assert_eq(subject.birth_tick, birth, "birth_tick 不随年龄增长改变")


func test_determinism_and_world_round_trip_with_genealogy_and_history() -> void:
	var a := _new_sim(20261226, "abundant")
	var b := _new_sim(20261226, "abundant")
	for i in range(80):
		a.step()
		b.step()
	assert_true(a.to_dict() == b.to_dict(), "同种子 80 tick 后含谱系与历史的世界状态完全一致")
	assert_true(a.genealogy.node_count() == a.agents.size(), "谱系节点数与居民数一致")
	var c := _new_sim(20261227, "abundant")
	for i in range(80):
		c.step()
	assert_false(c.to_dict() == a.to_dict(), "不同种子产生不同轨迹")

	# 世界快照 JSON 往返后续跑一致
	var snapshot: Dictionary = a.to_dict()
	var rng_states: Dictionary = a.rng.export_states()
	var parsed: Variant = JSON.parse_string(JSON.stringify(snapshot))
	var rng_restored := _new_rng(20261226)
	rng_restored.import_states(rng_states)
	var restored := WorldSimulator.from_dict(parsed, rng_restored)
	assert_true(restored != null, "世界快照可还原")
	if restored == null:
		return
	assert_true(restored.genealogy.to_dict() == a.genealogy.to_dict(), "读档还原谱系图")
	assert_true(restored.history.to_dict() == a.history.to_dict(), "读档还原世界历史")
	for i in range(30):
		a.step()
		restored.step()
	assert_true(restored.to_dict() == a.to_dict(), "读档后继续演化 30 tick 与不中断完全一致")
