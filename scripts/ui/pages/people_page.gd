extends Control
## 人物页面（占位）：人物模拟与亲属关系分别在阶段 2、3 接入。

@onready var _status_label: Label = %StatusLabel


func _ready() -> void:
	UiTheme.apply(self)


func refresh(state: GameState) -> void:
	if state == null:
		return
	var initial_population := int(DataManager.get_game_value("initial_population", 16))
	_status_label.text = "人物系统尚未接入。阶段 2 将为本局生成 %d 名初始居民；本页当前不展示任何虚构人物数据。" % initial_population
