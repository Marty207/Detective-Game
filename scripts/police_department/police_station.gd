extends Node3D
## Miami Metro PD station. The building itself is generated placeholder geometry
## (see tools/generate_police_station.py); this script connects its interactables
## to the game: the case computer, the evidence board and the evidence log.

@onready var _lieutenant: NpcPlaceholder = $NPCs/Vargas


func _ready() -> void:
	$Interactables/CaseComputer.interacted.connect(_on_case_computer)
	$Interactables/EvidenceBoard.interacted.connect(_on_evidence_board)
	$Interactables/EvidenceIntake.interacted.connect(_on_evidence_intake)
	GameState.active_case_changed.connect(_update_dialogue)
	_update_dialogue(GameState.active_case)


func _on_case_computer(player: PlayerController) -> void:
	if get_tree().get_nodes_in_group("case_computer").is_empty():
		_message("The computer won't start.")
		return
	get_tree().call_group("case_computer", "open", player)


func _on_evidence_board(_player: PlayerController) -> void:
	if GameState.has_active_case():
		_message("%s\nNo evidence pinned yet. Visit the scene and start collecting." % GameState.active_case.title)
	else:
		_message("The board is empty. Pick a case on your computer first.")


func _on_evidence_intake(_player: PlayerController) -> void:
	if GameState.has_active_case():
		_message("Evidence log for %s: nothing logged yet." % GameState.active_case.id)
	else:
		_message("Evidence log: no active case.")


func _update_dialogue(case_data: Dictionary) -> void:
	var lieutenant_lines: Array[String] = [
		"Detective. There's a body at the marina. The case file is on your computer.",
		"Don't keep me waiting.",
	]
	if not case_data.is_empty():
		var location: Dictionary = case_data.get("location", {})
		lieutenant_lines = [
			"You're on %s. Get down to %s." % [case_data.title, location.get("name", "the scene")],
			"Talk to people, collect evidence, and bring me something solid.",
		]
	_lieutenant.lines = lieutenant_lines


func _message(text: String) -> void:
	get_tree().call_group("hud", "show_message", text)
