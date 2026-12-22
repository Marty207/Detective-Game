extends Node3D
## Level script for the city: places the detective in their office at Miami Metro PD
## and the car in the station parking lot after the city is built, and rescues them
## if they end up in the water.

const RESPAWN_HEIGHT := -3.0

@onready var _city: CityBuilder = $City
@onready var _player: PlayerController = $Player
@onready var _car: VehicleController = $DetectiveCar


func _ready() -> void:
	# Children are ready before their parent, so the city is already built here.
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	_respawn_player()
	_respawn_car()


func _physics_process(_delta: float) -> void:
	if _car.global_position.y < RESPAWN_HEIGHT:
		_respawn_car()
	if not _player.is_driving() and _player.global_position.y < RESPAWN_HEIGHT:
		_respawn_player()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("pause"):
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	elif event is InputEventMouseButton and event.pressed and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _respawn_player() -> void:
	_player.global_position = _city.player_spawn
	_player.set_look_yaw(_city.player_spawn_yaw)
	_player.velocity = Vector3.ZERO


func _respawn_car() -> void:
	_car.global_transform = _city.car_spawn
	_car.linear_velocity = Vector3.ZERO
	_car.angular_velocity = Vector3.ZERO
	_car.repair()
