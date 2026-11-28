extends Node

#@onready var tilemap = get_parent().get_node("EstateTileMap")
@onready var tilemap = get_tree().get_first_node_in_group("tilemap")
@onready var signals: SignalBus = Signals

@export var guest_scene: PackedScene

var active_guests: Array = []
var spawn_timer: float = 0.0

# Current spawn plan
var current_spawn_plan: Dictionary = {}
var spawn_queue: Array = []  # Queue of {time: float, guest_type: int}
var spawned_count: int = 0

func _ready():
	# Wait for everything to initialize
	await get_tree().process_frame
	
	# Create the guest scene dynamically
	guest_scene = create_guest_scene()
	
	Signals.subscribe("game.day.started", _on_day_started, self)
	Signals.subscribe("game.day.ended", _on_day_ended, self)
	Signals.subscribe("vat.plan.generated", _on_spawn_plan_generated, self)

func _process(delta):
	if GameManager.current_state != GameManager.GameState.DAY:
		return
	
	spawn_timer += delta
	
	# Check spawn queue for guests that should spawn now
	process_spawn_queue()

func _on_spawn_plan_generated(payload: Dictionary):
	"""Placeholder"""
	#print("_on_spawn_plan_generated")	
	current_spawn_plan = payload['plan']
	build_spawn_queue()
	spawned_count = 0
	#print("GuestSpawner: Received plan for %d guests" % plan["total_guests"])

func build_spawn_queue():
	"""Build queue of guests to spawn with timing"""
	#print("build_spawn_queue")
	spawn_queue.clear()
	
	if current_spawn_plan.is_empty():
		return
	
	var distribution = current_spawn_plan.get("guest_distribution", {})
	var intervals = current_spawn_plan.get("spawn_intervals", [])
	
	# Create list of guest types to spawn
	var guest_types_to_spawn = []
	for guest_type in distribution.keys():
		var count = distribution[guest_type]
		for i in range(count):
			guest_types_to_spawn.append(guest_type)
	
	# Shuffle for variety
	guest_types_to_spawn.shuffle()
	
	# Assign spawn times
	for i in range(min(guest_types_to_spawn.size(), intervals.size())):
		spawn_queue.append({
			"time": intervals[i],
			"guest_type": guest_types_to_spawn[i]
		})
	
	# Sort by time
	spawn_queue.sort_custom(func(a, b): return a["time"] < b["time"])

func process_spawn_queue():
	"""Check if any guests should spawn now"""

	while not spawn_queue.is_empty():
		var next_spawn = spawn_queue[0]
		
		if spawn_timer >= next_spawn["time"]:
			spawn_queue.pop_front()
			spawn_guest_of_type(next_spawn["guest_type"])
		else:
			break

func spawn_guest_of_type(guest_type: int):
	"""Spawn a guest of the specified type"""
	var entrance = EstateMap.get_room("entrance_conservatory")
	if not entrance or not entrance.is_unlocked:
		return
	
	var guest := Guest.new()
	
	var spawn_pos = get_random_position_in_room(entrance)
	guest.position = spawn_pos
	guest.guest_type = guest_type
	
	get_parent().add_child(guest)
	active_guests.append(guest)
	spawned_count += 1
	
	#print("Guest spawned: %s (Type %d) - %d/%d" % [
	#	type_name, 
	#	guest_type, 
	#	spawned_count, 
	#	current_spawn_plan.get("total_guests", 0)
	#])
	
func get_active_entity_list():
	return active_guests

func get_random_position_in_room(room: Room) -> Vector2:
	var rect = room.tile_rect
	var random_x = randi_range(rect.position.x + 2, rect.position.x + rect.size.x - 3)
	var random_y = randi_range(rect.position.y + 2, rect.position.y + rect.size.y - 3)
	return tilemap.map_to_local(Vector2i(random_x, random_y))

func create_guest_scene() -> PackedScene:
	# Create a guest scene programmatically
	var scene = PackedScene.new()
	return scene

func _on_day_started(_payload: Dictionary):
	# Reset spawn timer
	spawn_timer = 0.0
	spawned_count = 0
	
	#print("Day started - spawn plan: ", current_spawn_plan)
	#print("Queue size: ", spawn_queue.size())
	# VisitorAttractionSystem will generate plan and trigger our spawn handler
	
func _on_guest_left(guest: Guest, _satisfaction: float):
	if active_guests.has(guest):
		active_guests.erase(guest)

func _on_day_ended(_payload: Dictionary):
	# Remove all guests at night
	for guest in active_guests:
		if is_instance_valid(guest):
			guest.force_leave()
	active_guests.clear()
