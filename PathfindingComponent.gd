extends Node
class_name PathfindingComponent

## Reusable pathfinding component for NPCs
## Wraps NavigationAgent2D with room-based routing logic
##
## Path-refresh cadence: each actor is assigned a phase slot (0..NAV_STAGGER_FRAMES-1)
## at spawn and only refreshes its NavigationAgent target when
##   Engine.get_physics_frames() % NAV_STAGGER_FRAMES == nav_phase
## This spreads the NavigationServer query load across N consecutive frames
## instead of spiking every actor on the same frame.
## See docs/NAVIGATION_CADENCE.md for the full design.

signal navigation_finished
signal target_reached
signal room_transition_needed(door_position: Vector2)

@onready var navigation_agent: NavigationAgent2D

const TILE_SIZE = 48

# Component configuration
var owner_body: CharacterBody2D
var default_speed: float = 100.0
var current_speed: float = 100.0

# Pathfinding state
var current_target_position: Vector2 = Vector2.ZERO
var target_room: Room = null
var is_navigating: bool = false
var stuck_timer: float = 0.0
var last_position: Vector2 = Vector2.ZERO

# Door teleport state
var door_teleport_target_room: Room = null
var door_teleport_final_target: Vector2 = Vector2.ZERO
var door_teleport_position: Vector2 = Vector2.ZERO
var door_teleport_active: bool = false

# Configuration
const STUCK_THRESHOLD: float = 0.5
const STUCK_DISTANCE: float = 10.0
const TARGET_REACHED_DISTANCE: float = 60.0
const DOOR_TELEPORT_DISTANCE: float = 60.0

# ── Stagger configuration ────────────────────────────────────────────────────
## Number of frames over which path refreshes are spread.
## At 60 FPS, N=8 gives a worst-case refresh latency of ~133 ms (well under 250 ms).
## Raising N reduces per-frame cost; lowering it improves path responsiveness.
const NAV_STAGGER_FRAMES: int = 8

## Global counter used to hand out phase slots sequentially.
## Reset on scene reload is fine — phases just redistribute.
static var _next_phase: int = 0

## This actor's assigned phase slot (0..NAV_STAGGER_FRAMES-1).
var nav_phase: int = 0

## Set to true to force a path refresh next physics frame regardless of phase.
## Cleared immediately after the refresh fires.
var _urgent_recompute: bool = false

func _init(body: CharacterBody2D, speed: float = 100.0):
	owner_body = body
	default_speed = speed
	current_speed = speed
	# Assign a unique phase slot, wrapping around NAV_STAGGER_FRAMES
	nav_phase = _next_phase % NAV_STAGGER_FRAMES
	_next_phase += 1

func _ready():
	# Create NavigationAgent2D if it doesn't exist
	if not navigation_agent:
		navigation_agent = NavigationAgent2D.new()
		owner_body.add_child(navigation_agent)
		
		# Configure NavigationAgent2D
		navigation_agent.path_desired_distance = 10.0
		navigation_agent.target_desired_distance = TARGET_REACHED_DISTANCE
		navigation_agent.avoidance_enabled = true
		navigation_agent.radius = (TILE_SIZE / 2.0)
		navigation_agent.max_speed = default_speed
	
	# Connect signals
	navigation_agent.navigation_finished.connect(_on_navigation_finished)
	navigation_agent.target_reached.connect(_on_target_reached)
	
	# Wait for navigation map to be ready
	await owner_body.get_tree().physics_frame
	await owner_body.get_tree().physics_frame

