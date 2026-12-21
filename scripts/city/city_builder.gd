class_name CityBuilder
extends Node3D
## Builds the whole city at startup from a layout JSON file:
## water, land, roads (sidewalks, lane markings, bridges), a street grid per
## district, buildings, palm trees and landmarks.
##
## Why generate instead of placing everything by hand? The city is thousands of
## objects. One data file keeps scenes small, makes the layout easy to change,
## and lets the map screen draw exactly the roads the player drives on.
##
## Performance:
## - Road/land geometry is merged into one mesh per 400 m tile: few draw calls,
##   and tiles off-screen are skipped by frustum culling.
## - Buildings, palms and props use MultiMesh: thousands of copies in one draw call.

const TILE_SIZE := 400.0
const CHUNK_LENGTH := 8.0          ## roads are cut into pieces this long (metres)
const ROAD_Y := 0.08               ## road surface height above the land
const SIDEWALK_Y := 0.04
const MARKING_Y := 0.1
const LAND_DEPTH := 4.0            ## height of the seawall below the land edge
const WATER_Y := -1.2
const BRIDGE_DECK_THICKNESS := 0.8
const RAIL_HEIGHT := 1.0
const PILLAR_SPACING := 24.0
const MAX_BUILDINGS := 6000

const COLOR_ASPHALT := Color(0.16, 0.16, 0.18)
const COLOR_SIDEWALK := Color(0.62, 0.6, 0.56)
const COLOR_CONCRETE := Color(0.68, 0.66, 0.62)
const COLOR_YELLOW := Color(0.95, 0.78, 0.2)
const COLOR_WHITE := Color(0.92, 0.92, 0.9)
const LAND_COLORS := {
	"grass": Color(0.42, 0.52, 0.32),
	"urban": Color(0.55, 0.55, 0.5),
	"concrete": Color(0.58, 0.58, 0.56),
	"sand": Color(0.86, 0.77, 0.58),
}

@export_file("*.json") var layout_path: String = "res://data/city/bay_harbor.json"

var layout: CityLayout
var player_spawn: Vector3 = Vector3.ZERO
var car_spawn: Transform3D = Transform3D.IDENTITY
## Every road including generated streets: { name, type, points, normals, dist, half, outer, ... }
var roads: Array[Dictionary] = []
var stats: Dictionary = {}

var _rng := RandomNumberGenerator.new()
var _road_hash := SpatialHash.new(40.0)
var _building_hash := SpatialHash.new(40.0)
var _buckets: Dictionary = {}              ## category -> { tile Vector2i -> MeshBucket }
var _buildings: Dictionary = {}            ## tile -> Array of [Transform3D, Color, glass]
var _palms: Dictionary = {}                ## tile -> Array of [trunk Transform3D, crown Transform3D]
var _props: Array = []                     ## [Transform3D, Color] boxes: containers, boats
var _collision_faces := PackedVector3Array()
var _collision_boxes: Array = []           ## [Transform3D, Vector3 size]
var _materials: Dictionary = {}


## Collects triangles (with per-vertex colour) and turns them into one ArrayMesh.
class MeshBucket:
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()

	func add_triangle(a: Vector3, b: Vector3, c: Vector3, n: Vector3, color: Color) -> void:
		vertices.append(a)
		vertices.append(b)
		vertices.append(c)
		for i in 3:
			normals.append(n)
			colors.append(color)

	## Corners in order around the quad. Normal is computed (facing up) if not given.
	func add_quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, color: Color, n: Vector3 = Vector3.ZERO) -> void:
		if n == Vector3.ZERO:
			n = (b - a).cross(d - a).normalized()
			if n.y < 0.0:
				n = -n
		add_triangle(a, b, c, n, color)
		add_triangle(a, c, d, n, color)

	func to_mesh(material: Material) -> ArrayMesh:
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = vertices
		arrays[Mesh.ARRAY_NORMAL] = normals
		arrays[Mesh.ARRAY_COLOR] = colors
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		mesh.surface_set_material(0, material)
		return mesh


func _ready() -> void:
	build()


func build() -> void:
	var start_ms := Time.get_ticks_msec()
	layout = CityLayout.load_from_file(layout_path)
	if layout == null:
		return
	_rng.seed = layout.random_seed

	_make_materials()
	_build_water()
	_build_land()

	for entry in layout.roads:
		_add_road(entry.name, entry.type, entry.points)
	var arterial_count := roads.size()
	for points in _generate_grid_streets():
		_add_road("", "street", points)

	for road in roads:
		_build_road(road)

	_build_landmarks()
	_place_buildings()
	_place_palms()
	_commit()

	player_spawn = _v3(layout.player_spawn, 0.6)
	car_spawn = Transform3D(Basis(Vector3.UP, deg_to_rad(layout.car_yaw_degrees)), _v3(layout.car_spawn, 0.6))

	stats["roads"] = roads.size()
	stats["arterial_roads"] = arterial_count
	stats["generated_streets"] = roads.size() - arterial_count
	stats["build_ms"] = Time.get_ticks_msec() - start_ms
	print("City '%s' built in %d ms: %s" % [layout.city_name, stats.build_ms, stats])


# --- Materials -----------------------------------------------------------------

func _make_materials() -> void:
	var vertex_colored := StandardMaterial3D.new()
	vertex_colored.vertex_color_use_as_albedo = true
	vertex_colored.vertex_color_is_srgb = true  # our colours are normal sRGB picks, not linear light
	vertex_colored.roughness = 0.92
	vertex_colored.cull_mode = BaseMaterial3D.CULL_DISABLED
	_materials["ground"] = vertex_colored
	_materials["marking"] = vertex_colored

	var building := ShaderMaterial.new()
	building.shader = load("res://assets/shaders/building.gdshader")
	_materials["building"] = building

	var trunk := StandardMaterial3D.new()
	trunk.albedo_color = Color(0.52, 0.42, 0.32)
	trunk.roughness = 1.0
	_materials["palm_trunk"] = trunk

	var noise := FastNoiseLite.new()
	noise.frequency = 0.03
	var noise_texture := NoiseTexture2D.new()
	noise_texture.width = 512
	noise_texture.height = 512
	noise_texture.seamless = true
	noise_texture.as_normal_map = true
	noise_texture.bump_strength = 6.0
	noise_texture.noise = noise
	var water := ShaderMaterial.new()
	water.shader = load("res://assets/shaders/water.gdshader")
	water.set_shader_parameter("normal_noise", noise_texture)
	_materials["water"] = water


