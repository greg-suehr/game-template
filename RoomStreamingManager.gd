extends Node

# RoomStreamingManager - Central coordinator for room loading/unloading and LOD
# Autoload singleton that manages the entire streaming pipeline
#
# CRITICAL FIX: When use_tilemap_rendering = true, this manager coordinates
# visibility through signals that the Tilemap responds to. The LOD
# system is adapted to work with tiles rather than scene instances.

const TILE_SIZE = 48
const ZONE_IMMEDIATE = 0  # Player's current room + logically connected rooms
const ZONE_NEAR = 1       # Geographically adjacent rooms (within N tiles)
const ZONE_MEDIUM = 2     # Visible in camera but farther away
const ZONE_FAR = 3        # Beyond camera but within buffer distance

const LOAD_DISTANCES = {
	ZONE_IMMEDIATE: 0,      # Always loaded
	ZONE_NEAR: 3,           # Within 3 tile-widths
	ZONE_MEDIUM: 10,        # Within 10 tile-widths
	ZONE_FAR: 20            # Within 20 tile-widths (buffer pool)
}

var room_loader: RoomLoader
var room_instances = {}  # { room_id: RoomInstance }
var lod_manager: RoomLODManager
var buffer_pool: RoomBufferPool
var spatial_index: SpatialIndex

# Toggle this when Room Scene files are available
# When true: rooms are rendered via TileMap, not scene instances
var use_tilemap_rendering: bool = true

# Container nodes for scene organization (used when use_tilemap_rendering = false)
var rooms_container: Node2D
var lod_viewports_container: Node2D
var lod_layer: Node2D

var frame_counter = 0
var UPDATE_INTERVAL = 10  # Update every N frames to reduce overhead
var is_initialized = false

# Track the player's last known room to detect transitions
var _last_player_room_id: String = ""

func _ready():
	# Create container nodes
	_create_container_nodes()
	
	# Initialize child systems
	room_loader = RoomLoader.new()
	room_loader.name = "RoomLoader"
	add_child(room_loader)
	
	lod_manager = RoomLODManager.new()
	lod_manager.name = "RoomLODManager"
	add_child(lod_manager)
	
	buffer_pool = RoomBufferPool.new()
	buffer_pool.name = "RoomBufferPool"
	add_child(buffer_pool)
	
	# Create spatial index for geographical queries
	spatial_index = SpatialIndex.new()
	
	# Subscribe to EstateMap initialization
	Signals.subscribe("estate.initialized", _on_estate_initialized, self)
	
	print("[StreamingManager] Ready (tilemap_mode=%s)" % use_tilemap_rendering)

func _create_container_nodes():
	"""Create container nodes for room organization"""
	# Container for all loaded room scenes
	rooms_container = Node2D.new()
	rooms_container.name = "RoomsContainer"
	rooms_container.add_to_group("rooms_container")
	get_tree().root.call_deferred("add_child", rooms_container)
	
	# Container for LOD viewports
	lod_viewports_container = Node2D.new()
	lod_viewports_container.name = "LODViewportsContainer"
	lod_viewports_container.add_to_group("lod_viewports")
	get_tree().root.call_deferred("add_child", lod_viewports_container)
	
	# Layer for LOD sprites
	lod_layer = Node2D.new()
	lod_layer.name = "LODLayer"
	lod_layer.add_to_group("lod_layer")
	lod_layer.z_index = -1  # Behind full-detail rooms
	get_tree().root.call_deferred("add_child", lod_layer)

func _on_estate_initialized(_payload: Dictionary):
	"""Initialize streaming system after EstateMap is ready"""
	if is_initialized:
		return
	
	# Build spatial index from EstateMap data
	spatial_index.build_index()
	is_initialized = true
	
	print("[StreamingManager] Initialized with %d rooms" % EstateMap.rooms.size())

func _process(_delta):
	if not is_initialized:
		return
	
	# Update every N frames to reduce overhead
	frame_counter += 1
	if frame_counter % UPDATE_INTERVAL != 0:
		return
	
	# Get player's current room
	var player_room = get_player_current_room()
	if not player_room:
		return
	
	# Detect room transitions for logging/debugging
	if player_room.room_id != _last_player_room_id:
		print("[StreamingManager] Player moved: %s -> %s" % [_last_player_room_id, player_room.room_id])
		_last_player_room_id = player_room.room_id
	
	# Categorize all rooms by zone
	var zones = categorize_rooms_by_zone(player_room)
	
	# Process loading for each zone
	# In tilemap mode, we process all zones to ensure proper LOD transitions
	for zone_level in [ZONE_IMMEDIATE, ZONE_NEAR, ZONE_MEDIUM, ZONE_FAR]:
		var rooms_in_zone = zones[zone_level]
		for room_id in rooms_in_zone:
			ensure_room_loaded(room_id, zone_level)
	
	# Unload rooms beyond FAR zone (with buffer pool consideration)
	unload_distant_rooms(zones)
	
	# Update LOD for loaded rooms
	update_room_lod_states(player_room, zones)

