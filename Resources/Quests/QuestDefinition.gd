extends Resource
class_name QuestDefinition

## Data structure for quest content and progression logic
## Quests are stored as .tres resources for easy iteration

enum QuestType {
	MAIN,           # Core narrative progression
	CHARACTER,      # NPC relationship-building
	DISCOVERY,      # Exploration and lore
	OPERATIONAL,    # Library management milestones
	PRESTIGE,       # Special events and achievements
	SIDE            # Optional content
}

enum QuestStatus {
	LOCKED,         # Not yet available
	AVAILABLE,      # Can be started
	ACTIVE,         # Currently in progress
	COMPLETED,      # Successfully finished
	FAILED          # Failed or expired
}

# ============================================================================
# QUEST IDENTITY
# ============================================================================

@export var quest_id: String = ""
@export var display_name: String = ""
@export_multiline var description: String = ""
@export var quest_type: QuestType = QuestType.SIDE
@export var is_repeatable: bool = false
@export var can_fail: bool = false
@export var expires_after_days: int = -1  # -1 = never expires

# ============================================================================
# PREREQUISITES & TRIGGERS
# ============================================================================

@export_group("Prerequisites")
@export var required_day: int = 0
@export var required_quests: Array[String] = []  # quest_ids that must be completed
@export var blocked_by_quests: Array[String] = []  # quest_ids that prevent this quest
@export var required_relationship_level: Dictionary = {}  # npc_id -> min_level
@export var required_library_metrics: Dictionary = {}  # e.g., {"prestige": 50, "book_count": 100}
@export var required_rooms_cleared: Array[String] = []  # room_ids
@export var required_items: Array[String] = []  # item_ids player must own

# Automatic trigger (if empty, quest must be manually started)
@export var auto_trigger_on_day: int = -1  # -1 = manual start only
@export var auto_trigger_signal: String = ""  # e.g., "estate.room.cleared"
@export var auto_trigger_conditions: Dictionary = {}  # Conditions in signal payload

# ============================================================================
# OBJECTIVES & PROGRESSION
# ============================================================================

@export_group("Objectives")
@export var objectives: Array = []

# Quest stages (for multi-part quests)
@export var stages: Array = []
@export var current_stage_index: int = 0

# ============================================================================
# REWARDS
# ============================================================================

@export_group("Rewards")
@export var reward_funds: int = 0
@export var reward_prestige: int = 0
@export var reward_items: Array[String] = []  # item_ids to grant
@export var reward_books: Array[String] = []  # Special book_ids or catalog entries
@export var unlocks_rooms: Array[String] = []  # room_ids to unlock
@export var unlocks_quests: Array[String] = []  # quest_ids to make available
@export var relationship_changes: Dictionary = {}  # npc_id -> relationship_delta

# ============================================================================
# NARRATIVE CONTENT
# ============================================================================

@export_group("Dialogue")
@export var start_dialogue_id: String = ""  # Reference to DialogueDefinition
@export var progress_dialogues: Dictionary = {}  # stage_index -> dialogue_id
@export var completion_dialogue_id: String = ""
@export var failure_dialogue_id: String = ""

# Branching choices
@export var has_choices: bool = false
@export var choices: Array = []

# ============================================================================
# UI & PRESENTATION
# ============================================================================

@export_group("Presentation")
@export var icon_path: String = ""
@export var quest_giver_npc: String = ""  # NPC ID who gives the quest
@export var show_in_journal: bool = true
@export var show_markers: bool = true  # Show quest markers on map/NPCs
@export var completion_notification: String = ""  # Custom completion message

# ============================================================================
# RUNTIME STATE (not serialized in resource, managed by QuestState)
# ============================================================================

var status: QuestStatus = QuestStatus.LOCKED
var times_completed: int = 0
var activated_day: int = -1
var expiration_day: int = -1
var objective_progress: Dictionary = {}  # objective_id -> progress value
var stage_progress: Dictionary = {}  # stage_index -> completion status
var chosen_path: String = ""  # For branching quests

# ============================================================================
# VALIDATION & QUERIES
# ============================================================================

