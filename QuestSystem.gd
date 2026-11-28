# res://Autoload/QuestSystem.gd
extends Node

## Quest System - Manages quest progression, objectives, and rewards
## Coordinates with RelationshipSystem for unlocks and affinity changes
## Listens to game events to trigger and progress quests automatically

@onready var quest_state = QuestState
@onready var signals: SignalBus = Signals

# ============================================================================
# QUEST LIFECYCLE
# ============================================================================

func _ready():
	# Subscribe to game events that can trigger/progress quests
	_setup_signal_subscriptions()
	
	#print("QuestSystem: Ready")

func _setup_signal_subscriptions():
	"""Subscribe to all signals that quests might listen to"""
	# Day progression
	Signals.subscribe("game.day.started", _on_day_started, self)
	Signals.subscribe("game.day.ended", _on_day_ended, self)
	
	# Collection/Library events
	Signals.subscribe("collection.book.added", _on_book_added, self)
	Signals.subscribe("collection.quality.updated", _on_quality_updated, self)
	
	# Estate exploration
	Signals.subscribe("estate.room.unlocked", _on_room_unlocked, self)
	Signals.subscribe("estate.room.cleared", _on_room_cleared, self)
	
	# Inventory events
	Signals.subscribe("inventory.item.added", _on_item_acquired, self)
	Signals.subscribe("inventory.item.used", _on_item_used, self)
	
	# Relationship events (from RelationshipSystem)
	Signals.subscribe("relationship.tier.changed", _on_relationship_tier_changed, self)
	Signals.subscribe("dialogue.completed", _on_dialogue_completed, self)
	
	# Staff/Visitor events
	Signals.subscribe("staff.hired", _on_staff_hired, self)
	Signals.subscribe("vat.scores.updated", _on_visitor_metrics_updated, self)

func start_quest(quest_id: String) -> bool:
	"""Attempt to start a quest"""
	var quest = quest_state.get_quest(quest_id)
	if not quest:
		push_warning("QuestSystem: Unknown quest '%s'" % quest_id)
		return false
	
	# Check if quest can be started
	var player_data = _get_player_data()
	var relationship_data = _get_relationship_data()
	
	if not quest.can_start(player_data, relationship_data):
		print("QuestSystem: Cannot start quest '%s' - prerequisites not met" % quest_id)
		return false
	
	# Update quest status
	quest_state.update_quest_status(quest_id, QuestDefinition.QuestStatus.ACTIVE)
	
	# Record activation day and expiration
	var progress_data = quest_state.get_quest_progress_data(quest_id)
	var current_day = GameManager.current_day if GameManager else 0
	progress_data["activated_day"] = current_day
	
	if quest.expires_after_days > 0:
		progress_data["expiration_day"] = current_day + quest.expires_after_days
	
	# Add to NPC's active quests if applicable
	if quest.quest_giver_npc != "":
		RelationshipState.add_active_quest(quest.quest_giver_npc, quest_id)
	
	# Emit signal
	Signals.publish("quest.started", {
		"quest_id": quest_id,
		"quest": quest
	})
	
	# Trigger start dialogue if defined
	if quest.start_dialogue_id != "":
		_trigger_dialogue(quest.start_dialogue_id, quest.quest_giver_npc)
	
	print("QuestSystem: Started quest '%s'" % quest.display_name)
	return true

