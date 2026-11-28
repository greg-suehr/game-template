extends Node
class_name RoomBufferPool

# RoomBufferPool - Manages a pool of recently-accessed rooms
# Prevents thrashing by keeping rooms "warm" with cooldown periods
#
# CRITICAL: In tilemap mode, entities must be explicitly hidden when buffered,
# as there are no scene_instances to toggle visibility on.

const BUFFER_POOL_SIZE = 8  # Maximum rooms in buffer
const BUFFER_COOLDOWN = 5.0  # Seconds before eligible for unload
const MEMORY_BUDGET_MB = 512  # Maximum memory for buffered rooms

var buffered_rooms: Dictionary = {}  # room_id -> BufferEntry
var lru_queue: Array[String] = []  # Least-recently-used queue

class BufferEntry:
	var room_id: String
	var room_instance: RoomInstance
	var buffer_time: float
	var memory_estimate: float

# ============================================================================
# BUFFER MANAGEMENT
# ============================================================================

func add_room_to_buffer(room_id: String, room_instance: RoomInstance):
	"""Add a room to the buffer pool (soft unload)"""
	# Check if already buffered
	if buffered_rooms.has(room_id):
		# Update access time and move to end of LRU
		lru_queue.erase(room_id)
		lru_queue.append(room_id)
		buffered_rooms[room_id].buffer_time = Time.get_ticks_msec() / 1000.0
		return
	
	# Check buffer capacity
	while buffered_rooms.size() >= BUFFER_POOL_SIZE:
		evict_oldest_room()
	
	# Check memory budget
	var estimated_memory = estimate_room_memory(room_instance)
	while get_total_buffer_memory() + estimated_memory > MEMORY_BUDGET_MB:
		if buffered_rooms.is_empty():
			break
		evict_oldest_room()
		
	# Add to buffer
	var entry = BufferEntry.new()
	entry.room_id = room_id
	entry.room_instance = room_instance
	entry.buffer_time = Time.get_ticks_msec() / 1000.0
	entry.memory_estimate = estimated_memory
		
	buffered_rooms[room_id] = entry
	lru_queue.append(room_id)
	
	# Update room state
	room_instance.load_state = RoomInstance.RoomLoadState.BUFFERED
	
	# Hide scene instance (if scene-based rendering)
	if room_instance.scene_instance:
		room_instance.scene_instance.visible = false
		room_instance.scene_instance.process_mode = Node.PROCESS_MODE_DISABLED
	
	# Hide LOD components
	if room_instance.lod_sprite:
		room_instance.lod_sprite.visible = false
	
	# CRITICAL: Hide all entities in this room
	# This is essential for tilemap mode where there's no scene_instance to hide
	_hide_room_entities(room_instance)
	
	Signals.publish("room.streaming.buffered", {"room_id": room_id})
	# INFO: rint("[BufferPool] Room buffered: %s (pool size: %d)" % [room_id, buffered_rooms.size()])

func reactivate_room(room_id: String) -> bool:
	"""Reactivate a buffered room (quick load)"""
	if not buffered_rooms.has(room_id):
		return false
		
	var entry = buffered_rooms[room_id]
		
	# Reactivate scene instance (if scene-based rendering)
	if entry.room_instance.scene_instance:
		entry.room_instance.scene_instance.visible = true
		entry.room_instance.scene_instance.process_mode = Node.PROCESS_MODE_INHERIT
	
	# Show LOD sprite if it was the active representation
	# (LOD manager will handle switching to full detail if needed)
	
	entry.room_instance.load_state = RoomInstance.RoomLoadState.LOADED_FULL
	
	# CRITICAL: Show all entities in this room
	_show_room_entities(entry.room_instance)
		
	# Remove from buffer
	buffered_rooms.erase(room_id)
	lru_queue.erase(room_id)
	
	Signals.publish("room.streaming.reactivated", {"room_id": room_id})
	# INFO: print("[BufferPool] Room reactivated: %s" % room_id)
	return true

func evict_oldest_room():
	"""Evict the oldest room from buffer (LRU policy)"""
	if lru_queue.is_empty():
		return
	
	# Get oldest room
	var room_id = lru_queue.pop_front()
	var entry = buffered_rooms.get(room_id)
	
	if not entry:
		return
	
	# Check cooldown
	var current_time = Time.get_ticks_msec() / 1000.0
	if current_time - entry.buffer_time < BUFFER_COOLDOWN:
		# Put back at end of queue if cooldown not expired
		lru_queue.append(room_id)
		return
		
	# Actually unload the room
	unload_room(entry.room_instance)
	buffered_rooms.erase(room_id)
	
	Signals.publish("room.streaming.evicted", {"room_id": room_id})
	# INFO: print("[BufferPool] Room evicted: %s" % room_id)

