extends Node

## Central storage for NPC visit scheduling and persistence
## Tracks which NPCs are currently visiting, their visit type, and interaction status

# ============================================================================
# VISIT TYPES
# ============================================================================

enum VisitType {
	TRANSIENT,   # Frequency-based visit, despawns if not interacted
	PERSISTENT   # Quest/event-driven, respawns until interacted
}

# ============================================================================
# VISIT DATA STRUCTURES
# ============================================================================

## Active visits: npc_id -> NPCVisit
var active_visits: Dictionary = {}

## Visit cooldowns: npc_id -> days_until_next_visit
var visit_cooldowns: Dictionary = {}

## Persistent visit triggers: npc_id -> Array[trigger_reason]
var persistent_triggers: Dictionary = {}

## Interaction tracking for current day
var interacted_today: Array[String] = []

## NPCVisit - Runtime visit data
class NPCVisit:
	var npc_id: String = ""
	var visit_type: VisitType = VisitType.TRANSIENT
	var spawn_room: String = "entrance_conservatory"
	var spawn_position: Vector2 = Vector2.ZERO
	var roam_bounds: Rect2i = Rect2i()
	var trigger_reason: String = ""  # quest_id, tier_unlock, etc.
	var has_interacted: bool = false
	var day_spawned: int = 0
	var available_dialogues: Array[String] = []  # Prioritized dialogue list
	
	func _init(id: String = "", type: VisitType = VisitType.TRANSIENT):
		npc_id = id
		visit_type = type

# ============================================================================
# INITIALIZATION
# ============================================================================

func _ready():
	Signals.subscribe("game.day.started", _on_day_started, self)
	Signals.subscribe("game.day.ended", _on_day_ended, self)
	Signals.subscribe("npc.interacted", _on_npc_interacted, self)

# ============================================================================
# VISIT SCHEDULING
# ============================================================================

func schedule_visit(npc_id: String, visit_type: VisitType, reason: String = "") -> NPCVisit:
	"""Schedule an NPC visit, returns the visit data"""
	if active_visits.has(npc_id):
		# Already visiting - upgrade to persistent if needed
		var existing = active_visits[npc_id] as NPCVisit
		if visit_type == VisitType.PERSISTENT and existing.visit_type == VisitType.TRANSIENT:
			existing.visit_type = VisitType.PERSISTENT
			existing.trigger_reason = reason
			_add_persistent_trigger(npc_id, reason)
		return existing
	
	var visit = NPCVisit.new(npc_id, visit_type)
	visit.trigger_reason = reason
	visit.day_spawned = GameManager.current_day if GameManager else 0
	
	# Set spawn location (default: entrance_conservatory)
	var rel = RelationshipState.get_relationship(npc_id)
	if rel and rel.visit_location != "":
		visit.spawn_room = rel.visit_location
	
	active_visits[npc_id] = visit
	
	if visit_type == VisitType.PERSISTENT:
		_add_persistent_trigger(npc_id, reason)
	
	# Clear any cooldown since they're visiting now
	visit_cooldowns.erase(npc_id)
	
	#print("NPCVisitState: Scheduled %s visit for %s (reason: %s)" % [
	#	"persistent" if visit_type == VisitType.PERSISTENT else "transient",
	#	npc_id,
	#	reason
	#])
	
	return visit

func cancel_visit(npc_id: String, reason: String = ""):
	"""Cancel an active visit"""
	if not active_visits.has(npc_id):
		return
	
	var visit = active_visits[npc_id] as NPCVisit
	
	# For persistent visits, only cancel if the specific trigger is resolved
	if visit.visit_type == VisitType.PERSISTENT and reason != "":
		_remove_persistent_trigger(npc_id, reason)
		if _has_persistent_triggers(npc_id):
			return  # Still has other reasons to stay
	
	active_visits.erase(npc_id)
	print("NPCVisitState: Cancelled visit for %s" % npc_id)

func is_visiting(npc_id: String) -> bool:
	"""Check if NPC is currently scheduled to visit"""
	return active_visits.has(npc_id)

func get_visit(npc_id: String) -> NPCVisit:
	"""Get visit data for NPC"""
	return active_visits.get(npc_id, null)

func get_all_active_visits() -> Array[NPCVisit]:
	"""Get all active NPC visits"""
	var visits: Array[NPCVisit] = []
	for visit in active_visits.values():
		visits.append(visit)
	return visits

# ============================================================================
# COOLDOWN MANAGEMENT
# ============================================================================

func start_cooldown(npc_id: String):
	"""Start visit cooldown after a transient visit ends without interaction"""
	var rel = RelationshipState.get_relationship(npc_id)
	if rel and rel.visit_frequency > 0:
		visit_cooldowns[npc_id] = rel.visit_frequency
		#print("NPCVisitState: Started %d day cooldown for %s" % [rel.visit_frequency, npc_id])

func decrement_cooldowns():
	"""Decrement all cooldowns (called at day start)"""
	var ready_to_visit: Array[String] = []
	
	for npc_id in visit_cooldowns.keys():
		visit_cooldowns[npc_id] -= 1
		if visit_cooldowns[npc_id] <= 0:
			ready_to_visit.append(npc_id)
			visit_cooldowns.erase(npc_id)
	
	return ready_to_visit

