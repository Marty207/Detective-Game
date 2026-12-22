extends SceneTree
## Automated Phase 3 (city) check. Run from the project folder with:
##   godot --headless -s tests/test_city.gd
## Exit code 0 = all checks passed.

var _failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var start := Time.get_ticks_msec()
	var level: Node = load("res://scenes/city/bay_harbor.tscn").instantiate()
	root.add_child(level)
	var load_ms := Time.get_ticks_msec() - start
	var city: CityBuilder = level.get_node("City")
	var player: PlayerController = level.get_node("Player")
	var car: VehicleController = level.get_node("DetectiveCar")
	var map: Control = level.get_node("MapLayer/CityMap")
	var traffic: HighwayTraffic = level.get_node("HighwayTraffic")

	# 1. Generation
	_check(load_ms < 8000, "city loads in under 8 s (%d ms)" % load_ms)
	_check(city.stats.land_triangulation_failures == 0, "every land polygon is valid")
	_check(city.stats.generated_streets > 50, "street grid generated (%d streets)" % city.stats.generated_streets)
	_check(city.stats.buildings > 500, "buildings placed (%d)" % city.stats.buildings)
	_check(city.stats.palms > 200, "palms placed (%d)" % city.stats.palms)

	# 2. Everything is connected
	_check(city.stats.road_networks == 1, "every road connects to every other (%d network)" % city.stats.road_networks)
	_check(city.stats.ramps == 12, "all 12 highway ramps built (%d)" % city.stats.ramps)
	var unreached: Array[String] = []
	for district in city.layout.districts:
		var reached := false
		for road in city.roads:
			for p in road.points:
				if p.y < 1.0 and Geometry2D.is_point_in_polygon(Vector2(p.x, p.z), district.polygon):
					reached = true
					break
			if reached:
				break
		if not reached:
			unreached.append(district.name)
	_check(unreached.is_empty(), "every district has drivable roads %s" % ("" if unreached.is_empty() else str(unreached)))
	var highway := _find_road(city, "I-95")
	_check(highway.get("loop", false) and highway.dist[highway.dist.size() - 1] > 4000.0,
		"I-95 is a closed loop (%.1f km)" % (highway.dist[highway.dist.size() - 1] / 1000.0))

	# 3. Spawn in the detective's office at Miami Metro PD
	await _physics_frames(90)
	_check(player.is_on_floor(), "detective stands on the office floor")
	var spawn_offset := Vector2(player.global_position.x - city.player_spawn.x, player.global_position.z - city.player_spawn.z)
	_check(player.global_position.y < 1.0 and spawn_offset.length() < 0.5, "detective spawns at the station's spawn point")
	player.set_look_yaw(0.0)  # face the office door instead of the desk
	_check(car.global_position.y > -0.3 and car.global_position.y < 1.0 and car.get_speed_kmh() < 1.0,
		"car is parked on the lot (y=%.2f)" % car.global_position.y)
	var walk_start := player.global_position
	Input.action_press("move_forward")
	await _physics_frames(60)
	Input.action_release("move_forward")
	_check(player.global_position.distance_to(walk_start) > 1.5, "detective can walk at spawn")

	# 4. Map toggles with M
	await _tap_action("city_map")
	_check(map.visible, "M opens the city map")
	await _tap_action("city_map")
	_check(not map.visible, "M closes the city map")

	# 5. On-ramp: start at the bottom of a ramp and drive up onto the highway.
	traffic.enabled = false
	var ramp: Dictionary = {}
	for road in city.roads:
		if road.type == "ramp":
			ramp = road
			break
	_place_car(car, city._sample(ramp, ramp.climb_start + 2.0), 0.0)
	player.global_position = car.global_position + Vector3(3, 0.5, 0)
	await _physics_frames(10)
	await _tap_action("vehicle_enter_exit")
	_check(player.is_driving(), "detective gets in the car at the ramp")
	Input.action_press("move_forward")
	await _physics_frames(360)
	Input.action_release("move_forward")
	_check(car.global_position.y > 5.0 and car.global_transform.basis.y.y > 0.9,
		"car climbs the on-ramp (y=%.1f m)" % car.global_position.y)
	# Keep going, steering gently left (toward the highway) so the ramp lane merges into the main lanes.
	Input.action_press("move_forward")
	await _steer_toward(car, city, highway, 240)
	Input.action_release("move_forward")
	var merged_offset := _offset_from_centre(city, highway, car.global_position)
	_check(merged_offset < highway.half - 1.0 and car.global_position.y > 8.0,
		"ramp merges onto the highway lanes (%.1f m from the median)" % merged_offset)

	# 6. Highway speed on a straight stretch of the loop (traffic off for a clear road).
	var straight := _find_straight(city, highway, 350.0)
	_place_car(car, city._sample(highway, straight), highway.lane_offsets[2])
	await _physics_frames(10)
	Input.action_press("move_forward")
	await _physics_frames(480)
	Input.action_release("move_forward")
	_check(car.get_speed_kmh() > 120.0, "reaches highway speed (%.0f km/h after 8 s)" % car.get_speed_kmh())
	_check(car.global_transform.basis.y.y > 0.9, "car stays upright at speed")
	_check(car.global_position.y > 8.0, "car stays on the elevated highway (y=%.1f)" % car.global_position.y)

	# 7. Traffic: cars appear around the player, drive, and stop behind a stopped car.
	car.linear_velocity = Vector3.ZERO
	car.angular_velocity = Vector3.ZERO
	traffic.enabled = true
	await _physics_frames(30)
	var bodies := traffic.active_bodies()
	_check(traffic.car_count() > 300, "hundreds of cars simulated on the loop (%d)" % traffic.car_count())
	_check(bodies.size() > 10, "traffic cars near the player (%d)" % bodies.size())
	var watched: AnimatableBody3D = bodies[0] if not bodies.is_empty() else null
	var watched_start := watched.global_position if watched else Vector3.ZERO
	await _physics_frames(60)
	_check(watched != null and watched.visible and watched.global_position.distance_to(watched_start) > 10.0,
		"traffic drives along the highway")
	Input.action_press("jump")  # handbrake: stay parked in the lane
	await _physics_frames(300)
	Input.action_release("jump")
	var crashed := false
	for body in traffic.active_bodies():
		if body.global_position.distance_to(car.global_position) < 2.0:
			crashed = true
	_check(not crashed and car.global_transform.basis.y.y > 0.9, "traffic stops or changes lane instead of driving through the player")

	# 8. Falling in the water respawns the car at the police department.
	car.global_position = Vector3(car.global_position.x, -10.0, car.global_position.z)
	await _physics_frames(5)
	_check(car.global_position.distance_to(city.car_spawn.origin) < 3.0, "car respawns at the police station after falling in the water")

	print("\n%s" % ("ALL CHECKS PASSED" if _failures == 0 else "%d CHECK(S) FAILED" % _failures))
	quit(1 if _failures > 0 else 0)


