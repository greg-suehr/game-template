# res://autoload/CutsceneController.gd
extends Node

signal cutscene_started(cutscene_id: String)
signal cutscene_step_completed(step_index: int)
signal cutscene_completed(cutscene_id: String)
signal cutscene_skipped(cutscene_id: String)

var active_cutscene: Cutscene = null
var current_step_index: int = 0
var is_playing: bool = false
var step_in_progress: bool = false

const MAX_WAIT_FRAMES: int = 30

func _ready() -> void:
	add_to_group("cutscene")
	
func play_cutscene(cutscene: Cutscene) -> void:
	if is_playing:
		push_warning("Cutscene already playing, cannot start new one")
		return
	
	active_cutscene = cutscene
	current_step_index = 0
	is_playing = true
	
	# Block player input if specified
	if cutscene.blocks_player_input:
		Signals.publish("player.input.blocked", {
			"is_blocked": true
		})
	
	# Pause simulation if specified
	if cutscene.blocks_simulation:
		Signals.publish("simulation.paused", {
			"is_paused": true
		})
	
	cutscene_started.emit(cutscene.cutscene_id)
	_execute_next_step()

func _execute_next_step() -> void:
	if current_step_index >= active_cutscene.steps.size():
		_complete_cutscene()
		return
	
	var step = active_cutscene.steps[current_step_index]
	step_in_progress = true
	
	match step.step_type:
		CutsceneStep.StepType.ACTOR_MOVE:
			_execute_actor_move(step)
		CutsceneStep.StepType.DIALOGUE:
			_execute_dialogue(step)
		CutsceneStep.StepType.CAMERA_MOVE:
			_execute_camera_move(step)
		CutsceneStep.StepType.WAIT:
			_execute_wait(step)
		CutsceneStep.StepType.SIGNAL_EMIT:
			await _execute_signal_emit(step)
		CutsceneStep.StepType.PARALLEL_GROUP:
			_execute_parallel_group(step)

func _on_step_completed() -> void:
	step_in_progress = false
	cutscene_step_completed.emit(current_step_index)
	current_step_index += 1
	_execute_next_step()

func _complete_cutscene() -> void:
	var cutscene_id = active_cutscene.cutscene_id
	
	# Restore camera to player
	_restore_camera_to_player()
	
	# Restore player control
	if active_cutscene.blocks_player_input:
		Signals.publish("player.input.blocked", {
			"is_blocked": false
		})
	
	# Resume simulation
	if active_cutscene.blocks_simulation:
		Signals.publish("simulation.paused", {
			"is_paused": false
		})
	
	is_playing = false
	active_cutscene = null
	cutscene_completed.emit(cutscene_id)

func _restore_camera_to_player() -> void:
	"""Smoothly return camera to following player after cutscene"""
	var player = get_tree().get_first_node_in_group("player")
	if not player:
		return
	
	var camera = player.get_node_or_null("Camera2D")
	if not camera:
		return
	
	# Reset camera to local position (following player)
	var transition_duration = 0.5  # Half second transition back
	
	if camera.position != Vector2.ZERO:
		# Camera was moved during cutscene, smoothly return it
		var start_offset = camera.position
		var elapsed = 0.0
		
		while elapsed < transition_duration:
			await get_tree().process_frame
			elapsed += get_process_delta_time()
			var t = clampf(elapsed / transition_duration, 0.0, 1.0)
			var smooth_t = t * t * (3.0 - 2.0 * t)
			
			camera.position = start_offset.lerp(Vector2.ZERO, smooth_t)
	
	# Restore default zoom
	var default_zoom = 0.7
	if camera.zoom.x != default_zoom:
		var start_zoom = camera.zoom.x
		var elapsed = 0.0
		
		while elapsed < transition_duration:
			await get_tree().process_frame
			elapsed += get_process_delta_time()
			var t = clampf(elapsed / transition_duration, 0.0, 1.0)
			var smooth_t = t * t * (3.0 - 2.0 * t)
			
			var new_zoom = lerpf(start_zoom, default_zoom, smooth_t)
			camera.zoom = Vector2(new_zoom, new_zoom)
	
	# Ensure camera is properly reset
	camera.position = Vector2.ZERO
	camera.zoom = Vector2(default_zoom, default_zoom)

func skip_cutscene() -> void:
	if not is_playing:
		return
	var cutscene_id = active_cutscene.cutscene_id
	_complete_cutscene()
	cutscene_skipped.emit(cutscene_id)

