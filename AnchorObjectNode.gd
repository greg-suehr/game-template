extends Area2D
class_name AnchorObjectNode

## Interactive anchor object that ghosts are bound to
## Player must discover clues before being able to access

signal anchor_interacted(incursion_id: String)
signal anchor_examined(incursion_id: String)

# ============================================================================
# CONFIGURATION
# ============================================================================

var incursion_id: String = ""
var object_id: String = ""
var display_name: String = "Mysterious Object"
@export_multiline var description: String = ""
var required_clues: int = 2

# ============================================================================
# STATE
# ============================================================================

var is_unlocked: bool = false
var player_in_range: bool = false

# ============================================================================
# VISUAL
# ============================================================================

@onready var sprite = $Sprite2D
@onready var glow_effect = $GlowEffect
@onready var prompt_label = $PromptLabel

# ============================================================================
# LIFECYCLE
# ============================================================================

func _ready():
	add_to_group("anchor_objects")
	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)
	setup_visuals()
	update_unlock_status()

func _process(_delta):
	# Check for player interaction
	if player_in_range and Input.is_action_just_pressed("interact"):
		on_interact()
	
	# Update visual state
	if glow_effect:
		glow_effect.visible = is_unlocked

func setup_visuals():
	"""Initialize visual components"""
	if not sprite:
		sprite = Sprite2D.new()
		add_child(sprite)
		# TODO: Load appropriate sprite based on object_id
	
	if not glow_effect:
		glow_effect = CPUParticles2D.new()
		add_child(glow_effect)
		glow_effect.emitting = true
		glow_effect.amount = 20
		glow_effect.lifetime = 1.5
		glow_effect.emission_shape = CPUParticles2D.EMISSION_SHAPE_SPHERE
		glow_effect.emission_sphere_radius = 20
		glow_effect.color = Color(1.0, 1.0, 0.8, 0.4)  # Soft yellow
		glow_effect.visible = false
	
	if not prompt_label:
		prompt_label = Label.new()
		add_child(prompt_label)
		prompt_label.position = Vector2(-40, -60)
		prompt_label.size = Vector2(80, 20)
		prompt_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		prompt_label.add_theme_font_size_override("font_size", 12)
		prompt_label.visible = false

# ============================================================================
# CONFIGURATION
# ============================================================================

func configure_from_state():
	"""Configure from IncursionDefinition resource"""
	update_unlock_status()

# ============================================================================
# INTERACTION
# ============================================================================

func _on_body_entered(body):
	"""Player entered interaction range"""
	if body.is_in_group("player"):
		player_in_range = true
		update_prompt_visibility()

func _on_body_exited(body):
	"""Player left interaction range"""
	if body.is_in_group("player"):
		player_in_range = false
		update_prompt_visibility()

func on_interact():
	"""Player interacted with anchor object"""
	update_unlock_status()
	
	if is_unlocked:
		# Show resolution dialogue
		emit_signal("anchor_interacted", incursion_id)
		show_resolution_dialogue()
	else:
		# Show locked message
		emit_signal("anchor_examined", incursion_id)
		show_locked_message()

func update_unlock_status():
	"""Check if player has found enough clues to unlock"""
	return true # TODO

func update_prompt_visibility():
	"""Update interaction prompt"""
	if not prompt_label:
		return
	
	if player_in_range:
		if is_unlocked:
			prompt_label.text = "[E] Examine %s" % display_name
		else:
			prompt_label.text = "[E] Examine"
		prompt_label.visible = true
	else:
		prompt_label.visible = false

# ============================================================================
# UI INTEGRATION
# ============================================================================

func show_resolution_dialogue():
	"""Display resolution options to player"""
	# This should trigger a UI panel with dialogue choices
	Signals.publish("incursion.anchor_activated", {
		"incursion_id": incursion_id,
		"object_id": object_id,
		"display_name": display_name,
		"description": description
	})
	print("AnchorObject: Activated resolution dialogue for '%s'" % incursion_id)

func show_locked_message():
	"""Show message about needing more clues"""
	var clues_found = 0
	var clues_needed = required_clues - clues_found
	
	Signals.publish("ui.message.show", {
		"text": "You need to investigate the room more carefully. (%d more clues needed)" % clues_needed,
		"duration": 3.0
	})
	print("AnchorObject: Player needs %d more clues" % clues_needed)
