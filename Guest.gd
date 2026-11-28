extends CharacterBody2D
class_name Guest

# TODO: signal need_fulfilled
# TODO: signal satisfaction_changed

# Match VisitorAttractionSystem.GuestType enum
enum GuestType {
	CASUAL_READER,    # Literature, Arts - Quick visits, low standards
	STUDENT,          # Social Sciences, Science, Technology - Needs seating
	RESEARCHER,       # Science, History, Philosophy - Demands quality
	PARENT_CHILD,     # Literature, Arts - Program-driven
	HOBBYIST,         # Arts, Technology, Science - Project-focused
	ACADEMIC,         # Philosophy, History, Religion - Quality over quantity
	PROFESSIONAL,     # Social Sciences, Technology, Science - Service-focused
	COLLECTOR         # All genres (rare focus) - Prestige-driven
}

const GUEST_SPRITES := {
	GuestType.CASUAL_READER: "res://assets/sprites/casual_reader.png",
	GuestType.STUDENT: "res://assets/sprites/student.png",
	GuestType.RESEARCHER: "res://assets/sprites/researcher.png",
	GuestType.PARENT_CHILD: "res://assets/sprites/parent_child.png",
	GuestType.HOBBYIST: "res://assets/sprites/hobbyist.png",
	GuestType.ACADEMIC: "res://assets/sprites/academic.png",
	GuestType.PROFESSIONAL: "res://assets/sprites/professional.png",
	GuestType.COLLECTOR: "res://assets/sprites/collector.png",
}

var anim_sprite: AnimatedSprite2D = null

enum Need { BROWSE, BOOK, CHECKOUT, READ, RETURN, PROGRAM }
enum State { WANDERING, NAVIGATING_TO_SHELF, BROWSING_SHELF, FINDING_SEAT, READING, LEAVING }

var guest_id: int
var guest_type: int = GuestType.CASUAL_READER
var current_need: int = Need.BROWSE
var needed_item: ItemDefinition = null
var current_state: int = State.WANDERING
var satisfaction: float = 0.5
var is_navigating: bool = false;


var quality_threshold: float = 0.5  # Minimum quality expected (varies by type)
var patience: float = 1.0  # How long they'll tolerate issues

# Movement
const SPEED = 40.0
var pathfinding: PathfindingComponent
var current_shelf: Node = null
var browse_timer: float = 0.0
const BROWSE_TIME = 5.0

# Wandering behavior
var wander_timer: float = 0.0
const WANDER_INTERVAL = 3.0

# Visual
var color: Color = Color.WHITE

func _ready():
	guest_id = randi()
	add_to_group("guests")
	
	collision_layer = 2
	collision_mask = 1
	
	# Initialize pathfinding component
	pathfinding = PathfindingComponent.new(self, SPEED)
	add_child(pathfinding)
	
	# Connect pathfinding signals
	pathfinding.navigation_finished.connect(_on_navigation_finished)
	pathfinding.target_reached.connect(_on_target_reached)
	pathfinding.room_transition_needed.connect(_on_room_transition)
	
	# Set type-specific behavior
	configure_guest_type()
	setup_visuals()
	
	# Wait for pathfinding to be ready
	await get_tree().physics_frame

	# Start behavior
	decide_next_action()

func configure_guest_type():
	"""Configure guest behavior based on type"""
	return

func get_type_name() -> String:
	"""Get readable name for this guest's type"""
	var names = [
		"Guest"
	]
	return names[guest_type] if guest_type < names.size() else "Unknown"

func setup_visuals():
	# Sprite
	var sprite_path = GUEST_SPRITES.get(guest_type, "")
	if sprite_path == "":
		# Fallback: keep the old colored rect if something is missing
		var fallback = ColorRect.new()
		fallback.size = Vector2(28, 42)
		fallback.position = Vector2(-14, -21)
		fallback.color = get_type_color()
		add_child(fallback)
	else:
		anim_sprite = _create_guest_sprite(sprite_path)
		if anim_sprite:
			add_child(anim_sprite)

	# Collision
	var collision = CollisionShape2D.new()
	var shape = RectangleShape2D.new()
	shape.size = Vector2(28, 42)
	collision.shape = shape
	add_child(collision)

	_add_debug_label()

	
