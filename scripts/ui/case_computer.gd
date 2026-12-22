extends Control
## The case computer in the detective's office: lists every case file and lets you
## pick the one you're working on. Opened by an Interactable (E at the desk).
##
## While open, the mouse is freed for clicking and the player can't move.
## Esc or E closes it.

const STATUS_COLORS := {
	"open": Color(0.95, 0.35, 0.3),
	"closed": Color(0.45, 0.8, 0.5),
	"cold": Color(0.45, 0.65, 0.95),
}

var _player: PlayerController
var _cases: Array[Dictionary] = []
var _list: ItemList
var _details: RichTextLabel
var _activate_button: Button


func _ready() -> void:
	add_to_group("case_computer")
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_build_ui()


func is_open() -> bool:
	return visible


func open(player: PlayerController) -> void:
	_player = player
	_player.set_input_locked(true)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_cases = CaseDatabase.load_all()
	_list.clear()
	for entry in _cases:
		var status: String = entry.get("status", "open")
		var index := _list.add_item("%s   %s   [%s]" % [entry.id, entry.title, status.to_upper()])
		_list.set_item_custom_fg_color(index, STATUS_COLORS.get(status, Color.WHITE))
	visible = true
	if not _cases.is_empty():
		_list.select(0)
		_show_case(0)
	_list.grab_focus()


func close() -> void:
	visible = false
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	if _player:
		_player.set_input_locked(false)


func _input(event: InputEvent) -> void:
	if not visible:
		return
	if event.is_action_pressed("pause") or event.is_action_pressed("interact"):
		close()
		get_viewport().set_input_as_handled()


func _show_case(index: int) -> void:
	if index < 0 or index >= _cases.size():
		return
	var entry := _cases[index]
	var victim: Dictionary = entry.get("victim", {})
	var location: Dictionary = entry.get("location", {})
	var status: String = entry.get("status", "open")
	var text := "[font_size=26][b]%s[/b][/font_size]\n" % entry.title
	text += "[color=#8fb3c9]%s  ·  %s  ·  opened %s[/color]\n" % [entry.id, entry.get("type", "Case"), entry.get("opened", "?")]
	text += "Status: [color=#%s][b]%s[/b][/color]   Priority: %s\n\n" % [
		STATUS_COLORS.get(status, Color.WHITE).to_html(false), status.to_upper(), str(entry.get("priority", "normal")).capitalize()]
	text += "[b]LOCATION[/b]\n%s (%s)\n\n" % [location.get("name", "Unknown"), location.get("district", "?")]
	if not victim.is_empty():
		text += "[b]VICTIM[/b]\n%s, %s — %s\n%s\n\n" % [victim.get("name", "Unknown"), victim.get("age", "?"), victim.get("occupation", ""), victim.get("cause_of_death", "")]
	text += "[b]SUMMARY[/b]\n%s\n\n" % entry.get("summary", "")
	var notes: Array = entry.get("notes", [])
	if not notes.is_empty():
		text += "[b]NOTES[/b]\n"
		for note in notes:
			text += "•  %s\n" % note
	_details.text = text

	var is_active: bool = GameState.has_active_case() and GameState.active_case.id == entry.id
	_activate_button.disabled = status != "open" or is_active
	_activate_button.text = "Current case" if is_active else ("Work this case" if status == "open" else "Case not open")


func _on_activate_pressed() -> void:
	var selected := _list.get_selected_items()
	if selected.is_empty():
		return
	var entry := _cases[selected[0]]
	GameState.set_active_case(entry)
	get_tree().call_group("hud", "show_message", "Active case: %s" % entry.title)
	_show_case(selected[0])


func _build_ui() -> void:
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.55)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(dim)

	var panel := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.04, 0.08, 0.13, 0.97)
	style.border_color = Color(0.25, 0.55, 0.75)
	style.set_border_width_all(2)
	style.set_corner_radius_all(8)
	style.set_content_margin_all(18)
	panel.add_theme_stylebox_override("panel", style)
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.custom_minimum_size = Vector2(1000, 600)
	panel.position = -panel.custom_minimum_size * 0.5
	add_child(panel)

	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 10)
	panel.add_child(column)

	var title := Label.new()
	title.text = "MIAMI METRO POLICE DEPARTMENT"
	title.add_theme_font_size_override("font_size", 24)
	title.add_theme_color_override("font_color", Color(0.85, 0.92, 1.0))
	column.add_child(title)
	var subtitle := Label.new()
	subtitle.text = "Homicide Division  ·  Case Management System"
	subtitle.add_theme_color_override("font_color", Color(0.5, 0.7, 0.85))
	column.add_child(subtitle)

	var row := HBoxContainer.new()
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	row.add_theme_constant_override("separation", 14)
	column.add_child(row)

	_list = ItemList.new()
	_list.custom_minimum_size = Vector2(380, 0)
	_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_list.item_selected.connect(_show_case)
	row.add_child(_list)

	_details = RichTextLabel.new()
	_details.bbcode_enabled = true
	_details.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_details.size_flags_vertical = Control.SIZE_EXPAND_FILL
	row.add_child(_details)

	var buttons := HBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_END
	buttons.add_theme_constant_override("separation", 10)
	column.add_child(buttons)
	var hint := Label.new()
	hint.text = "Esc / E  close"
	hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hint.add_theme_color_override("font_color", Color(0.5, 0.6, 0.7))
	buttons.add_child(hint)
	_activate_button = Button.new()
	_activate_button.text = "Work this case"
	_activate_button.custom_minimum_size = Vector2(170, 38)
	_activate_button.pressed.connect(_on_activate_pressed)
	buttons.add_child(_activate_button)
	var close_button := Button.new()
	close_button.text = "Log off"
	close_button.custom_minimum_size = Vector2(110, 38)
	close_button.pressed.connect(close)
	buttons.add_child(close_button)
