extends Area2D
class_name DoorInteractable

## Interactive door that players can use to teleport between rooms
## Spawned by DoorSpawner at door tile positions

signal door_used(door_definition: DoorDefinition, from_room_id: String)

# ============================================================================
# CONFIGURATION
# ============================================================================

var door_definition: DoorDefinition
var room_id: String  # Which room this door instance is in
var target_room_id: String  # Where this door leads

# ============================================================================
# STATE
# ============================================================================

var player_in_range: bool = false
var is_locked: bool = true

# ============================================================================
# UI
# ============================================================================

var prompt_label: Label
var door_sprite: Sprite2D

# ============================================================================
# INITIALIZATION
# ============================================================================

func _ready():
	# Set up collision detection
	collision_layer = 0
	collision_mask = 1  # Player layer
	monitoring = true
	monitorable = false
	
	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)
	
	_setup_collision()
	_setup_visuals()

func _setup_collision():
	"""Create collision shape for interaction detection"""
	var collision = CollisionShape2D.new()
	var shape = CircleShape2D.new()
	shape.radius = 24.0  # Interaction radius in pixels
	collision.shape = shape
	add_child(collision)

func _setup_visuals():
	"""Create visual components"""
	# Interaction prompt
	prompt_label = Label.new()
	prompt_label.position = Vector2(-40, -50)
	prompt_label.size = Vector2(80, 20)
	prompt_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	prompt_label.add_theme_font_size_override("font_size", 12)
	prompt_label.visible = false
	add_child(prompt_label)

func configure(p_door_def: DoorDefinition, p_room_id: String):
	"""Configure the door with its definition and room context"""
	door_definition = p_door_def
	room_id = p_room_id
	target_room_id = door_definition.get_target_room(room_id)
	is_locked = not door_definition.is_unlocked
	
	_update_prompt_text()

func _update_prompt_text():
	"""Update the interaction prompt text"""
	if not prompt_label:
		return
	
	if is_locked:
		var target_room = EstateMap.get_room(target_room_id)
		var target_name = target_room.room_name if target_room else "Unknown"
		prompt_label.text = "[Locked] %s" % target_name
		prompt_label.add_theme_color_override("font_color", Color(0.7, 0.3, 0.3))
	else:
		var target_room = EstateMap.get_room(target_room_id)
		var target_name = target_room.room_name if target_room else "Unknown"
		prompt_label.text = "[E] Enter %s" % target_name
		prompt_label.add_theme_color_override("font_color", Color(0.9, 0.9, 0.9))

# ============================================================================
# INTERACTION
# ============================================================================

func _process(_delta):
	if player_in_range and Input.is_action_just_pressed("interact"):
		_attempt_use_door()

func _on_body_entered(body: Node2D):
	"""Player entered interaction range"""
	if body.is_in_group("player"):
		player_in_range = true
		_show_prompt()

func _on_body_exited(body: Node2D):
	"""Player left interaction range"""
	if body.is_in_group("player"):
		player_in_range = false
		_hide_prompt()

func _show_prompt():
	"""Show interaction prompt"""
	if prompt_label:
		_update_prompt_text()
		prompt_label.visible = true
	
	Signals.publish("ui.show.interaction_prompt", {
		"text": prompt_label.text if prompt_label else "[E] Use Door"
	})

func _hide_prompt():
	"""Hide interaction prompt"""
	if prompt_label:
		prompt_label.visible = false
	
	Signals.publish("ui.hide.interaction_prompt", {})

func _attempt_use_door():
	"""Attempt to use the door"""
	if is_locked:
		# Door is locked - show feedback
		Signals.publish("ui.notification", {
			"message": "This door is locked.",
			"type": "warning"
		})
		# TODO: Play locked door sound
		return
	
	# Door is unlocked - emit signal for DoorTransitionController
	emit_signal("door_used", door_definition, room_id)
	
	# Also publish to SignalBus for global handling
	Signals.publish("door.used", {
		"door_id": door_definition.door_id,
		"from_room_id": room_id,
		"to_room_id": target_room_id,
		"door_definition": door_definition
	})

# ============================================================================
# STATE UPDATES
# ============================================================================

func update_lock_state():
	"""Update lock state from door definition"""
	is_locked = not door_definition.is_unlocked
	_update_prompt_text()