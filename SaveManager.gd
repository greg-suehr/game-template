# res://Autoload/SaveManager.gd
extends Node

## SaveManager - Centralized save/load system for Library Science
## Manages save file creation, serialization, and loading
## Designed for extensibility as more State objects are added

# ============================================================================
# CONFIGURATION
# ============================================================================

const SAVE_DIR = "user://saves/"
const SAVE_EXTENSION = ".libsci"
const AUTOSAVE_SLOT = "autosave"
const MAX_MANUAL_SAVES = 20
const SAVE_VERSION = 1  # Increment when save format changes

# ============================================================================
# SIGNALS
# ============================================================================

signal save_completed(slot_name: String, success: bool)
signal load_completed(slot_name: String, success: bool)
signal save_list_updated(saves: Array)

# ============================================================================
# STATE
# ============================================================================

var _cached_save_list: Array = []
var _is_saving: bool = false
var _is_loading: bool = false

# ============================================================================
# INITIALIZATION
# ============================================================================

func _ready():
	_ensure_save_directory()
	refresh_save_list()
	
	# Subscribe to signals that trigger autosave
	Signals.subscribe("game.day.ended", _on_day_ended, self)
	
	#print("SaveManager: Ready - saves at %s" % SAVE_DIR)

func _ensure_save_directory():
	"""Create save directory if it doesn't exist"""
	var dir = DirAccess.open("user://")
	if dir and not dir.dir_exists("saves"):
		dir.make_dir("saves")

# ============================================================================
# SAVE OPERATIONS
# ============================================================================

func save_game(slot_name: String = "") -> bool:
	"""
	Save current game state to a slot.
	If slot_name is empty, creates a new timestamped save.
	Returns true on success.
	"""
	if _is_saving:
		push_warning("SaveManager: Save already in progress")
		return false
	
	_is_saving = true
	
	# Generate slot name if not provided
	if slot_name.is_empty():
		slot_name = _generate_save_name()
	
	var save_data = _collect_save_data()
	var success = _write_save_file(slot_name, save_data)
	
	_is_saving = false
	
	if success:
		refresh_save_list()
		Signals.publish("ui.notification", {
			"message": "Game saved: %s" % slot_name,
			"type": "success"
		})
	else:
		Signals.publish("ui.notification", {
			"message": "Failed to save game",
			"type": "error"
		})
	
	save_completed.emit(slot_name, success)
	return success

func autosave() -> bool:
	"""Perform an autosave"""
	return save_game(AUTOSAVE_SLOT)

func _collect_save_data() -> Dictionary:
	"""Gather all serializable state from game systems"""
	var save_data = {
		"version": SAVE_VERSION,
		"timestamp": Time.get_datetime_string_from_system(),
		"timestamp_unix": Time.get_unix_time_from_system(),
		
		# Core game state
		"game": {
			"current_day": GameManager.current_day if GameManager else 1,
			"current_state": GameManager.current_state if GameManager else 0,
			"library_data": GameManager.library_data.duplicate() if GameManager else {},
		},
		
		# State objects with serialize() methods
		"map": EstateMap.serialize() if EstateMap else {},
		"inventory": InventoryState.serialize() if InventoryState else {},
		"npc_visits": NPCVisitState.serialize() if NPCVisitState else {},
		"quests": QuestState.serialize() if QuestState else {},
		"relationships": RelationshipState.serialize() if RelationshipState else {},
		
		# Placeholder for future State objects
		# "estate": EstateState.serialize() if EstateState else {},
		# "library_collection": LibraryCollectionState.serialize() if LibraryCollectionState else {},
	}
	
	return save_data

func _write_save_file(slot_name: String, save_data: Dictionary) -> bool:
	"""Write save data to file"""
	var file_path = SAVE_DIR + slot_name + SAVE_EXTENSION
	
	var file = FileAccess.open(file_path, FileAccess.WRITE)
	if not file:
		push_error("SaveManager: Failed to open file for writing: %s" % file_path)
		return false
	
	# Convert to JSON and write
	var json_string = JSON.stringify(save_data, "\t")
	file.store_string(json_string)
	file.close()
	
	#print("SaveManager: Saved to %s" % file_path)
	return true

func _generate_save_name() -> String:
	"""Generate a unique save slot name"""
	var datetime = Time.get_datetime_dict_from_system()
	return "save_%04d%02d%02d_%02d%02d%02d" % [
		datetime.year,
		datetime.month,
		datetime.day,
		datetime.hour,
		datetime.minute,
		datetime.second
	]

# ============================================================================
# LOAD OPERATIONS
# ============================================================================

func load_game(slot_name: String) -> bool:
	"""
	Load game state from a save slot.
	Returns true on success.
	"""
	if _is_loading:
		push_warning("SaveManager: Load already in progress")
		return false
	
	_is_loading = true
	
	var save_data = _read_save_file(slot_name)
	if save_data.is_empty():
		_is_loading = false
		load_completed.emit(slot_name, false)
		return false
	
	var success = _apply_save_data(save_data)
	
	_is_loading = false
	
	if success:
		Signals.publish("ui.notification", {
			"message": "Game loaded: %s" % slot_name,
			"type": "success"
		})
		
		# Publish load complete signal for systems to refresh
		Signals.publish("game.loaded", {
			"slot_name": slot_name
		})
	else:
		Signals.publish("ui.notification", {
			"message": "Failed to load game",
			"type": "error"
		})
	
	load_completed.emit(slot_name, success)
	return success