func _find_road(city: CityBuilder, road_name: String) -> Dictionary:
	for road in city.roads:
		if road.name == road_name:
			return road
	return {}


## Distance along the road where the next `length` metres barely turn.
func _find_straight(city: CityBuilder, road: Dictionary, length: float) -> float:
	var total: float = road.dist[road.dist.size() - 1]
	var d := 0.0
	while d < total:
		var a: Vector2 = city._sample(road, d).dir
		var ok := true
		var t := 20.0
		while t <= length:
			if a.dot(city._sample(road, d + t).dir) < 0.995:
				ok = false
				break
			t += 20.0
		if ok:
			return d
		d += 25.0
	return 0.0


## Puts the car on a road sample, `offset` metres to the right of the centre, nose along the road.
func _place_car(car: VehicleController, sample: Dictionary, offset: float) -> void:
	var direction := Vector3(sample.dir.x, 0.0, sample.dir.y)
	var right := Vector3(sample.normal.x, 0.0, sample.normal.y)
	var pos: Vector3 = sample.pos + right * offset + Vector3.UP * (CityBuilder.ROAD_Y + 0.6)
	# use_model_front = true points the car's +Z (its nose) along the road.
	car.global_transform = Transform3D(Basis.looking_at(direction, Vector3.UP, true), pos)
	car.linear_velocity = Vector3.ZERO
	car.angular_velocity = Vector3.ZERO


## Sideways distance from the highway's centre line.
func _offset_from_centre(city: CityBuilder, road: Dictionary, pos: Vector3) -> float:
	var best := INF
	var points: PackedVector3Array = road.points
	for i in points.size() - 1:
		var c := Geometry2D.get_closest_point_to_segment(Vector2(pos.x, pos.z), Vector2(points[i].x, points[i].z), Vector2(points[i + 1].x, points[i + 1].z))
		best = minf(best, c.distance_to(Vector2(pos.x, pos.z)))
	return best


## Drives for `frames`, steering toward lane 3 of the highway like a player merging.
func _steer_toward(car: VehicleController, city: CityBuilder, road: Dictionary, frames: int) -> void:
	for f in frames:
		var offset := _offset_from_centre(city, road, car.global_position)
		var target: float = road.lane_offsets[3]
		Input.action_release("move_left")
		Input.action_release("move_right")
		if offset > target + 1.0 and f % 6 < 2:
			# Which way is the median? Compare offsets a little to each side of the car.
			var left := car.global_position + car.global_transform.basis.x * 2.0
			Input.action_press("move_left" if _offset_from_centre(city, road, left) < offset else "move_right")
		await physics_frame
	Input.action_release("move_left")
	Input.action_release("move_right")


func _physics_frames(count: int) -> void:
	for i in count:
		await physics_frame


func _tap_action(action: StringName) -> void:
	for pressed in [true, false]:
		var event := InputEventAction.new()
		event.action = action
		event.pressed = pressed
		Input.parse_input_event(event)
		await process_frame
	await _physics_frames(2)


func _check(condition: bool, description: String) -> void:
	print("%s  %s" % ["PASS" if condition else "FAIL", description])
	if not condition:
		_failures += 1