# ============================================================================
# PLAYER & ROOM DETECTION
# ============================================================================

func get_player_current_room() -> Room:
	"""Get the room the player is currently in"""
	var player = get_tree().get_first_node_in_group("player")
	if not player:
		return null
	
	# Try tilemap method first
	var tilemap = get_tree().get_first_node_in_group("tilemap")
	if tilemap and tilemap.has_method("world_to_room"):
		var room = tilemap.world_to_room(player.global_position)
		if room:
			return room
	
	# Fallback: Manual position check against all rooms
	var player_tile = Vector2i(player.global_position / TILE_SIZE)
	for room in EstateMap.rooms.values():
		if room.tile_rect.has_point(player_tile):
			return room
	
	# Ultimate fallback: Return entrance room
	return EstateMap.get_room("entrance_conservatory")

# ============================================================================
# ZONE CATEGORIZATION
# ============================================================================

func categorize_rooms_by_zone(player_room: Room) -> Dictionary:
	"""Categorize all rooms by their zone relative to player"""
	var zones = {
		ZONE_IMMEDIATE: [],
		ZONE_NEAR: [],
		ZONE_MEDIUM: [],
		ZONE_FAR: []
	}
	
	var player_room_id = player_room.room_id
	
	# ZONE_IMMEDIATE: Current room + logically connected rooms (doors)
	zones[ZONE_IMMEDIATE].append(player_room_id)
	for connected_id in player_room.connected_rooms:
		if connected_id not in zones[ZONE_IMMEDIATE]:
			zones[ZONE_IMMEDIATE].append(connected_id)
	
	# Use SpatialIndex for geographical distance-based zones
	for room in EstateMap.rooms.values():
		if room.room_id in zones[ZONE_IMMEDIATE]:
			continue  # Already categorized
		
		var distance = spatial_index.calculate_rect_distance(
			player_room.tile_rect, 
			room.tile_rect
		)
		
		if distance <= LOAD_DISTANCES[ZONE_NEAR]:
			zones[ZONE_NEAR].append(room.room_id)
		elif distance <= LOAD_DISTANCES[ZONE_MEDIUM]:
			zones[ZONE_MEDIUM].append(room.room_id)
		elif distance <= LOAD_DISTANCES[ZONE_FAR]:
			zones[ZONE_FAR].append(room.room_id)
	
	return zones

# ============================================================================
# ROOM LOADING MANAGEMENT
# ============================================================================

func ensure_room_loaded(room_id: String, zone_level: int):
	"""Ensure a room is loaded based on its zone level"""
	var room_instance = room_instances.get(room_id)
	
	if not room_instance:
		# Create new room instance tracking object
		room_instance = RoomInstance.new()
		room_instance.room_id = room_id
		room_instance.load_state = RoomInstance.RoomLoadState.UNLOADED
		room_instances[room_id] = room_instance
	
	match room_instance.load_state:
		RoomInstance.RoomLoadState.UNLOADED:
			# Check buffer pool first (warm cache)
			if buffer_pool.has_room(room_id):
				# Reactivate from buffer
				buffer_pool.reactivate_room(room_id)
				room_instance.load_state = RoomInstance.RoomLoadState.LOADED_FULL
				# Signal is published by buffer_pool.reactivate_room()
			else:
				# Start load
				queue_room_for_loading(room_id, zone_level)
		
		RoomInstance.RoomLoadState.QUEUED, RoomInstance.RoomLoadState.LOADING:
			# Already loading, just update priority
			update_load_priority(room_id, zone_level)
		
		RoomInstance.RoomLoadState.LOADED_FULL, RoomInstance.RoomLoadState.LOADED_LOD:
			# Already loaded, update last access time
			room_instance.last_access_time = Time.get_ticks_msec() / 1000.0
		
		RoomInstance.RoomLoadState.BUFFERED:
			# Move from buffer to active
			buffer_pool.reactivate_room(room_id)
			room_instance.load_state = RoomInstance.RoomLoadState.LOADED_FULL
		
		RoomInstance.RoomLoadState.UNLOADING:
			# Cancel unload operation
			cancel_unload(room_id)
			room_instance.load_state = RoomInstance.RoomLoadState.LOADED_FULL

