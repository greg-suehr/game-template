extends Resource
class_name GhostDefinition

## Resource defining a ghost's visual and behavior properties
## Can be shared across multiple incursions if desired

# ============================================================================
# IDENTITY
# ============================================================================

@export var ghost_id: String = ""
@export var display_name: String = ""
@export var ghost_type: Ghost.GhostType = Ghost.GhostType.WANDERER;

# ============================================================================
# VISUAL PROPERTIES
# ============================================================================

@export_group("Appearance")
@export var sprite_sheet: Texture2D  # Ghost sprite
@export var animation_frames: int = 4
@export var tint_color: Color = Color(0.7, 0.7, 1.0, 0.6)  # Ghostly blue tint
@export var glow_intensity: float = 0.5
@export var particle_effect: PackedScene  # Optional trailing particles

# ============================================================================
# AUDIO
# ============================================================================

@export_group("Audio")
@export var ambient_sound: AudioStream  # Whispering, moaning, etc.
@export var aggro_sound: AudioStream
@export var defeat_sound: AudioStream

# ============================================================================
# COMBAT STATS
# ============================================================================

@export_group("Combat")
@export var max_health: int = 30
@export var movement_speed: float = 50.0
@export var damage_per_hit: int = 5
@export var attack_cooldown: float = 2.0

# ============================================================================
# BEHAVIOR PARAMETERS
# ============================================================================

@export_group("Behavior")
@export var awareness_radius: float = 150.0
@export var chase_radius: float = 300.0  # How far they'll pursue
@export var return_to_patrol_time: float = 5.0  # Seconds before giving up chase
@export var idle_pause_duration: float = 2.0  # Time spent at waypoints
