class_name Interactable
extends Area3D
## Something the detective can use with E: a computer, a person, an evidence locker...
##
## Usage: add an Interactable with a CollisionShape3D child where the object is, set
## `prompt`, and connect the `interacted` signal (or extend this script) to react.
## The player looks for Interactables on collision layer 5 ("interactables").

signal interacted(player: PlayerController)

@export var prompt: String = "Interact"
@export var enabled: bool = true
## Shown in the HUD when used, if nothing is connected to `interacted`. Handy for
## simple flavour objects that only need to say something.
@export_multiline var message: String = ""

const LAYER_INTERACTABLES := 16  ## bit value of physics layer 5


func _ready() -> void:
	collision_layer = LAYER_INTERACTABLES
	collision_mask = 0
	monitoring = false
	monitorable = true


func interact(player: PlayerController) -> void:
	if not enabled:
		return
	if interacted.get_connections().is_empty() and message != "":
		get_tree().call_group("hud", "show_message", message)
	interacted.emit(player)