func _physics_process(delta: float):
	if not is_navigating:
		return

	# Stuck detection runs every frame — it's cheap and safety-critical.
	if check_if_stuck(delta):
		handle_stuck_state()
		return

	# ── Staggered path refresh ───────────────────────────────────────────────
	# Only push a new target to NavigationServer on this actor's assigned frame,
	# OR immediately when an urgent recompute was requested (door opened, etc.).
	# Movement interpolation is implicit: actors keep following their existing
	# NavigationAgent path between refreshes, so motion stays smooth.
	var is_my_frame: bool = (Engine.get_physics_frames() % NAV_STAGGER_FRAMES == nav_phase)
	if (is_my_frame or _urgent_recompute) and current_target_position != Vector2.ZERO:
		navigation_agent.target_position = current_target_position
		_urgent_recompute = false

	# ── Movement (every frame for smooth motion) ─────────────────────────────
	if navigation_agent.is_navigation_finished():
		return

	var next_path_position = navigation_agent.get_next_path_position()
	var direction = (next_path_position - owner_body.global_position).normalized()

	# Apply velocity
	owner_body.velocity = direction * current_speed
	owner_body.move_and_slide()
	
	# Poof!

	if door_teleport_active and door_teleport_target_room:
		var dist_to_door = owner_body.global_position.distance_to(door_teleport_position)
		if dist_to_door <= DOOR_TELEPORT_DISTANCE:
			_teleport_through_door()

func navigate_to_position(target_pos: Vector2, speed: float = -1.0):
	"""Navigate to a specific world position.
	Always pushes the target immediately so the first path query fires right
	away; subsequent refreshes are staggered by nav_phase."""
	current_target_position = target_pos
	is_navigating = true

	if speed > 0:
		current_speed = speed
	else:
		current_speed = default_speed

	navigation_agent.max_speed = current_speed
	# Immediate push — don't wait for the phase slot on a fresh navigate call.
	navigation_agent.target_position = target_pos
	_urgent_recompute = false  # cancel any pending urgent flag; we just refreshed

func request_urgent_recompute():
	"""Force a path refresh on the very next physics frame, bypassing the
	stagger schedule.  Call this when the world changes in a way that
	invalidates the actor's current path: door opened/closed, room state
	changed, ghost panic, etc."""
	_urgent_recompute = true

func navigate_to_room_target(target_room_id: String, target_pos: Vector2 = Vector2.ZERO, speed: float = -1.0):
	"""Navigate to a target in a specific room, using room routing if necessary"""
	target_room = EstateMap.get_room(target_room_id)
	if not target_room:
		push_error("Target room not found: " + target_room_id)
		return
	
	# If no specific position given, use room center
	var final_target = target_pos
	if final_target == Vector2.ZERO:
		final_target = get_room_center(target_room)
		
	door_teleport_final_target = final_target
	door_teleport_target_room = target_room
	
	var current_room = get_current_room()
	
	# If we're already in the target room, no teleport needed
	if current_room and current_room.room_id == target_room.room_id:
		door_teleport_active = false
		navigate_to_position(final_target, speed)
		return
		
	# We need to go through at least one door
	if current_room:
		var door_pos = find_door_between_rooms(current_room, target_room)
		if door_pos != Vector2.ZERO:
			door_teleport_position = door_pos
			door_teleport_active = true
			navigate_to_position(door_pos, speed)
			return
			
	# Fallback:
	door_teleport_active = false
	navigate_to_position(final_target, speed)

func stop_navigation():
	"""Stop current navigation"""
	is_navigating = false
	owner_body.velocity = Vector2.ZERO
	current_target_position = Vector2.ZERO
	target_room = null

func check_if_stuck(delta: float) -> bool:
	"""Check if the NPC is stuck"""
	if owner_body.global_position.distance_to(last_position) < STUCK_DISTANCE * delta:
		stuck_timer += delta
		if stuck_timer >= STUCK_THRESHOLD:
			return true
	else:
		stuck_timer = 0.0
	
	last_position = owner_body.global_position
	return false

func handle_stuck_state():
	"""Handle being stuck by trying a new path or stopping"""
	#print("PathfindingComponent: Owner stuck, attempting recovery")
	
	# Try adding an offset to target to find alternate path
	var random_offset = Vector2(randf_range(-50, 50), randf_range(-50, 50))
	var recovery_target = current_target_position + random_offset
	navigation_agent.target_position = recovery_target
	
	stuck_timer = 0.0

