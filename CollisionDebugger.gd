extends Node
class_name CollisionDebugger

## Real-time collision debugger that reports what blocks player movement
## Prints detailed information only when movement is actually prevented
## Add to your scene and move around - it will tell you what's blocking you!

# ============================================================================
# CONFIGURATION
# ============================================================================

const TILESIZE = 48
@export var visualize_collisions: bool = true
@export var collision_color: Color = Color(1, 0, 0, 0.3)
@export var blocker_highlight_color: Color = Color(1, 0, 0, 0.8)
@export var show_player_bounds: bool = true

# ============================================================================
# RUNTIME
# ============================================================================

var collision_visualizers: Array[Node2D] = []
var player: CharacterBody2D = null
var last_position: Vector2 = Vector2.ZERO
var last_velocity: Vector2 = Vector2.ZERO
var frame_counter: int = 0
var last_collision_report_frame: int = -999

# For highlighting blockers
var current_blocker_highlights: Array[Node2D] = []

func _ready():
	# Wait for scene to fully load
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().process_frame
	
	print("\n" + "=============")
	print("COLLISION DEBUGGER v2 - Real-time Movement Blocker Detection")
	print("=============")
	
	# Find the player
	player = get_tree().get_first_node_in_group("player")
	if not player:
		print("ERROR: No player found in 'player' group!")
		return
	
	print("\n PLAYER FOUND")
	print("  Name: %s" % player.name)
	print("  Position: %s" % player.global_position)
	print("  Type: %s" % player.get_class())
	print("  Collision Layer: %d (binary: %s)" % [player.collision_layer, _to_binary(player.collision_layer)])
	print("  Collision Mask: %d (binary: %s)" % [player.collision_mask, _to_binary(player.collision_mask)])
	
	# Check player's collision shape
	var player_shape = _find_collision_shape(player)
	if player_shape:
		print("  Collision Shape: %s" % player_shape.shape.get_class())
		if player_shape.shape is RectangleShape2D:
			print("    Size: %s" % player_shape.shape.size)
		elif player_shape.shape is CircleShape2D:
			print("    Radius: %s" % player_shape.shape.radius)
	else:
		print("  WARNING: No CollisionShape2D found on player!")
	
	# Check for Area2D children
	var areas = _get_child_areas(player)
	if areas.size() > 0:
		print("\n  Player has %d Area2D children:" % areas.size())
		for area in areas:
			print("    - %s: layer=%d, mask=%d" % [area.name, area.collision_layer, area.collision_mask])
	
	last_position = player.global_position
	
	if visualize_collisions:
		_visualize_all_collisions()
	
	print("\n Now monitoring player movement...")
	print("  Move around with arrow keys - blocked movement will be reported!")
	print("=============" + "\n")

func _physics_process(_delta):
	if not player:
		return
	
	frame_counter += 1
	
	# Check if player tried to move but was blocked
	var current_position = player.global_position
	var current_velocity = player.velocity if "velocity" in player else Vector2.ZERO
	
	# Movement is "blocked" if:
	# 1. Velocity is non-zero (player is trying to move)
	# 2. Position hasn't changed (or changed very little)
	var intended_movement = current_velocity.length()
	var actual_movement = current_position.distance_to(last_position)
	
	if intended_movement > 10 and actual_movement < 1:
		# Only report once every 30 frames to avoid spam
		if frame_counter - last_collision_report_frame > 30:
			_report_collision()
			last_collision_report_frame = frame_counter
	
	last_position = current_position
	last_velocity = current_velocity

func _report_collision():
	"""Report what's blocking the player right now"""
	print("\n" + " ==============")
	print("MOVEMENT BLOCKED at frame %d" % frame_counter)
	print("=============")
	print("Player position: %s" % player.global_position)
	print("Player velocity: %s (length: %.1f)" % [player.velocity, player.velocity.length()])
	
	# Clear old highlights
	for highlight in current_blocker_highlights:
		if is_instance_valid(highlight):
			highlight.queue_free()
	current_blocker_highlights.clear()
	
	# Get all collisions from the last physics frame
	var collision_count = player.get_slide_collision_count()
	
	if collision_count == 0:
		print("\n NO GODOT COLLISIONS REPORTED")
		print("    This means something else is blocking movement!")
		print("    Possibilities:")
		print("    1. Area2D with collision_mask preventing movement")
		print("    2. Navigation system constraint")
		print("    3. Custom movement code limitation")
		print("    4. ParallaxBackground/Camera issue")
		_check_nearby_area2d_collisions()
	else:
		print("\n Godot reported %d collision(s):" % collision_count)
		for i in range(collision_count):
			var collision = player.get_slide_collision(i)
			_report_collision_detail(collision, i)
	
	print("=============" + "\n")