func get_cooldown(npc_id: String) -> int:
	"""Get remaining cooldown days for NPC"""
	return visit_cooldowns.get(npc_id, 0)

func is_on_cooldown(npc_id: String) -> bool:
	"""Check if NPC is on visit cooldown"""
	return visit_cooldowns.has(npc_id)

# ============================================================================
# INTERACTION TRACKING
# ============================================================================

func record_interaction(npc_id: String):
	"""Record that player interacted with NPC today"""
	if not npc_id in interacted_today:
		interacted_today.append(npc_id)
	
	var visit = get_visit(npc_id)
	if visit:
		visit.has_interacted = true

func has_interacted_today(npc_id: String) -> bool:
	"""Check if player has interacted with NPC today"""
	return npc_id in interacted_today

# ============================================================================
# DIALOGUE PRIORITY
# ============================================================================

func set_available_dialogues(npc_id: String, dialogues: Array[String]):
	"""Set prioritized dialogue list for NPC"""
	var visit = get_visit(npc_id)
	if visit:
		visit.available_dialogues = dialogues

func get_priority_dialogue(npc_id: String) -> String:
	"""Get highest priority dialogue for NPC"""
	var visit = get_visit(npc_id)
	if visit and visit.available_dialogues.size() > 0:
		return visit.available_dialogues[0]
	return ""

# ============================================================================
# PERSISTENT TRIGGER MANAGEMENT
# ============================================================================

func _add_persistent_trigger(npc_id: String, reason: String):
	if not persistent_triggers.has(npc_id):
		persistent_triggers[npc_id] = []
	if not reason in persistent_triggers[npc_id]:
		persistent_triggers[npc_id].append(reason)

func _remove_persistent_trigger(npc_id: String, reason: String):
	if persistent_triggers.has(npc_id):
		persistent_triggers[npc_id].erase(reason)
		if persistent_triggers[npc_id].is_empty():
			persistent_triggers.erase(npc_id)

func _has_persistent_triggers(npc_id: String) -> bool:
	return persistent_triggers.has(npc_id) and persistent_triggers[npc_id].size() > 0

func get_persistent_triggers(npc_id: String) -> Array:
	return persistent_triggers.get(npc_id, [])

# ============================================================================
# EVENT HANDLERS
# ============================================================================

func _on_day_started(_payload: Dictionary):
	"""Reset daily interaction tracking"""
	interacted_today.clear()

func _on_day_ended(_payload: Dictionary):
	"""Process end-of-day visit cleanup"""
	var visits_to_remove: Array[String] = []
	
	for npc_id in active_visits.keys():
		var visit = active_visits[npc_id] as NPCVisit
		
		if visit.visit_type == VisitType.TRANSIENT and not visit.has_interacted:
			# Transient visit missed - start cooldown
			visits_to_remove.append(npc_id)
			start_cooldown(npc_id)
		elif visit.visit_type == VisitType.PERSISTENT and visit.has_interacted:
			# Persistent visit completed - check if all triggers resolved
			if not _has_persistent_triggers(npc_id):
				visits_to_remove.append(npc_id)
	
	for npc_id in visits_to_remove:
		active_visits.erase(npc_id)
	
	# Persistent visits that weren't interacted with stay active

func _on_npc_interacted(payload: Dictionary):
	"""Handle NPC interaction event"""
	var npc_id = payload.get("npc_id", "")
	if npc_id != "":
		record_interaction(npc_id)

# ============================================================================
# PERSISTENCE
# ============================================================================

func serialize() -> Dictionary:
	"""Serialize state for saving"""
	var visits_data = {}
	for npc_id in active_visits:
		var visit = active_visits[npc_id] as NPCVisit
		visits_data[npc_id] = {
			"visit_type": visit.visit_type,
			"spawn_room": visit.spawn_room,
			"trigger_reason": visit.trigger_reason,
			"has_interacted": visit.has_interacted,
			"day_spawned": visit.day_spawned
		}
	
	return {
		"active_visits": visits_data,
		"visit_cooldowns": visit_cooldowns.duplicate(),
		"persistent_triggers": persistent_triggers.duplicate()
	}

func deserialize(data: Dictionary):
	"""Load state from save data"""
	active_visits.clear()
	
	var visits_data = data.get("active_visits", {})
	for npc_id in visits_data:
		var vd = visits_data[npc_id]
		var visit = NPCVisit.new(npc_id, vd.get("visit_type", VisitType.TRANSIENT))
		visit.spawn_room = vd.get("spawn_room", "entrance_conservatory")
		visit.trigger_reason = vd.get("trigger_reason", "")
		visit.has_interacted = vd.get("has_interacted", false)
		visit.day_spawned = vd.get("day_spawned", 0)
		active_visits[npc_id] = visit
	
	visit_cooldowns = data.get("visit_cooldowns", {})
	persistent_triggers = data.get("persistent_triggers", {})
