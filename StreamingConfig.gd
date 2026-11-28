class_name StreamingConfig
extends Resource

@export_group("Loading Zones")
@export var zone_immediate_distance: float = 0
@export var zone_near_distance: float = 3.0
@export var zone_medium_distance: float = 10.0
@export var zone_far_distance: float = 20.0

@export_group("Buffer Pool")
@export var buffer_pool_size: int = 8
@export var buffer_cooldown: float = 5.0
@export var memory_budget_mb: float = 512.0

@export_group("LOD")
@export var lod_full_distance: float = 5.0
@export var lod_low_distance: float = 15.0
@export var lod_viewport_size: Vector2i = Vector2i(256, 256)

@export_group("Performance")
@export var max_concurrent_loads: int = 2
@export var streaming_update_interval: int = 15
@export var lod_update_interval: int = 10
@export var buffer_cleanup_interval: int = 120

@export_group("Debug")
@export var enable_debug_overlay: bool = false
@export var enable_debug_zones: bool = false
@export var enable_performance_logging: bool = false