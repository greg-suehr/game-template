class_name CutsceneTrigger extends Area2D

@export var cutscene: Cutscene
@export var trigger_once: bool = true
@export var save_completion: bool = true

var has_triggered: bool = false

func _on_body_entered(body):
	if body.is_in_group("player") and not has_triggered:
		CutsceneController.play_cutscene(cutscene)
		if trigger_once:
			has_triggered = true
