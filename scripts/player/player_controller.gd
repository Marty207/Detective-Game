class_name PlayerController
extends CharacterBody3D
## Third-person detective movement: walking, running, jumping and an orbit camera.
##
## Scene layout this script expects (see scenes/player/player.tscn):
##   Player (CharacterBody3D)        <- this script; never rotates
##     CollisionShape3D
##     Visual (Node3D)               <- turned to face the movement direction
##     CameraPivot (Node3D)          <- yaw (left/right look)
##       SpringArm3D                 <- pitch (up/down look) + pulls camera in front of walls
##         Camera3D

@export_group("Movement")
@export var walk_speed: float = 3.0           ## metres per second
@export var run_speed: float = 6.5
@export var acceleration: float = 20.0        ## metres per second, per second
@export var deceleration: float = 25.0
@export var turn_speed: float = 12.0          ## how quickly the body turns toward movement
@export var jump_velocity: float = 4.5

@export_group("Camera")
@export var mouse_sensitivity: float = 0.0025 ## radians per pixel of mouse movement
@export var invert_y: bool = false
@export_range(-89.0, 0.0) var min_pitch_degrees: float = -70.0
@export_range(0.0, 89.0) var max_pitch_degrees: float = 25.0

const VEHICLE_ENTER_DISTANCE := 3.5  ## how close (metres) the detective must be to get in a car

var is_running: bool = false
## The car the detective is driving, or null when on foot.
var current_vehicle: VehicleController = null

var _gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity")

@onready var _visual: Node3D = $Visual
@onready var _camera_pivot: Node3D = $CameraPivot
@onready var _spring_arm: SpringArm3D = $CameraPivot/SpringArm3D
@onready var _camera: Camera3D = $CameraPivot/SpringArm3D/Camera3D


func _ready() -> void:
	# Without this the spring arm would "hit" the player's own capsule and zoom into their head.
	_spring_arm.add_excluded_object(get_rid())


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("vehicle_enter_exit") and not event.is_echo():
		if current_vehicle:
			_exit_vehicle()
		else:
			_try_enter_vehicle()
		return

	# Mouse-look is paused while driving: the car's own camera follows the car.
	var motion := event as InputEventMouseMotion
	if motion and current_vehicle == null and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		_camera_pivot.rotate_y(-motion.relative.x * mouse_sensitivity)

		var y_sign := 1.0 if invert_y else -1.0
		var pitch := _spring_arm.rotation.x + motion.relative.y * mouse_sensitivity * y_sign
		_spring_arm.rotation.x = clampf(pitch, deg_to_rad(min_pitch_degrees), deg_to_rad(max_pitch_degrees))


func _try_enter_vehicle() -> void:
	# Pick the closest car in the "vehicles" group that is within reach.
	var closest: VehicleController = null
	var closest_distance := VEHICLE_ENTER_DISTANCE
	for node in get_tree().get_nodes_in_group("vehicles"):
		var vehicle := node as VehicleController
		if vehicle == null:
			continue
		var distance := global_position.distance_to(vehicle.global_position)
		if distance < closest_distance:
			closest = vehicle
			closest_distance = distance

	if closest == null:
		return

	current_vehicle = closest
	current_vehicle.set_occupied(true)
	# Hide the detective and remove them from physics. The car drives instead.
	visible = false
	collision_layer = 0
	velocity = Vector3.ZERO


func _exit_vehicle() -> void:
	var vehicle := current_vehicle
	current_vehicle = null
	vehicle.set_occupied(false)

	# Step out on the car's side (its local +X), a little above the ground so physics can settle us.
	global_position = vehicle.global_position + vehicle.global_transform.basis.x * 1.8 + Vector3.UP * 0.2
	velocity = Vector3.ZERO
	visible = true
	collision_layer = 2
	_camera.make_current()


func is_driving() -> bool:
	return current_vehicle != null


func _physics_process(delta: float) -> void:
	if is_driving():
		return

	if not is_on_floor():
		velocity.y -= _gravity * delta
	elif Input.is_action_just_pressed("jump"):
		velocity.y = jump_velocity

	# x = right(+)/left(-), y = back(+)/forward(-). Length is already clamped to 1.
	var input := Input.get_vector("move_left", "move_right", "move_forward", "move_back")

	# Movement is relative to where the camera looks, not where the body faces (GTA-style).
	# The pivot only yaws, so its basis is always level with the ground.
	var direction := _camera_pivot.global_transform.basis * Vector3(input.x, 0.0, input.y)
	direction.y = 0.0
	direction = direction.normalized()

	is_running = Input.is_action_pressed("run") and input != Vector2.ZERO
	var target_speed := run_speed if is_running else walk_speed
	var target_velocity := direction * target_speed * input.length()

	var horizontal := Vector3(velocity.x, 0.0, velocity.z)
	var rate := acceleration if input != Vector2.ZERO else deceleration
	horizontal = horizontal.move_toward(target_velocity, rate * delta)
	velocity.x = horizontal.x
	velocity.z = horizontal.z

	if direction != Vector3.ZERO:
		# Godot's "forward" is -Z, hence the negated arguments.
		var target_yaw := atan2(-direction.x, -direction.z)
		# 1 - exp(-k*dt) gives frame-rate independent smoothing.
		_visual.rotation.y = lerp_angle(_visual.rotation.y, target_yaw, 1.0 - exp(-turn_speed * delta))

	move_and_slide()


func get_horizontal_speed() -> float:
	return Vector2(velocity.x, velocity.z).length()
