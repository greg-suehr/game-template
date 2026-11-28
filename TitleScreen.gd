extends Control

## TitleScreen - Main menu for Winds of Change
## Handles menu navigation, save/load UI, settings, and credits
## Supports both keyboard and mouse input

# ============================================================================
# CONFIGURATION
# ============================================================================

## Audio feedback
@export var confirm_sound: AudioStream
@export var back_sound: AudioStream
@export var select_sound: AudioStream

## Visual feedback
const HOVER_SCALE = 1.05
const NORMAL_SCALE = 1.0
const SCALE_TWEEN_DURATION = 0.15

## Parallax scrolling speeds for background layers
const PARALLAX_SPEEDS = [0.1, 0.2, 0.3, 0.4]  
const PARALLAX_DIRECTIONS = [1, 1, 1, 1]

# ============================================================================
# MENU STATES
# ============================================================================

enum MenuState {
	MAIN,
	LOAD_GAME,
	SETTINGS,
	CREDITS,
	CONFIRM_NEW_GAME,  # Shown if saves exist
}

# ============================================================================
# NODE REFERENCES
# ============================================================================

# Core containers
@onready var background_container: Control = $BackgroundContainer
@onready var parallax_layers: Array = []
@onready var title_label: Label = $TitleContainer/TitleLabel
@onready var menu_container: VBoxContainer = $MenuContainer

# Audio players
@onready var music_player: AudioStreamPlayer = $MusicPlayer
@onready var sfx_player: AudioStreamPlayer = $SFXPlayer

# Submenu containers (created dynamically or as children)
var main_menu_buttons: Array[Button] = []
var load_menu_panel: Control = null
var settings_panel: Control = null
var credits_panel: Control = null
var confirm_dialog: Control = null

# ============================================================================
# STATE
# ============================================================================

var current_state: MenuState = MenuState.MAIN
var selected_index: int = 0
var can_input: bool = true
var parallax_offset: float = 0.0

# Main menu items with their actions
var main_menu_items: Array = [
	{"text": "Continue", "action": "_on_continue_pressed", "requires_save": true},
	{"text": "New Game", "action": "_on_new_game_pressed"},
	{"text": "Load Game", "action": "_on_load_game_pressed"},
	{"text": "Settings", "action": "_on_settings_pressed"},
	{"text": "Credits", "action": "_on_credits_pressed"},
]

# ============================================================================
# INITIALIZATION
# ============================================================================

func _ready():
	theme = load("res://Themes/WoCTheme.tres")

	# Setup background parallax
	_setup_background()
	
	# Setup title
	_setup_title()
	
	# Setup main menu
	_setup_main_menu()
	
	# Setup submenus (hidden initially)
	_setup_load_menu()
	_setup_settings_panel()
	_setup_credits_panel()
	_setup_confirm_dialog()
	
	# Setup audio
	_setup_audio()
	
	# Initial focus
	_update_menu_selection()
	
	# Start music
	if music_player and music_player.stream:
		music_player.play()

