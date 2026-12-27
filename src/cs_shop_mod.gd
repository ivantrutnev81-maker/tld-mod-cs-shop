extends Node

signal balance_changed(new_balance: int, delta: int, reason: String)

const STARTING_BALANCE: int = 800
const FALLBACK_DIR: String = "user://cs_shop_mod"
const FALLBACK_FILE: String = "user://cs_shop_mod/balances.json"

const Catalog = preload("res://mods/cs_shop_mod/cs_weapon_catalog.gd")
const HudScript = preload("res://mods/cs_shop_mod/cs_hud.gd")
const ViewmodelScript = preload("res://mods/cs_shop_mod/cs_viewmodel.gd")
const WeaponCtrlScript = preload("res://mods/cs_shop_mod/cs_weapon_controller.gd")
const SpawnerScript = preload("res://mods/cs_shop_mod/cs_world_spawner.gd")
const CsNetScript = preload("res://mods/cs_shop_mod/cs_net.gd")

var balance: int = STARTING_BALANCE
var _viewmodel: CanvasLayer
var _hud: CanvasLayer
var _weapon_ctrl: Node
var _net: Node
var _active_world: Node3D = null
var _tracked_weapons: Array[RigidBody3D] = []


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_viewmodel = CanvasLayer.new()
	_viewmodel.name = "CsViewmodel"
	_viewmodel.set_script(ViewmodelScript)
	add_child(_viewmodel)

	_hud = CanvasLayer.new()
	_hud.name = "CsHud"
	_hud.set_script(HudScript)
	add_child(_hud)
	_hud.call("set_balance", balance, 0, "")

	_weapon_ctrl = Node.new()
	_weapon_ctrl.name = "CsWeaponController"
	_weapon_ctrl.set_script(WeaponCtrlScript)
	_weapon_ctrl.set("mod_root", self)
	_weapon_ctrl.set("hud", _hud)
	_weapon_ctrl.set("viewmodel", _viewmodel)
	add_child(_weapon_ctrl)

	_net = Node.new()
	_net.name = "CsNet"
	_net.set_script(CsNetScript)
	_net.set("mod_root", self)
	add_child(_net)

	var saves: Node = get_node_or_null("/root/Saves")
	if saves != null:
		if saves.has_signal(&"collecting"):
			saves.connect(&"collecting", Callable(self, "_on_save_collecting"))
		if saves.has_signal(&"restoring"):
			saves.connect(&"restoring", Callable(self, "_on_save_restoring"))
		if saves.has_signal(&"saved"):
			saves.connect(&"saved", Callable(self, "_on_saved"))

	get_tree().node_added.connect(_on_node_added)
	call_deferred("_check_current_scene")


func _check_current_scene() -> void:
	var cur: Node = get_tree().current_scene
	if cur != null:
		_maybe_attach_world(cur)


func _on_node_added(node: Node) -> void:
	if node == get_tree().current_scene:
		_maybe_attach_world.call_deferred(node)
	elif str(node.name) == "TldWorld" and node is Node3D:
		_maybe_attach_world.call_deferred(node)


func _maybe_attach_world(node: Node) -> void:
	if not is_instance_valid(node) or not (node is Node3D):
		return
	var sp: String = node.scene_file_path
	var is_world: bool = sp.ends_with("tld_world.tscn") or str(node.name) == "TldWorld"
	if not is_world:
		if _active_world != null and not is_instance_valid(_active_world):
			_active_world = null
			_hud.call("set_gameplay_visible", false)
			_viewmodel.call("clear_weapon")
		return
	if bool(node.get("menu_mode")):
		if _active_world != null:
			if is_instance_valid(_active_world):
				var old_sp: Node = _active_world.get_node_or_null(^"CsWorldSpawner")
				if old_sp != null and old_sp.has_method("clear_world"):
					old_sp.call("clear_world")
			_active_world = null
			_tracked_weapons.clear()
			if _weapon_ctrl != null:
				_weapon_ctrl.call("bind_world", null)
		_hud.call("set_gameplay_visible", false)
		_viewmodel.call("clear_weapon")
		return
	if _active_world == node:
		return

	_active_world = node as Node3D
	_tracked_weapons.clear()
	_hud.call("set_gameplay_visible", true)
	_weapon_ctrl.call("bind_world", _active_world)

	var saves: Node = get_node_or_null("/root/Saves")
	var loading: bool = saves != null and bool(saves.call("is_loading"))
	var mp_client: bool = _net != null and bool(_net.call("is_online")) and not bool(_net.call("is_host"))
	if not loading and not mp_client:
		set_balance(STARTING_BALANCE)
		_weapon_ctrl.call("reset_arsenal")

	if _active_world.get_node_or_null(^"CsWorldSpawner") == null:
		var spawner: Node3D = Node3D.new()
		spawner.name = "CsWorldSpawner"
		spawner.set_script(SpawnerScript)
		spawner.set("world", _active_world)
		var ws: Variant = _active_world.get("world_seed")
		spawner.set("world_seed", int(ws) if ws != null else 1337)
		_active_world.add_child(spawner)


