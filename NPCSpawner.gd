# res://Spawner/NPCSpawner.gd
extends Node

## NPCSpawner - Responsible for spawning and despawning story NPCs
## Coordinates with NPCVisitState for scheduling and persistence
## Spawns NPCs in designated rooms with roaming behavior

# @onready var tilemap = get_parent().get_node("EstateTileMap")
## Always resolve the currently loaded map (Palace_Map root, group "tilemap").
## Not cached: the map instance is freed and replaced when the player changes maps.
var tilemap:
	get:
		return get_tree().get_first_node_in_group("tilemap")
@onready var signals: SignalBus = Signals

# ============================================================================
# CONFIGURATION
# ============================================================================

## NPC scene templates: npc_id -> PackedScene path
@export var npc_scenes: Dictionary = {}

## Default spawn room (can be overridden per NPC)
@export var default_spawn_room: String = "entrance"

## Roaming configuration
const ROAM_INTERVAL_MIN: float = 3.0
const ROAM_INTERVAL_MAX: float = 8.0
const ROAM_SPEED: float = 50.0

## Default spritesheet layout settings (adjust to match your spritesheets)
const DEFAULT_FRAME_SIZE := Vector2i(64, 64)
const DEFAULT_COLUMNS := 13
const DEFAULT_ROWS := 54
const DEFAULT_WALK_FRAMES := 9
const DEFAULT_ANIMATION_FPS := 10.0

# ============================================================================
# RUNTIME STATE
# ============================================================================

## Active spawned NPCs: npc_id -> Node reference
var spawned_npcs: Dictionary = {}

## NPC roam timers: npc_id -> Timer
var roam_timers: Dictionary = {}

## Cached sprite configurations: npc_id -> NPCSpriteConfig
var sprite_configs: Dictionary = {}

# ============================================================================
# INITIALIZATION
# ============================================================================

func _ready():
	add_to_group("spawners")
	add_to_group("npc_spawners")
	Signals.subscribe("npc.spawn.requested", _on_spawn_requested, self)
	
	# Wait for systems to initialize
	await get_tree().process_frame
	await get_tree().process_frame

	
	_setup_signal_subscriptions()
	_register_npc_scenes()
	
	#print("NPCSpawner: Ready")

func _setup_signal_subscriptions():
	Signals.subscribe("game.day.started", _on_day_started, self)
	Signals.subscribe("game.day.ended", _on_day_ended, self)
	Signals.subscribe("npc.visit.requested", _on_visit_requested, self)
	Signals.subscribe("npc.despawn.requested", _on_despawn_requested, self)
	Signals.subscribe("dialogue.completed", _on_dialogue_completed, self)
	Signals.subscribe("map.changed", _on_map_changed, self)

func _register_npc_scenes():
	"""Register NPC scene paths from RelationshipState"""
	for rel in RelationshipState.get_all_relationships():
		if rel.portrait_path != "":
			# Derive scene path from NPC ID
			var scene_path = "res://Actors/NPCs/%sNPC.tscn" % rel.npc_id.capitalize()
			npc_scenes[rel.npc_id] = scene_path

# ============================================================================
# SPAWNING
# ============================================================================

