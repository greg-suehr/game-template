extends Resource
class_name Room

# ============================================================================
# ENUMS
# ============================================================================

enum RoomType {
	STANDARD,
	LARGE,
	CORRIDOR,
	# TODO: RoomType.ENTRANCE is double booked as a "Size" and "Type"
	ENTRANCE,       # Entry points (Grand Hall, Conservatory)
	READING_ROOM,   # General reading/sitting spaces
	ARCHIVE,        # Book-focused storage/study
	RARE_BOOKS,     # Special collections
	CHILDRENS,      # Children's areas
	STUDY,          # Quiet individual study
	MEETING,        # Group gathering spaces
	STORAGE,        # Non-public storage
	OFFICE,         # Staff/admin spaces
	HALLWAY,        # Corridors and passages
	TOWER,          # Tower-specific rooms
	BASEMENT        # Below-ground areas
}

enum Wing {
	WEST,           # Family quarters, private spaces (13 rooms)
	MAIN_HALL,      # Grand public spaces (11 rooms)
	EAST,           # Gallery, conservatory, service (16 rooms)
	TOWER,          # Upper floor bedrooms (14 rooms)
	BASEMENT        # Service areas, secrets (9 rooms)
}

# ============================================================================
# IDENTITY
# ============================================================================

@export var room_id: String
@export var room_name: String
@export var room_type: int = RoomType.READING_ROOM
@export var wing_id: String = ""
var wing: int = Wing.MAIN_HALL

# ============================================================================
# POSITIONING (in tile coordinates)
# ============================================================================

var tile_rect: Rect2i  # x, y, width, height in tiles
var room_width: int = 0
var room_height: int = 0
var room_center: Vector2i = Vector2i.ZERO

@export var global_position: Vector2i = Vector2i.ZERO
@export var room_tiles: Array[Vector2i] = []

@export var doors: Dictionary = {}
## {door_id: {"target_room": "room_id", 
##            "door_position": Vector2i, 
##             "target_door": "door_id"}}

@export var sections: Dictionary = {}
## {section_name: {"tiles": Array[Vector2i], "center": Vector2i}}

# ============================================================================
# PROGRESSION
# ============================================================================

var is_unlocked: bool = false
@export var is_locked: bool = true
@export var is_cleared: bool = false  # Cleared of ghosts
@export var unlock_day: int = 1  # Day this room becomes available
var requires_quest: String = ""  # Quest ID required to unlock
@export var haunting_level: int = 0  # 0 = clear, 1-3 = light to heavy
@export var unlock_requirements: Dictionary = {} 

# ============================================================================
# CAPACITY
# ============================================================================

var max_bookshelves: int = 0
var max_furniture: int = 0
var max_guests: int = 0

# ============================================================================
# CURRENT STATE
# ============================================================================

# TODO: refactor deprecated "random furniture based on an int" FurnitureSpawner behavior
var placed_bookshelves: int = 0
var placed_furniture: int = 0
var current_guests: int = 0
var ghost_infestation_level: float = 0.0  # 0.0 to 1.0

 # TODO: refactor deprecated "random furniture based on an int" FurnitureSpawner behavior
var placed_furniture_positions: Array[Dictionary] = []
## [{furniture_id: String, position: Vector2i, rotation: int}]
var custom_flooring: Dictionary = {}
## {tile_position: tile_id}

# ============================================================================
# SPECIAL PROPERTIES
# ============================================================================

var allows_programs: bool = true
var allows_services: bool = false
var has_entrance: bool = false  # Is this an entry point to the estate?
var connected_rooms: Array[String] = []  # Room IDs of adjacent rooms

# ============================================================================
# INITIALIZATION
# ============================================================================

func _init(p_id: String = "", p_name: String = "", p_type: int = RoomType.READING_ROOM):
	room_id = p_id
	room_name = p_name
	room_type = p_type
	
# ============================================================================
# SPATIAL QUERIES
# ============================================================================

func get_door_global_position(door_id: String) -> Vector2i:
	"""Get global tile position of a door"""
	if not doors.has(door_id):
		return Vector2i.ZERO
	
	var local_pos = doors[door_id].get("door_position", Vector2i.ZERO)
	return global_position + local_pos

func is_tile_walkable(local_tile: Vector2i) -> bool:
	"""Check if tile position is walkable (in room and not blocked by furniture)"""
	if not local_tile in room_tiles:
		return false
	
	# Check furniture blocking
	for furniture in placed_furniture_positions:
		if furniture.get("position") == local_tile:
			# TODO: Check if furniture is walkable type
			return false
	
	return true
	
