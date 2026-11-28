extends CanvasLayer
class_name ZoomIndicatorHUD

## Minimal zoom level indicator for the corner of the screen
## Shows current zoom percentage and fades out when not changing

@export var fade_delay: float = 2.0  # Seconds before fading
@export var fade_duration: float = 0.5
@export var show_on_change_only: bool = true

var label: Label
var fade_timer: float = 0.0
var is_visible_state: bool = false

func _ready():
	# Create the label
	label = Label.new()
	label.name = "ZoomLabel"
	
	# Position in bottom-right corner
	label.anchor_left = 1.0
	label.anchor_right = 1.0
	label.anchor_top = 1.0
	label.anchor_bottom = 1.0
	label.offset_left = -120
	label.offset_right = -10
	label.offset_top = -40
	label.offset_bottom = -10
	
	# Style
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	label.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	label.add_theme_font_size_override("font_size", 14)
	label.add_theme_color_override("font_color", Color(1, 1, 1, 0.7))
	label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.5))
	label.add_theme_constant_override("shadow_offset_x", 1)
	label.add_theme_constant_override("shadow_offset_y", 1)
	
	add_child(label)
	
	# Subscribe to zoom changes
	var signals_node = get_node_or_null("/root/Signals")
	if signals_node and signals_node.has_method("subscribe"):
		signals_node.subscribe("camera.zoom.changed", _on_zoom_changed, self)
	
	# Start hidden if show_on_change_only
	if show_on_change_only:
		label.modulate.a = 0.0
	else:
		label.text = "Zoom: 100%"
		label.modulate.a = 1.0

func _process(delta):
	if not show_on_change_only:
		return
	
	# Handle fade out timer
	if is_visible_state and fade_timer > 0:
		fade_timer -= delta
		if fade_timer <= 0:
			_start_fade_out()

func _on_zoom_changed(payload: Dictionary):
	var percentage = payload.get("percentage", 100)
	label.text = "Zoom: %d%%" % percentage
	
	if show_on_change_only:
		# Show and reset fade timer
		_show_label()
		fade_timer = fade_delay

func _show_label():
	is_visible_state = true
	var tween = create_tween()
	tween.tween_property(label, "modulate:a", 1.0, 0.1)

func _start_fade_out():
	is_visible_state = false
	var tween = create_tween()
	tween.tween_property(label, "modulate:a", 0.0, fade_duration)

# Manual control for persistent display
func show_persistent():
	show_on_change_only = false
	label.modulate.a = 1.0

func show_on_change():
	show_on_change_only = true
	if fade_timer <= 0:
		label.modulate.a = 0.0