func spawn_npc(npc_id: String, visit: NPCVisitState.NPCVisit = null) -> Node:
	"""Spawn an NPC in the world"""
	# Don't spawn if already spawned
	
	if spawned_npcs.has(npc_id) and is_instance_valid(spawned_npcs[npc_id]):
		# WARN: print("NPCSpawner: %s already spawned" % npc_id)
		return spawned_npcs[npc_id]
	
	# Get relationship data
	var rel = RelationshipState.get_relationship(npc_id)
	
	if not rel:
		push_warning("NPCSpawner: Unknown NPC '%s'" % npc_id)
		return null
	
	# Determine spawn room
	var spawn_room_id = default_spawn_room
	if visit and visit.spawn_room != "":
		spawn_room_id = visit.spawn_room
	elif rel.visit_location != "":
		spawn_room_id = rel.visit_location
	
	var spawn_room = EstateMap.get_room(spawn_room_id)
	if not spawn_room or not spawn_room.is_unlocked:
		push_warning("NPCSpawner: Cannot spawn %s - room '%s' not available" % [npc_id, spawn_room_id])
		return null
	
	# One map is loaded at a time: NPCs for other rooms spawn when their map loads
	# (see _on_map_changed)
	if not _is_room_loaded(spawn_room_id):
		return null
	
	# Create NPC instance
	var npc_node = _create_npc_instance(npc_id, rel)
	
	if not npc_node:
		return null
	
	# Position NPC
	var spawn_pos = _get_spawn_position(spawn_room)
	
	npc_node.position = spawn_pos
	npc_node.set_meta("room_id", spawn_room_id)
	
	# Store roam bounds
	if visit:
		visit.spawn_position = spawn_pos
		visit.roam_bounds = spawn_room.tile_rect
	
	# Add to scene
	get_parent().add_child(npc_node)
	spawned_npcs[npc_id] = npc_node
	
	# Start roaming behavior
	_start_roaming(npc_id, spawn_room)
	
	# Configure dialogue priority
	_configure_npc_dialogue(npc_id, npc_node)
	
	# Emit spawn signal
	Signals.publish("npc.spawned", {
		"npc_id": npc_id,
		"npc_name": rel.npc_name,
		"position": spawn_pos,
		"room_id": spawn_room_id
	})
	
	# INFO: print("NPCSpawner: Spawned %s at %s" % [rel.npc_name, spawn_room_id])
	return npc_node
	
func spawn_cutscene_npc(npc_id: String, visit: NPCVisitState.NPCVisit, persist: bool) -> Node:
	"""Spawn an NPC for a cutscene, which allows more directoral control"""
	var rel = RelationshipState.get_relationship(npc_id)
	
	if not rel:
		push_warning("NPCSpawner: Unknown NPC '%s'" % npc_id)
		return null
		
	var npc_node = _create_npc_instance(npc_id, rel)
	
	if not npc_node:
		return null
	
	npc_node.position = visit.spawn_position
	npc_node.set_meta("room_id", visit.spawn_room)
	
	get_parent().add_child(npc_node)
	
	spawned_npcs[npc_id] = npc_node
	# TODO: unhack workaround for databug, don't double trigger dialogue after cutscenes
	# _configure_npc_dialogue(npc_id, npc_node)
	
	if persist:
		npc_node.set_meta("cutscene_spawned", true)
		npc_node.set_meta("persist", true)
	
	# Emit spawn signal
	Signals.publish("npc.spawned", {
		"npc_id": npc_id,
		"npc_name": rel.npc_name,
		"position": visit.spawn_position,
		"room_id": visit.spawn_room
	})
	
	# INFO: print("NPCSpawner: Spawned %s for cutscene at %s" % [rel.npc_name, visit.spawn_room])
	return npc_node

func _create_npc_instance(npc_id: String, rel: RelationshipDefinition) -> Node:
	"""Create NPC node instance"""
	var npc_node: CharacterBody2D
	
	# Try to load scene
	if npc_scenes.has(npc_id):
		var scene_path = npc_scenes[npc_id]
		if ResourceLoader.exists(scene_path):
			var scene = load(scene_path) as PackedScene
			npc_node = scene.instantiate()
		else:
			# Create dynamic NPC if scene doesn't exist
			npc_node = _create_dynamic_npc(npc_id, rel)
	else:
		npc_node = _create_dynamic_npc(npc_id, rel)
	
	if npc_node:
		npc_node.name = "%sNPC" % npc_id.capitalize()
		npc_node.add_to_group("npcs")
		npc_node.add_to_group("story_npcs")
		
		# Set NPC metadata
		npc_node.set_meta("npc_id", npc_id)
		npc_node.set_meta("npc_name", rel.npc_name)
	
	return npc_node

