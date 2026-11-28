extends MarginContainer
class_name QuestTab

## Quest tab for AdminPanel - displays active, available, and completed quests
## Integrates with QuestSystem and RelationshipSystem for comprehensive quest tracking

# ============================================================================
# UI REFERENCES
# ============================================================================

@onready var header_container = $VBoxContainer/HeaderContainer
@onready var filter_container = $VBoxContainer/FilterContainer
@onready var quest_split = $VBoxContainer/HSplitContainer

# Left panel - quest list
@onready var quest_scroll = $VBoxContainer/HSplitContainer/LeftPanel/QuestScroll
@onready var quest_list = $VBoxContainer/HSplitContainer/LeftPanel/QuestScroll/QuestList

# Right panel - quest details
@onready var detail_panel = $VBoxContainer/HSplitContainer/RightPanel/DetailScroll/DetailContainer

# ============================================================================
# STATE
# ============================================================================

enum FilterMode {
	ALL,
	ACTIVE,
	AVAILABLE,
	COMPLETED,
	MAIN,
	CHARACTER,
	DISCOVERY
}

var current_filter: FilterMode = FilterMode.ACTIVE
var selected_quest_id: String = ""
var quest_definitions: Dictionary = {}  # quest_id -> QuestDefinition

# ============================================================================
# INITIALIZATION
# ============================================================================

func _ready():
	# Subscribe to quest events
	Signals.subscribe("quest.started", _on_quest_started, self)
	Signals.subscribe("quest.completed", _on_quest_completed, self)
	Signals.subscribe("quest.failed", _on_quest_failed, self)
	Signals.subscribe("quest.unlocked", _on_quest_unlocked, self)
	Signals.subscribe("quest.objective.completed", _on_objective_completed, self)
	
	# Setup filter buttons
	_setup_filters()
	refresh()

func _setup_filters():
	"""Create filter buttons for quest types"""
	var button_group = ButtonGroup.new()
	
	var filters = [
		{"label": "Active", "mode": FilterMode.ACTIVE},
		{"label": "Available", "mode": FilterMode.AVAILABLE},
		{"label": "Completed", "mode": FilterMode.COMPLETED},
		{"label": "All", "mode": FilterMode.ALL},
		{"label": "Main Story", "mode": FilterMode.MAIN},
		{"label": "Characters", "mode": FilterMode.CHARACTER},
		{"label": "Discovery", "mode": FilterMode.DISCOVERY}
	]
	
	for filter_data in filters:
		var button = Button.new()
		button.text = filter_data["label"]
		button.toggle_mode = true
		button.button_group = button_group
		
		if filter_data["mode"] == FilterMode.ACTIVE:
			button.button_pressed = true
		
		button.pressed.connect(func(): _on_filter_changed(filter_data["mode"]))
		filter_container.add_child(button)

# ============================================================================
# REFRESH
# ============================================================================

func refresh():
	"""Called when admin panel opens - refresh all quest data"""
	load_quest_data()
	update_header()
	update_quest_list()

func load_quest_data():
	"""Load quest definitions from QuestState"""
	if not QuestState:
		return
	
	quest_definitions = QuestState.quest_catalog.duplicate()

func update_header():
	"""Update header with quest statistics"""
	for child in header_container.get_children():
		child.queue_free()
	
	if not QuestState:
		return
	
	var active_count = QuestState.active_quests.size()
	var available_count = QuestState.available_quests.size()
	var completed_count = QuestState.completed_quests.size()
	
	# Create stats display
	var stats_box = HBoxContainer.new()
	stats_box.add_theme_constant_override("separation", 20)
	
	stats_box.add_child(_create_stat_badge("Active Quests", active_count, Color.LIGHT_BLUE))
	stats_box.add_child(_create_stat_badge("Available", available_count, Color.LIGHT_GREEN))
	stats_box.add_child(_create_stat_badge("Completed", completed_count, Color.GOLD))
	
	header_container.add_child(stats_box)

