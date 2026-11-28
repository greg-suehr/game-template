extends Node
class_name RoomLoader

# RoomLoader - Handles asynchronous room scene loading
# Uses Godot's ResourceLoader.load_threaded_* API for non-blocking loads

signal load_started(room_id: String)
signal load_completed(room_id: String, instance: Node2D)
signal load_failed(room_id: String)

const MAX_CONCURRENT_LOADS = 2
const LOAD_TIMEOUT = 60  # Seconds before timing out a load

var loading_queue: Array[LoadRequest] = []
var active_loads: Dictionary = {}  # scene_path -> LoadRequest

class LoadRequest:
	var room_id: String
	var scene_path: String
	var priority: int
	var start_time: float
	var status: int

# ============================================================================
# SCENE PATH RESOLUTION
# ============================================================================

func get_room_scene_path(room_id: String) -> String:
	"""Get the scene file path for a room ID"""
	var room = EstateMap.get_room(room_id)
	if not room:
		push_error("RoomLoader: Unknown room '%s'" % room_id)
		return ""
	
	var wing_folder = get_wing_folder_name(room.wing)
	return "res://Scenes/Rooms/%s/%s.tscn" % [wing_folder, room_id]

func get_wing_folder_name(wing: int) -> String:
	"""Get folder name for a wing enum value"""
	match wing:
		Room.Wing.WEST: return "WestWing"
		Room.Wing.MAIN_HALL: return "MainHall"
		Room.Wing.EAST: return "EastWing"
		Room.Wing.TOWER: return "TowerWing"
		Room.Wing.BASEMENT: return "Basement"
		_: return "Unknown"

# ============================================================================
# LOAD QUEUE MANAGEMENT
# ============================================================================

func queue_load_request(room_id: String, priority: int):
	"""Queue a room for loading with given priority"""
	var scene_path = get_room_scene_path(room_id)
	if scene_path == "":
		return

	# Check if already loading
	if active_loads.has(scene_path):
		# Update priority if higher
		var existing = active_loads[scene_path]
		if priority > existing.priority:
			existing.priority = priority
		return

	# Check if already queued
	for req in loading_queue:
		if req.room_id == room_id:
			if priority > req.priority:
				req.priority = priority
			# Re-sort queue with new priority
			loading_queue.sort_custom(func(a, b): return a.priority > b.priority)
			return

	# Create new request
	var request = LoadRequest.new()
	request.room_id = room_id
	request.scene_path = scene_path
	request.priority = priority
	request.start_time = Time.get_ticks_msec() / 1000.0

	loading_queue.append(request)
	loading_queue.sort_custom(func(a, b): return a.priority > b.priority)

# ============================================================================
# ASYNC LOADING PROCESS
# ============================================================================

func _process(_delta):
	# Start new loads if capacity available
	while active_loads.size() < MAX_CONCURRENT_LOADS and loading_queue.size() > 0:
		var request = loading_queue.pop_front()
		start_async_load(request)

	# Check status of active loads
	var completed = []
	for path in active_loads.keys():
		var request = active_loads[path]
		var status = ResourceLoader.load_threaded_get_status(path)

		match status:
			ResourceLoader.THREAD_LOAD_LOADED:
				completed.append(path)
				on_load_completed(request)

			ResourceLoader.THREAD_LOAD_FAILED:
				completed.append(path)
				on_load_failed(request)

			ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
				completed.append(path)
				on_load_failed(request)

			ResourceLoader.THREAD_LOAD_IN_PROGRESS:
				# Still loading, check for timeout
				var elapsed = (Time.get_ticks_msec() / 1000.0) - request.start_time
				if elapsed > LOAD_TIMEOUT:
					completed.append(path)
					on_load_timeout(request)

	# Remove completed loads
	for path in completed:
		active_loads.erase(path)

func start_async_load(request: LoadRequest):
	"""Start an async load for a room"""
	ResourceLoader.load_threaded_request(request.scene_path)
	active_loads[request.scene_path] = request

	var room_instance = RoomStreamingManager.get_room_instance(request.room_id)
	if room_instance:
		room_instance.load_state = RoomInstance.RoomLoadState.LOADING

	load_started.emit(request.room_id)
	Signals.publish("room.streaming.load_started", {"room_id": request.room_id})

# ============================================================================
# LOAD COMPLETION HANDLERS
# ============================================================================

