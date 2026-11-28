# res://Autoload/QuestState.gd
extends Node

## Central storage for all quest runtime state
## Loaded at startup, serialized for save/load

# ============================================================================
# QUEST STORAGE
# ============================================================================

# Quest catalog: quest_id -> QuestDefinition
var quest_catalog: Dictionary = {}

# Active tracking
var locked_quests: Array= []
var available_quests: Array = []
var active_quests: Array = []
var completed_quests: Array = []
var failed_quests: Array = []

# Quest runtime state
var quest_progress: Dictionary = {}  # quest_id -> progress_data
var quest_choices_made: Dictionary = {}  # quest_id -> choice_id

# ============================================================================
# INITIALIZATION
# ============================================================================

func _ready():
	load_quest_catalog()
	initialize_quest_states()

func load_quest_catalog():
	"""Load all QuestDefinition resources from Resources/Quests/"""
	var quest_files = _get_files_in_directory("res://Resources/Quests/")
	var _tres_file_count = 0
	for file_path in quest_files:
		if file_path.ends_with(".tres"):
			_tres_file_count += 1
			var quest_def = load(file_path) as QuestDefinition
			if quest_def and quest_def.quest_id != "":
				quest_catalog[quest_def.quest_id] = quest_def
				locked_quests.append(quest_def.quest_id)
	
	#print("QuestState: Loaded %d/%d quest definitions" % [quest_catalog.size(), tres_file_count])

func initialize_quest_states():
	"""Set up initial quest states"""
	for quest_id in quest_catalog:
		var quest = quest_catalog[quest_id]
		quest_progress[quest_id] = {
			"status": QuestDefinition.QuestStatus.LOCKED,
			"activated_day": -1,
			"expiration_day": -1,
			"times_completed": 0,
			"current_stage": 0,
			"objective_progress": {},
			"stage_completion": [],
			"chosen_path": ""
		}
		
		# Initialize objective tracking
		for objective in quest.objectives:
			quest_progress[quest_id]["objective_progress"][objective.objective_id] = 0

func register_quest(quest_def: QuestDefinition):
	"""Dynamically add a quest to the catalog"""
	quest_catalog[quest_def.quest_id] = quest_def
	locked_quests.append(quest_def.quest_id)
	
	quest_progress[quest_def.quest_id] = {
		"status": QuestDefinition.QuestStatus.LOCKED,
		"activated_day": -1,
		"expiration_day": -1,
		"times_completed": 0,
		"current_stage": 0,
		"objective_progress": {},
		"stage_completion": [],
		"chosen_path": ""
	}
	
	#print("QuestState: Registered quest '%s'" % quest_def.quest_id)

# ============================================================================
# QUEST QUERIES
# ============================================================================

func get_quest(quest_id: String) -> QuestDefinition:
	"""Get quest definition"""
	return quest_catalog.get(quest_id, null)

func is_quest_active(quest_id: String) -> bool:
	"""Check if quest is currently active"""
	return quest_id in active_quests

func is_quest_completed(quest_id: String) -> bool:
	"""Check if quest has been completed"""
	return quest_id in completed_quests

func is_quest_available(quest_id: String) -> bool:
	"""Check if quest can be started"""
	return quest_id in available_quests

func get_active_quests() -> Array[QuestDefinition]:
	"""Get all active quest definitions"""
	var quests: Array[QuestDefinition] = []
	for quest_id in active_quests:
		var quest = get_quest(quest_id)
		if quest:
			quests.append(quest)
	return quests

func get_available_quests() -> Array[QuestDefinition]:
	"""Get all available quest definitions"""
	var quests: Array[QuestDefinition] = []
	for quest_id in available_quests:
		var quest = get_quest(quest_id)
		if quest:
			quests.append(quest)
	return quests

func get_completed_quests() -> Array[QuestDefinition]:
	"""Get all completed quest definitions"""
	var quests: Array[QuestDefinition] = []
	for quest_id in completed_quests:
		var quest = get_quest(quest_id)
		if quest:
			quests.append(quest)
	return quests