func can_start(player_data: Dictionary, relationship_data: Dictionary) -> bool:
	"""Check if quest can be started based on current game state"""
	if status != QuestStatus.AVAILABLE:
		return false
	
	# Check day requirement
	if required_day > player_data.get("current_day", 0):
		return false
	
	# Check quest prerequisites
	var completed_quests = player_data.get("completed_quests", [])
	for required_quest in required_quests:
		if not required_quest in completed_quests:
			return false
	
	# Check blocking quests
	var active_quests = player_data.get("active_quests", [])
	for blocking_quest in blocked_by_quests:
		if blocking_quest in active_quests:
			return false
	
	# Check relationship requirements
	for npc_id in required_relationship_level:
		var required_level = required_relationship_level[npc_id]
		var current_level = relationship_data.get(npc_id, {}).get("level", 0)
		if current_level < required_level:
			return false
	
	# Check library metrics
	for metric in required_library_metrics:
		var required_value = required_library_metrics[metric]
		var current_value = player_data.get(metric, 0)
		if current_value < required_value:
			return false
	
	return true

func get_progress_percentage() -> float:
	"""Calculate overall quest progress (0.0 to 1.0)"""
	if objectives.is_empty():
		return 0.0 if status != QuestStatus.COMPLETED else 1.0
	
	var total_objectives = objectives.size()
	var completed_objectives = 0
	
	for objective in objectives:
		if objective.is_completed():
			completed_objectives += 1
	
	return float(completed_objectives) / float(total_objectives)

func get_active_objectives() -> Array[QuestObjective]:
	"""Get objectives that are currently trackable"""
	var active: Array[QuestObjective] = []
	for objective in objectives:
		if objective.is_active() and not objective.is_completed():
			active.append(objective)
	return active

func get_next_stage() -> QuestStage:
	"""Get the next incomplete stage"""
	if stages.is_empty() or current_stage_index >= stages.size():
		return null
	return stages[current_stage_index]

func has_expired(current_day: int) -> bool:
	"""Check if quest has expired"""
	if expiration_day < 0:
		return false
	return current_day > expiration_day

# ============================================================================
# HELPER CLASSES
# ============================================================================

class QuestObjective extends Resource:
	"""Individual objective within a quest"""
	@export var objective_id: String = ""
	@export var description: String = ""
	@export var objective_type: String = "counter"  # counter, boolean, collection, exploration
	@export var target_value: int = 1
	@export var current_value: int = 0
	@export var is_optional: bool = false
	@export var is_hidden: bool = false  # Don't show until revealed
	
	# Tracking conditions
	@export var track_signal: String = ""  # Signal to listen for progress
	@export var track_conditions: Dictionary = {}  # Conditions in signal payload
	@export var track_item: String = ""  # Item to count
	@export var track_room: String = ""  # Room to visit/clear
	@export var track_npc: String = ""  # NPC to interact with
	
	func is_completed() -> bool:
		return current_value >= target_value
	
	func is_active() -> bool:
		return current_value < target_value and not is_hidden
	
	func increment_progress(amount: int = 1):
		current_value = min(current_value + amount, target_value)
	
	func get_progress_text() -> String:
		match objective_type:
			"counter":
				return "%d / %d" % [current_value, target_value]
			"boolean":
				return "Complete" if is_completed() else "Incomplete"
			"collection":
				return "%d / %d collected" % [current_value, target_value]
			"exploration":
				return "Visited" if is_completed() else "Not visited"
			_:
				return ""

class QuestStage extends Resource:
	"""Multi-stage quest progression"""
	@export var stage_id: String = ""
	@export var stage_name: String = ""
	@export_multiline var stage_description: String = ""
	@export var objectives: Array[QuestObjective] = []
	@export var dialogue_id: String = ""
	@export var is_completed: bool = false
	
	func check_completion() -> bool:
		for objective in objectives:
			if not objective.is_optional and not objective.is_completed():
				return false
		is_completed = true
		return true

class QuestChoice extends Resource:
	"""Branching choice in a quest"""
	@export var choice_id: String = ""
	@export var choice_text: String = ""
	@export_multiline var choice_description: String = ""
	@export var required_items: Array[String] = []
	@export var required_relationship: Dictionary = {}  # npc_id -> min_level
	@export var relationship_effects: Dictionary = {}  # npc_id -> delta
	@export var unlocks_content: Array[String] = []  # quest_ids, room_ids, etc.
	@export var blocks_content: Array[String] = []
	@export var custom_rewards: Dictionary = {}  # funds, prestige, items
	
	func can_choose(player_data: Dictionary, relationship_data: Dictionary) -> bool:
		# Check item requirements
		for item_id in required_items:
			if not player_data.get("inventory", {}).has(item_id):
				return false
		
		# Check relationship requirements
		for npc_id in required_relationship:
			var required_level = required_relationship[npc_id]
			var current_level = relationship_data.get(npc_id, {}).get("level", 0)
			if current_level < required_level:
				return false
		
		return true
