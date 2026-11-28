# res://Autoload/RelationshipSystem.gd
extends Node

## Relationship System - Manages NPC relationships and interactions
## Coordinates with QuestSystem for unlocks and progression
## Handles affinity changes, gifts, dialogues, and NPC visits

@onready var relationship_state = RelationshipState
@onready var signals: SignalBus = Signals

# ============================================================================
# RELATIONSHIP MANAGEMENT
# ============================================================================

func _ready():
	_setup_signal_subscriptions()
	#print("RelationshipSystem: Ready")

func _setup_signal_subscriptions():
	"""Subscribe to game events that affect relationships"""
	Signals.subscribe("game.day.started", _on_day_started, self)
	Signals.subscribe("game.cycle.complete", _on_cycle_complete, self)
	Signals.subscribe("quest.completed", _on_quest_completed, self)
	Signals.subscribe("inventory.item.added", _on_item_acquired, self)

func add_affinity(npc_id: String, amount: int, reason: String = "") -> bool:
	"""Add affinity to an NPC relationship"""
	var tier_changed = relationship_state.add_affinity(npc_id, amount, reason)
	
	# Emit signal for affinity change
	var rel = relationship_state.get_relationship(npc_id)
	if rel:
		Signals.publish("relationship.affinity.changed", {
			"npc_id": npc_id,
			"npc_name": rel.npc_name,
			"amount": amount,
			"new_affinity": rel.current_affinity,
			"reason": reason
		})
	
	# Handle tier change
	if tier_changed and rel:
		_on_tier_changed(npc_id, rel.get_current_tier())
	
	return tier_changed

func give_gift(npc_id: String, item_id: String) -> bool:
	"""Give a gift to an NPC"""
	var rel = relationship_state.get_relationship(npc_id)
	if not rel or not rel.can_gift:
		return false
	
	# Check if player has the item
	if not InventoryState.has_item(item_id):
		return false
	
	# Remove item from inventory
	if not InventoryState.remove_item(item_id, 1):
		return false
	
	# Give gift and get affinity
	var affinity_gain = relationship_state.give_gift(npc_id, item_id)
	
	# Emit signal
	Signals.publish("relationship.gift.given", {
		"npc_id": npc_id,
		"npc_name": rel.npc_name,
		"item_id": item_id,
		"affinity_gain": affinity_gain
	})
	
	print("RelationshipSystem: Gave gift to %s, gained %d affinity" % [rel.npc_name, affinity_gain])
	return true

func start_dialogue(npc_id: String, dialogue_id: String = "") -> bool:
	"""Start a dialogue with an NPC"""
	var rel = relationship_state.get_relationship(npc_id)
	if not rel:
		return false
	
	var current_day = GameManager.current_day if GameManager else 0
	
	# Check if can interact today
	if not rel.can_interact_today():
		print("RelationshipSystem: Cannot interact with %s today (cooldown)" % rel.npc_name)
		return false
	
	# Get dialogue ID if not specified
	if dialogue_id == "":
		dialogue_id = _get_next_dialogue_for_npc(npc_id)
	
	if dialogue_id == "":
		print("RelationshipSystem: No dialogue available for %s" % rel.npc_name)
		return false
	
	# Record dialogue interaction
	relationship_state.record_dialogue(npc_id, dialogue_id, current_day)
	
	# Add base affinity for talking
	add_affinity(npc_id, rel.affinity_per_dialogue, "dialogue")
	
	# Emit signal to show dialogue
	Signals.publish("dialogue.requested", {
		"npc_id": npc_id,
		"dialogue_id": dialogue_id,
		"npc_name": rel.npc_name
	})
	
	return true

func complete_dialogue(npc_id: String, dialogue_id: String):
	"""Mark a dialogue as completed"""
	var rel = relationship_state.get_relationship(npc_id)
	if not rel:
		return
	
	Signals.publish("dialogue.completed", {
		"npc_id": npc_id,
		"dialogue_id": dialogue_id
	})

func trigger_npc_visit(npc_id: String) -> bool:
	"""Trigger an NPC visit to the library"""
	var rel = relationship_state.get_relationship(npc_id)
	if not rel:
		return false
	
	var current_day = GameManager.current_day if GameManager else 0
	relationship_state.record_visit(npc_id, current_day)
	
	# Spawn NPC at their visit location
	Signals.publish("npc.visit.requested", {
		"npc_id": npc_id,
		"npc_name": rel.npc_name,
		"location": rel.visit_location
	})
	
	#print("RelationshipSystem: %s is visiting the library" % rel.npc_name)
	return true

# ============================================================================
# RELATIONSHIP QUERIES
# ============================================================================

func get_relationship_level(npc_id: String) -> int:
	"""Get current affinity level with NPC (0-100)"""
	return relationship_state.get_affinity(npc_id)

func get_relationship_tier(npc_id: String) -> RelationshipDefinition.RelationshipTier:
	"""Get current relationship tier"""
	return relationship_state.get_relationship_tier(npc_id)

func can_give_quest(npc_id: String, quest_id: String) -> bool:
	"""Check if NPC has unlocked a quest for the player"""
	return relationship_state.has_unlocked_quest(npc_id, quest_id)

func get_available_npcs_for_interaction() -> Array[RelationshipDefinition]:
	"""Get NPCs that can be interacted with today"""
	var current_day = GameManager.current_day if GameManager else 0
	return relationship_state.get_npcs_available_today(current_day)