func complete_quest(quest_id: String) -> bool:
	"""Complete a quest and grant rewards"""
	var quest = quest_state.get_quest(quest_id)
	if not quest or not quest_state.is_quest_active(quest_id):
		return false
	
	# Check if all objectives are completed
	if not _check_quest_completion(quest):
		print("QuestSystem: Cannot complete '%s' - objectives incomplete" % quest.display_name)
		return false
	
	# Update status
	quest_state.update_quest_status(quest_id, QuestDefinition.QuestStatus.COMPLETED)
	
	# Update completion counter
	var progress_data = quest_state.get_quest_progress_data(quest_id)
	progress_data["times_completed"] += 1
	
	# Grant rewards
	_grant_quest_rewards(quest)
	
	# Update NPC relationships
	if quest.quest_giver_npc != "":
		RelationshipState.complete_quest_for_npc(quest.quest_giver_npc, quest_id)
	
	# Apply relationship changes
	for npc_id in quest.relationship_changes:
		var affinity_delta = quest.relationship_changes[npc_id]
		RelationshipSystem.add_affinity(npc_id, affinity_delta, "quest_complete")
	
	# Unlock follow-up quests
	for unlocked_quest_id in quest.unlocks_quests:
		unlock_quest(unlocked_quest_id)
	
	# Unlock rooms
	for room_id in quest.unlocks_rooms:
		_unlock_room(room_id)
	
	# Emit signal
	Signals.publish("quest.completed", {
		"quest_id": quest_id,
		"quest": quest
	})
	
	# Trigger completion dialogue if defined
	if quest.completion_dialogue_id != "":
		_trigger_dialogue(quest.completion_dialogue_id, quest.quest_giver_npc)
	
	print("QuestSystem: Completed quest '%s'" % quest.display_name)
	
	# Handle repeatable quests
	if quest.is_repeatable:
		_reset_quest_for_repeat(quest_id)
	
	return true

func fail_quest(quest_id: String) -> bool:
	"""Fail a quest"""
	var quest = quest_state.get_quest(quest_id)
	if not quest or not quest_state.is_quest_active(quest_id):
		return false
	
	if not quest.can_fail:
		return false
	
	# Update status
	quest_state.update_quest_status(quest_id, QuestDefinition.QuestStatus.FAILED)
	
	# Update NPC relationships (optional penalty)
	if quest.quest_giver_npc != "":
		RelationshipState.complete_quest_for_npc(quest.quest_giver_npc, quest_id)
		# Small relationship penalty for failing quest
		RelationshipSystem.add_affinity(quest.quest_giver_npc, -5, "quest_failed")
	
	# Emit signal
	Signals.publish("quest.failed", {
		"quest_id": quest_id,
		"quest": quest
	})
	
	# Trigger failure dialogue if defined
	if quest.failure_dialogue_id != "":
		_trigger_dialogue(quest.failure_dialogue_id, quest.quest_giver_npc)
	
	print("QuestSystem: Failed quest '%s'" % quest.display_name)
	return true

func abandon_quest(quest_id: String) -> bool:
	"""Player abandons an active quest"""
	var quest = quest_state.get_quest(quest_id)
	if not quest or not quest_state.is_quest_active(quest_id):
		return false
	
	# Move back to available
	quest_state.update_quest_status(quest_id, QuestDefinition.QuestStatus.AVAILABLE)
	
	# Reset progress
	_reset_quest_progress(quest_id)
	
	# Update NPC
	if quest.quest_giver_npc != "":
		RelationshipState.complete_quest_for_npc(quest.quest_giver_npc, quest_id)
	
	Signals.publish("quest.abandoned", {
		"quest_id": quest_id,
		"quest": quest
	})
	
	print("QuestSystem: Abandoned quest '%s'" % quest.display_name)
	return true

func unlock_quest(quest_id: String):
	"""Make a quest available"""
	var quest = quest_state.get_quest(quest_id)
	if not quest:
		return
	
	# Only unlock if currently locked
	if quest_state.get_quest_progress_data(quest_id).get("status") != QuestDefinition.QuestStatus.LOCKED:
		return
	
	quest_state.update_quest_status(quest_id, QuestDefinition.QuestStatus.AVAILABLE)
	
	Signals.publish("quest.unlocked", {
		"quest_id": quest_id,
		"quest": quest
	})
	
	print("QuestSystem: Unlocked quest '%s'" % quest.display_name)

# ============================================================================
# OBJECTIVE TRACKING
# ============================================================================

