@tool
class_name PlaceholderBlock
extends StaticBody3D
## A solid coloured box with matching collision, used as stand-in geometry
## (buildings, walls, ramps) until real Blender models exist.
##
## The origin sits at the bottom-centre of the box, so placing it at y = 0
## makes it rest on the ground. @tool makes it update live in the editor.

@export var size: Vector3 = Vector3(2, 2, 2):
	set(value):
		size = value
		_rebuild()

@export var color: Color = Color(0.8, 0.8, 0.8):
	set(value):
		color = value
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
	mesh.material = material
	_mesh_instance.mesh = mesh

	var shape := BoxShape3D.new()
	shape.size = size
	_collision_shape.shape = shape

	var offset := Vector3(0, size.y * 0.5, 0)
	_mesh_instance.position = offset
	_collision_shape.position = offset
