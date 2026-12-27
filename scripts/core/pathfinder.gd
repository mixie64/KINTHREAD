class_name Pathfinder
extends RefCounted
## 网格寻路：基于 AStarGrid2D，按地形通行属性与移动代价计算路径。

var _grid: AStarGrid2D = null
var _width: int = 0
var _height: int = 0


func build(map: WorldMap) -> void:
	_width = map.width
	_height = map.height
	_grid = AStarGrid2D.new()
	_grid.region = Rect2i(0, 0, map.width, map.height)
	_grid.cell_size = Vector2(1, 1)
	_grid.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_NEVER
	_grid.default_compute_heuristic = AStarGrid2D.HEURISTIC_MANHATTAN
	_grid.default_estimate_heuristic = AStarGrid2D.HEURISTIC_MANHATTAN
	_grid.update()
	for y in range(map.height):
		for x in range(map.width):
			var cell := Vector2i(x, y)
			if not map.is_passable(x, y):
				_grid.set_point_solid(cell, true)
			else:
				_grid.set_point_weight_scale(cell, maxf(map.move_cost(x, y), 0.01))


func is_ready() -> bool:
	return _grid != null


## 返回包含起点与终点的格子路径；不可达时返回空数组。
func find_path(start: Vector2i, goal: Vector2i) -> Array:
	if _grid == null:
		return []
	if not _in_bounds(start) or not _in_bounds(goal):
		return []
	if start == goal:
		return [start] if not _grid.is_point_solid(start) else []
	if _grid.is_point_solid(start) or _grid.is_point_solid(goal):
		return []
	var path: Array = _grid.get_id_path(start, goal)
	return path


func _in_bounds(cell: Vector2i) -> bool:
	return cell.x >= 0 and cell.y >= 0 and cell.x < _width and cell.y < _height
