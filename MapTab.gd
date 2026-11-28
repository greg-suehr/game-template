extends MarginContainer
class_name MapTab

## Map tab for AdminPanel
## Displays estate layout, room status, and navigation

# ============================================================================
# UI REFERENCES
# ============================================================================

@onready var header_container = $VBoxContainer/Header
@onready var legend_container = $VBoxContainer/LegendBar
@onready var map_viewport = $VBoxContainer/HSplitContainer/MapPanel/MapViewport
@onready var room_detail_panel = $VBoxContainer/HSplitContainer/DetailPanel/DetailScroll/DetailContent

# ============================================================================
# STATE
# ============================================================================

var selected_room: Room = null
var room_buttons: Dictionary = {}  # room_id -> Button
var zoom_level: float = 1.0

# ============================================================================
# INITIALIZATION
# ============================================================================

func _ready():
	# Subscribe to room-related signals
	Signals.subscribe("estate.room.cleared", _on_room_cleared, self)
	Signals.subscribe("estate.room.unlocked", _on_room_unlocked, self)
	Signals.subscribe("furniture.placed", _on_furniture_placed, self)
	
	_setup_legend()

func _setup_legend():
	"""Create legend showing room status colors"""
	for child in legend_container.get_children():
		child.queue_free()
	
	var legend_items = [
		{"label": "◼ Cleared", "color": Color(0.3, 0.8, 0.3)},
		{"label": "◼ Haunted", "color": Color(0.8, 0.3, 0.3)},
		{"label": "◼ Locked", "color": Color(0.5, 0.5, 0.5)},
		{"label": "◼ Active", "color": Color(0.4, 0.6, 1.0)},
	]
	
	for item in legend_items:
		var label = Label.new()
		label.text = item.label
		label.add_theme_color_override("font_color", item.color)
		legend_container.add_child(label)

# ============================================================================
# REFRESH
# ============================================================================

func refresh():
	"""Called when admin panel opens - rebuild map display"""
	update_header()
	rebuild_map()
	
	if selected_room:
		display_room_details()
	else:
		clear_room_details()

func update_header():
	"""Update header statistics"""
	for child in header_container.get_children():
		child.queue_free()
	
	if not EstateMap:
		return
	
	var stats = _calculate_estate_stats()
	
	var stats_box = HBoxContainer.new()
	stats_box.add_theme_constant_override("separation", 20)
	
	stats_box.add_child(_create_stat_label("Total Rooms", stats.total_rooms))
	stats_box.add_child(_create_stat_label("Cleared", stats.cleared_rooms, Color.LIGHT_GREEN))
	stats_box.add_child(_create_stat_label("Haunted", stats.haunted_rooms, Color.LIGHT_CORAL))
	stats_box.add_child(_create_stat_label("Locked", stats.locked_rooms, Color.GRAY))
	
	header_container.add_child(stats_box)

func _calculate_estate_stats() -> Dictionary:
	"""Calculate room statistics for header"""
	var stats = {
		"total_rooms": 0,
		"cleared_rooms": 0,
		"haunted_rooms": 0,
		"locked_rooms": 0
	}
	
	if not EstateMap:
		return stats
	
	var rooms = EstateMap.get_all_rooms()
	stats.total_rooms = rooms.size()
	
	for room in rooms:
		if room.is_cleared:
			stats.cleared_rooms += 1
		elif not room.is_unlocked:
			stats.locked_rooms += 1
		else:
			stats.haunted_rooms += 1
	
	return stats

func _create_stat_label(label_text: String, value: int, color: Color = Color.WHITE) -> VBoxContainer:
	"""Create a stat display"""
	var box = VBoxContainer.new()
	
	var label = Label.new()
	label.text = label_text
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_color_override("font_color", Color(0.8, 0.8, 0.8))
	box.add_child(label)
	
	var value_label = Label.new()
	value_label.text = str(value)
	value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	value_label.add_theme_color_override("font_color", color)
	box.add_child(value_label)
	
	return box

# ============================================================================
# MAP VISUALIZATION
# ============================================================================

func rebuild_map():
	"""Rebuild the estate map visualization"""
	# Clear existing
	for child in map_viewport.get_children():
		child.queue_free()
	
	room_buttons.clear()
	
	if not EstateMap:
		_show_no_map_message()
		return
	
	# Create scrollable container
	var scroll = ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	map_viewport.add_child(scroll)
	
	# Create map grid
	var map_container = VBoxContainer.new()
	map_container.add_theme_constant_override("separation", 10)
	scroll.add_child(map_container)
	
	# Organize rooms by wing
	var rooms_by_wing = _organize_rooms_by_wing()
	
	# Create wing sections
	for wing_id in rooms_by_wing.keys():
		var wing_section = _create_wing_section(wing_id, rooms_by_wing[wing_id])
		map_container.add_child(wing_section)

func _organize_rooms_by_wing() -> Dictionary:
	"""Group rooms by their wing"""
	var wings = {}
	
	var rooms = EstateMap.get_all_rooms()
	for room in rooms:
		var wing_name = _get_wing_name(room.room_id)
		if not wings.has(wing_name):
			wings[wing_name] = []
		wings[wing_name].append(room)
	
	return wings

func _get_wing_name(room_id: String) -> String:
	"""Extract wing name from room ID"""
	# Assuming room IDs follow pattern: "entrance_conservatory", "west_wing_study", etc.
	if room_id.begins_with("entrance"):
		return "Entrance"
	elif room_id.begins_with("east"):
		return "East Wing"
	elif room_id.begins_with("west"):
		return "West Wing"
	elif room_id.begins_with("north"):
		return "North Wing"
	elif room_id.begins_with("tower"):
		return "Tower"
	else:
		return "Main Floor"

