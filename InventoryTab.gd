extends Control
class_name InventoryTab

## UI for managing player's complete inventory
## Displays furniture, fixtures, equipment, consumables, keys, rare books, etc.
## Integrates with InventoryState and PlacementController

# ============================================================================
# SCENE REFERENCES
# ============================================================================

@onready var category_buttons: FlowContainer = $VBoxContainer/CategoryBar/ButtonContainer
@onready var filter_bar: HBoxContainer = $VBoxContainer/FilterBar
@onready var search_box: LineEdit = $VBoxContainer/FilterBar/SearchBox
@onready var sort_dropdown: OptionButton = $VBoxContainer/FilterBar/SortDropdown
@onready var item_grid: GridContainer = $VBoxContainer/ScrollContainer/ItemGrid
@onready var item_detail_panel: Panel = $ItemDetailPanel
@onready var inventory_stats: HBoxContainer = $VBoxContainer/TopBar/InventoryStats

# Detail panel elements
@onready var detail_icon: TextureRect = $ItemDetailPanel/VBox/Icon
@onready var detail_name: Label = $ItemDetailPanel/VBox/ItemName
@onready var detail_description: RichTextLabel = $ItemDetailPanel/VBox/Description
@onready var detail_stats: VBoxContainer = $ItemDetailPanel/VBox/StatsContainer
@onready var detail_quantity: Label = $ItemDetailPanel/VBox/QuantityContainer/QuantityLabel
@onready var action_buttons: HBoxContainer = $ItemDetailPanel/VBox/ActionButtons

# ============================================================================
# STATE
# ============================================================================

enum CategoryFilter {
	ALL,
	FURNITURE,
	FIXTURES,
	EQUIPMENT,
	CONSUMABLES,
	KEYS,
	RARE_BOOKS,
	QUEST_ITEMS,
	MATERIALS
}

enum SortMode {
	NAME_ASC,
	NAME_DESC,
	CATEGORY,
	RARITY_DESC,
	QUANTITY_DESC,
	RECENTLY_ACQUIRED
}

var current_category: CategoryFilter = CategoryFilter.ALL
var current_sort: SortMode = SortMode.RECENTLY_ACQUIRED
var search_query: String = ""
var selected_item_id: String = ""
var displayed_items: Array[ItemDefinition] = []

# ============================================================================
# INITIALIZATION
# ============================================================================

func _ready():
	# Subscribe to relevant signals
	Signals.subscribe("inventory.item.added", _on_item_added, self)
	Signals.subscribe("inventory.item.removed", _on_item_removed, self)
	Signals.subscribe("inventory.item.used", _on_item_used, self)
	Signals.subscribe("inventory.quantity.changed", _on_quantity_changed, self)
	
	# Setup UI
	setup_category_buttons()
	setup_sort_dropdown()
	setup_search()
	
	# Hide detail panel initially
	item_detail_panel.visible = false
	
	# Initial population
	refresh_inventory()

func setup_category_buttons():
	"""Configure category filter buttons"""
	var categories = [
		{id = CategoryFilter.ALL, label = "All Items"},
		{id = CategoryFilter.EQUIPMENT, label = "Equipment"},
		{id = CategoryFilter.CONSUMABLES, label = "Consumables"},
		{id = CategoryFilter.KEYS, label = "Keys"},
		{id = CategoryFilter.RARE_BOOKS, label = "Rare Books"},
		{id = CategoryFilter.QUEST_ITEMS, label = "Quest Items"},
		{id = CategoryFilter.MATERIALS, label = "Materials"}
	]
	
	var button_group = ButtonGroup.new()
	
	for cat in categories:
		var button = Button.new()
		button.text = cat.label
		button.toggle_mode = true
		button.button_group = button_group
		button.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		button.custom_minimum_size.x = 100
		button.pressed.connect(_on_category_selected.bind(cat.id))
		category_buttons.add_child(button)
		
		# Select "All" by default
		if cat.id == CategoryFilter.ALL:
			button.button_pressed = true

