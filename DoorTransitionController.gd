extends CanvasLayer
class_name DoorTransitionController

## Handles door transition effects: fade to black, teleport, fade in
## Add to main game scene and assign to "door_transition_controller" group

signal transition_started(from_room_id: String, to_room_id: String)
signal transition_midpoint(to_room_id: String)  # When teleport happens
signal transition_completed(to_room_id: String)

# ============================================================================
# CONFIGURATION
# ============================================================================

const TILE_SIZE = 48

@export var fade_duration: float = 0.3  # Seconds for each fade
@export var hold_duration: float = 0.1  # Seconds to hold at black
@export var door_sound_path: String = ""  # Path to door sound effect

# ============================================================================
# STATE
# ============================================================================

enum TransitionState { IDLE, FADING_OUT, HOLDING, FADING_IN }

var current_state: TransitionState = TransitionState.IDLE
var pending_door_def: DoorDefinition = null
var pending_from_room: String = ""
var pending_to_room: String = ""

# ============================================================================
# UI ELEMENTS
# ============================================================================

var fade_rect: ColorRect
var tween: Tween

# ============================================================================
# AUDIO
# ============================================================================

var door_sound: AudioStreamPlayer

# ============================================================================
# INITIALIZATION
# ============================================================================

func _ready():
	add_to_group("door_transition_controller")
	
	# Set layer to be on top of everything
	layer = 100
	
	# Create fade overlay
	_create_fade_rect()
	
	# Create audio player
	_create_audio_player()
	
	# Subscribe to door events
	Signals.subscribe("door.used", _on_door_used, self)

func _create_fade_rect():
	"""Create the black fade overlay"""
	fade_rect = ColorRect.new()
	fade_rect.name = "FadeRect"
	fade_rect.color = Color(0, 0, 0, 0)  # Start transparent
	fade_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	
	# Make it cover the full screen
	fade_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	fade_rect.size = get_viewport().get_visible_rect().size * 2  # Extra large to be safe
	fade_rect.position = -fade_rect.size / 2
	
	add_child(fade_rect)

func _create_audio_player():
	"""Create audio player for door sounds"""
	door_sound = AudioStreamPlayer.new()
	door_sound.name = "DoorSound"
	door_sound.bus = "SFX"  # Assumes SFX bus exists
	add_child(door_sound)
	
	# Try to load door sound
	if door_sound_path != "":
		var stream = load(door_sound_path)
		if stream:
			door_sound.stream = stream

# ============================================================================
# TRANSITION CONTROL
# ============================================================================

func start_door_transition(door_def: DoorDefinition, from_room_id: String):
	"""Start a door transition sequence"""
	if current_state != TransitionState.IDLE:
		push_warning("DoorTransitionController: Already transitioning!")
		return
	
	pending_door_def = door_def
	pending_from_room = from_room_id
	pending_to_room = door_def.get_target_room(from_room_id)
	
	print("DoorTransitionController: Starting transition from %s to %s" % [from_room_id, pending_to_room])
	
	emit_signal("transition_started", from_room_id, pending_to_room)
	
	# Play door sound
	_play_door_sound()
	
	# Disable player input during transition
	_set_player_input_enabled(false)
	
	# Start fade out
	_start_fade_out()

func _start_fade_out():
	"""Begin fading to black"""
	current_state = TransitionState.FADING_OUT
	
	# Kill any existing tween
	if tween and tween.is_valid():
		tween.kill()
	
	tween = create_tween()
	tween.tween_property(fade_rect, "color:a", 1.0, fade_duration)
	tween.tween_callback(_on_fade_out_complete)

func _on_fade_out_complete():
	"""Called when fade to black is complete"""
	current_state = TransitionState.HOLDING
	
	# Perform the actual teleport
	_perform_teleport()
	
	# Ensure target room is loaded
	_ensure_room_loaded()
	
	emit_signal("transition_midpoint", pending_to_room)
	
	# Hold at black briefly, then fade in
	if tween and tween.is_valid():
		tween.kill()
	
	tween = create_tween()
	tween.tween_interval(hold_duration)
	tween.tween_callback(_start_fade_in)

