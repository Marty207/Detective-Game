@tool
class_name NpcPlaceholder
extends StaticBody3D
## A stand-in person (capsule body + head) you can talk to with E.
## Each press shows the next line of `lines`. Real models, animation and
## AI conversations come in later phases; suspects will reuse this scene.

@export var display_name: String = "Officer":
	set(value):
		display_name = value
		_rebuild()
@export var shirt_color: Color = Color(0.2, 0.3, 0.5):
	set(value):
		shirt_color = value
		_rebuild()
@export var skin_color: Color = Color(0.76, 0.57, 0.45):
	set(value):
		skin_color = value
		_rebuild()
@export var seated: bool = false:
	set(value):
		seated = value
		_rebuild()
@export_multiline var lines: Array[String] = ["..."]

var _line_index: int = 0
var _built: Node3D
var _shape_node: CollisionShape3D
var _interactable: Interactable


func _ready() -> void:
	collision_layer = 8  # physics layer 4: npc
	collision_mask = 0
	_rebuild()
	if Engine.is_editor_hint():
		return
	_interactable = Interactable.new()
	_interactable.name = "Talk"
	_interactable.prompt = "Talk to %s" % display_name
	var shape := CollisionShape3D.new()
	var sphere := SphereShape3D.new()
	sphere.radius = 0.6
	shape.shape = sphere
	shape.position = Vector3(0, 1.1, 0)
	_interactable.add_child(shape)
	add_child(_interactable)
	_interactable.interacted.connect(_on_talk)


func _on_talk(_player: PlayerController) -> void:
	if lines.is_empty():
		return
	get_tree().call_group("hud", "show_message", "%s:  \"%s\"" % [display_name, lines[_line_index]])
	_line_index = (_line_index + 1) % lines.size()


func _rebuild() -> void:
	if not is_inside_tree():
		return
	if _built:
		_built.queue_free()
	_built = Node3D.new()
	add_child(_built)
	var drop := 0.45 if seated else 0.0

	var body := MeshInstance3D.new()
	var capsule := CapsuleMesh.new()
	capsule.radius = 0.28
	capsule.height = 1.25
	capsule.material = _material(shirt_color)
	body.mesh = capsule
	body.position = Vector3(0, 0.75 - drop, 0)
	_built.add_child(body)

	var head := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 0.16
	sphere.height = 0.32
	sphere.material = _material(skin_color)
	head.mesh = sphere
	head.position = Vector3(0, 1.55 - drop, 0)
	_built.add_child(head)

	# Collision shapes must be direct children of the body to work.
	if _shape_node == null:
		_shape_node = CollisionShape3D.new()
		add_child(_shape_node)
	var shape := CapsuleShape3D.new()
	shape.radius = 0.3
	shape.height = 1.7 - drop
	_shape_node.shape = shape
	_shape_node.position = Vector3(0, (1.7 - drop) * 0.5, 0)


func _material(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.8
	return material