func setup_sort_dropdown():
	"""Configure sort options"""
	sort_dropdown.clear()
	sort_dropdown.add_item("Name (A-Z)", SortMode.NAME_ASC)
	sort_dropdown.add_item("Name (Z-A)", SortMode.NAME_DESC)
	sort_dropdown.add_item("Category", SortMode.CATEGORY)
	sort_dropdown.add_item("Rarity", SortMode.RARITY_DESC)
	sort_dropdown.add_item("Quantity", SortMode.QUANTITY_DESC)
	sort_dropdown.add_item("Recently Acquired", SortMode.RECENTLY_ACQUIRED)
	sort_dropdown.item_selected.connect(_on_sort_changed)
	sort_dropdown.select(SortMode.RECENTLY_ACQUIRED)

func setup_search():
	"""Configure search box"""
	search_box.placeholder_text = "Search inventory..."
	search_box.text_changed.connect(_on_search_changed)
	search_box.clear_button_enabled = true

# ============================================================================
# INVENTORY DISPLAY
# ============================================================================

func refresh_inventory():
	"""Rebuild inventory display based on current filters"""
	# Clear existing items
	for child in item_grid.get_children():
		child.queue_free()
	
	# Get owned items
	displayed_items = get_filtered_items()
	
	# Sort items
	sort_items(displayed_items)
	
	# Create item cards
	if displayed_items.is_empty():
		show_empty_state()
	else:
		for item_def in displayed_items:
			var card = create_item_card(item_def)
			item_grid.add_child(card)
	
	# Update inventory stats
	update_inventory_stats()

func get_filtered_items() -> Array[ItemDefinition]:
	"""Get items matching current filters"""
	var items: Array[ItemDefinition] = []
	
	# Get items by category
	match current_category:
		CategoryFilter.ALL:
			items = InventoryState.get_all_owned_items()
		CategoryFilter.FURNITURE:
			items = InventoryState.get_items_by_category(ItemDefinition.ItemCategory.FURNITURE)
		CategoryFilter.FIXTURES:
			items = InventoryState.get_items_by_category(ItemDefinition.ItemCategory.FIXTURE)
		CategoryFilter.EQUIPMENT:
			items = InventoryState.get_items_by_category(ItemDefinition.ItemCategory.EQUIPMENT)
		CategoryFilter.CONSUMABLES:
			items = InventoryState.get_items_by_category(ItemDefinition.ItemCategory.CONSUMABLE)
		CategoryFilter.KEYS:
			items = InventoryState.get_items_by_category(ItemDefinition.ItemCategory.KEY_ITEM)
		CategoryFilter.RARE_BOOKS:
			items = InventoryState.get_items_by_category(ItemDefinition.ItemCategory.RARE_BOOK)
		CategoryFilter.QUEST_ITEMS:
			items = InventoryState.get_items_by_category(ItemDefinition.ItemCategory.QUEST_ITEM)
		CategoryFilter.MATERIALS:
			items = InventoryState.get_items_by_category(ItemDefinition.ItemCategory.MATERIAL)
	
	# Apply search filter
	if search_query != "":
		items = items.filter(func(item): 
			return search_query.to_lower() in item.display_name.to_lower() or \
				   search_query.to_lower() in item.description.to_lower()
		)
	
	return items

func sort_items(items: Array[ItemDefinition]):
	"""Sort items based on current sort mode"""
	match current_sort:
		SortMode.NAME_ASC:
			items.sort_custom(func(a, b): return a.display_name < b.display_name)
		SortMode.NAME_DESC:
			items.sort_custom(func(a, b): return a.display_name > b.display_name)
		SortMode.CATEGORY:
			items.sort_custom(func(a, b): return a.category < b.category)
		SortMode.RARITY_DESC:
			items.sort_custom(func(a, b): return a.rarity > b.rarity)
		SortMode.QUANTITY_DESC:
			items.sort_custom(func(a, b): 
				return InventoryState.get_item_quantity(a.item_id) > \
					   InventoryState.get_item_quantity(b.item_id)
			)
		SortMode.RECENTLY_ACQUIRED:
			# Reverse order to show newest first
			items.reverse()

