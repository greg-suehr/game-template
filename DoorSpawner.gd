extends Node2D
class_name DoorSpawner

## Spawns DoorInteractable nodes at door positions
## Should be a child of the main game scene

# ============================================================================
# CONFIGURATION
# ============================================================================

const TILE_SIZE = 48

# ============================================================================
# STATE
# ============================================================================

var spawned_doors: Dictionary = {}  # door_id + "_" + room_id -> DoorInteractable

# ============================================================================
# INITIALIZATION
# ============================================================================

func _ready():
	Signals.subscribe("estate.initialized", _on_estate_initialized, self)
	Signals.subscribe("estate.room.unlocked", _on_room_unlocked, self)
	
	# DoorRegistry might initialize after this, so wait a frame
	await get_tree().process_frame
	await get_tree().process_frame
	
	# If estate is already initialized, spawn doors
	if EstateMap.rooms.size() > 0 and DoorRegistry.doors.size() > 0:
		spawn_all_doors()

func _on_estate_initialized(_payload: Dictionary):
	"""Spawn doors after estate is initialized"""
	# Wait for DoorRegistry to populate
	await get_tree().process_frame
	spawn_all_doors()

func _on_room_unlocked(_payload: Dictionary):
	"""Update door states when rooms are unlocked"""
	DoorRegistry.update_door_lock_states()
	_update_all_door_states()

# ============================================================================
# SPAWNING
# ============================================================================

func spawn_all_doors():
	"""Spawn door interactables for all doors"""
	# Clear existing doors
	for door_node in spawned_doors.values():
		if is_instance_valid(door_node):
			door_node.queue_free()
	spawned_doors.clear()
	
	# Spawn new doors
	for door_def in DoorRegistry.doors.values():
		# Spawn two interactables - one in each room
		_spawn_door_in_room(door_def, door_def.room_a_id)
		_spawn_door_in_room(door_def, door_def.room_b_id)
	
	# INFO: print("DoorSpawner: Spawned %d door interactables" % spawned_doors.size())

func _spawn_door_in_room(door_def: DoorDefinition, room_id: String):
	"""Spawn a door interactable in a specific room"""
	var door_tile = door_def.get_door_tile_for_room(room_id)
	if door_tile == Vector2i(-1, -1):
		return
	
	# Convert tile position to world position
	@warning_ignore("integer_division")
	var world_pos = Vector2(door_tile) * TILE_SIZE + Vector2(TILE_SIZE / 2, TILE_SIZE / 2)
	
	# Create door interactable
	var door_node = DoorInteractable.new()
	door_node.name = "Door_%s_%s" % [door_def.door_id, room_id]
	door_node.position = world_pos
	add_child(door_node)
	
	# Configure the door
	door_node.configure(door_def, room_id)
	
	# Connect to transition controller
	door_node.door_used.connect(_on_door_used)
	
	# Store reference
	var key = "%s_%s" % [door_def.door_id, room_id]
	spawned_doors[key] = door_node

func _update_all_door_states():
	"""Update lock state on all spawned doors"""
	for door_node in spawned_doors.values():
		if is_instance_valid(door_node):
			door_node.update_lock_state()

# ============================================================================
# SIGNAL HANDLERS
# ============================================================================

func _on_door_used(door_def: DoorDefinition, from_room_id: String):
	"""Handle door being used - delegate to DoorTransitionController"""
	var transition_controller = get_tree().get_first_node_in_group("door_transition_controller")
	if transition_controller:
		transition_controller.start_door_transition(door_def, from_room_id)
	else:
		push_warning("DoorSpawner: No DoorTransitionController found!")
		# Fallback: Direct teleport without transition
		_fallback_teleport(door_def, from_room_id)

func _fallback_teleport(door_def: DoorDefinition, from_room_id: String):
	"""Fallback teleport if no transition controller exists"""
	var player = get_tree().get_first_node_in_group("player")
	if not player:
		return
	
	var target_room_id = door_def.get_target_room(from_room_id)
	var spawn_tile = door_def.get_spawn_position_for_room(target_room_id)
	@warning_ignore("integer_division")
	var spawn_world = Vector2(spawn_tile) * TILE_SIZE + Vector2(TILE_SIZE / 2, TILE_SIZE / 2)
	
	player.global_position = spawn_world