func _create_dynamic_npc(npc_id: String, rel: RelationshipDefinition) -> CharacterBody2D:
	"""Create NPC dynamically with spritesheet animations"""
	var npc = CharacterBody2D.new()
	
	# Try to load spritesheet and create AnimatedSprite2D
	var animated_sprite = _create_animated_sprite(npc_id)
	if animated_sprite:
		animated_sprite.name = "AnimatedSprite2D"
		animated_sprite.play("idle_down")
		npc.add_child(animated_sprite)
	else:
		# Fallback to placeholder if no spritesheet found
		var placeholder = _create_placeholder_sprite(rel.npc_name)
		npc.add_child(placeholder)
	
	# Add collision shape
	var collision = CollisionShape2D.new()
	var shape = CircleShape2D.new()
	shape.radius = (TILE_SIZE  / 2.0)
	collision.shape = shape
	npc.add_child(collision)
	
	# Add NPCInteractable component
	var interactable = NPCInteractable.new()
	interactable.npc_name = rel.npc_name
	interactable.name = "NPCInteractable"
	
	var interact_collision = CollisionShape2D.new()
	var interact_shape = CircleShape2D.new()
	interact_shape.radius = 62.0
	interact_collision.shape = interact_shape
	interactable.add_child(interact_collision)
	
	npc.add_child(interactable)
	
	# Add navigation agent for roaming
	var nav_agent = NavigationAgent2D.new()
	nav_agent.name = "NavigationAgent2D"
	nav_agent.path_desired_distance = 8.0
	nav_agent.target_desired_distance = 8.0
	npc.add_child(nav_agent)
	
	var cutscene_comp = NPCCutsceneComponent.new()
	cutscene_comp.name = "NPCCutsceneComponent"
	cutscene_comp.setup(npc, npc_id)
	npc.add_child(cutscene_comp)
	
	# Add name label above NPC
	var label = Label.new()
	label.name = "NameLabel"
	label.text = rel.npc_name
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.position = Vector2(-40, -70)
	label.size = Vector2(80, 20)
	# Disable label
	# npc.add_child(label)
	
	return npc

func _create_animated_sprite(npc_id: String) -> AnimatedSprite2D:
	"""Create AnimatedSprite2D with spritesheet animations for NPC"""
	
	# Check for .tres config file first
	var config_path = "res://Resources/NPCs/%s_sprite.tres" % npc_id
	if ResourceLoader.exists(config_path):
		var config = load(config_path) as NPCSpriteConfig
		if config:
			var sprite = AnimatedSprite2D.new()
			sprite.sprite_frames = config.create_sprite_frames()
			sprite.offset = config.sprite_offset
			#print("NPCSpawner: Loaded sprite config for %s" % npc_id)
			return sprite
	
	# Fallback: Try to load spritesheet directly with default settings
	var spritesheet_path = "res://assets/sprites/%s.png" % npc_id
	if ResourceLoader.exists(spritesheet_path):
		var sprite_frames = _create_sprite_frames_from_sheet(spritesheet_path)
		if sprite_frames:
			var sprite = AnimatedSprite2D.new()
			sprite.sprite_frames = sprite_frames
			#print("NPCSpawner: Loaded spritesheet for %s from %s" % [npc_id, spritesheet_path])
			return sprite
	
	# No spritesheet found
	print("NPCSpawner: No spritesheet found for %s at %s" % [npc_id, spritesheet_path])
	return null