func show_empty_state():
	"""Show message when no items match filters"""
	var message = Label.new()
	message.text = "No items found"
	if search_query != "":
		message.text = "No items match '%s'" % search_query
	elif current_category != CategoryFilter.ALL:
		message.text = "No items in this category"
	
	message.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	message.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	message.add_theme_color_override("font_color", Color(0.6, 0.6, 0.6))
	message.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	message.size_flags_vertical = Control.SIZE_EXPAND_FILL
	item_grid.add_child(message)

# ============================================================================
# ITEM CARD CREATION
# ============================================================================

func create_item_card(item_def: ItemDefinition) -> Control:
	"""Create visual card for inventory item"""
	var card = PanelContainer.new()
	card.custom_minimum_size = Vector2(180, 240)
	
	var vbox = VBoxContainer.new()
	card.add_child(vbox)
	
	# Icon
	var icon = TextureRect.new()
	icon.custom_minimum_size = Vector2(128, 128)
	icon.expand_mode = TextureRect.EXPAND_FIT_WIDTH_PROPORTIONAL
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	if item_def.icon:
		icon.texture = item_def.icon
	else:
		# Placeholder
		icon.modulate = Color(0.5, 0.5, 0.5)
	vbox.add_child(icon)
	
	# Name
	var name_label = Label.new()
	name_label.text = item_def.display_name
	name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(name_label)
	
	# Quantity (if stackable)
	var quantity = InventoryState.get_item_quantity(item_def.item_id)
	if item_def.is_stackable or quantity > 1:
		var qty_label = Label.new()
		qty_label.text = "Qty: %d" % quantity
		qty_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		qty_label.add_theme_color_override("font_color", Color(0.8, 0.8, 0.2))
		vbox.add_child(qty_label)
	
	# Category indicator
	var cat_label = Label.new()
	cat_label.text = get_category_name(item_def.category)
	cat_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cat_label.modulate = Color(0.7, 0.7, 0.7)
	vbox.add_child(cat_label)
	
	# Make card clickable
	card.gui_input.connect(_on_card_clicked.bind(item_def.item_id))
	card.mouse_entered.connect(_on_card_hovered.bind(card, true))
	card.mouse_exited.connect(_on_card_hovered.bind(card, false))
	
	return card

func get_category_name(category: ItemDefinition.ItemCategory) -> String:
	"""Get readable category name"""
	match category:
		ItemDefinition.ItemCategory.FURNITURE:
			return "Furniture"
		ItemDefinition.ItemCategory.FIXTURE:
			return "Fixture"
		ItemDefinition.ItemCategory.EQUIPMENT:
			return "Equipment"
		ItemDefinition.ItemCategory.CONSUMABLE:
			return "Consumable"
		ItemDefinition.ItemCategory.KEY_ITEM:
			return "Key Item"
		ItemDefinition.ItemCategory.RARE_BOOK:
			return "Rare Book"
		ItemDefinition.ItemCategory.QUEST_ITEM:
			return "Quest Item"
		ItemDefinition.ItemCategory.MATERIAL:
			return "Material"
	return "Unknown"

func get_rarity_color(rarity: ItemDefinition.ItemRarity) -> Color:
	"""Get color for rarity indicator"""
	match rarity:
		ItemDefinition.ItemRarity.COMMON:
			return Color(0.6, 0.6, 0.6)
		ItemDefinition.ItemRarity.UNCOMMON:
			return Color(0.2, 0.8, 0.2)
		ItemDefinition.ItemRarity.RARE:
			return Color(0.2, 0.5, 1.0)
		ItemDefinition.ItemRarity.VERY_RARE:
			return Color(0.7, 0.2, 1.0)
		ItemDefinition.ItemRarity.LEGENDARY:
			return Color(1.0, 0.6, 0.0)
	return Color.WHITE