func _execute_actor_move(step: CutsceneStep) -> void:
	"""Execute ACTOR_MOVE step
	
	Supports two position formats in step.parameters:
	  1. Room-relative (preferred):
	     - room_id: String
	     - local_tile: Vector2i (offset from room's top-left)
	  2. Global (legacy):
	     - room_position: Vector2 (world coordinates)
	"""
	var actor_id = step.parameters.get("actor_id", "")
	var speed_multiplier = step.parameters.get("speed_multiplier", 0.6)
	
	# Build the movement payload, passing through position format as-is
	var move_payload = {
		"actor_id": actor_id, 
		"speed_multiplier": speed_multiplier
	}
	
	# Pass through room-relative coordinates if present
	if step.parameters.has("room_id") and step.parameters.has("local_tile"):
		move_payload["room_id"] = step.parameters.get("room_id")
		move_payload["local_tile"] = step.parameters.get("local_tile")
	else:
		# Legacy: pass through room_position
		move_payload["room_position"] = step.parameters.get("room_position", Vector2.ZERO)
	
	# Request actor to move via SignalBus
	Signals.publish("cutscene.actor.move.requested", move_payload)
	
	if step.wait_for_completion:
		# Wait for movement completion signal
		await Signals.cutscene_actor_move_completed
	
	_on_step_completed()

func _execute_dialogue(step: CutsceneStep) -> void:
	var dialogue_id = step.parameters.get("dialogue_id", "")

	# Trigger dialogue via DialogueController
	Signals.publish("dialogue.requested", {
		"dialogue_id": dialogue_id,
		"cutscene_mode": true
	})
	
	if step.wait_for_completion:
		await Signals.dialogue_completed
	
	_on_step_completed()

func _execute_camera_move(step: CutsceneStep) -> void:
	"""Execute CAMERA_MOVE step
	
	Supports two position formats:
	  1. Room-relative: room_id + local_tile
	  2. Global: target_position (Vector2)
	"""
	var zoom_level = step.parameters.get("zoom_level", 0.7)
	var duration = step.parameters.get("duration", step.duration)
	var follow_actor_id = step.parameters.get("follow_actor_id", "")
	
	# Get camera reference from player
	var player = get_tree().get_first_node_in_group("player")
	if not player:
		push_warning("CutsceneController: No player found for camera move")
		_on_step_completed()
		return
	
	var camera = player.get_node_or_null("Camera2D")
	if not camera:
		push_warning("CutsceneController: No Camera2D found on player")
		_on_step_completed()
		return
	
	# Resolve target position
	var target_position: Vector2
	
	# If following an actor, find them
	if follow_actor_id != "":
		var npc_spawner = await _wait_for_npc_spawner()
		if npc_spawner:
			var actor = npc_spawner.spawned_npcs.get(follow_actor_id)
			if actor and is_instance_valid(actor):
				target_position = actor.global_position
			else:
				push_warning("CutsceneController: Actor '%s' not found for camera follow" % follow_actor_id)
				target_position = step.parameters.get("target_position", Vector2.ZERO)
	elif step.parameters.has("room_id") and step.parameters.has("local_tile"):
		# Room-relative positioning
		target_position = _resolve_room_position(
			step.parameters.get("room_id"),
			step.parameters.get("local_tile")
		)
	else:
		# Legacy: global coordinates
		target_position = step.parameters.get("target_position", Vector2.ZERO)
	
	# Store original camera settings for restoration
	var _original_zoom = camera.zoom.x
	
	# Animate camera movement if duration > 0
	if duration > 0:
		var start_pos = camera.global_position
		var start_zoom = camera.zoom.x
		var elapsed = 0.0
		
		# Animate camera movement
		while elapsed < duration:
			await get_tree().process_frame
			elapsed += get_process_delta_time()
			var t = clampf(elapsed / duration, 0.0, 1.0)
			
			# Smooth interpolation (smoothstep)
			var smooth_t = t * t * (3.0 - 2.0 * t)
			
			# Move camera by offsetting from player
			if camera.get_parent() == player:
				var world_target = start_pos.lerp(target_position, smooth_t)
				camera.position = world_target - player.global_position
			
			var new_zoom = lerpf(start_zoom, zoom_level, smooth_t)
			camera.zoom = Vector2(new_zoom, new_zoom)
	else:
		# Instant move
		if camera.get_parent() == player:
			camera.position = target_position - player.global_position
		camera.zoom = Vector2(zoom_level, zoom_level)
	
	if step.wait_for_completion:
		# Wait an extra frame to ensure camera settled
		await get_tree().process_frame
	
	_on_step_completed()