func _setup_background():
	"""Setup parallax background layers"""
	if not background_container:
		background_container = Control.new()
		background_container.name = "BackgroundContainer"
		background_container.set_anchors_preset(Control.PRESET_FULL_RECT)
		add_child(background_container)
		move_child(background_container, 0)
	
	# Load parallax layer images
	for i in range(1, 5):  # title_screen_1.png through _4.png
		var texture_path = "res://assets/backgrounds/title_screen_%d.png" % i
		
		var layer_a = TextureRect.new()
		var layer_b = TextureRect.new()
		layer_a.name = "ParallaxLayerA%d" % i
		layer_a.set_anchors_preset(Control.PRESET_FULL_RECT)
		layer_a.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		layer_a.expand_mode = TextureRect.EXPAND_IGNORE_SIZE		
		layer_b.name = "ParallaxLayerB%d" % i
		layer_b.set_anchors_preset(Control.PRESET_FULL_RECT)
		layer_b.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		layer_b.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		
		# Try to load texture
		if ResourceLoader.exists(texture_path):
			layer_a.texture = load(texture_path)
			layer_b.texture = load(texture_path)
			layer_b.position.x = layer_a.texture.get_width()
		else:
			# Fallback: create gradient background
			var gradient_tex = GradientTexture2D.new()
			var gradient = Gradient.new()
			gradient.colors = [
				Color(0.0, 0.0, 0.0),  # Black
				Color(0.0, 0.0, 0.0), # Black
				Color(0.0, 0.0, 0.0), # Black
			]
			gradient_tex.gradient = gradient
			gradient_tex.fill = GradientTexture2D.FILL_LINEAR
			gradient_tex.fill_from = Vector2(0, 0)
			gradient_tex.fill_to = Vector2(1, 1)
			layer_a.texture = gradient_tex
			layer_b.texture = gradient_tex
		
		background_container.add_child(layer_a)
		background_container.add_child(layer_b)
		parallax_layers.append([layer_a, layer_b])

func _setup_title():
	"""Setup the game title display"""
	if not title_label:
		var title_container = VBoxContainer.new()
		title_container.name = "TitleContainer"
		title_container.set_anchors_preset(Control.PRESET_CENTER_TOP)
		title_container.position.y = 80
		add_child(title_container)
		
		title_label = Label.new()
		title_label.name = "TitleLabel"
		title_container.add_child(title_label)
	
	title_label.text = "Winds of Change"
	title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	
	# Apply large title font
	title_label.add_theme_font_size_override("font_size", 72)
	title_label.add_theme_color_override("font_color", Color(0.95, 0.9, 0.8))  # Warm parchment color
	
	# Add subtle shadow
	title_label.add_theme_color_override("font_shadow_color", Color(0.1, 0.05, 0.15, 0.5))
	title_label.add_theme_constant_override("shadow_offset_x", 3)
	title_label.add_theme_constant_override("shadow_offset_y", 3)

func _setup_main_menu():
	"""Create main menu buttons"""
	if not menu_container:
		menu_container = VBoxContainer.new()
		menu_container.name = "MenuContainer"
		menu_container.set_anchors_preset(Control.PRESET_CENTER)
		menu_container.position.y = 0  # Offset down _from center
		add_child(menu_container)
	
	menu_container.add_theme_constant_override("separation", 20)
	
	# Clear existing buttons
	for child in menu_container.get_children():
		child.queue_free()
	main_menu_buttons.clear()
	
	# Create buttons for each menu item
	for i in range(main_menu_items.size()):
		var item = main_menu_items[i]
		var button = _create_menu_button(item.text, i)
		
		# Check if this button requires a save to be enabled
		if item.get("requires_save", false):
			button.disabled = not SaveManager.has_saves() if SaveManager else true
		
		menu_container.add_child(button)
		main_menu_buttons.append(button)

func _create_menu_button(text: String, index: int) -> Button:
	"""Create a styled menu button"""
	var button = Button.new()
	button.text = text
	button.custom_minimum_size = Vector2(300, 50)
	button.flat = false
	
	# Style the button
	button.add_theme_font_size_override("font_size", 24)
	
	# Connect signals
	button.pressed.connect(_on_menu_button_pressed.bind(index))
	button.mouse_entered.connect(_on_button_hover.bind(index))
	button.focus_entered.connect(_on_button_focus.bind(index))
	
	return button

func _setup_audio():
	"""Setup audio players"""
	if not music_player:
		music_player = AudioStreamPlayer.new()
		music_player.name = "MusicPlayer"
		music_player.bus = "Music"
		add_child(music_player)
	
	if not sfx_player:
		sfx_player = AudioStreamPlayer.new()
		sfx_player.name = "SFXPlayer"
		sfx_player.bus = "SFX"
		add_child(sfx_player)
	
	# Load background music
	var music_path = "res://assets/audio/base_theme.mp3"
	if ResourceLoader.exists(music_path):
		music_player.stream = load(music_path)
		music_player.volume_db = -6.0  # Slightly quieter for menu
		
	if music_player.stream is AudioStreamMP3:
		music_player.stream.loop = true
	
	# Load sound effects (these will be loaded if they exist)
	_load_sfx()

