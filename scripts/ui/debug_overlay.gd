extends CanvasLayer
## On-screen performance and player info. Toggle with F3.

@export var player_path: NodePath

var _player: PlayerController

@onready var _label: Label = $Label


func _ready() -> void:
	if not player_path.is_empty():
		_player = get_node_or_null(player_path) as PlayerController


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("toggle_debug"):
		visible = not visible


func _process(_delta: float) -> void:
	if not visible:
		return

	var lines: PackedStringArray = [
		"FPS: %d" % Engine.get_frames_per_second(),
		"Draw calls: %d" % Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
		"Static memory: %.0f MB" % (Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0),
	]
	if _player:
		if _player.is_driving():
			lines.append("Driving: %.0f km/h" % _player.current_vehicle.get_speed_kmh())
		else:
			lines.append("Speed: %.1f m/s  %s" % [_player.get_horizontal_speed(), "(running)" if _player.is_running else ""])
			lines.append("On floor: %s" % _player.is_on_floor())
	lines.append("")
	if _player and _player.is_driving():
		lines.append("W/S accelerate/brake/reverse | A/D steer | Space handbrake")
	else:
		lines.append("WASD move | Shift run | Space jump | Mouse look")
	lines.append("F enter/exit car | Esc release mouse | F3 hide")
	_label.text = "\n".join(lines)