func _execute_wait(step: CutsceneStep) -> void:
	var wait_time = step.parameters.get("wait_time", step.duration)
	
	if wait_time > 0:
		await get_tree().create_timer(wait_time).timeout
	
	_on_step_completed()

func _wait_for_npc_spawner() -> Node:
	for i in MAX_WAIT_FRAMES:
		var spawner = get_tree().get_first_node_in_group("npc_spawners")
		if spawner:
			return spawner
		await get_tree().process_frame
	
	push_error("CutsceneController: NPCSpawner not found after %d frames" % MAX_WAIT_FRAMES)
	return null

func _execute_signal_emit(step: CutsceneStep) -> void:
	var signal_name = step.parameters.get("signal_name", "")
	var payload = step.parameters.get("payload", {})
	
	if signal_name == "":
		push_warning("CutsceneController: No signal_name provided for SIGNAL_EMIT step")
		_on_step_completed()
		return
	
	# Special handling for some signal you're testing
	if signal_name == "dont.do.this":
		pass
	else:
		# Generic signal emission
		Signals.publish(signal_name, payload)
	
	# Most signal emissions are fire-and-forget
	if step.wait_for_completion:
		await get_tree().process_frame
	
	_on_step_completed()
	
func _execute_parallel_group(step: CutsceneStep) -> void:
	var parallel_steps = step.parameters.get("steps", [])
	
	if parallel_steps.is_empty():
		push_warning("CutsceneController: No steps provided for PARALLEL_GROUP")
		_on_step_completed()
		return
	
	# Execute all steps in parallel
	var tasks = []
	for parallel_step in parallel_steps:
		if parallel_step is CutsceneStep:
			tasks.append(await _execute_step_async(parallel_step))
	
	# Wait for all parallel tasks to complete
	if step.wait_for_completion:
		for task in tasks:
			await task
	
	_on_step_completed()

func _execute_step_async(step: CutsceneStep) -> Signal:
	"""Execute a cutscene step asynchronously for parallel execution"""
	var signal_to_await
	
	match step.step_type:
		CutsceneStep.StepType.ACTOR_MOVE:
			var actor_id = step.parameters.get("actor_id", "")
			var speed_multiplier = step.parameters.get("speed_multiplier", 1.0)
			
			var move_payload = {
				"actor_id": actor_id,
				"speed_multiplier": speed_multiplier
			}
			
			# Pass through room-relative or global coordinates
			if step.parameters.has("room_id") and step.parameters.has("local_tile"):
				move_payload["room_id"] = step.parameters.get("room_id")
				move_payload["local_tile"] = step.parameters.get("local_tile")
			else:
				move_payload["target_position"] = step.parameters.get("target_position", Vector2.ZERO)
			
			Signals.publish("cutscene.actor.move.requested", move_payload)
			
			if step.wait_for_completion:
				signal_to_await = Signals.cutscene_actor_move_completed
			else:
				signal_to_await = get_tree().process_frame
		
		CutsceneStep.StepType.DIALOGUE:
			var dialogue_id = step.parameters.get("dialogue_id", "")
			Signals.publish("dialogue.requested", {
				"dialogue_id": dialogue_id,
				"cutscene_mode": true
			})
			
			if step.wait_for_completion:
				signal_to_await = Signals.dialogue_completed
			else:
				signal_to_await = get_tree().process_frame
		
		CutsceneStep.StepType.CAMERA_MOVE:
			await _execute_camera_move_internal(step)
			signal_to_await = get_tree().process_frame
		
		CutsceneStep.StepType.WAIT:
			var wait_time = step.parameters.get("wait_time", step.duration)
			if wait_time > 0:
				await get_tree().create_timer(wait_time).timeout
			signal_to_await = get_tree().process_frame
		
		CutsceneStep.StepType.SIGNAL_EMIT:
			await _execute_signal_emit_internal(step)
			signal_to_await = get_tree().process_frame
		
		_:
			signal_to_await = get_tree().process_frame
	
	return signal_to_await

