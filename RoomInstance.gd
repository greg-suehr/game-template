extends Node
class_name RoomInstance

# RoomInstance - Tracking object for a loaded room's state and references
# Stores references to the scene instance, LOD components, and entities

enum RoomLoadState {
	UNLOADED,       # Not in memory, not visible
	QUEUED,         # Scheduled for loading
	LOADING,        # Async load in progress
	LOADED_FULL,    # Fully loaded with entities
	LOADED_LOD,     # Loaded but low-detail rendering
	BUFFERED,       # Loaded but outside active range (kept warm)
	UNLOADING       # Async unload in progress
}

# Core identifiers
var room_id: String

# Loading state
var load_state: RoomLoadState
var load_priority: int = 0
var last_access_time: float = 0.0

# Scene references
var scene_instance: Node2D  # The instantiated room scene
var entities: Array[Node] = []  # Guests, staff, furniture in this room

# LOD system components
var lod_viewport: SubViewport = null  # For low-res rendering
var lod_sprite: Sprite2D = null  # Displays low-res texture
var current_lod: int = -1  # RoomLODManager.RoomLODState enum value

# Buffer pool management
var buffer_cooldown: float = 0.0
