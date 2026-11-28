extends Node2D
## Root of a converted RPG Maker map. Re-emits the transfer events found under "Events".
##
## Also acts as the "tilemap" for the rest of the game: it joins group "tilemap" and
## answers the TileMap-style queries (world_to_room, map_to_local, local_to_map, ...) that
## RoomStreamingManager, LibrarianController, NavigationMapBuilder etc. expect.
##
## Model: one map = one EstateMap room (room_id), map-local tile coordinates, map instanced
## at world origin, one map loaded at a time.

signal transfer_requested(target_scene: String, target_tile: Vector2i, facing: Vector2)

const COLLISION_LAYER := 5

@export var map_id: int = 0
@export var map_size: Vector2i = Vector2i.ZERO
@export var tile_px: int = 48
## EstateMap room this map is bound to. Its tile_rect must be Rect2i(0, 0, map_size).
@export var room_id: String = ""


func _ready() -> void:
	add_to_group("tilemap")
	for event in $Events.get_children():
		if event.has_signal("transfer_requested"):
			event.transfer_requested.connect(
				func(scene: String, tile: Vector2i, facing: Vector2) -> void:
					transfer_requested.emit(scene, tile, facing))
	_validate_room_binding()


# ---------------------------------------------------------------------------
# Tile <-> space conversion
# ---------------------------------------------------------------------------

## Centre of a map tile, in this node's local space.
func tile_to_local(tile: Vector2i) -> Vector2:
	return (Vector2(tile) + Vector2(0.5, 0.5)) * tile_px


func local_to_tile(pos: Vector2) -> Vector2i:
	return Vector2i((pos / tile_px).floor())


## TileMap-compatible aliases (the map's TileMap child sits at this node's origin).
func map_to_local(tile: Vector2i) -> Vector2:
	return tile_to_local(tile)


func local_to_map(pos: Vector2) -> Vector2i:
	return local_to_tile(pos)


## The actual TileMap node (used e.g. as navigation source geometry).
func get_tilemap() -> TileMap:
	return get_node_or_null("TileMap") as TileMap


# ---------------------------------------------------------------------------
# Room lookup (the "tilemap contract")
# ---------------------------------------------------------------------------

## The EstateMap room this map is bound to (null if unbound/unknown).
func get_room() -> Room:
	if room_id == "":
		return null
	return EstateMap.get_room(room_id)


func is_tile_in_map(tile: Vector2i) -> bool:
	return tile.x >= 0 and tile.y >= 0 and tile.x < map_size.x and tile.y < map_size.y


## Room at a map-local tile. With one-map-one-room this is the bound room, or null when
## the tile is outside the map.
func get_room_at_position(tile: Vector2i) -> Room:
	if not is_tile_in_map(tile):
		return null
	return get_room()


func world_to_room(world_pos: Vector2) -> Room:
	return get_room_at_position(local_to_tile(to_local(world_pos)))


func _validate_room_binding() -> void:
	if room_id == "":
		push_warning("Palace_Map '%s': room_id is not set, room lookups will return null." % name)
		return
	var room := EstateMap.get_room(room_id)
	if room == null:
		push_warning("Palace_Map '%s': room_id '%s' does not exist in EstateMap." % [name, room_id])
		return
	var expected := Rect2i(Vector2i.ZERO, map_size)
	if room.tile_rect != expected:
		push_warning("Palace_Map '%s': EstateMap room '%s' tile_rect %s != map rect %s. Update EstateMap." % [name, room_id, room.tile_rect, expected])


# ---------------------------------------------------------------------------
# Debug
# ---------------------------------------------------------------------------

## The Collision layer is invisible by default; this overlays it for debugging.
func set_collision_visible(on: bool) -> void:
	$TileMap.set_layer_modulate(COLLISION_LAYER, Color(1, 1, 1, 0.6 if on else 0.0))
