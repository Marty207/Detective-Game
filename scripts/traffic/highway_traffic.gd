class_name HighwayTraffic
extends Node3D
## Civilian traffic on the expressway loop, built for weaving through ("cutting up").
##
## How it stays cheap:
## - Every car is just numbers (lane, distance along the loop, speed). Hundreds of them
##   cost almost nothing to simulate.
## - Only cars near the player get a real body (from a fixed pool) that you can see and hit.
##   Far-away cars keep driving as numbers, so traffic is consistent wherever you go.
##
## Driving rules per car:
## - Each car has its own cruising speed (slow trucks on the right, fast cars on the left).
## - It slows down to keep a safe gap to the car ahead, and to the player's car.
## - If stuck behind someone slower it changes lane when there is room.

@export var city_path: NodePath = ^"../City"
@export var player_path: NodePath = ^"../Player"
@export var road_name: String = "I-95"
@export var car_spacing: float = 85.0      ## average metres between cars in one lane
@export var active_radius: float = 320.0   ## cars closer than this (along the road) get a body
@export var pool_size: int = 70

## Off = all cars parked out of sight (used by tests for a clear road).
var enabled: bool = true:
	set(value):
		enabled = value
		if not enabled:
			for i in _cars.size():
				_release(i)
## Tests and screenshots can point the "player position" elsewhere.
var focus_override: Variant = null

const CAR_LENGTH := 4.6
const LANE_CHANGE_TIME := 2.2
const ACCELERATION := 2.5
const BRAKING := 7.0
const DECISION_INTERVAL := 0.25
const PALETTE: Array[Color] = [
	Color(0.85, 0.85, 0.86), Color(0.1, 0.1, 0.12), Color(0.55, 0.57, 0.6), Color(0.62, 0.1, 0.1),
	Color(0.12, 0.24, 0.5), Color(0.92, 0.92, 0.9), Color(0.75, 0.62, 0.35), Color(0.2, 0.38, 0.3),
]

var _city: CityBuilder
var _player: PlayerController
var _road: Dictionary = {}
var _length: float = 0.0
var _road_y: float = 0.0
var _rng := RandomNumberGenerator.new()
## Each car: { d, side (+1 drives toward +distance, -1 the other way), lane, speed, cruise,
##            from_offset, change_t, body, mesh }
var _cars: Array[Dictionary] = []
var _lanes: Dictionary = {}                 ## Vector2i(side, lane) -> Array of car indices, sorted by d
var _leaders: PackedInt32Array
var _pool: Array[AnimatableBody3D] = []
var _free: Array[int] = []
var _meshes: Array[ArrayMesh] = []
var _decision_timer: float = 0.0
var _focus_d: float = 0.0
var _focus_side: float = 0.0
var _focus_offset: float = 0.0
var _focus_on_road: bool = false
var _focus_near: bool = false


func _ready() -> void:
	_city = get_node_or_null(city_path) as CityBuilder
	_player = get_node_or_null(player_path) as PlayerController
	if _city == null:
		return
	for road in _city.roads:
		if road.name == road_name and road.has("lane_offsets"):
			_road = road
	if _road.is_empty():
		push_warning("HighwayTraffic: no expressway named '%s'" % road_name)
		return
	_rng.seed = 95
	_length = _road.dist[_road.dist.size() - 1]
	_road_y = _road.points[0].y + CityBuilder.ROAD_Y
	_make_meshes()
	_make_pool()
	_spawn_cars()


func car_count() -> int:
	return _cars.size()


## Bodies currently driving near the player.
func active_bodies() -> Array[AnimatableBody3D]:
	var result: Array[AnimatableBody3D] = []
	for body in _pool:
		if body.visible:
			result.append(body)
	return result


func _physics_process(delta: float) -> void:
	if _road.is_empty() or not enabled:
		return
	_update_focus()
	_decision_timer -= delta
	if _decision_timer <= 0.0:
		_decision_timer = DECISION_INTERVAL
		_sort_lanes()
		_decide_lane_changes()
	_drive(delta)
	_update_bodies()


# --- Simulation ------------------------------------------------------------------------

func _spawn_cars() -> void:
	var lane_count: int = _road.lane_offsets.size()
	for side: float in [1.0, -1.0]:
		for lane in lane_count:
			var d := _rng.randf_range(0.0, car_spacing)
			while d < _length - CAR_LENGTH * 3.0:
				# Inner lanes (0 = next to the median) are the fast lanes.
				var fast := 1.0 - float(lane) / maxf(1.0, lane_count - 1)
				var cruise_kmh := _rng.randf_range(88.0, 108.0) + fast * 28.0
				_cars.append({
					"d": d, "side": side, "lane": lane, "speed": cruise_kmh / 3.6, "cruise": cruise_kmh / 3.6,
					"from_offset": 0.0, "change_t": 1.0, "body": -1,
					"mesh": _rng.randi() % _meshes.size(),
				})
				d += car_spacing * _rng.randf_range(0.55, 1.45)
	_leaders.resize(_cars.size())
	_sort_lanes()