func _create_stat_badge(label_text: String, value: int, _color: Color) -> VBoxContainer:
	"""Create a stat badge display"""
	var box = VBoxContainer.new()
	box.add_theme_constant_override("separation", 2)
	
	var label = Label.new()
	label.text = label_text
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(label)
	
	var value_label = Label.new()
	value_label.text = str(value)
	value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(value_label)
	
	return box

# ============================================================================
# QUEST LIST
# ============================================================================

func update_quest_list():
	"""Update the quest list based on current filter"""
	# Clear existing
	for child in quest_list.get_children():
		child.queue_free()
	
	if not QuestState:
		var no_quests = Label.new()
		no_quests.text = "No quests found"
		no_quests.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		quest_list.add_child(no_quests)
		return
	
	# Get filtered quests
	var filtered_quests = _get_filtered_quests()
	
	if filtered_quests.is_empty():
		var no_quests = Label.new()
		no_quests.text = "No quests in this category"
		no_quests.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		quest_list.add_child(no_quests)
		return
	
	# Add each quest
	for quest_id in filtered_quests:
		_add_quest_item(quest_id)

func _get_filtered_quests() -> Array:
	"""Get quest IDs matching current filter"""
	var quests: Array = []
	
	match current_filter:
		FilterMode.ALL:
			quests = QuestState.quest_catalog.keys()
		FilterMode.ACTIVE:
			quests = QuestState.active_quests.duplicate()
		FilterMode.AVAILABLE:
			quests = QuestState.available_quests.duplicate()
		FilterMode.COMPLETED:
			quests = QuestState.completed_quests.duplicate()
		FilterMode.MAIN:
			quests = _get_quests_by_type(QuestDefinition.QuestType.MAIN)
		FilterMode.CHARACTER:
			quests = _get_quests_by_type(QuestDefinition.QuestType.CHARACTER)
		FilterMode.DISCOVERY:
			quests = _get_quests_by_type(QuestDefinition.QuestType.DISCOVERY)
	
	return quests

func _get_quests_by_type(quest_type: QuestDefinition.QuestType) -> Array:
	"""Get all quests of a specific type"""
	var quests: Array = []
	
	for quest_id in quest_definitions:
		var quest_def = quest_definitions[quest_id]
		if quest_def.quest_type == quest_type:
			quests.append(quest_id)
	
	return quests

func _add_quest_item(quest_id: String):
	"""Add a single quest to the list"""
	var quest_def = quest_definitions.get(quest_id)
	if not quest_def:
		return
	
	var quest_status = _get_quest_status(quest_id)
	
	# Container for quest item
	var container = VBoxContainer.new()
	container.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	container.set_meta("quest_id", quest_id)
	
	# Button for selection
	var button = Button.new()
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	
	# Build button text
	var status_icon = _get_status_icon(quest_status)
	var type_icon = _get_type_icon(quest_def.quest_type)
	
	button.text = "%s %s %s\n%s" % [
		status_icon,
		type_icon,
		quest_def.display_name,
		_get_quest_summary(quest_id, quest_def)
	]
	
	# Color coding based on status
	var button_color = _get_status_color(quest_status)
	button.modulate = button_color
	
	button.pressed.connect(func(): _select_quest(quest_id))
	container.add_child(button)
	
	# Progress indicator for active quests
	if quest_status == QuestDefinition.QuestStatus.ACTIVE:
		var progress = _create_progress_indicator(quest_id, quest_def)
		if progress:
			container.add_child(progress)
	
	container.add_child(HSeparator.new())
	quest_list.add_child(container)

func _get_quest_status(quest_id: String) -> QuestDefinition.QuestStatus:
	"""Get current status of a quest"""
	if QuestState.is_quest_active(quest_id):
		return QuestDefinition.QuestStatus.ACTIVE
	elif QuestState.is_quest_completed(quest_id):
		return QuestDefinition.QuestStatus.COMPLETED
	elif QuestState.is_quest_available(quest_id):
		return QuestDefinition.QuestStatus.AVAILABLE
	else:
		return QuestDefinition.QuestStatus.LOCKED

