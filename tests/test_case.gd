class_name TestCase
extends RefCounted
## 极简测试基类：测试方法以 test_ 开头，断言失败会记录到 failures。

var failures: Array[String] = []
var assertions: int = 0


func before_each() -> void:
	pass


func after_each() -> void:
	pass


func assert_true(condition: bool, message: String = "") -> void:
	assertions += 1
	if not condition:
		failures.append("期望为真：%s" % message)


func assert_false(condition: bool, message: String = "") -> void:
	assertions += 1
	if condition:
		failures.append("期望为假：%s" % message)


func assert_eq(actual: Variant, expected: Variant, message: String = "") -> void:
	assertions += 1
	if actual != expected:
		failures.append("%s（期望：%s，实际：%s）" % [message, str(expected), str(actual)])


func assert_ne(actual: Variant, expected: Variant, message: String = "") -> void:
	assertions += 1
	if actual == expected:
		failures.append("%s（不应等于：%s）" % [message, str(expected)])


func assert_almost_eq(actual: float, expected: float, tolerance: float, message: String = "") -> void:
	assertions += 1
	if absf(actual - expected) > tolerance:
		failures.append("%s（期望约：%s，实际：%s）" % [message, str(expected), str(actual)])


func assert_has_key(dict: Dictionary, key: Variant, message: String = "") -> void:
	assertions += 1
	if not dict.has(key):
		failures.append("%s（缺少键：%s）" % [message, str(key)])
