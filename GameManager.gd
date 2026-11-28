extends Node

enum GameState { DAY, ADMIN, NIGHT }

var current_state = GameState.DAY
var current_day = 1
var day_timer = 0.0
var night_timer = 0.0

# Game configuration
const DAY_DURATION = 180.0  # 3 minutes per day cycle
const NIGHT_DURATION = 300.0  # 5 minutes per night cycle

# Core game data
var library_data = {
	# "funds": 10000, # DEPRECATED: use the FinancialSystem :)
	"daily_visitors": 0,
	# "satisfaction_score": 0.0, # DEPRECATED: use the VisitQualitySystem :)
	# "collection_quality": 0, # DEPRECATED: use the CollectionQualitySysytem :)
	"prestige": 0
}

func _on_room_unlocked(_payload: Dictionary):
	pass

func _ready():
	Signals.subscribe("estate.room.unlocked", _on_room_unlocked, self)
	Signals.subscribe("fin.day.summary", _on_fin_day_summary, self)
	
	# Game loop
	start_menu()

func _process(delta):
	match current_state:
		GameState.DAY:
			day_timer += delta
			if day_timer >= DAY_DURATION:
				end_day()
		GameState.NIGHT:
			night_timer += delta
			if night_timer >= NIGHT_DURATION:
				end_night()

func start_menu():
	print("Welcome to Library Science!")

func start_day():
	current_state = GameState.DAY
		
	if current_day == 1:
		_start_day()
		# TODO: TileMap <> Room <> Coordinate API issues in NPCSpawner
		# await _start_tutorial()
	else:
		_start_day()
	
func _start_day():
	#DEBUG CQS: CollectionQuality.print_quality_report()
	day_timer = 0.0
	
	library_data["daily_visitors"] = 0
	library_data["satisfaction_score"] = 0.0
	
	Signals.publish("game.day.started")
	print("Day %d begins" % current_day)

func end_day():
	Signals.publish("game.day.ended")
	
	current_state = GameState.ADMIN
	
	Signals.publish("game.admin.started")
	
func start_night():
	current_state = GameState.NIGHT
	night_timer = 0.0

	Signals.publish("game.night.started")
	print("Night %d begins - the library is empty..." % current_day)

func end_night():
	current_day += 1
	
	Signals.publish("game.cycle.complete")
	start_day() # TODO: not this?

func _on_fin_day_summary(payload: Dictionary):
	print("Day %d complete. Earned: $%d" % [current_day, payload['net']])

func _debug_skip_day():
	match current_state:
		GameState.DAY:
			# DEV: print("DEBUG: Forcing end of day")
			day_timer = DAY_DURATION
			end_day()  # opens AdminPanel, tallies finances

		GameState.NIGHT:
			# DEV: print("DEBUG: Forcing end of night")
			night_timer = NIGHT_DURATION
			end_night()  # increments day and calls start_day()

func _start_tutorial() -> void:
	# Wait for the game scene to be fully loaded and systems ready
	# This is crucial when transitioning from TitleScreen
	await _wait_for_scene_ready()
	
	var cutscene = load("res://Resources/Cutscenes/template.tres")
	if not cutscene:
		push_error("Failed to load cutscene!")
		_start_day()
		return
	
	CutsceneController.play_cutscene(cutscene)
	await CutsceneController.cutscene_completed
	
	_start_day()

## Wait for the current scene to be fully loaded and key systems available
## This handles the asynchronous nature of change_scene_to_file()
func _wait_for_scene_ready() -> void:
	# Wait for scene tree to settle
	await get_tree().process_frame
	
	# Wait until the current scene is the Day scene (not TitleScreen)
	var max_attempts = 60  # ~1 second at 60fps
	var attempts = 0
	
	while attempts < max_attempts:
		var current_scene = get_tree().current_scene
		
		# Check if we're in the Day scene (has NPCSpawner in tree)
		if current_scene and current_scene.name != "TitleScreen":
			# Also verify NPCSpawner is in its group
			var npc_spawner = get_tree().get_first_node_in_group("npc_spawners")
			if npc_spawner:
				# print("[GameManager] Scene ready, NPCSpawner available")
				return
		
		await get_tree().process_frame
		attempts += 1
	
	push_warning("[GameManager] Scene may not be fully ready after %d frames" % max_attempts)
