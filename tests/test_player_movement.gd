extends SceneTree
## Automated Phase 1 check. Run from the project folder with:
##   godot --headless -s tests/test_player_movement.gd
## Exit code 0 = all checks passed.

var _failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var level: Node = load("res://scenes/city/test_environment.tscn").instantiate()
	root.add_child(level)
	var player: PlayerController = level.get_node("Player")
	var visual: Node3D = player.get_node("Visual")

	await _physics_frames(60)
	_check(player.is_on_floor(), "player lands on the ground")
	_check(absf(player.global_position.y) < 0.1, "player rests at ground height (y=%.2f)" % player.global_position.y)

	var start_z := player.global_position.z
	Input.action_press("move_forward")
	await _physics_frames(60)
	_check(absf(player.get_horizontal_speed() - player.walk_speed) < 0.2, "walks at walk_speed (%.2f m/s)" % player.get_horizontal_speed())
	_check(player.global_position.z < start_z - 2.0, "moves forward along -Z")
	_check(absf(angle_difference(visual.rotation.y, 0.0)) < 0.1, "faces forward while walking")

	Input.action_press("run")
	await _physics_frames(60)
	_check(player.is_running, "is_running is true while Shift held")
	_check(absf(player.get_horizontal_speed() - player.run_speed) < 0.2, "runs at run_speed (%.2f m/s)" % player.get_horizontal_speed())

	Input.action_release("run")
	Input.action_release("move_forward")
	await _physics_frames(30)
	_check(player.get_horizontal_speed() < 0.05, "stops when keys released")

	Input.action_press("move_right")
	await _physics_frames(45)
	Input.action_release("move_right")
	_check(absf(angle_difference(visual.rotation.y, -PI / 2.0)) < 0.1, "turns to face right when strafing right")

	Input.action_press("jump")
	await _physics_frames(10)
	Input.action_release("jump")
	_check(player.global_position.y > 0.3, "jump leaves the ground")
	await _physics_frames(90)
	_check(player.is_on_floor(), "lands again after jump")

	print("\n%s" % ("ALL CHECKS PASSED" if _failures == 0 else "%d CHECK(S) FAILED" % _failures))
	quit(1 if _failures > 0 else 0)


func _physics_frames(count: int) -> void:
	for i in count:
		await physics_frame


func _check(condition: bool, description: String) -> void:
	print("%s  %s" % ["PASS" if condition else "FAIL", description])
	if not condition:
		_failures += 1
