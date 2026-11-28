extends Node2D
## Walk-around test harness for the converted maps (run PalaceMapPreview.tscn with F6).
## Arrow keys move a test body; C toggles the collision overlay; walking onto a door
## switches maps by listening to the map's transfer_requested signal.

@export_file("*.tscn") var start_map: String = "res://maps/palace/Palace_Map001.tscn"
@export var start_tile: Vector2i = Vector2i(12, 7)
const SPEED := 200.0

var _map: Node2D
var _player: CharacterBody2D
var _camera: Camera2D
var _overlay := false


func _ready() -> void:
	_player = CharacterBody2D.new()
	_player.add_to_group("player")
	var shape := CollisionShape2D.new()
	var rect := RectangleShape2D.new()
	rect.size = Vector2(24, 24)
	shape.shape = rect
	_player.add_child(shape)
	var body := Polygon2D.new()
	body.polygon = PackedVector2Array([Vector2(-12, -12), Vector2(12, -12), Vector2(12, 12), Vector2(-12, 12)])
	body.color = Color(0.2, 0.9, 0.9)
	_player.add_child(body)
	_player.z_index = 5
	_camera = Camera2D.new()
	_player.add_child(_camera)
	add_child(_player)

	var layer := CanvasLayer.new()
	var label := Label.new()
	label.text = "Arrows: move    C: collision overlay"
	label.position = Vector2(8, 8)
	layer.add_child(label)
	add_child(layer)

	load_map(start_map, start_tile)


func load_map(path: String, tile: Vector2i) -> void:
	if _map:
		_map.queue_free()
		_map = null
	_map = (load(path) as PackedScene).instantiate()
	add_child(_map)
	move_child(_map, 0)
	_map.transfer_requested.connect(_on_transfer)
	_map.set_collision_visible(_overlay)
	_player.position = _map.tile_to_local(tile)
	var view := get_viewport_rect().size
	var px := Vector2(_map.map_size * _map.tile_px)
	var z := minf(view.x / px.x, view.y / px.y)
	_camera.zoom = Vector2(z, z)
	_camera.position = px / 2.0 - _player.position
	_camera.reset_smoothing()


func _on_transfer(scene: String, tile: Vector2i, _facing: Vector2) -> void:
	if scene != "":
		load_map.call_deferred(scene, tile)


func _physics_process(_delta: float) -> void:
	_player.velocity = Input.get_vector("ui_left", "ui_right", "ui_up", "ui_down") * SPEED
	_player.move_and_slide()


func _unhandled_key_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_C:
		_overlay = not _overlay
		_map.set_collision_visible(_overlay)
