extends HBoxContainer
class_name InventoryHotbar

## Hotbar for displaying player's carried items (max 9)
## Shows at bottom-center of screen during gameplay

const MAX_ITEM_SLOTS = 9

var carried_items: Array[ItemDefinition] = []

# UI References (will be populated from scene)
var slot_panels: Array[Panel] = []

# Visual styling
const EMPTY_SLOT_COLOR = Color(0.2, 0.2, 0.2, 0.7)
const FILLED_SLOT_COLOR = Color(0.4, 0.3, 0.2, 0.9)

# ============================================================================
# INITIALIZATION
# ============================================================================

func _ready():
	# Subscribe to signals
	Signals.subscribe("player.item_picked_up", _on_item_picked_up, self)
	Signals.subscribe("player.item_shelved", _on_item_shelved, self)
	Signals.subscribe("player.item_dropped", _on_item_dropped, self)
	
	# Reference existing slots from scene
	reference_existing_slots()
	
	# Refresh display
	refresh_hotbar()

func reference_existing_slots():
	"""Find the 9 slots that already exist in the scene"""
	for i in range(1, MAX_ITEM_SLOTS + 1):
		var slot = get_node_or_null("Slot%d" % i)
		if slot:
			slot_panels.append(slot)
			# Apply initial styling
			apply_empty_slot_style(slot)
		else:
			push_error("InventoryHotbar: Slot%d not found in scene!" % i)

func apply_empty_slot_style(slot: Panel):
	"""Apply the empty slot visual style"""
	var style = StyleBoxFlat.new()
	style.bg_color = EMPTY_SLOT_COLOR
	style.border_width_left = 2
	style.border_width_right = 2
	style.border_width_top = 2
	style.border_width_bottom = 2
	style.border_color = Color(0.6, 0.5, 0.3)
	slot.add_theme_stylebox_override("panel", style)

func apply_filled_slot_style(slot: Panel):
	"""Apply the filled slot visual style"""
	var style = StyleBoxFlat.new()
	style.bg_color = FILLED_SLOT_COLOR
	style.border_width_left = 2
	style.border_width_right = 2
	style.border_width_top = 2
	style.border_width_bottom = 2
	style.border_color = Color(0.8, 0.7, 0.5)
	slot.add_theme_stylebox_override("panel", style)

# ============================================================================
# ITEM MANAGEMENT
# ============================================================================

func add_item(item: ItemDefinition) -> bool:
	"""Add a item to the hotbar. Returns false if full."""
	if carried_items.size() >= MAX_ITEM_SLOTS:
		Signals.publish("ui.notification", {
			"message": "Inventory full! (Max %d items)" % MAX_ITEM_SLOTS,
			"type": "warning"
		})
		return false
	
	carried_items.append(item)
	refresh_hotbar()
	return true

func remove_item(item: ItemDefinition) -> bool:
	"""Remove a specific item from hotbar"""
	var index = carried_items.find(item)
	if index >= 0:
		carried_items.remove_at(index)
		refresh_hotbar()
		return true
	return false

func remove_item_at_index(index: int) -> ItemDefinition:
	"""Remove and return item at specific slot"""
	if index < 0 or index >= carried_items.size():
		return null
	
	var item = carried_items[index]
	carried_items.remove_at(index)
	refresh_hotbar()
	return item

func get_item_at_slot(slot: int) -> ItemDefinition:
	"""Get item at specific slot (1-9)"""
	var index = slot - 1
	if index >= 0 and index < carried_items.size():
		return carried_items[index]
	return null

func is_full() -> bool:
	"""Check if hotbar is full"""
	return carried_items.size() >= MAX_ITEM_SLOTS

func get_item_count() -> int:
	"""Get number of items currently carried"""
	return carried_items.size()

func clear_all() -> Array[ItemDefinition]:
	"""Remove all items and return them"""
	var items = carried_items.duplicate()
	carried_items.clear()
	refresh_hotbar()
	return items

# ============================================================================
# DISPLAY
# ============================================================================

func refresh_hotbar():
	"""Update all slot displays"""
	for i in range(MAX_ITEM_SLOTS):
		update_slot(i)

func update_slot(slot_index: int):
	"""Update visual display of a single slot"""
	if slot_index >= slot_panels.size():
		return
	
	var panel = slot_panels[slot_index]
	var vbox = panel.get_node_or_null("VBoxContainer")
	if not vbox:
		return
	
	var icon = vbox.get_node_or_null("Icon") as TextureRect
	var title = vbox.get_node_or_null("Title") as Label
	
	# Update based on whether slot has a item
	if slot_index < carried_items.size():
		var item = carried_items[slot_index]
		
		# Update appearance for filled slot
		apply_filled_slot_style(panel)
		
		# Truncate long titles
		if title:
			var display_title = item.title
			if display_title.length() > 15:
				display_title = display_title.substr(0, 12) + "..."
			title.text = display_title
	else:
		# Empty slot
		apply_empty_slot_style(panel)
		
		if icon:
			icon.modulate = Color(0.3, 0.3, 0.3, 0.5)
		if title:
			title.text = ""

# ============================================================================
# SIGNAL HANDLERS
# ============================================================================

func _on_item_picked_up(payload: Dictionary):
	"""Handle item pickup"""
	var item = payload.get("item", null)
	if item:
		add_item(item)

func _on_item_shelved(payload: Dictionary):
	"""Handle item being shelved"""
	var item = payload.get("item", null)
	if item:
		remove_item(item)

func _on_item_dropped(payload: Dictionary):
	"""Handle item being dropped"""
	var item = payload.get("item", null)
	if item:
		remove_item(item)