# --- Water and land --------------------------------------------------------------

func _build_water() -> void:
	var plane := PlaneMesh.new()
	plane.size = Vector2(9000, 9000)
	var water := MeshInstance3D.new()
	water.name = "Water"
	water.mesh = plane
	water.material_override = _materials.water
	water.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var center := layout.land_bounds().get_center()
	water.position = Vector3(center.x, WATER_Y, center.y)
	add_child(water)


func _build_land() -> void:
	var bucket := MeshBucket.new()
	var failures := 0
	for entry in layout.land:
		var polygon: PackedVector2Array = entry.polygon
		var color: Color = LAND_COLORS.get(entry.type, LAND_COLORS.grass)
		var indices := Geometry2D.triangulate_polygon(polygon)
		if indices.is_empty():
			failures += 1
			push_warning("Could not triangulate land polygon '%s' (check it does not cross itself)" % entry.name)
			continue
		for i in range(0, indices.size(), 3):
			var a := _v3(polygon[indices[i]], 0.0)
			var b := _v3(polygon[indices[i + 1]], 0.0)
			var c := _v3(polygon[indices[i + 2]], 0.0)
			bucket.add_triangle(a, b, c, Vector3.UP, color)
			_collision_faces.append_array(PackedVector3Array([a, b, c]))

		# Seawall around the coastline so the land looks like a solid slab, not paper.
		var wall_color := COLOR_CONCRETE.darkened(0.25)
		for i in polygon.size():
			var p := polygon[i]
			var q := polygon[(i + 1) % polygon.size()]
			var edge := (q - p).normalized()
			var outward := Vector2(edge.y, -edge.x)
			if Geometry2D.is_point_in_polygon((p + q) * 0.5 + outward * 0.5, polygon):
				outward = -outward
			var top_a := _v3(p, 0.0)
			var top_b := _v3(q, 0.0)
			var down := Vector3.DOWN * LAND_DEPTH
			bucket.add_quad(top_a, top_b, top_b + down, top_a + down, wall_color, Vector3(outward.x, 0.0, outward.y))

	var land := MeshInstance3D.new()
	land.name = "Land"
	land.mesh = bucket.to_mesh(_materials.ground)
	land.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(land)
	stats["land_triangulation_failures"] = failures


# --- Roads -------------------------------------------------------------------------

func _add_road(road_name: String, type: String, raw: PackedVector3Array) -> void:
	if raw.size() < 2:
		return
	var info: Dictionary = layout.road_types.get(type, {})
	var width := float(info.get("width", 9.0))
	var sidewalk := float(info.get("sidewalk", 0.0))
	var half := width * 0.5

	# Extend both ends by half a road width so roads meeting at a corner overlap cleanly.
	var points := raw.duplicate()
	var last := points.size() - 1
	points[0] += _flat_direction(points[1], points[0]) * half
	points[last] += _flat_direction(points[last - 1], points[last]) * half

	points = _resample(points, CHUNK_LENGTH)
	var dist := PackedFloat32Array([0.0])
	for i in range(1, points.size()):
		dist.append(dist[i - 1] + Vector2(points[i].x - points[i - 1].x, points[i].z - points[i - 1].z).length())

	var road := {
		"name": road_name,
		"type": type,
		"index": roads.size(),
		"half": half,
		"sidewalk": sidewalk,
		"outer": half + sidewalk,
		"lanes": int(info.get("lanes_per_side", 1)),
		"highway": type == "highway",
		"points": points,
		"normals": _lateral_normals(points),
		"dist": dist,
	}
	roads.append(road)

	for i in points.size() - 1:
		var a := Vector2(points[i].x, points[i].z)
		var b := Vector2(points[i + 1].x, points[i + 1].z)
		var segment := {"a": a, "b": b, "half": half, "outer": half + sidewalk, "road": road.index, "highway": road.highway}
		_road_hash.insert(Rect2(a, Vector2.ZERO).expand(b).grow(half + sidewalk), segment)


func _build_road(road: Dictionary) -> void:
	var points: PackedVector3Array = road.points
	var half: float = road.half
	var outer: float = road.outer
	var since_pillar := PILLAR_SPACING
	for i in points.size() - 1:
		var mid := (points[i] + points[i + 1]) * 0.5
		var bucket := _bucket("ground", mid)
		_strip(bucket, road, i, -half, half, ROAD_Y, COLOR_ASPHALT, true)
		if road.sidewalk > 0.0:
			_strip(bucket, road, i, -outer, -half, SIDEWALK_Y, COLOR_SIDEWALK, true)
			_strip(bucket, road, i, half, outer, SIDEWALK_Y, COLOR_SIDEWALK, true)

		var over_water := not layout.is_on_land(Vector2(mid.x, mid.z))
		if over_water or mid.y > 1.0:
			_bridge_chunk(bucket, road, i)
			since_pillar += Vector2(points[i + 1].x - points[i].x, points[i + 1].z - points[i].z).length()
			if since_pillar >= PILLAR_SPACING:
				_pillars(bucket, road, i)
				since_pillar = 0.0

	_build_markings(road)
	_end_barriers(road)


## A flat strip between two sideways offsets, for chunk i of a road.
func _strip(bucket: MeshBucket, road: Dictionary, i: int, off_a: float, off_b: float, y: float, color: Color, collide: bool) -> void:
	var a0 := _offset_point(road, i, off_a, y)
	var b0 := _offset_point(road, i, off_b, y)
	var a1 := _offset_point(road, i + 1, off_a, y)
	var b1 := _offset_point(road, i + 1, off_b, y)
	bucket.add_quad(a0, b0, b1, a1, color)
	if collide:
		_collision_faces.append_array(PackedVector3Array([a0, b0, b1, a0, b1, a1]))


