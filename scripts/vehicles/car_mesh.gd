class_name CarMesh
extends RefCounted
## Builds low-poly placeholder car meshes (body, cabin, windows, lights, wheels) as one
## ArrayMesh, so each car is a single draw call. Panels are split into a grid of small
## quads so CarDamage has vertices to push in when the car gets dented.
##
## The nose points along -Z (what Node3D.look_at() aims at).

const LENGTH := 4.6
const PANEL_SIZE := 0.4  ## metres per grid cell on each face

static var _material: StandardMaterial3D


static func build(paint: Color, police: bool = false) -> ArrayMesh:
	var bucket := CityBuilder.MeshBucket.new()
	var glass := Color(0.08, 0.1, 0.13)
	var tire := Color(0.05, 0.05, 0.05)
	box(bucket, Vector3(0, 0.35, 0), Vector3(1.85, 0.62, LENGTH), paint)
	box(bucket, Vector3(0, 0.97, 0.25), Vector3(1.6, 0.55, 2.3), glass)
	box(bucket, Vector3(0, 1.52, 0.3), Vector3(1.5, 0.06, 2.0), paint)
	box(bucket, Vector3(0, 0.6, -LENGTH * 0.5 - 0.01), Vector3(1.5, 0.12, 0.04), Color(1.0, 0.95, 0.8))  # headlights
	box(bucket, Vector3(0, 0.62, LENGTH * 0.5 + 0.01), Vector3(1.6, 0.12, 0.04), Color(0.8, 0.05, 0.05))  # tail lights
	if police:
		# Miami-Dade style: white car, green stripe, red/blue light bar.
		box(bucket, Vector3(0, 0.62, 0), Vector3(1.87, 0.14, LENGTH - 0.6), Color(0.05, 0.45, 0.25))
		box(bucket, Vector3(-0.35, 1.58, 0.3), Vector3(0.6, 0.14, 0.3), Color(0.9, 0.1, 0.1))
		box(bucket, Vector3(0.35, 1.58, 0.3), Vector3(0.6, 0.14, 0.3), Color(0.1, 0.25, 0.95))
	for x: float in [-0.85, 0.85]:
		for z: float in [-1.45, 1.45]:
			box(bucket, Vector3(x, 0.0, z), Vector3(0.28, 0.66, 0.66), tire)
	return bucket.to_mesh(material())


static func material() -> StandardMaterial3D:
	if _material == null:
		_material = StandardMaterial3D.new()
		_material.vertex_color_use_as_albedo = true
		_material.vertex_color_is_srgb = true
		_material.roughness = 0.45
	return _material


## Box resting on `base` (bottom centre), each face split into PANEL_SIZE cells.
static func box(bucket: CityBuilder.MeshBucket, base: Vector3, size: Vector3, color: Color) -> void:
	var h := size * 0.5
	var c := base + Vector3(0, h.y, 0)
	# Each face: centre, two half-axes spanning it, outward normal.
	var faces: Array = [
		[c + Vector3(0, h.y, 0), Vector3(h.x, 0, 0), Vector3(0, 0, h.z), Vector3.UP],
		[c + Vector3(0, 0, -h.z), Vector3(h.x, 0, 0), Vector3(0, h.y, 0), Vector3.FORWARD],
		[c + Vector3(0, 0, h.z), Vector3(h.x, 0, 0), Vector3(0, h.y, 0), Vector3.BACK],
		[c + Vector3(h.x, 0, 0), Vector3(0, 0, h.z), Vector3(0, h.y, 0), Vector3.RIGHT],
		[c + Vector3(-h.x, 0, 0), Vector3(0, 0, h.z), Vector3(0, h.y, 0), Vector3.LEFT],
	]
	for face in faces:
		var center: Vector3 = face[0]
		var u: Vector3 = face[1]
		var v: Vector3 = face[2]
		var nu := maxi(1, ceili(u.length() * 2.0 / PANEL_SIZE))
		var nv := maxi(1, ceili(v.length() * 2.0 / PANEL_SIZE))
		for i in nu:
			for j in nv:
				var u0 := -1.0 + 2.0 * i / nu
				var u1 := -1.0 + 2.0 * (i + 1) / nu
				var v0 := -1.0 + 2.0 * j / nv
				var v1 := -1.0 + 2.0 * (j + 1) / nv
				bucket.add_quad(center + u * u0 + v * v0, center + u * u1 + v * v0,
					center + u * u1 + v * v1, center + u * u0 + v * v1, color, face[3])