func _create_sprite_frames_from_sheet(spritesheet_path: String) -> SpriteFrames:
	"""Create SpriteFrames from a spritesheet with default layout"""
	var texture = load(spritesheet_path) as Texture2D
	if not texture:
		return null
	
	var sprite_frames = SpriteFrames.new()
	
	# Remove default animation
	if sprite_frames.has_animation("default"):
		sprite_frames.remove_animation("default")
	
	# Standard 4-direction layout: down, left, right, up (row indices 8-11)
	var directions = ["up", "left", "down", "right"]
	var walk_frames = [8,9,10,11]
	
	for row in range(directions.size()):
		var dir = directions[row]
		
		# Walk animation
		var walk_anim = "walk_" + dir
		sprite_frames.add_animation(walk_anim)
		sprite_frames.set_animation_speed(walk_anim, DEFAULT_ANIMATION_FPS)
		sprite_frames.set_animation_loop(walk_anim, true)
		
		for col in range(DEFAULT_WALK_FRAMES):
			var atlas = _create_frame_texture(texture, col, walk_frames[row])
			sprite_frames.add_frame(walk_anim, atlas)
		
		# Idle animation (first frame of walk cycle)
		var idle_anim = "idle_" + dir
		sprite_frames.add_animation(idle_anim)
		sprite_frames.set_animation_speed(idle_anim, 1.0)
		sprite_frames.set_animation_loop(idle_anim, false)
		
		var idle_atlas = _create_frame_texture(texture, 0, walk_frames[row])
		sprite_frames.add_frame(idle_anim, idle_atlas)
	
	return sprite_frames

func _create_frame_texture(texture: Texture2D, col: int, row: int) -> AtlasTexture:
	"""Create an AtlasTexture for a specific frame in the spritesheet"""
	var atlas = AtlasTexture.new()
	atlas.atlas = texture
	atlas.region = Rect2(
		col * DEFAULT_FRAME_SIZE.x,
		row * DEFAULT_FRAME_SIZE.y,
		DEFAULT_FRAME_SIZE.x,
		DEFAULT_FRAME_SIZE.y
	)
	return atlas

func _create_placeholder_sprite(npc_name: String) -> Node2D:
	"""Create a placeholder sprite for NPCs without assets"""
	var sprite = ColorRect.new()
	sprite.name = "PlaceholderSprite"
	sprite.size = Vector2(64, 64)
	sprite.position = Vector2(-16, -40)
	
	# Generate color from name hash for variety
	var hash_val = npc_name.hash()
	sprite.color = Color.from_hsv(
		fmod(float(hash_val) / float(0x7FFFFFFF), 1.0),
		0.6,
		0.8
	)
	
	return sprite

func _get_spawn_position(room: Room) -> Vector2:
	"""Get a spawn position within a room"""
	if not tilemap or room == null:
		return Vector2.ZERO
	
	var rect = room.tile_rect
	# Spawn near the entrance area of the room
	var spawn_x = randi_range(rect.position.x + 3, rect.position.x + rect.size.x - 4)
	var spawn_y = randi_range(rect.position.y + 3, rect.position.y + rect.size.y - 4)
	
	return _snap_to_navigation(tilemap.map_to_local(Vector2i(spawn_x, spawn_y)))

# ============================================================================
# DESPAWNING
# ============================================================================

func despawn_npc(npc_id: String):
	"""Remove an NPC from the world"""
	if not spawned_npcs.has(npc_id):
		return
	
	var npc_node = spawned_npcs[npc_id]
	
	# Stop roaming
	_stop_roaming(npc_id)
	
	# Remove from scene
	if is_instance_valid(npc_node):
		npc_node.queue_free()
	
	spawned_npcs.erase(npc_id)
	
	# Get name for signal
	var rel = RelationshipState.get_relationship(npc_id)
	var npc_name = rel.npc_name if rel else npc_id
	
	Signals.publish("npc.despawned", {
		"npc_id": npc_id,
		"npc_name": npc_name
	})
	
	#print("NPCSpawner: Despawned %s" % npc_name)

func despawn_all_npcs():
	"""Remove all spawned NPCs"""
	for npc_id in spawned_npcs.keys():
		despawn_npc(npc_id)
	spawned_npcs.clear()

# ============================================================================
# ROAMING BEHAVIOR
# ============================================================================

func _start_roaming(npc_id: String, room: Room):
	"""Start NPC roaming within their spawn room"""
	if roam_timers.has(npc_id):
		return
	
	var timer = Timer.new()
	timer.name = "RoamTimer_%s" % npc_id
	timer.wait_time = randf_range(ROAM_INTERVAL_MIN, ROAM_INTERVAL_MAX)
	timer.one_shot = false
	timer.timeout.connect(_on_roam_timer.bind(npc_id, room))
	
	add_child(timer)
	roam_timers[npc_id] = timer
	timer.start()