func _get_quest_summary(quest_id: String, quest_def: QuestDefinition) -> String:
	"""Get a one-line summary of quest status"""
	var status = _get_quest_status(quest_id)
	
	match status:
		QuestDefinition.QuestStatus.ACTIVE:
			var progress = QuestState.get_quest_progress(quest_id)
			var completed_count = 0
			for obj_id in progress.get("objectives", {}):
				if progress["objectives"][obj_id].get("completed", false):
					completed_count += 1
			var total_obj = quest_def.objectives.size()
			return "%d/%d objectives complete" % [completed_count, total_obj]
		QuestDefinition.QuestStatus.AVAILABLE:
			return "Ready to start"
		QuestDefinition.QuestStatus.COMPLETED:
			var completion_day = QuestState.get_completion_day(quest_id)
			return "Completed (Day %d)" % completion_day
		_:
			return "Locked"

func _create_progress_indicator(quest_id: String, quest_def: QuestDefinition) -> ProgressBar:
	"""Create progress bar for active quest"""
	var progress_data = QuestState.get_quest_progress(quest_id)
	if not progress_data:
		return null
	
	var completed_count = 0
	var total_count = quest_def.objectives.size()
	
	for obj_id in progress_data.get("objectives", {}):
		if progress_data["objectives"][obj_id].get("completed", false):
			completed_count += 1
	
	var progress = ProgressBar.new()
	progress.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	progress.min_value = 0
	progress.max_value = total_count
	progress.value = completed_count
	progress.show_percentage = false
	
	# Add subtle color
	progress.modulate = Color(0.7, 0.9, 1.0, 0.8)
	
	return progress

func _get_status_icon(status: QuestDefinition.QuestStatus) -> String:
	"""Get icon for quest status"""
	match status:
		QuestDefinition.QuestStatus.ACTIVE:
			return "⚡"
		QuestDefinition.QuestStatus.AVAILABLE:
			return "●"
		QuestDefinition.QuestStatus.COMPLETED:
			return "✓"
		QuestDefinition.QuestStatus.FAILED:
			return "✗"
		_:
			return "○"

func _get_type_icon(quest_type: QuestDefinition.QuestType) -> String:
	"""Get icon for quest type"""
	match quest_type:
		QuestDefinition.QuestType.MAIN:
			return "📖"
		QuestDefinition.QuestType.CHARACTER:
			return "💬"
		QuestDefinition.QuestType.DISCOVERY:
			return "🔍"
		QuestDefinition.QuestType.OPERATIONAL:
			return "⚙️"
		QuestDefinition.QuestType.PRESTIGE:
			return "⭐"
		_:
			return "📌"

func _get_status_color(status: QuestDefinition.QuestStatus) -> Color:
	"""Get color for quest status"""
	match status:
		QuestDefinition.QuestStatus.ACTIVE:
			return Color(0.8, 1.0, 1.0, 1.0)
		QuestDefinition.QuestStatus.AVAILABLE:
			return Color(0.8, 1.0, 0.8, 1.0)
		QuestDefinition.QuestStatus.COMPLETED:
			return Color(1.0, 0.9, 0.6, 1.0)
		_:
			return Color(0.7, 0.7, 0.7, 1.0)

# ============================================================================
# QUEST DETAILS
# ============================================================================

func _select_quest(quest_id: String):
	"""Select a quest to view details"""
	selected_quest_id = quest_id
	_display_quest_details(quest_id)

