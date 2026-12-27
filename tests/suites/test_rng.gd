extends TestCase
## 随机数管理测试：种子复现、命名流独立性、状态导出与恢复。


func _draw(service: RngService, stream_name: String, count: int) -> Array:
	var out: Array = []
	var rng: RandomNumberGenerator = service.get_stream(stream_name)
	for i in range(count):
		out.append(rng.randi())
	return out


func test_same_seed_reproduces_same_sequence() -> void:
	var a := RngService.new(20261226)
	var b := RngService.new(20261226)
	assert_eq(_draw(a, "population", 20), _draw(b, "population", 20), "相同种子应产生相同序列")
	assert_eq(_draw(a, "events", 20), _draw(b, "events", 20), "相同种子的事件流应一致")


func test_different_seed_differs() -> void:
	var a := RngService.new(1)
	var b := RngService.new(2)
	assert_ne(_draw(a, "population", 20), _draw(b, "population", 20), "不同种子应产生不同序列")


func test_named_streams_are_independent() -> void:
	var a := RngService.new(42)
	var b := RngService.new(42)
	var first: Array = _draw(a, "birth", 10)
	_draw(b, "population", 100)
	var second: Array = _draw(b, "birth", 10)
	assert_eq(first, second, "消耗其他随机流不应影响本流序列")
	assert_ne(a.get_stream("birth").state, a.get_stream("population").state, "不同流的状态不同")


func test_stream_names_do_not_collide() -> void:
	var pop_first: int = RngService.new(777).get_stream("population").randi()
	var pop_again: int = RngService.new(777).get_stream("population").randi()
	var event_first: int = RngService.new(777).get_stream("events").randi()
	assert_eq(pop_first, pop_again, "同名流应可复现")
	assert_ne(pop_first, event_first, "不同名流应有不同种子")


func test_export_import_resumes_sequence() -> void:
	var original := RngService.new(123456)
	_draw(original, "population", 7)
	_draw(original, "crisis", 3)
	var snapshot: Dictionary = original.export_states()
	var expected_population: Array = _draw(original, "population", 15)
	var expected_crisis: Array = _draw(original, "crisis", 15)

	var restored := RngService.new(123456)
	restored.import_states(snapshot)
	assert_eq(_draw(restored, "population", 15), expected_population, "导入后人口流应延续")
	assert_eq(_draw(restored, "crisis", 15), expected_crisis, "导入后灾难流应延续")


func test_state_survives_json_round_trip() -> void:
	var original := RngService.new(555)
	_draw(original, "economy", 9)
	var json_text := JSON.stringify(original.export_states())
	var parsed: Variant = JSON.parse_string(json_text)
	assert_true(parsed is Dictionary, "导出状态应能序列化为 JSON")
	var expected: Array = _draw(original, "economy", 10)
	var restored := RngService.new(555)
	restored.import_states(parsed)
	assert_eq(_draw(restored, "economy", 10), expected, "JSON 往返后随机序列应保持连续")


func test_reset_restarts_sequence() -> void:
	var service := RngService.new(31415)
	var first: Array = _draw(service, "death", 8)
	service.reset(31415)
	var second: Array = _draw(service, "death", 8)
	assert_eq(first, second, "reset 后应从头复现")
	assert_eq(service.get_stream_names().size(), 1, "reset 清空已创建的流")


func test_invalid_stream_states_are_ignored() -> void:
	var service := RngService.new(10)
	service.import_states({
		"good": {"seed": "11", "state": "22"},
		"bad_number": "not_a_dict",
		"missing_state": {"seed": "11"},
	})
	assert_true(service.has_stream("good"), "有效状态应被导入")
	assert_false(service.has_stream("bad_number"), "无效状态应被忽略")
	assert_false(service.has_stream("missing_state"), "缺少字段的状态应被忽略")


func test_rng_manager_generates_valid_seed() -> void:
	for i in range(20):
		var seed_value: int = RngManager.generate_seed()
		assert_true(RngManager.is_valid_seed(seed_value), "生成的种子应在合法范围内：%d" % seed_value)
	assert_false(RngManager.is_valid_seed(-1), "负种子不合法")
	assert_false(RngManager.is_valid_seed(RngService.MAX_SEED + 1), "越界种子不合法")
