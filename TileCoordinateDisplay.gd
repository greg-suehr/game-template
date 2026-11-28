extends CanvasLayer
class_name TileCoordinateDisplay

## Shows tile coordinates under the mouse cursor
## Essential for precise positioning when editing the EstateMap
##
## Toggle with F2 key
## Shows: Tile X,Y | World X,Y | Room ID (if in a room)

@export var toggle_key: Key = KEY_F2
@export var show_world_coords: bool = true
@export var show_room_info: bool = true

var label: Label
var is_display_visible: bool = false
var tilemap: TileMap

func _ready():
	# Create display label
	label = Label.new()
	label.name = "TileCoordLabel"
	
	# Position in top-left corner
	label.anchor_left = 0.0
	label.anchor_right = 0.0
	label.anchor_top = 0.0
	label.anchor_bottom = 0.0
	label.offset_left = 10
	label.offset_right = 300
	label.offset_top = 500
	label.offset_bottom = 80
	
	# Style
	label.add_theme_font_size_override("font_size", 12)
	label.add_theme_color_override("font_color", Color(1, 1, 0.8, 0.9))
	label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.7))
	label.add_theme_constant_override("shadow_offset_x", 1)
	label.add_theme_constant_override("shadow_offset_y", 1)
	
	add_child(label)
	
	# Find tilemap
	tilemap = get_tree().get_first_node_in_group("tilemap").get_tilemap()
	
	# Start hidden
	set_display_visible(false)

func _input(event):
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == toggle_key:
			toggle_display()
			get_viewport().set_input_as_handled()

func _process(_delta):
	if not is_display_visible:
		return
	
	_update_display()

func toggle_display():
	set_display_visible(not is_display_visible)

func set_display_visible(toggle: bool):
	is_display_visible = toggle
	label.visible = toggle
	set_process(toggle)

func _update_display():
	if not tilemap:
		tilemap = get_tree().get_first_node_in_group("tilemap")
		if not tilemap:
			label.text = "No tilemap found"
			return
	
	# Get mouse position in world space
	var mouse_screen = get_viewport().get_mouse_position()
	var camera = get_viewport().get_camera_2d()
	
	var world_pos: Vector2
	if camera:
		# Transform screen position to world position
		var cam_transform = camera.get_canvas_transform()
		world_pos = cam_transform.affine_inverse() * mouse_screen
	else:
		world_pos = mouse_screen
	
	# Convert to tile coordinates
	var local_pos = tilemap.to_local(world_pos)
	var tile_pos = tilemap.local_to_map(local_pos)
	
	# Build display text
	var text_parts = []
	
	# Tile coordinates (always shown)
	text_parts.append("Tile: (%d, %d)" % [tile_pos.x, tile_pos.y])
	
	# World coordinates
	if show_world_coords:
		text_parts.append("World: (%.0f, %.0f)" % [world_pos.x, world_pos.y])
	
	# Room info
	if show_room_info and EstateMap:
		var room = _get_room_at_tile(tile_pos)
		if room:
			text_parts.append("Room: %s" % room.room_id)
			text_parts.append("  Status: %s" % ("Unlocked" if room.is_unlocked else "Locked"))
			if room.is_unlocked:
				text_parts.append("  Cleared: %s" % ("Yes" if room.is_cleared else "No"))
		else:
			text_parts.append("Room: (none)")
	
	label.text = "\n".join(text_parts)

func _get_room_at_tile(tile_pos: Vector2i):
	if not EstateMap:
		return null
	
	for room_id in EstateMap.rooms.keys():
		var room = EstateMap.get_room(room_id)
		if room and room.tile_rect.has_point(tile_pos):
			return room
	
	return null
