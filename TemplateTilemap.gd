extends TileMap

# Tilemap - Renders tiles based on RoomStreamingManager state
# Only renders floor/wall/door tiles for rooms that are currently loaded.
# Integrates with the streaming system to show/hide room tiles dynamically.
#
# - RoomStreamingManager.room_instances indexes active rooms
# - This tilemap is a renderer, not a state manager
# - Entity visibility is coordinated via signals

@onready var estate_map = EstateMap

# Row 0 (basic tiles)
const TILE_FLOOR_UNLOCKED = Vector2i(0, 0)
const TILE_FLOOR_LOCKED = Vector2i(1, 0)
const TILE_WALL = Vector2i(2, 0)
const TILE_DOOR_LOCKED = Vector2i(3, 0)
const TILE_DOOR_UNLOCKED = Vector2i(4, 0)

# Row 1 (wing-specific floor colors)
const TILE_WEST = Vector2i(1, 1)
const TILE_MAIN = Vector2i(2, 1)
const TILE_EAST = Vector2i(3, 1)
const TILE_TOWER = Vector2i(4, 1)
const TILE_BASEMENT = Vector2i(0, 1)

# Track which rooms have rendered tiles (for cleanup, not visibility decisions)
var rendered_rooms: Dictionary = {}  # room_id -> bool (true = tiles exist)

# Track floor tile positions for smart wall rendering
var floor_tiles: Dictionary = {}  # Vector2i -> room_id

# Cache of door positions
var door_positions: Dictionary = {}  # "roomA_roomB" -> Vector2i

# ============================================================================
# INITIALIZATION
# ============================================================================

func _ready():
	add_to_group("tilemap")
	add_to_group("streaming_tilemap")
	
	await get_tree().process_frame
	
	# Subscribe to streaming events - these drive all rendering decisions
	Signals.subscribe("room.streaming.load_completed", _on_room_load_completed, self)
	Signals.subscribe("room.streaming.reactivated", _on_room_reactivated, self)
	Signals.subscribe("room.streaming.buffered", _on_room_buffered, self)
	Signals.subscribe("room.streaming.evicted", _on_room_evicted, self)
	Signals.subscribe("room.streaming.unloaded", _on_room_unloaded, self)
	
	# LOD changes - for tilemap mode, we use these to control visibility
	Signals.subscribe("room.streaming.lod_changed", _on_room_lod_changed, self)
	
	# Subscribe to room state changes
	Signals.subscribe("estate.room.unlocked", _on_room_unlocked, self)
	Signals.subscribe("estate.room.cleared", _on_room_cleared, self)
	
	# Wait for DoorRegistry and other systems
	await get_tree().process_frame
	await get_tree().process_frame
	
	# Initial render of starting rooms
	_render_initial_rooms()

func _render_initial_rooms():
	"""Render the starting rooms that should always be visible"""
	var starting_rooms = ["entrance_conservatory", "librarians_quarters"]
	for room_id in starting_rooms:
		_ensure_room_rendered(room_id)
		_show_room_entities(room_id)

# ============================================================================
# STREAMING EVENT HANDLERS
# ============================================================================

func _on_room_load_completed(payload: Dictionary):
	"""Room has been fully loaded - render and show its tiles"""
	var room_id = payload.get("room_id", "")
	if room_id == "":
		return
	
	_ensure_room_rendered(room_id)
	_show_room_entities(room_id)
	# INFO: print("[Tilemap] Room loaded and visible: %s" % room_id)

func _on_room_reactivated(payload: Dictionary):
	"""Room reactivated from buffer - ensure visible"""
	var room_id = payload.get("room_id", "")
	if room_id == "":
		return
	
	# Re-render if needed (tiles may have been cleared during eviction)
	_ensure_room_rendered(room_id)
	_show_room_entities(room_id)
	# INFO: print("[Tilemap] Room reactivated: %s" % room_id)