func get_net() -> Node:
	return _net


func apply_synced_balance(new_balance: int, delta: int = 0, reason: String = "") -> void:
	balance = maxi(0, new_balance)
	if _hud != null:
		_hud.call("set_balance", balance, delta, reason)
	balance_changed.emit(balance, delta, reason)


func equip_purchased_weapon(wid: String) -> void:
	if _weapon_ctrl != null:
		_weapon_ctrl.call("equip_weapon_id", wid, -1, -1, true)


func equip_world_weapon(body: RigidBody3D) -> void:
	if body == null or not is_instance_valid(body) or not body.has_meta(&"cs_weapon_id"):
		return
	if body.has_meta(&"locked_for_sale") or body.has_meta(&"cs_vacuum_consuming"):
		return
	if body.has_meta(&"cs_drop_id") and _net != null and bool(_net.call("is_online")):
		_net.call("request_pickup_dropped_weapon", int(body.get_meta(&"cs_drop_id")))
		return
	var wid: String = str(body.get_meta(&"cs_weapon_id"))
	var spec: Dictionary = Catalog.by_id(wid)
	if spec.is_empty():
		return
	var ammo: int = int(body.get_meta(&"cs_ammo", -1))
	var res: int = int(body.get_meta(&"cs_reserve", -1))
	var drop_xf: Transform3D = body.global_transform
	var slot_num: int = int(spec.get("slot", 1))
	var prev_entry: Dictionary = {}
	if _weapon_ctrl != null:
		var ars_v: Variant = _weapon_ctrl.get("arsenal")
		if ars_v is Dictionary and (ars_v as Dictionary).get(slot_num) is Dictionary:
			prev_entry = ((ars_v as Dictionary)[slot_num] as Dictionary).duplicate()
	var body_parent: Node3D = body.get_parent() as Node3D
	var spawn_parent: Node3D = _active_world if (is_instance_valid(_active_world)) else body_parent
	if _weapon_ctrl != null and bool(_weapon_ctrl.call("equip_weapon_id", wid, ammo, res, true)):
		_tracked_weapons.erase(body)
		body.queue_free()
		if not prev_entry.is_empty() and is_instance_valid(spawn_parent):
			var prev_wid: String = str(prev_entry.get("id", ""))
			if prev_wid != "":
				var swap_xf: Transform3D = Transform3D(drop_xf.basis, drop_xf.origin + Vector3.UP * 0.15)
				var swapped: RigidBody3D = Catalog.spawn_weapon_body(
					prev_wid,
					spawn_parent,
					swap_xf,
					int(prev_entry.get("ammo", -1)),
					int(prev_entry.get("reserve", -1))
				)
				if swapped != null:
					swapped.linear_velocity = Vector3.UP * 1.4
					register_purchased_weapon(swapped)


func can_afford(amount: int) -> bool:
	return balance >= amount


func add_money(amount: int, reason: String = "") -> void:
	if amount <= 0:
		return
	balance += amount
	_hud.call("set_balance", balance, amount, reason)
	balance_changed.emit(balance, amount, reason)


func spend_money(amount: int, reason: String = "") -> bool:
	if amount < 0 or balance < amount:
		return false
	balance -= amount
	_hud.call("set_balance", balance, -amount, reason)
	balance_changed.emit(balance, -amount, reason)
	return true


func set_balance(new_balance: int) -> void:
	balance = maxi(0, new_balance)
	_hud.call("set_balance", balance, 0, "")
	balance_changed.emit(balance, 0, "")


