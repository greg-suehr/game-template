extends CanvasLayer
class_name GameHUD

## Improved HUD with readable backgrounds
## Provides visual panel backgrounds for all HUD elements

# ============================================================================
# SCENE REFERENCES
# ============================================================================

var player: CharacterBody2D
var day_label: Label
var state_label: Label
var time_label: Label
var room_label: Label
var visitor_indicator: Label
var interaction_prompt: Label
var inventory_hotbar: InventoryHotbar

# ============================================================================
# INITIALIZATION
# ============================================================================

func _ready():
	# Create the main HUD container with background
	_setup_hud_ui()
	_setup_interaction_prompt() 
	_setup_inventory_hotbar()
	
	# Find the player
	await get_tree().process_frame
	player = get_tree().get_first_node_in_group("player")
	
	# Subscribe to signals
	Signals.subscribe("game.day.started", _on_day_started, self)
	Signals.subscribe("game.night.started", _on_night_started, self)
	Signals.subscribe("game.admin.started", _on_admin_started, self)
	Signals.subscribe("npc.visits.scheduled", _on_visits_scheduled, self)
	Signals.subscribe("npc.interacted", _on_npc_interacted, self)

func _setup_hud_ui():
	"""Create HUD with readable background panels"""
	
	# Main HUD panel (top-left corner)
	var main_panel = PanelContainer.new()
	main_panel.set_anchors_preset(Control.PRESET_TOP_LEFT)
	main_panel.offset_left = 10
	main_panel.offset_top = 10
	main_panel.custom_minimum_size = Vector2(250, 0)
	
	# Add semi-transparent background style
	var style_box = StyleBoxFlat.new()
	style_box.bg_color = Color(0.1, 0.1, 0.15, 0.85)  # Dark semi-transparent
	style_box.border_width_left = 2
	style_box.border_width_top = 2
	style_box.border_width_right = 2
	style_box.border_width_bottom = 2
	style_box.border_color = Color(0.4, 0.35, 0.3, 0.9)  # Warm brownish border
	style_box.corner_radius_top_left = 4
	style_box.corner_radius_top_right = 4
	style_box.corner_radius_bottom_left = 4
	style_box.corner_radius_bottom_right = 4
	style_box.content_margin_left = 12
	style_box.content_margin_right = 12
	style_box.content_margin_top = 8
	style_box.content_margin_bottom = 8
	main_panel.add_theme_stylebox_override("panel", style_box)
	
	# VBox for labels
	var vbox = VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 4)
	main_panel.add_child(vbox)
	
	# Create labels
	day_label = Label.new()
	day_label.text = "Day: 1"
	day_label.add_theme_color_override("font_color", Color(1.0, 0.95, 0.85))
	vbox.add_child(day_label)
	
	state_label = Label.new()
	state_label.text = "State: DAY"
	state_label.add_theme_color_override("font_color", Color(0.9, 0.85, 0.7))
	vbox.add_child(state_label)
	
	time_label = Label.new()
	time_label.text = "Time: 5:00"
	time_label.add_theme_color_override("font_color", Color(0.7, 0.9, 1.0))
	vbox.add_child(time_label)
	
	room_label = Label.new()
	room_label.text = "Room: Entrance Hall"
	room_label.add_theme_color_override("font_color", Color(0.85, 0.95, 0.85))
	vbox.add_child(room_label)
	
	add_child(main_panel)
	
	# Visitor indicator panel (top-right corner)
	_setup_visitor_indicator_panel()

func _setup_interaction_prompt():
	"""Create the interaction prompt label"""
	interaction_prompt = Label.new()
	interaction_prompt.name = "InteractionPrompt"
	interaction_prompt.visible = false
	
	# Position above player
	interaction_prompt.anchor_left = 0.5
	interaction_prompt.anchor_right = 0.5
	interaction_prompt.anchor_top = 0.5
	interaction_prompt.anchor_bottom = 0.5
	interaction_prompt.offset_left = -100
	interaction_prompt.offset_right = 100
	interaction_prompt.offset_top = -250
	interaction_prompt.offset_bottom = -230
	interaction_prompt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	
	# Styling
	interaction_prompt.add_theme_font_size_override("font_size", 14)
	interaction_prompt.add_theme_color_override("font_color", Color(1, 1, 0.8))
	
	add_child(interaction_prompt)
	
	# Connect to signals
	Signals.subscribe("ui.show_interaction_prompt", _on_show_interaction_prompt, self)
	Signals.subscribe("ui.hide_interaction_prompt", _on_hide_interaction_prompt, self)