## Rebuilds each lane's list of cars in order along the road and works out who follows whom.
func _sort_lanes() -> void:
	_lanes.clear()
	for i in _cars.size():
		var key := Vector2i(int(_cars[i].side), _cars[i].lane)
		if not _lanes.has(key):
			_lanes[key] = []
		_lanes[key].append(i)
	for key: Vector2i in _lanes:
		var list: Array = _lanes[key]
		list.sort_custom(func(a: int, b: int) -> bool: return _cars[a].d < _cars[b].d)
		var n := list.size()
		for k in n:
			# The car ahead is the next one in the direction this lane drives (wrapping round the loop).
			_leaders[list[k]] = list[(k + 1) % n] if key.x > 0 else list[(k - 1 + n) % n]


func _gap_ahead(car: Dictionary, other_d: float) -> float:
	return fposmod((other_d - car.d) * car.side, _length)


func _drive(delta: float) -> void:
	for i in _cars.size():
		var car := _cars[i]
		var leader := _cars[_leaders[i]]
		var gap := INF
		var leader_speed: float = car.cruise
		if _leaders[i] != i:
			gap = _gap_ahead(car, leader.d) - CAR_LENGTH
			leader_speed = leader.speed
		if _focus_on_road and car.side == _focus_side and absf(_lane_offset(car) - _focus_offset) < 2.6:
			var player_gap := _gap_ahead(car, _focus_d) - CAR_LENGTH
			if player_gap < gap and player_gap < 120.0:
				gap = player_gap
				leader_speed = 0.0 if _player == null or not _player.is_driving() else _player.current_vehicle.linear_velocity.length()

		# Keep about 1.3 seconds of distance, plus a few metres when stopped.
		var safe: float = 6.0 + car.speed * 1.3
		var target: float = car.cruise
		if gap < safe:
			target = minf(target, leader_speed * clampf(gap / safe, 0.0, 1.0))
		if gap < 3.0:
			target = 0.0
		var rate := ACCELERATION if target > car.speed else BRAKING
		car.speed = move_toward(car.speed, target, rate * delta)
		car.d = fposmod(car.d + car.side * car.speed * delta, _length)
		if car.change_t < 1.0:
			car.change_t = minf(1.0, car.change_t + delta / LANE_CHANGE_TIME)


func _decide_lane_changes() -> void:
	var lane_count: int = _road.lane_offsets.size()
	for i in _cars.size():
		var car := _cars[i]
		if car.change_t < 1.0 or _leaders[i] == i:
			continue
		var leader := _cars[_leaders[i]]
		var gap := _gap_ahead(car, leader.d)
		var stuck: bool = gap < 50.0 and leader.speed < car.cruise - 2.0
		# Slow cars drift back to the right when the lane is free.
		var keep_right: bool = not stuck and car.lane < lane_count - 1 and car.cruise < 30.0 and _rng.randf() < 0.05
		if not stuck and not keep_right:
			continue
		var options: Array = [car.lane - 1, car.lane + 1] if stuck else [car.lane + 1]
		for lane in options:
			if lane < 0 or lane >= lane_count:
				continue
			if _lane_is_free(car, lane):
				car.from_offset = _lane_offset(car)
				car.lane = lane
				car.change_t = 0.0
				break


func _lane_is_free(car: Dictionary, lane: int) -> bool:
	var key := Vector2i(int(car.side), lane)
	for j in _lanes.get(key, []):
		var other := _cars[j]
		var ahead := _gap_ahead(car, other.d)
		var behind := _gap_ahead(other, car.d)
		if ahead < 25.0 or behind < 18.0 + other.speed * 0.6:
			return false
	if _focus_on_road and car.side == _focus_side:
		var target: float = _road.lane_offsets[lane]
		if absf(target - _focus_offset) < 3.0 and minf(_gap_ahead(car, _focus_d), _gap_ahead({"d": _focus_d, "side": car.side}, car.d)) < 30.0:
			return false
	return true


## Sideways distance from the median (unsigned), blending during a lane change.
func _lane_offset(car: Dictionary) -> float:
	var target: float = _road.lane_offsets[car.lane]
	if car.change_t >= 1.0:
		return target
	return lerpf(car.from_offset, target, smoothstep(0.0, 1.0, car.change_t))


# --- Player position --------------------------------------------------------------------

func _update_focus() -> void:
	var pos: Vector3
	if focus_override != null:
		pos = focus_override
	elif _player != null:
		pos = _player.current_vehicle.global_position if _player.is_driving() else _player.global_position
	else:
		_focus_near = false
		return
	# Nearest point on the loop (brute force over its points is fine: a few hundred checks).
	var points: PackedVector3Array = _road.points
	var best := INF
	var best_i := 0
	for i in range(0, points.size() - 1, 2):
		var dx := points[i].x - pos.x
		var dz := points[i].z - pos.z
		var dd := dx * dx + dz * dz
		if dd < best:
			best = dd
			best_i = i
	var sample := _city._sample(_road, _road.dist[best_i])
	var rel := Vector2(pos.x - sample.pos.x, pos.z - sample.pos.z)
	var along: float = rel.dot(sample.dir)
	var lateral: float = rel.dot(sample.normal)
	_focus_d = fposmod(_road.dist[best_i] + along, _length)
	_focus_side = signf(lateral)
	_focus_offset = absf(lateral)
	_focus_near = sqrt(best) < active_radius
	_focus_on_road = absf(lateral) < _road.half and absf(pos.y - _road_y) < 3.0


