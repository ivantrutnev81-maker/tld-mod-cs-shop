extends StaticBody3D

var prompt_callable: Callable
var action_callable: Callable
var enabled: bool = true


func can_interact(_controller: Node = null) -> bool:
	return enabled


func get_interact_text() -> String:
	if prompt_callable.is_valid():
		return str(prompt_callable.call())
	return "Use"


func interact(controller: Node = null) -> void:
	if enabled and action_callable.is_valid():
		action_callable.call(controller)