func _on_room_buffered(payload: Dictionary):
	"""Room moved to buffer - hide tiles and entities"""
	var room_id = payload.get("room_id", "")
	if room_id == "":
		return
	
	_hide_room_visuals(room_id)
	_hide_room_entities(room_id)
	# INFO: print("[Tilemap] Room buffered (hidden): %s" % room_id)

func _on_room_evicted(payload: Dictionary):
	"""Room evicted from buffer - clear tiles entirely"""
	var room_id = payload.get("room_id", "")
	if room_id == "":
		return
	
	_clear_room_entirely(room_id)
	# INFO: print("[Tilemap] Room evicted (cleared): %s" % room_id)

func _on_room_unloaded(payload: Dictionary):
	"""Room fully unloaded - clear tiles entirely"""
	var room_id = payload.get("room_id", "")
	if room_id == "":
		return
	
	_clear_room_entirely(room_id)
	# INFO: print("[Tilemap] Room unloaded (cleared): %s" % room_id)

func _on_room_lod_changed(payload: Dictionary):
	"""LOD state changed - adjust rendering accordingly"""
	var room_id = payload.get("room_id", "")
	var new_lod = payload.get("new_lod", 0)
	
	if room_id == "":
		return
	
	# In tilemap mode, LOD affects entity visibility, not tile rendering
	# LOD 0 (FULL) = show everything
	# LOD 1 (LOW) = show tiles, hide detailed entities (optional: show simplified)
	# LOD 2+ (CULLED) = hide everything
	
	match new_lod:
		0:  # FULL detail
			_ensure_room_rendered(room_id)
			_show_room_entities(room_id)
		1:  # LOW detail - could show simplified entity markers
			_ensure_room_rendered(room_id)
			_show_room_entities_simplified(room_id)
		_:  # CULLED
			_hide_room_visuals(room_id)
			_hide_room_entities(room_id)

func _on_room_unlocked(payload: Dictionary):
	"""Room unlocked - update tile appearance if rendered"""
	var room_id = payload.get("room_id", "")
	if room_id != "" and rendered_rooms.get(room_id, false):
		# Re-render floor with unlocked color
		var room = EstateMap.get_room(room_id)
		if room:
			_render_room_floor(room)

func _on_room_cleared(payload: Dictionary):
	"""Room cleared of incursion - update tile appearance if rendered"""
	var room_id = payload.get("room_id", "")
	if room_id != "" and rendered_rooms.get(room_id, false):
		var room = EstateMap.get_room(room_id)
		if room:
			_render_room_floor(room)

# ============================================================================
# CORE RENDERING METHODS
# ============================================================================

func _ensure_room_rendered(room_id: String):
	"""Ensure room tiles exist in tilemap (idempotent)"""
	if rendered_rooms.get(room_id, false):
		return  # Already rendered
	
	var room = EstateMap.get_room(room_id)
	if not room:
		push_warning("TempalteTilemap: Unknown room '%s'" % room_id)
		return
	
	# Phase 1: Render floor
	_render_room_floor(room)
	
	# Phase 2: Render walls (checking adjacent rooms)
	_render_room_walls(room)
	
	# Phase 3: Render doors to connected rooms
	_render_room_doors(room)
	
	rendered_rooms[room_id] = true

func _hide_room_visuals(room_id: String):
	"""Hide tiles without clearing tracking data (for quick reactivation)"""
	var room = EstateMap.get_room(room_id)
	if not room:
		return
	
	var rect = room.tile_rect
	for x in range(rect.position.x, rect.position.x + rect.size.x):
		for y in range(rect.position.y, rect.position.y + rect.size.y):
			erase_cell(0, Vector2i(x, y))
	
	# Also clear walls around the room
	_clear_room_walls(room)
	
	# Mark as not rendered, but keep floor_tiles for quick re-render
	rendered_rooms[room_id] = false