func get_quests_by_type(quest_type: QuestDefinition.QuestType) -> Array[QuestDefinition]:
	"""Get all quests of a specific type"""
	var quests: Array[QuestDefinition] = []
	for quest_id in quest_catalog:
		var quest = quest_catalog[quest_id]
		if quest.quest_type == quest_type:
			quests.append(quest)
	return quests

func get_quests_by_npc(npc_id: String) -> Array[QuestDefinition]:
	"""Get all quests given by a specific NPC"""
	var quests: Array[QuestDefinition] = []
	for quest_id in quest_catalog:
		var quest = quest_catalog[quest_id]
		if quest.quest_giver_npc == npc_id:
			quests.append(quest)
	return quests

func get_quest_progress_data(quest_id: String) -> Dictionary:
	"""Get runtime progress data for a quest"""
	return quest_progress.get(quest_id, {})

func get_objective_progress(quest_id: String, objective_id: String) -> int:
	"""Get current progress value for a specific objective"""
	var progress_data = quest_progress.get(quest_id, {})
	var objectives = progress_data.get("objective_progress", {})
	return objectives.get(objective_id, 0)

# ============================================================================
# STATE MODIFICATIONS
# ============================================================================

func update_quest_status(quest_id: String, new_status: QuestDefinition.QuestStatus):
	"""Update quest status and tracking arrays"""
	# Remove from old tracking array
	locked_quests.erase(quest_id)
	available_quests.erase(quest_id)
	active_quests.erase(quest_id)
	completed_quests.erase(quest_id)
	failed_quests.erase(quest_id)
	
	# Add to new tracking array
	match new_status:
		QuestDefinition.QuestStatus.LOCKED:
			locked_quests.append(quest_id)
		QuestDefinition.QuestStatus.AVAILABLE:
			available_quests.append(quest_id)
		QuestDefinition.QuestStatus.ACTIVE:
			active_quests.append(quest_id)
		QuestDefinition.QuestStatus.COMPLETED:
			completed_quests.append(quest_id)
		QuestDefinition.QuestStatus.FAILED:
			failed_quests.append(quest_id)
	
	# Update progress data
	if quest_progress.has(quest_id):
		quest_progress[quest_id]["status"] = new_status

func update_objective_progress(quest_id: String, objective_id: String, new_value: int):
	"""Set objective progress value"""
	if not quest_progress.has(quest_id):
		return
	
	var progress_data = quest_progress[quest_id]
	if not progress_data.has("objective_progress"):
		progress_data["objective_progress"] = {}
	
	progress_data["objective_progress"][objective_id] = new_value

func increment_objective_progress(quest_id: String, objective_id: String, amount: int = 1):
	"""Increment objective progress"""
	var current = get_objective_progress(quest_id, objective_id)
	update_objective_progress(quest_id, objective_id, current + amount)

func record_quest_choice(quest_id: String, choice_id: String):
	"""Record a branching choice made in a quest"""
	quest_choices_made[quest_id] = choice_id
	
	if quest_progress.has(quest_id):
		quest_progress[quest_id]["chosen_path"] = choice_id

func advance_quest_stage(quest_id: String):
	"""Move quest to next stage"""
	if not quest_progress.has(quest_id):
		return
	
	var progress_data = quest_progress[quest_id]
	progress_data["current_stage"] += 1

# ============================================================================
# PERSISTENCE
# ============================================================================

func serialize() -> Dictionary:
	"""Serialize quest state for saving"""
	return {
		"locked_quests": locked_quests,
		"available_quests": available_quests,
		"active_quests": active_quests,
		"completed_quests": completed_quests,
		"failed_quests": failed_quests,
		"quest_progress": quest_progress,
		"quest_choices_made": quest_choices_made
	}

func deserialize(data: Dictionary):
	"""Load quest state from save data"""
	locked_quests = data.get("locked_quests", [])
	available_quests = data.get("available_quests", [])
	active_quests = data.get("active_quests", [])
	completed_quests = data.get("completed_quests", [])
	failed_quests = data.get("failed_quests", [])
	quest_progress = data.get("quest_progress", {})
	quest_choices_made = data.get("quest_choices_made", {})
	
	#print("QuestState: Loaded quest data - %d active, %d completed" % [
	#	active_quests.size(), completed_quests.size()
	#])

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