func _load_sfx():
	"""Load sound effect files"""
	# Confirm/shelve sound
	var confirm_path = "res://assets/audio/sfx/confirm.wav"
	if ResourceLoader.exists(confirm_path):
		confirm_sound = load(confirm_path)
	
	# Back/cancel sound
	var back_path = "res://assets/audio/sfx/back.wav"
	if ResourceLoader.exists(back_path):
		back_sound = load(back_path)
	
	# Selection change sound
	var select_path = "res://assets/audio/sfx/select.wav"
	if ResourceLoader.exists(select_path):
		select_sound = load(select_path)

# ============================================================================
# SUBMENU SETUP
# ============================================================================

func _setup_load_menu():
	"""Create the load game submenu"""
	load_menu_panel = _create_submenu_panel("Load Game")
	load_menu_panel.visible = false
	add_child(load_menu_panel)

func _setup_settings_panel():
	"""Create the settings submenu"""
	settings_panel = _create_submenu_panel("Settings")
	settings_panel.visible = false
	add_child(settings_panel)
	
	# Add settings controls
	var content = settings_panel.get_node("MarginContainer/PanelContainer/Content")
	if content:
		_populate_settings(content)

func _setup_credits_panel():
	"""Create the credits display"""
	credits_panel = _create_submenu_panel("Credits")
	credits_panel.visible = false
	add_child(credits_panel)

	var content = credits_panel.get_node("MarginContainer/PanelContainer/Content")
	
	if content:
		_populate_credits(content)

func _setup_confirm_dialog():
	"""Create confirmation dialog for new game when saves exist"""
	confirm_dialog = _create_submenu_panel("Start New Game?")
	confirm_dialog.visible = false
	add_child(confirm_dialog)
	
	var content = confirm_dialog.get_node("MarginContainer/PanelContainer/Content")
	if content:
		var label = Label.new()
		label.text = "Starting a new game won't delete your existing saves.\nYou can load them anytime from the Load Game menu."
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.autowrap_mode = TextServer.AUTOWRAP_WORD
		content.add_child(label)
		
		var button_row = HBoxContainer.new()
		button_row.alignment = BoxContainer.ALIGNMENT_CENTER
		button_row.add_theme_constant_override("separation", 40)
		
		var confirm_btn = Button.new()
		confirm_btn.text = "Start New Game"
		confirm_btn.custom_minimum_size = Vector2(180, 40)
		confirm_btn.pressed.connect(_start_new_game)
		button_row.add_child(confirm_btn)
		
		var cancel_btn = Button.new()
		cancel_btn.text = "Cancel"
		cancel_btn.custom_minimum_size = Vector2(120, 40)
		cancel_btn.pressed.connect(_close_submenu)
		button_row.add_child(cancel_btn)
		
		content.add_child(button_row)

func _create_submenu_panel(title_text: String) -> PanelContainer:
	"""Create a standard submenu panel"""
	var panel = PanelContainer.new()
	panel.name = title_text.replace(" ", "") + "Panel"
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.custom_minimum_size = Vector2(600, 400)
	panel.pivot_offset = panel.custom_minimum_size / 2
	panel.position = -panel.custom_minimum_size / 2
	
	var margin = MarginContainer.new()
	margin.name = "MarginContainer"
	margin.add_theme_constant_override("margin_left", 20)
	margin.add_theme_constant_override("margin_right", 20)
	margin.add_theme_constant_override("margin_top", 20)
	margin.add_theme_constant_override("margin_bottom", 20)
	panel.add_child(margin)
	
	var vbox = VBoxContainer.new()
	vbox.name = "PanelContainer"
	vbox.add_theme_constant_override("separation", 20)
	margin.add_child(vbox)
	
	# Header with title and back button
	var header = HBoxContainer.new()
	header.name = "Header"
	
	var title = Label.new()
	title.text = title_text
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.add_theme_font_size_override("font_size", 28)
	header.add_child(title)
	
	var back_btn = Button.new()
	back_btn.text = "Back"
	back_btn.pressed.connect(_close_submenu)
	header.add_child(back_btn)
	
	vbox.add_child(header)
	vbox.add_child(HSeparator.new())
	
	# Content area
	var content = VBoxContainer.new()
	content.name = "Content"
	content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content.add_theme_constant_override("separation", 10)
	vbox.add_child(content)

	return panel