func queue_room_for_loading(room_id: String, zone_level: int):
	"""Queue a room for async loading or tilemap rendering"""
	var room = EstateMap.get_room(room_id)
	if not room:
		push_warning("RoomStreamingManager: Cannot queue unknown room '%s'" % room_id)
		return
	
	var priority = calculate_load_priority(room_id, zone_level, room)
	var room_instance = room_instances[room_id]
	room_instance.load_state = RoomInstance.RoomLoadState.QUEUED
	room_instance.load_priority = priority
	
	if use_tilemap_rendering:
		# Tilemap mode: "loading" is instant - just mark as loaded and signal
		room_instance.load_state = RoomInstance.RoomLoadState.LOADED_FULL
		room_instance.last_access_time = Time.get_ticks_msec() / 1000.0
		
		# This signal tells Tilemap to render the tiles
		Signals.publish("room.streaming.load_completed", {
			"room_id": room_id,
			"duration": 0.0
		})
	else:
		# Scene mode: Use async loader
		room_loader.queue_load_request(room_id, priority)

func update_load_priority(room_id: String, zone_level: int):
	"""Update priority of an already-queued room load"""
	var room = EstateMap.get_room(room_id)
	if not room:
		return
	
	var priority = calculate_load_priority(room_id, zone_level, room)
	var room_instance = room_instances[room_id]
	room_instance.load_priority = priority
	
	if not use_tilemap_rendering:
		# Update priority in loader queue (only relevant for scene loading)
		room_loader.queue_load_request(room_id, priority)

func cancel_unload(room_id: String):
	"""Cancel an in-progress unload operation"""
	var room_instance = room_instances.get(room_id)
	if room_instance:
		room_instance.load_state = RoomInstance.RoomLoadState.LOADED_FULL

func calculate_load_priority(room_id: String, zone_level: int, player_room: Room) -> int:
	"""Calculate loading priority for a room"""
	var base_priority = 1000 - (zone_level * 250)  # Immediate=1000, Near=750, etc.
	
	# Boost priority for logically connected rooms (player might navigate there)
	if room_id in player_room.connected_rooms:
		base_priority += 500
	
	# Boost priority for rooms with active entities
	if has_active_entities(room_id):
		base_priority += 100
	
	# Boost priority for rooms on the main gameplay path
	if is_story_critical(room_id):
		base_priority += 200
	
	return base_priority

# ============================================================================
# ROOM UNLOADING MANAGEMENT
# ============================================================================

func unload_distant_rooms(zones: Dictionary):
	"""Unload rooms that are too far from player"""
	var all_active_rooms = []
	for zone_level in zones.values():
		all_active_rooms.append_array(zone_level)
	
	for room_id in room_instances.keys():
		if room_id in all_active_rooms:
			continue  # Room should stay loaded
		
		var room_instance = room_instances[room_id]
		
		# Only unload rooms that are fully loaded
		if room_instance.load_state in [
			RoomInstance.RoomLoadState.LOADED_FULL,
			RoomInstance.RoomLoadState.LOADED_LOD
		]:
			# Move to buffer pool instead of immediate unload
			buffer_pool.add_room_to_buffer(room_id, room_instance)

# ============================================================================
# LOD MANAGEMENT
# ============================================================================

func update_room_lod_states(player_room: Room, zones: Dictionary):
	"""Update LOD state for all loaded rooms based on zone membership"""
	for room_id in room_instances.keys():
		var room_instance = room_instances[room_id]
		
		# Only update LOD for loaded rooms
		if room_instance.load_state not in [
			RoomInstance.RoomLoadState.LOADED_FULL,
			RoomInstance.RoomLoadState.LOADED_LOD
		]:
			continue
		
		# Determine target LOD based on zone
		var target_lod = _get_target_lod_for_room(room_id, zones)
		var current_lod = room_instance.current_lod
		
		# Only emit signal if LOD actually changed
		if target_lod != current_lod:
			var old_lod = current_lod
			room_instance.current_lod = target_lod
			
			# Update load state to match LOD
			if target_lod == RoomLODManager.RoomLODState.FULL:
				room_instance.load_state = RoomInstance.RoomLoadState.LOADED_FULL
			elif target_lod == RoomLODManager.RoomLODState.LOW:
				room_instance.load_state = RoomInstance.RoomLoadState.LOADED_LOD
			
			# Signal the LOD change - Tilemap and other systems respond
			Signals.publish("room.streaming.lod_changed", {
				"room_id": room_id,
				"old_lod": old_lod,
				"new_lod": target_lod
			})
			
			# In scene mode, also call the LOD manager
			if not use_tilemap_rendering:
				lod_manager.update_room_lod(room_instance, player_room, spatial_index)

