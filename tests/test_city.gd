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

	# 1. Generation
	_check(load_ms < 8000, "city loads in under 8 s (%d ms)" % load_ms)
	_check(city.stats.land_triangulation_failures == 0, "every land polygon is valid")
	_check(city.stats.generated_streets > 50, "street grid generated (%d streets)" % city.stats.generated_streets)
	_check(city.stats.buildings > 500, "buildings placed (%d)" % city.stats.buildings)
	_check(city.stats.palms > 200, "palms placed (%d)" % city.stats.palms)

	# 2. Spawn at the police department
	await _physics_frames(90)
	_check(player.is_on_floor(), "detective stands on the police parking lot")
	_check(car.global_position.y > -0.3 and car.global_position.y < 1.0 and car.get_speed_kmh() < 1.0,
		"car is parked on the lot (y=%.2f)" % car.global_position.y)
	var walk_start := player.global_position
	Input.action_press("move_forward")
	await _physics_frames(60)
	Input.action_release("move_forward")
	_check(player.global_position.distance_to(walk_start) > 1.5, "detective can walk at spawn")

	# 3. Map toggles with M
	await _tap_action("city_map")
	_check(map.visible, "M opens the city map")
	await _tap_action("city_map")
	_check(not map.visible, "M closes the city map")

	# 4. Highway: put the car on a straight stretch of I-95 over land and floor it.
	var highway := _find_road(city, "I-95")
	var stretch := _find_stretch(city, highway, true, 250.0)
	_check(stretch >= 0.0, "found a land stretch of I-95")
	_place_car_on_road(city, car, highway, stretch)
	player.global_position = car.global_position + Vector3(3, 0.5, 0)
	await _physics_frames(10)
	await _tap_action("vehicle_enter_exit")
	_check(player.is_driving(), "detective gets in the car on the highway")
	Input.action_press("move_forward")
	await _physics_frames(480)
	Input.action_release("move_forward")
	_check(car.get_speed_kmh() > 90.0, "reaches highway speed (%.0f km/h after 8 s)" % car.get_speed_kmh())
	_check(car.global_transform.basis.y.y > 0.9, "car stays upright at speed")
	_check(car.global_position.y > -0.5, "car stays on the ground")

	# 5. Bridge: the north end of I-95 crosses water. The deck must hold the car.
	var bridge := _find_stretch(city, highway, false, 120.0)
	_check(bridge >= 0.0, "found the I-95 bridge over water")
	_place_car_on_road(city, car, highway, bridge)
	await _physics_frames(10)
	Input.action_press("move_forward")
	await _physics_frames(180)
	Input.action_release("move_forward")
	_check(car.global_position.y > -0.5 and car.get_speed_kmh() > 30.0,
		"car drives across the bridge (y=%.2f, %.0f km/h)" % [car.global_position.y, car.get_speed_kmh()])

	# 6. Falling in the water respawns the car at the police department.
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


## Distance along the road where the next `length` metres are all on land (or all over water).
func _find_stretch(city: CityBuilder, road: Dictionary, on_land: bool, length: float) -> float:
	var total: float = road.dist[road.dist.size() - 1]
	var d := 30.0
	while d + length < total:
		var ok := true
		var t := 0.0
		while t <= length:
			var p: Vector3 = city._sample(road, d + t).pos
			if city.layout.is_on_land(Vector2(p.x, p.z)) != on_land:
				ok = false
				break
			t += 20.0
		if ok:
			return d
		d += 20.0
	return -1.0


func _place_car_on_road(city: CityBuilder, car: VehicleController, road: Dictionary, d: float) -> void:
	var sample: Dictionary = city._sample(road, d)
	var direction := Vector3(sample.dir.x, 0.0, sample.dir.y)
	# use_model_front = true points the car's +Z (its nose) along the road.
	car.global_transform = Transform3D(Basis.looking_at(direction, Vector3.UP, true), sample.pos + Vector3.UP * 0.6)
	car.linear_velocity = Vector3.ZERO
	car.angular_velocity = Vector3.ZERO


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
