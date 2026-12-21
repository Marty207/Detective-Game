class_name SpatialHash
extends RefCounted
## Sorts items into grid cells so "what is near this point?" only checks a few
## items instead of every item in the city. Used for roads and buildings.

var cell_size: float
var _cells: Dictionary = {}


func _init(size: float = 50.0) -> void:
	cell_size = size


func insert(bounds: Rect2, item: Variant) -> void:
	var from := _cell(bounds.position)
	var to := _cell(bounds.end)
	for x in range(from.x, to.x + 1):
		for y in range(from.y, to.y + 1):
			var key := Vector2i(x, y)
			if not _cells.has(key):
				_cells[key] = []
			_cells[key].append(item)


## Returns items whose cells overlap the bounds. May contain duplicates.
func query(bounds: Rect2) -> Array:
	var result: Array = []
	var from := _cell(bounds.position)
	var to := _cell(bounds.end)
	for x in range(from.x, to.x + 1):
		for y in range(from.y, to.y + 1):
			var key := Vector2i(x, y)
			if _cells.has(key):
				result.append_array(_cells[key])
	return result


func _cell(p: Vector2) -> Vector2i:
	return Vector2i(floori(p.x / cell_size), floori(p.y / cell_size))
