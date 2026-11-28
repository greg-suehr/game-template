# res://Autoload/InventoryState.gd
extends Node

## Tracks all items owned by the player
## This is the single source of truth for inventory contents

# Item storage: Dictionary[item_id: String, quantity: int]
var owned_items: Dictionary = {}

# Quick-access slots for get_item_definitionnight cycle (limited slots for combat items)
const MAX_QUICK_SLOTS = 6
var quick_slots: Array = []  # Array of item_ids

# Active placement state (when player is placing furniture)
var active_placement_item: String = ""  # item_id being placed

# Item catalog (loaded from resources)
var item_catalog: Dictionary = {}  # item_id -> ItemDefinition

# ============================================================================
# INITIALIZATION
# ============================================================================

func _ready():
	load_item_catalog()
	initialize_quick_slots()

func load_item_catalog():
	"""Load all ItemDefinition resources"""
	# TODO: consider folder structures as we being building many items
	var item_files = _get_files_in_directory("res://Resources/Items/Definitions/")
	
	for file_path in item_files:
		if file_path.ends_with(".tres"):
			var item_def = load(file_path) as ItemDefinition
			if item_def and item_def.item_id != "":
				item_catalog[item_def.item_id] = item_def
	
	#print("InventoryState: Loaded %d item definitions" % item_catalog.size())

func register_item_definition(item_def: ItemDefinition):
	"""Dyanamic add items to the Inventory Catalog"""
	item_catalog[item_def.item_id] = item_def
	#print("InventoryState: Registered %s with catalog" % item_def.item_id)
	

func initialize_quick_slots():
	"""Initialize empty quick slots"""
	quick_slots.resize(MAX_QUICK_SLOTS)
	for i in range(MAX_QUICK_SLOTS):
		quick_slots[i] = ""
# ============================================================================
# ITEM QUERIES
# ============================================================================

func has_item(item_id: String, quantity: int = 1) -> bool:
	"""Check if player owns at least 'quantity' of item"""
	return owned_items.get(item_id, 0) >= quantity

func get_all_owned_items() -> Array[ItemDefinition]:
	"""Get all owned items"""
	# TODO: maybe promise a sort
	var items: Array[ItemDefinition] = []
	for item_id in owned_items.keys():
		if owned_items[item_id] > 0:
			var item_def = get_item_definition(item_id)
			items.append(item_def)
	return items

func get_item_quantity(item_id: String) -> int:
	"""Get quantity of owned item"""
	return owned_items.get(item_id, 0)

func get_item_definition(item_id: String) -> ItemDefinition:
	"""Get item definition from catalog"""
	return item_catalog.get(item_id, null)

func get_items_by_category(category: ItemDefinition.ItemCategory) -> Array[ItemDefinition]:
	"""Get all owned items of specific category"""
	var items: Array[ItemDefinition] = []
	for item_id in owned_items.keys():
		if owned_items[item_id] > 0:
			var item_def = get_item_definition(item_id)
			if item_def and item_def.category == category:
				items.append(item_def)
	return items

func get_placeable_items() -> Array[ItemDefinition]:
	"""Get all items that can be placed (furniture, fixtures, equipment)"""
	var items: Array[ItemDefinition] = []
	items.append_array(get_items_by_category(ItemDefinition.ItemCategory.FURNITURE))
	items.append_array(get_items_by_category(ItemDefinition.ItemCategory.FIXTURE))
	items.append_array(get_items_by_category(ItemDefinition.ItemCategory.EQUIPMENT))
	return items

func get_usable_night_items() -> Array[ItemDefinition]:
	"""Get all items usable during night cycle"""
	var items: Array[ItemDefinition] = []
	items.append_array(get_items_by_category(ItemDefinition.ItemCategory.CONSUMABLE))
	items.append_array(get_items_by_category(ItemDefinition.ItemCategory.KEY_ITEM))
	return items
	
func get_total_item_count() -> int:
	"""Get the current item count"""
	var total = 0
	for quantity in owned_items.values():
		total += quantity
	return total
	
func get_unique_item_count() -> int:
	"""Get the current item count"""
	return owned_items.size()
	
func get_placeable_item_count() -> int:
	"""Get the current item count"""
	var total = 0
	for item_id in owned_items.keys():
		if owned_items[item_id] > 0:
			var item_def = get_item_definition(item_id)
			if item_def and item_def.category == ItemDefinition.ItemCategory.FURNITURE:
				total += owned_items[item_id]
			elif item_def and item_def.category == ItemDefinition.ItemCategory.FIXTURE:
				total += owned_items[item_id]
			elif item_def and item_def.category == ItemDefinition.ItemCategory.EQUIPMENT:
				total += owned_items[item_id]
	return total
	
func get_total_inventory_value() -> int:
	var total = 0
	for item_id in owned_items.keys():
		if owned_items[item_id] > 0:
			var item_def = get_item_definition(item_id)
			total += item_def.sell_price * owned_items[item_id]
	return total

# ============================================================================
# ITEM OPERATIONS
# ============================================================================