# ============================================================================
# DETAIL PANEL
# ============================================================================

func show_item_detail(item_id: String):
	"""Display detailed view of selected item"""
	var item_def = InventoryState.get_item_definition(item_id)
	if not item_def:
		return
	
	selected_item_id = item_id
	
	# Update detail panel
	detail_name.text = item_def.display_name
	
	if item_def.icon:
		detail_icon.texture = item_def.icon
	
	# Update quantity display
	var quantity = InventoryState.get_item_quantity(item_id)
	if item_def.is_stackable or quantity > 1:
		detail_quantity.text = "Quantity: %d" % quantity
		detail_quantity.visible = true
	else:
		detail_quantity.visible = false
	
	# Update stats display
	update_detail_stats(item_def)
	
	# Update action buttons
	update_action_buttons(item_def)
	
	# Show panel
	item_detail_panel.visible = true

func update_detail_stats(item_def: ItemDefinition):
	"""Update stats display in detail panel"""
	# Clear existing stats
	for child in detail_stats.get_children():
		child.queue_free()
	
	# Basic stats for all items
	add_stat_row("Category", get_category_name(item_def.category))
	add_stat_row("Rarity", get_rarity_name(item_def.rarity), get_rarity_color(item_def.rarity))

func update_generic_item_stats(item_def: ItemDefinition):
	"""Update stats for consumables, keys, etc."""
	# Combat properties
	if item_def.combat_damage > 0:
		add_stat_row("Damage", str(item_def.combat_damage))
	
	if item_def.combat_duration > 0:
		add_stat_row("Duration", "%.1fs" % item_def.combat_duration)
	
	if item_def.stealth_bonus > 0:
		add_stat_row("Stealth", "+%.1f" % item_def.stealth_bonus)
	
	if item_def.energy_cost > 0:
		add_stat_row("Energy Cost", str(item_def.energy_cost))
	
	# Key properties
	if item_def.grants_room_access != "":
		add_stat_row("Unlocks", item_def.grants_room_access)
	
	# Quest properties
	if item_def.quest_id != "":
		add_stat_row("Quest", item_def.quest_id)
	
	# Usage flags
	if item_def.is_usable:
		add_stat_row("Usable", "Yes")
	
	if item_def.is_placeable:
		add_stat_row("Placeable", "Yes")

func add_stat_row(label: String, value: String, value_color: Color = Color.WHITE):
	"""Add stat row to detail stats container"""
	var hbox = HBoxContainer.new()
	
	var label_node = Label.new()
	label_node.text = label + ":"
	label_node.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hbox.add_child(label_node)
	
	var value_node = Label.new()
	value_node.text = value
	value_node.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	value_node.add_theme_color_override("font_color", value_color)
	hbox.add_child(value_node)
	
	detail_stats.add_child(hbox)

func get_rarity_name(rarity: ItemDefinition.ItemRarity) -> String:
	"""Get readable rarity name"""
	match rarity:
		ItemDefinition.ItemRarity.COMMON:
			return "Common"
		ItemDefinition.ItemRarity.UNCOMMON:
			return "Uncommon"
		ItemDefinition.ItemRarity.RARE:
			return "Rare"
		ItemDefinition.ItemRarity.VERY_RARE:
			return "Very Rare"
		ItemDefinition.ItemRarity.LEGENDARY:
			return "Legendary"
	return "Unknown"

