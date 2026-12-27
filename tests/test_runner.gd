extends Node
## 无头测试运行器：godot --headless --path . res://tests/test_runner.tscn
## 全部通过退出码为 0，否则为 1。
## 支持按套件 / 用例名筛选（用于精简快速验证，节省时间）：
##   ... res://tests/test_runner.tscn -- --suite=test_reproduction,test_save_manager
##   ... res://tests/test_runner.tscn -- --suite=test_reproduction --test=test_population_caps
## 不传参数时运行全部套件（完整回归）。

const SUITES: Array[String] = [
	"res://tests/suites/test_data_manager.gd",
	"res://tests/suites/test_rng.gd",
	"res://tests/suites/test_save_manager.gd",
	"res://tests/suites/test_game_manager.gd",
	"res://tests/suites/test_world.gd",
	"res://tests/suites/test_resource.gd",
	"res://tests/suites/test_house.gd",
	"res://tests/suites/test_genealogy.gd",
	"res://tests/suites/test_partnership.gd",
	"res://tests/suites/test_society.gd",
	"res://tests/suites/test_genealogy_ui.gd",
	"res://tests/suites/test_reproduction.gd",
	"res://tests/suites/test_evolution_mode.gd",
	"res://tests/suites/test_care_descent.gd",
	"res://tests/suites/test_granary.gd",
	"res://tests/suites/test_farm.gd",
	"res://tests/suites/test_facility.gd",
	"res://tests/suites/test_organization.gd",
	"res://tests/suites/test_b4.gd",
	"res://tests/suites/test_visualization.gd",
	"res://tests/suites/test_institution_view.gd",
	"res://tests/suites/test_residence.gd",
	"res://tests/suites/test_achievement.gd",
	"res://tests/suites/test_kinship_graph.gd",
	"res://tests/suites/test_ui.gd",
	"res://tests/suites/test_marriage_forms.gd",
	"res://tests/suites/test_ego_view.gd",
	"res://tests/suites/test_settlement.gd",
	"res://tests/suites/test_god_hand.gd",
	"res://tests/suites/test_clan_territory.gd",
]

var _suite_filter: Array[String] = []
var _test_filter: Array[String] = []


func _ready() -> void:
	# 延迟到场景树完成初始化后再执行，否则无法向根节点添加测试场景
	call_deferred("_run_all")


func _parse_filters() -> void:
	_suite_filter.clear()
	_test_filter.clear()
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--suite="):
			for item in arg.substr(8).split(",", false):
				var s := item.strip_edges()
				if s != "":
					_suite_filter.append(s)
		elif arg.begins_with("--test="):
			for item in arg.substr(7).split(",", false):
				var s := item.strip_edges()
				if s != "":
					_test_filter.append(s)


func _suite_selected(suite_path: String) -> bool:
	if _suite_filter.is_empty():
		return true
	var file := suite_path.get_file()
	for f in _suite_filter:
		if file.contains(f):
			return true
	return false


func _test_selected(method_name: String) -> bool:
	if _test_filter.is_empty():
		return true
	for f in _test_filter:
		if method_name.contains(f):
			return true
	return false


func _run_all() -> void:
	_parse_filters()
	var total_tests := 0
	var total_failed := 0
	var total_assertions := 0
	var failed_names: Array[String] = []

	print("========== KINTHREAD 自动化测试 ==========")
	if not _suite_filter.is_empty() or not _test_filter.is_empty():
		print("筛选：suite=%s test=%s" % [str(_suite_filter), str(_test_filter)])
	for suite_path in SUITES:
		if not _suite_selected(suite_path):
			continue
		var suite_script: Variant = load(suite_path)
		if suite_script == null or not (suite_script is GDScript):
			push_error("无法加载测试套件：%s" % suite_path)
			total_failed += 1
			continue
		var suite: TestCase = (suite_script as GDScript).new()
		var methods: Array[String] = []
		for method in suite.get_method_list():
			var method_name := str(method["name"])
			if method_name.begins_with("test_") and _test_selected(method_name):
				methods.append(method_name)
		if methods.is_empty():
			continue
		methods.sort()
		print("\n[套件] %s（%d 项）" % [suite_path.get_file(), methods.size()])

		for method_name in methods:
			total_tests += 1
			suite.failures.clear()
			suite.assertions = 0
			suite.before_each()
			await suite.call(method_name)
			suite.after_each()
			total_assertions += suite.assertions
			if suite.failures.is_empty():
				print("  PASS  %s（%d 个断言）" % [method_name, suite.assertions])
			else:
				total_failed += 1
				failed_names.append("%s::%s" % [suite_path.get_file(), method_name])
				print("  FAIL  %s" % method_name)
				for failure in suite.failures:
					print("        - %s" % failure)

	print("\n========== 测试汇总 ==========")
	print("用例：%d 个，通过：%d 个，失败：%d 个，断言：%d 个" % [total_tests, total_tests - total_failed, total_failed, total_assertions])
	if not failed_names.is_empty():
		print("失败用例：")
		for name in failed_names:
			print("  - %s" % name)
	print("结果：%s" % ("全部通过" if total_failed == 0 else "存在失败"))
	get_tree().quit(1 if total_failed > 0 else 0)
