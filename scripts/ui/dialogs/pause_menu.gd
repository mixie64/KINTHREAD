extends Control
## 对局内菜单：继续游戏、保存进度、读取存档、返回主菜单。

signal resume_requested
signal save_requested
signal load_requested
signal settlement_requested
signal main_menu_requested

@onready var _resume_button: Button = %ResumeButton
@onready var _save_button: Button = %SaveButton
@onready var _load_button: Button = %LoadButton
@onready var _settlement_button: Button = %SettlementButton
@onready var _leave_button: Button = %LeaveButton
@onready var _confirm_leave: ConfirmOverlay = %ConfirmLeave


func _ready() -> void:
	UiTheme.apply(self)
	_resume_button.pressed.connect(func() -> void:
		hide()
		resume_requested.emit()
	)
	_save_button.pressed.connect(func() -> void:
		hide()
		save_requested.emit()
	)
	_load_button.pressed.connect(func() -> void:
		hide()
		load_requested.emit()
	)
	_settlement_button.pressed.connect(func() -> void:
		hide()
		settlement_requested.emit()
	)
	_leave_button.pressed.connect(func() -> void: _confirm_leave.open("返回主菜单", "未保存的进度将会丢失，确定返回主菜单吗？", "返回", "取消"))
	_confirm_leave.confirmed.connect(func() -> void:
		hide()
		main_menu_requested.emit()
	)
	hide()


func open() -> void:
	show()