func _clear_room_entirely(room_id: String):
	"""Fully clear tiles and all tracking data for a room"""
	_hide_room_visuals(room_id)
	
	# Clear floor tile tracking for this room
	var to_remove = []
	for pos in floor_tiles.keys():
		if floor_tiles[pos] == room_id:
			to_remove.append(pos)
	for pos in to_remove:
		floor_tiles.erase(pos)
	
	# Clear door cache entries involving this room
	var door_keys_to_remove = []
	for key in door_positions.keys():
		if room_id in key:
			door_keys_to_remove.append(key)
	for key in door_keys_to_remove:
		door_positions.erase(key)
	
	rendered_rooms.erase(room_id)

# ============================================================================
# ENTITY VISIBILITY MANAGEMENT
# ============================================================================
# These methods coordinate with the entity system to show/hide sprites
# that exist in a room. This is CRITICAL for performance - ghosts and 
# incursion sprites must be hidden when their room is not loaded.

func _show_room_entities(room_id: String):
	"""Show all entities associated with a room"""
	# Method 1: Query EntityManager (when implemented)
	# var entities = EntityManager.get_entities_in_room(room_id)
	# for entity in entities:
	#     if is_instance_valid(entity):
	#         entity.visible = true
	#         entity.process_mode = Node.PROCESS_MODE_INHERIT
	
	# Method 2: Query RoomInstance (current architecture)
	var room_instance = _get_room_instance(room_id)
	if room_instance:
		for entity in room_instance.entities:
			if is_instance_valid(entity):
				entity.visible = true
				entity.process_mode = Node.PROCESS_MODE_INHERIT
	
	# Method 3: Signal-based (cleanest, allows systems to manage their own)
	Signals.publish("room.visibility.show", {"room_id": room_id})

func _hide_room_entities(room_id: String):
	"""Hide all entities associated with a room"""
	var room_instance = _get_room_instance(room_id)
	if room_instance:
		for entity in room_instance.entities:
			if is_instance_valid(entity):
				entity.visible = false
				entity.process_mode = Node.PROCESS_MODE_DISABLED
	
	Signals.publish("room.visibility.hide", {"room_id": room_id})

func _show_room_entities_simplified(room_id: String):
	"""Show simplified entity representations (for LOD)"""
	# For LOW LOD, we might:
	# 1. Hide detailed sprites, show simple colored circles
	# 2. Hide all entities but keep tiles
	# 3. Show entity count indicators
	
	# For now, just hide entities in LOW LOD mode
	_hide_room_entities(room_id)
	
	# Future: Create simple entity markers
	# Signals.publish("room.visibility.simplified", {"room_id": room_id})

func _get_room_instance(room_id: String) -> Node:
	"""Get RoomInstance from RoomStreamingManager"""
	var streaming_manager = get_node_or_null("/root/RoomStreamingManager")
	if streaming_manager and streaming_manager.has_method("get_room_instance"):
		return streaming_manager.get_room_instance(room_id)
	return null

# ============================================================================
# FLOOR RENDERING
# ============================================================================

func _render_room_floor(room: Room):
	"""Render floor tiles for a room"""
	var rect = room.tile_rect
	var floor_tile = get_wing_floor_tile(room.wing) if room.is_unlocked else TILE_FLOOR_LOCKED
	
	for x in range(rect.position.x, rect.position.x + rect.size.x):
		for y in range(rect.position.y, rect.position.y + rect.size.y):
			var pos = Vector2i(x, y)
			set_cell(0, pos, 0, floor_tile)
			floor_tiles[pos] = room.room_id

func get_wing_floor_tile(wing: int) -> Vector2i:
	match wing:
		Room.Wing.WEST: return TILE_WEST
		Room.Wing.MAIN_HALL: return TILE_MAIN
		Room.Wing.EAST: return TILE_EAST
		Room.Wing.TOWER: return TILE_TOWER
		Room.Wing.BASEMENT: return TILE_BASEMENT
		_: return TILE_FLOOR_UNLOCKED

# ============================================================================
# WALL RENDERING
# ============================================================================

