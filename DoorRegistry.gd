extends Node

## DoorRegistry - Manages all door definitions for the estate
## Autoload singleton that provides door lookup and position data

const TILESIZE = 48

# ============================================================================
# DATA STORAGE
# ============================================================================

# All door definitions indexed by door_id
var doors: Dictionary = {}  # door_id -> DoorDefinition

# Quick lookup: room_id -> Array[door_id]
var doors_by_room: Dictionary = {}

# TODO: move to some configuration file?
var manual_door_overrides: Dictionary = {
	"example": {
		"door_tile_a": Vector2i(18, 0),
		"door_tile_b": Vector2i(30, 23)
	}
}

# ============================================================================
# INITIALIZATION
# ============================================================================

func _ready():
	Signals.subscribe("estate.initialized", _on_estate_initialized, self)

func _on_estate_initialized(_payload: Dictionary):
	"""Generate door definitions after EstateMap is ready"""
	generate_all_doors()
	# INFO: print("DoorRegistry: Initialized %d doors" % doors.size())

func generate_all_doors():
	"""Generate door definitions for all room connections"""
	doors.clear()
	doors_by_room.clear()
	
	var processed: Dictionary = {}
	
	for room in EstateMap.rooms.values():
		# Initialize doors_by_room entry
		if not doors_by_room.has(room.room_id):
			doors_by_room[room.room_id] = []
		
		for connected_id in room.connected_rooms:
			var door_id = _make_door_id(room.room_id, connected_id)
			
			if processed.has(door_id):
				continue
			processed[door_id] = true
			
			var connected_room = EstateMap.get_room(connected_id)
			if not connected_room:
				continue
			
			# Create door definition with calculated positions
			var door_def = _find_or_create_door_definition(room, connected_room)
			if door_def:
				doors[door_id] = door_def
				
				# Update lookup indices
				if not doors_by_room.has(room.room_id):
					doors_by_room[room.room_id] = []
				if not doors_by_room.has(connected_id):
					doors_by_room[connected_id] = []
				
				doors_by_room[room.room_id].append(door_id)
				doors_by_room[connected_id].append(door_id)

func _make_door_id(room_a: String, room_b: String) -> String:
	"""Create consistent door ID regardless of room order"""
	if room_a < room_b:
		return "%s_%s" % [room_a, room_b]
	return "%s_%s" % [room_b, room_a]

# ============================================================================
# DOOR POSITION CALCULATION
# ============================================================================

func _find_or_create_door_definition(room_a: Room, room_b: Room) -> DoorDefinition:
	"""Create a door definition with calculated positions for two rooms"""
	var door = DoorDefinition.new(room_a.room_id, room_b.room_id)
	# Set initial lock state based on room unlock status
	door.is_unlocked = room_a.is_unlocked and room_b.is_unlocked
	
	var manual_door_key = room_a.room_id + "_" + room_b.room_id
	if manual_door_overrides.has(manual_door_key):
		var manual_door_tiles = manual_door_overrides.get(manual_door_key)
		var local_tile_a = manual_door_tiles.get("door_tile_a")
		var local_tile_b = manual_door_tiles.get("door_tile_b")
		
		var rect_a = room_a.tile_rect
		var door_tile_a_x = rect_a.position.x + local_tile_a.x
		var door_tile_a_y = rect_a.position.y + local_tile_a.y
		var rect_b = room_b.tile_rect
		var door_tile_b_x = rect_b.position.x + local_tile_b.x
		var door_tile_b_y = rect_b.position.y + local_tile_b.y
		
		door.door_tile_a = Vector2i(door_tile_a_x, door_tile_a_y)
		door.door_tile_b = Vector2i(door_tile_b_x, door_tile_b_y)
		door.spawn_position_a = Vector2i(door_tile_a_x, door_tile_a_y)
		door.spawn_position_b = Vector2i(door_tile_b_x, door_tile_b_y)
		# DEBUG: print("Manual door: %s at (%s, %s)" % [room_a, door.door_tile_a.x, door.door_tile_a.y])
		# DEBUG: print("Manual door: %s at (%s, %s)" % [room_b, door.door_tile_b.x, door.door_tile_b.y])
		return door
	
	# Calculate the relative direction from room_a to room_b
	var center_a = room_a.get_center_tile()
	var center_b = room_b.get_center_tile()
	var direction = Vector2(center_b - center_a).normalized()
	
	# Determine which edge of each room should have the door
	var edge_a = _get_room_edge_for_direction(room_a, direction)
	var edge_b = _get_room_edge_for_direction(room_b, -direction)
	
	# Calculate door positions on each room's edge
	door.door_tile_a = _calculate_door_on_edge(room_a, edge_a)
	door.door_tile_b = _calculate_door_on_edge(room_b, edge_b)
	
	# Calculate spawn positions (a few tiles into the room from the door)
	door.spawn_position_a = _calculate_spawn_position(room_a, door.door_tile_a, -direction)
	door.spawn_position_b = _calculate_spawn_position(room_b, door.door_tile_b, direction)
	
	# DEBUG: print("Autodoor: %s at (%s, %s)" % [room_a, door.door_tile_a.x, door.door_tile_a.y])
	
	return door

