extends Node
class_name SignalBus

# DEBUG_MODES
const DEBUG = true
const FILTER_SIGNALS = {
	"noisy.signals.here": true,
	"room": true,
}

const MONITOR = false
const MONITOR_SIGNALS = {
	"cutscene.actor.move.requested": false,
	"cutscene.actor.move.completed": false,
	"dialogue.requested": false,
	"dialogue.completed": true,
	"npc.spawn.requested": true,
	"npc.spawned": true
}

# A single generic stream for easy logging/recording
signal event(name: String, payload: Dictionary)

# GameManageri
signal game_day_started(day: int)
signal game_day_ended(day: int)
signal game_admin_started(day: int)
signal game_admin_toggled()
signal game_night_started(day: int)
signal game_night_ended(day: int)
signal game_cycle_complete(new_day: int)

# Doors
signal door_used(door_id: String, from_room_id: String, to_room_id: String)
signal door_transition_started(from_room_id: String, to_room_id: String)
signal door_transition_completed(to_room_id: String)
signal door_unlocked(door_id: String)

# EstateMap
signal estate_initialized()
signal estate_unlock_request(room_id: String, key_item: String)
signal estate_room_unlocked(room_id: String)
signal estate_room_cleared(room_id: String)
signal estate_wing_completed(wing: int)

# Inventory UsageInv	
signal inventory_loaded(data: Dictionary)
signal inventory_item_added(item_id: String, item_def: ItemDefinition, quantity: int, total: int)
signal inventory_item_examined(item_def: ItemDefinition)
signal inventory_item_purchased(item_id: String, item_def: ItemDefinition, price: int)
signal inventory_item_removed(item_id: String, item_def: ItemDefinition, quantity: int, remaining: int)
signal inventory_item_sold(item_id: String, item_def: ItemDefinition, value: int)
signal inventory_placement_started(item_id: String, item_def: ItemDefinition)
signal inventory_placement_cancelled(item_id: String)
signal inventory_placement_confirmed(item_id: String, position: Vector2i)
signal inventory_consumable_used(item_id: String, item_def: ItemDefinition, damage: float, duration: int, target: Node)
signal inventory_quickslot_assigned(slot_index: int, item_id: String)
signal inventory_quickslot_cleared(slot_index: int)

# Player
signal player_interact_item() # TODO:
signal player_input_blocked(is_blocked: bool)
signal simulation_paused(is_paused: bool)
signal cutscene_actor_move_requested(actor_id: String,  target_position: Vector2i, speed_multiplier: float)
signal cutscene_actor_move_completed(actor_id: String)

# Quests
signal quest_started(quest_id: String)
signal quest_completed(quest_id: String)
signal quest_failed(quest_id: String)
signal quest_item_used(quest_id: String, item_id: String, context: Dictionary)
signal quest_unlocked(quest_id: String)
signal quest_objective_completed(quest_id: String, objective_id: String)
signal quest_choice_made(quest_id: String, choice_id: String)

# Relationships
signal relationship_affinity_changed(npc_id: String, amount: int)
signal relationship_tier_changed(npc_id: String, new_tier: int)
signal relationship_item_given(npc: Node, item_id: String, item_def: ItemDefinition)
signal relationship_gift_given(npc_id: String, item_id: String)
signal npc_visit_requested(npc_id: String)
signal npc_visits_scheduled(day: int, visit_count: int, visits: Array)
signal npc_spawn_requested(npc_id: String, spawn_room_id: String, local_tile: Vector2i, persist: bool)
signal npc_spawned(npc_id: String, npc_name: String, position: Vector2i, room_id: String)
signal npc_despawned(npc_id: String, npc_name: String)
signal npc_interacted(npc_id: String, npc_name: String, dialogue_id: String)
signal npc_interaction_available(npc_name: String, position: Vector2i)
signal npc_interaction_unavailable(npc_name: String)
signal dialogue_completed(npc_name: String, dialogue_id: String)
signal dialogue_requested(npc_id: String, dialogue_id: String, cutscene_mode: bool)

# Room Streaming
signal room_streaming_load_started(room_id: String)
signal room_streaming_load_completed(room_id: String, duration: float)
signal room_streaming_load_failed(room_id: String)
signal room_streaming_unloaded(room_id: String)
signal room_streaming_buffered(room_id: String)
signal room_streaming_reactivated(room_id: String)
signal room_streaming_evicted(room_id: String)
signal room_streaming_lod_changed(room_id: String, old_lod: int, new_lod: int)
signal room_streaming_memory_warning(current_mb: float, limit_mb: float)
# signal room_streaming_metrics_updated(metrics: StreamingMetrics)