func _stop_roaming(npc_id: String):
	"""Stop NPC roaming behavior"""
	if roam_timers.has(npc_id):
		var timer = roam_timers[npc_id]
		if is_instance_valid(timer):
			timer.stop()
			timer.queue_free()
		roam_timers.erase(npc_id)

func _on_roam_timer(npc_id: String, room: Room):
	"""Handle roam timer - pick new position"""
	if not spawned_npcs.has(npc_id):
		_stop_roaming(npc_id)
		return
	
	var npc_node = spawned_npcs[npc_id]
	if not is_instance_valid(npc_node):
		_stop_roaming(npc_id)
		return
	
	# Skip if NPC is in a cutscene - don't override cutscene movement
	if _is_npc_in_cutscene(npc_node):
		return
	
	# Get navigation agent
	var nav_agent = npc_node.get_node_or_null("NavigationAgent2D") as NavigationAgent2D
	if not nav_agent:
		return
	
	# Pick random position in room
	var target_pos = _get_random_roam_position(room)
	nav_agent.target_position = target_pos
	
	# Reset timer with new random interval
	var timer = roam_timers[npc_id]
	if is_instance_valid(timer):
		timer.wait_time = randf_range(ROAM_INTERVAL_MIN, ROAM_INTERVAL_MAX)

func _get_random_roam_position(room: Room) -> Vector2:
	"""Get random position within room for roaming"""
	if not tilemap:
		return Vector2.ZERO
	
	var rect = room.tile_rect
	var random_x = randi_range(rect.position.x + 2, rect.position.x + rect.size.x - 3)
	var random_y = randi_range(rect.position.y + 2, rect.position.y + rect.size.y - 3)
	
	return _snap_to_navigation(tilemap.map_to_local(Vector2i(random_x, random_y)))

func _process(_delta: float):
	"""Update roaming NPC movement and animations"""
	for npc_id in spawned_npcs.keys():
		var npc_node = spawned_npcs[npc_id]
		if not is_instance_valid(npc_node):
			continue
		
		# Skip NPCs hidden because their room is not the loaded map
		if npc_node is CanvasItem and not npc_node.visible:
			continue
		
		# Skip if NPC is in a cutscene - let NPCCutsceneComponent handle movement
		if _is_npc_in_cutscene(npc_node):
			continue
		
		var nav_agent = npc_node.get_node_or_null("NavigationAgent2D") as NavigationAgent2D
		if not nav_agent:
			continue
		
		var animated_sprite = npc_node.get_node_or_null("AnimatedSprite2D") as AnimatedSprite2D
		
		if nav_agent.is_navigation_finished():
			# Play idle animation
			if animated_sprite:
				_play_idle_animation(animated_sprite)
			continue
		
		# Move toward target
		var next_pos = nav_agent.get_next_path_position()
		var direction = (next_pos - npc_node.global_position).normalized()
		npc_node.velocity = direction * ROAM_SPEED
		npc_node.move_and_slide()
		
		# Update walk animation based on direction
		if animated_sprite:
			_update_walk_animation(animated_sprite, direction)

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
# DIALOGUE CONFIGURATION
# ============================================================================

func _configure_npc_dialogue(npc_id: String, npc_node: Node):
	"""Set up dialogue priority for spawned NPC"""
	var dialogues = _get_priority_dialogues(npc_id)
		
	# Update visit state
	NPCVisitState.set_available_dialogues(npc_id, dialogues)
	
	# Set initial dialogue on interactable
	var interactable = npc_node.get_node_or_null("NPCInteractable") as NPCInteractable

	if interactable and dialogues.size() > 0:
		var dialogue_path = "res://Resources/Dialogue/%s.tres" % dialogues[0]

		if ResourceLoader.exists(dialogue_path):
			var dialogue = load(dialogue_path) as DialogueDefinition

			interactable.set_dialogue(dialogue)

