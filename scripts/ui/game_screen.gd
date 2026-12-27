extends Control
## 游戏主场景：顶部状态栏、页面容器、底部导航与各类对话框。

const MAIN_MENU_SCENE_PATH := "res://scenes/main_menu.tscn"
const PAGE_WORLD := "world"
const PAGE_PEOPLE := "people"
const PAGE_LAW := "law"
const PAGE_DIVINE := "divine"

@onready var _year_label: Label = %YearLabel
@onready var _turn_label: Label = %TurnLabel
@onready var _divine_label: Label = %DivineLabel
@onready var _env_label: Label = %EnvLabel
@onready var _menu_button: Button = %MenuButton

@onready var _pages: Dictionary = {
	PAGE_WORLD: %WorldPage,
	PAGE_PEOPLE: %PeoplePage,
	PAGE_LAW: %LawPage,
	PAGE_DIVINE: %DivinePage,
}
@onready var _tabs: Dictionary = {
	PAGE_WORLD: %WorldTab,
	PAGE_PEOPLE: %PeopleTab,
	PAGE_LAW: %LawTab,
	PAGE_DIVINE: %DivineTab,
}

@onready var _save_dialog: Control = %SaveDialog
@onready var _load_dialog: Control = %LoadDialog
@onready var _pause_menu: Control = %PauseMenu
@onready var _toast: PanelContainer = %Toast
@onready var _toast_label: Label = %ToastLabel
@onready var _toast_timer: Timer = %ToastTimer

var _current_page: String = PAGE_WORLD


func _ready() -> void:
	UiTheme.apply(self)
	if not GameManager.has_active_game():
		# 没有进行中的对局时直接回到主菜单，避免展示空状态。
		call_deferred("_return_to_menu")
		return

	GameManager.state_changed.connect(_on_state_changed)

	_tabs[PAGE_WORLD].pressed.connect(_show_page.bind(PAGE_WORLD))
	_tabs[PAGE_PEOPLE].pressed.connect(_show_page.bind(PAGE_PEOPLE))
	_tabs[PAGE_LAW].pressed.connect(_show_page.bind(PAGE_LAW))
	_tabs[PAGE_DIVINE].pressed.connect(_show_page.bind(PAGE_DIVINE))
	_menu_button.pressed.connect(_on_menu_pressed)

	_pause_menu.save_requested.connect(_on_save_requested)
	_pause_menu.load_requested.connect(_on_load_requested)
	_pause_menu.main_menu_requested.connect(_on_main_menu_requested)
	_save_dialog.slot_chosen.connect(_on_save_slot_chosen)
	_load_dialog.slot_chosen.connect(_on_load_slot_chosen)

	_toast.visible = false
	_toast_timer.timeout.connect(func() -> void: _toast.visible = false)

	_pages[PAGE_WORLD].notify.connect(_show_toast)
	_show_page(PAGE_WORLD)
	_refresh()


func _show_page(page_key: String) -> void:
	if not _pages.has(page_key):
		return
	_current_page = page_key
	for key in _pages.keys():
		(_pages[key] as Control).visible = key == page_key
		(_tabs[key] as Button).theme_type_variation = &"TabButtonActive" if key == page_key else &"TabButton"
	_refresh_page(page_key)


func _refresh() -> void:
	var state: GameState = GameManager.state
	if state == null:
		return
	var env: Dictionary = DataManager.get_environment(state.environment_id)
	_year_label.text = "第 %d 年" % state.year
	_turn_label.text = "第 %d / %d 回合" % [state.turn, GameManager.get_total_turns()]
	_divine_label.text = "神恩 %d" % state.divine_points
	_env_label.text = str(env.get("name", state.environment_id))
	_refresh_page(_current_page)


func _refresh_page(page_key: String) -> void:
	if not _pages.has(page_key):
		return
	var page: Control = _pages[page_key]
	if page.has_method("refresh"):
		page.call("refresh", GameManager.state)


func _on_state_changed(_state: GameState) -> void:
	_refresh()


func _on_menu_pressed() -> void:
	# 延迟打开，避免点击「菜单」的同一次释放事件穿透到菜单里的按钮
	_pause_menu.call_deferred("open")


func _on_save_requested() -> void:
	_save_dialog.call_deferred("open", SlotDialog.MODE_SAVE)


func _on_load_requested() -> void:
	_load_dialog.call_deferred("open", SlotDialog.MODE_LOAD)


func _on_save_slot_chosen(slot: int, _mode: int) -> void:
	var result: Dictionary = GameManager.save_game_to_slot(slot)
	if not result.get("ok", false):
		_save_dialog.show_error(str(result.get("error", "保存失败")))
		return
	_save_dialog.hide()
	_show_toast("已保存到存档位 %d。" % (slot + 1))


func _on_load_slot_chosen(slot: int, _mode: int) -> void:
	var result: Dictionary = GameManager.load_game_from_slot(slot)
	if not result.get("ok", false):
		_load_dialog.show_error(str(result.get("error", "读取存档失败")))
		return
	_load_dialog.hide()
	_refresh()
	_show_toast("已读取存档位 %d。" % (slot + 1))


func _on_main_menu_requested() -> void:
	GameManager.abandon_game()
	_return_to_menu()


func _return_to_menu() -> void:
	get_tree().change_scene_to_file(MAIN_MENU_SCENE_PATH)


func _show_toast(message: String) -> void:
	_toast_label.text = message
	_toast.visible = true
	_toast_timer.start()