func get_current_room() -> Room:
	"""Get the room the owner is currently in"""
	var tilemap = owner_body.get_tree().get_first_node_in_group("tilemap")
	if tilemap and tilemap.has_method("world_to_room"):
		return tilemap.world_to_room(owner_body.global_position)
	return null

func get_room_center(room: Room) -> Vector2:
	"""Get the center position of a room"""
	var tilemap = owner_body.get_tree().get_first_node_in_group("tilemap")
	if not tilemap:
		return owner_body.global_position
	
	var rect = room.tile_rect
	var center_x = rect.position.x + rect.size.x / 2
	var center_y = rect.position.y + rect.size.y / 2
	return tilemap.map_to_local(Vector2i(center_x, center_y))

func find_next_door_toward_room(from_room: Room, to_room: Room) -> Vector2:
	"""Find the door position to move toward target room using BFS"""
	if not from_room or not to_room:
		return Vector2.ZERO
	
	# BFS to find shortest path through rooms
	var visited = {}
	var queue = [[from_room]]
	var room_path = []
	
	while queue.size() > 0:
		var path = queue.pop_front()
		var current = path[-1]
		
		if current.room_id == to_room.room_id:
			room_path = path
			break
		
		if current.room_id in visited:
			continue
		visited[current.room_id] = true
		
		# Check all connected rooms
		for connected_id in current.connected_rooms:
			var connected_room = EstateMap.get_room(connected_id)
			if connected_room and connected_room.is_unlocked:
				var new_path = path.duplicate()
				new_path.append(connected_room)
				queue.append(new_path)
	
	# If we found a path, return the door to the next room
	if room_path.size() > 1:
		var next_room = room_path[1]
		return find_door_between_rooms(from_room, next_room)
	
	return Vector2.ZERO

func find_door_between_rooms(room_a: Room, room_b: Room) -> Vector2:
	"""Find the door position bewteen two adjacent rooms"""
	if not room_a or not room_b:
		return Vector2.ZERO
	
	# Get tile position of door from room data
	var door_tile = room_a.get_door_to_room(room_b.room_id)
	if door_tile == Vector2i(-1, -1):
		return Vector2.ZERO
	
	# Convert tile coords to world position
	var tilemap = owner_body.get_tree().get_first_node_in_group("tilemap")
	if tilemap:
		return tilemap.map_to_local(door_tile)
	
	return Vector2.ZERO

func _teleport_through_door():
	"""Teleport just inside the target room and continue walking to final target."""
	var target_room_local = door_teleport_target_room
	if not target_room_local:
		door_teleport_active = false
		return

	# Step from door toward the center of the target room
	var room_center = get_room_center(target_room_local)
	var dir = (room_center - door_teleport_position).normalized()
	var step_distance = TILE_SIZE  # how far past the door to appear
	var teleport_pos = door_teleport_position + dir * step_distance

	owner_body.global_position = teleport_pos
	owner_body.velocity = Vector2.ZERO

	if navigation_agent:
		navigation_agent.target_position = teleport_pos

	# We've "entered" the room; clear door state
	door_teleport_active = false
	target_room = null

	# Now navigate normally to the final target inside the room
	if door_teleport_final_target != Vector2.ZERO:
		navigate_to_position(door_teleport_final_target, current_speed)
	else:
		# Fall back to room center if no explicit final target
		var fallback = get_room_center(target_room_local)
		navigate_to_position(fallback, current_speed)

	emit_signal("room_transition_needed", door_teleport_position)
	
func _on_navigation_finished():
	"""Called when navigation completes"""
	# Check if we've reached our target room but not the final target
	if target_room:
		var current_room = get_current_room()
		if current_room and current_room.room_id == target_room.room_id:
			# We've entered the target room, now navigate to final position
			target_room = null
			emit_signal("navigation_finished")
			return
	
	is_navigating = false
	emit_signal("navigation_finished")

func _on_target_reached():
	"""Called when target position is reached"""
	is_navigating = false
	emit_signal("target_reached")