func _bridge_chunk(bucket: MeshBucket, road: Dictionary, i: int) -> void:
	var outer: float = road.outer
	var l0 := _offset_point(road, i, -outer, ROAD_Y)
	var l1 := _offset_point(road, i + 1, -outer, ROAD_Y)
	var r0 := _offset_point(road, i, outer, ROAD_Y)
	var r1 := _offset_point(road, i + 1, outer, ROAD_Y)
	var n2: Vector2 = road.normals[i].normalized()
	var right := Vector3(n2.x, 0.0, n2.y)
	var down := Vector3.DOWN * BRIDGE_DECK_THICKNESS
	var up := Vector3.UP * RAIL_HEIGHT

	bucket.add_quad(l0 + down, r0 + down, r1 + down, l1 + down, COLOR_CONCRETE.darkened(0.35), Vector3.DOWN)
	bucket.add_quad(l0, l1, l1 + down, l0 + down, COLOR_CONCRETE, -right)
	bucket.add_quad(r0, r1, r1 + down, r0 + down, COLOR_CONCRETE, right)
	# Guard rails keep cars from driving off into the water.
	bucket.add_quad(l0, l1, l1 + up, l0 + up, COLOR_CONCRETE, right)
	bucket.add_quad(r0, r1, r1 + up, r0 + up, COLOR_CONCRETE, -right)
	_collision_faces.append_array(PackedVector3Array([l0, l1, l1 + up, l0, l1 + up, l0 + up]))
	_collision_faces.append_array(PackedVector3Array([r0, r1, r1 + up, r0, r1 + up, r0 + up]))


func _pillars(bucket: MeshBucket, road: Dictionary, i: int) -> void:
	var p: Vector3 = road.points[i]
	var n: Vector2 = road.normals[i].normalized()
	var offsets: Array = [0.0] if road.half < 6.0 else [-road.half * 0.6, road.half * 0.6]
	for off in offsets:
		var base := Vector3(p.x + n.x * off, WATER_Y - 3.0, p.z + n.y * off)
		var height := p.y + ROAD_Y - BRIDGE_DECK_THICKNESS - base.y
		_add_box(bucket, base, Vector3(1.4, height, 1.4), atan2(-n.y, n.x), COLOR_CONCRETE.darkened(0.15))


func _build_markings(road: Dictionary) -> void:
	var half: float = road.half
	var lanes: int = road.lanes
	var lines: Array = []  # [offset, width, color, dashed]
	match road.type:
		"highway":
			lines = [[-0.25, 0.18, COLOR_YELLOW, false], [0.25, 0.18, COLOR_YELLOW, false],
				[-(half - 0.5), 0.2, COLOR_WHITE, false], [half - 0.5, 0.2, COLOR_WHITE, false]]
			var lane_width := (half - 0.6) / lanes
			for k in range(1, lanes):
				lines.append([-(0.3 + k * lane_width), 0.15, COLOR_WHITE, true])
				lines.append([0.3 + k * lane_width, 0.15, COLOR_WHITE, true])
		"boulevard":
			lines = [[-0.2, 0.15, COLOR_YELLOW, false], [0.2, 0.15, COLOR_YELLOW, false]]
			var lane_width := half / lanes
			for k in range(1, lanes):
				lines.append([-k * lane_width, 0.15, COLOR_WHITE, true])
				lines.append([k * lane_width, 0.15, COLOR_WHITE, true])
		_:
			lines = [[0.0, 0.15, COLOR_YELLOW, false]]

	var points: PackedVector3Array = road.points
	for line in lines:
		var offset: float = line[0]
		var w: float = line[1] * 0.5
		if line[3]:
			var total: float = road.dist[road.dist.size() - 1]
			var d := 2.0
			while d + 4.0 < total:
				var s0 := _sample(road, d)
				var s1 := _sample(road, d + 4.0)
				var center: Vector3 = (s0.pos + s1.pos) * 0.5 + Vector3(s0.normal.x, 0.0, s0.normal.y) * offset
				if not _inside_other_road(Vector2(center.x, center.z), road.index):
					var bucket := _bucket("marking", center)
					var n0 := Vector3(s0.normal.x, 0.0, s0.normal.y)
					var lift := Vector3.UP * MARKING_Y
					bucket.add_quad(s0.pos + n0 * (offset - w) + lift, s0.pos + n0 * (offset + w) + lift,
						s1.pos + n0 * (offset + w) + lift, s1.pos + n0 * (offset - w) + lift, line[2])
				d += 12.0
		else:
			for i in points.size() - 1:
				var mid := (_offset_point(road, i, offset, 0.0) + _offset_point(road, i + 1, offset, 0.0)) * 0.5
				if _inside_other_road(Vector2(mid.x, mid.z), road.index):
					continue
				_strip(_bucket("marking", mid), road, i, offset - w, offset + w, MARKING_Y, line[2], false)


## Concrete barriers where a road ends over water (e.g. the highway at the map edge).
func _end_barriers(road: Dictionary) -> void:
	var points: PackedVector3Array = road.points
	for end in [0, points.size() - 1]:
		var p: Vector3 = points[end]
		if layout.is_on_land(Vector2(p.x, p.z)):
			continue
		var n: Vector2 = road.normals[end].normalized()
		var size := Vector3(road.outer * 2.0 + 1.0, 1.2, 1.0)
		var yaw := atan2(-n.y, n.x)
		var base := Vector3(p.x, p.y + ROAD_Y, p.z)
		_add_box(_bucket("ground", p), base, size, yaw, Color(0.8, 0.2, 0.15))
		_add_collision_box(base, size, yaw)