func _create_guest_sprite(texture_path: String) -> AnimatedSprite2D:
	var texture: Texture2D = load(texture_path)
	if not texture:
		push_error("Guest: Failed to load texture at %s" % texture_path)
		return null

	var sprite := AnimatedSprite2D.new()
	var frames := SpriteFrames.new()
	sprite.sprite_frames = frames

	# Each sheet is 3x4, so calculate frame size
	var tex_w: int = texture.get_width()
	var tex_h: int = texture.get_height()
	@warning_ignore("integer_division")
	var frame_w: int = tex_w / 3
	@warning_ignore("integer_division")
	var frame_h: int = tex_h / 4

	# Direction → row mapping
	var anim_rows := {
		"walk_up": 0,
		"walk_right": 1,
		"walk_down": 2,
		"walk_left": 3,
	}

	for anim_name in anim_rows.keys():
		var row: int = anim_rows[anim_name]
		frames.add_animation(anim_name)
		frames.set_animation_loop(anim_name, true)
		frames.set_animation_speed(anim_name, 6.0) # tweak FPS as you like

		for col in range(3): # 0,1,2
			var region := Rect2(col * frame_w, row * frame_h, frame_w, frame_h)
			var atlas := AtlasTexture.new()
			atlas.atlas = texture
			atlas.region = region
			frames.add_frame(anim_name, atlas)

	sprite.animation = "walk_down"
	sprite.play()

	# Center on character; adjust if you want different feet alignment
	sprite.position = Vector2.ZERO

	return sprite
	
func _setup_fallback_visual():
	# Old ColorRect block as a safety / debug visual
	var sprite := ColorRect.new()
	sprite.size = Vector2(28, 42)
	sprite.position = Vector2(-14, -21)
	sprite.color = get_type_color()
	add_child(sprite)

func _add_debug_label():
	var label := Label.new()
	label.text = get_type_name()
	label.position = Vector2(-40, -45)
	label.size = Vector2(80, 20)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", 10)
	add_child(label)

func get_type_color() -> Color:
	"""Get color for guest type"""
	match guest_type:
		GuestType.CASUAL_READER:
			return Color(0.9, 0.7, 0.3)  # Yellow
		GuestType.STUDENT:
			return Color(0.3, 0.7, 0.3)  # Green
		GuestType.RESEARCHER:
			return Color(0.3, 0.3, 0.9)  # Blue
		GuestType.PARENT_CHILD:
			return Color(1.0, 0.6, 0.8)  # Pink
		GuestType.HOBBYIST:
			return Color(0.7, 0.5, 0.3)  # Brown
		GuestType.ACADEMIC:
			return Color(0.6, 0.3, 0.7)  # Purple
		GuestType.PROFESSIONAL:
			return Color(0.5, 0.5, 0.5)  # Gray
		GuestType.COLLECTOR:
			return Color(0.9, 0.3, 0.3)  # Red
		_:
			return Color.WHITE

func _physics_process(delta):
	
	match current_state:
		State.WANDERING:
			process_wandering(delta)
		State.NAVIGATING_TO_SHELF:
			pass
		State.BROWSING_SHELF:
			process_browsing(delta)
		State.FINDING_SEAT:
			pass
		State.READING:
			process_reading(delta)
		State.LEAVING:
			pass
			
	_update_animation_from_velocity()

func _update_animation_from_velocity():
	if not anim_sprite:
		return

	if velocity.length() < 1.0:
		anim_sprite.stop()
		return

	var dir := velocity.normalized()

	if abs(dir.x) > abs(dir.y):
		# Horizontal
		if dir.x > 0:
			anim_sprite.animation = "walk_right"
		else:
			anim_sprite.animation = "walk_left"
	else:
		# Vertical
		if dir.y > 0:
			anim_sprite.animation = "walk_down"
		else:
			anim_sprite.animation = "walk_up"

	if not anim_sprite.is_playing():
		anim_sprite.play()

func process_wandering(delta):
	wander_timer += delta
	
	if wander_timer >= WANDER_INTERVAL:
		wander_timer = 0.0
		pick_new_wander_target()

func process_browsing(delta):
	browse_timer += delta
	velocity = Vector2.ZERO
	
	if browse_timer >= BROWSE_TIME:
		browse_timer = 0.0
		satisfaction += 0.1
		
		decide_next_action()

func process_reading(delta):
	browse_timer += delta
	velocity = Vector2.ZERO
	
	var reading_time = BROWSE_TIME * patience  # Patience affects reading duration
	if browse_timer >= reading_time:
		browse_timer = 0.0
		decide_next_action()

func decide_next_action():
	"""Determine what the guest should do next"""
	match current_need:
		Need.BROWSE, Need.BOOK:
			var shelf = find_shelf_with_preferred_genre()
			if shelf:
				navigate_to_shelf(shelf)
			else:
				current_state = State.WANDERING
				pick_new_wander_target()
		_:
			current_state = State.WANDERING
			pick_new_wander_target()

