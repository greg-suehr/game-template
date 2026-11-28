extends Node

## NPCVisitScheduler - Determines which NPCs should visit the library each day
## Coordinates between QuestSystem, RelationshipSystem, and NPCVisitState
## Handles both frequency-based transient visits and quest/event-driven persistent visits

# ============================================================================
# INITIALIZATION
# ============================================================================

func _ready():
	# Subscribe to relevant events
	Signals.subscribe("game.day.started", _on_day_started, self)
	Signals.subscribe("quest.started", _on_quest_started, self)
	Signals.subscribe("quest.completed", _on_quest_completed, self)
	Signals.subscribe("relationship.tier.changed", _on_tier_changed, self)
	
	#print("NPCVisitScheduler: Ready")

# ============================================================================
# DAILY SCHEDULING
# ============================================================================

func schedule_daily_visits():
	"""Called during admin phase to schedule NPC visits for the day"""
	var current_day = GameManager.current_day if GameManager else 0
	
	# 1. Process persistent visits (quest-driven, unfailable)
	_schedule_persistent_visits(current_day)
	
	# 2. Process frequency-based transient visits
	_schedule_transient_visits(current_day)
	
	# 3. Emit schedule ready signal
	var scheduled = NPCVisitState.get_all_active_visits()
	Signals.publish("npc.visits.scheduled", {
		"day": current_day,
		"visit_count": scheduled.size(),
		"visits": _summarize_visits(scheduled)
	})
	
	#print("NPCVisitScheduler: Scheduled %d NPC visits for day %d" % [scheduled.size(), current_day])

func _schedule_persistent_visits(current_day: int):
	"""Schedule visits triggered by active quests or events"""
	
	# Check for quest-triggered visits
	for quest in QuestState.get_active_quests():
		# Check if quest requires NPC interaction and triggers auto-visit
		if quest.quest_giver_npc != "" and _should_quest_trigger_visit(quest, current_day):
			_schedule_quest_visit(quest)
	
	# Check for auto-trigger quests that start today
	_check_auto_trigger_quests(current_day)

func _schedule_transient_visits(current_day: int):
	"""Schedule frequency-based NPC visits"""
	
	# First, decrement cooldowns and get NPCs ready to visit
	var cooldown_ready = NPCVisitState.decrement_cooldowns()
	
	for rel in RelationshipState.get_all_relationships():
		var npc_id = rel.npc_id
		
		# Skip if already scheduled (persistent visit takes priority)
		if NPCVisitState.is_visiting(npc_id):
			continue
		
		# Skip if on cooldown
		if NPCVisitState.is_on_cooldown(npc_id):
			continue
		
		# Check if NPC should visit based on frequency
		if _should_visit_by_frequency(rel, current_day, cooldown_ready):
			NPCVisitState.schedule_visit(npc_id, NPCVisitState.VisitType.TRANSIENT, "frequency")

func _should_visit_by_frequency(rel: RelationshipDefinition, _current_day: int, cooldown_ready: Array) -> bool:
	"""Determine if NPC should make a frequency-based visit"""
	# No frequency set means no automatic visits
		
	if rel.visit_frequency <= 0:
		return false
	
	# If just came off cooldown, visit today
	if rel.npc_id in cooldown_ready:
		return true
	
	# Check standard frequency condition
	return rel.should_visit_today()

# ============================================================================
# QUEST-DRIVEN VISITS
# ============================================================================

func _should_quest_trigger_visit(quest: QuestDefinition, _current_day: int) -> bool:
	"""Determine if quest should trigger NPC visit"""
	# Check for dialogue-related objectives
	for objective in quest.objectives:
		if objective.track_signal == "dialogue.completed":
			var conditions = objective.track_conditions
			if conditions.has("npc_id") and conditions["npc_id"] == quest.quest_giver_npc:
				# Quest requires dialogue with giver - they should visit
				if not objective.is_completed():
					return true
	
	# Check for progress dialogue at current stage
	var progress = QuestState.get_quest_progress_data(quest.quest_id)
	var current_stage = progress.get("current_stage", 0)
	if quest.progress_dialogues.has(current_stage):
		return true
	
	return false

func _schedule_quest_visit(quest: QuestDefinition):
	"""Schedule a persistent visit for quest NPC"""
	var npc_id = quest.quest_giver_npc
	var reason = "quest:%s" % quest.quest_id
	
	NPCVisitState.schedule_visit(npc_id, NPCVisitState.VisitType.PERSISTENT, reason)
	
	#print("NPCVisitScheduler: Scheduled persistent visit for %s (quest: %s)" % [npc_id, quest.quest_id])

func _check_auto_trigger_quests(current_day: int):
	"""Check for quests that auto-trigger today and schedule their NPC"""
	for quest_id in QuestState.locked_quests + QuestState.available_quests:
		var quest = QuestState.get_quest(quest_id)
		if not quest:
			continue
		
		# Check if quest auto-triggers today
		if quest.auto_trigger_on_day == current_day and quest.quest_giver_npc != "":
			# Check if quest has start dialogue
			if quest.start_dialogue_id != "":
				var reason = "quest_start:%s" % quest.quest_id
				NPCVisitState.schedule_visit(
					quest.quest_giver_npc, 
					NPCVisitState.VisitType.PERSISTENT, 
					reason
				)
				#print("NPCVisitScheduler: Scheduled visit for auto-trigger quest: %s" % quest.display_name)