## True if p lies on the surface of a different road (used to skip markings in intersections).
func _inside_other_road(p: Vector2, road_index: int) -> bool:
	for seg in _road_hash.query(Rect2(p, Vector2.ZERO)):
		if seg.road != road_index and Geometry2D.get_closest_point_to_segment(p, seg.a, seg.b).distance_to(p) < seg.half + 0.3:
			return true
	return false


# --- Street grid -------------------------------------------------------------------

## Fills each district with a grid of local streets, clipped to land and the district.
func _generate_grid_streets() -> Array[PackedVector3Array]:
	var result: Array[PackedVector3Array] = []
	var info: Dictionary = layout.road_types.get("street", {})
	var street_outer := float(info.get("width", 9.0)) * 0.5 + float(info.get("sidewalk", 2.5))
	for district in layout.districts:
		var spacing: float = district.grid_spacing
		if spacing <= 0.0:
			continue
		var to_world := Transform2D(deg_to_rad(district.grid_angle), Vector2.ZERO)
		var local_polygon: PackedVector2Array = to_world.affine_inverse() * district.polygon
		var bounds := _bounds(local_polygon)
		var x0 := floorf(bounds.position.x / spacing) * spacing
		var x1 := ceilf(bounds.end.x / spacing) * spacing
		var y0 := floorf(bounds.position.y / spacing) * spacing
		var y1 := ceilf(bounds.end.y / spacing) * spacing
		var y := y0
		while y <= y1:
			_grid_line(result, district, to_world, Vector2(x0, y), Vector2(x1, y), spacing, street_outer)
			y += spacing
		var x := x0
		while x <= x1:
			_grid_line(result, district, to_world, Vector2(x, y0), Vector2(x, y1), spacing, street_outer)
			x += spacing
	return result


func _grid_line(result: Array[PackedVector3Array], district: Dictionary, to_world: Transform2D, from: Vector2, to: Vector2, spacing: float, street_outer: float) -> void:
	var steps := roundi(from.distance_to(to) / spacing)
	var current := PackedVector3Array()
	for s in steps:
		var a: Vector2 = to_world * from.lerp(to, float(s) / steps)
		var b: Vector2 = to_world * from.lerp(to, float(s + 1) / steps)
		if _grid_segment_ok(a, b, district.polygon, street_outer):
			if current.is_empty():
				current.append(_v3(a, 0.0))
			current.append(_v3(b, 0.0))
		else:
			_finish_street(result, current, spacing)
			current = PackedVector3Array()
	_finish_street(result, current, spacing)


func _finish_street(result: Array[PackedVector3Array], points: PackedVector3Array, spacing: float) -> void:
	if points.size() < 2:
		return
	# Stretch dead ends to meet a nearby main road so the grid connects to it.
	points[0] = _extend_to_road(points[0], points[1], spacing)
	var last := points.size() - 1
	points[last] = _extend_to_road(points[last], points[last - 1], spacing)
	result.append(points)


func _extend_to_road(end: Vector3, previous: Vector3, reach: float) -> Vector3:
	var from := Vector2(end.x, end.z)
	var to := from + (from - Vector2(previous.x, previous.z)).normalized() * reach
	var best := from
	var best_distance := INF
	for seg in _road_hash.query(Rect2(from, Vector2.ZERO).expand(to)):
		var hit: Variant = Geometry2D.segment_intersects_segment(from, to, seg.a, seg.b)
		if hit != null and from.distance_to(hit) < best_distance:
			best_distance = from.distance_to(hit)
			best = hit
	if best_distance == INF or not layout.is_on_land((from + best) * 0.5):
		return end
	return _v3(best, 0.0)


func _grid_segment_ok(a: Vector2, b: Vector2, polygon: PackedVector2Array, street_outer: float) -> bool:
	var samples: Array[Vector2] = [a, a.lerp(b, 0.25), a.lerp(b, 0.5), a.lerp(b, 0.75), b]
	for p in samples:
		if not Geometry2D.is_point_in_polygon(p, polygon) or not layout.is_on_land(p) or layout.is_reserved(p, street_outer):
			return false

	var direction := (b - a).normalized()
	var mid := (a + b) * 0.5
	for seg in _road_hash.query(Rect2(a, Vector2.ZERO).expand(b).grow(40.0)):
		if seg.highway:
			# Keep local streets well away from the highway.
			for p in samples:
				if Geometry2D.get_closest_point_to_segment(p, seg.a, seg.b).distance_to(p) < seg.outer + street_outer + 12.0:
					return false
		else:
			# Skip streets that would run right alongside an existing road.
			var along := absf((seg.b - seg.a).normalized().dot(direction))
			if along > 0.8 and Geometry2D.get_closest_point_to_segment(mid, seg.a, seg.b).distance_to(mid) < seg.outer + street_outer + 8.0:
				return false
	return true


# --- Buildings -----------------------------------------------------------------------

## Walks along both sides of every street and lines it with buildings in the
## style of the district they fall in.
func _place_buildings() -> void:
	var count := 0
	for road in roads:
		if road.highway:
			continue
		var total: float = road.dist[road.dist.size() - 1]
		for side: float in [-1.0, 1.0]:
			var d := 0.0
			while d < total and count < MAX_BUILDINGS:
				var sample := _sample(road, d)
				var pos := Vector2(sample.pos.x, sample.pos.z)
				var normal: Vector2 = sample.normal * side
				var district := layout.district_at(pos + normal * (road.outer + 8.0))
				if district.is_empty() or not layout.styles.has(district.style):
					d += 10.0
					continue
				var style: Dictionary = layout.styles[district.style]
				var w := _rng.randf_range(style.width[0], style.width[1])
				var depth := _rng.randf_range(style.depth[0], style.depth[1])
				var center: Vector2 = pos + normal * (road.outer + float(style.setback) + depth * 0.5) + sample.dir * (w * 0.5)
				if _can_place_building(center, sample.dir, w, depth):
					# height_bias > 1 makes tall buildings rarer.
					var height := lerpf(style.height[0], style.height[1], pow(_rng.randf(), float(style.get("height_bias", 1.0))))
					var colors: Array = style.colors
					var color := Color.html(colors[_rng.randi() % colors.size()]).lightened(_rng.randf() * 0.08)
					var glass := clampf(float(style.glass) + _rng.randf_range(-0.1, 0.1), 0.0, 1.0)
					_add_building(center, sample.dir, w, depth, height, color, glass)
					count += 1
					d += w + float(style.gap)
				else:
					d += 5.0
	stats["buildings"] = count