func _execute_camera_move_internal(step: CutsceneStep) -> void:
	"""Internal camera move for parallel execution"""
	var zoom_level = step.parameters.get("zoom_level", 0.7)
	var duration = step.parameters.get("duration", step.duration)
	var follow_actor_id = step.parameters.get("follow_actor_id", "")
	
	var player = get_tree().get_first_node_in_group("player")
	if not player:
		return
	
	var camera = player.get_node_or_null("Camera2D")
	if not camera:
		return
	
	# Resolve target position
	var target_position: Vector2
	
	if follow_actor_id != "":
		var npc_spawner = await _wait_for_npc_spawner()
		if npc_spawner:
			var actor = npc_spawner.spawned_npcs.get(follow_actor_id)
			if actor and is_instance_valid(actor):
				target_position = actor.global_position
	elif step.parameters.has("room_id") and step.parameters.has("local_tile"):
		target_position = _resolve_room_position(
			step.parameters.get("room_id"),
			step.parameters.get("local_tile")
		)
	else:
		target_position = step.parameters.get("target_position", Vector2.ZERO)
	
	if duration > 0:
		var start_pos = camera.global_position
		var start_zoom = camera.zoom.x
		var elapsed = 0.0
		
		while elapsed < duration:
			await get_tree().process_frame
			elapsed += get_process_delta_time()
			var t = clampf(elapsed / duration, 0.0, 1.0)
			var smooth_t = t * t * (3.0 - 2.0 * t)
			
			if camera.get_parent() == player:
				var world_target = start_pos.lerp(target_position, smooth_t)
				camera.position = world_target - player.global_position
			
			var new_zoom = lerpf(start_zoom, zoom_level, smooth_t)
			camera.zoom = Vector2(new_zoom, new_zoom)
	else:
		if camera.get_parent() == player:
			camera.position = target_position - player.global_position
		camera.zoom = Vector2(zoom_level, zoom_level)

func _execute_signal_emit_internal(step: CutsceneStep) -> void:
	"""Internal signal emit for parallel execution"""
	var signal_name = step.parameters.get("signal_name", "")
	var payload = step.parameters.get("payload", {})
	
	if signal_name == "":
		return
	
	if signal_name == "npc.spawn.requested":
		var npc_id = step.parameters.get("npc_id", "")
		var spawn_room_id = step.parameters.get("spawn_room_id", "")
		var persist = step.parameters.get("persist", true)
		
		if npc_id == "":
			return
		
		# Resolve spawn position
		var spawn_position: Vector2
		if step.parameters.has("room_id") and step.parameters.has("local_tile"):
			spawn_position = _resolve_room_position(
				step.parameters.get("room_id"),
				step.parameters.get("local_tile")
			)
		else:
			spawn_position = step.parameters.get("spawn_position", Vector2.ZERO)
		
		var visit = NPCVisitState.NPCVisit.new()
		visit.npc_id = npc_id
		visit.spawn_room = spawn_room_id
		visit.spawn_position = spawn_position
		
		var npc_spawner = await _wait_for_npc_spawner()
		if not npc_spawner:
			push_error("CutsceneController: Cannot spawn NPC '%s' - NPCSpawner not available" % npc_id)
			return
		
		var spawned_npc = npc_spawner.spawn_npc(npc_id, visit)
		
		if spawned_npc and is_instance_valid(spawned_npc):
			if spawn_position != Vector2.ZERO:
				spawned_npc.global_position = spawn_position
			
			if persist:
				spawned_npc.set_meta("cutscene_spawned", true)
				spawned_npc.set_meta("persist", true)
	else:
		Signals.publish(signal_name, payload)

# ============================================================================
# POSITION RESOLUTION HELPER
# ============================================================================

const TILE_SIZE: int = 48

func _resolve_room_position(room_id: String, local_tile: Vector2i) -> Vector2:
	"""Convert room-relative tile coordinates to world position"""
	var room = EstateMap.get_room(room_id)
	if not room:
		push_error("CutsceneController: Room '%s' not found" % room_id)
		return Vector2.ZERO
	
	var global_tile = Vector2i(
		room.tile_rect.position.x + local_tile.x,
		room.tile_rect.position.y + local_tile.y
	)
	
	# Use tilemap if available
	var tilemap = get_tree().get_first_node_in_group("tilemap")
	if tilemap and tilemap is TileMap:
		return tilemap.map_to_local(global_tile)
	
	# Fallback
	return Vector2(
		global_tile.x * TILE_SIZE + TILE_SIZE / 2.0,
		global_tile.y * TILE_SIZE + TILE_SIZE / 2.0
	)
