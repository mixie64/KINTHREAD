class_name ConfirmOverlay
extends Control
## 通用确认弹层：与羊皮纸主题一致的模态确认框，替代原生 ConfirmationDialog。

signal confirmed
signal cancelled

@onready var _title_label: Label = %ConfirmTitle
@onready var _message_label: Label = %ConfirmMessage
@onready var _cancel_button: Button = %ConfirmCancel
@onready var _ok_button: Button = %ConfirmOk


func _ready() -> void:
	UiTheme.apply(self)
	_cancel_button.pressed.connect(_on_cancel)
	_ok_button.pressed.connect(_on_ok)
	for btn in [_cancel_button, _ok_button]:
		(btn as Button).mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		(btn as Button).focus_mode = Control.FOCUS_NONE
	hide()


func open(title: String, message: String, confirm_text: String = "确定", cancel_text: String = "取消") -> void:
	_title_label.text = title
	_message_label.text = message
	_ok_button.text = confirm_text
	_cancel_button.text = cancel_text
	show()


func _on_ok() -> void:
	hide()
	confirmed.emit()


func _on_cancel() -> void:
	hide()
	cancelled.emit()


func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_on_cancel()