func _can_place_building(center: Vector2, direction: Vector2, w: float, depth: float) -> bool:
	var normal := Vector2(-direction.y, direction.x)
	var hw := direction * (w * 0.5)
	var hd := normal * (depth * 0.5)
	var points: Array[Vector2] = [center, center + hw + hd, center + hw - hd, center - hw + hd, center - hw - hd, center + hw, center - hw]
	for p in points:
		if not layout.is_on_land(p) or layout.is_reserved(p, 2.0):
			return false

	var bounds := Rect2(center, Vector2.ZERO).grow(maxf(w, depth))
	for seg in _road_hash.query(bounds):
		for p in points:
			if Geometry2D.get_closest_point_to_segment(p, seg.a, seg.b).distance_to(p) < seg.outer + 0.5:
				return false

	for other in _building_hash.query(bounds):
		for p in points:
			if _point_in_footprint(p, other):
				return false
		for corner in other.corners:
			if _point_in_footprint(corner, {"center": center, "dir": direction, "w": w, "d": depth}):
				return false
	return true


func _point_in_footprint(p: Vector2, footprint: Dictionary) -> bool:
	var local: Vector2 = p - footprint.center
	var u := absf(local.dot(footprint.dir))
	var v := absf(local.dot(Vector2(-footprint.dir.y, footprint.dir.x)))
	return u <= footprint.w * 0.5 and v <= footprint.d * 0.5


func _add_building(center: Vector2, direction: Vector2, w: float, depth: float, height: float, color: Color, glass: float) -> void:
	var yaw := atan2(-direction.y, direction.x)  # local +X runs along the street
	var basis := Basis(Vector3.UP, yaw)
	var transform := Transform3D(basis * Basis.from_scale(Vector3(w, height, depth)), Vector3(center.x, height * 0.5, center.y))
	var tile := _tile_of(Vector3(center.x, 0.0, center.y))
	if not _buildings.has(tile):
		_buildings[tile] = []
	_buildings[tile].append([transform, color, glass])
	_register_footprint(center, direction, w, depth)
	_collision_boxes.append([Transform3D(basis, Vector3(center.x, height * 0.5, center.y)), Vector3(w, height, depth)])


func _register_footprint(center: Vector2, direction: Vector2, w: float, depth: float) -> void:
	var normal := Vector2(-direction.y, direction.x)
	var hw := direction * (w * 0.5)
	var hd := normal * (depth * 0.5)
	var footprint := {
		"center": center, "dir": direction, "w": w, "d": depth,
		"corners": [center + hw + hd, center + hw - hd, center - hw + hd, center - hw - hd],
	}
	_building_hash.insert(Rect2(center, Vector2.ZERO).grow(maxf(w, depth) * 0.75), footprint)


# --- Palms ---------------------------------------------------------------------------

func _place_palms() -> void:
	var count := 0
	for road in roads:
		if road.highway or road.sidewalk <= 0.0:
			continue
		var total: float = road.dist[road.dist.size() - 1]
		var spacing := 16.0 if road.type == "boulevard" else 22.0
		for side: float in [-1.0, 1.0]:
			var d := _rng.randf_range(4.0, spacing)
			while d < total:
				var sample := _sample(road, d)
				var normal: Vector2 = sample.normal * side
				var pos: Vector2 = Vector2(sample.pos.x, sample.pos.z) + normal * (road.outer - 0.7)
				var district := layout.district_at(pos)
				var wants_palms: bool = road.type == "boulevard" or (not district.is_empty() and layout.styles.get(district.style, {}).get("palms", false))
				if wants_palms and layout.is_on_land(pos) and not _inside_other_road(pos, road.index) and not layout.is_reserved(pos):
					_add_palm(pos)
					count += 1
				d += spacing * _rng.randf_range(0.8, 1.2)
	stats["palms"] = count


func _add_palm(pos: Vector2) -> void:
	var height := _rng.randf_range(6.0, 10.0)
	var lean_axis := Vector3(_rng.randf_range(-1, 1), 0, _rng.randf_range(-1, 1)).normalized()
	var lean := Basis(lean_axis, _rng.randf_range(0.0, 0.12)) if lean_axis != Vector3.ZERO else Basis()
	var base := Vector3(pos.x, SIDEWALK_Y, pos.y)
	var trunk := Transform3D(lean * Basis.from_scale(Vector3(1.0, height, 1.0)), base + lean * Vector3(0, height * 0.5, 0))
	var crown_scale := _rng.randf_range(0.9, 1.2)
	var crown := Transform3D(Basis(Vector3.UP, _rng.randf() * TAU) * Basis.from_scale(Vector3.ONE * crown_scale), base + lean * Vector3(0, height, 0))
	var tile := _tile_of(base)
	if not _palms.has(tile):
		_palms[tile] = []
	_palms[tile].append([trunk, crown])


func _make_palm_crown_mesh() -> ArrayMesh:
	var bucket := MeshBucket.new()
	var green := Color(0.3, 0.55, 0.24)
	for k in 7:
		var yaw := TAU * k / 7.0
		var dir := Vector3(sin(yaw), 0.0, cos(yaw))
		var side := Vector3(dir.z, 0.0, -dir.x) * 0.35
		var mid := dir * 1.4 + Vector3.UP * 0.25
		var tip := dir * 2.6 + Vector3.DOWN * 0.7
		bucket.add_quad(-side * 0.3, side * 0.3, mid + side, mid - side, green)
		bucket.add_quad(mid - side, mid + side, tip + side * 0.2, tip - side * 0.2, green.darkened(0.15))
	return bucket.to_mesh(_materials.ground)


