extends Node
## Global game state (an "autoload": Godot creates it once at startup and every
## script can reach it by name as `GameState`). Holds progress that outlives a
## single scene: which case the detective is working on, and later evidence,
## arrests and save data.

signal active_case_changed(case_data: Dictionary)

## The case the detective chose on the case computer ({} when none).
var active_case: Dictionary = {}


func set_active_case(case_data: Dictionary) -> void:
	active_case = case_data
	active_case_changed.emit(case_data)


func has_active_case() -> bool:
	return not active_case.is_empty()
