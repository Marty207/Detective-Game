class_name InteriorZone
extends Node3D
## A box (centred on this node) marking the inside of a building. While the camera
## is inside, the sky's ambient light and reflections are swapped for a neutral
## indoor colour. Without this, outdoor sky light tints every room: floors pick up
## the blue sky, ceilings the dark ground colour.

@export var size: Vector3 = Vector3(10, 4, 10)
@export var ambient_color: Color = Color(0.62, 0.6, 0.57)
@export var ambient_energy: float = 0.9

var _inside: bool = false
var _saved: Dictionary = {}


func _process(_delta: float) -> void:
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return
	var local := to_local(camera.global_position)
	var inside := absf(local.x) < size.x * 0.5 and absf(local.y) < size.y * 0.5 and absf(local.z) < size.z * 0.5
	if inside != _inside:
		_set_inside(inside)


func is_camera_inside() -> bool:
	return _inside


func _set_inside(value: bool) -> void:
	var environment := get_viewport().find_world_3d().environment
	if environment == null:
		return
	_inside = value
	if value:
		_saved = {
			"source": environment.ambient_light_source,
			"color": environment.ambient_light_color,
			"energy": environment.ambient_light_energy,
			"reflections": environment.reflected_light_source,
		}
		environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		environment.ambient_light_color = ambient_color
		environment.ambient_light_energy = ambient_energy
		environment.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	elif not _saved.is_empty():
		environment.ambient_light_source = _saved.source
		environment.ambient_light_color = _saved.color
		environment.ambient_light_energy = _saved.energy
		environment.reflected_light_source = _saved.reflections


func _exit_tree() -> void:
	if _inside:
		_set_inside(false)
