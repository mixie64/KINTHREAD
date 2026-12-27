extends Control
## 神权页面（占位）：展示真实的神恩点数；神权操作将在阶段 7 接入。

@onready var _points_label: Label = %PointsLabel


func _ready() -> void:
	UiTheme.apply(self)


func refresh(state: GameState) -> void:
	if state == null:
		return
	var max_points := int(DataManager.get_game_value("max_divine_points", 20))
	_points_label.text = "当前神恩点数：%d / %d" % [state.divine_points, max_points]
