class_name RngService
extends RefCounted
## 确定性随机数服务：由主种子派生多个相互独立的命名随机流。
## 模拟模块只通过命名随机流取随机数，保证相同种子可复现相同结果。

const MAX_SEED := 0x7FFFFFFF

var _master_seed: int = 0
var _streams: Dictionary = {}


func _init(master_seed: int = 0) -> void:
	reset(master_seed)


func reset(master_seed: int) -> void:
	_master_seed = clampi(master_seed, 0, MAX_SEED)
	_streams.clear()


func get_master_seed() -> int:
	return _master_seed


func get_stream(stream_name: String) -> RandomNumberGenerator:
	if not _streams.has(stream_name):
		var rng := RandomNumberGenerator.new()
		rng.seed = _derive_stream_seed(stream_name)
		_streams[stream_name] = rng
	return _streams[stream_name]


func has_stream(stream_name: String) -> bool:
	return _streams.has(stream_name)


func get_stream_names() -> Array[String]:
	var names: Array[String] = []
	for key in _streams.keys():
		names.append(str(key))
	names.sort()
	return names


func _derive_stream_seed(stream_name: String) -> int:
	var name_hash: int = stream_name.hash() & 0x7FFFFFFF
	var mixed: int = (_master_seed * 2654435761 + name_hash * 40503) & 0x7FFFFFFF
	if mixed == 0:
		mixed = 1
	return mixed


## 导出各随机流的内部状态。
## state 为 64 位整数，JSON 数字会损失精度，因此统一存为字符串。
func export_states() -> Dictionary:
	var out: Dictionary = {}
	for stream_name in _streams.keys():
		var rng: RandomNumberGenerator = _streams[stream_name]
		out[str(stream_name)] = {
			"seed": str(rng.seed),
			"state": str(rng.state),
		}
	return out


## 从存档恢复随机流状态，读档后可继续得到与未中断时完全相同的随机序列。
func import_states(states: Dictionary) -> void:
	_streams.clear()
	for stream_name in states.keys():
		var info: Variant = states[stream_name]
		if not (info is Dictionary) or not info.has("seed") or not info.has("state"):
			push_warning("RngService: 忽略无效的随机流状态：%s" % str(stream_name))
			continue
		var rng := RandomNumberGenerator.new()
		rng.seed = int(str(info["seed"]))
		rng.state = int(str(info["state"]))
		_streams[str(stream_name)] = rng
