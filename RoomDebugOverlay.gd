extends CanvasLayer
class_name RoomDebugOverlay

## Debug overlay for visualizing room boundaries, IDs, and status
## Toggle with F3 key (configurable)
##
## Features:
##   - Room boundary rectangles with wing-colored outlines
##   - Room ID labels at room centers
##   - Lock/unlock status indicators
##   - Connection lines between adjacent rooms
##   - Hover info showing room details
##   - Performance panel: top-N most expensive scopes + memory stats

@export var toggle_key: Key = KEY_F3
@export var show_room_ids: bool = true
@export var show_boundaries: bool = true
@export var show_connections: bool = true
@export var show_status_icons: bool = true
@export var boundary_thickness: float = 2.0

# Wing colors (matches your PDF documentation)
const WING_COLORS = {
	"entrance": Color(0.6, 0.9, 0.6, 0.7),   # Light green
	"west": Color(0.6, 0.7, 0.9, 0.7),       # Light blue
	"main": Color(0.9, 0.85, 0.7, 0.7),      # Tan
	"east": Color(0.9, 0.7, 0.8, 0.7),       # Pink
	"tower": Color(0.7, 0.7, 0.7, 0.7),      # Gray
	"default": Color(1.0, 1.0, 1.0, 0.5)     # White fallback
}

var is_overlay_visible: bool = false
var draw_node: Node2D
var labels_container: Node2D
var tilemap: TileMap
var room_labels: Dictionary = {}  # room_id -> Label

# Performance panel nodes
var perf_panel: PanelContainer
var perf_label: RichTextLabel
var mem_label: RichTextLabel

func _ready():
	# Create drawing node (needs to be in world space)
	draw_node = Node2D.new()
	draw_node.name = "RoomDebugDraw"
	draw_node.z_index = 100
	
	labels_container = Node2D.new()
	labels_container.name = "RoomLabels"
	labels_container.z_index = 101
	
	# We need to add these to the main scene, not the CanvasLayer
	call_deferred("_setup_world_nodes")
	
	# Build the performance panel (lives on this CanvasLayer, screen-space)
	_build_perf_panel()

	# Start hidden
	set_overlay_visible(false)

	# Subscribe to room changes
	var signals_node = get_node_or_null("/root/Signals")
	if signals_node and signals_node.has_method("subscribe"):
		signals_node.subscribe("estate.room.unlocked", _on_room_changed, self)
		signals_node.subscribe("estate.room.cleared", _on_room_changed, self)

func _setup_world_nodes():
	# Find the main game scene to add our debug nodes
	var main_scene = get_tree().current_scene
	if main_scene:
		main_scene.add_child(draw_node)
		main_scene.add_child(labels_container)
	
	tilemap = get_tree().get_first_node_in_group("tilemap").get_tilemap()
	
	# Initial build
	_rebuild_overlay()

func _input(event):
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == toggle_key:
			toggle_overlay()
			get_viewport().set_input_as_handled()

func toggle_overlay():
	set_overlay_visible(not is_overlay_visible)

func set_overlay_visible(toggle: bool):
	is_overlay_visible = toggle
	if draw_node:
		draw_node.visible = toggle
	if labels_container:
		labels_container.visible = toggle
	if perf_panel:
		perf_panel.visible = toggle and DebugConfig.SHOW_PERF_OVERLAY

	if toggle:
		_rebuild_overlay()

func _rebuild_overlay():
	if not is_overlay_visible:
		return
	
	# Clear existing labels
	for label in room_labels.values():
		if is_instance_valid(label):
			label.queue_free()
	room_labels.clear()
	
	# Force redraw
	if draw_node:
		draw_node.queue_redraw()
	
	# Create room labels
	if not EstateMap:
		return
	
	for room_id in EstateMap.rooms.keys():
		var room = EstateMap.get_room(room_id)
		if room:
			_create_room_label(room)

func _create_room_label(room) -> Label:
	if not tilemap:
		return null
	
	var label = Label.new()
	label.text = room.room_id
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", 10)
	
	# Color based on status
	if room.is_unlocked:
		label.add_theme_color_override("font_color", Color.WHITE)
	else:
		label.add_theme_color_override("font_color", Color(0.7, 0.7, 0.7))
	
	# Add shadow for readability
	label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.8))
	label.add_theme_constant_override("shadow_offset_x", 1)
	label.add_theme_constant_override("shadow_offset_y", 1)
	
	# Position at room center
	var rect = room.tile_rect
	var center_tile = rect.position + rect.size / 2
	var world_pos = tilemap.map_to_local(center_tile)
	label.position = world_pos - Vector2(label.size.x / 2, label.size.y / 2)
	
	labels_container.add_child(label)
	room_labels[room.room_id] = label
	
	return label

