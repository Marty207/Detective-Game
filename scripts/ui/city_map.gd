extends Control
## Full-screen city map, toggled with M.
## Draws the same land and roads the CityBuilder generated, so it always matches the world.

const WATER_COLOR := Color(0.05, 0.13, 0.17)
const LAND_COLORS := {
	"grass": Color(0.2, 0.27, 0.2),
	"urban": Color(0.26, 0.27, 0.26),
	"concrete": Color(0.28, 0.28, 0.27),
	"sand": Color(0.62, 0.55, 0.4),
}
const ROAD_COLORS := {
	"expressway": Color(0.98, 0.72, 0.25),
	"ramp": Color(0.9, 0.68, 0.3),
	"highway": Color(0.95, 0.75, 0.3),
	"boulevard": Color(0.85, 0.85, 0.82),
	"street": Color(0.55, 0.55, 0.52),
}
const PADDING := 40.0

@export var player_path: NodePath
@export var city_path: NodePath

var _player: PlayerController
var _city: CityBuilder
var _scale: float = 1.0
var _offset: Vector2 = Vector2.ZERO


func _ready() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_player = get_node_or_null(player_path) as PlayerController
	_city = get_node_or_null(city_path) as CityBuilder


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("city_map"):
		visible = not visible


func _process(_delta: float) -> void:
	if visible:
		queue_redraw()


func _draw() -> void:
	if _city == null or _city.layout == null:
		return
	var layout := _city.layout
	_fit(_city.world_bounds())

	draw_rect(Rect2(Vector2.ZERO, size), WATER_COLOR)
	for land in layout.land:
		draw_colored_polygon(_to_screen_polygon(land.polygon), LAND_COLORS.get(land.type, LAND_COLORS.grass))

	# Thin roads first so main roads draw on top.
	for type in ["street", "boulevard", "highway", "ramp", "expressway"]:
		for road in _city.roads:
			if road.type != type:
				continue
			var line := PackedVector2Array()
			for p in road.points:
				line.append(_to_screen(Vector2(p.x, p.z)))
			draw_polyline(line, ROAD_COLORS[type], maxf(1.0, road.half * 2.0 * _scale), true)

	var font := ThemeDB.fallback_font
	for district in layout.districts:
		var pos := _to_screen(district.label)
		draw_string_outline(font, pos + Vector2(-80, 0), district.name.to_upper(), HORIZONTAL_ALIGNMENT_CENTER, 160, 13, 4, Color(0, 0, 0, 0.8))
		draw_string(font, pos + Vector2(-80, 0), district.name.to_upper(), HORIZONTAL_ALIGNMENT_CENTER, 160, 13, Color(0.95, 0.95, 0.92))

	for landmark in layout.landmarks:
		match landmark.type:
			"police_department":
				_draw_icon(landmark.at, Color(0.2, 0.45, 0.95), "PD")
			"hospital":
				_draw_icon(landmark.at, Color(0.85, 0.15, 0.15), "H")

	_draw_player()

	draw_string(font, Vector2(24, 40), layout.city_name.to_upper(), HORIZONTAL_ALIGNMENT_LEFT, -1, 32, Color(0.95, 0.93, 0.88))
	draw_string(font, Vector2(24, 64), "FLORIDA", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(0.7, 0.7, 0.68))
	draw_string(font, Vector2(24, size.y - 24), "M  close map", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(0.8, 0.8, 0.78))


func _draw_icon(world: Vector2, color: Color, text: String) -> void:
	var p := _to_screen(world)
	draw_circle(p, 11.0, color)
	draw_circle(p, 11.0, Color.WHITE, false, 2.0)
	draw_string(ThemeDB.fallback_font, p + Vector2(-11, 5), text, HORIZONTAL_ALIGNMENT_CENTER, 22, 12, Color.WHITE)


func _draw_player() -> void:
	if _player == null:
		return
	var position_3d := _player.global_position
	var forward := Vector3.FORWARD
	if _player.is_driving():
		position_3d = _player.current_vehicle.global_position
		forward = _player.current_vehicle.global_transform.basis.z  # car nose is +Z
	else:
		forward = -(_player.get_node("Visual") as Node3D).global_transform.basis.z
	var p := _to_screen(Vector2(position_3d.x, position_3d.z))
	var dir := Vector2(forward.x, forward.z).normalized()
	var side := Vector2(-dir.y, dir.x)
	var arrow := PackedVector2Array([p + dir * 12.0, p - dir * 7.0 + side * 7.0, p - dir * 3.0, p - dir * 7.0 - side * 7.0])
	draw_colored_polygon(arrow, Color(1.0, 0.85, 0.2))
	draw_polyline(PackedVector2Array([arrow[0], arrow[1], arrow[2], arrow[3], arrow[0]]), Color.BLACK, 1.5)


func _fit(bounds: Rect2) -> void:
	var available := size - Vector2.ONE * PADDING * 2.0
	_scale = minf(available.x / bounds.size.x, available.y / bounds.size.y)
	_offset = (size - bounds.size * _scale) * 0.5 - bounds.position * _scale


func _to_screen(world: Vector2) -> Vector2:
	return world * _scale + _offset


func _to_screen_polygon(polygon: PackedVector2Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	for p in polygon:
		out.append(_to_screen(p))
	return out
