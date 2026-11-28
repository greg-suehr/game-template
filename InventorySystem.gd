# res://Autoload/InventorySystem.gd
extends Node

## Handles inventory logic, validation, and operations
## Works with InventoryState for data storage

@onready var inventory = InventoryState

# ============================================================================
# ITEM USAGE
# ============================================================================

func use_item(item_id: String, context: Dictionary = {}) -> bool:
	"""
	Use an item based on current game context
	context = {
		"game_state": "DAY" | "NIGHT" | "ADMIN",
		"target_position": Vector2i (for placement),
		"target_entity": Node (for targeted items)
	}
	"""
	var item_def = inventory.get_item_definition(item_id)
	if not item_def or not inventory.has_item(item_id):
		return false
	
	var game_state = context.get("game_state", GameManager.get_current_state_name())
	
	# Check if item can be used in this context
	if not item_def.can_use_in_context(game_state):
		push_warning("InventorySystem: Cannot use %s in %s context" % [item_id, game_state])
		return false
	
	# Route to appropriate handler
	match item_def.category:
		ItemDefinition.ItemCategory.CONSUMABLE:
			return _use_consumable(item_def, context)
		ItemDefinition.ItemCategory.KEY_ITEM:
			return _use_key_item(item_def, context)
		ItemDefinition.ItemCategory.FURNITURE, ItemDefinition.ItemCategory.FIXTURE, ItemDefinition.ItemCategory.EQUIPMENT:
			return _use_placeable(item_def, context)
		ItemDefinition.ItemCategory.RARE_BOOK:
			return _use_rare_book(item_def, context)
		ItemDefinition.ItemCategory.QUEST_ITEM:
			return _use_quest_item(item_def, context)
		_:
			return false

func _use_consumable(item_def: ItemDefinition, context: Dictionary) -> bool:
	"""Handle consumable item usage (combat items, potions, etc.)"""
	# Emit signal for combat system to handle
	Signals.publish("inventory.consumable.used", {
		"item_id": item_def.item_id,
		"item_def": item_def,
		"damage": item_def.combat_damage,
		"duration": item_def.combat_duration,
		"target": context.get("target_entity", null)
	})
	
	# Consume the item
	inventory.remove_item(item_def.item_id, 1)
	return true

func _use_key_item(item_def: ItemDefinition, _context: Dictionary) -> bool:
	"""Handle key item usage (unlocking doors, etc.)"""
	if item_def.grants_room_access != "":
		# Signal estate system to unlock room
		Signals.publish("estate.unlock_request", {
			"room_id": item_def.grants_room_access,
			"key_item": item_def.item_id
		})
		
		# Key items are not consumed
		return true
	
	return false

func _use_placeable(item_def: ItemDefinition, _context: Dictionary) -> bool:
	"""Handle furniture/fixture placement"""
	# Enter placement mode
	return inventory.start_placement(item_def.item_id)

func _use_rare_book(item_def: ItemDefinition, context: Dictionary) -> bool:
	var action = context.get("action", "examine")
	
	match action:
		"gift":
			var npc = context.get("target_npc", null)
			if npc:
				# Transfer to NPC (handled by relationship system)
				Signals.publish("relationship.gift_given", {
					"npc": npc,
					"item_id": item_def.item_id,
					"item_def": item_def
				})
				inventory.remove_item(item_def.item_id, 1)
				return true
		
		"examine":
			# Just show info, don't consume
			Signals.publish("inventory.item.examined", {
				"item_def": item_def
			})
			return true
	
	return false

func _use_quest_item(item_def: ItemDefinition, context: Dictionary) -> bool:
	"""Handle quest item usage"""
	# Quest items typically trigger quest progression
	Signals.publish("quest.item_used", {
		"quest_id": item_def.quest_id,
		"item_id": item_def.item_id,
		"context": context
	})
	
	# Whether consumed depends on quest logic
	return true

# ============================================================================
# VALIDATION
# ============================================================================

func can_place_item_at(item_id: String, tile_pos: Vector2i) -> bool:
	"""Check if item can be placed at tile position"""
	var item_def = inventory.get_item_definition(item_id)
	if not item_def or not item_def.is_placeable:
		return false
	
	# Check if tiles are available (not blocked)
	var tilemap = get_tree().get_first_node_in_group("tilemap")
	if not tilemap:
		return false
	
	# Check each tile in item's footprint
	for x in range(item_def.tile_size.x):
		for y in range(item_def.tile_size.y):
			var check_pos = tile_pos + Vector2i(x, y)
			
			# Check if tile is floor and not occupied
			if not _is_tile_placeable(tilemap, check_pos):
				return false
	
	# Check room restrictions
	if item_def.placement_restrictions.size() > 0:
		var room_id = _get_room_at_position(tile_pos)
		if not room_id in item_def.placement_restrictions:
			return false
	
	return true

func _is_tile_placeable(tilemap: TileMap, tile_pos: Vector2i) -> bool:
	"""Check if specific tile can have items placed on it"""
	# Get tile data
	var tile_data = tilemap.get_cell_tile_data(0, tile_pos)
	if not tile_data:
		return false
	
	# Check if it's floor and not blocked
	# This depends on your tilemap setup - adjust as needed
	return true

func _get_room_at_position(tile_pos: Vector2i) -> String:
	"""Get room ID at tile position"""
	# Query EstateMap for room at position
	for room in EstateMap.rooms.values():
		if room.contains_tile(tile_pos):
			return room.room_id
	return ""

# ============================================================================
# CATALOG INTEGRATION
# ============================================================================
	
func repair_item(item_id: String) -> bool:
	"""Placeholder"""
	var item_def = InventoryState.get_item_definition(item_id)
	if not item_def:
		return false
	else:
		return false
