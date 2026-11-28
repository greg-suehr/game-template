extends Node
class_name RoomLODManager

# RoomLODManager - Manages Level of Detail states for loaded rooms
# Handles transitions between FULL, LOW, and CULLED rendering states

enum RoomLODState {
	FULL,       # Full rendering with all entities
	LOW,        # Low-res viewport rendering, simplified entities
	CULLED      # Not rendered at all
}

const LOD_DISTANCE_FULL = 5.0   # Within 5 tile-widths: full detail
const LOD_DISTANCE_LOW = 15.0   # 5-15 tile-widths: low detail
# Beyond 15 tile-widths: culled (not rendered)

const LOD_VIEWPORT_SIZE = Vector2i(256, 256)  # Resolution for LOD viewports
const TILE_SIZE = 48  # Pixels per tile

# ============================================================================
# LOD STATE UPDATES
# ============================================================================

func update_room_lod(room_instance: RoomInstance, player_room: Room, spatial_index: SpatialIndex):
	"""Update LOD state for a room based on distance from player"""
	var room = EstateMap.get_room(room_instance.room_id)
	if not room:
		return
	
	# Calculate distance between player room and this room
	var distance = spatial_index.calculate_rect_distance(
		player_room.tile_rect, 
		room.tile_rect
	)
	
	var desired_lod = determine_lod_state(distance)
	
	# If already at desired LOD, nothing to do
	if room_instance.current_lod == desired_lod:
		return
	
	# Transition to new LOD state
	match desired_lod:
		RoomLODState.FULL:
			transition_to_full_lod(room_instance)
		
		RoomLODState.LOW:
			transition_to_low_lod(room_instance)
		
		RoomLODState.CULLED:
			transition_to_culled(room_instance)

func determine_lod_state(distance: float) -> RoomLODState:
	"""Determine appropriate LOD state based on distance"""
	if distance <= LOD_DISTANCE_FULL:
		return RoomLODState.FULL
	elif distance <= LOD_DISTANCE_LOW:
		return RoomLODState.LOW
	else:
		return RoomLODState.CULLED

# ============================================================================
# LOD STATE TRANSITIONS
# ============================================================================

func transition_to_full_lod(room_instance: RoomInstance):
	"""Transition room to full detail rendering"""
	# Hide LOD sprite if it exists
	if room_instance.lod_sprite:
		room_instance.lod_sprite.visible = false
	
	# Show full scene
	if room_instance.scene_instance:
		room_instance.scene_instance.visible = true
		room_instance.scene_instance.process_mode = Node.PROCESS_MODE_INHERIT
	
	# Enable entity processing
	for entity in room_instance.entities:
		if is_instance_valid(entity):
			entity.process_mode = Node.PROCESS_MODE_INHERIT
	
	room_instance.current_lod = RoomLODState.FULL
	room_instance.load_state = RoomInstance.RoomLoadState.LOADED_FULL

func transition_to_low_lod(room_instance: RoomInstance):
	"""Transition room to low-detail rendering"""
	# Create LOD viewport if it doesn't exist
	if not room_instance.lod_viewport:
		room_instance.lod_viewport = create_lod_viewport(room_instance)
		room_instance.lod_sprite = create_lod_sprite(room_instance)
	
	# Hide full scene
	if room_instance.scene_instance:
		room_instance.scene_instance.visible = false
		room_instance.scene_instance.process_mode = Node.PROCESS_MODE_DISABLED
	
	# Show LOD sprite
	if room_instance.lod_sprite:
		room_instance.lod_sprite.visible = true
	
	# Disable entity processing to save CPU
	for entity in room_instance.entities:
		if is_instance_valid(entity):
			entity.process_mode = Node.PROCESS_MODE_DISABLED
	
	room_instance.current_lod = RoomLODState.LOW
	room_instance.load_state = RoomInstance.RoomLoadState.LOADED_LOD

func transition_to_culled(room_instance: RoomInstance):
	"""Transition room to culled (not rendered)"""
	# Hide everything
	if room_instance.scene_instance:
		room_instance.scene_instance.visible = false
		room_instance.scene_instance.process_mode = Node.PROCESS_MODE_DISABLED
	
	if room_instance.lod_sprite:
		room_instance.lod_sprite.visible = false
	
	room_instance.current_lod = RoomLODState.CULLED

# ============================================================================
# LOD VIEWPORT CREATION
# ============================================================================

func create_lod_viewport(room_instance: RoomInstance) -> SubViewport:
	"""Create a low-resolution viewport for rendering simplified room"""
	var viewport = SubViewport.new()
	viewport.size = LOD_VIEWPORT_SIZE
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	viewport.transparent_bg = false
	
	# Create camera to frame the room
	var camera = Camera2D.new()
	camera.zoom = calculate_room_zoom(room_instance)
	camera.position = calculate_room_center(room_instance)
	viewport.add_child(camera)
	
	# Create simplified room scene for LOD viewport
	var lod_scene = create_simplified_room_scene(room_instance)
	viewport.add_child(lod_scene)
	
	# Add viewport to container
	var viewport_container = get_tree().get_first_node_in_group("lod_viewports")
	if viewport_container:
		viewport_container.add_child(viewport)
	else:
		push_warning("RoomLODManager: No lod_viewports container found!")
	
	return viewport