# ============================================================================
# RELATIONSHIP-DRIVEN VISITS
# ============================================================================

func schedule_tier_unlock_visit(npc_id: String, tier: int):
	"""Schedule visit when player unlocks new relationship tier"""
	var rel = RelationshipState.get_relationship(npc_id)
	if not rel:
		return
	
	# Check if tier has special dialogue
	if rel.tier_dialogues.has(tier):
		var tier_dialogues = rel.tier_dialogues[tier] as Array
		# Check if any unseen dialogue exists
		for dialogue_id in tier_dialogues:
			if not dialogue_id in rel.dialogue_history:
				var reason = "tier_unlock:%d" % tier
				NPCVisitState.schedule_visit(npc_id, NPCVisitState.VisitType.PERSISTENT, reason)
				#print("NPCVisitScheduler: Scheduled tier unlock visit for %s (tier %d)" % [npc_id, tier])
				return

# ============================================================================
# VISIT RESOLUTION
# ============================================================================

func resolve_quest_visit(npc_id: String, quest_id: String):
	"""Called when quest dialogue is completed - may end persistent visit"""
	var reason = "quest:%s" % quest_id
	NPCVisitState.cancel_visit(npc_id, reason)

func resolve_tier_visit(npc_id: String, tier: int):
	"""Called when tier dialogue is completed - may end persistent visit"""
	var reason = "tier_unlock:%d" % tier
	NPCVisitState.cancel_visit(npc_id, reason)

func resolve_quest_start_visit(npc_id: String, quest_id: String):
	"""Called when quest start dialogue is completed"""
	var reason = "quest_start:%s" % quest_id
	NPCVisitState.cancel_visit(npc_id, reason)

# ============================================================================
# EVENT HANDLERS
# ============================================================================
func _on_day_started(_payload: Dictionary):
	"""Schedule visits at start of of the day"""
	schedule_daily_visits()

func _on_quest_started(payload: Dictionary):
	"""Handle new quest - may need to schedule NPC visit"""
	var _quest_id = payload.get("quest_id", "")
	var quest = payload.get("quest") as QuestDefinition
	
	if quest and quest.quest_giver_npc != "":
		# If quest has dialogue objectives, ensure NPC visits
		if _should_quest_trigger_visit(quest, GameManager.current_day if GameManager else 0):
			_schedule_quest_visit(quest)

func _on_quest_completed(payload: Dictionary):
	"""Handle quest completion - may resolve persistent visit"""
	var quest_id = payload.get("quest_id", "")
	var quest = payload.get("quest") as QuestDefinition
	
	if quest and quest.quest_giver_npc != "":
		resolve_quest_visit(quest.quest_giver_npc, quest_id)
		resolve_quest_start_visit(quest.quest_giver_npc, quest_id)

func _on_tier_changed(payload: Dictionary):
	"""Handle relationship tier change - may schedule celebration visit"""
	var npc_id = payload.get("npc_id", "")
	var new_tier = payload.get("new_tier", 0)
	
	if npc_id != "":
		schedule_tier_unlock_visit(npc_id, new_tier)

# ============================================================================
# UTILITY
# ============================================================================

func _summarize_visits(visits: Array[NPCVisitState.NPCVisit]) -> Array:
	"""Create summary of scheduled visits for signals/UI"""
	var summary = []
	for visit in visits:
		var rel = RelationshipState.get_relationship(visit.npc_id)
		summary.append({
			"npc_id": visit.npc_id,
			"npc_name": rel.npc_name if rel else visit.npc_id,
			"visit_type": "persistent" if visit.visit_type == NPCVisitState.VisitType.PERSISTENT else "transient",
			"reason": visit.trigger_reason,
			"room": visit.spawn_room
		})
	return summary

func get_scheduled_visits_for_ui() -> Array[Dictionary]:
	"""Get visit data formatted for UI display"""
	var visits: Array[Dictionary] = []
	
	for visit in NPCVisitState.get_all_active_visits():
		var rel = RelationshipState.get_relationship(visit.npc_id)
		if not rel:
			continue
		
		visits.append({
			"npc_id": visit.npc_id,
			"npc_name": rel.npc_name,
			"portrait_path": rel.portrait_path,
			"is_persistent": visit.visit_type == NPCVisitState.VisitType.PERSISTENT,
			"has_interacted": visit.has_interacted,
			"spawn_room": visit.spawn_room,
			"trigger_reason": visit.trigger_reason
		})
	
	return visits

func get_upcoming_visitors() -> Array[String]:
	"""Get list of NPCs that will visit today (for HUD indicator)"""
	var visitors: Array[String] = []
	for visit in NPCVisitState.get_all_active_visits():
		var rel = RelationshipState.get_relationship(visit.npc_id)
		if rel:
			visitors.append(rel.npc_name)
	return visitors

func has_uninteracted_visitors() -> bool:
	"""Check if there are visitors the player hasn't talked to yet"""
	for visit in NPCVisitState.get_all_active_visits():
		if not visit.has_interacted:
			return true
	return false
