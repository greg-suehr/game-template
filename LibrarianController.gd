extends CharacterBody2D
class_name LibrarianController

## Enhanced player controller with sprite animation support
## Handles movement, interaction, and animation state management

const SPEED = 200.0
const INTERACTION_RANGE = 50.0
const ZOOM = 0.7

var held_item: ItemDefinition = null
var input_blocked: bool = false
var nearby_interactable = null

# Animation tracking
var last_direction = Vector2.RIGHT  # Track last movement direction for idle state
var is_moving = false

@onready var camera = $Camera2D
@onready var animated_sprite = $AnimatedSprite2D
@onready var interaction_area = $InteractionArea

func _ready():
	add_to_group("player")
	Signals.subscribe("player.input.blocked", _on_input_blocked, self)
	
	if camera:
		camera.enabled = true
		camera.zoom = Vector2(ZOOM, ZOOM)
	
	if interaction_area:
		interaction_area.body_entered.connect(_on_interaction_area_entered)
		interaction_area.body_exited.connect(_on_interaction_area_exited)
	
	# Set default animation
	if animated_sprite:
		animated_sprite.play("idle_down")

func _physics_process(_delta):
	if input_blocked:
		return
	
	if Input.is_action_just_pressed("toggle_admin"):
		if GameManager.current_state == GameManager.GameState.DAY:
			Signals.publish("game.admin.toggled", {})
			return
	
	handle_movement()
	handle_interaction()
	update_animation()
	
	move_and_slide()

func handle_movement():
	"""Handle player movement input"""
	var input_vector = Vector2.ZERO
	input_vector.x = Input.get_axis("ui_left", "ui_right")
	input_vector.y = Input.get_axis("ui_up", "ui_down")
	
	if input_vector.length() > 0:
		input_vector = input_vector.normalized()
		velocity = input_vector * SPEED
		last_direction = input_vector
		is_moving = true
	else:
		velocity = velocity.move_toward(Vector2.ZERO, SPEED)
		is_moving = false

func update_animation():
	"""Update sprite animation based on movement"""
	if not animated_sprite:
		return
	
	if is_moving:
		# Determine primary direction for animation
		if abs(last_direction.x) > abs(last_direction.y):
			# Horizontal movement dominant
			if last_direction.x > 0:
				animated_sprite.play("walk_right")
			else:
				animated_sprite.play("walk_left")
		else:
			# Vertical movement dominant
			if last_direction.y > 0:
				animated_sprite.play("walk_down")
			else:
				animated_sprite.play("walk_up")
	else:
		# Play idle animation based on last direction
		if abs(last_direction.x) > abs(last_direction.y):
			if last_direction.x > 0:
				animated_sprite.play("idle_right")
			else:
				animated_sprite.play("idle_left")
		else:
			if last_direction.y > 0:
				animated_sprite.play("idle_down")
			else:
				animated_sprite.play("idle_up")

func handle_interaction():
	"""Handle interaction with nearby objects/NPCs"""
	if Input.is_action_just_pressed("ui_accept"):
		if held_item:
			attempt_use_item()
		elif nearby_interactable:
			# Check if it's a dialogue-enabled NPC
			if nearby_interactable.has_method("start_dialogue"):
				nearby_interactable.start_dialogue()
			elif nearby_interactable.is_in_group("items"):
				attempt_pickup()
	if Input.is_action_just_pressed("dev_skip"):
		GameManager._debug_skip_day()

func attempt_pickup():
	"""Try to pick up a item from the ground"""
	if nearby_interactable and nearby_interactable.is_in_group("items"):	
		var hotbar = get_tree().get_first_node_in_group("inventory_hotbar")
		if hotbar and hotbar.is_full():
			Signals.publish("ui.notification", {
				"message": "Inventory full! Drop or shelve a item first.",
				"type": "warning"
			})
			return
				
		var item_node = nearby_interactable
		if item_node.has_method("pickup"):
			held_item = item_node.item_data
			item_node.pickup()
			print("Picked up: ", held_item.title)
			
			# Emit signal for UI updates
			Signals.publish("player.item_picked_up", {
				"item": held_item
			})
		
func attempt_use_item():
	"""Try to use the held item"""
	# TODO: 
	if nearby_interactable and nearby_interactable.is_in_group("takes_items"):
		var shelf = nearby_interactable
		if shelf.has_method("use_item"):
			if shelf.use_item(held_item):
				
				# Emit signal for UI updates
				Signals.publish("player.item_used", {
					"item": held_item
				})
				
				held_item = null

func _on_interaction_area_entered(body):
	"""Detect when player enters range of interactable object"""
	if body.is_in_group("items") or body.is_in_group("takes_items") or body.is_in_group("npc"):
		nearby_interactable = body
		
		# Show interaction prompt if it's an NPC
		if body.is_in_group("npc"):
			Signals.publish("ui.show_interaction_prompt", {
				"text": "Press [SPACE] to talk"
			})

func _on_interaction_area_exited(body):
	"""Detect when player exits range of interactable object"""
	if body == nearby_interactable:
		nearby_interactable = null
		
		# Hide interaction prompt
		if body.is_in_group("npc"):
			Signals.publish("ui.hide_interaction_prompt", {})

func get_current_room() -> Room:
	"""Get the room the player is currently in"""
	var tilemap = get_tree().get_first_node_in_group("tilemap")
	if tilemap and tilemap.has_method("world_to_room"):
		return tilemap.world_to_room(global_position)
	return null

# ============================================================================
# PUBLIC API
# ============================================================================

func get_facing_direction() -> Vector2:
	"""Get the direction the player is facing"""
	return last_direction

func is_holding_item() -> bool:
	"""Check if player is holding a item"""
	return held_item != null

func drop_held_item():
	"""Drop the currently held item"""
	if held_item:
		# TODO: Spawn item node in world
		Signals.publish("player.item_dropped", {
			"item": held_item,
			"position": global_position
		})
		held_item = null

func set_animation_speed(speed_multiplier: float):
	"""Set the animation playback speed"""
	if animated_sprite:
		animated_sprite.speed_scale = speed_multiplier

# ============================================================================
# Signal Callbacks
# ============================================================================
func _on_input_blocked(payload: Dictionary):
	input_blocked = payload.get("is_blocked", false)
