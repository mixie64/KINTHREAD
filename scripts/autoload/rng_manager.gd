extends Node
## 全局随机数管理：为新游戏生成随机种子，并创建确定性的 RngService。

var _seed_source := RandomNumberGenerator.new()


func _ready() -> void:
	_seed_source.randomize()


## 生成一个可用于新游戏的随机种子（0 ~ MAX_SEED）。
func generate_seed() -> int:
	return _seed_source.randi_range(0, RngService.MAX_SEED)


func create_service(master_seed: int) -> RngService:
	return RngService.new(master_seed)


func is_valid_seed(value: int) -> bool:
	return value >= 0 and value <= RngService.MAX_SEED