func _setup_visitor_indicator_panel():
	"""Create visitor indicator with background panel"""
	var visitor_panel = PanelContainer.new()
	visitor_panel.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	visitor_panel.offset_left = -310
	visitor_panel.offset_right = -10
	visitor_panel.offset_top = 10
	visitor_panel.custom_minimum_size = Vector2(300, 0)
	
	# Style - similar to main panel
	var style_box = StyleBoxFlat.new()
	style_box.bg_color = Color(0.15, 0.1, 0.1, 0.85)
	style_box.border_width_left = 2
	style_box.border_width_top = 2
	style_box.border_width_right = 2
	style_box.border_width_bottom = 2
	style_box.border_color = Color(0.5, 0.3, 0.2, 0.9)
	style_box.corner_radius_top_left = 4
	style_box.corner_radius_top_right = 4
	style_box.corner_radius_bottom_left = 4
	style_box.corner_radius_bottom_right = 4
	style_box.content_margin_left = 12
	style_box.content_margin_right = 12
	style_box.content_margin_top = 8
	style_box.content_margin_bottom = 8
	visitor_panel.add_theme_stylebox_override("panel", style_box)
	
	visitor_indicator = Label.new()
	visitor_indicator.text = ""
	visitor_indicator.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	visitor_indicator.add_theme_color_override("font_color", Color(1.0, 1.0, 1.0))
	visitor_indicator.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	visitor_panel.add_child(visitor_indicator)
	
	add_child(visitor_panel)

func _setup_inventory_hotbar():
	"""Create and position the inventory hotbar"""
	# Load the hotbar scene (or create it programmatically)
	var hotbar_scene = preload("res://InventoryHotbar.tscn")
	if hotbar_scene:
		inventory_hotbar = hotbar_scene.instantiate()
	else:
		# Fallback: create programmatically
		inventory_hotbar = InventoryHotbar.new()
	
	inventory_hotbar.name = "InventoryHotbar"
	
	# Position at bottom-center
	inventory_hotbar.anchor_left = 0.5
	inventory_hotbar.anchor_right = 0.5
	inventory_hotbar.anchor_top = 1.0
	inventory_hotbar.anchor_bottom = 1.0
	inventory_hotbar.offset_left = -360  # Half of total width (9 slots * 80px)
	inventory_hotbar.offset_right = 360
	inventory_hotbar.offset_top = -80
	inventory_hotbar.offset_bottom = -10
	#inventory_hotbar.grow_horizontal = Control.GROW_DIRECTION_BOTH
	#inventory_hotbar.grow_vertical = Control.GROW_DIRECTION_BEGIN
	
	add_child(inventory_hotbar)
	
# ============================================================================
# UPDATE LOOP
# ============================================================================

func _process(_delta):
	update_hud()

func update_hud():
	"""Update all HUD displays"""
	# Update day
	day_label.text = "Day: %d" % GameManager.current_day
	
	# Update game state and time
	var time_remaining = 0.0
	match GameManager.current_state:
		GameManager.GameState.DAY:
			state_label.text = "State: DAY"
			state_label.add_theme_color_override("font_color", Color(1.0, 0.9, 0.5))
			time_remaining = GameManager.DAY_DURATION - GameManager.day_timer
			time_label.text = "Time: %d:%02d" % [int(time_remaining / 60), int(time_remaining) % 60]
		GameManager.GameState.NIGHT:
			state_label.text = "State: NIGHT"
			state_label.add_theme_color_override("font_color", Color(0.5, 0.5, 0.8))
			time_remaining = GameManager.NIGHT_DURATION - GameManager.night_timer
			time_label.text = "Time: %d:%02d" % [int(time_remaining / 60), int(time_remaining) % 60]
		GameManager.GameState.ADMIN:
			state_label.text = "State: ADMIN"
			state_label.add_theme_color_override("font_color", Color(0.7, 0.7, 0.7))
			time_label.text = "Time: --:--"
	
	# Update current room
	if player:
		var current_room = player.get_current_room() if player.has_method("get_current_room") else null
		if current_room:
			room_label.text = "Room: %s" % current_room.room_name
		else:
			room_label.text = "Room: Unknown"
	else:
		room_label.text = "Room: --"

# ============================================================================
# SIGNAL HANDLERS
# ============================================================================

func _on_day_started(_payload: Dictionary):
	pass

func _on_night_started(_payload: Dictionary):
	pass

func _on_admin_started(_payload: Dictionary):
	pass

func _on_show_interaction_prompt(payload: Dictionary):
	"""Show interaction prompt with text"""
	var text = payload.get("text", "Press [E] to interact")
	print(text)
	interaction_prompt.text = text
	interaction_prompt.visible = true

func _on_hide_interaction_prompt(_payload: Dictionary):
	"""Hide interaction prompt"""
	interaction_prompt.visible = false

func _on_visits_scheduled(payload: Dictionary):
	"""Update visitor indicator when visits are scheduled"""
	var visits = payload.get("visits", [])
	if visits.size() > 0:
		var names = []
		for v in visits:
			names.append(v.get("npc_name", "Visitor"))
		visitor_indicator.text = "Visitors Today: " + ", ".join(names)
		visitor_indicator.visible = true
	else:
		visitor_indicator.text = ""
		visitor_indicator.visible = false

func _on_npc_interacted(_payload: Dictionary):
	"""Refresh visitor indicator when NPC is interacted with"""
	_refresh_visitor_indicator()

func _refresh_visitor_indicator():
	"""Update visitor indicator based on remaining uninteracted visitors"""
	if not NPCVisitScheduler:
		return
	
	var uninteracted = NPCVisitScheduler.has_uninteracted_visitors()
	if uninteracted:
		visitor_indicator.add_theme_color_override("font_color", Color.YELLOW)
	else:
		visitor_indicator.add_theme_color_override("font_color", Color(0.7, 0.7, 0.7))
