@tool
class_name PlaceholderBlock
extends StaticBody3D
## A solid coloured box with matching collision, used as stand-in geometry
## (buildings, walls, furniture) until real Blender models exist.
##
## The origin sits at the bottom-centre of the box, so placing it at y = 0
## makes it rest on the ground. @tool makes it update live in the editor.

@export var size: Vector3 = Vector3(2, 2, 2):
	set(value):
		size = value
		_rebuild()

## Alpha below 1 makes the block see-through (glass, one-way mirror).
@export var color: Color = Color(0.8, 0.8, 0.8):
	set(value):
		color = value
		_rebuild()

## Glows in its own colour: screens, ceiling lights, signs.
@export var emissive: bool = false:
	set(value):
		emissive = value
		_rebuild()

## Off for decoration you can walk through or never touch (saves physics work).
@export var collide: bool = true:
	set(value):
		collide = value
		_rebuild()

## Hide the mesh beyond this many metres (0 = always drawn). Small interior props
## don't need drawing from across the city.
@export var view_distance: float = 0.0:
	set(value):
		view_distance = value
		_rebuild()

var _mesh_instance: MeshInstance3D
var _collision_shape: CollisionShape3D


func _ready() -> void:
	_rebuild()


func _rebuild() -> void:
	if not is_inside_tree():
		return

	# Children are created in code and intentionally have no owner,
	# so they are not saved into the .tscn file.
	if _mesh_instance == null:
		_mesh_instance = MeshInstance3D.new()
		add_child(_mesh_instance)
	if _collision_shape == null:
		_collision_shape = CollisionShape3D.new()
		add_child(_collision_shape)

	var mesh := BoxMesh.new()
	mesh.size = size
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.9
	if color.a < 0.99:
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		material.roughness = 0.05
		material.metallic = 0.5
	if emissive:
		material.emission_enabled = true
		material.emission = color
		material.emission_energy_multiplier = 1.5
	mesh.material = material
	_mesh_instance.mesh = mesh
	_mesh_instance.visibility_range_end = view_distance
	_mesh_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if emissive or color.a < 0.99 else GeometryInstance3D.SHADOW_CASTING_SETTING_ON

	var shape := BoxShape3D.new()
	shape.size = size
	_collision_shape.shape = shape
	_collision_shape.disabled = not collide

	var offset := Vector3(0, size.y * 0.5, 0)
	_mesh_instance.position = offset
	_collision_shape.position = offset
