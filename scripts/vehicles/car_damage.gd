class_name CarDamage
extends Node
## Dents a car's bodywork where it gets hit.
##
## How it works: each body mesh is copied into an editable ArrayMesh. On an impact,
## vertices near the contact point are pushed toward the inside of the car, more for
## harder hits and less further from the point (a smooth bowl shape). Normals are then
## recalculated so the dent catches the light. Meshes need enough vertices to bend,
## so the car's BoxMeshes use subdivisions.

@export var meshes: Array[NodePath] = []
@export var min_impact_speed: float = 2.0   ## m/s of sudden speed change before anything dents
@export var dent_per_impact_speed: float = 0.025  ## metres of dent per m/s of impact
@export var max_dent: float = 0.18          ## deepest single dent (metres)
@export var max_crush: float = 0.4          ## no vertex moves further than this from its original spot
@export var cooldown: float = 0.15          ## seconds between dents, so scraping doesn't spam them

var _targets: Array[Dictionary] = []
var _cooldown_left: float = 0.0


func _ready() -> void:
	for path in meshes:
		var mesh_instance := get_node_or_null(path) as MeshInstance3D
		if mesh_instance:
			_targets.append(make_deformable(mesh_instance))


func _process(delta: float) -> void:
	_cooldown_left = maxf(0.0, _cooldown_left - delta)


## Called (deferred) by VehicleController when the physics engine reports a hard contact.
func impact(world_point: Vector3, impact_speed: float, other: Object) -> void:
	if _cooldown_left > 0.0 or _targets.is_empty():
		return
	_cooldown_left = cooldown
	var owner_body := get_parent() as Node3D
	var center := owner_body.global_transform * Vector3(0, 0.8, 0)
	var inward := center - world_point
	inward.y *= 0.3  # dents mostly push sideways/backwards, not up or down
	inward = inward.normalized()
	var depth := clampf((impact_speed - min_impact_speed) * dent_per_impact_speed + 0.03, 0.03, max_dent)
	var radius := clampf(0.5 + impact_speed * 0.04, 0.5, 1.1)
	for target in _targets:
		dent(target, world_point, inward, depth, radius, max_crush)
	# Hitting another car dents it too (pushed the opposite way).
	if other is Node and (other as Node).has_meta("dent_handler"):
		var handler: Object = (other as Node).get_meta("dent_handler")
		handler.dent_body(other, world_point, -inward, depth, radius)


func repair() -> void:
	for target in _targets:
		var arrays: Array = target.original.duplicate(true)
		target.arrays = arrays
		_upload(target)


## Swaps the MeshInstance3D's mesh for an editable copy. Returns the data `dent()` needs.
static func make_deformable(mesh_instance: MeshInstance3D) -> Dictionary:
	var source: Mesh = mesh_instance.mesh
	var arrays := source.surface_get_arrays(0)
	arrays[Mesh.ARRAY_TANGENT] = null  # tangents would go stale as vertices move; we don't need them
	var material := source.surface_get_material(0)
	if material == null and source is PrimitiveMesh:
		material = (source as PrimitiveMesh).material
	var mesh := ArrayMesh.new()
	var target := {
		"instance": mesh_instance, "mesh": mesh, "material": material,
		"arrays": arrays, "original": arrays.duplicate(true),
	}
	_upload(target)
	mesh_instance.mesh = mesh
	return target


static func dent(target: Dictionary, world_point: Vector3, world_push: Vector3, depth: float, radius: float, crush_limit: float = 0.4) -> void:
	var mesh_instance: MeshInstance3D = target.instance
	var to_local := mesh_instance.global_transform.affine_inverse()
	var point := to_local * world_point
	var push := (to_local.basis * world_push).normalized()
	var vertices: PackedVector3Array = target.arrays[Mesh.ARRAY_VERTEX]
	var original: PackedVector3Array = target.original[Mesh.ARRAY_VERTEX]
	var changed := false
	for i in vertices.size():
		var distance := vertices[i].distance_to(point)
		if distance >= radius:
			continue
		var falloff := 1.0 - distance / radius
		falloff = falloff * falloff * (3.0 - 2.0 * falloff)  # smooth bowl instead of a sharp cone
		var moved := vertices[i] + push * depth * falloff
		vertices[i] = original[i] + (moved - original[i]).limit_length(crush_limit)
		changed = true
	if changed:
		target.arrays[Mesh.ARRAY_VERTEX] = vertices
		_upload(target)


## Recomputes normals and replaces the mesh surface with the edited arrays.
static func _upload(target: Dictionary) -> void:
	var arrays: Array = target.arrays
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals := PackedVector3Array()
	normals.resize(vertices.size())
	var indices := PackedInt32Array()
	if arrays[Mesh.ARRAY_INDEX] is PackedInt32Array:
		indices = arrays[Mesh.ARRAY_INDEX]
	var has_indices := indices.size() > 0
	var count := indices.size() if has_indices else vertices.size()
	for t in range(0, count, 3):
		var a: int = indices[t] if has_indices else t
		var b: int = indices[t + 1] if has_indices else t + 1
		var c: int = indices[t + 2] if has_indices else t + 2
		# Godot's front faces are clockwise, so this cross product points outward.
		var face := (vertices[c] - vertices[a]).cross(vertices[b] - vertices[a])
		normals[a] += face
		normals[b] += face
		normals[c] += face
	for i in normals.size():
		normals[i] = normals[i].normalized()
	arrays[Mesh.ARRAY_NORMAL] = normals
	var mesh: ArrayMesh = target.mesh
	mesh.clear_surfaces()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	if target.material:
		mesh.surface_set_material(0, target.material)
