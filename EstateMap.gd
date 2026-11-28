extends Node

# Manages all rooms in the estate, their connections, and unlock progression.
# This is the canonical source of truth for estate spatial layout.

# Scaling factor for tile coordinates
const SCALE = 2

# All rooms in the estate
var rooms: Dictionary = {}  # room_id -> Room

# Quick access collections
var rooms_by_wing: Dictionary = {}  # Wing enum -> Array[Room]
var unlocked_rooms: Array[Room] = []
var cleared_rooms: Array[Room] = []

func _ready():
	initialize_estate_map()
	Signals.subscribe("game.day.started", _on_day_started, self)

# ============================================================================
# INITIALIZATION
# ============================================================================

func initialize_estate_map():	
	_create_west_wing_rooms()
	
	_setup_all_connections()
	
	organize_rooms_by_wing()
	
	# Starting rooms are already unlocked and cleared
	var entrance = get_room("entrance_conservatory")
	if entrance:
		entrance.is_unlocked = true
		entrance.is_cleared = true
		unlocked_rooms.append(entrance)
		cleared_rooms.append(entrance)
	
	var quarters = get_room("librarians_quarters")
	if quarters:
		quarters.is_unlocked = true
		quarters.is_cleared = true
		unlocked_rooms.append(quarters)
		cleared_rooms.append(quarters)
	
	Signals.publish("estate.initialized", {})
	#print("EstateMap: Initialized %d rooms across %d wings" % [rooms.size(), rooms_by_wing.size()])

func _create_west_wing_rooms():
	var r1 = create_room(
		"entrance", "Entrance", 
		Room.RoomType.ENTRANCE, Room.Wing.WEST,
		Rect2i(0, 0, 25, 15),  # Palace_Map001 (map-local tiles; must match map_size)
		4, 6, 15
	)
	r1.unlock_day = 1
	r1.has_entrance = true
	
	var r2 = create_room(
		"room_2", "Room 2",
		Room.RoomType.HALLWAY, Room.Wing.WEST,
		Rect2i(0, 0, 16, 13),  # Palace_Map002 (map-local tiles; must match map_size)
		2, 4, 20
	)
	r2.unlock_day = 1
	
	var r3 = create_room(
		"room_3", "Room 3",
		Room.RoomType.OFFICE, Room.Wing.WEST,
		Rect2i(0, 0, 12, 11),  # Palace_Map003 (map-local tiles; must match map_size)
		6, 8, 5
	)
	r3.unlock_day = 1
	
# ============================================================================
# ROOM CONNECTIONS
# ============================================================================

func _setup_all_connections():
	connect_rooms("entrance", "room_3")
	connect_rooms("room_2", "room_3")

# ============================================================================
# ROOM CREATION & CONNECTION HELPERS
# ============================================================================

func create_room(id: String, room_name: String, type: int, wing: int, rect: Rect2i, 
				 shelves: int, furniture: int, guests: int) -> Room:
	var room = Room.new(id, room_name, type)
	room.wing = wing
	room.tile_rect = rect
	room.max_bookshelves = shelves
	room.max_furniture = furniture
	room.max_guests = guests
	rooms[id] = room
	return room

func connect_rooms(room_a_id: String, room_b_id: String):
	if rooms.has(room_a_id) and rooms.has(room_b_id):
		var room_a = rooms[room_a_id]
		var room_b = rooms[room_b_id]
		
		# Avoid duplicate connections
		if not room_b_id in room_a.connected_rooms:
			room_a.connected_rooms.append(room_b_id)
		if not room_a_id in room_b.connected_rooms:
			room_b.connected_rooms.append(room_a_id)
	else:
		push_warning("EstateMap: Cannot connect rooms - '%s' or '%s' not found" % [room_a_id, room_b_id])

func organize_rooms_by_wing():
	rooms_by_wing.clear()
	for wing in Room.Wing.values():
		var thisTypedArray: Array[Room] = []
		rooms_by_wing[wing] = thisTypedArray
	
	for room in rooms.values():
		if rooms_by_wing.has(room.wing):
			rooms_by_wing[room.wing].append(room)

# ============================================================================
# ROOM ACCESS
# ============================================================================

func get_room(room_id: String) -> Room:
	return rooms.get(room_id)

func get_rooms_in_wing(wing: int) -> Array[Room]:
	return rooms_by_wing.get(wing, [])

func get_all_entrance_rooms() -> Array[Room]:
	var entrances: Array[Room] = []
	for room in rooms.values():
		if room.has_entrance:
			entrances.append(room)
	return entrances

func get_connected_rooms(room_id: String) -> Array[Room]:
	var connected: Array[Room] = []
	var room = get_room(room_id)
	if room:
		for conn_id in room.connected_rooms:
			var conn_room = get_room(conn_id)
			if conn_room:
				connected.append(conn_room)
	return connected

func get_all_rooms() -> Array[Room]:
	var room_objs: Array[Room] = []
	for room in rooms.values():
		room_objs.append(room)
	return room_objs

# ============================================================================
# UNLOCK & CLEAR OPERATIONS
# ============================================================================