func _render_room_walls(room: Room):
	"""Render walls around room perimeter where there's no adjacent floor"""
	var rect = room.tile_rect
	
	# Top wall
	for x in range(rect.position.x, rect.position.x + rect.size.x):
		_set_wall_if_empty(Vector2i(x, rect.position.y - 1))
	
	# Bottom wall
	for x in range(rect.position.x, rect.position.x + rect.size.x):
		_set_wall_if_empty(Vector2i(x, rect.position.y + rect.size.y))
	
	# Left wall
	for y in range(rect.position.y, rect.position.y + rect.size.y):
		_set_wall_if_empty(Vector2i(rect.position.x - 1, y))
	
	# Right wall
	for y in range(rect.position.y, rect.position.y + rect.size.y):
		_set_wall_if_empty(Vector2i(rect.position.x + rect.size.x, y))

func _set_wall_if_empty(pos: Vector2i):
	"""Set wall tile only if no floor tile exists at this position"""
	if not floor_tiles.has(pos) and get_cell_source_id(0, pos) == -1:
		set_cell(0, pos, 0, TILE_WALL)

func _clear_room_walls(room: Room):
	"""Clear wall tiles around a room (if no adjacent rendered room needs them)"""
	var rect = room.tile_rect
	
	# Top wall
	for x in range(rect.position.x, rect.position.x + rect.size.x):
		_clear_wall_if_orphaned(Vector2i(x, rect.position.y - 1))
	
	# Bottom wall
	for x in range(rect.position.x, rect.position.x + rect.size.x):
		_clear_wall_if_orphaned(Vector2i(x, rect.position.y + rect.size.y))
	
	# Left wall
	for y in range(rect.position.y, rect.position.y + rect.size.y):
		_clear_wall_if_orphaned(Vector2i(rect.position.x - 1, y))
	
	# Right wall
	for y in range(rect.position.y, rect.position.y + rect.size.y):
		_clear_wall_if_orphaned(Vector2i(rect.position.x + rect.size.x, y))

func _clear_wall_if_orphaned(pos: Vector2i):
	"""Clear wall tile only if no adjacent rendered floor needs it"""
	var neighbors = [
		pos + Vector2i(0, -1),
		pos + Vector2i(0, 1),
		pos + Vector2i(-1, 0),
		pos + Vector2i(1, 0)
	]
	
	for neighbor in neighbors:
		if floor_tiles.has(neighbor) and rendered_rooms.get(floor_tiles[neighbor], false):
			return  # Wall still needed by adjacent room
	
	erase_cell(0, pos)

# ============================================================================
# DOOR RENDERING
# ============================================================================

func _render_room_doors(room: Room):
	"""Render doors connecting this room to its neighbors"""
	for connected_id in room.connected_rooms:
		var connected_room = EstateMap.get_room(connected_id)
		if not connected_room:
			continue
		
		_render_door_between_rooms(room, connected_room)

func _render_door_between_rooms(room_a: Room, room_b: Room):
	"""Render door between two rooms"""
	var door_pos = _find_door_position(room_a, room_b)
	if door_pos == Vector2i(-1, -1):
		return
	
	# Determine door tile based on room states
	var door_tile = TILE_DOOR_UNLOCKED if (room_a.is_unlocked and room_b.is_unlocked) else TILE_DOOR_LOCKED
	
	set_cell(0, door_pos, 0, door_tile)
	
	# Cache door position
	var key = _connection_key(room_a.room_id, room_b.room_id)
	door_positions[key] = door_pos

func _find_door_position(room_a: Room, room_b: Room) -> Vector2i:
	"""Find door position between two rooms"""
	# Try DoorRegistry first
	if DoorRegistry:
		var door = DoorRegistry.get_door_between_rooms(room_a.room_id, room_b.room_id)
		if door:
			return door.door_tile_a
	
	# Fallback to calculated position
	return _calculate_door_position(room_a, room_b)

