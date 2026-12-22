extends Control
## On-screen HUD: the "E  Use ..." prompt and short messages.
##
## Anything can show a message without a reference to the HUD:
##   get_tree().call_group("hud", "show_message", "Text")

@export var player_path: NodePath

const MESSAGE_SECONDS := 4.5

var _player: PlayerController
var _prompt_panel: PanelContainer
var _prompt_label: Label
var _message_panel: PanelContainer
var _message_label: Label
var _message_time_left: float = 0.0


func _ready() -> void:
	add_to_group("hud")
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)

	_prompt_panel = _make_panel()
	_prompt_label = _prompt_panel.get_child(0) as Label
	_prompt_panel.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_prompt_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_prompt_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_prompt_panel.position.y -= 90
	_prompt_panel.visible = false

	_message_panel = _make_panel()
	_message_label = _message_panel.get_child(0) as Label
	_message_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_message_label.custom_minimum_size = Vector2(520, 0)
	_message_panel.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_message_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_message_panel.position.y += 40
	_message_panel.visible = false

	_player = get_node_or_null(player_path) as PlayerController
	if _player:
		_player.focus_changed.connect(_on_focus_changed)


func _process(delta: float) -> void:
	if _message_time_left > 0.0:
		_message_time_left -= delta
		_message_panel.modulate.a = clampf(_message_time_left / 0.5, 0.0, 1.0)
		if _message_time_left <= 0.0:
			_message_panel.visible = false
	# Hide the prompt while a menu has taken over.
	if _player:
		_prompt_panel.visible = _player.focused_interactable != null and not _player.input_locked


func show_message(text: String) -> void:
	_message_label.text = text
	_message_panel.visible = true
	_message_panel.modulate.a = 1.0
	_message_time_left = MESSAGE_SECONDS


func current_message() -> String:
	return _message_label.text if _message_panel.visible else ""


func _on_focus_changed(item: Interactable) -> void:
	if item:
		_prompt_label.text = "E   %s" % item.prompt


func _make_panel() -> PanelContainer:
	var panel := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.05, 0.07, 0.1, 0.82)
	style.set_corner_radius_all(6)
	style.set_content_margin_all(12)
	style.border_color = Color(0.3, 0.75, 0.8, 0.9)
	style.border_width_left = 3
	panel.add_theme_stylebox_override("panel", style)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var label := Label.new()
	label.add_theme_font_size_override("font_size", 18)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	panel.add_child(label)
	add_child(panel)
	return panel
