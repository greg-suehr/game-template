extends Node
class_name NavigationMapBuilder

## Builds a NavigationRegion2D for the currently loaded Palace map.
##
## - Finds the map via group "tilemap" (Palace_Map root).
## - Walkable outline = the map's full rect (map_size * tile_px).
## - Obstacles come from the map's own TileMap collision tiles (static colliders), so
##   pillars/rails/walls painted on the Collision layer are carved out automatically.
## - Call rebuild_navigation() whenever the loaded map changes, or publish "map.changed".

const SOURCE_GROUP := "navigation_source_tilemap"

## Extra inset from the map edge, in tiles. 0 is right for palace maps (walls are tiles
## inside the map and are covered by the Collision layer).
@export var edge_padding_tiles: int = 0
## Roughly half the player's collision width (the Librarian shape is 24 wide).
@export var agent_radius: float = 12.0

var tilemap  # the Palace_Map root (group "tilemap"); untyped on purpose
var navigation_region: NavigationRegion2D


func _ready():
	# Wait for the map and other systems to initialize
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().process_frame

	Signals.subscribe("map.changed", _on_map_changed, self)
	build_navigation_regions()


func build_navigation_regions():
	"""Build a navigation region for the currently loaded map"""
	tilemap = get_tree().get_first_node_in_group("tilemap")
	if not tilemap:
		push_error("NavigationMapBuilder: no node in group 'tilemap' (is a Palace_Map loaded?)")
		return
	if not ("map_size" in tilemap and "tile_px" in tilemap):
		push_error("NavigationMapBuilder: 'tilemap' node has no map_size/tile_px (expected Palace_Map.gd)")
		return

	var tile_px: int = tilemap.tile_px
	var size_px := Vector2(tilemap.map_size * tile_px)

	navigation_region = NavigationRegion2D.new()
	navigation_region.name = "NavigationRegion"
	get_parent().add_child(navigation_region)

	var nav_poly := NavigationPolygon.new()
	nav_poly.agent_radius = agent_radius
	nav_poly.parsed_geometry_type = NavigationPolygon.PARSED_GEOMETRY_STATIC_COLLIDERS
	nav_poly.source_geometry_mode = NavigationPolygon.SOURCE_GEOMETRY_GROUPS_WITH_CHILDREN
	nav_poly.source_geometry_group_name = SOURCE_GROUP

	# Walkable outline: the whole map rect (optionally inset), converted into region space
	var pad := float(edge_padding_tiles * tile_px)
	var tl := Vector2(pad, pad)
	var br := size_px - Vector2(pad, pad)
	var corners := [tl, Vector2(br.x, tl.y), br, Vector2(tl.x, br.y)]
	var outline := PackedVector2Array()
	for corner in corners:
		outline.append(navigation_region.to_local(tilemap.to_global(corner)))
	nav_poly.add_outline(outline)

	navigation_region.navigation_polygon = nav_poly

	# Tell the baker where to read obstacles from: the map's TileMap collision tiles
	var source_tilemap = tilemap.get_tilemap() if tilemap.has_method("get_tilemap") else null
	if source_tilemap:
		source_tilemap.add_to_group(SOURCE_GROUP)
	else:
		push_warning("NavigationMapBuilder: map has no TileMap; navigation will ignore obstacles")

	navigation_region.bake_navigation_polygon()


func create_obstacle_around_point(center: Vector2, size: Vector2) -> PackedVector2Array:
	"""Create a rectangular obstacle polygon"""
	var obstacle = PackedVector2Array()
	var half_size = size / 2

	obstacle.append(center + Vector2(-half_size.x, -half_size.y))
	obstacle.append(center + Vector2(half_size.x, -half_size.y))
	obstacle.append(center + Vector2(half_size.x, half_size.y))
	obstacle.append(center + Vector2(-half_size.x, half_size.y))

	return obstacle


func rebuild_navigation():
	"""Rebuild navigation mesh (call after the loaded map changes)"""
	if navigation_region and is_instance_valid(navigation_region):
		navigation_region.queue_free()
		navigation_region = null
		await get_tree().process_frame
	build_navigation_regions()


# Signal handler: publish "map.changed" after swapping maps to rebuild navigation
func _on_map_changed(_payload: Dictionary):
	rebuild_navigation()