# --- Bodies -----------------------------------------------------------------------------

func _update_bodies() -> void:
	for i in _cars.size():
		var car := _cars[i]
		var along := absf(fposmod(car.d - _focus_d + _length * 0.5, _length) - _length * 0.5)
		var wanted := _focus_near and along < active_radius
		if not wanted:
			if car.body >= 0:
				_release(i)
			continue
		if car.body < 0:
			if _free.is_empty():
				continue
			car.body = _free.pop_back()
			var body := _pool[car.body]
			(body.get_child(0) as MeshInstance3D).mesh = _meshes[car.mesh]
			body.visible = true
			body.collision_layer = 4
			body.global_transform = _car_transform(car)
			continue
		_pool[car.body].global_transform = _car_transform(car)


func _car_transform(car: Dictionary) -> Transform3D:
	var s := _city._sample(_road, car.d)
	var offset: float = _lane_offset(car) * car.side
	var pos: Vector3 = s.pos + Vector3(s.normal.x, 0.0, s.normal.y) * offset
	pos.y = _road_y
	var travel: Vector3 = Vector3(s.dir.x, 0.0, s.dir.y) * car.side
	# Mesh nose points along -Z, which is what looking_at() aims.
	return Transform3D(Basis.looking_at(travel), pos)


func _release(i: int) -> void:
	var car := _cars[i]
	if car.body < 0:
		return
	var body := _pool[car.body]
	body.visible = false
	body.collision_layer = 0
	body.global_position = Vector3(0, -500, 0)
	_free.append(car.body)
	car.body = -1


func _make_pool() -> void:
	var shape := BoxShape3D.new()
	shape.size = Vector3(1.9, 1.5, CAR_LENGTH)
	for k in pool_size:
		var body := AnimatableBody3D.new()
		body.name = "TrafficCar%d" % k
		body.sync_to_physics = false  # we place it every physics frame ourselves
		body.collision_layer = 0
		body.collision_mask = 0
		body.visible = false
		var mesh := MeshInstance3D.new()
		mesh.visibility_range_end = active_radius + 50.0
		body.add_child(mesh)
		var collider := CollisionShape3D.new()
		collider.shape = shape
		collider.position = Vector3(0, 0.85, 0)
		body.add_child(collider)
		add_child(body)
		body.global_position = Vector3(0, -500, 0)
		_pool.append(body)
		_free.append(k)


## One low-poly car mesh per paint colour: body, cabin, windows and wheels in a single draw call.
func _make_meshes() -> void:
	var material := StandardMaterial3D.new()
	material.vertex_color_use_as_albedo = true
	material.vertex_color_is_srgb = true
	material.roughness = 0.45
	for paint in PALETTE:
		var bucket := CityBuilder.MeshBucket.new()
		var glass := Color(0.08, 0.1, 0.13)
		var tire := Color(0.05, 0.05, 0.05)
		_box(bucket, Vector3(0, 0.35, 0), Vector3(1.85, 0.62, CAR_LENGTH), paint)
		_box(bucket, Vector3(0, 0.97, 0.25), Vector3(1.6, 0.55, 2.3), glass)
		_box(bucket, Vector3(0, 1.52, 0.3), Vector3(1.5, 0.06, 2.0), paint)
		_box(bucket, Vector3(0, 0.6, -2.31), Vector3(1.5, 0.12, 0.04), Color(1.0, 0.95, 0.8))   # headlights (nose, -Z)
		_box(bucket, Vector3(0, 0.62, 2.31), Vector3(1.6, 0.12, 0.04), Color(0.8, 0.05, 0.05))  # tail lights
		for x: float in [-0.85, 0.85]:
			for z: float in [-1.45, 1.45]:
				_box(bucket, Vector3(x, 0.0, z), Vector3(0.28, 0.66, 0.66), tire)
		_meshes.append(bucket.to_mesh(material))


## Box resting on `base` (bottom centre).
func _box(bucket: CityBuilder.MeshBucket, base: Vector3, size: Vector3, color: Color) -> void:
	var hx := Vector3(size.x * 0.5, 0, 0)
	var hz := Vector3(0, 0, size.z * 0.5)
	var up := Vector3(0, size.y, 0)
	var c: Array[Vector3] = [base - hx - hz, base + hx - hz, base + hx + hz, base - hx + hz]
	bucket.add_quad(c[0] + up, c[1] + up, c[2] + up, c[3] + up, color, Vector3.UP)
	var normals: Array[Vector3] = [Vector3.FORWARD, Vector3.RIGHT, Vector3.BACK, Vector3.LEFT]
	for k in 4:
		var a := c[k]
		var b := c[(k + 1) % 4]
		bucket.add_quad(a, b, b + up, a + up, color, normals[k])