func get_connected_rooms() -> Array[String]:
	"""Get list of room_ids connected by doors"""
	var connected: Array[String] = []
	for door_data in doors.values():
		var target = door_data.get("target_room", "")
		if target != "" and not target in connected:
			connected.append(target)
	return connected
	
func get_door_to_room(target_room_id: String) -> Vector2i:
	for door in doors:
		if door["target_room"] == target_room_id:
			return door["door_position"]
	# ERROR print("No door to ", target_room_id, " in ", room_name)
	return Vector2i(-1, -1)

# ============================================================================
# CAPACITY QUERIES
# ============================================================================

func get_available_bookshelf_capacity() -> int:
	return max_bookshelves - placed_bookshelves

func get_available_furniture_capacity() -> int:
	return max_furniture - placed_furniture

func get_available_guest_capacity() -> int:
	return max_guests - current_guests

func can_place_bookshelf() -> bool:
	return is_unlocked and is_cleared and placed_bookshelves < max_bookshelves

func can_place_furniture() -> bool:
	return is_unlocked and is_cleared and placed_furniture < max_furniture

func is_full() -> bool:
	return current_guests >= max_guests

func get_occupancy_percentage() -> float:
	if max_guests == 0:
		return 0.0
	return float(current_guests) / float(max_guests)

# ============================================================================
# GUEST MANAGEMENT
# ============================================================================

func add_guest() -> bool:
	if current_guests < max_guests:
		current_guests += 1
		return true
	return false

func remove_guest():
	current_guests = max(0, current_guests - 1)

func clear_all_guests():
	current_guests = 0

# ============================================================================
# GHOST MANAGEMENT
# ============================================================================

func clear_ghosts():
	is_cleared = true
	ghost_infestation_level = 0.0

func increase_infestation(amount: float):
	if not is_cleared:
		ghost_infestation_level = clamp(ghost_infestation_level + amount, 0.0, 1.0)

func decrease_infestation(amount: float):
	ghost_infestation_level = clamp(ghost_infestation_level - amount, 0.0, 1.0)

func is_heavily_infested() -> bool:
	return ghost_infestation_level > 0.7

# ============================================================================
# DISPLAY HELPERS
# ============================================================================

func get_wing_name() -> String:
	match wing:
		Wing.WEST:
			return "West Wing"
		Wing.MAIN_HALL:
			return "Main Hall"
		Wing.EAST:
			return "East Wing"
		Wing.TOWER:
			return "Tower Wing"
		Wing.BASEMENT:
			return "Basement"
		_:
			return "Unknown"

func get_type_name() -> String:
	match room_type:
		RoomType.ENTRANCE:
			return "Entrance"
		RoomType.READING_ROOM:
			return "Reading Room"
		RoomType.ARCHIVE:
			return "Archive"
		RoomType.RARE_BOOKS:
			return "Rare Books"
		RoomType.CHILDRENS:
			return "Children's Area"
		RoomType.STUDY:
			return "Study"
		RoomType.MEETING:
			return "Meeting Room"
		RoomType.STORAGE:
			return "Storage"
		RoomType.OFFICE:
			return "Office"
		RoomType.HALLWAY:
			return "Hallway"
		RoomType.TOWER:
			return "Tower"
		RoomType.BASEMENT:
			return "Basement"
		_:
			return "Unknown"

func get_status_text() -> String:
	if not is_unlocked:
		return "Locked (Day %d)" % unlock_day
	elif not is_cleared:
		return "Haunted (%d%%)" % int(ghost_infestation_level * 100)
	else:
		return "Open"

# ============================================================================
# RECT HELPERS
# ============================================================================

func get_center_tile() -> Vector2i:
	@warning_ignore("integer_division")
	var x_pos = tile_rect.position.x + tile_rect.size.x / 2
	@warning_ignore("integer_division")
	var y_pos = tile_rect.position.y + tile_rect.size.y / 2
	return Vector2i(
		x_pos,
		y_pos
	)

func get_area_tiles() -> int:
	return tile_rect.size.x * tile_rect.size.y

func contains_tile(tile_pos: Vector2i) -> bool:
	return tile_rect.has_point(tile_pos)

func calculate_dimensions():
	"""Calculate room dimensions and center from tiles"""
	if room_tiles.is_empty():
		return
	
	var min_x = room_tiles[0].x
	var max_x = room_tiles[0].x
	var min_y = room_tiles[0].y
	var max_y = room_tiles[0].y
	
	for tile in room_tiles:
		min_x = min(min_x, tile.x)
		max_x = max(max_x, tile.x)
		min_y = min(min_y, tile.y)
		max_y = max(max_y, tile.y)
	
	room_width = max_x - min_x + 1
	room_height = max_y - min_y + 1
	room_center = Vector2i((min_x + max_x) / 2, (min_y + max_y) / 2)