func _report_collision_detail(collision: KinematicCollision2D, index: int):
	"""Print detailed information about a specific collision"""
	print("\n  Collision #%d:" % (index + 1))
	print("    Position: %s" % collision.get_position())
	print("    Normal: %s" % collision.get_normal())
	print("    Depth: %.2f" % collision.get_depth())
	
	var collider = collision.get_collider()
	if collider:
		print("    Collider: %s" % collider.get_class())
		print("    Collider Name: %s" % collider.name)
		print("    Collider Path: %s" % collider.get_path())
		print("    Collider Position: %s" % collider.global_position)
		
		if collider is StaticBody2D or collider is CharacterBody2D:
			print("    Collider Layer: %d (binary: %s)" % [collider.collision_layer, _to_binary(collider.collision_layer)])
			print("    Collider Mask: %d (binary: %s)" % [collider.collision_mask, _to_binary(collider.collision_mask)])
		
		# Check if it's a TileMap
		if collider is TileMap:
			var tile_pos = collider.local_to_map(collider.to_local(collision.get_position()))
			print("    TileMap Tile Position: %s" % tile_pos)
			var tile_data = collider.get_cell_tile_data(0, tile_pos)
			if tile_data:
				print("    Tile has physics: YES")
		
		# Highlight the collider
		_highlight_collider(collider, collision.get_position())
	else:
		print("   Collider is null!")

func _check_nearby_area2d_collisions():
	"""Check for Area2D nodes that might be blocking movement"""
	print("\n Scanning for nearby Area2D nodes that could be blocking...")
	
	# Get all Area2D nodes near the player
	var all_areas = get_tree().get_nodes_in_group("")
	var nearby_areas: Array[Area2D] = []
	
	for node in _get_all_nodes(get_tree().root):
		if node is Area2D and node != player:
			var distance = node.global_position.distance_to(player.global_position)
			if distance < 200:  # Within 200 pixels
				nearby_areas.append(node)
	
	if nearby_areas.size() == 0:
		print("  No Area2D nodes found near player")
		return
	
	print("  Found %d Area2D nodes near player:" % nearby_areas.size())
	for area in nearby_areas:
		var distance = area.global_position.distance_to(player.global_position)
		print("\n    Area2D: %s" % area.name)
		print("      Path: %s" % area.get_path())
		print("      Distance: %.1f pixels" % distance)
		print("      Layer: %d (binary: %s)" % [area.collision_layer, _to_binary(area.collision_layer)])
		print("      Mask: %d (binary: %s)" % [area.collision_mask, _to_binary(area.collision_mask)])
		
		# Check if this Area2D's mask includes the player's layer
		var player_layer_bit = _get_highest_bit(player.collision_layer)
		var mask_includes_player = (area.collision_mask & player.collision_layer) != 0
		
		if mask_includes_player:
			print("     SUSPICIOUS: This Area2D's mask (%d) includes player's layer!" % area.collision_mask)
			_highlight_collider(area, area.global_position)
		
		# Check collision shape
		var area_shape = _find_collision_shape(area)
		if area_shape:
			print("      Shape: %s" % area_shape.shape.get_class())
			if area_shape.shape is RectangleShape2D:
				print("        Size: %s" % area_shape.shape.size)
		else:
			print("     No CollisionShape2D found")

func _highlight_collider(collider: Node, position: Vector2):
	"""Create a visual highlight for a blocking collider"""
	var highlight = Node2D.new()
	highlight.name = "BlockerHighlight_%s" % collider.name
	highlight.global_position = position
	
	# Create a pulsing circle
	var circle = Polygon2D.new()
	var points = PackedVector2Array()
	for i in range(TILESIZE):
		var angle = i * TAU / TILESIZE
		points.append(Vector2(cos(angle), sin(angle)) * 50)
	circle.polygon = points
	circle.color = blocker_highlight_color
	
	highlight.add_child(circle)
	highlight.z_index = 1000
	
	get_tree().root.add_child(highlight)
	current_blocker_highlights.append(highlight)
	
	# Auto-remove after 2 seconds
	await get_tree().create_timer(2.0).timeout
	if is_instance_valid(highlight):
		highlight.queue_free()

