extends SceneTree
## Automated Phase 2 check. Run from the project folder with:
##   godot --headless -s tests/test_driving.gd
## Exit code 0 = all checks passed.
##
## Convention: the car's nose points along +Z. Left (A) is +X when facing +Z.

var _failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var level: Node = load("res://scenes/city/test_driving_area.tscn").instantiate()
	root.add_child(level)
	var player: PlayerController = level.get_node("Player")
	var car: VehicleController = level.get_node("DetectiveCar")
	var car_camera: Camera3D = car.get_node("CameraRig/Camera3D")
	var player_camera: Camera3D = player.get_node("CameraPivot/SpringArm3D/Camera3D")

	# 1. The car settles on its suspension instead of falling through or flying.
	await _physics_frames(120)
	var parked := car.global_transform
	_check(car.global_position.y > -0.2 and car.global_position.y < 0.5,
		"car settles on the road (y=%.2f)" % car.global_position.y)
	_check(car.get_speed_kmh() < 1.0, "car comes to rest when parked")

	# 2. Entering: press F while standing next to the car.
	await _tap_action("vehicle_enter_exit")
	_check(player.current_vehicle == car, "F next to the car puts the detective inside")
	_check(car.is_occupied, "car knows it is occupied")
	_check(not player.visible, "detective is hidden while driving")
	_check(car_camera.current and not player_camera.current, "car camera takes over")

	# 3. Accelerating forward (W): the car should drive toward its nose (+Z).
	var start_z := car.global_position.z
	Input.action_press("move_forward")
	await _physics_frames(120)
	Input.action_release("move_forward")
	var forward_distance := car.global_position.z - start_z
	_check(car.get_speed_kmh() > 15.0, "accelerates forward (%.0f km/h after 2 s)" % car.get_speed_kmh())
	_check(forward_distance > 5.0, "drives toward +Z, the nose (moved %.1f m)" % forward_distance)

	# Let the car roll to a stop before the next test.
	await _physics_frames(120)

	# 4. Steering: a short left (A) then a short right (D), both while rolling forward.
	# Short turns keep the car on the road, so the nose ends up roughly straight.
	Input.action_press("move_forward")
	Input.action_press("move_left")
	await _physics_frames(25)
	var steer_left := car.steering
	var heading_after_left := car.global_transform.basis.z
	Input.action_release("move_left")
	_check(steer_left > 0.1, "A turns the front wheels left (steering %.2f rad)" % steer_left)
	_check(heading_after_left.x > 0.02, "A turns the nose left (heading x %.3f)" % heading_after_left.x)

	Input.action_press("move_right")
	await _physics_frames(25)
	var steer_right := car.steering
	await _physics_frames(25)  # the nose keeps drifting left briefly while the wheels swing back
	var heading_after_right := car.global_transform.basis.z
	Input.action_release("move_right")
	Input.action_release("move_forward")
	_check(steer_right < -0.1, "D turns the front wheels right (steering %.2f rad)" % steer_right)
	_check(heading_after_right.x < heading_after_left.x - 0.02, "D turns the nose back right (heading x %.3f -> %.3f)" % [heading_after_left.x, heading_after_right.x])

	await _physics_frames(60)
	await _reset_car(car, parked)  # back to the start so the next tests have room

	# 6. Braking (S) slows the car down.
	Input.action_press("move_forward")
	await _physics_frames(90)
	Input.action_release("move_forward")
	var speed_before_brake := car.get_speed_kmh()
	Input.action_press("move_back")
	await _physics_frames(60)
	Input.action_release("move_back")
	_check(car.get_speed_kmh() < speed_before_brake * 0.5, "S brakes the car (%.0f -> %.0f km/h)" % [speed_before_brake, car.get_speed_kmh()])

	# 7. Once stopped, S reverses: the car moves toward its tail (-Z).
	await _reset_car(car, parked)
	var reverse_start := car.global_position
	Input.action_press("move_back")
	await _physics_frames(120)
	Input.action_release("move_back")
	var reverse_distance := (reverse_start - car.global_position).dot(car.global_transform.basis.z)
	_check(reverse_distance > 1.0, "reverses toward its tail when stopped (moved %.1f m)" % reverse_distance)
	_check(car.get_speed_kmh() > 25.0, "reverse picks up speed quickly (%.0f km/h after 2 s)" % car.get_speed_kmh())

	# 8. Handbrake (Space) stops a moving car quickly.
	await _reset_car(car, parked)
	Input.action_press("move_forward")
	await _physics_frames(90)
	Input.action_release("move_forward")
	var before_handbrake := car.get_speed_kmh()
	Input.action_press("jump")
	await _physics_frames(90)
	Input.action_release("jump")
	_check(car.get_speed_kmh() < before_handbrake * 0.25 and before_handbrake > 10.0,
		"handbrake slows the car hard (%.0f -> %.0f km/h)" % [before_handbrake, car.get_speed_kmh()])

	# 9. Exiting: press F again.
	await _physics_frames(60)
	await _tap_action("vehicle_enter_exit")
	_check(player.current_vehicle == null, "F exits the car")
	_check(player.visible, "detective is visible again")
	_check(player_camera.current and not car_camera.current, "player camera takes back over")
	_check(player.global_position.distance_to(car.global_position) < 3.5, "detective steps out beside the car")

	# 10. Walking works again after getting out.
	var walk_start := player.global_position
	Input.action_press("move_right")
	await _physics_frames(60)
	Input.action_release("move_right")
	_check(player.global_position.distance_to(walk_start) > 1.5, "can walk again after exiting")

	# 11. Pressing F when far from any car does nothing.
	player.global_position = Vector3(20, 0.1, 40)
	await _physics_frames(5)
	await _tap_action("vehicle_enter_exit")
	_check(player.current_vehicle == null, "F far from any car does nothing")

	# 12. Crashing into a wall dents the bodywork.
	await _reset_car(car, parked)
	player.global_position = car.global_position + car.global_transform.basis.x * 2.0
	await _physics_frames(5)
	await _tap_action("vehicle_enter_exit")
	var wall := StaticBody3D.new()
	var wall_shape := CollisionShape3D.new()
	wall_shape.shape = BoxShape3D.new()
	(wall_shape.shape as BoxShape3D).size = Vector3(6, 3, 1)
	wall.add_child(wall_shape)
	level.add_child(wall)
	wall.global_position = car.global_position + car.global_transform.basis.z * 14.0 + Vector3.UP * 1.5
	var body_mesh := car.get_node("Visual/Body") as MeshInstance3D
	var before := (body_mesh.mesh as ArrayMesh).surface_get_arrays(0)[Mesh.ARRAY_VERTEX] as PackedVector3Array
	Input.action_press("move_forward")
	await _physics_frames(90)
	Input.action_release("move_forward")
	await _physics_frames(10)
	var after := (body_mesh.mesh as ArrayMesh).surface_get_arrays(0)[Mesh.ARRAY_VERTEX] as PackedVector3Array
	var deepest := 0.0
	for i in mini(before.size(), after.size()):
		deepest = maxf(deepest, before[i].distance_to(after[i]))
	_check(deepest > 0.03, "hitting a wall dents the car (%.2f m deep)" % deepest)
	car.repair()
	var repaired := (body_mesh.mesh as ArrayMesh).surface_get_arrays(0)[Mesh.ARRAY_VERTEX] as PackedVector3Array
	_check(repaired.size() == before.size() and repaired[0].is_equal_approx(before[0]), "repair() restores the bodywork")

	print("\n%s" % ("ALL CHECKS PASSED" if _failures == 0 else "%d CHECK(S) FAILED" % _failures))
	quit(1 if _failures > 0 else 0)


func _reset_car(car: VehicleController, where: Transform3D) -> void:
	car.global_transform = where
	car.linear_velocity = Vector3.ZERO
	car.angular_velocity = Vector3.ZERO
	await _physics_frames(60)


func _physics_frames(count: int) -> void:
	for i in count:
		await physics_frame


## Sends a real input event (like pressing the key), so _unhandled_input() sees it.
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