func toast(text: String) -> void:
	if _hud != null:
		_hud.call("show_toast", text)


func register_purchased_weapon(body: RigidBody3D) -> void:
	if body != null and is_instance_valid(body) and not _tracked_weapons.has(body):
		_tracked_weapons.append(body)


func serialize_state() -> Dictionary:
	var weapons: Array[Dictionary] = []
	for i in range(_tracked_weapons.size() - 1, -1, -1):
		var b: RigidBody3D = _tracked_weapons[i]
		if not is_instance_valid(b) or not b.is_inside_tree():
			_tracked_weapons.remove_at(i)
			continue
		var wpos: Vector3 = FloatingOrigin.to_world_of(b, b.global_position)
		weapons.append({
			"id": str(b.get_meta(&"cs_weapon_id", "")),
			"ammo": int(b.get_meta(&"cs_ammo", 0)),
			"reserve": int(b.get_meta(&"cs_reserve", 0)),
			"pos": [wpos.x, wpos.y, wpos.z],
		})
	var ars: Dictionary = _weapon_ctrl.call("serialize_arsenal") as Dictionary if _weapon_ctrl != null else {}
	return {
		"balance": balance,
		"weapons": weapons,
		"arsenal": ars,
	}


func restore_state(state: Dictionary) -> void:
	if state.has("balance"):
		set_balance(int(state.get("balance", STARTING_BALANCE)))
	var ars: Variant = state.get("arsenal", null)
	if ars is Dictionary and _weapon_ctrl != null:
		_weapon_ctrl.call("restore_arsenal", ars as Dictionary)
	var wlist: Variant = state.get("weapons", [])
	if wlist is Array and is_instance_valid(_active_world):
		for entry_v: Variant in (wlist as Array):
			if not (entry_v is Dictionary):
				continue
			var entry: Dictionary = entry_v as Dictionary
			var wid: String = str(entry.get("id", ""))
			var p: Array = entry.get("pos", [0.0, 2.0, 0.0]) as Array
			if wid == "" or p.size() < 3:
				continue
			var wpos: Vector3 = Vector3(float(p[0]), float(p[1]), float(p[2]))
			var lpos: Vector3 = FloatingOrigin.to_local_of(_active_world, wpos)
			var xf: Transform3D = Transform3D(Basis.IDENTITY, lpos)
			var b: RigidBody3D = Catalog.spawn_weapon_body(
				wid,
				_active_world,
				xf,
				int(entry.get("ammo", -1)),
				int(entry.get("reserve", -1))
			)
			if b != null:
				register_purchased_weapon(b)


func _on_save_collecting(extra: Dictionary) -> void:
	extra["cs_shop_mod"] = serialize_state()


func _on_save_restoring(extra: Dictionary) -> void:
	var data: Variant = extra.get("cs_shop_mod", null)
	if data is Dictionary:
		restore_state(data as Dictionary)
	else:
		var saves: Node = get_node_or_null("/root/Saves")
		var sname: String = str(saves.get("current_save")) if saves != null else ""
		if sname != "":
			var loaded: Dictionary = load_fallback_json(sname)
			if not loaded.is_empty():
				restore_state(loaded)


func _on_saved(save_name: String) -> void:
	save_fallback_json(save_name, serialize_state())


func save_fallback_json(save_name: String, state: Dictionary) -> void:
	DirAccess.make_dir_recursive_absolute(FALLBACK_DIR)
	var all_data: Dictionary = _read_all_json()
	all_data[save_name] = state
	var f: FileAccess = FileAccess.open(FALLBACK_FILE, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(all_data, "  "))
		f.close()


func load_fallback_json(save_name: String) -> Dictionary:
	var all_data: Dictionary = _read_all_json()
	var entry: Variant = all_data.get(save_name, {})
	return entry as Dictionary if entry is Dictionary else {}


func _read_all_json() -> Dictionary:
	if not FileAccess.file_exists(FALLBACK_FILE):
		return {}
	var f: FileAccess = FileAccess.open(FALLBACK_FILE, FileAccess.READ)
	if f == null:
		return {}
	var txt: String = f.get_as_text()
	f.close()
	var parsed: Variant = JSON.parse_string(txt)
	return parsed as Dictionary if parsed is Dictionary else {}
