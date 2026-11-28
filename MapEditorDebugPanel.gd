extends CanvasLayer
class_name MapEditorDebugPanel

## Quick-access debug panel for Estate Map editing
## Press F1 to toggle the help overlay showing all available shortcuts
##
## Integrates:
##   - CameraZoomController
##   - TileCoordinateDisplay  
##   - RoomDebugOverlay
##
## Usage: Add this as an autoload or to your main game scene
## All child tools are created automatically

@export var help_toggle_key: Key = KEY_F1

var help_panel: PanelContainer
var zoom_controller: CameraZoomController
var coord_display: TileCoordinateDisplay
var room_overlay: RoomDebugOverlay

var is_help_visible: bool = false

func _ready():
	_create_help_panel()
	_setup_child_tools()
	
	# Start with help hidden
	help_panel.visible = false

func _create_help_panel():
	help_panel = PanelContainer.new()
	help_panel.name = "HelpPanel"
	
	# Position center-right
	help_panel.anchor_left = 1.0
	help_panel.anchor_right = 1.0
	help_panel.anchor_top = 0.0
	help_panel.anchor_bottom = 0.0
	help_panel.offset_left = -280
	help_panel.offset_right = -10
	help_panel.offset_top = 10
	help_panel.offset_bottom = 300
	
	# Style the panel
	var style = StyleBoxFlat.new()
	style.bg_color = Color(0.1, 0.1, 0.15, 0.9)
	style.border_color = Color(0.4, 0.4, 0.5)
	style.set_border_width_all(1)
	style.set_corner_radius_all(4)
	style.set_content_margin_all(10)
	help_panel.add_theme_stylebox_override("panel", style)
	
	# Create content
	var vbox = VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 4)
	
	# Title
	var title = Label.new()
	title.text = "Map Editor Tools"
	title.add_theme_font_size_override("font_size", 16)
	title.add_theme_color_override("font_color", Color(1, 0.9, 0.5))
	vbox.add_child(title)
	
	# Separator
	var sep = HSeparator.new()
	vbox.add_child(sep)
	
	# Help content
	var help_text = """
[F1] Toggle this help panel
[F2] Toggle tile coordinates
[F3] Toggle room debug overlay

Camera Zoom:
  [Mouse Wheel] Zoom in/out
  [+/-] Zoom in/out
  [0] Reset zoom
  [Home] Fit map to screen

Room Overlay Legend:
  🟢 Unlocked & Cleared
  🟡 Unlocked
  🔴 Locked
"""
	
	var content = Label.new()
	content.text = help_text.strip_edges()
	content.add_theme_font_size_override("font_size", 11)
	content.add_theme_color_override("font_color", Color(0.9, 0.9, 0.9))
	vbox.add_child(content)
	
	# Status section
	var status_title = Label.new()
	status_title.text = "\nCurrent Status:"
	status_title.add_theme_font_size_override("font_size", 12)
	status_title.add_theme_color_override("font_color", Color(0.7, 0.9, 1.0))
	vbox.add_child(status_title)
	
	var status_label = Label.new()
	status_label.name = "StatusLabel"
	status_label.add_theme_font_size_override("font_size", 11)
	status_label.add_theme_color_override("font_color", Color(0.8, 0.8, 0.8))
	vbox.add_child(status_label)
	
	help_panel.add_child(vbox)
	add_child(help_panel)

func _setup_child_tools():
	# Note: These tools need access to the game world, so they should be
	# instantiated in the main scene. This panel just provides the help overlay.
	# 
	# To fully integrate, add these as siblings to this node:
	#   - CameraZoomController (as child of player/camera parent)
	#   - TileCoordinateDisplay (as CanvasLayer)
	#   - RoomDebugOverlay (as CanvasLayer)
	
	# Try to find existing tools
	await get_tree().process_frame
	
	coord_display = get_tree().get_first_node_in_group("tile_coord_display")
	room_overlay = get_tree().get_first_node_in_group("room_debug_overlay")
	
	# Find zoom controller on player
	var player = get_tree().get_first_node_in_group("player")
	if player:
		zoom_controller = player.get_node_or_null("CameraZoomController")

func _input(event):
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == help_toggle_key:
			toggle_help()
			get_viewport().set_input_as_handled()

func _process(_delta):
	if is_help_visible:
		_update_status()

func toggle_help():
	is_help_visible = not is_help_visible
	help_panel.visible = is_help_visible

func _update_status():
	var status_label = help_panel.get_node_or_null("VBoxContainer/StatusLabel")
	if not status_label:
		return
	
	var status_parts = []
	
	# Zoom status
	if zoom_controller:
		status_parts.append("Zoom: %d%%" % zoom_controller.get_zoom_percentage())
	
	# Tile coords status
	if coord_display:
		status_parts.append("Coords: %s" % ("ON" if coord_display.is_display_visible else "OFF"))
	
	# Room overlay status  
	if room_overlay:
		status_parts.append("Rooms: %s" % ("ON" if room_overlay.is_overlay_visible else "OFF"))
	
	# Room count
	if EstateMap:
		var unlocked = 0
		var total = EstateMap.rooms.size()
		for room_id in EstateMap.rooms.keys():
			var room = EstateMap.get_room(room_id)
			if room and room.is_unlocked:
				unlocked += 1
		status_parts.append("Rooms: %d/%d unlocked" % [unlocked, total])
	
	status_label.text = "\n".join(status_parts) if status_parts.size() > 0 else "Tools not found"