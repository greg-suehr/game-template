extends CanvasLayer

## UI component for displaying dialogue
## Shows character portraits, dialogue text, and choices
##
## Connects to DialogueManager signals to update display

@onready var dialogue_panel = $DialoguePanel
@onready var portrait = $DialoguePanel/MarginContainer/HBoxContainer/Portrait
@onready var speaker_label = $DialoguePanel/MarginContainer/HBoxContainer/ContentBox/SpeakerName
@onready var dialogue_label = $DialoguePanel/MarginContainer/HBoxContainer/ContentBox/DialogueText
@onready var continue_indicator = $DialoguePanel/MarginContainer/HBoxContainer/ContentBox/ContinueIndicator
@onready var choices_container = $DialoguePanel/MarginContainer/HBoxContainer/ContentBox/ChoicesContainer

# Portrait textures cache
var portraits: Dictionary = {}

# Typewriter effect settings
var typewriter_enabled: bool = true
var typewriter_speed: float = 0.03  # seconds per character
var typewriter_timer: float = 0.0
var target_text: String = ""
var current_text_index: int = 0
var is_typing: bool = false

func _ready():
	# Initially hidden
	visible = false
	dialogue_panel.visible = false
	process_mode = Node.PROCESS_MODE_ALWAYS
	
	# Load portraits
	_load_portraits()
	
	# TODO: route through SignalBus?
	DialogueManager.dialogue_started.connect(_on_dialogue_started)
	DialogueManager.dialogue_line_changed.connect(_on_line_changed)
	DialogueManager.dialogue_choice_presented.connect(_on_choices_presented)
	DialogueManager.dialogue_ended.connect(_on_dialogue_ended)

func _process(delta):
	if is_typing:
		_update_typewriter(delta)
		
func _apply_panel_style():
	var style = StyleBoxFlat.new()
	style.bg_color = Color(0.15, 0.12, 0.1, 0.95)  # Dark warm background
	style.border_width_left = 2
	style.border_width_top = 2
	style.border_width_right = 2
	style.border_width_bottom = 2
	style.border_color = Color(0.5, 0.4, 0.3, 0.9)  # Warm brownish border
	style.corner_radius_top_left = 6
	style.corner_radius_top_right = 6
	style.corner_radius_bottom_left = 6
	style.corner_radius_bottom_right = 6
	style.content_margin_left = 16
	style.content_margin_right = 16
	style.content_margin_top = 12
	style.content_margin_bottom = 12
	dialogue_panel.add_theme_stylebox_override("panel", style)

func _load_portraits():
	"""Load all character portraits into cache"""
	var portrait_files = {
		"player": "res://assets/portraits/Player (256).png",
		"narrator": "res://assets/portraits/Narrator (256).png",
	}
	
	for npc_name in portrait_files:
		var path = portrait_files[npc_name]
		if ResourceLoader.exists(path):
			portraits[npc_name] = load(path)
		else:
			push_warning("Portrait not found for " + npc_name + " at " + path)

func _on_dialogue_started(_dialogue_data: DialogueDefinition, _npc_name: String):
	"""Show dialogue UI when dialogue starts"""
	dialogue_panel.visible = true
	visible = true

func _on_line_changed(line: Dictionary):
	"""Update UI when dialogue line changes"""
	# Update speaker name
	speaker_label.text = line.speaker_name
	
	# Update portrait
	_set_portrait(line.speaker_name, line.portrait_path)
	
	# Update dialogue text
	if typewriter_enabled:
		_start_typewriter(line.text)
	else:
		dialogue_label.text = line.text
	
	# Clear choices
	_clear_choices()
	
	# Show/hide continue indicator based on whether there are choices
	continue_indicator.visible = (line.choices.size() == 0)

func _set_portrait(speaker_name: String, custom_path: String = ""):
	"""Set the character portrait"""
	# Try cached portraits first
	if portraits.has(speaker_name):
		portrait.texture = portraits[speaker_name]
		return
	
	# Try custom path
	if custom_path != "" and ResourceLoader.exists(custom_path):
		var texture = load(custom_path)
		if texture:
			portrait.texture = texture
			return
	
	# Default: clear portrait
	portrait.texture = null

func _start_typewriter(text: String):
	"""Start typewriter effect for dialogue text"""
	target_text = text
	current_text_index = 0
	typewriter_timer = 0.0
	is_typing = true
	dialogue_label.text = ""

func _update_typewriter(delta: float):
	"""Update typewriter effect"""
	typewriter_timer += delta
	
	while typewriter_timer >= typewriter_speed and current_text_index < target_text.length():
		dialogue_label.text += target_text[current_text_index]
		current_text_index += 1
		typewriter_timer -= typewriter_speed
	
	if current_text_index >= target_text.length():
		is_typing = false
		dialogue_label.text = target_text

func _on_choices_presented(choices: Array):
	"""Display dialogue choices as buttons"""
	_clear_choices()
	continue_indicator.visible = false
	
	# Wait for typewriter to finish before showing choices
	if is_typing:
		await get_tree().create_timer(0.5).timeout
	
	for i in range(choices.size()):
		var choice = choices[i]
		var button = Button.new()
		button.text = choice.text
		button.pressed.connect(_on_choice_selected.bind(i))

		# TODO: Apply AdminPanel-consistent styling
		button.add_theme_font_size_override("font_size", 16)
		button.add_theme_color_override("font_color", Color(1.0, 0.95, 0.85))
		button.add_theme_color_override("font_hover_color", Color(1.0, 1.0, 0.9))

		var btn_style = StyleBoxFlat.new()
		btn_style.bg_color = Color(0.25, 0.2, 0.18, 0.9)
		btn_style.border_color = Color(0.6, 0.5, 0.4)
		btn_style.set_border_width_all(1)
		btn_style.set_corner_radius_all(4)
		btn_style.content_margin_left = 12
		btn_style.content_margin_right = 12
		btn_style.content_margin_top = 8
		btn_style.content_margin_bottom = 8
		button.add_theme_stylebox_override("normal", btn_style)
		button.add_theme_font_size_override("font_size", 14)
		
		choices_container.add_child(button)

func _on_choice_selected(choice_index: int):
	"""Handle choice button press"""
	DialogueManager.select_choice(choice_index)

func _on_dialogue_ended():
	"""Hide UI when dialogue ends"""
	visible = false
	dialogue_panel.visible = false
		
	_clear_choices()
	is_typing = false

func _clear_choices():
	"""Remove all choice buttons"""
	for child in choices_container.get_children():
		child.queue_free()

func _input(event):
	# Skip typewriter on input
	if is_typing and event.is_action_pressed("ui_accept"):
		dialogue_label.text = target_text
		current_text_index = target_text.length()
		is_typing = false
		get_viewport().set_input_as_handled()

# ============================================================================
# PUBLIC API
# ============================================================================

func set_typewriter_enabled(enabled: bool):
	"""Enable/disable typewriter effect"""
	typewriter_enabled = enabled

func set_typewriter_speed(speed: float):
	"""Set typewriter speed (seconds per character)"""
	typewriter_speed = speed