func _populate_settings(content: Control):
	"""Add settings controls to the settings panel"""

	# Master Volume
	var master_row = _create_slider_row("Master Volume", 0.8)
	content.add_child(master_row)
	
	# Music Volume
	var music_row = _create_slider_row("Music Volume", 0.7)
	content.add_child(music_row)
	
	# SFX Volume
	var sfx_row = _create_slider_row("SFX Volume", 0.8)
	content.add_child(sfx_row)
	
	# Fullscreen toggle
	var fullscreen_row = HBoxContainer.new()
	var fs_label = Label.new()
	fs_label.text = "Fullscreen"
	fs_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	fullscreen_row.add_child(fs_label)
	
	var fs_check = CheckButton.new()
	fs_check.button_pressed = DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN
	fs_check.toggled.connect(_on_fullscreen_toggled)
	fullscreen_row.add_child(fs_check)
	content.add_child(fullscreen_row)

func _create_slider_row(label_text: String, default_value: float) -> HBoxContainer:
	"""Create a labeled slider row for settings"""
	var row = HBoxContainer.new()
	
	var label = Label.new()
	label.text = label_text
	label.custom_minimum_size.x = 150
	row.add_child(label)
	
	var slider = HSlider.new()
	slider.min_value = 0.0
	slider.max_value = 1.0
	slider.step = 0.05
	slider.value = default_value
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.custom_minimum_size.x = 200
	row.add_child(slider)
	
	var value_label = Label.new()
	value_label.text = "%d%%" % int(default_value * 100)
	value_label.custom_minimum_size.x = 50
	slider.value_changed.connect(func(v): value_label.text = "%d%%" % int(v * 100))
	row.add_child(value_label)
	
	return row

func _populate_credits(content: Control):
	"""Add credits content"""

	var credits_text = RichTextLabel.new()
	credits_text.bbcode_enabled = true
	credits_text.size_flags_vertical = Control.SIZE_EXPAND_FILL
	credits_text.scroll_active = true
	
	credits_text.text = """[center][b]LIBRARY SCIENCE[/b]

[b]Created by[/b]
Greg

[b]Music[/b]
Original compositions

[b]Special Thanks[/b]
To everyone who loves libraries

Version 0.1 - Library Science

[/center]"""
	
	content.add_child(credits_text)

# ============================================================================
# PROCESS
# ============================================================================

func _process(delta):
	# Animate parallax background
	_update_parallax(delta)

func _update_parallax(delta: float):
	"""Update parallax scrolling effect"""
	parallax_offset += delta * 10.0  # Base scroll speed
	
	for i in range(parallax_layers.size()):
		var pair = parallax_layers[i]
		var speed = PARALLAX_SPEEDS[i]
		var direction = PARALLAX_DIRECTIONS[i]
				
		var scroll_amount = delta * speed * 50.0 * direction
	
		for layer in pair:
			layer.position.x += scroll_amount
		
		var tex_width = pair[0].texture.get_width() if pair[0].texture else 1920
		
		for layer in pair:
			if direction > 0 and layer.position.x >= tex_width:
				layer.position.x -= tex_width * 2
			elif direction < 0 and layer.position.x <= -tex_width:
				layer.position.x += tex_width * 2
			
# ============================================================================
# INPUT HANDLING
# ============================================================================