func get_npc_satisfaction(npc_id: String) -> float:
	"""Get NPC's satisfaction with current library state"""
	var rel = relationship_state.get_relationship(npc_id)
	if not rel:
		return 0.5
	return rel.calculate_satisfaction_score()

# ============================================================================
# EVENT HANDLERS
# ============================================================================

func _on_day_started(payload: Dictionary):
	"""Handle daily relationship updates"""
	var current_day = payload.get("day", 0)
	
	# Check for scheduled NPC visits
	var visiting_npcs = relationship_state.get_npcs_visiting_today(current_day)
	for rel in visiting_npcs:
		trigger_npc_visit(rel.npc_id)
	
	# Update satisfaction scores based on library state
	relationship_state.update_satisfaction_scores()

func _on_cycle_complete(payload: Dictionary):
	"""Handle weekly relationship decay"""
	var current_day = payload.get("day", 0)
	
	# Apply weekly decay if it's been 7 days
	if current_day % 7 == 0:
		relationship_state.apply_weekly_decay(current_day)

func _on_quest_completed(payload: Dictionary):
	"""Handle quest completion for relationship changes"""
	var _quest_id = payload.get("quest_id", "")
	var quest = payload.get("quest")
	
	if not quest:
		return
	
	# Quest completion affinity is handled by QuestSystem
	# This is for additional relationship tracking
	pass

func _on_item_acquired(_payload: Dictionary):
	"""Check if acquired item unlocks relationship content"""
	# Future: Check if item unlocks special NPC interactions
	pass

func _on_tier_changed(npc_id: String, new_tier: RelationshipDefinition.RelationshipTier):
	"""Handle relationship tier advancement"""
	var rel = relationship_state.get_relationship(npc_id)
	if not rel:
		return
	
	# Unlock tier-specific content
	rel.unlock_tier_content(new_tier)
	
	# Unlock quests that are now available
	for quest_id in rel.unlocked_quests:
		if not QuestState.is_quest_active(quest_id) and not QuestState.is_quest_completed(quest_id):
			QuestSystem.unlock_quest(quest_id)
	
	# Emit signal
	Signals.publish("relationship.tier.changed", {
		"npc_id": npc_id,
		"npc_name": rel.npc_name,
		"new_tier": new_tier,
		"tier_name": _get_tier_name(new_tier)
	})
	
	print("RelationshipSystem: %s reached %s tier" % [rel.npc_name, _get_tier_name(new_tier)])

# ============================================================================
# INTERNAL HELPERS
# ============================================================================

func _get_next_dialogue_for_npc(npc_id: String) -> String:
	"""Determine next dialogue to show for NPC"""
	var rel = relationship_state.get_relationship(npc_id)
	if not rel:
		return ""
	
	# First check for tier-specific dialogues
	var current_tier = rel.get_current_tier()
	var tier_dialogues = rel.get_dialogue_for_tier(current_tier)
	
	for dialogue_id in tier_dialogues:
		if not dialogue_id in rel.dialogue_history:
			return dialogue_id
	
	# Fall back to greeting
	return rel.get_next_greeting()

func _get_tier_name(tier: RelationshipDefinition.RelationshipTier) -> String:
	"""Get readable tier name"""
	match tier:
		RelationshipDefinition.RelationshipTier.STRANGER:
			return "Stranger"
		RelationshipDefinition.RelationshipTier.ACQUAINTANCE:
			return "Acquaintance"
		RelationshipDefinition.RelationshipTier.FRIEND:
			return "Friend"
		RelationshipDefinition.RelationshipTier.CLOSE_FRIEND:
			return "Close Friend"
		RelationshipDefinition.RelationshipTier.CONFIDANT:
			return "Confidant"
		_:
			return "Unknown"

# ============================================================================
# CONVENIENCE METHODS
# ============================================================================

func get_all_npc_names() -> Array[String]:
	"""Get list of all NPC names"""
	var names: Array[String] = []
	for rel in relationship_state.get_all_relationships():
		names.append(rel.npc_name)
	return names

func get_npc_by_role(role: String) -> Array[RelationshipDefinition]:
	"""Get all NPCs with a specific role"""
	return relationship_state.get_npcs_by_role(role)

func is_npc_available_for_dialogue(npc_id: String) -> bool:
	"""Check if NPC can be talked to right now"""
	var rel = relationship_state.get_relationship(npc_id)
	if not rel:
		return false
	
	var _current_day = GameManager.current_day if GameManager else 0
	return rel.can_interact_today()

func get_relationship_summary(npc_id: String) -> Dictionary:
	"""Get comprehensive relationship data for UI display"""
	var rel = relationship_state.get_relationship(npc_id)
	if not rel:
		return {}
	
	return {
		"npc_id": npc_id,
		"npc_name": rel.npc_name,
		"npc_role": rel.npc_role,
		"description": rel.npc_description,
		"affinity": rel.current_affinity,
		"tier": rel.get_current_tier(),
		"tier_name": _get_tier_name(rel.get_current_tier()),
		"status_text": rel.get_relationship_status_text(),
		"next_tier_threshold": relationship_state.get_next_tier_threshold(npc_id),
		"can_interact": is_npc_available_for_dialogue(npc_id),
		"can_gift": rel.can_gift,
		"unlocked_quests": rel.unlocked_quests,
		"active_quests": rel.active_quests,
		"satisfaction": get_npc_satisfaction(npc_id)
	}