# ============================================================================
# COLLISION VISUALIZATION (from original debugger)
# ============================================================================

func _visualize_all_collisions():
	print("\n Visualizing all collision shapes...")
	
	for node in _get_all_nodes(get_tree().root):
		if node is CollisionShape2D and not node.disabled:
			var parent = node.get_parent()
			if parent is StaticBody2D or parent is CharacterBody2D or parent is Area2D:
				_create_collision_visualizer(node)
	
	print("  Created %d collision visualizers (red = static, transparency shows layer)" % collision_visualizers.size())

func _create_collision_visualizer(collision_shape: CollisionShape2D):
	if not collision_shape.shape:
		return
	
	var visualizer = Node2D.new()
	visualizer.name = "CollisionVis_%s" % collision_shape.get_parent().name
	
	# Determine color based on parent type
	var vis_color = collision_color
	var parent = collision_shape.get_parent()
	if parent is Area2D:
		vis_color = Color(1, 1, 0, 0.3)  # Yellow for Area2D
	elif parent == player:
		vis_color = Color(0, 1, 0, 0.5)  # Green for player
	
	# Create visual based on shape type
	if collision_shape.shape is RectangleShape2D:
		var rect = ColorRect.new()
		rect.size = collision_shape.shape.size
		rect.position = -collision_shape.shape.size / 2
		rect.color = vis_color
		visualizer.add_child(rect)
	elif collision_shape.shape is CircleShape2D:
		var poly = Polygon2D.new()
		var points = PackedVector2Array()
		var radius = collision_shape.shape.radius
		for i in range(16):
			var angle = i * TAU / 16
			points.append(Vector2(cos(angle), sin(angle)) * radius)
		poly.polygon = points
		poly.color = vis_color
		visualizer.add_child(poly)
	elif collision_shape.shape is CapsuleShape2D:
		var rect = ColorRect.new()
		rect.size = Vector2(collision_shape.shape.radius * 2, collision_shape.shape.height)
		rect.position = -rect.size / 2
		rect.color = vis_color
		visualizer.add_child(rect)
	
	visualizer.global_position = collision_shape.global_position
	visualizer.z_index = 100
	get_tree().root.add_child(visualizer)
	collision_visualizers.append(visualizer)

# ============================================================================
# UTILITY FUNCTIONS
# ============================================================================

func _find_collision_shape(node: Node) -> CollisionShape2D:
	"""Find first CollisionShape2D child of a node"""
	for child in node.get_children():
		if child is CollisionShape2D:
			return child
	return null

func _get_child_areas(node: Node) -> Array[Area2D]:
	"""Get all Area2D children of a node"""
	var areas: Array[Area2D] = []
	for child in node.get_children():
		if child is Area2D:
			areas.append(child)
	return areas

func _to_binary(value: int) -> String:
	"""Convert integer to binary string for readability"""
	if value == 0:
		return "0"
	var binary = ""
	var temp = value
	for i in range(32):
		if temp & (1 << i):
			if binary != "":
				binary = "," + binary
			binary = str(i + 1) + binary
	return "[" + binary + "]"

func _get_highest_bit(value: int) -> int:
	"""Get the highest set bit position"""
	for i in range(31, -1, -1):
		if value & (1 << i):
			return i
	return -1

func _get_all_nodes(root: Node) -> Array[Node]:
	var result: Array[Node] = []
	var stack: Array[Node] = [root]
	
	while not stack.is_empty():
		var current = stack.pop_back()
		result.append(current)
		for child in current.get_children():
			stack.append(child)
	
	return result

# ============================================================================
# CLEANUP
# ============================================================================

func _exit_tree():
	for vis in collision_visualizers:
		if is_instance_valid(vis):
			vis.queue_free()
	collision_visualizers.clear()
	
	for highlight in current_blocker_highlights:
		if is_instance_valid(highlight):
			highlight.queue_free()
	current_blocker_highlights.clear()