func add_item(item_id: String, quantity: int = 1) -> bool:
	"""Add item to inventory"""
	var item_def = get_item_definition(item_id)
	if not item_def:
		push_warning("InventoryState: Unknown item_id: " + item_id)
		return false
	
	# Check stacking
	if item_def.is_stackable:
		var current = owned_items.get(item_id, 0)
		owned_items[item_id] = min(current + quantity, item_def.max_stack_size * 999)  # Allow multiple stacks
	else:
		owned_items[item_id] = owned_items.get(item_id, 0) + quantity
	
	Signals.publish("inventory.item.added", {
		"item_id": item_id,
		"item_def": item_def,
		"quantity": quantity,
		"total": owned_items[item_id]
	})
	
	#print("InventoryState: Added %d x %s" % [quantity, item_def.display_name])
	return true

func remove_item(item_id: String, quantity: int = 1) -> bool:
	"""Remove item from inventory"""
	if not has_item(item_id, quantity):
		return false
	
	owned_items[item_id] -= quantity
	if owned_items[item_id] <= 0:
		owned_items.erase(item_id)
	
	var item_def = get_item_definition(item_id)
	Signals.publish("inventory.item.removed", {
		"item_id": item_id,
		"item_def": item_def,
		"quantity": quantity,
		"remaining": owned_items.get(item_id, 0)
	})
	
	return true

func transfer_item(item_id: String, quantity: int, target_inventory) -> bool:
	"""Transfer item to another inventory (for NPC gifts, etc.)"""
	if remove_item(item_id, quantity):
		# Assuming target has similar add_item interface
		return target_inventory.add_item(item_id, quantity)
	return false

# ============================================================================
# QUICK SLOTS (Night Cycle UI)
# ============================================================================

func assign_to_quick_slot(item_id: String, slot_index: int) -> bool:
	"""Assign item to quick-access slot"""
	if slot_index < 0 or slot_index >= MAX_QUICK_SLOTS:
		return false
	
	var item_def = get_item_definition(item_id)
	if not item_def or not has_item(item_id):
		return false
	
	# Check if item is valid for quick slots (consumable/key items)
	if not item_def.can_use_in_context("NIGHT"):
		return false
	
	quick_slots[slot_index] = item_id
	
	Signals.publish("inventory.quick_slot.assigned", {
		"slot_index": slot_index,
		"item_id": item_id
	})
	
	return true

func remove_from_quick_slot(slot_index: int) -> bool:
	"""Clear a quick slot"""
	if slot_index < 0 or slot_index >= MAX_QUICK_SLOTS:
		return false
	
	quick_slots[slot_index] = ""
	
	Signals.publish("inventory.quick_slot.cleared", {
		"slot_index": slot_index
	})
	
	return true

func get_quick_slot_item(slot_index: int) -> ItemDefinition:
	"""Get item in quick slot"""
	if slot_index < 0 or slot_index >= MAX_QUICK_SLOTS:
		return null
	
	var item_id = quick_slots[slot_index]
	if item_id == "":
		return null
	
	return get_item_definition(item_id)

# ============================================================================
# PLACEMENT MODE
# ============================================================================

func start_placement(item_id: String) -> bool:
	"""Enter placement mode for furniture/fixture"""
	var item_def = get_item_definition(item_id)
	if not item_def or not item_def.is_placeable:
		return false
	
	if not has_item(item_id):
		return false
	
	active_placement_item = item_id
	
	Signals.publish("inventory.placement.started", {
		"item_id": item_id,
		"item_def": item_def
	})
	
	return true

func confirm_placement(tile_position: Vector2i) -> bool:
	"""Confirm item placement at position (called by placement system)"""
	if active_placement_item == "":
		return false
	
	# Remove from inventory (placement consumes the item)
	if remove_item(active_placement_item, 1):
		Signals.publish("inventory.placement.confirmed", {
			"item_id": active_placement_item,
			"position": tile_position
		})
		
		active_placement_item = ""
		return true
	
	return false

func cancel_placement():
	"""Cancel placement mode"""
	if active_placement_item != "":
		Signals.publish("inventory.placement.cancelled", {
			"item_id": active_placement_item
		})
		active_placement_item = ""

# ============================================================================
# PERSISTENCE
# ============================================================================

func serialize() -> Dictionary:
	"""Serialize inventory for saving"""
	return {
		"owned_items": owned_items.duplicate(),
		"quick_slots": quick_slots.duplicate(),
		"active_placement_item": active_placement_item
	}

func deserialize(data: Dictionary):
	"""Load inventory from save data"""
	owned_items = data.get("owned_items", {})
	quick_slots = data.get("quick_slots", [])
	active_placement_item = data.get("active_placement_item", "")
	
	# Ensure quick_slots is correct size
	quick_slots.resize(MAX_QUICK_SLOTS)
	
	Signals.publish("inventory.loaded", {})

# ============================================================================
# UTILITIES
# ============================================================================

func _get_files_in_directory(path: String) -> Array[String]:
	"""Get all files in a directory"""
	var files: Array[String] = []
	var dir = DirAccess.open(path)
	
	if dir:
		dir.list_dir_begin()
		var file_name = dir.get_next()
		
		while file_name != "":
			if not dir.current_is_dir():
				files.append(path + file_name)
			file_name = dir.get_next()
		
		dir.list_dir_end()
	
	return files