func _calculate_door_position(room_a: Room, room_b: Room) -> Vector2i:
	"""Calculate door position for adjacent rooms"""
	var rect_a = room_a.tile_rect
	var rect_b = room_b.tile_rect
	
	# Check horizontal adjacency (rooms side by side)
	if rect_a.end.x == rect_b.position.x or rect_b.end.x == rect_a.position.x:
		var y_overlap = _get_overlap(
			rect_a.position.y, rect_a.end.y,
			rect_b.position.y, rect_b.end.y
		)
		if y_overlap[1] > y_overlap[0]:
			var door_y = (y_overlap[0] + y_overlap[1]) / 2
			var door_x = rect_a.end.x - 1 if rect_a.end.x == rect_b.position.x else rect_b.end.x - 1
			return Vector2i(door_x, door_y)
	
	# Check vertical adjacency (rooms above/below)
	if rect_a.end.y == rect_b.position.y or rect_b.end.y == rect_a.position.y:
		var x_overlap = _get_overlap(
			rect_a.position.x, rect_a.end.x,
			rect_b.position.x, rect_b.end.x
		)
		if x_overlap[1] > x_overlap[0]:
			var door_x = (x_overlap[0] + x_overlap[1]) / 2
			var door_y = rect_a.end.y - 1 if rect_a.end.y == rect_b.position.y else rect_b.end.y - 1
			return Vector2i(door_x, door_y)
	
	return Vector2i(-1, -1)

func _get_overlap(a_min: int, a_max: int, b_min: int, b_max: int) -> Array:
	"""Get overlap range between two 1D ranges"""
	return [max(a_min, b_min), min(a_max, b_max)]

func _connection_key(a: String, b: String) -> String:
	return a + "_" + b if a < b else b + "_" + a

# ============================================================================
# QUERY FUNCTIONS (Compatible with existing systems)
# ============================================================================

func get_room_at_position(tile_pos: Vector2i) -> Room:
	"""Get room at tile position (only returns rendered rooms)"""
	var room_id = floor_tiles.get(tile_pos, "")
	if room_id != "" and rendered_rooms.get(room_id, false):
		return EstateMap.get_room(room_id)
	return null

func world_to_room(world_pos: Vector2) -> Room:
	"""Convert world position to room (only returns rendered rooms)"""
	var tile_pos = local_to_map(to_local(world_pos))
	return get_room_at_position(tile_pos)

func get_door_tile_position(room_a_id: String, room_b_id: String) -> Vector2i:
	"""Get door tile position between two rooms"""
	var key = _connection_key(room_a_id, room_b_id)
	return door_positions.get(key, Vector2i(-1, -1))

func get_door_world_position(room_a_id: String, room_b_id: String) -> Vector2:
	"""Get door world position between two rooms"""
	var tile_pos = get_door_tile_position(room_a_id, room_b_id)
	if tile_pos == Vector2i(-1, -1):
		return Vector2.ZERO
	return map_to_local(tile_pos)

func is_door_at_position(tile_pos: Vector2i) -> bool:
	"""Check if door exists at tile position"""
	for pos in door_positions.values():
		if pos == tile_pos:
			return true
	return false

func is_room_visible(room_id: String) -> bool:
	"""Check if a room is currently visible (tiles rendered)"""
	return rendered_rooms.get(room_id, false)

# ============================================================================
# DEBUG FUNCTIONS
# ============================================================================

func get_rendered_room_count() -> int:
	"""Get count of currently rendered rooms"""
	var count = 0
	for room_id in rendered_rooms:
		if rendered_rooms[room_id]:
			count += 1
	return count

func get_rendered_room_ids() -> Array:
	"""Get list of currently rendered room IDs"""
	var ids = []
	for room_id in rendered_rooms:
		if rendered_rooms[room_id]:
			ids.append(room_id)
	return ids

func force_render_all_rooms():
	"""Debug: Force render all rooms (bypasses streaming)"""
	for room in EstateMap.rooms.values():
		_ensure_room_rendered(room.room_id)

func debug_print_state():
	"""Debug: Print current tilemap state"""
	print("=== TempalteTilemap State ===")
	print("Rendered rooms: %d" % get_rendered_room_count())
	print("Floor tiles tracked: %d" % floor_tiles.size())
	print("Door positions cached: %d" % door_positions.size())
	for room_id in rendered_rooms:
		print("  %s: %s" % [room_id, "visible" if rendered_rooms[room_id] else "hidden"])