# --- Landmarks -----------------------------------------------------------------------

func _build_landmarks() -> void:
	for landmark in layout.landmarks:
		match landmark.type:
			"police_department":
				_build_police_department(landmark)
			"hospital":
				_build_hospital(landmark)
			"parking_lot":
				_build_parking_lot(landmark)
			"crane":
				_build_crane(landmark)
			"containers":
				_build_containers(landmark)
			"pier":
				_build_pier(landmark)
			"boats":
				_build_boats(landmark)


func _build_police_department(landmark: Dictionary) -> void:
	var at: Vector2 = landmark.at
	var size := Vector3(landmark.size[0], landmark.size[1], landmark.size[2])
	var base := _v3(at, 0.0)
	var bucket := _bucket("ground", base)
	_add_box(bucket, base, size, 0.0, Color(0.93, 0.92, 0.88))
	_add_box(bucket, base + Vector3.UP * (size.y - 2.0), Vector3(size.x + 0.4, 1.2, size.z + 0.4), 0.0, Color(0.12, 0.25, 0.5))
	# Entrance canopy on the north side (facing the parking lot).
	_add_box(bucket, base + Vector3(0, 3.2, -size.z * 0.5 - 2.0), Vector3(10, 0.4, 4), 0.0, Color(0.12, 0.25, 0.5))
	# Flag pole
	var pole_base := base + Vector3(size.x * 0.5 - 3.0, 0, -size.z * 0.5 - 5.0)
	_add_box(bucket, pole_base, Vector3(0.2, 14, 0.2), 0.0, Color(0.8, 0.8, 0.8))
	_add_box(bucket, pole_base + Vector3(0.9, 12, 0), Vector3(1.6, 1.0, 0.05), 0.0, Color(0.15, 0.25, 0.6))
	_add_collision_box(base, size, 0.0)
	_register_footprint(at, Vector2.RIGHT, size.x, size.z)
	_add_sign(landmark.name.to_upper(), base + Vector3(0, size.y - 4.0, -size.z * 0.5 - 0.1), Color(0.1, 0.2, 0.45), 64)


func _build_hospital(landmark: Dictionary) -> void:
	var at: Vector2 = landmark.at
	var size := Vector3(landmark.size[0], landmark.size[1], landmark.size[2])
	var base := _v3(at, 0.0)
	var bucket := _bucket("ground", base)
	_add_box(bucket, base, size, 0.0, Color(0.95, 0.95, 0.95))
	_add_box(bucket, base + Vector3.UP * size.y, Vector3(8, 0.6, 2.4), 0.0, Color(0.85, 0.1, 0.1))
	_add_box(bucket, base + Vector3.UP * size.y, Vector3(2.4, 0.6, 8), 0.0, Color(0.85, 0.1, 0.1))
	_add_collision_box(base, size, 0.0)
	_register_footprint(at, Vector2.RIGHT, size.x, size.z)
	_add_sign("HOSPITAL", base + Vector3(0, size.y - 3.0, -size.z * 0.5 - 0.1), Color(0.8, 0.1, 0.1), 96)


func _build_parking_lot(landmark: Dictionary) -> void:
	var at: Vector2 = landmark.at
	var hx := float(landmark.size[0]) * 0.5
	var hz := float(landmark.size[2]) * 0.5
	var y := ROAD_Y
	var a := Vector3(at.x - hx, y, at.y - hz)
	var b := Vector3(at.x + hx, y, at.y - hz)
	var c := Vector3(at.x + hx, y, at.y + hz)
	var d := Vector3(at.x - hx, y, at.y + hz)
	_bucket("ground", a).add_quad(a, b, c, d, COLOR_ASPHALT.lightened(0.05))
	_collision_faces.append_array(PackedVector3Array([a, b, c, a, c, d]))
	# Parking stall lines along the south (building) side.
	var marking := _bucket("marking", a)
	var x := -hx + 2.0
	while x <= hx - 2.0:
		var p0 := Vector3(at.x + x - 0.06, MARKING_Y, at.y + hz - 5.5)
		var p1 := Vector3(at.x + x + 0.06, MARKING_Y, at.y + hz - 5.5)
		marking.add_quad(p0, p1, p1 + Vector3(0, 0, 5.0), p0 + Vector3(0, 0, 5.0), COLOR_WHITE)
		x += 3.0


func _build_crane(landmark: Dictionary) -> void:
	var base := _v3(landmark.at, 0.0)
	var bucket := _bucket("ground", base)
	var color := Color(0.85, 0.38, 0.15)
	_add_box(bucket, base, Vector3(6, 3, 6), 0.0, color.darkened(0.3))
	_add_box(bucket, base + Vector3(0, 3, 0), Vector3(2, 38, 2), 0.0, color)
	_add_box(bucket, base + Vector3(0, 41, -18), Vector3(2, 2, 52), 0.0, color)
	_add_box(bucket, base + Vector3(0, 39, 9), Vector3(4, 4, 6), 0.0, color.darkened(0.2))
	_add_collision_box(base, Vector3(6, 41, 6), 0.0)


func _build_containers(landmark: Dictionary) -> void:
	var rect: Rect2 = landmark.rect
	var palette := [Color(0.75, 0.2, 0.15), Color(0.15, 0.35, 0.6), Color(0.85, 0.6, 0.15), Color(0.2, 0.5, 0.3), Color(0.5, 0.5, 0.5), Color(0.9, 0.9, 0.88)]
	var z := rect.position.y + 3.0
	var row := 0
	while z < rect.end.y - 3.0:
		var x := rect.position.x + 7.0
		while x < rect.end.x - 7.0:
			var stack := _rng.randi_range(1, 3)
			for level in stack:
				var t := Transform3D(Basis.from_scale(Vector3(12.0, 2.6, 2.5)), Vector3(x, 1.3 + level * 2.6, z))
				_props.append([t, palette[_rng.randi() % palette.size()]])
			_add_collision_box(Vector3(x, 0, z), Vector3(12.0, 2.6 * stack, 2.5), 0.0)
			x += 13.0
		row += 1
		z += 2.8 if row % 2 == 1 else 8.0