# ============================================================================
# UNLOADING
# ============================================================================

func unload_room(room_instance: RoomInstance) -> bool:
	"""Fully unload a room from memory"""
	if not room_instance:
		return false
	
	# Despawn all entities - this is the CRITICAL part for performance
	for entity in room_instance.entities:
		if is_instance_valid(entity):
			# Remove from scene tree
			if entity.get_parent():
				entity.get_parent().remove_child(entity)
			
			# Free the entity (or return to pool if pooled)
			if entity.has_method("return_to_pool"):
				entity.return_to_pool()
			else:
				entity.queue_free()
	
	room_instance.entities.clear()
	
	# Free LOD components
	if room_instance.lod_sprite:
		room_instance.lod_sprite.queue_free()
		room_instance.lod_sprite = null
	
	if room_instance.lod_viewport:
		room_instance.lod_viewport.queue_free()
		room_instance.lod_viewport = null
	
	# Free main scene instance
	if room_instance.scene_instance:
		room_instance.scene_instance.queue_free()
		room_instance.scene_instance = null
	
	# Update state
	room_instance.load_state = RoomInstance.RoomLoadState.UNLOADED
	room_instance.current_lod = -1

	Signals.publish("room.streaming.unloaded", {"room_id": room_instance.room_id})
	
	return true

# ============================================================================
# ENTITY VISIBILITY MANAGEMENT
# ============================================================================
# These methods handle showing/hiding entities when rooms are buffered/reactivated.
# This is CRITICAL for performance savings - hidden sprites don't render.

func _hide_room_entities(room_instance: RoomInstance):
	"""Hide all entities in a room (for buffering)"""
	for entity in room_instance.entities:
		if is_instance_valid(entity):
			entity.visible = false
			entity.process_mode = Node.PROCESS_MODE_DISABLED

func _show_room_entities(room_instance: RoomInstance):
	"""Show all entities in a room (for reactivation)"""
	for entity in room_instance.entities:
		if is_instance_valid(entity):
			entity.visible = true
			entity.process_mode = Node.PROCESS_MODE_INHERIT

# ============================================================================
# QUERIES
# ============================================================================

func has_room(room_id: String) -> bool:
	"""Check if room is in buffer pool"""
	return buffered_rooms.has(room_id)

func get_total_buffer_memory() -> float:
	"""Get total estimated memory usage of buffered rooms"""
	var total = 0.0
	for entry in buffered_rooms.values():
		total += entry.memory_estimate
	return total

func estimate_room_memory(room_instance: RoomInstance) -> float:
	"""Rough estimate of room memory usage in MB"""
	var base_memory = 2.0  # MB for scene itself
	var entity_memory = room_instance.entities.size() * 0.1  # 0.1 MB per entity
	var lod_memory = 0.5 if room_instance.lod_viewport else 0.0  # LOD viewport
	
	return base_memory + entity_memory + lod_memory

func get_buffer_stats() -> Dictionary:
	"""Get buffer pool statistics"""
	return {
		"buffered_count": buffered_rooms.size(),
		"total_memory_mb": get_total_buffer_memory(),
		"capacity": BUFFER_POOL_SIZE,
		"memory_budget_mb": MEMORY_BUDGET_MB,
		"lru_queue": lru_queue.duplicate()
	}

func debug_print_state():
	"""Debug: Print buffer pool state"""
	print("=== RoomBufferPool State ===")
	print("Buffered rooms: %d / %d" % [buffered_rooms.size(), BUFFER_POOL_SIZE])
	print("Memory: %.1f / %.1f MB" % [get_total_buffer_memory(), MEMORY_BUDGET_MB])
	print("LRU order (oldest first): %s" % str(lru_queue))
	for room_id in buffered_rooms.keys():
		var entry = buffered_rooms[room_id]
		var age = (Time.get_ticks_msec() / 1000.0) - entry.buffer_time
		print("  %s: buffered %.1fs ago, ~%.1f MB" % [room_id, age, entry.memory_estimate])