func _get_priority_dialogues(npc_id: String) -> Array[String]:
	"""Get prioritized list of available dialogues for NPC
	Priority: 1. Active quest progression, 2. New tier dialogue, 3. General/repeatable
	"""
	var dialogues: Array[String] = []
	var rel = RelationshipState.get_relationship(npc_id)
	if not rel:
		return dialogues
	
	# 1. Check for active quest progression dialogue
	var active_quests = QuestState.get_quests_by_npc(npc_id)
	for quest in active_quests:
		if QuestState.is_quest_active(quest.quest_id):
			# Check for stage-specific dialogue
			var progress = QuestState.get_quest_progress_data(quest.quest_id)
			var current_stage = progress.get("current_stage", 0)
			if quest.progress_dialogues.has(current_stage):
				dialogues.append(quest.progress_dialogues[current_stage])
	
	# 2. Check for new relationship tier dialogue
	var current_tier = rel.get_current_tier()
	if rel.tier_dialogues.has(current_tier):
		var tier_dialogues = rel.tier_dialogues[current_tier] as Array
		for dialogue_id in tier_dialogues:
			if not dialogue_id in rel.dialogue_history:
				dialogues.append(dialogue_id)
				break  # Only add first unseen tier dialogue
	
	# 3. Add greeting/repeatable dialogues
	var greeting = rel.get_next_greeting()
	if greeting != "":
		dialogues.append(greeting)
	
	return dialogues

# ============================================================================
# EVENT HANDLERS
# ============================================================================

func _on_day_started(_payload: Dictionary):
	"""Spawn NPCs scheduled for today"""
	# Get visits from NPCVisitState
	var visits = NPCVisitState.get_all_active_visits()
	
	for visit in visits:
		spawn_npc(visit.npc_id, visit)

func _on_day_ended(_payload: Dictionary):
	"""Despawn all NPCs at end of day"""
	despawn_all_npcs()

func _on_spawn_requested(payload: Dictionary):
	"""Handle npc.spawn.requested  from Cutscene and other non-Visit callers"""
	var npc_id = payload.get("npc_id", "")
	var spawn_room_id = payload.get("spawn_room_id", "")
	var local_tile = payload.get("local_tile", Vector2(0,0))
	var persist = payload.get("persist", true)
	
	if npc_id == "":
		return
		
	# Resolve spawn position
	var spawn_position: Vector2
	if payload.has("spawn_room_id") and payload.has("local_tile"):
		spawn_position = _resolve_room_position(spawn_room_id, local_tile)
	else:
		spawn_position = _get_spawn_position(EstateMap.get_room(spawn_room_id))
		
	var visit = NPCVisitState.NPCVisit.new()
	visit.npc_id = npc_id
	visit.spawn_room = spawn_room_id
	visit.spawn_position = spawn_position
		
	spawn_cutscene_npc(npc_id, visit, persist)

func _on_visit_requested(payload: Dictionary):
	"""Handle NPC visit request"""
	var npc_id = payload.get("npc_id", "")
	
	if npc_id == "":
		return
	
	var visit = NPCVisitState.get_visit(npc_id)

	if visit:
		spawn_npc(npc_id, visit)
	else:
		# Transient visit from relationship frequency
		visit = NPCVisitState.schedule_visit(npc_id, NPCVisitState.VisitType.TRANSIENT, "frequency")
		spawn_npc(npc_id, visit)

func _on_despawn_requested(payload: Dictionary):
	"""Handle NPC despawn request"""
	var npc_id = payload.get("npc_id", "")
	if npc_id != "":
		despawn_npc(npc_id)

func _on_dialogue_completed(payload: Dictionary):
	"""Update NPC dialogue after completion"""
	var npc_id = payload.get("npc_id", "")
	if npc_id == "" or not spawned_npcs.has(npc_id):
		return
	
	var npc_node = spawned_npcs[npc_id]
	if is_instance_valid(npc_node):
		_configure_npc_dialogue(npc_id, npc_node)