func update_action_buttons(item_def: ItemDefinition):
	"""Update available action buttons for item"""
	# Clear existing buttons
	for child in action_buttons.get_children():
		child.queue_free()
	
	# Place button (for furniture/fixtures/equipment)
	if item_def.is_placeable and item_def.category in [
		ItemDefinition.ItemCategory.FURNITURE,
		ItemDefinition.ItemCategory.FIXTURE,
		ItemDefinition.ItemCategory.EQUIPMENT
	]:
		var place_btn = Button.new()
		place_btn.text = "Place in Library"
		place_btn.pressed.connect(_on_place_item_pressed)
		action_buttons.add_child(place_btn)
	
	# Use button (for consumables, keys, quest items)
	if item_def.is_usable and item_def.can_use_in_context("ADMIN"):
		var use_btn = Button.new()
		use_btn.text = "Use Item"
		use_btn.pressed.connect(_on_use_item_pressed)
		action_buttons.add_child(use_btn)
	
	# View lore button (if has lore text)
	if item_def.lore_text != "":
		var lore_btn = Button.new()
		lore_btn.text = "View Lore"
		lore_btn.pressed.connect(_on_view_lore_pressed)
		action_buttons.add_child(lore_btn)
	
	# Close button
	var close_btn = Button.new()
	close_btn.text = "Close"
	close_btn.pressed.connect(hide_item_detail)
	action_buttons.add_child(close_btn)

func hide_item_detail():
	"""Hide detail panel"""
	item_detail_panel.visible = false
	selected_item_id = ""

# ============================================================================
# INVENTORY STATS
# ============================================================================

func update_inventory_stats():
	"""Update inventory overview stats"""
	# Clear existing
	for child in inventory_stats.get_children():
		child.queue_free()
	
	# Total items
	var total_items = InventoryState.get_total_item_count()
	var total_label = create_stat_label("Total Items", str(total_items))
	inventory_stats.add_child(total_label)
	
	# Unique items
	var unique_items = InventoryState.get_unique_item_count()
	var unique_label = create_stat_label("Unique", str(unique_items))
	inventory_stats.add_child(unique_label)
	
	# Placeable items
	var placeable = InventoryState.get_placeable_item_count()
	var placeable_label = create_stat_label("Placeable", str(placeable))
	inventory_stats.add_child(placeable_label)
	
	# Total value
	var total_value = InventoryState.get_total_inventory_value()
	var value_label = create_stat_label("Total Value", "$%d" % total_value)
	inventory_stats.add_child(value_label)

func create_stat_label(label: String, value: String) -> VBoxContainer:
	"""Create a stat display label"""
	var container = VBoxContainer.new()
	container.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	
	var value_label = Label.new()
	value_label.text = value
	value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	container.add_child(value_label)
	
	var label_label = Label.new()
	label_label.text = label
	label_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label_label.modulate = Color(0.7, 0.7, 0.7)
	container.add_child(label_label)
	
	return container

# ============================================================================
# USER ACTIONS
# ============================================================================

func place_selected_item():
	"""Enter placement mode for selected item"""
	if selected_item_id == "":
		return
	
	var item_def = InventoryState.get_item_definition(selected_item_id)
	if not item_def or not item_def.is_placeable:
		return
	
	# Signal placement controller to enter placement mode
	Signals.publish("inventory.placement.started", {
		"item_id": selected_item_id,
		"item_def": item_def
	})
	
	# Close detail panel and admin panel
	hide_item_detail()
	
	Signals.publish("ui.notification", {
		"message": "Click on the library tilemap to place %s" % item_def.display_name,
		"type": "info"
	})

func use_selected_item():
	"""Use the selected item"""
	if selected_item_id == "":
		return
	
	if InventorySystem.use_item(selected_item_id):
		Signals.publish("ui.notification", {
			"message": "Item used!",
			"type": "success"
		})
		
		# Refresh display
		refresh_inventory()
		hide_item_detail()
	else:
		Signals.publish("ui.notification", {
			"message": "Cannot use item",
			"type": "error"
		})

func repair_selected_item():
	"""Repair the selected item"""
	if selected_item_id == "":
		return
	
	if InventorySystem.repair_item(selected_item_id):
		Signals.publish("ui.notification", {
			"message": "Item repaired!",
			"type": "success"
		})
		
		# Refresh display
		refresh_inventory()
		show_item_detail(selected_item_id)  # Refresh detail view
	else:
		Signals.publish("ui.notification", {
			"message": "Cannot repair item",
			"type": "error"
		})

