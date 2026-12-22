extends SceneTree
## Automated Phase 4 (Miami Metro PD) check. Run from the project folder with:
##   godot --headless -s tests/test_police_station.gd
## Exit code 0 = all checks passed.

var _failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var level: Node = load("res://scenes/city/bay_harbor.tscn").instantiate()
	root.add_child(level)
	var city: CityBuilder = level.get_node("City")
	var player: PlayerController = level.get_node("Player")
	var hud: Control = level.get_node("UILayer/HUD")
	var computer: Control = level.get_node("UILayer/CaseComputer")
	var station: Node3D = city.get_node_or_null("PoliceStation")
	var game_state: Node = root.get_node("GameState")

	# 1. The station is in the city and the detective starts in their office.
	_check(station != null, "Miami Metro PD station is placed in the city")
	if station == null:
		quit(1)
		return
	await _physics_frames(60)
	var local := station.to_local(player.global_position)
	_check(local.x > -23 and local.x < -10 and local.z > 6 and local.z < 15 and player.is_on_floor(),
		"detective spawns standing in the office (%.1f, %.1f)" % [local.x, local.z])
	var cruisers := 0
	for child in city.get_children():
		if child.name.begins_with("ParkedCruiser"):
			cruisers += 1
	_check(cruisers == 8, "8 police cruisers parked in the lot (%d)" % cruisers)

	# 2. Case files load.
	var cases := CaseDatabase.load_all()
	var open_cases := cases.filter(func(c: Dictionary) -> bool: return c.get("status") == "open")
	_check(cases.size() == 3 and open_cases.size() == 1, "3 case files load, 1 open (%d / %d)" % [cases.size(), open_cases.size()])

	# 3. The case computer: focus, open, pick a case, close.
	_check(player.focused_interactable != null and player.focused_interactable.name == "CaseComputer",
		"case computer is in reach at spawn (%s)" % (player.focused_interactable.name if player.focused_interactable else "nothing"))
	await _tap_action("interact")
	_check(computer.is_open() and player.input_locked, "E opens the case computer and locks movement")
	_check(computer._list.item_count == 3, "computer lists every case (%d)" % computer._list.item_count)
	computer._list.select(0)
	computer._show_case(0)
	computer._activate_button.pressed.emit()
	_check(game_state.has_active_case() and game_state.active_case.id == "MM-2026-0147", "Work this case sets the active case")
	_check(hud.current_message().contains("Marina Drifter"), "HUD confirms the active case")
	var lock_position := player.global_position
	Input.action_press("move_forward")
	await _physics_frames(30)
	Input.action_release("move_forward")
	_check(player.global_position.distance_to(lock_position) < 0.05, "detective can't walk while using the computer")
	await _tap_action("pause")
	_check(not computer.is_open() and not player.input_locked, "Esc closes the computer")

	# 4. The lieutenant's dialogue follows the active case.
	var lieutenant: NpcPlaceholder = station.get_node("NPCs/Vargas")
	_check(lieutenant.lines[0].contains("Marina Drifter"), "lieutenant briefs you on the active case")
	_place(player, station, Vector3(18.3, 0.6, -12.3), -PI / 2.0)
	await _physics_frames(10)
	_check(player.focused_interactable != null and player.focused_interactable.get_parent() == lieutenant,
		"lieutenant can be talked to")
	await _tap_action("interact")
	_check(hud.current_message().begins_with("Lt. Elena Vargas"), "talking shows her line")

	# 5. Walls and doors: walk out of the office into the bullpen, but not through walls.
	_place(player, station, Vector3(-16.5, 0.6, 9.9), 0.0)
	await _walk(player, 150)
	local = station.to_local(player.global_position)
	_check(local.z < 5.0, "office door leads into the bullpen (z=%.1f)" % local.z)
	_place(player, station, Vector3(-13.0, 0.6, 4.0), PI)
	await _walk(player, 120)
	local = station.to_local(player.global_position)
	_check(local.z < 6.0, "bullpen wall blocks the detective (z=%.1f)" % local.z)
	_place(player, station, Vector3(0.0, 0.6, -10.0), 0.0)
	await _walk(player, 180)
	local = station.to_local(player.global_position)
	_check(local.z < -16.0, "front door leads outside to the parking lot (z=%.1f)" % local.z)

	print("\n%s" % ("ALL CHECKS PASSED" if _failures == 0 else "%d CHECK(S) FAILED" % _failures))
	quit(1 if _failures > 0 else 0)


func _place(player: PlayerController, station: Node3D, local: Vector3, yaw: float) -> void:
	player.global_position = station.to_global(local)
	player.velocity = Vector3.ZERO
	player.set_look_yaw(yaw)


func _walk(player: PlayerController, frames: int) -> void:
	Input.action_press("move_forward")
	await _physics_frames(frames)
	Input.action_release("move_forward")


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
