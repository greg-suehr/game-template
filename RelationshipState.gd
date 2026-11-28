# res://Autoload/RelationshipState.gd
extends Node

## Central storage for all NPC relationship runtime state
## Loaded at startup, serialized for save/load

# ============================================================================
# RELATIONSHIP STORAGE
# ============================================================================

# Relationship catalog: npc_id -> RelationshipDefinition
var relationship_catalog: Dictionary = {}

# Active NPCs available for interaction
var active_npcs: Array[String] = []

# Quick lookups
var npcs_by_role: Dictionary = {}  # role -> Array[npc_id]
var pending_visits: Dictionary = {}  # npc_id -> scheduled_day

# ============================================================================
# INITIALIZATION
# ============================================================================

func _ready():
	load_relationship_catalog()
	initialize_relationships()

func load_relationship_catalog():
	"""Load all RelationshipDefinition resources from Resources/Relationships/"""
	var relationship_files = _get_files_in_directory("res://Resources/Relationships/")
	
	for file_path in relationship_files:
		if file_path.ends_with(".tres"):
			var rel_def = load(file_path) as RelationshipDefinition
			if rel_def and rel_def.npc_id != "":
				relationship_catalog[rel_def.npc_id] = rel_def
				active_npcs.append(rel_def.npc_id)
				
				# Organize by role
				if not npcs_by_role.has(rel_def.npc_role):
					npcs_by_role[rel_def.npc_role] = []
				npcs_by_role[rel_def.npc_role].append(rel_def.npc_id)
	
	#print("RelationshipState: Loaded %d NPC relationships" % relationship_catalog.size())

func initialize_relationships():
	"""Set up initial relationship states"""
	for npc_id in relationship_catalog:
		var rel_def = relationship_catalog[npc_id]
		rel_def.current_tier = rel_def.get_current_tier()
		
		# Schedule initial visits
		if rel_def.visit_frequency > 0:
			pending_visits[npc_id] = rel_def.visit_frequency

func register_relationship(rel_def: RelationshipDefinition):
	"""Dynamically add an NPC relationship"""
	relationship_catalog[rel_def.npc_id] = rel_def
	active_npcs.append(rel_def.npc_id)
	
	if not npcs_by_role.has(rel_def.npc_role):
		npcs_by_role[rel_def.npc_role] = []
	npcs_by_role[rel_def.npc_role].append(rel_def.npc_id)
	
	#print("RelationshipState: Registered relationship with '%s'" % rel_def.npc_name)

# ============================================================================
# RELATIONSHIP QUERIES
# ============================================================================

func get_relationship(npc_id: String) -> RelationshipDefinition:
	"""Get relationship definition for NPC"""
	return relationship_catalog.get(npc_id, null)

func get_npc_name(npc_id: String) -> String:
	"""Get relationship definition for NPC"""
	var rel = get_relationship(npc_id)
	return rel.npc_name if rel else ""
	
func get_affinity(npc_id: String) -> int:
	"""Get current affinity level with NPC"""
	var rel = get_relationship(npc_id)
	return rel.current_affinity if rel else 0

func get_relationship_tier(npc_id: String) -> RelationshipDefinition.RelationshipTier:
	"""Get current relationship tier with NPC"""
	var rel = get_relationship(npc_id)
	return rel.get_current_tier() if rel else RelationshipDefinition.RelationshipTier.STRANGER

func get_all_relationships() -> Array[RelationshipDefinition]:
	"""Get all NPC relationships"""
	var relationships: Array[RelationshipDefinition] = []
	for npc_id in active_npcs:
		var rel = get_relationship(npc_id)
		if rel:
			relationships.append(rel)
	return relationships

func get_npcs_by_role(role: String) -> Array[RelationshipDefinition]:
	"""Get all NPCs with a specific role"""
	var npcs: Array[RelationshipDefinition] = []
	if npcs_by_role.has(role):
		for npc_id in npcs_by_role[role]:
			var rel = get_relationship(npc_id)
			if rel:
				npcs.append(rel)
	return npcs

func get_npcs_available_today(_current_day: int) -> Array[RelationshipDefinition]:
	"""Get NPCs that can be interacted with today"""
	var available: Array[RelationshipDefinition] = []
	for npc_id in active_npcs:
		var rel = get_relationship(npc_id)
		if rel and rel.can_interact_today():
			available.append(rel)
	return available

func get_npcs_visiting_today(_current_day: int) -> Array[RelationshipDefinition]:
	"""Get NPCs scheduled to visit today"""
	var visiting: Array[RelationshipDefinition] = []
	for npc_id in active_npcs:
		var rel = get_relationship(npc_id)
		if rel and rel.should_visit_today():
			visiting.append(rel)
	return visiting

func has_unlocked_quest(npc_id: String, quest_id: String) -> bool:
	"""Check if NPC has unlocked a specific quest"""
	var rel = get_relationship(npc_id)
	if not rel:
		return false
	return quest_id in rel.unlocked_quests

func get_unlocked_quests_for_npc(npc_id: String) -> Array[String]:
	"""Get all quests unlocked by this NPC"""
	var rel = get_relationship(npc_id)
	return rel.unlocked_quests if rel else []

func get_next_tier_threshold(npc_id: String) -> int:
	"""Get affinity required for next relationship tier"""
	var rel = get_relationship(npc_id)
	if not rel:
		return -1
	
	var current_tier = rel.get_current_tier()
	if current_tier >= RelationshipDefinition.RelationshipTier.CONFIDANT:
		return -1  # Max tier reached
	
	var next_tier_index = current_tier + 1
	if next_tier_index < rel.tier_thresholds.size():
		return rel.tier_thresholds[next_tier_index]
	
	return -1

