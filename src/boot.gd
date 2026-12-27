extends Node
## TLD Library entry point for CS-16 Shop Mod (Clean Edition — 100% original Blender/procedural assets).
## Mounts the real CsShopMod controller at /root/CsShopMod so all RPC paths (/root/CsShopMod/CsNet) match.
const VERSION := "1.6"
const ENTRY_SCRIPT := "res://mods/cs_shop_mod/cs_shop_mod.gd"
var _real: Node = null

func _ready() -> void:
	var ver := Engine.get_version_info()
	if int(ver.get("major", 0)) != 4 or int(ver.get("minor", 0)) != 8:
		push_warning("[CS-16 Shop] Requires Godot 4.8")
		return
	if is_instance_valid(get_node_or_null("/root/CsShopMod")):
		push_warning("[CS-16 Shop] Standalone CsShopMod already loaded; skipping duplicate")
		return
	var scr := load(ENTRY_SCRIPT) as Script
	if scr == null:
		push_error("[CS-16 Shop] Failed to load " + ENTRY_SCRIPT)
		return
	_real = Node.new()
	_real.name = &"CsShopMod"
	_real.set_script(scr)
	get_tree().root.add_child.call_deferred(_real)
	print("[CS-16 Shop] 1.6 Clean Edition loaded via TLD Library")

func _exit_tree() -> void:
	if is_instance_valid(_real):
		_real.queue_free()
		_real = null