func update_objective(quest_id: String, objective_id: String, value: int):
	"""Update an objective's progress value"""
	var quest = quest_state.get_quest(quest_id)
	if not quest or not quest_state.is_quest_active(quest_id):
		return
	
	# Find objective
	var objective: QuestDefinition.QuestObjective = null
	for obj in quest.objectives:
		if obj.objective_id == objective_id:
			objective = obj
			break
	
	if not objective:
		return
	
	# Update progress
	var old_value = objective.current_value
	objective.current_value = min(value, objective.target_value)
	quest_state.update_objective_progress(quest_id, objective_id, objective.current_value)
	
	# Check if objective just completed
	if old_value < objective.target_value and objective.current_value >= objective.target_value:
		_on_objective_completed(quest, objective)
	
	# Check if quest is now complete
	if _check_quest_completion(quest):
		complete_quest(quest_id)

func increment_objective(quest_id: String, objective_id: String, amount: int = 1):
	"""Increment an objective's progress"""
	var current = quest_state.get_objective_progress(quest_id, objective_id)
	update_objective(quest_id, objective_id, current + amount)

func track_automatic_objectives():
	"""Check all active quests for automatic objective tracking"""
	var active_quests = quest_state.get_active_quests()
	
	for quest in active_quests:
		for objective in quest.objectives:
			if objective.track_signal == "":
				continue
			
			# Objective listens for specific signal, handled by event callbacks
			pass

# ============================================================================
# BRANCHING CHOICES
# ============================================================================

func make_quest_choice(quest_id: String, choice_id: String) -> bool:
	"""Player makes a choice in a branching quest"""
	var quest = quest_state.get_quest(quest_id)
	if not quest or not quest.has_choices:
		return false
	
	# Find choice
	var choice: QuestDefinition.QuestChoice = null
	for c in quest.choices:
		if c.choice_id == choice_id:
			choice = c
			break
	
	if not choice:
		return false
	
	# Check if player can make this choice
	var player_data = _get_player_data()
	var relationship_data = _get_relationship_data()
	
	if not choice.can_choose(player_data, relationship_data):
		print("QuestSystem: Cannot choose '%s' - requirements not met" % choice.choice_text)
		return false
	
	# Record choice
	quest_state.record_quest_choice(quest_id, choice_id)
	
	# Apply relationship effects
	for npc_id in choice.relationship_effects:
		var affinity_delta = choice.relationship_effects[npc_id]
		RelationshipSystem.add_affinity(npc_id, affinity_delta, "quest_choice")
	
	# Unlock content
	for content_id in choice.unlocks_content:
		if content_id.begins_with("quest:"):
			unlock_quest(content_id.substr(6))
		elif content_id.begins_with("room:"):
			_unlock_room(content_id.substr(5))
	
	# Block content
	for content_id in choice.blocks_content:
		if content_id.begins_with("quest:"):
			_block_quest(content_id.substr(6))
	
	# Apply custom rewards
	_grant_custom_rewards(choice.custom_rewards)
	
	Signals.publish("quest.choice.made", {
		"quest_id": quest_id,
		"choice_id": choice_id,
		"choice": choice
	})
	
	print("QuestSystem: Made choice '%s' in quest '%s'" % [choice.choice_text, quest.display_name])
	return true

# ============================================================================
# EVENT HANDLERS
# ============================================================================

func _on_day_started(payload: Dictionary):
	"""Handle day progression"""
	var current_day = payload.get("day", 0)
	
	# Check for auto-trigger quests
	_check_auto_triggers(current_day)
	
	# Check for expired quests
	_check_quest_expirations(current_day)
	
	# Check prerequisite-based quest unlocks
	_check_quest_unlocks()

func _on_day_ended(_payload: Dictionary):
	"""Handle end of day"""
	pass

func _on_book_added(payload: Dictionary):
	"""Track book acquisition for quests"""
	var _book = payload.get("book")
	_progress_objectives_by_signal("collection.book.added", payload)

func _on_quality_updated(payload: Dictionary):
	"""Track collection quality milestones"""
	_progress_objectives_by_signal("collection.quality.updated", payload)