func _create_wing_section(wing_id: String, rooms: Array) -> Control:
	"""Create a section for a wing with its rooms"""
	var section = VBoxContainer.new()
	section.add_theme_constant_override("separation", 5)
	
	# Wing header
	var header = Label.new()
	header.text = "=== %s ===" % wing_id
	header.add_theme_color_override("font_color", Color(0.9, 0.8, 0.6))
	section.add_child(header)
	
	# Room grid for this wing
	var room_grid = GridContainer.new()
	room_grid.columns = 3
	room_grid.add_theme_constant_override("h_separation", 8)
	room_grid.add_theme_constant_override("v_separation", 8)
	
	for room in rooms:
		var room_button = _create_room_button(room)
		room_grid.add_child(room_button)
		room_buttons[room.room_id] = room_button
	
	section.add_child(room_grid)
	section.add_child(HSeparator.new())
	
	return section

func _create_room_button(room: Room) -> Button:
	"""Create a button representing a room on the map"""
	var button = Button.new()
	button.custom_minimum_size = Vector2(140, 80)
	button.text = room.room_name + "\n"
	
	# Add status info
	if room.is_cleared:
		button.text += " Cleared"
		button.modulate = Color(0.4, 0.9, 0.4)
	elif not room.is_unlocked:
		button.text += " Locked"
		button.modulate = Color(0.6, 0.6, 0.6)
		button.disabled = true
	else:
		button.text += " Haunted"
		button.modulate = Color(0.9, 0.5, 0.5)
	
	# Add furniture count if cleared
	if room.is_cleared:
		var furniture_count = _get_room_furniture_count(room)
		button.text += "\n %d items" % furniture_count
	
	button.pressed.connect(_on_room_selected.bind(room))
	
	return button

func _get_room_furniture_count(_room: Room) -> int:
	"""Get count of furniture placed in room"""
	# This would query your placement/furniture system
	# Placeholder for now
	return 0

func _show_no_map_message():
	"""Show message when map data isn't available"""
	var label = Label.new()
	label.text = "Estate map not available"
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	map_viewport.add_child(label)

# ============================================================================
# ROOM DETAILS
# ============================================================================

func _on_room_selected(room: Room):
	"""Handle room selection"""
	selected_room = room
	display_room_details()

func display_room_details():
	"""Display detailed info about selected room"""
	if not selected_room:
		return
	
	# Clear existing
	for child in room_detail_panel.get_children():
		child.queue_free()
	
	var container = VBoxContainer.new()
	container.add_theme_constant_override("separation", 8)
	
	# Room name
	var name_label = Label.new()
	name_label.text = "[b]%s[/b]" % selected_room.room_name
	name_label.add_theme_font_size_override("font_size", 18)
	container.add_child(name_label)
	
	container.add_child(HSeparator.new())
	
	# Status section
	var status_label = Label.new()
	status_label.text = "[u]Status[/u]"
	container.add_child(status_label)
	
	var status_text = RichTextLabel.new()
	status_text.bbcode_enabled = true
	status_text.fit_content = true
	status_text.scroll_active = false
	
	var status_info = ""
	if selected_room.is_cleared:
		status_info = "[color=green] Cleared[/color]\nThis room is safe and ready for use."
	elif not selected_room.is_unlocked:
		status_info = "[color=gray] Locked[/color]\nThis room requires a key or quest completion to unlock."
	else:
		status_info = "[color=red] Haunted[/color]\nThis room must be cleared during night exploration."
	
	status_text.text = status_info
	container.add_child(status_text)
	
	# Dimensions
	if selected_room.is_cleared:
		container.add_child(HSeparator.new())
		
		var dimensions_label = Label.new()
		dimensions_label.text = "[u]Details[/u]"
		container.add_child(dimensions_label)
		
		var details_text = RichTextLabel.new()
		details_text.bbcode_enabled = true
		details_text.fit_content = true
		details_text.scroll_active = false
		details_text.text = "Area: %d tiles\nCapacity: Unknown\nFurniture: %d items" % [
			selected_room.room_tiles.size(),
			_get_room_furniture_count(selected_room)
		]
		container.add_child(details_text)
	
	# Action buttons
	if selected_room.is_cleared:
		container.add_child(HSeparator.new())
		
		var visit_button = Button.new()
		visit_button.text = "Visit Room (Night Phase)"
		visit_button.pressed.connect(_on_visit_room_pressed)
		container.add_child(visit_button)
	
	room_detail_panel.add_child(container)

func clear_room_details():
	"""Clear the room details panel"""
	for child in room_detail_panel.get_children():
		child.queue_free()
	
	var label = Label.new()
	label.text = "Select a room to view details"
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	room_detail_panel.add_child(label)

func _on_visit_room_pressed():
	"""Handle visit room button (placeholder)"""
	if selected_room:
		print("Would navigate to room: %s" % selected_room.room_name)
		# TODO: Implement room navigation

# ============================================================================
# SIGNAL HANDLERS
# ============================================================================

func _on_room_cleared(_payload: Dictionary):
	"""Handle room cleared event"""
	refresh()

func _on_room_unlocked(_payload: Dictionary):
	"""Handle room unlocked event"""
	refresh()

func _on_furniture_placed(payload: Dictionary):
	"""Handle furniture placement"""
	if selected_room and payload.get("room_id") == selected_room.room_id:
		display_room_details()