func _get_target_lod_for_room(room_id: String, zones: Dictionary) -> int:
	"""Determine target LOD based on zone membership"""
	if room_id in zones[ZONE_IMMEDIATE]:
		return RoomLODManager.RoomLODState.FULL
	elif room_id in zones[ZONE_NEAR]:
		return RoomLODManager.RoomLODState.FULL  # Still full detail when near
	elif room_id in zones[ZONE_MEDIUM]:
		return RoomLODManager.RoomLODState.LOW
	elif room_id in zones[ZONE_FAR]:
		return RoomLODManager.RoomLODState.CULLED
	else:
		return RoomLODManager.RoomLODState.CULLED

# ============================================================================
# HELPER QUERIES
# ============================================================================

func has_active_entities(room_id: String) -> bool:
	"""Check if room has active guests/staff/NPCs"""
	var room_instance = room_instances.get(room_id)
	if not room_instance:
		return false
	
	return room_instance.entities.size() > 0

func is_story_critical(room_id: String) -> bool:
	"""Check if room is story-critical (always prioritize loading)"""
	var room = EstateMap.get_room(room_id)
	if not room:
		return false
	
	return room.has_entrance

func debug_render_rooms(room_ids: Array):
	"""Force render specific rooms via tilemap (debug/testing)"""
	var tilemap = get_streaming_tilemap()
	if tilemap and tilemap.has_method("_ensure_room_rendered"):
		for room_id in room_ids:
			tilemap._ensure_room_rendered(room_id)

func debug_clear_all_rooms():
	"""Clear all rendered rooms from tilemap (debug/testing)"""
	var tilemap = get_streaming_tilemap()
	if tilemap and tilemap.has_method("_clear_room_entirely"):
		for room_id in room_instances.keys():
			tilemap._clear_room_entirely(room_id)

# ============================================================================
# PUBLIC ACCESSORS
# ============================================================================

func get_streaming_tilemap() -> TileMap:
	"""Get reference to the streaming tilemap if it exists"""
	return get_tree().get_first_node_in_group("streaming_tilemap")

func get_room_instance(room_id: String) -> RoomInstance:
	"""Get RoomInstance tracking object for a room"""
	return room_instances.get(room_id)

func get_loaded_room_count() -> int:
	"""Get count of currently loaded rooms"""
	var count = 0
	for room_instance in room_instances.values():
		if room_instance.load_state in [
			RoomInstance.RoomLoadState.LOADED_FULL,
			RoomInstance.RoomLoadState.LOADED_LOD
		]:
			count += 1
	return count

func get_buffered_room_count() -> int:
	"""Get count of rooms in buffer pool"""
	return buffer_pool.buffered_rooms.size()

func is_room_loaded(room_id: String) -> bool:
	"""Check if a room is currently loaded (full or LOD)"""
	var room_instance = room_instances.get(room_id)
	if not room_instance:
		return false
	return room_instance.load_state in [
		RoomInstance.RoomLoadState.LOADED_FULL,
		RoomInstance.RoomLoadState.LOADED_LOD
	]

func get_room_lod(room_id: String) -> int:
	"""Get current LOD level for a room (-1 if not loaded)"""
	var room_instance = room_instances.get(room_id)
	if not room_instance:
		return -1
	return room_instance.current_lod

func debug_print_state():
	"""Debug: Print current streaming state"""
	print("=== RoomStreamingManager State ===")
	print("Initialized: %s" % is_initialized)
	print("Tilemap mode: %s" % use_tilemap_rendering)
	print("Loaded rooms: %d" % get_loaded_room_count())
	print("Buffered rooms: %d" % get_buffered_room_count())
	print("Player room: %s" % _last_player_room_id)
	print("")
	print("Room states:")
	for room_id in room_instances.keys():
		var ri = room_instances[room_id]
		print("  %s: state=%d, lod=%d" % [room_id, ri.load_state, ri.current_lod])