func _input(event):
	if not can_input:
		return
	
	# Navigation
	if event.is_action_pressed("ui_up") or event.is_action_pressed("ui_up"):
		_navigate(-1)
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("ui_down") or event.is_action_pressed("ui_down"):
		_navigate(1)
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("ui_accept"):
		_confirm_selection()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("ui_cancel"):
		_go_back()
		get_viewport().set_input_as_handled()

func _navigate(direction: int):
	"""Navigate menu selection"""
	if current_state != MenuState.MAIN:
		return  # Submenus handle their own navigation
	
	var new_index = selected_index + direction
	
	# Wrap around
	if new_index < 0:
		new_index = main_menu_buttons.size() - 1
	elif new_index >= main_menu_buttons.size():
		new_index = 0
	
	# Skip disabled buttons
	var attempts = 0
	while main_menu_buttons[new_index].disabled and attempts < main_menu_buttons.size():
		new_index = (new_index + direction) % main_menu_buttons.size()
		if new_index < 0:
			new_index = main_menu_buttons.size() - 1
		attempts += 1
	
	if new_index != selected_index:
		selected_index = new_index
		_update_menu_selection()
		_play_sfx(select_sound)

func _confirm_selection():
	"""Confirm current selection"""
	match current_state:
		MenuState.MAIN:
			_on_menu_button_pressed(selected_index)
		_:
			pass  # Submenus handle their own confirmation

func _go_back():
	"""Handle back/cancel input"""
	if current_state == MenuState.MAIN:
		return  # Can't go back from main menu
	
	_close_submenu()
	_play_sfx(back_sound)

func _update_menu_selection():
	"""Update visual selection state"""
	for i in range(main_menu_buttons.size()):
		var button = main_menu_buttons[i]
		if i == selected_index:
			button.grab_focus()
			_tween_scale(button, HOVER_SCALE)
		else:
			_tween_scale(button, NORMAL_SCALE)

func _tween_scale(node: Control, target_scale: float):
	"""Animate scale change for hover effect"""
	var tween = create_tween()
	tween.tween_property(node, "scale", Vector2.ONE * target_scale, SCALE_TWEEN_DURATION)\
		.set_ease(Tween.EASE_OUT)\
		.set_trans(Tween.TRANS_BACK)

# ============================================================================
# BUTTON CALLBACKS
# ============================================================================

func _on_button_hover(index: int):
	"""Handle mouse hover on button"""
	if current_state == MenuState.MAIN and index != selected_index:
		if not main_menu_buttons[index].disabled:
			selected_index = index
			_update_menu_selection()
			_play_sfx(select_sound)

func _on_button_focus(index: int):
	"""Handle focus change (keyboard navigation)"""
	if current_state == MenuState.MAIN and index != selected_index:
		selected_index = index
		_update_menu_selection()

func _on_menu_button_pressed(index: int):
	"""Handle menu button press"""
	if index < 0 or index >= main_menu_items.size():
		return
	
	var item = main_menu_items[index]
	if item.get("requires_save", false) and not SaveManager.has_saves():
		return
	
	_play_sfx(confirm_sound)
	call(item.action)

func _on_continue_pressed():
	"""Load most recent save and start game"""
	can_input = false
	
	if SaveManager.load_most_recent():
		_transition_to_game()
	else:
		can_input = true
		Signals.publish("ui.notification", {
			"message": "No save file found",
			"type": "error"
		})

func _on_new_game_pressed():
	"""Start a new game (with confirmation if saves exist)"""
	if SaveManager.has_saves():
		_show_submenu(MenuState.CONFIRM_NEW_GAME, confirm_dialog)
	else:
		_start_new_game()

