extends CharacterBody2D

const SPEED = 200.0
const NIGHT_SPEED = 150.0

var is_night_mode = false
var health = 100
var spectral_energy = 50  # For night ghost encounters

# Camera reference
@onready var camera = $Camera2D

func _ready():
	Signals.subscribe("game.day.started", _on_day_started, self)
	Signals.subscribe("game.night.started", _on_night_started, self)
	
	if camera:
		camera.enabled = true
		# Zoom out to see more of the game area
		# Smaller zoom values = more zoomed out (default is 1,1)
		camera.zoom = Vector2(1, 1)

func _physics_process(delta):
	var input_vector = Vector2.ZERO
	input_vector.x = Input.get_axis("ui_left", "ui_right")
	input_vector.y = Input.get_axis("ui_up", "ui_down")
	
	if input_vector.length() > 0:
		input_vector = input_vector.normalized()
		var current_speed = NIGHT_SPEED if is_night_mode else SPEED
		velocity = input_vector * current_speed
	else:		
		delta = 0
		velocity = velocity.move_toward(Vector2.ZERO, SPEED + delta)
	
	move_and_slide()

func _on_day_started(payload: Dictionary):
	is_night_mode = false
	health = 100
	spectral_energy = 50

func _on_night_started(payload: Dictionary):
	is_night_mode = true

func interact():
	# Placeholder for interaction system
	# In full game: check for nearby furniture, books, guests, ghosts
	pass

func use_spectral_tool():
	if is_night_mode and spectral_energy > 10:
		spectral_energy -= 10