# ============================================================================
# STATE MODIFICATIONS
# ============================================================================

func add_affinity(npc_id: String, amount: int, _reason: String = "") -> bool:
	"""Add affinity to relationship, returns true if tier changed"""
	var rel = get_relationship(npc_id)
	if not rel:
		return false
	
	var tier_changed = rel.add_affinity(amount)
	
	if tier_changed:
		var new_tier = rel.get_current_tier()
		rel.current_tier = new_tier
		rel.unlock_tier_content(new_tier)
		
		print("RelationshipState: %s reached tier %d" % [rel.npc_name, new_tier])
	
	return tier_changed

func record_dialogue(npc_id: String, dialogue_id: String, current_day: int):
	"""Record that a dialogue was seen"""
	var rel = get_relationship(npc_id)
	if not rel:
		return
	
	if not dialogue_id in rel.dialogue_history:
		rel.dialogue_history.append(dialogue_id)
	
	rel.last_dialogue_day = current_day

func record_visit(npc_id: String, current_day: int):
	"""Record that NPC visited"""
	var rel = get_relationship(npc_id)
	if not rel:
		return
	
	rel.last_visit_day = current_day
	
	# Schedule next visit
	if rel.visit_frequency > 0:
		pending_visits[npc_id] = current_day + rel.visit_frequency

func give_gift(npc_id: String, item_id: String) -> int:
	"""Give gift to NPC, returns affinity gained"""
	var rel = get_relationship(npc_id)
	if not rel or not rel.can_gift:
		return 0
	
	var affinity_gain = rel.get_affinity_for_gift(item_id)
	add_affinity(npc_id, affinity_gain, "gift")
	
	return affinity_gain

func unlock_quest_for_npc(npc_id: String, quest_id: String):
	"""Mark a quest as unlocked by this NPC"""
	var rel = get_relationship(npc_id)
	if not rel:
		return
	
	if not quest_id in rel.unlocked_quests:
		rel.unlocked_quests.append(quest_id)
		print("RelationshipState: Unlocked quest '%s' from %s" % [quest_id, rel.npc_name])

func add_active_quest(npc_id: String, quest_id: String):
	"""Add quest to NPC's active quest list"""
	var rel = get_relationship(npc_id)
	if not rel:
		return
	
	if not quest_id in rel.active_quests:
		rel.active_quests.append(quest_id)

func complete_quest_for_npc(npc_id: String, quest_id: String):
	"""Mark a quest as completed for this NPC"""
	var rel = get_relationship(npc_id)
	if not rel:
		return
	
	rel.active_quests.erase(quest_id)
	
	# Apply quest-specific affinity modifier
	if rel.quest_affinity_modifiers.has(quest_id):
		var modifier = rel.quest_affinity_modifiers[quest_id]
		add_affinity(npc_id, modifier, "quest_complete")

func record_relationship_event(npc_id: String, event_id: String):
	"""Record a special relationship event"""
	var rel = get_relationship(npc_id)
	if not rel:
		return
	
	if not event_id in rel.relationship_events_seen:
		rel.relationship_events_seen.append(event_id)

# ============================================================================
# SATISFACTION TRACKING
# ============================================================================

func update_satisfaction_scores():
	"""Update all NPCs' satisfaction with current library state"""
	for npc_id in active_npcs:
		var rel = get_relationship(npc_id)
		if not rel:
			continue
		
		var satisfaction = rel.calculate_satisfaction_score()
		
		# Optional: Apply small affinity changes based on satisfaction
		# This creates organic relationship changes based on player strategy
		if satisfaction > 0.8:
			# Very satisfied, small bonus
			add_affinity(npc_id, 1, "high_satisfaction")
		elif satisfaction < 0.3:
			# Dissatisfied, small penalty
			add_affinity(npc_id, -1, "low_satisfaction")

# ============================================================================
# DECAY SYSTEM (Optional)
# ============================================================================

func apply_weekly_decay(current_day: int):
	"""Apply relationship decay for neglected NPCs"""
	for npc_id in active_npcs:
		var rel = get_relationship(npc_id)
		if not rel or rel.affinity_decay_per_week == 0:
			continue
		
		# Check if NPC has been ignored
		var days_since_interaction = current_day - rel.last_dialogue_day
		if days_since_interaction >= 7:
			add_affinity(npc_id, rel.affinity_decay_per_week, "decay")

# ============================================================================
# PERSISTENCE
# ============================================================================

func serialize() -> Dictionary:
	"""Serialize relationship state for saving"""
	var relationships_data = {}
	
	for npc_id in relationship_catalog:
		var rel = relationship_catalog[npc_id]
		relationships_data[npc_id] = rel.serialize()
	
	return {
		"relationships": relationships_data,
		"pending_visits": pending_visits
	}

func deserialize(data: Dictionary):
	"""Load relationship state from save data"""
	var relationships_data = data.get("relationships", {})
	
	for npc_id in relationships_data:
		if relationship_catalog.has(npc_id):
			relationship_catalog[npc_id].deserialize(relationships_data[npc_id])
	
	pending_visits = data.get("pending_visits", {})
	
	#print("RelationshipState: Loaded relationship data for %d NPCs" % relationships_data.size())

# ============================================================================
# UTILITIES
# ============================================================================

func _get_files_in_directory(path: String) -> Array[String]:
	"""Get all files in a directory"""
	var files: Array[String] = []
	var dir = DirAccess.open(path)
	
	if dir:
		dir.list_dir_begin()
		var file_name = dir.get_next()
		
		while file_name != "":
			if not dir.current_is_dir():
				files.append(path + file_name)
			file_name = dir.get_next()
		
		dir.list_dir_end()
	
	return files
