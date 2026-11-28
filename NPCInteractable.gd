extends Area2D
class_name NPCInteractable

## Component that makes an NPC interactable for dialogue
## Add this as a child of any NPC sprite that should have dialogue
##
## Usage:
##   1. Add NPCInteractable node as child of NPC CharacterBody2D
##   2. Add CollisionShape2D to NPCInteractable
##   3. Set npc_name and dialogue_resource in inspector
##   4. Player can interact when in range

@export var npc_name: String = "NPC"
@export var dialogue_resource: DialogueDefinition = null
@export var show_interaction_prompt: bool = true
@export var interaction_key: String = "ui_accept"

signal player_nearby(is_nearby: bool)
signal dialogue_initiated()

var player_in_range: bool = false
var interaction_prompt_visible: bool = false

func _ready():
	add_to_group("npc")
	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)
	
	# Set up collision detection
	monitoring = true
	monitorable = true

func _process(_delta):
	# Check for interaction input when player is nearby
	if player_in_range and Input.is_action_just_pressed(interaction_key):
		start_dialogue()

func _on_body_entered(body):
	"""Detect when player enters interaction range"""
	if body.is_in_group("player"):
		player_in_range = true
		player_nearby.emit(true)
		
		if show_interaction_prompt:
			_show_interaction_prompt()

func _on_body_exited(body):
	"""Detect when player exits interaction range"""
	if body.is_in_group("player"):
		player_in_range = false
		player_nearby.emit(false)
		
		if show_interaction_prompt:
			_hide_interaction_prompt()

func start_dialogue():
	"""Initiate dialogue with this NPC"""
	if not dialogue_resource:
		push_warning("No dialogue resource set for NPC: " + npc_name)
		return
	
	if not player_in_range:
		return
	
	var npc_id = ""
	if get_parent().has_meta("npc_id"):
		npc_id = get_parent().get_meta("npc_id")
	
	# Start the dialogue
	DialogueManager.start_dialogue(dialogue_resource, npc_name)
	dialogue_initiated.emit()
	
	Signals.publish("npc.interacted", {
		"npc_id": npc_id,
		"npc_name": npc_name,
		"dialogue_id": dialogue_resource.dialogue_id if dialogue_resource else ""
	})
	
	# Hide interaction prompt during dialogue
	if show_interaction_prompt:
		_hide_interaction_prompt()

func set_dialogue(new_dialogue: DialogueDefinition):
	"""Change the dialogue resource dynamically"""
	#print("Setting dialogue resource for...", npc_name)
	dialogue_resource = new_dialogue
	#print(dialogue_resource)

func _show_interaction_prompt():
	"""Show visual indicator that player can interact"""
	# TODO: Implement visual prompt
	# Could create a Label or Sprite above NPC
	# For now, just emit signal
	interaction_prompt_visible = true
	Signals.publish("npc.interaction.available", {
		"npc_name": npc_name,
		"position": get_parent().global_position if get_parent() else global_position
	})

func _hide_interaction_prompt():
	"""Hide interaction prompt"""
	interaction_prompt_visible = false
	Signals.publish("npc.interaction.unavailable", {
		"npc_name": npc_name
	})

# ============================================================================
# CONDITIONAL DIALOGUE
# ============================================================================

func set_dialogue_conditional(quest_id: String, quest_complete_dialogue: DialogueDefinition, default_dialogue: DialogueDefinition):
	"""Set dialogue based on quest completion"""
	# Check quest state
	if QuestSystem.is_quest_complete(quest_id):
		dialogue_resource = quest_complete_dialogue
	else:
		dialogue_resource = default_dialogue

func update_dialogue_by_relationship(relationship_thresholds: Dictionary):
	"""
	Update dialogue based on relationship level
	relationship_thresholds format:
	{
		0: dialogue_resource_low,
		50: dialogue_resource_medium,
		75: dialogue_resource_high
	}
	"""
	# Get current relationship level (if system exists)
	var relationship_level = 0
	# TODO: Get from RelationshipManager if implemented
	
	# Find appropriate dialogue
	var sorted_thresholds = relationship_thresholds.keys()
	sorted_thresholds.sort()
	
	for threshold in sorted_thresholds:
		if relationship_level >= threshold:
			dialogue_resource = relationship_thresholds[threshold]
