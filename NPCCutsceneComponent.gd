extends Node
class_name NPCCutsceneComponent

## Component for handling cutscene-driven NPC behavior
## Attach to NPC nodes to enable cutscene control
##
## Usage:
##   var cutscene_comp = NPCCutsceneComponent.new()
##   npc.add_child(cutscene_comp)
##   cutscene_comp.setup(npc, npc_id)
##
## Movement can be specified in two ways:
##   1. Room-relative (preferred): room_id + local_tile
##      - local_tile is relative to room's top-left corner (0,0)
##      - Example: {"room_id": "entrance_conservatory", "local_tile": Vector2i(5, 3)}
##   2. Global (legacy): room_position as world coordinates
##      - Example: {"room_position": Vector2(1600, 960)}

const TILE_SIZE: int = 48

var npc_node: CharacterBody2D
var npc_id: String
var nav_agent: NavigationAgent2D
var is_in_cutscene: bool = false
var cutscene_target: Vector2 = Vector2.ZERO
var cutscene_speed: float = 100.0

func setup(npc: CharacterBody2D, id: String) -> void:
	"""Initialize the component with NPC reference"""
	npc_node = npc
	npc_id = id
	
	# Find navigation agent
	nav_agent = npc.get_node_or_null("NavigationAgent2D")
	if not nav_agent:
		push_warning("NPCCutsceneComponent: No NavigationAgent2D found on NPC '%s'" % id)

func _ready():
	# Subscribe to cutscene movement signals
	Signals.subscribe("cutscene.actor.move.requested", _on_cutscene_move_requested, self)

func _on_cutscene_move_requested(payload: Dictionary):
	"""Handle cutscene movement request
	
	Payload can contain either:
	  - room_id (String) + local_tile (Vector2i): Room-relative positioning
	  - global_position (Vector2): Global world coordinates (legacy)
	
	Optional parameters:
	  - speed_multiplier (float): Movement speed modifier (default: 1.0)
	"""
	var actor_id = payload.get("actor_id", "")
	
	# Only respond if this is for us
	if actor_id != npc_id:
		return
	
	var speed_multiplier = payload.get("speed_multiplier", 1.0)
	var target_position: Vector2
	
	# Check for room-relative positioning (preferred)
	if payload.has("room_id") and payload.has("local_tile"):
		var room_id: String = payload.get("room_id", "")
		var local_tile: Vector2i = payload.get("local_tile", Vector2i.ZERO)
		
		target_position = _resolve_room_relative_position(room_id, local_tile)
		
		if target_position == Vector2.ZERO:
			push_error("NPCCutsceneComponent: Failed to resolve position for room '%s' tile %s" % [room_id, local_tile])
			# Emit completion anyway to prevent cutscene from hanging
			Signals.publish("cutscene.actor.move.completed", {"actor_id": npc_id})
			return
	else:
		# Legacy: Use global room_position directly
		target_position = payload.get("global_position", Vector2.ZERO)
	
	# Start cutscene movement
	is_in_cutscene = true
	cutscene_target = target_position
	cutscene_speed = 100.0 * speed_multiplier
	
	if nav_agent:
		nav_agent.target_position = target_position
		nav_agent.max_speed = cutscene_speed

func _resolve_room_relative_position(room_id: String, local_tile: Vector2i) -> Vector2:
	"""Convert room-relative tile coordinates to world position
	
	Args:
		room_id: The room to position within
		local_tile: Tile offset from room's top-left corner (0,0)
		
	Returns:
		World position (Vector2), or Vector2.ZERO if resolution fails
	"""
	# Get room data from EstateMap
	var room = EstateMap.get_room(room_id)
	if not room:
		push_error("NPCCutsceneComponent: Room '%s' not found in EstateMap" % room_id)
		return Vector2.ZERO
	
	# Calculate global tile position
	var global_tile = Vector2i(
		room.tile_rect.position.x + local_tile.x,
		room.tile_rect.position.y + local_tile.y
	)
	
	# Validate tile is within room bounds (optional but helpful for debugging)
	if not room.tile_rect.has_point(global_tile):
		push_warning("NPCCutsceneComponent: local_tile %s is outside room '%s' bounds (size: %s)" % [
			local_tile, room_id, room.tile_rect.size
		])
		# Allow it anyway - might be intentional for doorways, etc.
	
	# Convert to world position using tilemap if available
	var tilemap = _get_tilemap()
	if tilemap:
		return tilemap.map_to_local(global_tile)
	
	# Fallback: Manual conversion (center of tile)
	return Vector2(
		global_tile.x * TILE_SIZE + TILE_SIZE / 2.0,
		global_tile.y * TILE_SIZE + TILE_SIZE / 2.0
	)

