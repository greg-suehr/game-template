extends Resource
class_name DialogueDefinition

## Represents a complete dialogue conversation
## Contains multiple lines with branching paths and choices
##
## STRUCTURE:
## lines is a Dictionary where:
##   - Key: String (line_id like "start", "line_2", etc.)
##   - Value: Dictionary with keys:
##     - speaker_name: String
##     - text: String  
##     - portrait_path: String
##     - next_id: String (ID of next line if no choices)
##     - choices: Array of Dictionaries, each with:
##       - text: String
##       - next_id: String
##       - requirements: Dictionary (optional)
##       - triggers: Array[String] (optional)
##     - triggers: Array[String] (events to trigger)

@export var dialogue_id: String = ""
@export var lines: Dictionary = {}  # String -> Dictionary (line data)

## Helper classes for code convenience (not serialized)
## These create the dictionary structure expected by the system

class DialogueLine:
	var speaker_name: String = ""
	var portrait_path: String = ""
	var text: String = ""
	var choices: Array = []  # Array of DialogueChoice or Dictionary
	var next_id: String = ""
	var triggers: Array[String] = []
	
	func _init(p_speaker: String = "", p_text: String = "", p_portrait: String = ""):
		speaker_name = p_speaker
		text = p_text
		portrait_path = p_portrait
	
	func to_dict() -> Dictionary:
		"""Convert to dictionary for storage"""
		var choice_dicts = []
		for choice in choices:
			if choice is DialogueChoice:
				choice_dicts.append(choice.to_dict())
			else:
				choice_dicts.append(choice)
		
		return {
			"speaker_name": speaker_name,
			"portrait_path": portrait_path,
			"text": text,
			"choices": choice_dicts,
			"next_id": next_id,
			"triggers": triggers
		}

class DialogueChoice:
	var text: String = ""
	var next_id: String = ""
	var requirements: Dictionary = {}
	var triggers: Array[String] = []
	
	func _init(p_text: String = "", p_next: String = ""):
		text = p_text
		next_id = p_next
	
	func is_available() -> bool:
		"""Check if this choice is available based on requirements"""
		# TODO: Implement requirement checking via GameStateManager
		return true
	
	func to_dict() -> Dictionary:
		"""Convert to dictionary for storage"""
		return {
			"text": text,
			"next_id": next_id,
			"requirements": requirements,
			"triggers": triggers
		}

## Get a specific dialogue line by ID
## Returns a Dictionary with line data
func get_line(line_id: String) -> Dictionary:
	return lines.get(line_id, {})

## Get the starting line of the dialogue
func get_start_line() -> Dictionary:
	return get_line("start")

## Helper to add a line to the dialogue
## Returns the line Dictionary for further modification
func add_line(line_id: String, speaker: String, text: String, portrait: String = "") -> Dictionary:
	var line_dict = {
		"speaker_name": speaker,
		"text": text,
		"portrait_path": portrait,
		"next_id": "",
		"choices": [],
		"triggers": []
	}
	lines[line_id] = line_dict
	return line_dict

## Helper to add a choice to a specific line
func add_choice_to_line(line_id: String, choice_text: String, next_line_id: String, requirements: Dictionary = {}) -> Dictionary:
	var line = get_line(line_id)
	if line.is_empty():
		push_error("DialogueDefinition: Cannot add choice to non-existent line '%s'" % line_id)
		return {}
	
	var choice_dict = {
		"text": choice_text,
		"next_id": next_line_id,
		"requirements": requirements,
		"triggers": []
	}
	
	if not line.has("choices"):
		line["choices"] = []
	
	line["choices"].append(choice_dict)
	return choice_dict

## Add a trigger to a specific line
func add_trigger_to_line(line_id: String, trigger: String) -> void:
	var line = get_line(line_id)
	if line.is_empty():
		push_error("DialogueDefinition: Cannot add trigger to non-existent line '%s'" % line_id)
		return
	
	if not line.has("triggers"):
		line["triggers"] = []
	
	line["triggers"].append(trigger)

## Add a trigger to a specific choice on a line
func add_trigger_to_choice(line_id: String, choice_index: int, trigger: String) -> void:
	var line = get_line(line_id)
	if line.is_empty():
		push_error("DialogueDefinition: Cannot add trigger to non-existent line '%s'" % line_id)
		return
	
	if not line.has("choices") or choice_index >= line["choices"].size():
		push_error("DialogueDefinition: Invalid choice index %d for line '%s'" % [choice_index, line_id])
		return
	
	var choice = line["choices"][choice_index]
	if not choice.has("triggers"):
		choice["triggers"] = []
	
	choice["triggers"].append(trigger)

## Validate the dialogue structure
func validate() -> bool:
	if dialogue_id.is_empty():
		push_error("DialogueDefinition: dialogue_id is empty")
		return false
	
	if not lines.has("start"):
		push_error("DialogueDefinition: Missing 'start' line")
		return false
	
	# Check all next_id references are valid
	for line_id in lines.keys():
		var line = lines[line_id]
		
		# Check next_id
		if line.has("next_id") and not line["next_id"].is_empty():
			if line["next_id"] != "end" and not lines.has(line["next_id"]):
				push_warning("DialogueDefinition: Line '%s' references missing next_id '%s'" % [line_id, line["next_id"]])
		
		# Check choice next_ids
		if line.has("choices"):
			for choice in line["choices"]:
				if choice.has("next_id") and not choice["next_id"].is_empty():
					if choice["next_id"] != "end" and not lines.has(choice["next_id"]):
						push_warning("DialogueDefinition: Choice in line '%s' references missing next_id '%s'" % [line_id, choice["next_id"]])
	
	return true
