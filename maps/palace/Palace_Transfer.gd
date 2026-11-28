extends Area2D
## An RPG Maker "Transfer Player" event, converted. Emits `transfer_requested` when the
## player (any body in group "player") touches it, or when `activate()` is called for
## action-button events. Connect to it (or to PalaceMap.transfer_requested) from your own
## scene-flow code -- this script does not change scenes itself.

signal transfer_requested(target_scene: String, target_tile: Vector2i, facing: Vector2)

@export_file("*.tscn") var target_scene: String = ""
@export var target_map_id: int = 0
@export var target_tile: Vector2i = Vector2i.ZERO
## Direction to face after arriving. Vector2.ZERO = keep the current facing.
@export var facing: Vector2 = Vector2.ZERO
@export_enum("Action Button:0", "Player Touch:1") var trigger: int = 1


func _ready() -> void:
	collision_layer = 0
	collision_mask = 1
	if trigger == 1:
		body_entered.connect(_on_body_entered)


func _on_body_entered(body: Node) -> void:
	if body.is_in_group("player"):
		activate()


func activate() -> void:
	transfer_requested.emit(target_scene, target_tile, facing)
