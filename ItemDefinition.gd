# res://Resources/Items/ItemDefinition.gd
extends Resource
class_name ItemDefinition

## Base definition for all inventory items

enum ItemCategory {
	FURNITURE,      # Tables, chairs, couches
	FIXTURE,        # Bookshelves, kiosks, stages
	EQUIPMENT,      # Book carts, signage
	CONSUMABLE,     # Combat items, health potions
	KEY_ITEM,       # Keys, access cards
	RARE_BOOK,      # Collectible books (different from LibraryCollection)
	QUEST_ITEM,     # Story-specific items
	MATERIAL        # Restoration supplies, crafting materials
}

enum ItemRarity {
	COMMON,
	UNCOMMON,
	RARE,
	VERY_RARE,
	LEGENDARY
}

# Core properties
@export var item_id: String = ""
@export var display_name: String = ""
@export_multiline var description: String = ""
@export var category: ItemCategory = ItemCategory.CONSUMABLE
@export var rarity: ItemRarity = ItemRarity.COMMON

# Visual
@export var icon: Texture2D
@export var world_sprite: Texture2D  # For items on tilemap

# Stacking & Limits
@export var max_stack_size: int = 1
@export var is_stackable: bool = false

# Economic
@export var purchase_price: int = 0
@export var sell_price: int = 0

# Usage flags
@export var is_usable: bool = false
@export var is_placeable: bool = false
@export var is_consumable: bool = false
@export var is_giftable: bool = false  # Can be given to NPCs

# Placement properties (for furniture/fixtures)
@export var tile_size: Vector2i = Vector2i(1, 1)  # Size on tilemap
@export var placement_restrictions: Array[String] = []  # e.g., ["reading_room", "main_hall"]
@export var walkable: bool = false  # Can guests/staff walk through it?

# Combat/Night properties
@export var combat_damage: int = 0
@export var combat_duration: float = 0.0
@export var stealth_bonus: float = 0.0
@export var energy_cost: int = 0

# Quest/Book properties
@export var grants_room_access: String = ""  # Room ID this key unlocks
@export var book_metadata: Dictionary = {}  # For rare books
@export var quest_id: String = ""  # Associated quest

# Meta
@export var lore_text: String = ""
@export var discovered: bool = false  # For collectibles

func get_full_description() -> String:
	"""Returns description with any dynamic info"""
	return description

func can_use_in_context(context: String) -> bool:
	"""Check if item is usable in given context (DAY, NIGHT, ADMIN)"""
	match category:
		ItemCategory.FURNITURE, ItemCategory.FIXTURE, ItemCategory.EQUIPMENT:
			return context == "ADMIN"
		ItemCategory.CONSUMABLE, ItemCategory.KEY_ITEM:
			return context == "NIGHT"
		ItemCategory.RARE_BOOK, ItemCategory.QUEST_ITEM:
			return true  # Can be used in multiple contexts
		_:
			return false