# Title Screen
signal title_screen_opened()
signal title_screen_closed()
signal menu_navigation(direction: String)

# saVe and load
signal game_saved(slot_name: String)
signal game_loaded(slot_name: String)
signal save_failed(slot_name: String, reason: String)
signal load_failed(slot_name: String, reason: String)

# naVigation
signal nav_rebuild_request(delta: int)
# UI signals
signal ui_panel_closed(id: String)
signal ui_notification(message: String, type: String)
signal ui_show_interaction_prompt(data: Dictionary)
signal ui_hide_interaction_prompt(data: Dictionary)

# Subscription management
# event_name -> Array of {callback: Callable, subscriber: Object}
var _subscriptions: Dictionary = {}

# Helper to publish both generic and typed channels.
func publish(event_name: String, payload := {}):
	emit_signal("event", name, payload)
	
	if DEBUG and not FILTER_SIGNALS.has(event_name):
		if not FILTER_SIGNALS.has(event_name.get_slice(".", 0)):
			print("[SIGNALS] ", event_name, payload)
	
	if MONITOR and MONITOR_SIGNALS.has(event_name) and MONITOR_SIGNALS.get(event_name):
		print("[SIGNALS] ", event_name, payload)
	
	# Bridge a few common names to typed signals
	match event_name:
		"game.day.started": 
			emit_signal("game_day_started", payload.get("day", 0))
		"game.day.ended": 
			emit_signal("game_day_ended", payload.get("day", 0))
		"game.admin.started": 
			emit_signal("game_admin_started", payload.get("day", 0))
		"game.admin.toggled": 
			emit_signal("game_admin_toggled", null)
		"game.night.started": 
			emit_signal("game_night_started", payload.get("day", 0))
		"game.night.ended": 
			emit_signal("game_night_ended", payload.get("day", 0))
		"game.cycle.complete": 
			emit_signal("game_cycle_complete", payload.get("day", 0))
		"estate.initialized":
			emit_signal("estate_initialized")
		"estate.unlock.request":
			emit_signal("estate_unlock_request",
				payload.get("room_id", ""),
				payload.get("key_item", ""))
		"estate.room.unlocked":
			emit_signal("estate_room_unlocked",
				payload.get("room_id", ""))
		"estate.room.cleared":
			emit_signal("estate_room_cleared",
				payload.get("room_id", ""))
		"estate.wing.completed":
			emit_signal("estate_wing_completed",
				 payload.get("wing", 0)) 
		"door.used":
			emit_signal("door_used",
				payload.get("door_id", ""),
				payload.get("from_room_id", ""),
				payload.get("to_room_id", ""))
		"door.transition.started":
			emit_signal("door_transition_started",
				payload.get("from_room_id", ""),
				payload.get("to_room_id", ""))
		"door.transition.completed":
			emit_signal("door_transition_completed",
				payload.get("to_room_id", ""))
		"door.unlocked":
			emit_signal("door_unlocked",
				payload.get("door_id", ""))
		"inventory.loaded":
			emit_signal("inventory_loaded",
				payload.get("data", {}))
		"inventory.item.added":
			emit_signal("inventory_item_added",
				payload.get("item_id", ""),
				payload.get("item_def", ""),
				payload.get("quantity", 0),
				payload.get("total", 0))
		"inventory.item.examined":
			emit_signal("inventory_item_examined",
				payload.get("item_def", ""))
		"inventory.item.purchased":
			emit_signal("inventory_item_purchased",
				payload.get("item_id", ""),
				payload.get("item_def", ""),
				payload.get("price", 0))
		"inventory.item.removed":
			emit_signal("inventory_item_removed",
				payload.get("item_id", ""),
				payload.get("item_def", ""),
				payload.get("quantity", 0),
				payload.get("remaining", 0))
		"inventory.item.sold":
			emit_signal("inventory_item_sold",
				payload.get("item_id", ""),
				payload.get("item_def", ""),
				payload.get("value", 0))
		"inventory.placement.started":
			emit_signal("inventory_placement_started",
				payload.get("item_id", ""),
				payload.get("item_def", ""))
		"inventory.placement.cancelled":
			emit_signal("inventory_placement_cancelled",
				payload.get("item_id", ""))
		"inventory.placement.confirmed":
			emit_signal("inventory_placement_confirmed",
				payload.get("item_id", ""),
				payload.get("position", null))
		"inventory.consumable.used":
			emit_signal("inventory_consumable_used",
				payload.get("item_id", ""),
				payload.get("item_def", ""),
				payload.get("damage", 0.0),
				payload.get("duration", 0),
				payload.get("target", null))
		"inventory.quickslot.assigned":
			emit_signal("inventory_quickslot_assigned",
				payload.get("slot_index", 0),
				payload.get("item_id", ""))
		"inventory.quickslot.cleared":
			emit_signal("inventory_quickslot_cleared",
				payload.get("slot_index", 0))
		"nav.rebuild.request":
			emit_signal("nav_rebuild_request",
				payload.get("delta", 0))
		"player.interact.shelf":
			emit_signal("player_interact_shelf",
				payload.get("shelf", null))
		"player.input.blocked":
			emit_signal("player_input_blocked",
				payload.get("is_blocked", false))
		"simulation.paused":
			emit_signal("simulation_paused",
				payload.get("is_blocked", false))
		"cutscene.actor.move.requested":
			emit_signal("cutscene_actor_move_requested",
				payload.get("actor_id", ""),
				payload.get("target_position", Vector2i(0,0)),
				payload.get("speed_multiplier", 1.0)	)
		"cutscene.actor.move.completed":
			emit_signal("cutscene_actor_move_completed",
				payload.get("actor_id", ""))
		"quest.started":
			emit_signal("quest_started",
				payload.get("quest_id", ""))
		"quest.completed":
			emit_signal("quest_completed",
				payload.get("quest_id", ""))
		"quest.failed":
			emit_signal("quest_failed",
				payload.get("quest_id", ""))
		"quest.item.used":
			emit_signal("quest_item_used",
				payload.get("quest_id", ""),
				payload.get("item_id", ""),
				payload.get("data", {}))	
		"quest.unlocked":
			emit_signal("quest_unlocked",
				payload.get("quest_id", ""))
		"quest.objective.completed":
			emit_signal("quest_objective_completed",
				payload.get("quest_id", ""),
				payload.get("objective_id",""))
		"quest.choice.made":
			emit_signal("quest_choice_made",
				payload.get("quest_id", ""),
				payload.get("choice_id",""))
		"relationship.affinity.changed":
			emit_signal("relationship_affinity_changed",
				payload.get("npc_id", ""),
				payload.get("amount",0))
		"relationship.tier.changed":
			emit_signal("relationship_tier_changed",
				payload.get("npc_id", ""),
				payload.get("new_tier",0))
		"dialogue.requested":
			emit_signal("dialogue_requested",
				payload.get("npc_id", ""),
				payload.get("dialogue_id",""),
				payload.get("cutscene_mode", false)
				)
		"dialogue.completed":
			emit_signal("dialogue_completed",
				payload.get("npc_id", ""),
				payload.get("dialogue_id",""))
		"relationship.item.given":
			emit_signal("relationship_item_given",
				payload.get("npc", null),
				payload.get("item_name", ""),
				payload.get("item_def", null))
		"relationship.gift.given":
			emit_signal("relationship_gift_given",
				payload.get("npc_id", ""),
				payload.get("item_id",""))
		"npc.visit.requested":
			emit_signal("npc_visit_requested",
				payload.get("npc_id", ""))
		"npc.visits.scheduled":
			emit_signal("npc_visits_scheduled",
				payload.get("day", 0),
				payload.get("visit_count", 0),
				payload.get("visits", []))
		"npc.spawn.requested":
			emit_signal("npc_spawn_requested",
				payload.get("npc_id", ""),
				payload.get("spawn_room_id", ""),
				payload.get("local_tile", Vector2i.ZERO),
				payload.get("persist", true))
		"npc.spawned":
			emit_signal("npc_spawned",
				payload.get("npc_id", ""),
				payload.get("npc_name", ""),
				payload.get("position", Vector2.ZERO),
				payload.get("room_id", ""))
		"npc.despawned":
			emit_signal("npc_despawned",
				payload.get("npc_id", ""),
				payload.get("npc_name", ""))
		"npc.interacted":
			emit_signal("npc_interacted",
			payload.get("npc_id", ""),
			payload.get("npc_name", ""),
			payload.get("dialogue_id", ""))
		"npc.interaction.available":
			emit_signal("npc_interaction_available",
				payload.get("npc_name", ""),
				payload.get("position", null))
		"npc.interaction.unavailable":
			emit_signal("npc_interaction_unavailable",
				payload.get("npc_name", ""))
		"room.streaming.load_started":
			emit_signal("room_streaming_load_started",
				payload.get("room_id", ""))
		"room.streaming.load_completed":
			emit_signal("room_streaming_load_completed",
				payload.get("room_id", ""),
				payload.get("duration", 0.0))
		"room.streaming.load_failed":
			emit_signal("room_streaming_load_failed",
				payload.get("room_id", ""))
		"room.streaming.unloaded":
			emit_signal("room_streaming_unloaded",
				payload.get("room_id", ""))
		"room.streaming.buffered":
			emit_signal("room_streaming_buffered",
				payload.get("room_id", ""))
		"room.streaming.reactivated":
			emit_signal("room_streaming_reactivated",
				payload.get("room_id", ""))				
		"room.streaming.evicted":
			emit_signal("room_streaming_evicted",
				payload.get("room_id", ""))
		"room.streaming.lod_changed":
			emit_signal("room_streaming_lod_changed",
				payload.get("room_id", ""),
				payload.get("old_lod", 0),
				payload.get("new_lod", 0))
		"room.streaming.memory_warning":
			emit_signal("room_streaming_memory_warning",
					payload.get("current_mb", 0.0),
					payload.get("limit_mb", 0.0))
		"ui.notification":
			print("[!] ", payload.get("message", ""))
			emit_signal("ui_notification",
				payload.get("message", ""),
				payload.get("type", ""))
		"ui.show.interaction_prompt":
			emit_signal("ui_show_interaction_prompt",
				payload.get("data", {}))
		"ui.hide.interaction_prompt":
			emit_signal("ui_hide_interaction_prompt",
				payload.get("data", {}))
		"ui.panel.closed":
			emit_signal("ui_panel_closed",
				payload.get("id",""))
		"title.screen.opened":
			emit_signal("title_screen_opened")
		"title.screen.closed":
			emit_signal("title_screen_closed")
		"menu.navigation":
			emit_signal("menu_navigation",
				payload.get("direction", "down"))
		"game.saved":
			emit_signal("game_saved",
				payload.get("slot_name", ""))
		"game.loaded":
			emit_signal("game_loaded",
				payload.get("slot_name", ""))
		"save.failed":
			emit_signal("save_failed",
				payload.get("slot_name", ""),
				payload.get("reason", ""))
		"load.failed":
			emit_signal("load_failed",
				payload.get("slot_name", ""),
				payload.get("reason", ""))
		_:
			pass
			# print("No match for SignalBus signal: ", event_name)
		

	# Call subscribed callbacks
	if _subscriptions.has(event_name):
			var subscribers = _subscriptions[event_name]
			# Iterate backwards so we can safely remove dead subscriptions
			for i in range(subscribers.size() - 1, -1, -1):
				var sub = subscribers[i]
				# Clean up invalid subscriptions
				if not is_instance_valid(sub.subscriber):
					subscribers.remove_at(i)
					print("invalid subscriber: ", sub)
					continue
				# Call the callback with the payload
				sub.callback.call(payload)

