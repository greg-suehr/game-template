extends Resource
class_name AnchorObject

## Resource defining an anchor object's properties and interactions

# ============================================================================
# IDENTITY
# ============================================================================

@export var object_id: String = ""
@export var display_name: String = ""
@export_multiline var description: String = ""

# ============================================================================
# APPEARANCE
# ============================================================================

@export_group("Visual")
@export var sprite_texture: Texture2D
@export var highlight_on_hover: bool = true
@export var glow_color: Color = Color(1.0, 1.0, 0.8, 0.4)  # Soft yellow glow

# ============================================================================
# INTERACTION
# ============================================================================

@export_group("Interaction")
@export var requires_clues_found: int = 0  # How many clues before accessible
@export var interaction_prompt: String = "Examine"
@export var locked_prompt: String = "Investigate the room first"

# ============================================================================
# RESOLUTION EFFECTS
# ============================================================================

@export_group("Resolution")
@export var can_be_destroyed: bool = true
@export var can_be_preserved: bool = true
@export var becomes_collectible: bool = false  # Saved to inventory?
@export var lore_value: int = 0  # For collectors