func _display_quest_details(quest_id: String):
	"""Display detailed information for selected quest"""
	# Clear existing
	for child in detail_panel.get_children():
		child.queue_free()
	
	var quest_def = quest_definitions.get(quest_id)
	if not quest_def:
		return
	
	var container = VBoxContainer.new()
	container.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	
	# Title with type badge
	var title_box = HBoxContainer.new()
	
	var title = Label.new()
	title.text = quest_def.display_name
	title_box.add_child(title)
	
	var type_badge = Label.new()
	type_badge.text = _get_type_name(quest_def.quest_type)
	title_box.add_child(type_badge)
	
	container.add_child(title_box)
	container.add_child(HSeparator.new())
	
	# Description
	var desc = RichTextLabel.new()
	desc.bbcode_enabled = true
	desc.fit_content = true
	desc.text = quest_def.description
	container.add_child(desc)
	
	container.add_child(HSeparator.new())
	
	# Status-specific content
	var status = _get_quest_status(quest_id)
	
	match status:
		QuestDefinition.QuestStatus.ACTIVE:
			_add_active_quest_details(container, quest_id, quest_def)
		QuestDefinition.QuestStatus.AVAILABLE:
			_add_available_quest_details(container, quest_id, quest_def)
		QuestDefinition.QuestStatus.COMPLETED:
			_add_completed_quest_details(container, quest_id, quest_def)
		QuestDefinition.QuestStatus.LOCKED:
			_add_locked_quest_details(container, quest_id, quest_def)
	
	# Rewards section
	if quest_def.reward_funds or quest_def.reward_prestige or not quest_def.relationship_changes.is_empty():
		container.add_child(HSeparator.new())
		_add_rewards_section(container, quest_def)
	
	detail_panel.add_child(container)

func _add_active_quest_details(container: VBoxContainer, quest_id: String, quest_def: QuestDefinition):
	"""Add details for active quest"""
	var progress_data = QuestState.get_quest_progress(quest_id)
	if not progress_data:
		return
	
	var header = Label.new()
	header.text = "Objectives:"
	container.add_child(header)
	
	# List objectives with completion status
	for i in range(quest_def.objectives.size()):
		var obj = quest_def.objectives[i]
		var obj_progress = progress_data["objectives"].get(obj.objective_id, {})
		var is_completed = obj_progress.get("completed", false)
		
		var obj_box = HBoxContainer.new()
		
		var status_label = Label.new()
		status_label.text = "✓" if is_completed else "○"
		status_label.add_theme_color_override("font_color", Color.GOLD if is_completed else Color.GRAY)
		obj_box.add_child(status_label)
		
		var obj_label = RichTextLabel.new()
		obj_label.bbcode_enabled = true
		obj_label.fit_content = true
		obj_label.text = obj.description
		
		if is_completed:
			obj_label.add_theme_color_override("default_color", Color.GRAY)
		
		obj_box.add_child(obj_label)
		container.add_child(obj_box)
		
		# Show progress for count-based objectives
		if obj.target_count > 1:
			var current_count = obj_progress.get("count", 0)
			var progress_bar = ProgressBar.new()
			progress_bar.min_value = 0
			progress_bar.max_value = obj.target_count
			progress_bar.value = current_count
			progress_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			
			var progress_label = Label.new()
			progress_label.text = "  %d / %d" % [current_count, obj.target_count]
			
			container.add_child(progress_bar)
			container.add_child(progress_label)
	
	# Show expiration warning if applicable
	if quest_def.expires_after_days > 0:
		var start_day = progress_data.get("start_day", 0)
		var current_day = GameManager.current_day if GameManager else 0
		var days_remaining = quest_def.expires_after_days - (current_day - start_day)
		
		if days_remaining <= 3:
			var warning = Label.new()
			warning.text = "Expires in %d days!" % days_remaining
			warning.add_theme_color_override("font_color", Color.ORANGE_RED)
			container.add_child(warning)