func _on_room_unlocked(payload: Dictionary):
	"""Track room unlocks"""
	var room_id = payload.get("room_id", "")
	_progress_objectives_by_signal("estate.room.unlocked", payload)
	
	# Check if any objectives track this specific room
	for quest in quest_state.get_active_quests():
		for objective in quest.objectives:
			if objective.track_room == room_id:
				increment_objective(quest.quest_id, objective.objective_id)

func _on_room_cleared(payload: Dictionary):
	"""Track room clearing"""
	var _room_id = payload.get("room_id", "")
	_progress_objectives_by_signal("estate.room.cleared", payload)

func _on_item_acquired(payload: Dictionary):
	"""Track item acquisition"""
	var item_id = payload.get("item_id", "")
	_progress_objectives_by_signal("inventory.item.added", payload)
	
	# Check collection objectives
	for quest in quest_state.get_active_quests():
		for objective in quest.objectives:
			if objective.track_item == item_id:
				increment_objective(quest.quest_id, objective.objective_id, payload.get("quantity", 1))

func _on_item_used(payload: Dictionary):
	"""Track item usage for quests"""
	_progress_objectives_by_signal("inventory.item.used", payload)

func _on_relationship_tier_changed(payload: Dictionary):
	"""Handle relationship tier changes"""
	var npc_id = payload.get("npc_id", "")
	var new_tier = payload.get("new_tier", 0)
	
	# Check if any quests are unlocked by this tier change
	_check_relationship_quest_unlocks(npc_id, new_tier)

func _on_dialogue_completed(payload: Dictionary):
	"""Track dialogue completion"""
	_progress_objectives_by_signal("dialogue.completed", payload)

func _on_staff_hired(payload: Dictionary):
	"""Track staff hiring"""
	_progress_objectives_by_signal("staff.hired", payload)

func _on_visitor_metrics_updated(payload: Dictionary):
	"""Track visitor/prestige milestones"""
	_progress_objectives_by_signal("vat.scores.updated", payload)

# ============================================================================
# INTERNAL HELPERS
# ============================================================================

func _check_quest_completion(quest: QuestDefinition) -> bool:
	"""Check if all required objectives are complete"""
	for objective in quest.objectives:
		if not objective.is_optional and not objective.is_completed():
			return false
	return true

func _on_objective_completed(quest: QuestDefinition, objective: QuestDefinition.QuestObjective):
	"""Handle objective completion"""
	Signals.publish("quest.objective.completed", {
		"quest_id": quest.quest_id,
		"objective_id": objective.objective_id,
		"objective": objective
	})
	
	print("QuestSystem: Completed objective '%s' in quest '%s'" % [
		objective.description, quest.display_name
	])

func _grant_quest_rewards(quest: QuestDefinition):
	"""Grant all quest rewards"""
	# Funds
	if quest.reward_funds > 0 and GameManager:
		GameManager.library_data["funds"] += quest.reward_funds
	
	# Prestige
	if quest.reward_prestige > 0 and GameManager:
		GameManager.library_data["prestige"] = GameManager.library_data.get("prestige", 0) + quest.reward_prestige
	
	# Items
	for item_id in quest.reward_items:
		InventoryState.add_item(item_id, 1)
	
	# Books (add to collection)
	for book_id in quest.reward_books:
		# Would need BookCatalog to look up book by ID
		pass
	
	print("QuestSystem: Granted rewards for '%s'" % quest.display_name)

func _grant_custom_rewards(rewards: Dictionary):
	"""Grant custom rewards from quest choices"""
	if rewards.has("funds") and GameManager:
		GameManager.library_data["funds"] += rewards["funds"]
	
	if rewards.has("prestige") and GameManager:
		GameManager.library_data["prestige"] = GameManager.library_data.get("prestige", 0) + rewards["prestige"]
	
	if rewards.has("items"):
		for item_id in rewards["items"]:
			InventoryState.add_item(item_id, 1)