func load_most_recent() -> bool:
	"""Load the most recently modified save file"""
	var saves = get_save_list()
	if saves.is_empty():
		return false
	
	# Saves are sorted by timestamp (newest first)
	return load_game(saves[0].slot_name)

func _read_save_file(slot_name: String) -> Dictionary:
	"""Read and parse save file"""
	var file_path = SAVE_DIR + slot_name + SAVE_EXTENSION
	
	if not FileAccess.file_exists(file_path):
		push_error("SaveManager: Save file not found: %s" % file_path)
		return {}
	
	var file = FileAccess.open(file_path, FileAccess.READ)
	if not file:
		push_error("SaveManager: Failed to open file for reading: %s" % file_path)
		return {}
	
	var json_string = file.get_as_text()
	file.close()
	
	var json = JSON.new()
	var parse_result = json.parse(json_string)
	if parse_result != OK:
		push_error("SaveManager: Failed to parse save file: %s" % json.get_error_message())
		return {}
	
	var data = json.get_data()
	if not data is Dictionary:
		push_error("SaveManager: Invalid save file format")
		return {}
	
	# Version check
	var version = data.get("version", 0)
	if version != SAVE_VERSION:
		push_warning("SaveManager: Save version mismatch (file: %d, current: %d)" % [version, SAVE_VERSION])
		# Future: implement migration logic here
	
	return data

func _apply_save_data(save_data: Dictionary) -> bool:
	"""Apply loaded save data to game systems"""
	
	var game_data = save_data.get("game", {})
	GameManager.current_day = game_data.get("current_day", 1)
	# Don't restore current_state directly - let game flow handle that
	var library_data = game_data.get("library_data", {})
	for key in library_data:
		GameManager.library_data[key] = library_data[key]
		
	EstateMap.deserialize(save_data.get("map", {}))
	InventoryState.deserialize(save_data.get("inventory", {}))
	NPCVisitState.deserialize(save_data.get("npc_visits", {}))
	QuestState.deserialize(save_data.get("quests", {}))
	RelationshipState.deserialize(save_data.get("relationships", {}))
	
	#print("SaveManager: Applied save data for Day %d" % game_data.get("current_day", 1))
	return true

# ============================================================================
# SAVE FILE MANAGEMENT
# ============================================================================

func get_save_list() -> Array:
	"""Get list of all save files, sorted by timestamp (newest first)"""
	return _cached_save_list.duplicate()

func refresh_save_list():
	"""Refresh the cached list of save files"""
	_cached_save_list.clear()
	
	var dir = DirAccess.open(SAVE_DIR)
	if not dir:
		save_list_updated.emit(_cached_save_list)
		return
	
	dir.list_dir_begin()
	var file_name = dir.get_next()
	
	while file_name != "":
		if file_name.ends_with(SAVE_EXTENSION):
			var save_info = _get_save_info(file_name.replace(SAVE_EXTENSION, ""))
			if not save_info.is_empty():
				_cached_save_list.append(save_info)
		file_name = dir.get_next()
	
	dir.list_dir_end()
	
	# Sort by timestamp (newest first)
	_cached_save_list.sort_custom(func(a, b): return a.timestamp_unix > b.timestamp_unix)
	
	save_list_updated.emit(_cached_save_list)

func _get_save_info(slot_name: String) -> Dictionary:
	"""Get metadata about a save file without fully loading it"""
	var file_path = SAVE_DIR + slot_name + SAVE_EXTENSION
	
	if not FileAccess.file_exists(file_path):
		return {}
	
	var file = FileAccess.open(file_path, FileAccess.READ)
	if not file:
		return {}
	
	var json_string = file.get_as_text()
	file.close()
	
	var json = JSON.new()
	if json.parse(json_string) != OK:
		return {}
	
	var data = json.get_data()
	if not data is Dictionary:
		return {}
	
	var game_data = data.get("game", {})
	
	return {
		"slot_name": slot_name,
		"timestamp": data.get("timestamp", "Unknown"),
		"timestamp_unix": data.get("timestamp_unix", 0),
		"day": game_data.get("current_day", 0),
		"is_autosave": slot_name == AUTOSAVE_SLOT,
		"version": data.get("version", 0)
	}

func delete_save(slot_name: String) -> bool:
	"""Delete a save file"""
	var file_path = SAVE_DIR + slot_name + SAVE_EXTENSION
	
	if not FileAccess.file_exists(file_path):
		return false
	
	var dir = DirAccess.open(SAVE_DIR)
	if not dir:
		return false
	
	var error = dir.remove(slot_name + SAVE_EXTENSION)
	if error == OK:
		refresh_save_list()
		#print("SaveManager: Deleted save %s" % slot_name)
		return true
	
	return false

func has_saves() -> bool:
	"""Check if any save files exist"""
	return not _cached_save_list.is_empty()

func has_autosave() -> bool:
	"""Check if autosave exists"""
	for save_info in _cached_save_list:
		if save_info.is_autosave:
			return true
	return false

# ============================================================================
# EVENT HANDLERS
# ============================================================================

func _on_day_ended(_payload: Dictionary = {}):
	"""Autosave at end of each day"""
	autosave()