func _build_pier(landmark: Dictionary) -> void:
	var from: Vector2 = landmark.from
	var to: Vector2 = landmark.to
	var width := float(landmark.get("width", 4.0))
	var direction := (to - from).normalized()
	var length := from.distance_to(to)
	var center := (from + to) * 0.5
	var yaw := atan2(-direction.y, direction.x)
	var base := Vector3(center.x, 0.0, center.y)
	var bucket := _bucket("ground", base)
	var wood := Color(0.55, 0.42, 0.3)
	_add_box(bucket, base, Vector3(length, 0.35, width), yaw, wood)
	_add_collision_box(base, Vector3(length, 0.35, width), yaw)
	var d := 0.0
	while d <= length:
		var p := from + direction * d
		for side: float in [-1.0, 1.0]:
			var post := Vector2(-direction.y, direction.x) * (width * 0.5 - 0.2) * side + p
			_add_box(bucket, Vector3(post.x, WATER_Y - 2.0, post.y), Vector3(0.3, 2.0 - WATER_Y, 0.3), yaw, wood.darkened(0.3))
		d += 6.0


func _build_boats(landmark: Dictionary) -> void:
	var center: Vector2 = landmark.at
	var radius := float(landmark.get("radius", 40.0))
	var placed := 0
	var attempts := 0
	while placed < int(landmark.get("count", 10)) and attempts < 400:
		attempts += 1
		var p := center + Vector2.from_angle(_rng.randf() * TAU) * sqrt(_rng.randf()) * radius
		if layout.is_on_land(p) or _inside_other_road(p, -1):
			continue
		var yaw := _rng.randf() * TAU
		var length := _rng.randf_range(6.0, 12.0)
		var basis := Basis(Vector3.UP, yaw)
		_props.append([Transform3D(basis * Basis.from_scale(Vector3(length * 0.32, 1.0, length)), Vector3(p.x, WATER_Y + 0.4, p.y)), Color(0.96, 0.96, 0.96)])
		_props.append([Transform3D(basis * Basis.from_scale(Vector3(length * 0.24, 0.9, length * 0.35)), Vector3(p.x, WATER_Y + 1.3, p.y) + basis.z * (-length * 0.1)), Color(0.55, 0.7, 0.8)])
		placed += 1


func _add_sign(text: String, position: Vector3, color: Color, font_size: int) -> void:
	var label := Label3D.new()
	label.text = text
	label.font_size = font_size
	label.pixel_size = 0.02
	label.modulate = color
	label.outline_size = 0
	label.position = position
	label.rotation.y = PI  # face north (-Z), toward the street
	add_child(label)


# --- Committing geometry to the scene -----------------------------------------------

func _commit() -> void:
	var roads_node := Node3D.new()
	roads_node.name = "Roads"
	add_child(roads_node)
	for category in _buckets:
		for tile in _buckets[category]:
			var bucket: MeshBucket = _buckets[category][tile]
			if bucket.vertices.is_empty():
				continue
			var mesh_instance := MeshInstance3D.new()
			mesh_instance.name = "%s_%d_%d" % [category, tile.x, tile.y]
			mesh_instance.mesh = bucket.to_mesh(_materials[category])
			mesh_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			if category == "marking":
				mesh_instance.visibility_range_end = 350.0
			roads_node.add_child(mesh_instance)

	var building_mesh := BoxMesh.new()
	var buildings_node := Node3D.new()
	buildings_node.name = "Buildings"
	add_child(buildings_node)
	for tile in _buildings:
		var list: Array = _buildings[tile]
		var multimesh := MultiMesh.new()
		multimesh.transform_format = MultiMesh.TRANSFORM_3D
		multimesh.use_colors = true
		multimesh.use_custom_data = true
		multimesh.mesh = building_mesh
		multimesh.instance_count = list.size()
		for k in list.size():
			multimesh.set_instance_transform(k, list[k][0])
			multimesh.set_instance_color(k, list[k][1])
			multimesh.set_instance_custom_data(k, Color(list[k][2], 0, 0, 0))
		var instance := MultiMeshInstance3D.new()
		instance.name = "Buildings_%d_%d" % [tile.x, tile.y]
		instance.multimesh = multimesh
		instance.material_override = _materials.building
		buildings_node.add_child(instance)

	var trunk_mesh := CylinderMesh.new()
	trunk_mesh.top_radius = 0.13
	trunk_mesh.bottom_radius = 0.22
	trunk_mesh.height = 1.0
	trunk_mesh.radial_segments = 6
	trunk_mesh.rings = 1
	trunk_mesh.material = _materials.palm_trunk
	var crown_mesh := _make_palm_crown_mesh()
	var palms_node := Node3D.new()
	palms_node.name = "Palms"
	add_child(palms_node)
	for tile in _palms:
		var list: Array = _palms[tile]
		for part in 2:
			var multimesh := MultiMesh.new()
			multimesh.transform_format = MultiMesh.TRANSFORM_3D
			if part == 0:
				multimesh.mesh = trunk_mesh
			else:
				multimesh.mesh = crown_mesh
			multimesh.instance_count = list.size()
			for k in list.size():
				multimesh.set_instance_transform(k, list[k][part])
			var instance := MultiMeshInstance3D.new()
			instance.multimesh = multimesh
			instance.visibility_range_end = 450.0
			palms_node.add_child(instance)

	if not _props.is_empty():
		var props_material := StandardMaterial3D.new()
		props_material.vertex_color_use_as_albedo = true
		props_material.vertex_color_is_srgb = true
		props_material.roughness = 0.7
		var prop_mesh := BoxMesh.new()
		prop_mesh.material = props_material
		var multimesh := MultiMesh.new()
		multimesh.transform_format = MultiMesh.TRANSFORM_3D
		multimesh.use_colors = true
		multimesh.mesh = prop_mesh
		multimesh.instance_count = _props.size()
		for k in _props.size():
			multimesh.set_instance_transform(k, _props[k][0])
			multimesh.set_instance_color(k, _props[k][1])
		var instance := MultiMeshInstance3D.new()
		instance.name = "Props"
		instance.multimesh = multimesh
		add_child(instance)

	# Collision: one trimesh for land, roads, bridges and rails; boxes for buildings.
	var ground_body := StaticBody3D.new()
	ground_body.name = "GroundCollision"
	var ground_shape := ConcavePolygonShape3D.new()
	ground_shape.backface_collision = true
	ground_shape.set_faces(_collision_faces)
	var ground_collider := CollisionShape3D.new()
	ground_collider.shape = ground_shape
	ground_body.add_child(ground_collider)
	add_child(ground_body)

	var building_body := StaticBody3D.new()
	building_body.name = "BuildingCollision"
	for entry in _collision_boxes:
		var box := BoxShape3D.new()
		box.size = entry[1]
		var collider := CollisionShape3D.new()
		collider.shape = box
		collider.transform = entry[0]
		building_body.add_child(collider)
	add_child(building_body)

	stats["collision_triangles"] = _collision_faces.size() / 3
	stats["collision_boxes"] = _collision_boxes.size()


