extends Node
class_name CameraZoomController

## Camera Zoom Controller for Estate Map editing and exploration
## Attach to any node with a Camera2D child, or set camera_path
##
## Controls:
##   Mouse Wheel: Zoom in/out
##   +/= Key: Zoom in
##   -/_ Key: Zoom out
##   0 Key: Reset to default zoom
##   Home Key: Fit entire map in view (if tilemap available)
##
## Can be toggled on/off via signal or direct call

# Configuration
@export var camera_path: NodePath = "Camera2D"
@export var min_zoom: float = 0.1  # Most zoomed out
@export var max_zoom: float = 2.0   # Most zoomed in
@export var default_zoom: float = 0.7
@export var zoom_step: float = 0.1  # Per key press
@export var scroll_zoom_step: float = 0.05  # Per mouse wheel tick
@export var zoom_smoothing: float = 10.0  # Higher = snappier

# Runtime state
var camera: Camera2D
var target_zoom: float
var is_enabled: bool = true

# Optional map reference for "fit to map" feature.
# Whatever is in group "tilemap": a Palace_Map root (preferred) or a plain TileMap.
var tilemap: Node2D

func _ready():
	# Try to find camera
	if camera_path:
		camera = get_node_or_null(camera_path)
	
	if not camera:
		camera = get_parent().get_node_or_null("Camera2D")
	
	if not camera:
		push_warning("CameraZoomController: No Camera2D found!")
		set_process(false)
		set_process_input(false)
		return
	
	# Initialize zoom
	target_zoom = default_zoom
	camera.zoom = Vector2(target_zoom, target_zoom)
	
	# Find tilemap for fit-to-map feature
	tilemap = get_tree().get_first_node_in_group("tilemap")
	
	# Subscribe to toggle signal if SignalBus exists
	if Engine.has_singleton("Signals") or has_node("/root/Signals"):
		var signals_node = get_node_or_null("/root/Signals")
		if signals_node and signals_node.has_method("subscribe"):
			signals_node.subscribe("camera.zoom.toggle", _on_zoom_toggle, self)
			signals_node.subscribe("camera.zoom.set", _on_zoom_set, self)

func _process(delta):
	if not camera or not is_enabled:
		return
	
	# Smooth zoom interpolation
	var current = camera.zoom.x
	if abs(current - target_zoom) > 0.001:
		var new_zoom = lerp(current, target_zoom, zoom_smoothing * delta)
		camera.zoom = Vector2(new_zoom, new_zoom)

func _input(event):
	if not is_enabled or not camera:
		return
	
	# Mouse wheel zoom
	if event is InputEventMouseButton:
		if event.pressed:
			match event.button_index:
				MOUSE_BUTTON_WHEEL_UP:
					zoom_in(scroll_zoom_step)
					get_viewport().set_input_as_handled()
				MOUSE_BUTTON_WHEEL_DOWN:
					zoom_out(scroll_zoom_step)
					get_viewport().set_input_as_handled()
	
	# Keyboard zoom controls
	if event is InputEventKey and event.pressed:
		match event.keycode:
			KEY_EQUAL, KEY_KP_ADD:  # + key (with or without shift)
				zoom_in(zoom_step)
				get_viewport().set_input_as_handled()
			KEY_MINUS, KEY_KP_SUBTRACT:  # - key
				zoom_out(zoom_step)
				get_viewport().set_input_as_handled()
			KEY_0, KEY_KP_0:  # Reset zoom
				reset_zoom()
				get_viewport().set_input_as_handled()
			KEY_HOME:  # Fit map in view
				fit_to_map()
				get_viewport().set_input_as_handled()

# ============================================================================
# ZOOM CONTROLS
# ============================================================================

func zoom_in(amount: float = zoom_step):
	"""Zoom in (increase zoom value = closer view)"""
	set_zoom(target_zoom + amount)

func zoom_out(amount: float = zoom_step):
	"""Zoom out (decrease zoom value = wider view)"""
	set_zoom(target_zoom - amount)

func set_zoom(new_zoom: float, instant: bool = false):
	"""Set zoom level with optional instant snap"""
	target_zoom = clamp(new_zoom, min_zoom, max_zoom)
	
	if instant and camera:
		camera.zoom = Vector2(target_zoom, target_zoom)
	
	# Publish zoom changed event
	_publish_zoom_changed()

func reset_zoom():
	"""Reset to default zoom level"""
	set_zoom(default_zoom)

func fit_to_map():
	"""Calculate zoom to fit entire tilemap in view"""
	# The map instance is replaced on transfers, so re-resolve it
	tilemap = get_tree().get_first_node_in_group("tilemap")
	if not tilemap or not camera:
		reset_zoom()
		return
	
	# Get map bounds in the map node's local pixel space
	var map_size: Vector2
	var map_center_local: Vector2
	if "map_size" in tilemap and "tile_px" in tilemap:
		# Palace_Map root
		map_size = Vector2(tilemap.map_size * tilemap.tile_px)
		map_center_local = map_size / 2.0
	elif tilemap is TileMap:
		var used_rect = tilemap.get_used_rect()
		if used_rect.size == Vector2i.ZERO:
			reset_zoom()
			return
		var tile_size = tilemap.tile_set.tile_size if tilemap.tile_set else Vector2i(48, 48)
		map_size = Vector2(used_rect.size) * Vector2(tile_size)
		map_center_local = tilemap.map_to_local(used_rect.position + used_rect.size / 2)
	else:
		reset_zoom()
		return
	
	# Get viewport size
	var viewport_size = get_viewport().get_visible_rect().size
	
	# Calculate zoom to fit with some padding
	var padding = 1.1  # 10% padding
	var zoom_x = viewport_size.x / (map_size.x * padding)
	var zoom_y = viewport_size.y / (map_size.y * padding)
	
	# Use the smaller zoom to ensure entire map fits
	var fit_zoom = min(zoom_x, zoom_y)
	set_zoom(clamp(fit_zoom, min_zoom, max_zoom))
	
	# Optionally center on map
	var map_center = tilemap.to_global(map_center_local)
	if camera.get_parent() is CharacterBody2D:
		# If camera is on player, we can't move it directly
		pass
	else:
		camera.global_position = map_center

func get_current_zoom() -> float:
	"""Get current zoom level"""
	return target_zoom

func get_zoom_percentage() -> int:
	"""Get zoom as percentage (100% = default)"""
	return int((target_zoom / default_zoom) * 100)

# ============================================================================
# TOGGLE & ENABLE
# ============================================================================

func enable():
	"""Enable zoom controls"""
	is_enabled = true

func disable():
	"""Disable zoom controls"""
	is_enabled = false

func toggle():
	"""Toggle zoom controls on/off"""
	is_enabled = not is_enabled

# ============================================================================
# SIGNAL HANDLERS
# ============================================================================

func _on_zoom_toggle(_payload: Dictionary):
	toggle()

func _on_zoom_set(payload: Dictionary):
	var zoom_level = payload.get("zoom", default_zoom)
	var instant = payload.get("instant", false)
	set_zoom(zoom_level, instant)

func _publish_zoom_changed():
	"""Notify other systems of zoom change"""
	var signals_node = get_node_or_null("/root/Signals")
	if signals_node and signals_node.has_method("publish"):
		signals_node.publish("camera.zoom.changed", {
			"zoom": target_zoom,
			"percentage": get_zoom_percentage()
		})