func sell_selected_item():
	"""Sell the selected item"""
	if selected_item_id == "":
		return
	
	var item_def = InventoryState.get_item_definition(selected_item_id)
	if not item_def:
		return
	
	# Confirmation dialog would be good here
	if InventorySystem.sell_item(selected_item_id):
		Signals.publish("ui.notification", {
			"message": "Item sold for $%d" % item_def.sell_price,
			"type": "success"
		})
		
		# Refresh display
		refresh_inventory()
		hide_item_detail()
	else:
		Signals.publish("ui.notification", {
			"message": "Cannot sell item",
			"type": "error"
		})

func view_item_lore():
	"""Display lore text for item"""
	if selected_item_id == "":
		return
	
	var item_def = InventoryState.get_item_definition(selected_item_id)
	if not item_def or item_def.lore_text == "":
		return
	
	# Publish to lore viewer (could be separate UI panel)
	Signals.publish("ui.lore.display", {
		"title": item_def.display_name,
		"text": item_def.lore_text,
		"icon": item_def.icon
	})

# ============================================================================
# INPUT HANDLERS
# ============================================================================

func _on_category_selected(category: CategoryFilter):
	"""Handle category button click"""
	current_category = category
	refresh_inventory()

func _on_sort_changed(index: int):
	"""Handle sort dropdown change"""
	@warning_ignore("int_as_enum_without_cast")
	current_sort = sort_dropdown.get_item_id(index)
	refresh_inventory()

func _on_search_changed(new_text: String):
	"""Handle search text change"""
	search_query = new_text
	refresh_inventory()

func _on_card_clicked(event: InputEvent, item_id: String):
	"""Handle item card click"""
	if event is InputEventMouseButton:
		if event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			show_item_detail(item_id)

func _on_card_hovered(card: Control, is_hovered: bool):
	"""Handle card hover for visual feedback"""
	if is_hovered:
		card.modulate = Color(1.1, 1.1, 1.1)
	else:
		card.modulate = Color.WHITE

func _on_place_item_pressed():
	"""Handle place button click"""
	place_selected_item()

func _on_use_item_pressed():
	"""Handle use button click"""
	use_selected_item()

func _on_repair_item_pressed():
	"""Handle repair button click"""
	repair_selected_item()

func _on_sell_item_pressed():
	"""Handle sell button click"""
	sell_selected_item()

func _on_view_lore_pressed():
	"""Handle view lore button click"""
	view_item_lore()

# ============================================================================
# SIGNAL HANDLERS
# ============================================================================

func _on_item_added(payload: Dictionary):
	"""Handle item added to inventory"""
	refresh_inventory()
	
	var _item_id = payload.get("item_id", "")
	var item_def = payload.get("item_def", null)
	
	if item_def:
		Signals.publish("ui.notification", {
			"message": "Acquired: %s" % item_def.display_name,
			"type": "info"
		})

func _on_item_removed(_payload: Dictionary):
	"""Handle item removed from inventory"""
	refresh_inventory()

func _on_item_used(payload: Dictionary):
	"""Handle item use notification"""
	var item_id = payload.get("item_id", "")
	
	# If we're viewing the used item, close detail panel
	if item_id == selected_item_id:
		hide_item_detail()

func _on_quantity_changed(payload: Dictionary):
	"""Handle quantity change for stackable items"""
	var item_id = payload.get("item_id", "")
	
	# If we're viewing this item, refresh detail
	if item_id == selected_item_id:
		show_item_detail(item_id)
	else:
		# Just refresh the grid
		refresh_inventory()

# ============================================================================
# PUBLIC API
# ============================================================================

func focus_category(category: CategoryFilter):
	"""Programmatically switch to category"""
	current_category = category
	refresh_inventory()

func search_for(query: String):
	"""Programmatically search"""
	search_box.text = query
	search_query = query
	refresh_inventory()

func highlight_item(item_id: String):
	"""Focus on specific item"""
	show_item_detail(item_id)

func refresh():
	"""Public refresh method called when tab becomes active"""
	refresh_inventory()