func on_load_completed(request: LoadRequest):
	"""Handle successful load completion"""
	var scene = ResourceLoader.load_threaded_get(request.scene_path) as PackedScene

	if not scene:
		on_load_failed(request)
		return

	# Instantiate scene
	var instance = scene.instantiate()
	instance.name = "Room_%s" % request.room_id

	# Add to world container
	var rooms_container = get_tree().get_first_node_in_group("rooms_container")
	if not rooms_container:
		push_error("RoomLoader: No rooms_container found!")
		instance.queue_free()
		on_load_failed(request)
		return

	instance.visible = true
	rooms_container.add_child(instance)

	# Update room instance
	var room_instance = RoomStreamingManager.get_room_instance(request.room_id)
	if room_instance:
		room_instance.scene_instance = instance
		room_instance.load_state = RoomInstance.RoomLoadState.LOADED_FULL
		room_instance.last_access_time = Time.get_ticks_msec() / 1000.0

		# Populate with entities
		populate_room_entities(room_instance)

	load_completed.emit(request.room_id, instance)
	# DEBUG: print("RoomLoader: Loaded ", request.room_id)
	Signals.publish("room.streaming.load_completed", {
		"room_id": request.room_id,
		"duration": (Time.get_ticks_msec() / 1000.0) - request.start_time
	})

func on_load_failed(request: LoadRequest):
	"""Handle load failure"""
	push_error("RoomLoader: Failed to load room '%s' from '%s'" % [request.room_id, request.scene_path])
	
	var room_instance = RoomStreamingManager.get_room_instance(request.room_id)
	if room_instance:
		room_instance.load_state = RoomInstance.RoomLoadState.UNLOADED

	load_failed.emit(request.room_id)
	Signals.publish("room.streaming.load_failed", {"room_id": request.room_id})

func on_load_timeout(request: LoadRequest):
	"""Handle load timeout"""
	push_error("RoomLoader: Load timeout for room '%s'" % request.room_id)
	on_load_failed(request)

# ============================================================================
# ENTITY POPULATION
# ============================================================================

func populate_room_entities(room_instance: RoomInstance):
	"""Populate room with furniture, guests, and staff"""
	var room = EstateMap.get_room(room_instance.room_id)
	if not room:
		return

	# Spawn furniture (bookshelves, tables, etc.)
	spawn_room_furniture(room, room_instance)

	# Spawn guests currently in this room
	spawn_room_guests(room, room_instance)

	# Spawn staff currently in this room
	spawn_room_staff(room, room_instance)

	# TODO: Spawn books/objects
	# spawn_room_objects(room, room_instance)

	# TODO: Enable navigation mesh for this room
	# enable_room_navigation(room, room_instance)

func spawn_room_furniture(room: Room, _room_instance: RoomInstance):
	"""Spawn furniture for this room"""
	var furniture_spawner_path = "/root/PrototypeScene/RoomFurnitureSpawner"
	var furniture_spawner = get_node_or_null(furniture_spawner_path)
	
	if furniture_spawner and furniture_spawner.has_method("spawn_shelves_in_room"):
		furniture_spawner.spawn_shelves_in_room(room)
	else:
		push_warning("RoomLoader: RoomFurnitureSpawner not found or missing method")

func spawn_room_guests(room: Room, room_instance: RoomInstance):
	"""Spawn guests currently in this room"""
	var guest_spawner = get_node_or_null("/root/PrototypeScene/GuestSpawner")
	if not guest_spawner:
		return

	# Check if spawner has active guests
	if not guest_spawner.has_method("get") or not guest_spawner.get("active_guests"):
		return
	
	for guest in guest_spawner.active_guests:
		if not is_instance_valid(guest):
			continue

		# Check if guest is in this room
		var guest_room = null
		if guest.has_method("get_current_room"):
			guest_room = guest.get_current_room()
		
		if guest_room and guest_room.room_id == room.room_id:
			# Move guest to new room instance
			var old_parent = guest.get_parent()
			if old_parent:
				old_parent.remove_child(guest)
			room_instance.scene_instance.add_child(guest)
			room_instance.entities.append(guest)

func spawn_room_staff(room: Room, room_instance: RoomInstance):
	"""Spawn staff currently in this room"""
	var staff_spawner_path = "/root/PrototypeScene/StaffSpawner"
	var staff_spawner = get_node_or_null(staff_spawner_path)
	
	if not staff_spawner:
		return
	
	# Check if spawner has active staff
	if not staff_spawner.has_method("get") or not staff_spawner.get("active_staff"):
		return
	
	for staff in staff_spawner.active_staff:
		if not is_instance_valid(staff):
			continue
		
		# Check if staff is in this room
		var staff_room = null
		if staff.has_method("get_current_room"):
			staff_room = staff.get_current_room()
		
		if staff_room and staff_room.room_id == room.room_id:
			# Move staff to new room instance
			var old_parent = staff.get_parent()
			if old_parent:
				old_parent.remove_child(staff)
			room_instance.scene_instance.add_child(staff)
			room_instance.entities.append(staff)

# ============================================================================
# UTILITY
# ============================================================================

func get_loading_stats() -> Dictionary:
	"""Get statistics about current loading state"""
	return {
		"queued_count": loading_queue.size(),
		"active_loads": active_loads.size(),
		"max_concurrent": MAX_CONCURRENT_LOADS
	}
