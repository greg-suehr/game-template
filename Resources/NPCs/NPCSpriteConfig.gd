# res://Resources/NPCs/NPCSpriteConfig.gd
extends Resource
class_name NPCSpriteConfig

## Configuration for NPC spritesheet animations
## Defines how to load and configure AnimatedSprite2D for each NPC

# ============================================================================
# SPRITE CONFIGURATION
# ============================================================================

@export var npc_id: String = ""
@export var spritesheet_path: String = ""  # e.g., "res://assets/sprites/player.png"

# Spritesheet layout
@export var frame_size: Vector2i = Vector2i(32, 48)  # Size of each frame
@export var columns: int = 4  # Frames per row in spritesheet
@export var rows: int = 4     # Total rows in spritesheet

# Animation frame definitions
# Row index for each direction (0-indexed)
@export var walk_down_row: int = 0
@export var walk_left_row: int = 1
@export var walk_right_row: int = 2
@export var walk_up_row: int = 3

# Frames per animation
@export var walk_frames: int = 4
@export var idle_frame: int = 0  # Which frame in the walk cycle to use for idle

# Animation speed
@export var animation_fps: float = 8.0

# Sprite offset (for centering)
@export var sprite_offset: Vector2 = Vector2.ZERO

# ============================================================================
# SPRITEFRAMES GENERATION
# ============================================================================

func create_sprite_frames() -> SpriteFrames:
	"""Generate SpriteFrames resource from spritesheet"""
	var sprite_frames = SpriteFrames.new()
	
	# Load the spritesheet texture
	if not ResourceLoader.exists(spritesheet_path):
		push_warning("NPCSpriteConfig: Spritesheet not found: %s" % spritesheet_path)
		return sprite_frames
	
	var texture = load(spritesheet_path) as Texture2D
	if not texture:
		push_warning("NPCSpriteConfig: Failed to load texture: %s" % spritesheet_path)
		return sprite_frames
	
	# Remove default animation
	if sprite_frames.has_animation("default"):
		sprite_frames.remove_animation("default")
	
	# Create walk animations
	_add_walk_animation(sprite_frames, texture, "walk_down", walk_down_row)
	_add_walk_animation(sprite_frames, texture, "walk_left", walk_left_row)
	_add_walk_animation(sprite_frames, texture, "walk_right", walk_right_row)
	_add_walk_animation(sprite_frames, texture, "walk_up", walk_up_row)
	
	# Create idle animations (single frame from walk cycle)
	_add_idle_animation(sprite_frames, texture, "idle_down", walk_down_row)
	_add_idle_animation(sprite_frames, texture, "idle_left", walk_left_row)
	_add_idle_animation(sprite_frames, texture, "idle_right", walk_right_row)
	_add_idle_animation(sprite_frames, texture, "idle_up", walk_up_row)
	
	return sprite_frames

func _add_walk_animation(sprite_frames: SpriteFrames, texture: Texture2D, anim_name: String, row: int):
	"""Add a walking animation from a spritesheet row"""
	sprite_frames.add_animation(anim_name)
	sprite_frames.set_animation_speed(anim_name, animation_fps)
	sprite_frames.set_animation_loop(anim_name, true)
	
	for col in range(walk_frames):
		var atlas_texture = _create_atlas_texture(texture, col, row)
		sprite_frames.add_frame(anim_name, atlas_texture)

func _add_idle_animation(sprite_frames: SpriteFrames, texture: Texture2D, anim_name: String, row: int):
	"""Add an idle animation (single frame)"""
	sprite_frames.add_animation(anim_name)
	sprite_frames.set_animation_speed(anim_name, 1.0)
	sprite_frames.set_animation_loop(anim_name, false)
	
	var atlas_texture = _create_atlas_texture(texture, idle_frame, row)
	sprite_frames.add_frame(anim_name, atlas_texture)

func _create_atlas_texture(texture: Texture2D, col: int, row: int) -> AtlasTexture:
	"""Create an AtlasTexture for a specific frame"""
	var atlas = AtlasTexture.new()
	atlas.atlas = texture
	atlas.region = Rect2(
		col * frame_size.x,
		row * frame_size.y,
		frame_size.x,
		frame_size.y
	)
	return atlas
