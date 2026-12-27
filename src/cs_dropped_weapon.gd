extends RigidBody3D

var weapon_id: String = ""
var display_name: String = "Weapon"
var slot_num: int = 1
var can_be_picked_up: bool = false


func can_interact(_controller: Node) -> bool:
	return not freeze and not has_meta(&"locked_for_sale") and not has_meta(&"cs_vacuum_consuming")


func get_interact_text() -> String:
	return "Equip %s [Slot %d]" % [display_name, slot_num]


func interact(_controller: Node) -> void:
	if not is_inside_tree():
		return
	var mod: Node = get_node_or_null("/root/CsShopMod")
	if mod != null and mod.has_method("equip_world_weapon"):
		mod.call("equip_world_weapon", self)
