extends Node

# Attached as the VERY LAST child of TldWorld so its _input() executes in reverse
# scene-tree order strictly BEFORE Hands, Boxing, Firearm, Airgun, CameraRig and Hud.
var controller: Node = null


func _input(event: InputEvent) -> void:
	if controller != null and is_instance_valid(controller) and controller.has_method("handle_input"):
		controller.call("handle_input", event)
