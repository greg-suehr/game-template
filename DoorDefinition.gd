extends RefCounted
class_name DoorDefinition

## Defines a door connection between two rooms with explicit positioning

# ============================================================================
# IDENTITY
# ============================================================================

var door_id: String = ""  # Unique ID, typically "roomA_roomB" (alphabetically sorted)
var room_a_id: String = ""  # First room ID
var room_b_id: String = ""  # Second room ID

# ============================================================================
# POSITIONING (in tile coordinates)
# ============================================================================

# Door tile position in room A (where the door tile is rendered)
var door_tile_a: Vector2i = Vector2i.ZERO

# Door tile position in room B (where the door tile is rendered)  
var door_tile_b: Vector2i = Vector2i.ZERO

# Spawn position when entering room A (where player appears after teleport)
var spawn_position_a: Vector2i = Vector2i.ZERO

# Spawn position when entering room B (where player appears after teleport)
var spawn_position_b: Vector2i = Vector2i.ZERO

# ============================================================================
# STATE
# ============================================================================

var is_unlocked: bool = false
var is_visible: bool = true  # Hidden doors for secrets

# ============================================================================
# INITIALIZATION
# ============================================================================

func _init(p_room_a: String = "", p_room_b: String = ""):
	if p_room_a < p_room_b:
		room_a_id = p_room_a
		room_b_id = p_room_b
	else:
		room_a_id = p_room_b
		room_b_id = p_room_a
	door_id = "%s_%s" % [room_a_id, room_b_id]

# ============================================================================
# QUERY METHODS
# ============================================================================

func get_door_tile_for_room(room_id: String) -> Vector2i:
	"""Get the door tile position for a specific room"""
	if room_id == room_a_id:
		return door_tile_a
	elif room_id == room_b_id:
		return door_tile_b
	return Vector2i(-1, -1)

func get_spawn_position_for_room(room_id: String) -> Vector2i:
	"""Get where player should spawn when entering a room through this door"""
	if room_id == room_a_id:
		return spawn_position_a
	elif room_id == room_b_id:
		return spawn_position_b
	return Vector2i(-1, -1)

func get_target_room(from_room_id: String) -> String:
	"""Get the room on the other side of this door"""
	if from_room_id == room_a_id:
		return room_b_id
	elif from_room_id == room_b_id:
		return room_a_id
	return ""

func connects_room(room_id: String) -> bool:
	"""Check if this door connects to a specific room"""
	return room_id == room_a_id or room_id == room_b_id