func create_lod_sprite(room_instance: RoomInstance) -> Sprite2D:
	"""Create sprite to display low-res viewport texture"""
	var sprite = Sprite2D.new()
	sprite.texture = room_instance.lod_viewport.get_texture()
	sprite.position = get_room_world_center(room_instance)
	sprite.scale = calculate_sprite_scale(room_instance)
	
	# Add to LOD layer
	var lod_layer = get_tree().get_first_node_in_group("lod_layer")
	if lod_layer:
		lod_layer.add_child(sprite)
	else:
		push_warning("RoomLODManager: No lod_layer container found!")
	
	return sprite

# ============================================================================
# SIMPLIFIED SCENE CREATION
# ============================================================================

func create_simplified_room_scene(room_instance: RoomInstance) -> Node2D:
	"""Create simplified version of room for LOD viewport"""
	var container = Node2D.new()
	container.name = "LOD_%s" % room_instance.room_id
	
	# Add simplified floor (stub for user implementation)
	var floor_texture = create_simplified_floor(room_instance)
	if floor_texture:
		container.add_child(floor_texture)
	
	# Add large furniture/landmarks only (stub for user implementation)
	var landmarks = create_landmark_objects(room_instance)
	if landmarks:
		container.add_child(landmarks)
	
	# Add simple entity representations (stub for user implementation)
	var entities = create_simple_entities(room_instance)
	if entities:
		container.add_child(entities)
	
	return container

# ============================================================================
# HELPER METHODS - SPATIAL CALCULATIONS
# ============================================================================

func calculate_room_zoom(room_instance: RoomInstance) -> Vector2:
	"""Calculate zoom level to fit room in viewport"""
	var room = EstateMap.get_room(room_instance.room_id)
	if not room:
		# DEBUG: print("RoomLODManager: no room for zoom")
		return Vector2.ONE
	
	var room_size = room.tile_rect.size
	var room_pixel_width = room_size.x * TILE_SIZE
	var room_pixel_height = room_size.y * TILE_SIZE
	
	# Calculate zoom to fit room in viewport
	var zoom_x = float(LOD_VIEWPORT_SIZE.x) / float(room_pixel_width)
	var zoom_y = float(LOD_VIEWPORT_SIZE.y) / float(room_pixel_height)
	var zoom = min(zoom_x, zoom_y)
	
	return Vector2(zoom, zoom)

func calculate_room_center(room_instance: RoomInstance) -> Vector2:
	"""Calculate center position of room in world coordinates"""
	var room = EstateMap.get_room(room_instance.room_id)
	if not room:
		return Vector2.ZERO
	
	var center_tile = room.get_center_tile()
	# Convert tile coordinates to world pixels
	return Vector2(center_tile.x * TILE_SIZE, center_tile.y * TILE_SIZE)

func get_room_world_center(room_instance: RoomInstance) -> Vector2:
	"""Get world position for center of room (for sprite placement)"""
	return calculate_room_center(room_instance)

func calculate_sprite_scale(room_instance: RoomInstance) -> Vector2:
	"""Calculate scale for LOD sprite to match actual room size"""
	var room = EstateMap.get_room(room_instance.room_id)
	if not room:
		return Vector2.ONE
	
	var room_size = room.tile_rect.size
	var room_pixel_width = room_size.x * TILE_SIZE
	var room_pixel_height = room_size.y * TILE_SIZE
	
	# Scale sprite from viewport size to actual room size
	var scale_x = room_pixel_width / float(LOD_VIEWPORT_SIZE.x)
	var scale_y = room_pixel_height / float(LOD_VIEWPORT_SIZE.y)
	
	return Vector2(scale_x, scale_y)

# ============================================================================
# SIMPLIFIED CONTENT CREATION STUBS
# ============================================================================
# These methods are left as stubs for user implementation

func create_simplified_floor(_room_instance: RoomInstance) -> Node2D:
	"""Create simplified floor tilemap for LOD viewport"""
	# TODO: User implementation
	# Should create a simplified version of the room's floor tilemap
	return null

func create_landmark_objects(_room_instance: RoomInstance) -> Node2D:
	"""Create large furniture/landmark objects for LOD viewport"""
	# TODO: User implementation
	# Should create simplified representations of major furniture pieces
	return null

func create_simple_entities(_room_instance: RoomInstance) -> Node2D:
	"""Create simple entity representations for LOD viewport"""
	# TODO: User implementation
	# Could create colored circles/sprites to represent guests/staff
	return null
