extends Area2D
class_name ClueMarker

## Interactive clue that reveals part of the incursion's story
## Marks as discovered in IncursionState when examined

signal clue_discovered(incursion_id: String, clue_index: int)

# ============================================================================
# CONFIGURATION
# ============================================================================

var incursion_id: String = ""
var clue_index: int = 0
@export_multiline var description: String = ""

# ============================================================================
# STATE
# ============================================================================

var is_discovered: bool = false
var player_in_range: bool = false

# ============================================================================
# VISUAL
# ============================================================================

@onready var sprite = $Sprite2D
@onready var hint_glow = $HintGlow
@onready var prompt_label = $PromptLabel

# Hint visibility control
var hint_visible_distance: float = 100.0
var player_ref: Node2D = null

# ============================================================================
# LIFECYCLE
# ============================================================================

func _ready():
	add_to_group("clue_markers")
	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)
	setup_visuals()
	call_deferred("find_player_reference")
	
	# Check if already discovered
	if IncursionState:
		var discovered_list = IncursionState.discovered_clues.get(incursion_id, [])
		is_discovered = clue_index in discovered_list
		if is_discovered:
			set_discovered_appearance()
	print("Clue spawned at: ", global_position)

func find_player_reference(): 
	"""Find player for distance-based hints"""
	player_ref = get_tree().get_first_node_in_group("player")

func _process(_delta):
	# Check for interaction
	if player_in_range and not is_discovered and Input.is_action_just_pressed("interact"):
		on_examine()
	
	# Update hint glow based on player distance
	if hint_glow and player_ref and not is_discovered:
		var distance = global_position.distance_to(player_ref.global_position)
		hint_glow.visible = distance < hint_visible_distance

func setup_visuals():
	"""Initialize visual components"""
	if not sprite:
		sprite = Sprite2D.new()
		add_child(sprite)
		# TODO: Different sprites for different clue types
		# For now, use a simple marker
	
	if not hint_glow:
		hint_glow = CPUParticles2D.new()
		add_child(hint_glow)
		hint_glow.emitting = true
		hint_glow.amount = 10
		hint_glow.lifetime = 2.0
		hint_glow.emission_shape = CPUParticles2D.EMISSION_SHAPE_SPHERE
		hint_glow.emission_sphere_radius = 15
		hint_glow.color = Color(0.8, 0.9, 1.0, 0.3)  # Subtle blue
		hint_glow.visible = false
	
	if not prompt_label:
		prompt_label = Label.new()
		add_child(prompt_label)
		prompt_label.position = Vector2(-40, -40)
		prompt_label.size = Vector2(80, 20)
		prompt_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		prompt_label.add_theme_font_size_override("font_size", 10)
		prompt_label.visible = false

# ============================================================================
# CONFIGURATION
# ============================================================================

func configure(p_incursion_id: String, p_clue_index: int, p_description: String):
	"""Configure clue marker"""
	incursion_id = p_incursion_id
	clue_index = p_clue_index
	description = p_description
	
	print("ClueMarker: Configured clue %d for incursion '%s'" % [clue_index, incursion_id])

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

func on_examine():
	"""Player examined this clue"""
	if is_discovered:
		return
	
	# Mark as discovered
	is_discovered = true
	if IncursionState:
		IncursionState.discover_clue(incursion_id, clue_index)
	
	# Emit signal
	emit_signal("clue_discovered", incursion_id, clue_index)
	
	# Update visuals
	set_discovered_appearance()
	
	# Show clue content to player
	show_clue_description()
	
	print("ClueMarker: Clue %d discovered for incursion '%s'" % [clue_index, incursion_id])

func update_prompt_visibility():
	"""Update interaction prompt"""
	if not prompt_label:
		return
	
	if player_in_range and not is_discovered:
		prompt_label.text = "[E] Investigate"
		prompt_label.visible = true
	else:
		prompt_label.visible = false

func set_discovered_appearance():
	"""Change appearance to show clue has been found"""
	if sprite:
		sprite.modulate = Color(0.6, 0.6, 0.6, 0.6)  # Faded
	if hint_glow:
		hint_glow.visible = false

# ============================================================================
# UI INTEGRATION
# ============================================================================

func show_clue_description():
	"""Display clue content to player"""
	Signals.publish("incursion.clue_examined", {
		"incursion_id": incursion_id,
		"clue_index": clue_index,
		"description": description
	})
	
	# Also show as temporary message
	Signals.publish("ui.message.show", {
		"text": "Clue discovered: %s" % description,
		"duration": 5.0
	})
