class_name SlotDialog
extends Control
## 存档位对话框：保存与读取共用。mode 0 = 保存，mode 1 = 读取。

signal slot_chosen(slot: int, mode: int)

const MODE_SAVE := 0
const MODE_LOAD := 1

@export var mode: int = MODE_SAVE

@onready var _title_label: Label = %TitleLabel
@onready var _slot_list: VBoxContainer = %SlotList
@onready var _note_label: Label = %NoteLabel
@onready var _error_label: Label = %ErrorLabel
@onready var _close_button: Button = %CloseButton
@onready var _confirm_overwrite: ConfirmOverlay = %ConfirmOverwrite

var _pending_overwrite_slot: int = -1


func _ready() -> void:
	UiTheme.apply(self)
	_close_button.pressed.connect(hide)
	_confirm_overwrite.confirmed.connect(_on_overwrite_confirmed)
	hide()


func open(dialog_mode: int) -> void:
	mode = dialog_mode
	_rebuild()
	show()


func show_error(message: String) -> void:
	_error_label.text = message
	_error_label.visible = true


func _rebuild() -> void:
	_error_label.text = ""
	_error_label.visible = false
	_title_label.text = "保存进度" if mode == MODE_SAVE else "读取存档"
	_note_label.visible = false
	for child in _slot_list.get_children():
		_slot_list.remove_child(child)
		child.queue_free()
	for info in SaveManager.list_slots():
		_slot_list.add_child(_build_slot_button(info))


func _build_slot_button(info: Dictionary) -> Button:
	var slot := int(info.get("slot", 0))
	var exists: bool = info.get("exists", false)
	var valid: bool = info.get("valid", false)

	var button := Button.new()
	button.custom_minimum_size = Vector2(0, 78)
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	button.add_theme_font_size_override("font_size", 19)
	button.theme_type_variation = &"ChoiceButton"

	if not exists:
		button.text = "存档位 %d\n— 空 —" % (slot + 1)
	elif not valid:
		button.text = "存档位 %d\n— 存档损坏或版本不兼容 —" % (slot + 1)
	else:
		var env_name := _environment_name(str(info.get("environment_id", "")))
		button.text = "存档位 %d · 第 %d 年 · %s\n种子 %d · %s" % [
			slot + 1,
			int(info.get("year", 0)),
			env_name,
			int(info.get("seed_value", 0)),
			_format_time(str(info.get("saved_at", ""))),
		]

	if mode == MODE_LOAD and (not exists or not valid):
		button.disabled = true
	button.pressed.connect(_on_slot_pressed.bind(slot, exists))
	return button


func _on_slot_pressed(slot: int, exists: bool) -> void:
	if mode == MODE_SAVE and exists:
		_pending_overwrite_slot = slot
		_confirm_overwrite.open("覆盖存档", "存档位 %d 已有存档，确定要覆盖吗？" % (slot + 1), "覆盖", "取消")
		return
	slot_chosen.emit(slot, mode)


func _on_overwrite_confirmed() -> void:
	if _pending_overwrite_slot < 0:
		return
	var slot := _pending_overwrite_slot
	_pending_overwrite_slot = -1
	slot_chosen.emit(slot, mode)


func _environment_name(env_id: String) -> String:
	var env: Dictionary = DataManager.get_environment(env_id)
	return str(env.get("name", env_id))


func _format_time(iso_time: String) -> String:
	var formatted := iso_time.replace("T", " ")
	if formatted.length() >= 16:
		return formatted.substr(0, 16)
	return formatted
