extends Node

## Manages dialogue state and coordination between NPCs and UI
#
## Usage:
##   DialogueManager.start_dialogue(dialogue_data, "Margaret")
##   DialogueManager.advance_dialogue()
##   DialogueManager.select_choice(0)

signal dialogue_started(dialogue_data: DialogueDefinition, npc_id: String)
signal dialogue_line_changed(line: Dictionary)
signal dialogue_choice_presented(choices: Array)
signal dialogue_ended()

var current_dialogue: DialogueDefinition = null
var current_line: Dictionary = {}
var current_line_index = 0
var is_dialogue_active: bool = false
var was_paused_before_dialogue: bool = false
var current_npc_id: String = ""
var current_npc_name: String = ""

var _last_dialogue_end_time: int = 0 # TODO: better than this

func _ready():
	# Subscribe to any relevant signals
	Signals.subscribe("dialogue.requested", _on_dialogue_requested, self)
	Signals.subscribe("dialogue.advance", _on_advance_requested, self)
	process_mode = Node.PROCESS_MODE_ALWAYS
	
func start_dialogue(dialogue_data: DialogueDefinition, npc_id: String = ""):
	"""Start a new dialogue conversation"""
	if is_dialogue_active:
		push_warning("Dialogue already active, ignoring new dialogue start")
		return
	
	if not dialogue_data:
		push_error("Cannot start dialogue: dialogue_data is null")
		return
		
	if Time.get_ticks_msec() - _last_dialogue_end_time < 150:
		return
	
	current_dialogue = dialogue_data
	current_line_index = 0
	current_npc_id   = npc_id
	current_npc_name = npc_id
	is_dialogue_active = true
	
	# Pause game and player movement
	was_paused_before_dialogue = get_tree().paused
	get_tree().paused = true
	_set_player_input_enabled(false)
	
	# Get the starting line
	current_line = dialogue_data.get_start_line()
	if current_line:
		dialogue_started.emit(dialogue_data, npc_id)
		show_line(current_line)
	else:
		push_error("No start line found in dialogue: " + dialogue_data.dialogue_id)
		end_dialogue()

func show_line(line: Dictionary):
	"""Display a specific dialogue line"""
	current_line = line
	
	# Process any triggers on this line
	# TODO: _process_triggers(line.triggers)
	
	# Emit to UI
	dialogue_line_changed.emit(line)
	
	# If there are choices, present them
	if line.choices.size() > 0:
		# Filter choices by availability
		var available_choices = []
		for choice in line.choices:
			#if choice.is_available():
			available_choices.append(choice)
		dialogue_choice_presented.emit(available_choices)

func advance_dialogue():
	"""Called when player presses continue (no choices)"""
	if not current_line:
		return
	
	if current_line.choices.size() > 0:
		# Wait for choice selection
		return
	
	if current_line.next_id == "" or current_line.next_id == "end":
		end_dialogue()
	else:
		var next_line = current_dialogue.get_line(current_line.next_id)
		if next_line:
			show_line(next_line)
		else:
			push_error("Next line not found: " + current_line.next_id)
			end_dialogue()

func select_choice(choice_index: int):
	"""Called when player selects a dialogue choice"""
	if not current_line or choice_index >= current_line.choices.size():
		return
	
	var choice = current_line.choices[choice_index]
	
	# Process choice triggers
	# TODO: _process_triggers(choice.triggers)
	
	if choice.next_id == "" or choice.next_id == "end":
		end_dialogue()
	else:
		var next_line = current_dialogue.get_line(choice.next_id)
		if next_line:
			show_line(next_line)
		else:
			push_error("Next line not found: " + choice.next_id)
			end_dialogue()

func end_dialogue():
	"""End the current dialogue"""
	if not is_dialogue_active:
		return
		
	if current_line.has("triggers") and current_line.triggers.size() > 0:
		# TODO: _process_triggers(current_line.triggers)
		pass
		
	is_dialogue_active = false
	_last_dialogue_end_time = Time.get_ticks_msec()
	
	var ended_npc_id   = current_npc_id
	var _ended_npc_name = current_npc_name
	var ended_dialogue_id = current_dialogue.dialogue_id if current_dialogue else ""
	
	current_dialogue = null
	current_line = {}
	current_line_index = 0
	current_npc_id   = ""
	current_npc_name = ""
	
	dialogue_ended.emit()
	
	# Re-enable game and player movement
	get_tree().paused = was_paused_before_dialogue
	_set_player_input_enabled(true)
	
	# Emit event for tracking
	Signals.publish("dialogue.completed", {
		"npc_id": ended_npc_id,
		"dialogue_id": ended_dialogue_id
	})

func _process_triggers(triggers: Array[String]):
	"""Process dialogue triggers like quest starts, events, etc."""
	for trigger in triggers:
		var parts = trigger.split(":")
		if parts.size() == 0:
			continue
			
		var trigger_type = parts[0]
		
		match trigger_type:
			"quest_start":
				if parts.size() > 1:
					var quest_id = parts[1]
					Signals.publish("quest.started", {"quest_id": quest_id})
					print("[DialogueManager] Triggered quest start: ", quest_id)
			
			"quest_complete":
				if parts.size() > 1:
					var quest_id = parts[1]
					Signals.publish("quest.completed", {"quest_id": quest_id})
					print("[DialogueManager] Triggered quest complete: ", quest_id)
			
			"event":
				if parts.size() > 1:
					var event_name = parts[1]
					Signals.publish("dialogue.event", {"event_name": event_name})
					print("[DialogueManager] Triggered event: ", event_name)
			
			"relationship":
				# Format: "relationship:margaret:+10" or "relationship:edmund:-5"
				if parts.size() >= 3:
					var npc_name = parts[1]
					var change = int(parts[2])
					# TODO: should RelationshipSystem listen to this signal
					#       and run add_affinity> 
					Signals.publish("relationship.changed", {
						"npc_name": npc_name,
						"change": change
					})
					print("[DialogueManager] Relationship change: ", npc_name, " ", change)

func _set_player_input_enabled(enabled: bool):
	"""Disable/enable player controller during dialogue"""
	var player = get_tree().get_first_node_in_group("player")
	if player:
		player.set_physics_process(enabled)

func _input(event):
	if not is_dialogue_active:
		return
	
	# Advance dialogue on spacebar or accept
	if event.is_action_pressed("ui_accept"):
		if current_line and current_line.choices.size() == 0:
			advance_dialogue()
			get_viewport().set_input_as_handled()

func _on_dialogue_requested(payload: Dictionary):
	var dialogue_id = payload.get("dialogue_id", "")
	var npc_id = payload.get("npc_id", "")
	var _cutscene_mode = payload.get("cutscene_mode", false)
	
	# Load dialogue resource
	var dialogue_path = "res://Resources/Dialogue/%s.tres" % dialogue_id
	if ResourceLoader.exists(dialogue_path):
		var dialogue_data = load(dialogue_path) as DialogueDefinition
		start_dialogue(dialogue_data, npc_id)
	else:
		push_warning("DialogueManager: Dialogue not found: %s" % dialogue_id)

func _on_advance_requested(_payload: Dictionary):
	"""Handle signal-based advance request"""
	advance_dialogue()

# ============================================================================
# UTILITY FUNCTIONS
# ============================================================================

func get_dialogue_state() -> Dictionary:
	"""Get current dialogue state for debugging"""
	return {
		"is_active": is_dialogue_active,
		"dialogue_id": current_dialogue.dialogue_id if current_dialogue else "",
		"current_line": current_line,
		"npc_name": current_npc_name
	}