func _start_new_game():
	"""Actually start a new game"""
	can_input = false
	_play_sfx(confirm_sound)
	
	# Reset game state to defaults
	if GameManager:
		GameManager.current_day = 1
		GameManager.library_data = {
			"daily_visitors": 0,
			"prestige": 0
		}
	
	# Clear state objects
	if InventoryState:
		InventoryState.owned_items.clear()
		InventoryState.quick_slots.clear()
		InventoryState.initialize_quick_slots()
	
	if QuestState:
		QuestState.locked_quests.clear()
		QuestState.available_quests.clear()
		QuestState.active_quests.clear()
		QuestState.completed_quests.clear()
		QuestState.failed_quests.clear()
		QuestState.quest_progress.clear()
	
	# Reinitialize relationships to defaults
	if RelationshipState:
		RelationshipState.load_relationship_catalog()

	# INFO: print("[1] Starting a new game")
	_transition_to_game()

func _on_load_game_pressed():
	"""Show load game menu"""
	_show_submenu(MenuState.LOAD_GAME, load_menu_panel)
	_populate_load_menu()

func _on_settings_pressed():
	"""Show settings menu"""
	_show_submenu(MenuState.SETTINGS, settings_panel)

func _on_credits_pressed():
	"""Show credits"""
	_show_submenu(MenuState.CREDITS, credits_panel)

# ============================================================================
# SUBMENU MANAGEMENT
# ============================================================================

func _show_submenu(state: MenuState, panel: Control):
	"""Show a submenu panel"""
	current_state = state
	
	# Hide main menu
	menu_container.visible = false
	
	# Show submenu with animation
	panel.visible = true
	panel.modulate.a = 0.0
	panel.scale = Vector2(0.9, 0.9)
	
	var tween = create_tween()
	tween.set_parallel(true)
	tween.tween_property(panel, "modulate:a", 1.0, 0.2)
	tween.tween_property(panel, "scale", Vector2.ONE, 0.2)\
		.set_ease(Tween.EASE_OUT)\
		.set_trans(Tween.TRANS_BACK)

func _close_submenu():
	"""Close current submenu and return to main menu"""
	var panel = _get_current_panel()
	if panel:
		var tween = create_tween()
		tween.set_parallel(true)
		tween.tween_property(panel, "modulate:a", 0.0, 0.15)
		tween.tween_property(panel, "scale", Vector2(0.9, 0.9), 0.15)
		tween.tween_callback(func(): panel.visible = false)
	
	current_state = MenuState.MAIN
	menu_container.visible = true
	_update_menu_selection()

func _get_current_panel() -> Control:
	"""Get the currently active submenu panel"""
	match current_state:
		MenuState.LOAD_GAME:
			return load_menu_panel
		MenuState.SETTINGS:
			return settings_panel
		MenuState.CREDITS:
			return credits_panel
		MenuState.CONFIRM_NEW_GAME:
			return confirm_dialog
	return null

func _populate_load_menu():
	"""Populate the load game menu with save files"""
	var content = load_menu_panel.get_node("MarginContainer/PanelContainer/Content") if load_menu_panel else null
	if not content:
		return
	
	# Clear existing entries
	for child in content.get_children():
		child.queue_free()
	
	# Get save list
	var saves = SaveManager.get_save_list() if SaveManager else []
	
	if saves.is_empty():
		var empty_label = Label.new()
		empty_label.text = "No save files found."
		empty_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		empty_label.add_theme_color_override("font_color", Color(0.6, 0.6, 0.6))
		content.add_child(empty_label)
		return
	
	# Create scroll container for save list
	var scroll = ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.custom_minimum_size.y = 280
	
	var save_list = VBoxContainer.new()
	save_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	save_list.add_theme_constant_override("separation", 8)
	
	for save_info in saves:
		var entry = _create_save_entry(save_info)
		save_list.add_child(entry)
	
	scroll.add_child(save_list)
	content.add_child(scroll)