func _get_room_edge_for_direction(_room: Room, direction: Vector2) -> String:
	"""Determine which edge of the room faces the given direction"""
	# Normalize to cardinal direction
	if abs(direction.x) > abs(direction.y):
		return "east" if direction.x > 0 else "west"
	else:
		return "south" if direction.y > 0 else "north"

func _calculate_door_on_edge(room: Room, edge: String) -> Vector2i:
	"""Calculate door tile position on the specified edge of a room"""
	var rect = room.tile_rect
	var center_x = rect.position.x + rect.size.x / 2
	var center_y = rect.position.y + rect.size.y / 2
	
	match edge:
		"north":
			# Top edge, centered horizontally
			return Vector2i(center_x, rect.position.y)
		"south":
			# Bottom edge, centered horizontally
			return Vector2i(center_x, rect.position.y + rect.size.y - 1)
		"east":
			# Right edge, centered vertically
			return Vector2i(rect.position.x + rect.size.x - 1, center_y)
		"west":
			# Left edge, centered vertically
			return Vector2i(rect.position.x, center_y)
	
	return Vector2i(center_x, center_y)

func _calculate_spawn_position(room: Room, door_tile: Vector2i, inward_direction: Vector2) -> Vector2i:
	"""Calculate spawn position a few tiles into the room from the door"""
	const SPAWN_OFFSET = 2  # Tiles into the room
	
	var spawn = Vector2(door_tile) + inward_direction * SPAWN_OFFSET
	
	# Clamp to room bounds
	var rect = room.tile_rect
	spawn.x = clamp(spawn.x, rect.position.x + 1, rect.position.x + rect.size.x - 2)
	spawn.y = clamp(spawn.y, rect.position.y + 1, rect.position.y + rect.size.y - 2)
	
	return Vector2i(spawn)

# ============================================================================
# QUERY METHODS
# ============================================================================

func get_door(door_id: String) -> DoorDefinition:
	"""Get a door definition by ID"""
	return doors.get(door_id)

func get_door_between_rooms(room_a_id: String, room_b_id: String) -> DoorDefinition:
	"""Get the door connecting two specific rooms"""
	var door_id = _make_door_id(room_a_id, room_b_id)
	return doors.get(door_id)

func get_doors_for_room(room_id: String) -> Array[DoorDefinition]:
	"""Get all doors connected to a room"""
	var result: Array[DoorDefinition] = []
	var door_ids = doors_by_room.get(room_id, [])
	for door_id in door_ids:
		var door = doors.get(door_id)
		if door:
			result.append(door)
	return result

func get_door_tile_in_room(room_id: String, target_room_id: String) -> Vector2i:
	"""Get the door tile position in a room that leads to a target room"""
	var door = get_door_between_rooms(room_id, target_room_id)
	if door:
		return door.get_door_tile_for_room(room_id)
	return Vector2i(-1, -1)

func get_spawn_position_in_room(room_id: String, from_room_id: String) -> Vector2i:
	"""Get where to spawn when entering room_id from from_room_id"""
	var door = get_door_between_rooms(room_id, from_room_id)
	if door:
		return door.get_spawn_position_for_room(room_id)
	return Vector2i(-1, -1)

func get_all_door_tiles() -> Array[Vector2i]:
	"""Get all door tile positions for rendering"""
	var tiles: Array[Vector2i] = []
	for door in doors.values():
		tiles.append(door.door_tile_a)
		tiles.append(door.door_tile_b)
	return tiles

func is_door_unlocked(room_a_id: String, room_b_id: String) -> bool:
	"""Check if the door between two rooms is unlocked"""
	var door = get_door_between_rooms(room_a_id, room_b_id)
	if door:
		return door.is_unlocked
	return false

# ============================================================================
# STATE MANAGEMENT
# ============================================================================

func update_door_lock_states():
	"""Update all door lock states based on room unlock status"""
	for door in doors.values():
		var room_a = EstateMap.get_room(door.room_a_id)
		var room_b = EstateMap.get_room(door.room_b_id)
		if room_a and room_b:
			door.is_unlocked = room_a.is_unlocked and room_b.is_unlocked
