# res://Resources/Relationships/RelationshipDefinition.gd
extends Resource
class_name RelationshipDefinition

## Defines a relationship with an NPC character
## Tracks affinity levels, unlocked content, and dialogue history

# ============================================================================
# NPC IDENTITY
# ============================================================================

@export var npc_id: String = ""
@export var npc_name: String = ""
@export_multiline var npc_description: String = ""
@export var npc_role: String = ""  # e.g., "Executor", "Librarian", "Researcher"
@export var portrait_path: String = ""

# ============================================================================
# RELATIONSHIP LEVELS
# ============================================================================

enum RelationshipTier {
	STRANGER = 0,       # 0-19: Initial state
	ACQUAINTANCE = 1,   # 20-39: Basic trust
	FRIEND = 2,         # 40-59: Comfortable rapport
	CLOSE_FRIEND = 3,   # 60-79: Deep trust
	CONFIDANT = 4       # 80-100: Complete trust
}

@export var current_affinity: int = 0  # 0-100 scale
@export var tier_thresholds: Array[int] = [0, 20, 40, 60, 80]  # Tier boundaries

# ============================================================================
# INTERACTION SETTINGS
# ============================================================================

@export_group("Interaction")
@export var can_gift: bool = true
@export var preferred_gifts: Array[String] = []  # item_ids that increase affinity more
@export var disliked_gifts: Array[String] = []   # item_ids that decrease affinity

@export var visit_frequency: int = 3  # Days between automatic visits
@export var last_visit_day: int = 0
@export var visit_location: String = ""  # room_id where they appear

# Dialogue interaction cooldown
@export var dialogue_cooldown_days: int = 1
@export var last_dialogue_day: int = 0

# ============================================================================
# CONTENT UNLOCKS
# ============================================================================

@export_group("Unlocks")
# Content unlocked at each relationship tier
@export var tier_unlocks: Dictionary = {}  # tier -> Array[unlock_data]
# Example: {1: ["quest:margarets_concern"], 2: ["dialogue:deep_talk", "quest:family_history"]}

@export var unlocked_quests: Array = []
@export var unlocked_dialogues: Array = []
@export var unlocked_features: Array = []  # Special mechanics or areas

# ============================================================================
# AFFINITY MODIFIERS
# ============================================================================

@export_group("Affinity Changes")
# Base affinity changes for different actions
@export var affinity_per_dialogue: int = 2
@export var affinity_per_gift: int = 5
@export var affinity_per_preferred_gift: int = 10
@export var affinity_per_quest_complete: int = 15
@export var affinity_decay_per_week: int = -1  # Optional: relationship decay if ignored

# Quest-specific affinity modifiers
@export var quest_affinity_modifiers: Dictionary = {}  # quest_id -> affinity_change

# ============================================================================
# CHARACTER PERSONALITY & PREFERENCES
# ============================================================================

@export_group("Personality")
@export var personality_traits: Array[String] = []  # e.g., ["organized", "anxious", "loyal"]
@export var values: Array[String] = []  # What they care about: ["efficiency", "tradition", "community"]

# Library strategy preferences (affects their satisfaction with player choices)
@export var preferred_genres: Array[int] = []  # Book.Genre values
@export var preferred_strategy: String = ""  # "prestige", "volume", "community", "balance"
@export var satisfaction_modifiers: Dictionary = {}  # library_metric -> weight

# ============================================================================
# DIALOGUE STATE
# ============================================================================

@export_group("Dialogue")
@export var greeting_dialogues: Array = []  # Cycle through these
@export var tier_dialogues: Dictionary = {}  # tier -> Array[dialogue_ids]
@export var dialogue_history: Array = []  # dialogue_ids seen
@export var available_topics: Array = []  # Current conversation options

# ============================================================================
# RUNTIME STATE
# ============================================================================

var current_tier: RelationshipTier = RelationshipTier.STRANGER
var active_quests: Array = []  # quest_ids given by this NPC
var pending_events: Array = []  # Events waiting to trigger
var relationship_events_seen: Array = []  # Special moments witnessed

# ============================================================================
# METHODS
# ============================================================================

func get_current_tier() -> RelationshipTier:
	"""Calculate current relationship tier based on affinity"""
	for i in range(tier_thresholds.size() - 1, -1, -1):
		if current_affinity >= tier_thresholds[i]:
			return i as RelationshipTier
	return RelationshipTier.STRANGER