func _start_fade_in():
	"""Begin fading from black"""
	current_state = TransitionState.FADING_IN
	
	if tween and tween.is_valid():
		tween.kill()
	
	tween = create_tween()
	tween.tween_property(fade_rect, "color:a", 0.0, fade_duration)
	tween.tween_callback(_on_fade_in_complete)

func _on_fade_in_complete():
	"""Called when fade from black is complete"""
	current_state = TransitionState.IDLE
	
	# Re-enable player input
	_set_player_input_enabled(true)
	
	emit_signal("transition_completed", pending_to_room)
	
	# Clear pending data
	pending_door_def = null
	pending_from_room = ""
	pending_to_room = ""

# ============================================================================
# TELEPORT LOGIC
# ============================================================================

func _perform_teleport():
	"""Actually move the player to the new position"""
	var player = get_tree().get_first_node_in_group("player")
	if not player:
		push_error("DoorTransitionController: No player found!")
		return
	
	if not pending_door_def:
		push_error("DoorTransitionController: No door definition!")
		return
	
	# Get spawn position in target room
	var spawn_tile = pending_door_def.get_spawn_position_for_room(pending_to_room)
	if spawn_tile == Vector2i(-1, -1):
		# Fallback to room center
		var target_room = EstateMap.get_room(pending_to_room)
		if target_room:
			spawn_tile = target_room.get_center_tile()
	
	# Convert to world position
	var spawn_world = Vector2(spawn_tile) * TILE_SIZE + Vector2(TILE_SIZE / 2, TILE_SIZE / 2)
	
	# Teleport player
	player.global_position = spawn_world
	player.velocity = Vector2.ZERO
	
	print("DoorTransitionController: Teleported player to %s (tile %s)" % [spawn_world, spawn_tile])

func _ensure_room_loaded():
	"""Make sure the target room is loaded via RoomStreamingManager"""
	# Check if RoomStreamingManager exists
	var streaming_manager = get_node_or_null("/root/RoomStreamingManager")
	if not streaming_manager:
		# Try finding it in the tree
		streaming_manager = get_tree().get_first_node_in_group("room_streaming_manager")
	
	if streaming_manager and streaming_manager.has_method("ensure_room_loaded"):
		# Request immediate load of target room
		streaming_manager.ensure_room_loaded(pending_to_room, 0)  # ZONE_IMMEDIATE = 0

# ============================================================================
# HELPER METHODS
# ============================================================================

func _play_door_sound():
	"""Play the door transition sound"""
	if door_sound and door_sound.stream:
		door_sound.play()
	else:
		# TODO: Load a default door sound if none specified
		pass

func _set_player_input_enabled(enabled: bool):
	"""Enable or disable player input during transitions"""
	var player = get_tree().get_first_node_in_group("player")
	if player:
		player.set_physics_process(enabled)
		player.set_process(enabled)

# ============================================================================
# SIGNAL HANDLERS
# ============================================================================

func _on_door_used(payload: Dictionary):
	"""Handle door.used signal from SignalBus"""
	var door_def = payload.get("door_definition")
	var from_room = payload.get("from_room_id", "")
	
	if door_def and from_room != "":
		# Only start if we're not already transitioning
		if current_state == TransitionState.IDLE:
			start_door_transition(door_def, from_room)

# ============================================================================
# PUBLIC API
# ============================================================================

func is_transitioning() -> bool:
	"""Check if a transition is currently in progress"""
	return current_state != TransitionState.IDLE

func cancel_transition():
	"""Cancel any in-progress transition (use sparingly)"""
	if current_state == TransitionState.IDLE:
		return
	
	if tween and tween.is_valid():
		tween.kill()
	
	fade_rect.color.a = 0
	current_state = TransitionState.IDLE
	_set_player_input_enabled(true)
	
	pending_door_def = null
	pending_from_room = ""
	pending_to_room = ""