func subscribe(event_name: String, callback: Callable, subscriber: Object = null) -> void:
		"""
		Subscribe to an event by name.
		Args:
			event_name: The name of the event to subscribe to (e.g., "market_refreshed")
			callback: A Callable that will be invoked with the event payload
			subscriber: Optional reference to the subscribing object for automatic cleanup
		"""
		if not _subscriptions.has(event_name):
				_subscriptions[event_name] = []

		var sub_info = {
				"callback": callback,
				"subscriber": subscriber if subscriber else null
		}

		_subscriptions[event_name].append(sub_info)

func unsubscribe(event_name: String, callback: Callable) -> void:
	"""
	Unsubscribe a specific callback from an event.
	Args:
		 event_name: The name of the event
		callback: The Callable to remove
	"""
	if not _subscriptions.has(event_name):
		return

	var subscribers = _subscriptions[event_name]
	for i in range(subscribers.size() - 1, -1, -1):
			if subscribers[i].callback == callback:
					subscribers.remove_at(i)
					print("SignalBus: Unsubscribed from '%s'" % event_name)
					break

	# Clean up empty subscription lists
	if subscribers.is_empty():
			_subscriptions.erase(event_name)

func unsubscribe_all(subscriber: Object) -> void:
	"""
	Unsubscribe all callbacks from a specific subscriber object.
	Args:
		subscriber: The object whose subscriptions should be removed
	"""
	for event_name in _subscriptions.keys():
		var subscribers = _subscriptions[event_name]
		for i in range(subscribers.size() - 1, -1, -1):
			if subscribers[i].subscriber == subscriber:
				subscribers.remove_at(i)

		# Clean up empty subscription lists
		if subscribers.is_empty():
			_subscriptions.erase(event_name)

		print("SignalBus: Unsubscribed all events for %s" % subscriber.name if "name" in subscriber else str(subscriber))
