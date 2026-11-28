class_name CutsceneStep
extends Resource

enum StepType {
	ACTOR_MOVE,
	ACTOR_ANIMATION,
	DIALOGUE,
	CAMERA_MOVE,
	WAIT,
	SIGNAL_EMIT,
	PARALLEL_GROUP
}

@export var step_type: StepType
@export var duration: float = 0.0
@export var wait_for_completion: bool = true
@export var parameters: Dictionary = {}
