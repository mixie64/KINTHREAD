class_name WorldCamera
extends Camera2D
## 世界镜头：固定 1:1 地图比例、拖动平移、滚轮/双指缩放；摄像机可自由移出地图边界，
## 边界外由世界场景的灰色画布显示。缩放只改变视野，不改变地图内部对象的比例关系。

signal tapped(world_pos: Vector2)
## 右键点击（不参与拖动平移）：用于上帝之手快速指定目标
signal right_clicked(world_pos: Vector2)

## 最小缩放锁定 1:1：地图不能被缩小到原始比例以下，只能保持 1:1 或放大
const MIN_ZOOM := 1.0
const MAX_ZOOM := 3.0
## 默认 1:1：一个世界像素对应一个屏幕像素，不按窗口大小拉伸地图
const DEFAULT_ZOOM := 1.0
const DRAG_THRESHOLD := 7.0

var _bounds := Rect2()
var _min_zoom := MIN_ZOOM
var _dragging := false
var _drag_moved := false
var _press_pos := Vector2.ZERO


func configure(world_bounds: Rect2, initial_center: Vector2) -> void:
	_bounds = world_bounds
	_update_min_zoom()
	zoom = Vector2(DEFAULT_ZOOM, DEFAULT_ZOOM)
	position = initial_center


func _process(_delta: float) -> void:
	_update_min_zoom()


## 当前允许的最小缩放：固定值，不随视口或地图尺寸变化。
func min_zoom() -> float:
	return _min_zoom


func visible_world_rect() -> Rect2:
	var vp_size := get_viewport_rect().size
	var half := vp_size * 0.5 / maxf(zoom.x, 0.001)
	return Rect2(position - half, half * 2.0)


func _update_min_zoom() -> void:
	_min_zoom = MIN_ZOOM
	if zoom.x < _min_zoom or zoom.y < _min_zoom:
		zoom = Vector2(maxf(zoom.x, _min_zoom), maxf(zoom.y, _min_zoom))


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			_zoom_at(mb.position, 1.12)
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			_zoom_at(mb.position, 1.0 / 1.12)
		elif mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_dragging = true
				_drag_moved = false
				_press_pos = mb.position
			else:
				if _dragging and not _drag_moved:
					tapped.emit(screen_to_world(mb.position))
				_dragging = false
		elif mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed:
			right_clicked.emit(screen_to_world(mb.position))
	elif event is InputEventMouseMotion and _dragging:
		var mm := event as InputEventMouseMotion
		if mm.position.distance_to(_press_pos) > DRAG_THRESHOLD:
			_drag_moved = true
		if _drag_moved:
			# 自由拖动，不在地图边缘强制停止
			position -= mm.relative / zoom.x
	elif event is InputEventMagnifyGesture:
		var mg := event as InputEventMagnifyGesture
		_zoom_at(mg.position, mg.factor)


func screen_to_world(screen_pos: Vector2) -> Vector2:
	var vp_size := get_viewport_rect().size
	return (screen_pos - vp_size * 0.5) / zoom.x + position


func world_to_screen(world_pos: Vector2) -> Vector2:
	var vp_size := get_viewport_rect().size
	return (world_pos - position) * zoom.x + vp_size * 0.5


func _zoom_at(screen_pos: Vector2, factor: float) -> void:
	var before := screen_to_world(screen_pos)
	_update_min_zoom()
	var z := clampf(zoom.x * factor, _min_zoom, MAX_ZOOM)
	zoom = Vector2(z, z)
	var after := screen_to_world(screen_pos)
	position += before - after