func navigate_to_shelf(shelf: Node):
	"""Navigate to a specific bookshelf"""
	if not shelf:
		return
	
	current_state = State.NAVIGATING_TO_SHELF
	current_shelf = shelf
	
	var tilemap = get_tree().get_first_node_in_group("tilemap")
	var shelf_room: Room = null
	if tilemap and tilemap.has_method("world_to_room"):		
		shelf_room = tilemap.world_to_room(shelf.global_position)

	if shelf_room:
		pathfinding.navigate_to_room_target(shelf_room.room_id, shelf.global_position, SPEED)
	else:
		pathfinding.navigate_to_position(shelf.global_position, SPEED)

func start_browsing(shelf: Node):
	"""Start browsing a bookshelf"""
	
	current_state = State.BROWSING_SHELF
	current_shelf = shelf
	browse_timer = 0.0
	pathfinding.stop_navigation()
	velocity = Vector2.ZERO

func start_leaving():
	"""Navigate to the exit"""
	current_state = State.LEAVING
	var entrance = EstateMap.get_room("entrance_conservatory")
	if entrance:
		var exit_pos = get_room_center(entrance)
		pathfinding.navigate_to_room_target(entrance.room_id, exit_pos, SPEED)

func pick_new_wander_target():
	"""Pick a random position to wander to"""
	var current_room = get_current_room()
	if current_room:
		var target_pos = get_random_position_in_room(current_room)
		pathfinding.navigate_to_position(target_pos, SPEED * 0.7)
	else:
		var random_angle = randf() * TAU
		var distance = randf_range(100, 200)
		var target_pos = position + Vector2(cos(random_angle), sin(random_angle)) * distance
		pathfinding.navigate_to_position(target_pos, SPEED * 0.7)

func find_shelf_with_preferred_genre() -> Node:
	"""Find a bookshelf with books in preferred genres"""
	var shelves = get_tree().get_nodes_in_group("shelves")
	var candidates = []
	
	if candidates.is_empty():
		# Fallback to any shelf
		return shelves[randi() % shelves.size()] if shelves.size() > 0 else null
	
	return candidates[randi() % candidates.size()]

func get_current_room() -> Room:
	var tilemap = get_tree().get_first_node_in_group("tilemap")
	if tilemap and tilemap.has_method("world_to_room"):
		return tilemap.world_to_room(global_position)
	return null

func get_random_position_in_room(room: Room) -> Vector2:
	var tilemap = get_tree().get_first_node_in_group("tilemap")
	if not tilemap:
		return position
	
	var rect = room.tile_rect
	var random_x = randi_range(rect.position.x + 2, rect.position.x + rect.size.x - 3)
	var random_y = randi_range(rect.position.y + 2, rect.position.y + rect.size.y - 3)
	return tilemap.map_to_local(Vector2i(random_x, random_y))

func get_room_center(room: Room) -> Vector2:
	var tilemap = get_tree().get_first_node_in_group("tilemap")
	if not tilemap:
		return position
	
	var rect = room.tile_rect
	var center_x = rect.position.x + rect.size.x / 2
	var center_y = rect.position.y + rect.size.y / 2
	return tilemap.map_to_local(Vector2i(center_x, center_y))

func leave_library():
	GameManager.library_data["daily_visitors"] += 1
	queue_free()

func force_leave():
	leave_library()

# Signal handlers
func _on_navigation_finished():
	match current_state:
		State.NAVIGATING_TO_SHELF:
			if current_shelf and global_position.distance_to(current_shelf.global_position) < 80:
				start_browsing(current_shelf)
			else:
				decide_next_action()
		
		State.FINDING_SEAT:
			current_state = State.READING
			browse_timer = 0.0
			velocity = Vector2.ZERO
		
		State.LEAVING:
			var entrance = EstateMap.get_room("entrance_conservatory")
			if entrance:
				var current_room = get_current_room()
				if current_room and current_room.room_id == entrance.room_id:
					leave_library()
					return
			start_leaving()
		
		State.WANDERING:
			decide_next_action()

func _on_target_reached():
	_on_navigation_finished()

func _on_room_transition(_door_position: Vector2):
	pass

func _on_world_nav_changed(_ignored = null):
	"""Called when a door unlocks or a ghost incursion begins.
	Requests an out-of-phase path refresh so the actor can exploit newly
	opened routes or avoid hazardous areas without waiting for its next
	scheduled stagger slot."""
	if pathfinding and is_navigating:
		pathfinding.request_urgent_recompute()