# ============================================================================
# UTILITY
# ============================================================================

func _is_npc_in_cutscene(npc_node: Node) -> bool:
	"""Check if NPC is currently being controlled by a cutscene"""
	var cutscene_comp = npc_node.get_node_or_null("NPCCutsceneComponent") as NPCCutsceneComponent
	if cutscene_comp and cutscene_comp.is_in_cutscene:
		return true
	return false

func get_spawned_npc(npc_id: String) -> Node:
	"""Get reference to spawned NPC node"""
	return spawned_npcs.get(npc_id, null)

func is_npc_spawned(npc_id: String) -> bool:
	"""Check if NPC is currently spawned"""
	return spawned_npcs.has(npc_id) and is_instance_valid(spawned_npcs[npc_id])

func get_npc_position(npc_id: String) -> Vector2:
	"""Get current position of spawned NPC"""
	if spawned_npcs.has(npc_id):
		var npc = spawned_npcs[npc_id]
		if is_instance_valid(npc):
			return npc.global_position
	return Vector2.ZERO
	
# ============================================================================
# POSITION RESOLUTION HELPER
# ============================================================================

const TILE_SIZE: int = 48

func _resolve_room_position(room_id: String, local_tile: Vector2i) -> Vector2:
	"""Convert room-relative tile coordinates to world position"""
	var room = EstateMap.get_room(room_id)
	
	if room == null:
		# Say exactly which id failed, then fall back to the loaded map's room
		push_error("NPCSpawner: unknown room_id '%s' (EstateMap has: %s). Falling back to the loaded map's room." % [room_id, EstateMap.rooms.keys()])
		if tilemap and tilemap.has_method("get_room"):
			room = tilemap.get_room()
	
	var origin_tile := Vector2i.ZERO
	if room != null:
		origin_tile = room.tile_rect.position
	
	var global_tile = origin_tile + local_tile
	return Vector2(
		global_tile.x * TILE_SIZE + TILE_SIZE / 2.0,
		global_tile.y * TILE_SIZE + TILE_SIZE / 2.0
	)

# ============================================================================
# MAP / ROOM AWARENESS
# ============================================================================

func _is_room_loaded(room_id: String) -> bool:
	"""True if room_id is the room of the currently loaded Palace map"""
	var map = tilemap
	if map and "room_id" in map:
		return map.room_id == room_id
	return true  # No Palace_Map in the scene: legacy behaviour

func _snap_to_navigation(pos: Vector2) -> Vector2:
	"""Snap a position onto the baked navigation mesh, if one exists yet"""
	var nav_map: RID = get_viewport().world_2d.navigation_map
	if NavigationServer2D.map_get_iteration_id(nav_map) == 0:
		return pos
	if NavigationServer2D.map_get_regions(nav_map).is_empty():
		return pos
	var snapped_pos: Vector2 = NavigationServer2D.map_get_closest_point(nav_map, pos)
	# An empty/unbaked mesh can answer (0,0); ignore implausible jumps
	if snapped_pos.distance_to(pos) > TILE_SIZE * 8:
		return pos
	return snapped_pos

func _on_map_changed(payload: Dictionary):
	"""A different map was loaded: swap which NPCs are present"""
	var room_id: String = payload.get("room_id", "")
	
	for npc_id in spawned_npcs.keys():
		var npc_node = spawned_npcs[npc_id]
		if not is_instance_valid(npc_node):
			continue
		var in_room: bool = npc_node.get_meta("room_id", "") == room_id
		
		if npc_node.get_meta("persist", false):
			# Persistent (e.g. cutscene) NPCs stay alive but are only active in their own room
			npc_node.visible = in_room
			npc_node.process_mode = Node.PROCESS_MODE_INHERIT if in_room else Node.PROCESS_MODE_DISABLED
		elif not in_room:
			despawn_npc(npc_id)
	
	# Spawn today's visitors that belong to the newly loaded room
	for visit in NPCVisitState.get_all_active_visits():
		spawn_npc(visit.npc_id, visit)