func unlock_room(room_id: String) -> bool:
	var room = get_room(room_id)
	if room and not room.is_unlocked:
		# Check if quest requirement is met
		if room.requires_quest != "":
			if not QuestState.is_quest_completed(room.requires_quest):
				return false
		
		room.is_unlocked = true
		unlocked_rooms.append(room)

		Signals.publish("estate.room.unlocked", {
			"room_id": room_id
		})
		
		check_wing_completion(room.wing)
		return true
	return false

func clear_room(room_id: String) -> bool:
	var room = get_room(room_id)
	if room and room.is_unlocked and not room.is_cleared:
		room.clear_ghosts()
		cleared_rooms.append(room)
		
		Signals.publish("estate.room.cleared", {
			"room_id": room_id
		})
		
		return true
	return false

func check_wing_completion(wing: int):
	var wing_rooms = get_rooms_in_wing(wing)
	var all_cleared = true
	for room in wing_rooms:
		if not room.is_cleared:
			all_cleared = false
			break
	
	if all_cleared and wing_rooms.size() > 0:
		Signals.publish("estate.wing.completed", {
			"wing": wing
		})

# ============================================================================
# DAY PROGRESSION
# ============================================================================

func _on_day_started(_payload: Dictionary):
	var current_day = GameManager.current_day
	
	# Auto-unlock rooms based on day progression
	for room in rooms.values():
		if not room.is_unlocked and room.unlock_day <= current_day and room.requires_quest == "":
			unlock_room(room.room_id)

# ============================================================================
# CAPACITY QUERIES
# ============================================================================

func get_total_capacity() -> Dictionary:
	var totals = {
		"bookshelves": 0,
		"furniture": 0,
		"guests": 0
	}
	
	for room in cleared_rooms:
		totals["bookshelves"] += room.max_bookshelves
		totals["furniture"] += room.max_furniture
		totals["guests"] += room.max_guests
	
	return totals

func get_current_usage() -> Dictionary:
	var usage = {
		"bookshelves": 0,
		"furniture": 0,
		"guests": 0
	}
	
	for room in cleared_rooms:
		usage["bookshelves"] += room.placed_bookshelves
		usage["furniture"] += room.placed_furniture
		usage["guests"] += room.current_guests
	
	return usage

func get_unlockable_rooms() -> Array[Room]:
	var unlockable: Array[Room] = []
	for room in rooms.values():
		if not room.is_unlocked and room.unlock_day <= GameManager.current_day:
			unlockable.append(room)
	return unlockable

func get_rooms_needing_clearing() -> Array[Room]:
	var needs_clearing: Array[Room] = []
	for room in unlocked_rooms:
		if not room.is_cleared:
			needs_clearing.append(room)
	return needs_clearing

# ============================================================================
# PATHFINDING SUPPORT
# ============================================================================

func find_path_between_rooms(from_id: String, to_id: String) -> Array[String]:
	"""BFS pathfinding between rooms. Returns array of room IDs or empty if no path."""
	if from_id == to_id:
		return [from_id]
	
	var visited: Dictionary = {}
	var queue: Array = [[from_id]]
	
	while queue.size() > 0:
		var path = queue.pop_front()
		var current_id = path[path.size() - 1]
		
		if current_id == to_id:
			var result: Array[String] = []
			for id in path:
				result.append(id)
			return result
		
		if visited.has(current_id):
			continue
		visited[current_id] = true
		
		var current_room = get_room(current_id)
		if current_room and current_room.is_unlocked:
			for neighbor_id in current_room.connected_rooms:
				if not visited.has(neighbor_id):
					var neighbor_room = get_room(neighbor_id)
					if neighbor_room and neighbor_room.is_unlocked:
						var new_path = path.duplicate()
						new_path.append(neighbor_id)
						queue.append(new_path)
	
	return []  # No path found

func get_distance_between_rooms(from_id: String, to_id: String) -> int:
	"""Returns number of rooms between two rooms, or -1 if no path."""
	var path = find_path_between_rooms(from_id, to_id)
	if path.size() == 0:
		return -1
	return path.size() - 1

# ============================================================================
# SERIALIZATION
# ============================================================================

func serialize() -> Dictionary:
	var room_states = {}
	for room_id in rooms:
		var room = rooms[room_id]
		room_states[room_id] = {
			"is_unlocked": room.is_unlocked,
			"is_cleared": room.is_cleared,
			"placed_bookshelves": room.placed_bookshelves,
			"placed_furniture": room.placed_furniture,
			"ghost_infestation_level": room.ghost_infestation_level
		}
	
	return {
		"room_states": room_states
	}

func deserialize(data: Dictionary):
	var room_states = data.get("room_states", {})
	
	unlocked_rooms.clear()
	cleared_rooms.clear()
	
	for room_id in room_states:
		var room = get_room(room_id)
		if room:
			var state = room_states[room_id]
			room.is_unlocked = state.get("is_unlocked", false)
			room.is_cleared = state.get("is_cleared", false)
			room.placed_bookshelves = state.get("placed_bookshelves", 0)
			room.placed_furniture = state.get("placed_furniture", 0)
			room.ghost_infestation_level = state.get("ghost_infestation_level", 0.0)
			
			if room.is_unlocked:
				unlocked_rooms.append(room)
			if room.is_cleared:
				cleared_rooms.append(room)
	
	#print("EstateMap: Loaded state for %d rooms" % room_states.size())