func _on_room_changed(_payload: Dictionary):
	if is_overlay_visible:
		_rebuild_overlay()

# ============================================================================
# CUSTOM DRAWING
# ============================================================================

# This needs to be called on the draw_node
func _draw_overlay():
	if not is_overlay_visible or not tilemap or not EstateMap:
		return
	
	# Draw room boundaries
	if show_boundaries:
		for room_id in EstateMap.rooms.keys():
			var room = EstateMap.get_room(room_id)
			if room:
				_draw_room_boundary(room)
	
	# Draw connections
	if show_connections:
		_draw_room_connections()

func _draw_room_boundary(room):
	var rect = room.tile_rect
	var tile_size = tilemap.tile_set.tile_size if tilemap.tile_set else Vector2i(16, 16)
	
	# Convert tile rect to world rect
	var top_left = tilemap.map_to_local(rect.position)
	var size = Vector2(rect.size) * Vector2(tile_size)
	var world_rect = Rect2(top_left, size)
	
	# Get wing color
	var wing = _get_wing_from_room_id(room.room_id)
	var color = WING_COLORS.get(wing, WING_COLORS["default"])
	
	# Dim locked rooms
	if not room.is_unlocked:
		color.a *= 0.4
	
	# Draw rectangle outline
	draw_node.draw_rect(world_rect, color, false, boundary_thickness)
	
	# Draw status icon in corner
	if show_status_icons:
		var icon_pos = top_left + Vector2(4, 4)
		if room.is_unlocked:
			if room.is_cleared:
				# Green checkmark area
				draw_node.draw_circle(icon_pos, 4, Color.GREEN)
			else:
				# Yellow unlocked indicator
				draw_node.draw_circle(icon_pos, 4, Color.YELLOW)
		else:
			# Red locked indicator
			draw_node.draw_circle(icon_pos, 4, Color.RED)

func _draw_room_connections():
	var drawn_pairs = {}  # Avoid drawing same connection twice
	
	for room_id in EstateMap.rooms.keys():
		var room = EstateMap.get_room(room_id)
		if not room:
			continue
		
		for connected_id in room.connected_rooms:
			# Create sorted pair key to avoid duplicates
			var pair_key = [room_id, connected_id]
			pair_key.sort()
			var key = "%s-%s" % pair_key
			
			if drawn_pairs.has(key):
				continue
			drawn_pairs[key] = true
			
			var connected = EstateMap.get_room(connected_id)
			if not connected:
				continue
			
			# Draw line between room centers
			var center_a = _get_room_center(room)
			var center_b = _get_room_center(connected)
			
			var line_color = Color(0.5, 0.5, 0.5, 0.3)
			if room.is_unlocked and connected.is_unlocked:
				line_color = Color(0.3, 0.8, 0.3, 0.5)
			
			draw_node.draw_line(center_a, center_b, line_color, 1.0)

func _get_room_center(room) -> Vector2:
	var rect = room.tile_rect
	var center_tile = rect.position + rect.size / 2
	return tilemap.map_to_local(center_tile)

func _get_wing_from_room_id(room_id: String) -> String:
	# Parse wing from room_id (e.g., "west_reading_room" -> "west")
	var parts = room_id.split("_")
	if parts.size() > 0:
		var first = parts[0].to_lower()
		if first in WING_COLORS:
			return first
	
	# Check for known entrance rooms
	if "lobby" in room_id or "entrance" in room_id or "foyer" in room_id:
		return "entrance"
	
	return "default"

# ============================================================================
# PERFORMANCE PANEL
# ============================================================================