# --- Helpers -------------------------------------------------------------------------

func _bucket(category: String, position: Vector3) -> MeshBucket:
	if not _buckets.has(category):
		_buckets[category] = {}
	var tile := _tile_of(position)
	var tiles: Dictionary = _buckets[category]
	if not tiles.has(tile):
		tiles[tile] = MeshBucket.new()
	return tiles[tile]


func _tile_of(position: Vector3) -> Vector2i:
	return Vector2i(floori(position.x / TILE_SIZE), floori(position.z / TILE_SIZE))


## Box resting on `base` (bottom centre). Yaw turns the box's local X axis.
func _add_box(bucket: MeshBucket, base: Vector3, size: Vector3, yaw: float, color: Color) -> void:
	var basis := Basis(Vector3.UP, yaw)
	var hx := basis.x * size.x * 0.5
	var hz := basis.z * size.z * 0.5
	var up := Vector3.UP * size.y
	var corners: Array[Vector3] = [base - hx - hz, base + hx - hz, base + hx + hz, base - hx + hz]
	bucket.add_quad(corners[0] + up, corners[1] + up, corners[2] + up, corners[3] + up, color, Vector3.UP)
	var side_normals: Array[Vector3] = [-basis.z, basis.x, basis.z, -basis.x]
	for i in 4:
		var a := corners[i]
		var b := corners[(i + 1) % 4]
		bucket.add_quad(a, b, b + up, a + up, color, side_normals[i])


func _add_collision_box(base: Vector3, size: Vector3, yaw: float) -> void:
	_collision_boxes.append([Transform3D(Basis(Vector3.UP, yaw), base + Vector3.UP * size.y * 0.5), size])


func _offset_point(road: Dictionary, i: int, offset: float, y: float) -> Vector3:
	var p: Vector3 = road.points[i]
	var n: Vector2 = road.normals[i]
	return Vector3(p.x + n.x * offset, p.y + y, p.z + n.y * offset)


## Position, direction and sideways normal at distance d along a road.
func _sample(road: Dictionary, d: float) -> Dictionary:
	var dist: PackedFloat32Array = road.dist
	var points: PackedVector3Array = road.points
	var i := clampi(dist.bsearch(d) - 1, 0, points.size() - 2)
	var length := dist[i + 1] - dist[i]
	var t := 0.0 if length <= 0.0 else clampf((d - dist[i]) / length, 0.0, 1.0)
	var direction := Vector2(points[i + 1].x - points[i].x, points[i + 1].z - points[i].z).normalized()
	return {"pos": points[i].lerp(points[i + 1], t), "dir": direction, "normal": Vector2(-direction.y, direction.x)}


func _resample(points: PackedVector3Array, max_length: float) -> PackedVector3Array:
	var out := PackedVector3Array([points[0]])
	for i in range(1, points.size()):
		var a := points[i - 1]
		var b := points[i]
		var length := Vector2(b.x - a.x, b.z - a.z).length()
		if length < 0.01:
			continue
		var steps := maxi(1, ceili(length / max_length))
		for s in range(1, steps + 1):
			out.append(a.lerp(b, float(s) / steps))
	return out


## Sideways vector at each point. At bends it is lengthened ("mitred") so the
## road keeps its full width around corners.
func _lateral_normals(points: PackedVector3Array) -> PackedVector2Array:
	var count := points.size()
	var normals := PackedVector2Array()
	normals.resize(count)
	for i in count:
		var d_in := Vector2.ZERO
		var d_out := Vector2.ZERO
		if i > 0:
			d_in = Vector2(points[i].x - points[i - 1].x, points[i].z - points[i - 1].z).normalized()
		if i < count - 1:
			d_out = Vector2(points[i + 1].x - points[i].x, points[i + 1].z - points[i].z).normalized()
		if d_in == Vector2.ZERO:
			d_in = d_out
		if d_out == Vector2.ZERO:
			d_out = d_in
		var n_in := Vector2(-d_in.y, d_in.x)
		var n_out := Vector2(-d_out.y, d_out.x)
		var n := n_in + n_out
		n = n_in if n.length_squared() < 0.000001 else n.normalized()
		normals[i] = n / maxf(n.dot(n_in), 0.5)
	return normals


func _flat_direction(from: Vector3, to: Vector3) -> Vector3:
	var d := to - from
	d.y = 0.0
	return d.normalized()


func _bounds(polygon: PackedVector2Array) -> Rect2:
	var bounds := Rect2(polygon[0], Vector2.ZERO)
	for p in polygon:
		bounds = bounds.expand(p)
	return bounds


func _v3(p: Vector2, y: float) -> Vector3:
	return Vector3(p.x, y, p.y)