func _get_tilemap() -> TileMap:
	"""Get the tilemap for coordinate conversion"""
	var tilemap = get_tree().get_first_node_in_group("tilemap")
	if tilemap and tilemap is TileMap:
		return tilemap
	return null

func _physics_process(_delta: float):
	"""Handle cutscene movement during physics process"""
	if not is_in_cutscene or not npc_node or not nav_agent:
		return
	
	# Check if navigation is finished
	if nav_agent.is_navigation_finished():
		_complete_cutscene_movement()
		return
	
	# Move NPC toward target
	var next_path_position = nav_agent.get_next_path_position()
	var direction = (next_path_position - npc_node.global_position).normalized()
	
	npc_node.velocity = direction * cutscene_speed
	npc_node.move_and_slide()
	
	# Update animation if sprite exists
	var animated_sprite = npc_node.get_node_or_null("AnimatedSprite2D")
	if animated_sprite:
		_update_walk_animation(animated_sprite, direction)

func _complete_cutscene_movement():
	"""Called when cutscene movement completes"""
	is_in_cutscene = false
	
	if npc_node:
		npc_node.velocity = Vector2.ZERO
	
	# Play idle animation
	var animated_sprite = npc_node.get_node_or_null("AnimatedSprite2D")
	if animated_sprite:
		_play_idle_animation(animated_sprite)
	
	# Emit completion signal
	Signals.publish("cutscene.actor.move.completed", {
		"actor_id": npc_id
	})

func _update_walk_animation(sprite: AnimatedSprite2D, direction: Vector2):
	"""Update walk animation based on movement direction"""
	if not sprite.sprite_frames:
		return
	
	var anim_name: String
	
	if abs(direction.x) > abs(direction.y):
		# Horizontal movement dominant
		if direction.x > 0:
			anim_name = "walk_right"
		else:
			anim_name = "walk_left"
	else:
		# Vertical movement dominant
		if direction.y > 0:
			anim_name = "walk_down"
		else:
			anim_name = "walk_up"
	
	if sprite.sprite_frames.has_animation(anim_name) and sprite.animation != anim_name:
		sprite.play(anim_name)

func _play_idle_animation(sprite: AnimatedSprite2D):
	"""Play idle animation based on current facing direction"""
	if not sprite.sprite_frames:
		return
	
	# Derive idle from current walk animation
	var current_anim = sprite.animation
	var idle_anim = current_anim.replace("walk_", "idle_")
	
	if sprite.sprite_frames.has_animation(idle_anim) and sprite.animation != idle_anim:
		sprite.play(idle_anim)

# ============================================================================
# UTILITY FUNCTIONS FOR CUTSCENE AUTHORING
# ============================================================================

static func room_center(room_id: String) -> Dictionary:
	"""Helper to create payload for moving to room center
	
	Usage in CutsceneStep parameters:
		NPCCutsceneComponent.room_center("entrance_conservatory")
	"""
	var room = EstateMap.get_room(room_id)
	if not room:
		push_error("room_center: Room '%s' not found" % room_id)
		return {}
	
	var center_offset = Vector2i(room.tile_rect.size.x / 2, room.tile_rect.size.y / 2)
	return {
		"room_id": room_id,
		"local_tile": center_offset
	}

static func room_position(room_id: String, local_x: int, local_y: int) -> Dictionary:
	"""Helper to create room-relative position payload
	
	Usage in CutsceneStep parameters:
		NPCCutsceneComponent.room_position("entrance_conservatory", 5, 3)
	"""
	return {
		"room_id": room_id,
		"local_tile": Vector2i(local_x, local_y)
	}
