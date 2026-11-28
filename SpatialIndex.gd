extends RefCounted
class_name SpatialIndex

# SpatialIndex - Fast geographical neighbor queries
# Precomputes room adjacency based on tilemap positions (not door connections)
# Separate from logical navigation graph in EstateMap

var MAX_NEIGHBOR_DISTANCE = 20  # Max distance in tiles to consider "neighbors"

# Precomputed adjacency data
var geographical_neighbors: Dictionary = {}  # room_id -> Array[NeighborData]
var distance_cache: Dictionary = {}  # "roomA_roomB" -> float (tile distance)

# ============================================================================
# INDEX BUILDING
# ============================================================================

func build_index():
	"""Build geographical relationships from tile_rect data"""
	# INFO: print("SpatialIndex: Building spatial index for %d rooms..." % EstateMap.rooms.size())
	
	geographical_neighbors.clear()
	distance_cache.clear()
	
	for room_a in EstateMap.rooms.values():
		var neighbors = []
		
		for room_b in EstateMap.rooms.values():
			if room_a.room_id == room_b.room_id:
				continue
			
			var distance = calculate_rect_distance(room_a.tile_rect, room_b.tile_rect)
			
			# Cache distance for future lookups
			var cache_key = _get_cache_key(room_a.room_id, room_b.room_id)
			distance_cache[cache_key] = distance
			
			if distance <= MAX_NEIGHBOR_DISTANCE:
				neighbors.append({
					"room_id": room_b.room_id,
					"distance": distance,
					"direction": get_direction(room_a.tile_rect, room_b.tile_rect)
				})
		
		# Sort by distance (closest first)
		neighbors.sort_custom(func(a, b): return a.distance < b.distance)
		geographical_neighbors[room_a.room_id] = neighbors
	
	# INFO: print("SpatialIndex: Built index with %d room relationships" % geographical_neighbors.size())

# ============================================================================
# QUERIES
# ============================================================================

func get_neighbors_within_distance(room_id: String, max_distance: float) -> Array:
	"""Get all rooms within a given distance"""
	var all_neighbors = geographical_neighbors.get(room_id, [])
	return all_neighbors.filter(func(n): return n.distance <= max_distance)

func get_closest_neighbors(room_id: String, count: int) -> Array:
	"""Get N closest neighbors to a room"""
	var all_neighbors = geographical_neighbors.get(room_id, [])
	return all_neighbors.slice(0, min(count, all_neighbors.size()))

func get_distance_between_rooms(room_a_id: String, room_b_id: String) -> float:
	"""Get cached distance between two rooms"""
	var cache_key = _get_cache_key(room_a_id, room_b_id)
	if distance_cache.has(cache_key):
		return distance_cache[cache_key]
	
	# Fallback: Calculate on demand
	var room_a = EstateMap.get_room(room_a_id)
	var room_b = EstateMap.get_room(room_b_id)
	
	if not room_a or not room_b:
		return INF
	
	var distance = calculate_rect_distance(room_a.tile_rect, room_b.tile_rect)
	distance_cache[cache_key] = distance
	return distance

func get_all_neighbors(room_id: String) -> Array:
	"""Get all geographical neighbors for a room"""
	return geographical_neighbors.get(room_id, [])

# ============================================================================
# DISTANCE CALCULATIONS
# ============================================================================

func calculate_rect_distance(rect_a: Rect2i, rect_b: Rect2i) -> float:
	"""Calculate distance between closest edges of two rectangles"""
	# Returns 0 if overlapping or adjacent
	var x_dist = max(0, max(rect_a.position.x - rect_b.end.x, 
							 rect_b.position.x - rect_a.end.x))
	var y_dist = max(0, max(rect_a.position.y - rect_b.end.y, 
							 rect_b.position.y - rect_a.end.y))
	return sqrt(x_dist * x_dist + y_dist * y_dist)

func get_direction(rect_a: Rect2i, rect_b: Rect2i) -> String:
	"""Get compass direction from rect_a to rect_b"""
	var center_a = rect_a.position + rect_a.size / 2
	var center_b = rect_b.position + rect_b.size / 2
	var delta = center_b - center_a
	
	var latitudinal = ""
	var longitudinal = ""
	
	if abs(delta.x) > abs(delta.y) * 0.5:  # Threshold for diagonal
		if delta.x > 0:
			latitudinal = "east"
		else:
			latitudinal = "west"
	
	if abs(delta.y) > abs(delta.x) * 0.5:
		if delta.y > 0:
			longitudinal = "south"
		else:
			longitudinal = "north"
	
	return longitudinal + latitudinal

# ============================================================================
# HELPERS
# ============================================================================

func _get_cache_key(room_a_id: String, room_b_id: String) -> String:
	"""Get cache key for distance lookup (order-independent)"""
	if room_a_id < room_b_id:
		return "%s_%s" % [room_a_id, room_b_id]
	else:
		return "%s_%s" % [room_b_id, room_a_id]

# ============================================================================
# STATISTICS
# ============================================================================

func get_stats() -> Dictionary:
	"""Get statistics about the spatial index"""
	var total_neighbors = 0
	var max_neighbors = 0
	var min_neighbors = INF
	
	for neighbors in geographical_neighbors.values():
		var count = neighbors.size()
		total_neighbors += count
		max_neighbors = max(max_neighbors, count)
		min_neighbors = min(min_neighbors, count)
	
	var avg_neighbors = 0.0
	if geographical_neighbors.size() > 0:
		avg_neighbors = float(total_neighbors) / float(geographical_neighbors.size())
	
	return {
		"room_count": geographical_neighbors.size(),
		"total_neighbor_relationships": total_neighbors,
		"avg_neighbors_per_room": avg_neighbors,
		"max_neighbors": max_neighbors,
		"min_neighbors": min_neighbors,
		"cached_distances": distance_cache.size()
	}