func _create_save_entry(save_info: Dictionary) -> Control:
	"""Create a save file entry for the load menu"""
	var panel = PanelContainer.new()
	panel.custom_minimum_size.y = 60
	
	var hbox = HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 15)
	panel.add_child(hbox)
	
	# Save info
	var info_vbox = VBoxContainer.new()
	info_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	
	var name_label = Label.new()
	var display_name = "Autosave" if save_info.is_autosave else save_info.slot_name
	name_label.text = display_name
	name_label.add_theme_font_size_override("font_size", 18)
	info_vbox.add_child(name_label)
	
	var detail_label = Label.new()
	detail_label.text = "Day %d | %s" % [save_info.day, save_info.timestamp]
	detail_label.add_theme_color_override("font_color", Color(0.7, 0.7, 0.7))
	info_vbox.add_child(detail_label)
	
	hbox.add_child(info_vbox)
	
	# Load button
	var load_btn = Button.new()
	load_btn.text = "Load"
	load_btn.custom_minimum_size = Vector2(80, 40)
	load_btn.pressed.connect(_on_load_save_pressed.bind(save_info.slot_name))
	hbox.add_child(load_btn)
	
	# Delete button
	var delete_btn = Button.new()
	delete_btn.text = "Delete"
	delete_btn.custom_minimum_size = Vector2(80, 40)
	delete_btn.pressed.connect(_on_delete_save_pressed.bind(save_info.slot_name))
	hbox.add_child(delete_btn)
	
	return panel

func _on_load_save_pressed(slot_name: String):
	"""Load a specific save file"""
	can_input = false
	_play_sfx(confirm_sound)
	
	if SaveManager.load_game(slot_name):
		_transition_to_game()
	else:
		can_input = true

func _on_delete_save_pressed(slot_name: String):
	"""Delete a save file"""
	if SaveManager.delete_save(slot_name):
		_play_sfx(back_sound)
		_populate_load_menu()
		
		# Update continue button state
		main_menu_buttons[0].disabled = not SaveManager.has_saves()

# ============================================================================
# SETTINGS CALLBACKS
# ============================================================================

func _on_fullscreen_toggled(pressed: bool):
	"""Toggle fullscreen mode"""
	if pressed:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
	else:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)

# ============================================================================
# SCENE TRANSITION
# ============================================================================

func _transition_to_game():
	"""Transition from title screen to main game"""
	# Fade out music
	if music_player:
		var audio_tween = create_tween()
		audio_tween.tween_property(music_player, "volume_db", -40.0, 1.0)
	
	# Fade out screen
	var fade = ColorRect.new()
	fade.color = Color(0, 0, 0, 0)
	fade.set_anchors_preset(Control.PRESET_FULL_RECT)
	fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(fade)
	
	var screen_tween = create_tween()
	screen_tween.tween_property(fade, "color:a", 1.0, 0.5)
	
	# TODO: verify this timing swap, made to ensure the Day scene loads before
	#       triggering Cutscenes, which call NPCSpawner on the Day scene tree 
	# screen_tween.tween_callback(_load_game_scene)
	_load_game_scene()
	
	# TODO: sort out timing of simulation start
	# Probably best to start the player in an untimed context from the Title
	# INFO: print("[3] Title screen starting day.")
	GameManager.start_day()

func _load_game_scene():
	"""Load the main game scene"""
	# The main game scene path - adjust to match your project structure
	# INFO: print("[2] Loading Day Scene")
	var game_scene_path = "res://Day.tscn"
	
	if ResourceLoader.exists(game_scene_path):
		get_tree().change_scene_to_file(game_scene_path)
	else:
		push_error("TitleScreen: Game scene not found at %s" % game_scene_path)
		# Fallback: try alternative paths
		var alt_paths = [
			"res://Day.tscn",
			"res://Scenes/Game.tscn",
			"res://Main.tscn"
		]
		for path in alt_paths:
			if ResourceLoader.exists(path):
				get_tree().change_scene_to_file(path)
				return
		
		# If nothing found, just hide title and start game
		visible = false
		can_input = true

# ============================================================================
# AUDIO
# ============================================================================

func _play_sfx(sound: AudioStream):
	"""Play a sound effect"""
	if sfx_player and sound:
		sfx_player.stream = sound
		sfx_player.play()
