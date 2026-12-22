class_name VehicleController
extends VehicleBody3D
## Drivable placeholder car built on Godot's VehicleBody3D physics.
##
## VehicleBody3D does the hard part: its four VehicleWheel3D children handle
## suspension, friction and grip. This script only decides how much
## engine, brake and steering to send to those wheels each physics frame.
##
## Direction convention: in VehicleBody3D the car's nose points along +Z.
## Positive engine_force drives toward +Z; front wheels sit at +Z.
##
## Controls while driving:
##   W / S       accelerate / brake, then reverse
##   A / D       steer
##   Space       handbrake
##   F           get out

const COAST_BRAKE := 0.5        ## light brake so the car slows down when you let go
const PARKING_BRAKE := 20.0     ## strong brake once the car is parked
const CAMERA_OFFSET := Vector3(0.0, 2.6, -7.0)  ## metres behind (-Z is behind the nose) and above the car
const CAMERA_FOLLOW_SPEED := 6.0               ## higher = camera stays tighter to the car

@export_group("Power")
@export var max_engine_force: float = 7000.0   ## newtons sent to the drive wheels
@export var max_reverse_force: float = 4000.0
@export var max_reverse_speed: float = 15.0    ## metres per second (~55 km/h) going backwards
@export var max_brake_force: float = 40.0
@export var handbrake_force: float = 35.0
@export var top_speed: float = 50.0            ## metres per second (~180 km/h); engine power fades out near this

@export_group("Steering")
@export var max_steer_degrees: float = 30.0
@export var steer_response: float = 6.0        ## higher = wheels turn faster
@export var steer_falloff_speed: float = 8.0   ## m/s; at this speed the wheels turn half as far, at 2x a third, and so on

## True while the detective is sitting in the driver's seat.
var is_occupied: bool = false

@onready var _camera_rig: Node3D = $CameraRig
@onready var _camera: Camera3D = $CameraRig/Camera3D


## Optional CarDamage child: dents the bodywork on impacts.
@onready var _damage: CarDamage = get_node_or_null("CarDamage")


func _ready() -> void:
	add_to_group("vehicles")
	if _damage:
		# Ask the physics engine to report what we touch, so impacts can dent the car.
		contact_monitor = true
		max_contacts_reported = 6
	# top_level detaches the rig from the car's rotation, so the camera
	# follows smoothly instead of spinning with the car.
	_camera_rig.top_level = true
	brake = PARKING_BRAKE


func _physics_process(delta: float) -> void:
	if not is_occupied:
		engine_force = 0.0
		brake = PARKING_BRAKE if get_speed_kmh() < 2.0 else COAST_BRAKE
		steering = lerpf(steering, 0.0, 1.0 - exp(-steer_response * delta))
		return

	# Input.get_axis(negative, positive) returns -1..+1 from the two actions.
	var throttle := Input.get_axis("move_back", "move_forward")
	var steer_input := Input.get_axis("move_right", "move_left")  # left (A) = positive = left turn
	var handbrake := Input.is_action_pressed("jump")

	# forward_speed is positive while driving forward (the nose points along +Z).
	var forward_speed := global_transform.basis.z.dot(linear_velocity)

	var drive := 0.0
	var brake_amount := COAST_BRAKE
	if throttle > 0.0:
		if forward_speed < -0.5:
			brake_amount = max_brake_force  # still rolling backwards: brake first
		else:
			# Engine power fades out as the car approaches top_speed, so it can't keep accelerating forever.
			var power_left := clampf(1.0 - pow(forward_speed / top_speed, 2.0), 0.0, 1.0)
			drive = throttle * max_engine_force * power_left
	elif throttle < 0.0:
		if forward_speed > 0.5:
			brake_amount = max_brake_force  # still rolling forwards: brake first
		else:
			# Negative engine force = reverse, fading out near max_reverse_speed.
			var reverse_left := clampf(1.0 - pow(-forward_speed / max_reverse_speed, 2.0), 0.0, 1.0)
			drive = throttle * max_reverse_force * reverse_left

	if handbrake:
		drive = 0.0
		brake_amount = handbrake_force

	engine_force = drive
	brake = brake_amount

	# Wheels turn less at speed so the car stays stable on the road (like real power steering feel).
	var speed_factor := 1.0 / (1.0 + absf(forward_speed) / steer_falloff_speed)
	var target_steer := deg_to_rad(max_steer_degrees) * steer_input * speed_factor
	steering = lerpf(steering, target_steer, 1.0 - exp(-steer_response * delta))


func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
	if _damage == null:
		return
	for i in state.get_contact_count():
		# Impulse / mass = how suddenly the car's speed changed at this contact.
		var change := state.get_contact_impulse(i).length() / mass
		var normal := state.get_contact_local_normal(i)
		if change < _damage.min_impact_speed or absf(normal.y) > 0.7:
			continue  # gentle touch, or the underside landing on the road
		# Mesh edits must happen outside the physics step, hence call_deferred.
		_damage.impact.call_deferred(state.get_contact_local_position(i), change, state.get_contact_collider_object(i))


func repair() -> void:
	if _damage:
		_damage.repair()


func _process(delta: float) -> void:
	if not is_occupied:
		return
	# Target position = a point behind and above the car, in the car's own coordinates.
	var target := global_transform * CAMERA_OFFSET
	var t := 1.0 - exp(-CAMERA_FOLLOW_SPEED * delta)
	_camera_rig.global_position = _camera_rig.global_position.lerp(target, t)
	_camera_rig.look_at(global_position + Vector3.UP * 1.0, Vector3.UP)


## Called by the player when getting in or out.
func set_occupied(value: bool) -> void:
	is_occupied = value
	if value:
		# Snap the camera into place so it doesn't sweep in from wherever it was.
		_camera_rig.global_position = global_transform * CAMERA_OFFSET
		_camera.make_current()
	else:
		engine_force = 0.0
		brake = PARKING_BRAKE


func get_speed_kmh() -> float:
	return linear_velocity.length() * 3.6
