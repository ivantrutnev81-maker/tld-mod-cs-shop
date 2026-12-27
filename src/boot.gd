extends Node
## TLD Library entry point. Keep the root name used by the standalone RPCs.
const VERSION := "1.6.1"
const ENTRY := "res://mods/cs_shop_mod/cs_shop_mod.gd"
var controller: Node
var registered: Array[int] = []
const LOADING := {
	"res://assets/menu/loading_screen1.jpg": 1,
	"res://Textures/LoadingScreen1.jpg": 1,
	"res://Textures/LoadingScreen2.jpg": 2,
	"res://Textures/LoadingScreen3.jpg": 3,
}

func _ready() -> void:
	var v := Engine.get_version_info()
	if v.major != 4 or v.minor != 8:
		push_warning("[CS-16 Shop] Requires Godot 4.8")
		return
	if ProjectSettings.has_setting("autoload/CsShopMod") or has_node("/root/CsShopMod"):
		return
	var mapping = JSON.parse_string(FileAccess.get_file_as_string("res://mods/cs_shop_mod/resource_ids.json"))
	if mapping is Dictionary:
		for uid in mapping:
			var rid := ResourceUID.text_to_id(uid)
			if rid != ResourceUID.INVALID_ID and not ResourceUID.has_id(rid):
				ResourceUID.add_id(rid, mapping[uid])
				registered.append(rid)
	get_tree().node_added.connect(_on_added)
	_attach.call_deferred()

func _on_added(node: Node) -> void:
	if not node is TextureRect or not node.get_parent() is CanvasLayer:
		return
	var rect := node as TextureRect
	if not rect.texture:
		return
	var num: int = LOADING.get(rect.texture.resource_path, 0)
	if num > 0:
		var custom := load("res://mods/cs_shop_mod/assets/loading/loading_screen%d.jpg" % num) as Texture2D
		if custom:
			rect.texture = custom

func _attach() -> void:
	if not is_inside_tree() or has_node("/root/CsShopMod") or has_node("/root/CsShopModBoot") or ProjectSettings.has_setting("autoload/CsShopMod"):
		push_warning("[CS-16 Shop] Standalone install detected. Skipping second instance.")
		return
	var script := load(ENTRY) as Script
	if script == null or not script.can_instantiate():
		push_error("[CS-16 Shop] Failed to load " + ENTRY)
		return
	controller = script.new() as Node
	if not is_instance_valid(controller):
		return
	controller.name = &"CsShopMod"
	get_tree().root.add_child(controller)
	print("[CS-16 Shop] ", VERSION, " loaded via TLD Library")

func _exit_tree() -> void:
	if get_tree().node_added.is_connected(_on_added):
		get_tree().node_added.disconnect(_on_added)
	for rid in registered:
		if ResourceUID.has_id(rid) and ResourceUID.get_id_path(rid).begins_with("res://mods/cs_shop_mod/"):
			ResourceUID.remove_id(rid)
	registered.clear()
	if is_instance_valid(controller) and not controller.is_queued_for_deletion():
		controller.queue_free()
	controller = null