func _build_perf_panel() -> void:
	if not DebugConfig.SHOW_PERF_OVERLAY:
		return

	perf_panel = PanelContainer.new()
	perf_panel.name = "PerfPanel"
	perf_panel.anchors_preset = Control.PRESET_TOP_RIGHT
	perf_panel.anchor_left = 1.0
	perf_panel.anchor_right = 1.0
	perf_panel.anchor_top = 0.0
	perf_panel.anchor_bottom = 0.0
	perf_panel.offset_left = -280
	perf_panel.offset_right = -8
	perf_panel.offset_top = 8
	perf_panel.offset_bottom = 260
	perf_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE

	# Semi-transparent dark background
	var style = StyleBoxFlat.new()
	style.bg_color = Color(0.05, 0.05, 0.1, 0.85)
	style.border_color = Color(0.4, 0.35, 0.25, 0.6)
	style.set_border_width_all(1)
	style.set_corner_radius_all(4)
	style.set_content_margin_all(8)
	perf_panel.add_theme_stylebox_override("panel", style)

	var vbox = VBoxContainer.new()
	vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE

	# Header
	var header = Label.new()
	header.text = "PERFORMANCE"
	header.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	header.add_theme_font_size_override("font_size", 11)
	header.add_theme_color_override("font_color", Color(0.9, 0.8, 0.5))
	vbox.add_child(header)

	# Separator
	var sep = HSeparator.new()
	vbox.add_child(sep)

	# Scope timings
	perf_label = RichTextLabel.new()
	perf_label.bbcode_enabled = true
	perf_label.fit_content = true
	perf_label.scroll_active = false
	perf_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	perf_label.add_theme_font_size_override("normal_font_size", 10)
	perf_label.add_theme_font_size_override("bold_font_size", 10)
	perf_label.add_theme_color_override("default_color", Color(0.85, 0.85, 0.85))
	vbox.add_child(perf_label)

	# Separator
	var sep2 = HSeparator.new()
	vbox.add_child(sep2)

	# Memory stats
	mem_label = RichTextLabel.new()
	mem_label.bbcode_enabled = true
	mem_label.fit_content = true
	mem_label.scroll_active = false
	mem_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	mem_label.add_theme_font_size_override("normal_font_size", 10)
	mem_label.add_theme_font_size_override("bold_font_size", 10)
	mem_label.add_theme_color_override("default_color", Color(0.75, 0.8, 0.85))
	vbox.add_child(mem_label)

	perf_panel.add_child(vbox)
	add_child(perf_panel)
	perf_panel.visible = false

	# Connect to PerfMon updates
	var perf_mon = get_node_or_null("/root/PerfMon")
	if perf_mon and perf_mon.has_signal("profiling_updated"):
		perf_mon.profiling_updated.connect(_on_profiling_updated)

	var mem_mon = get_node_or_null("/root/MemMon")
	if mem_mon and mem_mon.has_signal("memory_updated"):
		mem_mon.memory_updated.connect(_on_memory_updated)


func _on_profiling_updated(data: Dictionary) -> void:
	if not is_overlay_visible or not perf_label:
		return

	# Sort scopes by avg_usec descending, take top N
	var entries: Array = []
	for scope_name in data.keys():
		var d = data[scope_name]
		entries.append({ "name": scope_name, "avg": d.avg_usec, "max": d.max_usec, "last": d.last_usec })

	entries.sort_custom(func(a, b): return a.avg > b.avg)

	var top_n = mini(entries.size(), DebugConfig.PERF_OVERLAY_TOP_N)
	var lines: PackedStringArray = []
	lines.append("[b]Top %d Scopes[/b]" % top_n)
	lines.append("")

	for i in range(top_n):
		var e = entries[i]
		# Color-code: green < 2ms, yellow 2-8ms, red > 8ms
		var color_tag: String
		if e.avg < 2000:
			color_tag = "color=#88cc88"
		elif e.avg < 8000:
			color_tag = "color=#cccc66"
		else:
			color_tag = "color=#cc6666"

		lines.append("[%s]%s[/color]" % [color_tag, e.name])
		lines.append("  avg: %.1f us | max: %d us | last: %d us" % [e.avg, e.max, e.last])

	if entries.size() == 0:
		lines.append("[color=#666666]No scopes recorded[/color]")

	perf_label.text = "\n".join(lines)


func _on_memory_updated(data: Dictionary) -> void:
	if not is_overlay_visible or not mem_label:
		return

	var lines: PackedStringArray = []
	lines.append("[b]Memory[/b]")
	lines.append("Nodes: %d  |  Orphans: %d" % [
		data.get("node_count", 0), data.get("orphan_nodes", 0)])
	lines.append("Static: %.1f MB  |  VRAM: %.1f MB" % [
		data.get("static_mem_mb", 0.0), data.get("video_mem_mb", 0.0)])
	lines.append("FPS: %d  |  Frame: %.1f ms" % [
		data.get("fps", 0), data.get("frame_time_msec", 0.0)])

	mem_label.text = "\n".join(lines)


# ============================================================================
# DRAW NODE SETUP
# ============================================================================

class RoomDebugDrawNode extends Node2D:
	var overlay: RoomDebugOverlay
	
	func _draw():
		if overlay:
			overlay._draw_overlay()

func _notification(what):
	if what == NOTIFICATION_READY:
		# Replace basic Node2D with our custom drawing node
		if draw_node:
			var custom_draw = RoomDebugDrawNode.new()
			custom_draw.overlay = self
			custom_draw.name = "RoomDebugDraw"
			custom_draw.z_index = 100
			
			var parent = draw_node.get_parent()
			if parent:
				var index = draw_node.get_index()
				parent.remove_child(draw_node)
				draw_node.queue_free()
				parent.add_child(custom_draw)
				parent.move_child(custom_draw, index)
				draw_node = custom_draw
