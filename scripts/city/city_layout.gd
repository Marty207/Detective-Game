class_name CityLayout
extends RefCounted
## A city layout loaded from JSON.
##
## The JSON is drawn in "map pixels" (traced from a reference map image), which
## makes it easy to edit by eye. Everything here is converted to world metres on
## the XZ plane. North is -Z, so "up" on the map is forward in Godot.

var city_name: String = ""
var random_seed: int = 1
var meters_per_pixel: float = 1.0
var origin_px: Vector2 = Vector2.ZERO
var road_types: Dictionary = {}
var styles: Dictionary = {}
var land: Array[Dictionary] = []        ## { name, type, polygon: PackedVector2Array }
var districts: Array[Dictionary] = []   ## { name, style, grid_spacing, grid_angle, polygon, label }
var roads: Array[Dictionary] = []       ## { name, type, points: PackedVector3Array }
var landmarks: Array[Dictionary] = []   ## raw entries with positions converted to world metres
var reserved: Array[Rect2] = []         ## areas kept free of generated streets and buildings
var player_spawn: Vector2 = Vector2.ZERO
var car_spawn: Vector2 = Vector2.ZERO
var car_yaw_degrees: float = 0.0


static func load_from_file(path: String) -> CityLayout:
	var text := FileAccess.get_file_as_string(path)
	if text.is_empty():
		push_error("City layout not found or empty: %s" % path)
		return null
	var data: Variant = JSON.parse_string(text)
	if typeof(data) != TYPE_DICTIONARY:
		push_error("City layout is not valid JSON: %s" % path)
		return null
	var layout := CityLayout.new()
	layout._parse(data)
	return layout


func px_to_world(p: Vector2) -> Vector2:
	return (p - origin_px) * meters_per_pixel


func is_on_land(p: Vector2) -> bool:
	for entry in land:
		if Geometry2D.is_point_in_polygon(p, entry.polygon):
			return true
	return false


func district_at(p: Vector2) -> Dictionary:
	for entry in districts:
		if Geometry2D.is_point_in_polygon(p, entry.polygon):
			return entry
	return {}


func is_reserved(p: Vector2, margin: float = 0.0) -> bool:
	for rect in reserved:
		if rect.grow(margin).has_point(p):
			return true
	return false


func land_bounds() -> Rect2:
	var bounds := Rect2()
	var first := true
	for entry in land:
		for p in entry.polygon:
			if first:
				bounds = Rect2(p, Vector2.ZERO)
				first = false
			else:
				bounds = bounds.expand(p)
	return bounds


func _parse(data: Dictionary) -> void:
	city_name = data.get("name", "City")
	random_seed = int(data.get("seed", 1))
	meters_per_pixel = float(data.get("meters_per_pixel", 1.0))
	origin_px = _vec2(data.get("origin_px", [0, 0]))
	road_types = data.get("road_types", {})
	styles = data.get("styles", {})

	for entry in data.get("land", []):
		land.append({
			"name": entry.get("name", ""),
			"type": entry.get("type", "grass"),
			"polygon": _polygon(entry["points"]),
		})

	for entry in data.get("districts", []):
		districts.append({
			"name": entry.get("name", ""),
			"style": entry.get("style", "residential"),
			"grid_spacing": float(entry.get("grid", 0.0)),
			"grid_angle": float(entry.get("angle", 0.0)),
			"polygon": _polygon(entry["points"]),
			"label": px_to_world(_vec2(entry.get("label", [0, 0]))),
		})

	for entry in data.get("roads", []):
		var elevation := float(entry.get("elevation", 0.0))
		var points := PackedVector3Array()
		for p in entry["points"]:
			var world := px_to_world(_vec2(p))
			var height := float(p[2]) if p.size() > 2 else elevation
			points.append(Vector3(world.x, height, world.y))
		var interchanges: Array[Dictionary] = []
		for spec in entry.get("interchanges", []):
			interchanges.append({
				"road": spec.get("road", ""),
				"near": px_to_world(_vec2(spec["near"])),
				"toward": px_to_world(_vec2(spec["toward"])),
			})
		roads.append({
			"name": entry.get("name", ""),
			"type": entry.get("type", "street"),
			"points": points,
			"loop": bool(entry.get("loop", false)),      # closed ring, e.g. a beltway
			"smooth": int(entry.get("smooth", 0)),       # corner-rounding passes
			"interchanges": interchanges,                # where on/off ramps connect to other roads
		})

	for entry in data.get("landmarks", []):
		var landmark: Dictionary = entry.duplicate()
		for key in ["at", "from", "to"]:
			if landmark.has(key):
				landmark[key] = px_to_world(_vec2(landmark[key]))
		if landmark.has("rect"):
			landmark["rect"] = _rect(landmark["rect"])
		landmarks.append(landmark)

	for r in data.get("reserved", []):
		reserved.append(_rect(r))

	var spawn: Dictionary = data.get("spawn", {})
	player_spawn = px_to_world(_vec2(spawn.get("player", [0, 0])))
	car_spawn = px_to_world(_vec2(spawn.get("car", [0, 0])))
	car_yaw_degrees = float(spawn.get("car_yaw_degrees", 0.0))


func _vec2(v: Variant) -> Vector2:
	return Vector2(float(v[0]), float(v[1]))


func _rect(v: Variant) -> Rect2:
	return Rect2(px_to_world(Vector2(float(v[0]), float(v[1]))), Vector2(float(v[2]), float(v[3])) * meters_per_pixel)


func _polygon(points: Array) -> PackedVector2Array:
	var polygon := PackedVector2Array()
	for p in points:
		polygon.append(px_to_world(_vec2(p)))
	return polygon