func _check_auto_triggers(current_day: int):
	"""Check for quests that should auto-trigger"""
	for quest_id in quest_state.locked_quests + quest_state.available_quests:
		var quest = quest_state.get_quest(quest_id)
		if not quest:
			continue
		
		# Check day-based trigger
		if quest.auto_trigger_on_day == current_day:
			unlock_quest(quest_id)
			if quest.auto_trigger_on_day == current_day:
				start_quest(quest_id)

func _check_quest_expirations(current_day: int):
	"""Check for expired quests"""
	for quest_id in quest_state.active_quests:
		var quest = quest_state.get_quest(quest_id)
		if quest and quest.has_expired(current_day):
			fail_quest(quest_id)

func _check_quest_unlocks():
	"""Check if any locked quests should be unlocked"""
	var player_data = _get_player_data()
	var relationship_data = _get_relationship_data()
	
	for quest_id in quest_state.locked_quests:
		var quest = quest_state.get_quest(quest_id)
		if quest and quest.can_start(player_data, relationship_data):
			unlock_quest(quest_id)

func _check_relationship_quest_unlocks(npc_id: String, tier: int):
	"""Check if relationship tier unlocks any quests"""
	for quest_id in quest_state.locked_quests:
		var quest = quest_state.get_quest(quest_id)
		if not quest or quest.quest_giver_npc != npc_id:
			continue
		
		if quest.required_relationship_level.has(npc_id):
			var required_tier = quest.required_relationship_level[npc_id]
			if tier >= required_tier:
				unlock_quest(quest_id)

func _progress_objectives_by_signal(signal_name: String, payload: Dictionary):
	"""Progress objectives that track a specific signal"""
	for quest in quest_state.get_active_quests():
		for objective in quest.objectives:
			if objective.track_signal != signal_name:
				continue
			
			# Check if payload matches conditions
			var matches = true
			for key in objective.track_conditions:
				if not payload.has(key) or payload[key] != objective.track_conditions[key]:
					matches = false
					break
			
			if matches:
				increment_objective(quest.quest_id, objective.objective_id)

func _reset_quest_progress(quest_id: String):
	"""Reset quest progress for repeating"""
	var quest = quest_state.get_quest(quest_id)
	if not quest:
		return
	
	var progress_data = quest_state.get_quest_progress_data(quest_id)
	progress_data["objective_progress"] = {}
	progress_data["current_stage"] = 0
	progress_data["chosen_path"] = ""
	
	for objective in quest.objectives:
		objective.current_value = 0
		quest_state.update_objective_progress(quest_id, objective.objective_id, 0)

func _reset_quest_for_repeat(quest_id: String):
	"""Prepare quest for repeating"""
	_reset_quest_progress(quest_id)
	quest_state.update_quest_status(quest_id, QuestDefinition.QuestStatus.AVAILABLE)

func _block_quest(quest_id: String):
	"""Permanently block a quest"""
	quest_state.update_quest_status(quest_id, QuestDefinition.QuestStatus.FAILED)

func _unlock_room(room_id: String):
	"""Unlock a room (signal to estate system)"""
	Signals.publish("quest.room.unlock_requested", {
		"room_id": room_id
	})

func _trigger_dialogue(dialogue_id: String, npc_id: String):
	"""Request dialogue to be shown"""
	Signals.publish("dialogue.requested", {
		"dialogue_id": dialogue_id,
		"npc_id": npc_id
	})

func _get_player_data() -> Dictionary:
	"""Gather player data for quest checks"""
	if not GameManager:
		return {}
	
	return {
		"current_day": GameManager.current_day,
		"completed_quests": quest_state.completed_quests,
		"active_quests": quest_state.active_quests,
		"inventory": InventoryState.owned_items if InventoryState else {}
	}

func _get_relationship_data() -> Dictionary:
	"""Gather relationship data for quest checks"""
	var data = {}
	for npc_id in RelationshipState.active_npcs:
		var rel = RelationshipState.get_relationship(npc_id)
		if rel:
			data[npc_id] = {
				"level": rel.current_affinity,
				"tier": rel.get_current_tier()
			}
	return data