func _add_available_quest_details(container: VBoxContainer, _quest_id: String, quest_def: QuestDefinition):
	"""Add details for available quest"""
	var header = Label.new()
	header.text = "This quest is ready to begin"
	header.add_theme_color_override("font_color", Color.LIGHT_GREEN)
	container.add_child(header)
	
	# Show trigger information if manual
	if quest_def.trigger_event.is_empty():
		var trigger_info = Label.new()
		trigger_info.text = "Visit the appropriate location to start this quest"
		trigger_info.add_theme_color_override("font_color", Color.GRAY)
		container.add_child(trigger_info)

func _add_completed_quest_details(container: VBoxContainer, quest_id: String, quest_def: QuestDefinition):
	"""Add details for completed quest"""
	var completion_day = QuestState.get_completion_day(quest_id)
	
	var header = Label.new()
	header.text = "✓ Completed on Day %d" % completion_day
	header.add_theme_color_override("font_color", Color.GOLD)
	container.add_child(header)
	
	# List what was accomplished
	var obj_header = Label.new()
	obj_header.text = "Objectives completed:"
	container.add_child(obj_header)
	
	for obj in quest_def.objectives:
		var obj_label = Label.new()
		obj_label.text = "  ✓ " + obj.description
		obj_label.add_theme_color_override("font_color", Color.GRAY)
		container.add_child(obj_label)

func _add_locked_quest_details(container: VBoxContainer, _quest_id: String, quest_def: QuestDefinition):
	"""Add details for locked quest"""
	var header = Label.new()
	header.text = "Prerequisites not met"
	header.add_theme_color_override("font_color", Color.GRAY)
	container.add_child(header)
	
	# List requirements
	var requirements: Array[String] = []
	
	if quest_def.required_day > 0:
		var current_day = GameManager.current_day if GameManager else 0
		if current_day < quest_def.required_day:
			requirements.append("Reach Day %d (currently Day %d)" % [quest_def.required_day, current_day])
	
	if not quest_def.required_quests.is_empty():
		for req_id in quest_def.required_quests:
			if not QuestState.is_quest_completed(req_id):
				var req_quest = quest_definitions.get(req_id)
				var req_name = req_quest.display_name if req_quest else req_id
				requirements.append("Complete: %s" % req_name)
	
	if not quest_def.required_relationship_level.is_empty():
		for npc_id in quest_def.required_relationship_level:
			var required_level = quest_def.required_relationship_level[npc_id]
			var current_level = RelationshipState.get_affinity(npc_id) if RelationshipState else 0
			if current_level < required_level:
				var npc_name = RelationshipState.get_npc_name(npc_id) if RelationshipState else npc_id
				requirements.append("Relationship with %s: %d (currently %d)" % [npc_name, required_level, current_level])
	
	if requirements.is_empty():
		var info = Label.new()
		info.text = "This quest will unlock soon..."
		info.add_theme_color_override("font_color", Color.GRAY)
		container.add_child(info)
	else:
		var req_header = Label.new()
		req_header.text = "Requirements:"
		container.add_child(req_header)
		
		for req in requirements:
			var req_label = Label.new()
			req_label.text = "  • " + req
			req_label.add_theme_color_override("font_color", Color.GRAY)
			container.add_child(req_label)

