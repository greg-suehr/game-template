extends CanvasLayer
class_name AdminPanel

const ADMIN_FONT_SCALE = 1.0

# References to UI components
@onready var panel_container = $PanelContainer
@onready var header_label = $PanelContainer/MarginContainer/VBoxContainer/Header/DayLabel
@onready var continue_button = $PanelContainer/MarginContainer/VBoxContainer/Header/ContinueButton
@onready var tab_container = $PanelContainer/MarginContainer/VBoxContainer/TabContainer

# Tab references (will be loaded as separate scenes)
var finances_tab
var market_tab
var catalog_tab
var programs_tab
var staff_tab
var analytics_tab
var relationships_tab
var map_tab
var quests_tab
var inventory_tab

var panel_visible: bool = false
var pause_on_open: bool = true

func _ready():
	# Hide by default
	visible = false
	
	process_mode = Node.PROCESS_MODE_ALWAYS

	continue_button.pressed.connect(_on_continue_pressed)

	Signals.subscribe("game.admin.started", _on_admin_started, self)
	Signals.subscribe("game.admin.toggled", _on_admin_toggled, self)
	
	# Initialize tabs
	initialize_tabs()
	_scale_all_fonts(self, ADMIN_FONT_SCALE)

func initialize_tabs():
	# For now, tabs are child nodes in the TabContainer
	# In production, you'd instantiate them from separate scene files
	finances_tab = tab_container.get_node_or_null("Finances")
	market_tab = tab_container.get_node_or_null("Market")
	catalog_tab = tab_container.get_node_or_null("Catalog")
	programs_tab = tab_container.get_node_or_null("Programs")
	staff_tab = tab_container.get_node_or_null("Staff")
	analytics_tab = tab_container.get_node_or_null("Analytics")
	relationships_tab = tab_container.get_node_or_null("Relationships")
	map_tab = tab_container.get_node_or_null("Map")
	quests_tab = tab_container.get_node_or_null("Quests")
	inventory_tab = tab_container.get_node_or_null("Inventory")

func _on_admin_started(_payload: Dictionary):
	show_panel()
	
func _on_admin_toggled(_payload: Dictionary):
	if panel_visible:
		hide_panel()
	else:
		pause_on_open = false
		show_panel()
		pause_on_open = true

func show_panel():
	visible = true
	panel_visible = true
	update_header()
	update_continue_button()
	refresh_all_tabs()
	continue_button.grab_focus()
	
	if pause_on_open:
		get_tree().paused = true

func hide_panel():
	visible = false
	panel_visible = false
	
	if pause_on_open:
		get_tree().paused = false

	Signals.publish("ui.panel.closed", {
		"id": "admin"
	})

func update_continue_button():
	match GameManager.current_state:
		GameManager.GameState.ADMIN:
			continue_button.text = "Continue to Night"
		GameManager.GameState.DAY:
			continue_button.text = "Resume Day"
		GameManager.GameState.NIGHT:
			continue_button.text = "Resume Night"
		_:
			continue_button.text = "Continue"

func update_header():
	if header_label:
		var state_text = ""
		if GameManager.current_state == GameManager.GameState.DAY:
			state_text = " (Day %d - Library Open)" % GameManager.current_day
		else:
			state_text = " - Day %d" % GameManager.current_day
		header_label.text = "Administration%s" % state_text

func refresh_all_tabs():
	# Call refresh on each tab that has the method
	if finances_tab and finances_tab.has_method("refresh"):
		finances_tab.refresh()
	if market_tab and market_tab.has_method("refresh"):
		market_tab.refresh()
	if catalog_tab and catalog_tab.has_method("refresh"):
		catalog_tab.refresh()
	if programs_tab and programs_tab.has_method("refresh"):
		programs_tab.refresh()
	if staff_tab and staff_tab.has_method("refresh"):
		staff_tab.refresh()
	if analytics_tab and analytics_tab.has_method("refresh"):
		analytics_tab.refresh()
	if relationships_tab and relationships_tab.has_method("refresh"):
		relationships_tab.refresh()
	if map_tab and map_tab.has_method("refresh"):
		map_tab.refresh()
	if quests_tab and quests_tab.has_method("refresh"):
		quests_tab.refresh()
	if inventory_tab and inventory_tab.has_method("refresh"):
		inventory_tab.refresh()

func _on_continue_pressed():
	hide_panel()

	if GameManager.current_state == GameManager.GameState.ADMIN:
		GameManager.start_night()

func _input(event):
	if event.is_action_pressed("ui_accept") and panel_visible:
		_on_continue_pressed()
		get_viewport().set_input_as_handled()
		
	if event.is_action_pressed("ui_cancel") and panel_visible:
		_on_continue_pressed()
	
func _scale_all_fonts(node: Node, font_scale: float):
	# Scale fonts for labels
	if node is Label or node is RichTextLabel or node is Button:
		var current_size = node.get_theme_font_size("font_size")
		if current_size <= 0:
			current_size = 16  # Default fallback
		node.add_theme_font_size_override("font_size", int(current_size * font_scale))
	
	# Recurse through children
	for child in node.get_children():
		_scale_all_fonts(child, font_scale)