func add_affinity(amount: int) -> bool:
	"""Add affinity points and check for tier changes"""
	var old_tier = get_current_tier()
	current_affinity = clampi(current_affinity + amount, 0, 100)
	var new_tier = get_current_tier()
	
	# Return true if tier changed
	return new_tier != old_tier

func can_interact_today() -> bool:
	"""Check if NPC is available for dialogue today"""
	return GameManager.current_day > last_dialogue_day + dialogue_cooldown_days

func should_visit_today() -> bool:
	"""Check if NPC should make a visit today"""
	return GameManager.current_day >= last_visit_day + visit_frequency

func get_affinity_for_gift(item_id: String) -> int:
	"""Calculate affinity gain for a gift"""
	if item_id in disliked_gifts:
		return -5
	elif item_id in preferred_gifts:
		return affinity_per_preferred_gift
	else:
		return affinity_per_gift

func unlock_tier_content(tier: RelationshipTier):
	"""Unlock content for reaching a new tier"""
	if not tier_unlocks.has(tier):
		return
	
	var unlocks = tier_unlocks[tier]
	for unlock in unlocks:
		if unlock.begins_with("quest:"):
			var quest_id = unlock.substr(6)
			unlocked_quests.append(quest_id)
		elif unlock.begins_with("dialogue:"):
			var dialogue_id = unlock.substr(9)
			unlocked_dialogues.append(dialogue_id)
		elif unlock.begins_with("feature:"):
			var feature_id = unlock.substr(8)
			unlocked_features.append(feature_id)

func get_dialogue_for_tier(tier: RelationshipTier) -> Array:
	"""Get available dialogues for current tier"""
	if tier_dialogues.has(tier):
		return tier_dialogues[tier]
	return []

func get_next_greeting() -> String:
	"""Get next greeting dialogue (cycles through greetings)"""
	if greeting_dialogues.is_empty():
		return ""
	
	# Find unused greetings first
	for greeting in greeting_dialogues:
		if not greeting in dialogue_history:
			return greeting
	
	# All seen, cycle through
	return greeting_dialogues[randi() % greeting_dialogues.size()]

func calculate_satisfaction_score() -> float:
	"""Calculate NPC satisfaction with current library state (0.0 to 1.0)"""
	if satisfaction_modifiers.is_empty():
		return 0.5  # Neutral if no preferences defined
	
	var total_weight = 0.0
	var weighted_score = 0.0
	
	for metric in satisfaction_modifiers:
		var weight = satisfaction_modifiers[metric]
		var current_value = 0.00 # TODO: 
		var normalized_value = min(current_value / 100.0, 1.0)  # Normalize to 0-1
		
		weighted_score += normalized_value * weight
		total_weight += abs(weight)
	
	return weighted_score / total_weight if total_weight > 0 else 0.5

func get_relationship_status_text() -> String:
	"""Get human-readable relationship status"""
	var tier = get_current_tier()
	match tier:
		RelationshipTier.STRANGER:
			return "Stranger (%d/100)" % current_affinity
		RelationshipTier.ACQUAINTANCE:
			return "Acquaintance (%d/100)" % current_affinity
		RelationshipTier.FRIEND:
			return "Friend (%d/100)" % current_affinity
		RelationshipTier.CLOSE_FRIEND:
			return "Close Friend (%d/100)" % current_affinity
		RelationshipTier.CONFIDANT:
			return "Confidant (%d/100)" % current_affinity
		_:
			return "Unknown"

func serialize() -> Dictionary:
	"""Serialize for save system"""
	return {
		"npc_id": npc_id,
		"current_affinity": current_affinity,
		"last_visit_day": last_visit_day,
		"last_dialogue_day": last_dialogue_day,
		"unlocked_quests": unlocked_quests,
		"unlocked_dialogues": unlocked_dialogues,
		"unlocked_features": unlocked_features,
		"dialogue_history": dialogue_history,
		"active_quests": active_quests,
		"relationship_events_seen": relationship_events_seen
	}

func deserialize(data: Dictionary):
	"""Load from save data"""
	current_affinity = data.get("current_affinity", 0)
	last_visit_day = data.get("last_visit_day", 0)
	last_dialogue_day = data.get("last_dialogue_day", 0)
	unlocked_quests = data.get("unlocked_quests", [])
	unlocked_dialogues = data.get("unlocked_dialogues", [])
	unlocked_features = data.get("unlocked_features", [])
	dialogue_history = data.get("dialogue_history", [])
	active_quests = data.get("active_quests", [])
	relationship_events_seen = data.get("relationship_events_seen", [])
	current_tier = get_current_tier()