func _add_rewards_section(container: VBoxContainer, quest_def: QuestDefinition):
	"""Add rewards display"""
	var header = Label.new()
	header.text = "Rewards:"
	container.add_child(header)
	
	# Material rewards
	if quest_def.reward_funds:
		var reward_label = Label.new()
		reward_label.text = "   $%d" % quest_def.reward_funds
		reward_label.add_theme_color_override("font_color", Color.GOLD)
		
	if quest_def.reward_prestige:
		var reward_label = Label.new()
		reward_label.text = "   +%d Prestige" % quest_def.reward_prestige
		reward_label.add_theme_color_override("font_color", Color.GOLD)
		
	if quest_def.reward_items:
		var reward_label = Label.new()
		reward_label.text = "   Special Items"
		reward_label.add_theme_color_override("font_color", Color.GOLD)
	
	if quest_def.reward_books:
		var reward_label = Label.new()
		reward_label.text = "   Special Books"
		reward_label.add_theme_color_override("font_color", Color.GOLD)
	
	# TODO: defer reveal / display of choice driven rewards
	#if quest_def.custom_rewards:
	#	for reward_type in quest_def.custom_rewards.keys():
	#		var reward_label = Label.new()
	#		var reward_value = quest_def.custom_rewards[reward_type]
	#		reward_label.text = "  • %s: %s" % [reward_type.capitalize(), str(reward_value)]
	#		reward_label.add_theme_font_size_override("font_size", 14)
	#		reward_label.add_theme_color_override("font_color", Color.GOLD)
	#		container.add_child(reward_label)
	
	# Relationship changes
	if not quest_def.relationship_changes.is_empty():
		for npc_id in quest_def.relationship_changes:
			var affinity_change = quest_def.relationship_changes[npc_id]
			var npc_name = RelationshipState.get_npc_name(npc_id) if RelationshipState else npc_id
			
			var rel_label = Label.new()
			var change_text = "+%d" % affinity_change if affinity_change > 0 else str(affinity_change)
			rel_label.text = "  💬 %s %s with %s" % [
				change_text,
				"Affinity" if abs(affinity_change) == 1 else "Affinity",
				npc_name
			]
			rel_label.add_theme_color_override("font_color", Color.LIGHT_PINK)
			container.add_child(rel_label)

func _get_type_name(quest_type: QuestDefinition.QuestType) -> String:
	"""Get display name for quest type"""
	match quest_type:
		QuestDefinition.QuestType.MAIN:
			return "Main Story"
		QuestDefinition.QuestType.CHARACTER:
			return "Character"
		QuestDefinition.QuestType.DISCOVERY:
			return "Discovery"
		QuestDefinition.QuestType.OPERATIONAL:
			return "Operational"
		QuestDefinition.QuestType.PRESTIGE:
			return "Prestige"
		_:
			return "Side Quest"

func _get_type_color(quest_type: QuestDefinition.QuestType) -> Color:
	"""Get color for quest type"""
	match quest_type:
		QuestDefinition.QuestType.MAIN:
			return Color.GOLD
		QuestDefinition.QuestType.CHARACTER:
			return Color.LIGHT_PINK
		QuestDefinition.QuestType.DISCOVERY:
			return Color.LIGHT_BLUE
		QuestDefinition.QuestType.OPERATIONAL:
			return Color.LIGHT_GREEN
		QuestDefinition.QuestType.PRESTIGE:
			return Color.PURPLE
		_:
			return Color.GRAY

# ============================================================================
# FILTER HANDLING
# ============================================================================

func _on_filter_changed(new_filter: FilterMode):
	"""Handle filter button press"""
	current_filter = new_filter
	update_quest_list()
	
	# Clear selection when filter changes
	selected_quest_id = ""
	for child in detail_panel.get_children():
		child.queue_free()

# ============================================================================
# EVENT HANDLERS
# ============================================================================

func _on_quest_started(_payload: Dictionary):
	"""Handle quest start event"""
	if is_visible_in_tree():
		refresh()

func _on_quest_completed(_payload: Dictionary):
	"""Handle quest completion event"""
	if is_visible_in_tree():
		refresh()

func _on_quest_failed(_payload: Dictionary):
	"""Handle quest failure event"""
	if is_visible_in_tree():
		refresh()

func _on_quest_unlocked(_payload: Dictionary):
	"""Handle quest unlock event"""
	if is_visible_in_tree():
		refresh()

func _on_objective_completed(payload: Dictionary):
	"""Handle objective completion"""
	# Just update the selected quest if it matches
	var quest_id = payload.get("quest_id", "")
	if quest_id == selected_quest_id and is_visible_in_tree():
		_display_quest_details(quest_id)
