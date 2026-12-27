extends Node
## Host-authoritative multiplayer layer for CS-16 Shop Mod.
## Built strictly on top of The Long Drive's /root/Net (ENet / Steam / WebRTC / EOS).
## Mounted as /root/CsShopMod/CsNet so every peer shares the exact same RPC NodePath.

const Catalog = preload("res://mods/cs_shop_mod/cs_weapon_catalog.gd")
const Pricing = preload("res://mods/cs_shop_mod/cs_item_pricing.gd")
const RemoteWeaponScript = preload("res://mods/cs_shop_mod/cs_remote_weapon.gd")
const HOLES = preload("res://addons/tld_items/tld_bullet_holes.gd")
const SlotScript = preload("res://mods/cs_shop_mod/cs_slot_machine.gd")

const STARTING_BALANCE: int = 800
const VACUUM_SPLIT_RADIUS: float = 8.0

var mod_root: Node = null
# Config flag: false = credit activating player; true = split evenly among peers near the pad
var vacuum_split_nearby: bool = false

# Host-authoritative runtime state
var _wallets: Dictionary = {}             # peer_id:int -> balance:int
var _peer_arsenals: Dictionary = {}       # peer_id:int -> {1:dict, 2:dict, 3:dict, active_slot:int}
var _peer_weapon_states: Dictionary = {}  # peer_id:int -> {slot, wid, silenced, scoped, pitch}
var _busy_vacuums: Dictionary = {}        # shop_id:String -> true
var _spinning_slots: Dictionary = {}      # machine_id:String -> true
var _last_fire_ms: Dictionary = {}        # peer_id:int -> int
var _dropped_weapons: Dictionary = {}     # drop_id:int -> {wid, ammo, reserve, world_pos, node}
var _next_drop_id: int = 1
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()

# Client/shared visual state
var _remote_mounts: Dictionary = {}       # peer_id:int -> CsRemoteWeaponMount (Node3D)
var _hooked_net: bool = false
var _hooked_mp: bool = false
var _pending_snapshot: Dictionary = {}
var _snapshot_applied_for_session: bool = false


func _ready() -> void:
	name = &"CsNet"
	process_mode = Node.PROCESS_MODE_ALWAYS
	_rng.randomize()
	_try_hook_net()
	call_deferred("_try_hook_net")


func _net() -> Node:
	return get_node_or_null("/root/Net")


func is_online() -> bool:
	var n: Node = _net()
	return n != null and bool(n.call("is_online"))


func is_host() -> bool:
	var n: Node = _net()
	if n == null or not bool(n.call("is_online")):
		return true
	return bool(n.call("is_server"))


func my_id() -> int:
	var n: Node = _net()
	if n == null or not bool(n.call("is_online")):
		return 1
	return int(n.call("my_id"))


func get_peer_balance(peer_id: int) -> int:
	if _wallets.has(peer_id):
		return int(_wallets[peer_id])
	return STARTING_BALANCE


func get_remote_mount(peer_id: int) -> Node3D:
	var m: Variant = _remote_mounts.get(peer_id, null)
	if is_instance_valid(m) and m is Node3D:
		return m as Node3D
	return null


func _try_hook_net() -> void:
	var n: Node = _net()
	if n != null and not _hooked_net:
		_hooked_net = true
		if n.has_signal(&"session_started"):
			n.connect(&"session_started", Callable(self, "_on_session_started"))
		if n.has_signal(&"session_ended"):
			n.connect(&"session_ended", Callable(self, "_on_session_ended"))
		if n.has_signal(&"welcomed"):
			n.connect(&"welcomed", Callable(self, "_on_peer_welcomed"))
		if n.has_signal(&"player_left"):
			n.connect(&"player_left", Callable(self, "_on_player_left"))
		if n.has_signal(&"world_reloaded"):
			n.connect(&"world_reloaded", Callable(self, "_on_world_reloaded"))
		if n.has_signal(&"spawned"):
			n.connect(&"spawned", Callable(self, "_on_net_spawned"))
	if not _hooked_mp and multiplayer != null:
		_hooked_mp = true
		multiplayer.peer_disconnected.connect(_on_peer_disconnected)


func _on_session_started(hosting: bool) -> void:
	_clear_remote_mounts()
	_snapshot_applied_for_session = false
	if hosting:
		_wallets.clear()
		var host_bal: int = int(mod_root.get("balance")) if mod_root != null else STARTING_BALANCE
		_wallets[1] = host_bal
		_peer_arsenals.clear()
		_peer_weapon_states.clear()
		_busy_vacuums.clear()
		_spinning_slots.clear()
		_last_fire_ms.clear()
		_sync_host_arsenal_from_ctrl()
	else:
		# Request authoritative snapshot from host once session starts
		call_deferred("_send_req_snapshot")


func _on_session_ended(_reason: String) -> void:
	_clear_remote_mounts()
	_pending_snapshot.clear()
	_snapshot_applied_for_session = false
	_busy_vacuums.clear()
	_spinning_slots.clear()
	_last_fire_ms.clear()
	_dropped_weapons.clear()
	_peer_weapon_states.clear()
	_peer_arsenals.clear()


func _on_world_reloaded() -> void:
	if is_online() and not is_host():
		call_deferred("_send_req_snapshot")


func _on_peer_welcomed(peer_id: int) -> void:
	if not is_host():
		return
	_ensure_wallet(peer_id)
	_ensure_arsenal(peer_id)
	_send_snapshot_to(peer_id)


func _on_peer_disconnected(peer_id: int) -> void:
	_cleanup_peer(peer_id)


func _on_player_left(peer_id: int) -> void:
	_cleanup_peer(peer_id)


func _cleanup_peer(peer_id: int) -> void:
	_remove_remote_mount(peer_id)
	_peer_weapon_states.erase(peer_id)
	_peer_arsenals.erase(peer_id)
	_last_fire_ms.erase(peer_id)
	if is_host():
		# Notify remaining clients to clear stale mount/state
		for p: int in _other_peers(peer_id):
			_rpc_peer_weapon_state.rpc_id(p, peer_id, 0, "", false, false, 0.0)


func _on_net_spawned(node: Node) -> void:
	if node == null or not is_instance_valid(node):
		return
	var n: Node = _net()
	if n == null:
		return
	var ent: Node = n.call("entity_of", node) as Node if n.has_method("entity_of") else null
	if ent == null:
		return
	var p_peer: int = int(ent.get("player_peer"))
	if p_peer != 0 and p_peer != my_id() and _peer_weapon_states.has(p_peer):
		var st: Dictionary = _peer_weapon_states[p_peer] as Dictionary
		_apply_remote_mount_state(p_peer, int(st.get("slot", 0)), str(st.get("wid", "")), bool(st.get("silenced", false)), bool(st.get("scoped", false)), float(st.get("pitch", 0.0)))


func _other_peers(exclude_peer: int = -1) -> Array[int]:
	var out: Array[int] = []
	if multiplayer == null or not is_online():
		return out
	for p: int in multiplayer.get_peers():
		if p != exclude_peer and p != my_id():
			out.append(p)
	return out


func _world() -> Node3D:
	if mod_root != null:
		var w: Variant = mod_root.get("_active_world")
		if is_instance_valid(w) and w is Node3D:
			return w as Node3D
	return get_tree().current_scene as Node3D


func _spawner() -> Node:
	var w: Node3D = _world()
	return w.get_node_or_null(^"CsWorldSpawner") if w != null else null


func _ensure_wallet(peer_id: int) -> void:
	if not _wallets.has(peer_id):
		if peer_id == 1 and mod_root != null:
			_wallets[1] = int(mod_root.get("balance"))
		else:
			_wallets[peer_id] = STARTING_BALANCE


func _ensure_arsenal(peer_id: int) -> Dictionary:
	if not _peer_arsenals.has(peer_id):
		_peer_arsenals[peer_id] = {1: null, 2: null, 3: null, "active_slot": 0}
	return _peer_arsenals[peer_id] as Dictionary


func _sync_host_arsenal_from_ctrl() -> void:
	if mod_root == null:
		return
	var ctrl: Node = mod_root.get("_weapon_ctrl") as Node
	if ctrl == null:
		return
	var ars: Variant = ctrl.get("arsenal")
	var act: int = int(ctrl.get("active_slot"))
	var h_ars: Dictionary = {1: null, 2: null, 3: null, "active_slot": act}
	if ars is Dictionary:
		for s: int in [1, 2, 3]:
			var ev: Variant = (ars as Dictionary).get(s)
			if ev is Dictionary:
				h_ars[s] = (ev as Dictionary).duplicate()
	_peer_arsenals[1] = h_ars


func _host_set_wallet(peer_id: int, new_bal: int, delta: int, reason: String) -> void:
	new_bal = maxi(0, new_bal)
	_wallets[peer_id] = new_bal
	if peer_id == 1:
		if mod_root != null:
			mod_root.call("apply_synced_balance", new_bal, delta, reason)
	elif is_online() and peer_id in multiplayer.get_peers():
		_rpc_sync_balance.rpc_id(peer_id, new_bal, delta, reason)


func _host_toast(peer_id: int, msg: String) -> void:
	if peer_id == 1:
		if mod_root != null:
			mod_root.call("toast", msg)
	elif is_online() and peer_id in multiplayer.get_peers():
		_rpc_toast.rpc_id(peer_id, msg)


func _find_player_node(peer_id: int) -> Node3D:
	var n: Node = _net()
	if n != null and is_online():
		var pn: Node = n.call("player_node", peer_id) as Node
		if is_instance_valid(pn) and pn is Node3D:
			return pn as Node3D
	if peer_id == 1:
		var w: Node3D = _world()
		var p: Variant = w.get("player") if w != null else null
		if is_instance_valid(p) and p is Node3D:
			return p as Node3D
	return null


func _clear_remote_mounts() -> void:
	for k in _remote_mounts.keys():
		_remove_remote_mount(int(k))
	_remote_mounts.clear()


func _remove_remote_mount(peer_id: int) -> void:
	var m: Variant = _remote_mounts.get(peer_id, null)
	if is_instance_valid(m) and m is Node:
		(m as Node).queue_free()
	_remote_mounts.erase(peer_id)


func _ensure_remote_mount(peer_id: int) -> Node3D:
	if peer_id == my_id():
		return null
	var existing: Node3D = get_remote_mount(peer_id)
	var player: Node3D = _find_player_node(peer_id)
	if player == null:
		return null
	if existing != null and existing.get_parent() == player:
		return existing
	if existing != null:
		existing.queue_free()
	var mount: Node3D = Node3D.new()
	mount.name = &"CsRemoteWeaponMount"
	mount.set_script(RemoteWeaponScript)
	mount.set("peer_id", peer_id)
	player.add_child(mount)
	_remote_mounts[peer_id] = mount
	return mount


func _apply_remote_mount_state(peer_id: int, slot: int, wid: String, silenced: bool, scoped: bool, pitch: float) -> void:
	_peer_weapon_states[peer_id] = {
		"slot": slot,
		"wid": wid,
		"silenced": silenced,
		"scoped": scoped,
		"pitch": pitch,
	}
	if peer_id == my_id():
		return
	var mount: Node3D = _ensure_remote_mount(peer_id)
	if mount != null:
		mount.call("set_weapon_state", slot, wid, silenced, scoped, pitch)


func _process(_dt: float) -> void:
	if not is_online():
		return
	# Apply pending snapshot once our world & spawner are ready
	if not is_host() and not _pending_snapshot.is_empty():
		if _spawner() != null:
			var snap: Dictionary = _pending_snapshot
			_pending_snapshot = {}
			_apply_snapshot_now(snap)
	# Ensure remote mounts exist once Net spawns late player bodies
	for p_v in _peer_weapon_states.keys():
		var p: int = int(p_v)
		if p == my_id():
			continue
		var st: Dictionary = _peer_weapon_states[p] as Dictionary
		if int(st.get("slot", 0)) >= 1 and str(st.get("wid", "")) != "":
			if get_remote_mount(p) == null and _find_player_node(p) != null:
				_apply_remote_mount_state(p, int(st["slot"]), str(st["wid"]), bool(st["silenced"]), bool(st["scoped"]), float(st["pitch"]))


# ==============================================================================
# SNAPSHOT / LATE-JOIN
# ==============================================================================

func _send_req_snapshot() -> void:
	if is_online() and not is_host() and not _snapshot_applied_for_session:
		_rpc_req_snapshot.rpc_id(1)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_req_snapshot() -> void:
	if not is_host():
		return
	var sender: int = multiplayer.get_remote_sender_id()
	_send_snapshot_to(sender)


func _send_snapshot_to(peer_id: int) -> void:
	if not is_host() or not is_online():
		return
	if peer_id == 1 or not (peer_id in multiplayer.get_peers()):
		return
	_ensure_wallet(peer_id)
	_sync_host_arsenal_from_ctrl()
	var sp: Node = _spawner()
	var sp_data: Dictionary = sp.call("get_snapshot_data") as Dictionary if (sp != null and sp.has_method("get_snapshot_data")) else {}
	var drops: Array = []
	for drop_id_v in _dropped_weapons.keys():
		var d: Dictionary = _dropped_weapons[drop_id_v] as Dictionary
		var dn: Variant = d.get("node")
		if is_instance_valid(dn) and dn is Node3D:
			var wp: Vector3 = FloatingOrigin.to_world_of(dn as Node3D, (dn as Node3D).global_position)
			d["world_pos"] = wp
		drops.append({
			"drop_id": int(drop_id_v),
			"wid": str(d.get("wid", "")),
			"ammo": int(d.get("ammo", 0)),
			"reserve": int(d.get("reserve", 0)),
			"pos": d.get("world_pos", Vector3.ZERO),
		})
	var snap: Dictionary = {
		"world_seed": int(sp_data.get("world_seed", 1337)),
		"balance": int(_wallets.get(peer_id, STARTING_BALANCE)),
		"start_shop": sp_data.get("start_shop", null),
		"shops": sp_data.get("shops", []),
		"slots": sp_data.get("slots", []),
		"peer_weapons": _peer_weapon_states.duplicate(true),
		"dropped_weapons": drops,
		"busy_vacuums": _busy_vacuums.keys(),
		"spinning_slots": _spinning_slots.keys(),
	}
	_rpc_apply_snapshot.rpc_id(peer_id, snap)


@rpc("authority", "call_remote", "reliable")
func _rpc_apply_snapshot(snap: Dictionary) -> void:
	if is_host():
		return
	if _spawner() == null:
		_pending_snapshot = snap
		return
	_apply_snapshot_now(snap)


func _apply_snapshot_now(snap: Dictionary) -> void:
	_snapshot_applied_for_session = true
	if mod_root != null:
		mod_root.call("apply_synced_balance", int(snap.get("balance", STARTING_BALANCE)), 0, "")
	var sp: Node = _spawner()
	if sp != null and sp.has_method("apply_host_snapshot"):
		sp.call("apply_host_snapshot", snap)

	var pw: Variant = snap.get("peer_weapons", {})
	if pw is Dictionary:
		for p_v in (pw as Dictionary).keys():
			var pid: int = int(p_v)
			if pid == my_id():
				continue
			var st: Dictionary = (pw as Dictionary)[p_v] as Dictionary
			_apply_remote_mount_state(pid, int(st.get("slot", 0)), str(st.get("wid", "")), bool(st.get("silenced", false)), bool(st.get("scoped", false)), float(st.get("pitch", 0.0)))

	var drops: Variant = snap.get("dropped_weapons", [])
	if drops is Array:
		for d_v in (drops as Array):
			if d_v is Dictionary:
				var d: Dictionary = d_v as Dictionary
				_spawn_dropped_local(int(d.get("drop_id", 0)), str(d.get("wid", "")), int(d.get("ammo", 0)), int(d.get("reserve", 0)), d.get("pos", Vector3.ZERO) as Vector3, Vector3.ZERO)


# ==============================================================================
# BALANCE / TOAST
# ==============================================================================

@rpc("authority", "call_remote", "reliable")
func _rpc_sync_balance(new_balance: int, delta: int, reason: String) -> void:
	if mod_root != null:
		mod_root.call("apply_synced_balance", new_balance, delta, reason)


@rpc("authority", "call_remote", "reliable")
func _rpc_toast(msg: String) -> void:
	if mod_root != null:
		mod_root.call("toast", msg)


# ==============================================================================
# SHOP BUY / AMMO / DROPPED WEAPONS
# ==============================================================================

func request_buy_weapon(shop_id: String, wid: String) -> void:
	if not is_online():
		return
	if is_host():
		_handle_buy_weapon(1, shop_id, wid)
	else:
		_rpc_req_buy_weapon.rpc_id(1, shop_id, wid)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_req_buy_weapon(shop_id: String, wid: String) -> void:
	if not is_host():
		return
	_handle_buy_weapon(multiplayer.get_remote_sender_id(), shop_id, wid)


func _handle_buy_weapon(peer_id: int, shop_id: String, wid: String) -> void:
	var spec: Dictionary = Catalog.by_id(wid)
	if spec.is_empty():
		return
	_ensure_wallet(peer_id)
	var price: int = int(spec.get("price", 0))
	var wname: String = str(spec.get("name", wid))
	var cur_bal: int = int(_wallets[peer_id])
	if cur_bal < price:
		_host_toast(peer_id, "Not enough money ($%d needed)" % price)
		return
	_host_set_wallet(peer_id, cur_bal - price, -price, "Bought %s (-$%d)" % [wname, price])
	var slot: int = int(spec.get("slot", 1))
	var mag: int = int(spec.get("mag", 0))
	var res: int = int(spec.get("reserve", 0))
	var ars: Dictionary = _ensure_arsenal(peer_id)
	ars[slot] = {"id": wid, "ammo": mag, "reserve": res, "silenced": false}
	ars["active_slot"] = slot
	if peer_id == 1:
		var ctrl: Node = mod_root.get("_weapon_ctrl") as Node if mod_root != null else null
		if ctrl != null:
			ctrl.call("equip_weapon_id", wid, mag, res, true)
		var sp: Node = _spawner()
		var shop: Node = sp.call("find_shop", shop_id) as Node if (sp != null and sp.has_method("find_shop")) else null
		if shop != null and shop.has_method("_play_3d"):
			shop.call("_play_3d", "shop_buy.wav", 0.5)
	else:
		_rpc_grant_weapon.rpc_id(peer_id, wid, mag, res, shop_id)
	_broadcast_weapon_state_from_host(peer_id, slot, wid, false, false, float(_peer_weapon_states.get(peer_id, {}).get("pitch", 0.0)))


@rpc("authority", "call_remote", "reliable")
func _rpc_grant_weapon(wid: String, ammo: int, reserve: int, shop_id: String) -> void:
	if mod_root == null:
		return
	var ctrl: Node = mod_root.get("_weapon_ctrl") as Node
	if ctrl != null:
		ctrl.call("equip_weapon_id", wid, ammo, reserve, true)
	var sp: Node = _spawner()
	var shop: Node = sp.call("find_shop", shop_id) as Node if (sp != null and sp.has_method("find_shop")) else null
	if shop != null and shop.has_method("_play_3d"):
		shop.call("_play_3d", "shop_buy.wav", 0.5)


func request_buy_ammo(shop_id: String) -> void:
	if not is_online():
		return
	if is_host():
		_handle_buy_ammo(1, shop_id)
	else:
		_rpc_req_buy_ammo.rpc_id(1, shop_id)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_req_buy_ammo(shop_id: String) -> void:
	if not is_host():
		return
	_handle_buy_ammo(multiplayer.get_remote_sender_id(), shop_id)


func _handle_buy_ammo(peer_id: int, shop_id: String) -> void:
	if peer_id == 1:
		_sync_host_arsenal_from_ctrl()
	var ars: Dictionary = _ensure_arsenal(peer_id)
	var act: int = int(ars.get("active_slot", 0))
	var entry_v: Variant = ars.get(act) if act >= 1 and act <= 3 else null
	if not (entry_v is Dictionary):
		_host_toast(peer_id, "Equip a CS 1.6 firearm first to refill ammo")
		return
	var entry: Dictionary = entry_v as Dictionary
	var spec: Dictionary = Catalog.by_id(str(entry.get("id", "")))
	if str(spec.get("kind", "")) != "gun":
		_host_toast(peer_id, "Equip a CS 1.6 firearm first to refill ammo")
		return
	var mag: int = int(spec.get("mag", 30))
	var res: int = int(spec.get("reserve", 90))
	if int(entry.get("ammo", 0)) >= mag and int(entry.get("reserve", 0)) >= res:
		_host_toast(peer_id, "Ammo is already full")
		return
	_ensure_wallet(peer_id)
	var cur_bal: int = int(_wallets[peer_id])
	if cur_bal < Catalog.AMMO_REFILL_PRICE:
		_host_toast(peer_id, "Not enough money ($%d needed)" % Catalog.AMMO_REFILL_PRICE)
		return
	entry["ammo"] = mag
	entry["reserve"] = res
	_host_set_wallet(peer_id, cur_bal - Catalog.AMMO_REFILL_PRICE, -Catalog.AMMO_REFILL_PRICE, "Ammo refilled (-$%d)" % Catalog.AMMO_REFILL_PRICE)
	if peer_id == 1:
		var ctrl: Node = mod_root.get("_weapon_ctrl") as Node if mod_root != null else null
		if ctrl != null:
			ctrl.call("refill_active_ammo")
		var sp: Node = _spawner()
		var shop: Node = sp.call("find_shop", shop_id) as Node if (sp != null and sp.has_method("find_shop")) else null
		if shop != null and shop.has_method("_play_3d"):
			shop.call("_play_3d", "shop_buy.wav", 0.0)
	else:
		_rpc_grant_ammo.rpc_id(peer_id, act, mag, res)


@rpc("authority", "call_remote", "reliable")
func _rpc_grant_ammo(slot: int, ammo: int, reserve: int) -> void:
	if mod_root == null:
		return
	var ctrl: Node = mod_root.get("_weapon_ctrl") as Node
	if ctrl == null:
		return
	var ars: Dictionary = ctrl.get("arsenal") as Dictionary
	var entry_v: Variant = ars.get(slot)
	if entry_v is Dictionary:
		(entry_v as Dictionary)["ammo"] = ammo
		(entry_v as Dictionary)["reserve"] = reserve
		ctrl.call("_update_hud")


func request_drop_weapon(slot: int, world_pos: Vector3, fwd: Vector3) -> void:
	if not is_online():
		return
	if is_host():
		_handle_drop_weapon(1, slot, world_pos, fwd)
	else:
		_rpc_req_drop_weapon.rpc_id(1, slot, world_pos, fwd)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_req_drop_weapon(slot: int, world_pos: Vector3, fwd: Vector3) -> void:
	if not is_host():
		return
	_handle_drop_weapon(multiplayer.get_remote_sender_id(), slot, world_pos, fwd)


func _handle_drop_weapon(peer_id: int, slot: int, world_pos: Vector3, fwd: Vector3) -> void:
	if slot < 1 or slot > 3:
		return
	if peer_id == 1:
		_sync_host_arsenal_from_ctrl()
	var ars: Dictionary = _ensure_arsenal(peer_id)
	var entry_v: Variant = ars.get(slot)
	if not (entry_v is Dictionary):
		return
	var entry: Dictionary = entry_v as Dictionary
	var wid: String = str(entry.get("id", ""))
	var ammo: int = int(entry.get("ammo", 0))
	var res: int = int(entry.get("reserve", 0))
	ars[slot] = null
	if int(ars.get("active_slot", 0)) == slot:
		ars["active_slot"] = 0
		_broadcast_weapon_state_from_host(peer_id, 0, "", false, false, 0.0)
	var drop_id: int = _next_drop_id
	_next_drop_id += 1
	var dir: Vector3 = fwd.normalized() if fwd.length_squared() > 0.001 else Vector3.FORWARD
	var vel: Vector3 = dir * 3.2 + Vector3.UP * 0.8
	_rpc_spawn_dropped_weapon.rpc(drop_id, wid, ammo, res, world_pos, vel)


@rpc("authority", "call_local", "reliable")
func _rpc_spawn_dropped_weapon(drop_id: int, wid: String, ammo: int, reserve: int, world_pos: Vector3, vel: Vector3) -> void:
	_spawn_dropped_local(drop_id, wid, ammo, reserve, world_pos, vel)


func _spawn_dropped_local(drop_id: int, wid: String, ammo: int, reserve: int, world_pos: Vector3, vel: Vector3) -> void:
	if _dropped_weapons.has(drop_id):
		var old_n: Variant = (_dropped_weapons[drop_id] as Dictionary).get("node")
		if is_instance_valid(old_n) and old_n is Node:
			return
	var w: Node3D = _world()
	if w == null:
		return
	var lpos: Vector3 = FloatingOrigin.to_local_of(w, world_pos)
	var body: RigidBody3D = Catalog.spawn_weapon_body(wid, w, Transform3D(Basis.IDENTITY, lpos), ammo, reserve)
	if body == null:
		return
	body.set_meta(&"cs_drop_id", drop_id)
	body.linear_velocity = vel
	_dropped_weapons[drop_id] = {
		"wid": wid,
		"ammo": ammo,
		"reserve": reserve,
		"world_pos": world_pos,
		"node": body,
	}


func request_pickup_dropped_weapon(drop_id: int) -> void:
	if not is_online():
		return
	if is_host():
		_handle_pickup_dropped_weapon(1, drop_id)
	else:
		_rpc_req_pickup_dropped_weapon.rpc_id(1, drop_id)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_req_pickup_dropped_weapon(drop_id: int) -> void:
	if not is_host():
		return
	_handle_pickup_dropped_weapon(multiplayer.get_remote_sender_id(), drop_id)


func _handle_pickup_dropped_weapon(peer_id: int, drop_id: int) -> void:
	if not _dropped_weapons.has(drop_id):
		return
	var d: Dictionary = _dropped_weapons[drop_id] as Dictionary
	var wid: String = str(d.get("wid", ""))
	var ammo: int = int(d.get("ammo", 0))
	var res: int = int(d.get("reserve", 0))
	var drop_wpos: Vector3 = d.get("world_pos", Vector3.ZERO) as Vector3
	var spec: Dictionary = Catalog.by_id(wid)
	if spec.is_empty():
		return
	var slot: int = int(spec.get("slot", 1))
	if peer_id == 1:
		_sync_host_arsenal_from_ctrl()
	var ars: Dictionary = _ensure_arsenal(peer_id)
	var prev_v: Variant = ars.get(slot)
	_rpc_remove_dropped_weapon.rpc(drop_id)
	if prev_v is Dictionary:
		var prev_d: Dictionary = prev_v as Dictionary
		var prev_wid: String = str(prev_d.get("id", ""))
		if prev_wid != "":
			var swap_id: int = _next_drop_id
			_next_drop_id += 1
			_rpc_spawn_dropped_weapon.rpc(
				swap_id,
				prev_wid,
				int(prev_d.get("ammo", 0)),
				int(prev_d.get("reserve", 0)),
				drop_wpos + Vector3.UP * 0.25,
				Vector3.UP * 1.4
			)
	ars[slot] = {"id": wid, "ammo": ammo, "reserve": res, "silenced": false}
	ars["active_slot"] = slot
	if peer_id == 1:
		var ctrl: Node = mod_root.get("_weapon_ctrl") as Node if mod_root != null else null
		if ctrl != null:
			ctrl.call("equip_weapon_id", wid, ammo, res, true)
	else:
		_rpc_grant_weapon.rpc_id(peer_id, wid, ammo, res, "")
	_broadcast_weapon_state_from_host(peer_id, slot, wid, false, false, 0.0)


@rpc("authority", "call_local", "reliable")
func _rpc_remove_dropped_weapon(drop_id: int) -> void:
	if not _dropped_weapons.has(drop_id):
		return
	var d: Dictionary = _dropped_weapons[drop_id] as Dictionary
	_dropped_weapons.erase(drop_id)
	var dn: Variant = d.get("node")
	if is_instance_valid(dn) and dn is Node:
		(dn as Node).queue_free()


# ==============================================================================
# VACUUM BUYBACK (HOST-AUTHORITATIVE, ANTI-DUPE)
# ==============================================================================

func request_vacuum_buyback(shop_id: String) -> void:
	if not is_online():
		return
	if is_host():
		_handle_vacuum_buyback(1, shop_id)
	else:
		_rpc_req_vacuum.rpc_id(1, shop_id)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_req_vacuum(shop_id: String) -> void:
	if not is_host():
		return
	_handle_vacuum_buyback(multiplayer.get_remote_sender_id(), shop_id)


func _handle_vacuum_buyback(buyer_peer: int, shop_id: String) -> void:
	if _busy_vacuums.has(shop_id):
		_host_toast(buyer_peer, "Vacuum is already running")
		return
	var sp: Node = _spawner()
	var vac: Node3D = sp.call("find_vacuum", shop_id) as Node3D if (sp != null and sp.has_method("find_vacuum")) else null
	if vac == null:
		return
	if bool(vac.call("is_busy")):
		_host_toast(buyer_peer, "Vacuum is already running")
		return
	var raw_items: Array = vac.call("collect_sellable_host") as Array
	var items: Array = []
	for it_v in raw_items:
		if is_instance_valid(it_v) and it_v is RigidBody3D:
			items.append(it_v)
	if items.is_empty():
		_host_toast(buyer_peer, "Place sellable items on the buyback pad first")
		return

	# Lock immediately before any async frame so no second peer can double-sell!
	_busy_vacuums[shop_id] = true
	var net: Node = _net()
	var item_ids: Array = []
	var item_world_pos: Array = []
	var all_consume_bodies: Array = []
	var seen_bodies: Dictionary = {}
	var total: int = 0
	var sold_count: int = 0
	for b_v in items:
		var b: RigidBody3D = b_v as RigidBody3D
		if not is_instance_valid(b) or b.has_meta(&"locked_for_sale"):
			continue
		total += Pricing.price_of(b)
		sold_count += 1
		for rb: RigidBody3D in Pricing.related_bodies(b):
			if not is_instance_valid(rb):
				continue
			var rid: int = rb.get_instance_id()
			if seen_bodies.has(rid):
				continue
			seen_bodies[rid] = true
			rb.set_meta(&"locked_for_sale", true)
			rb.set_meta(&"cs_vacuum_consuming", true)
			rb.freeze = true
			rb.collision_layer = 0
			rb.collision_mask = 0
			all_consume_bodies.append(rb)
			var nid: int = 0
			if net != null and net.has_method("entity_of"):
				var ent: Node = net.call("entity_of", rb) as Node
				if ent != null:
					nid = int(ent.get("net_id"))
			if nid == 0 and rb.has_meta(&"cs_drop_id"):
				nid = -100000 - int(rb.get_meta(&"cs_drop_id"))
			item_ids.append(nid)
			item_world_pos.append(FloatingOrigin.to_world_of(rb, rb.global_position))

	if sold_count == 0:
		_busy_vacuums.erase(shop_id)
		return

	_rpc_play_vacuum.rpc(shop_id, item_ids, item_world_pos, total, buyer_peer, sold_count)
	_host_finish_vacuum_after_delay(shop_id, all_consume_bodies, item_ids, total, buyer_peer, vac.global_position, sold_count)


func _host_finish_vacuum_after_delay(
	shop_id: String,
	items: Array,
	item_ids: Array,
	total: int,
	buyer_peer: int,
	pad_pos: Vector3,
	sold_count: int = -1
) -> void:
	await get_tree().create_timer(2.65).timeout
	if not is_inside_tree():
		return
	var net: Node = _net()
	var carcass_roots: Array[Node] = []
	for b_v in items:
		var b: RigidBody3D = b_v as RigidBody3D
		if b == null or not is_instance_valid(b):
			continue
		var croot: Node = Pricing.carcass_root(b)
		if croot != null and croot.is_in_group(&"tld_carcass") and not carcass_roots.has(croot):
			carcass_roots.append(croot)
		if b.has_meta(&"cs_drop_id"):
			_rpc_remove_dropped_weapon.rpc(int(b.get_meta(&"cs_drop_id")))
			continue
		var nid: int = 0
		if net != null and net.has_method("entity_of"):
			var ent: Node = net.call("entity_of", b) as Node
			if ent != null:
				nid = int(ent.get("net_id"))
		if nid != 0 and net != null and is_online():
			net.call("despawn", nid)
		else:
			b.queue_free()
	for cr: Node in carcass_roots:
		if is_instance_valid(cr):
			cr.queue_free()

	# Credit activating peer (or split evenly among peers within VACUUM_SPLIT_RADIUS)
	var recipients: Array[int] = [buyer_peer]
	if vacuum_split_nearby and is_online():
		var near: Array[int] = []
		for p_v in _wallets.keys():
			var pid: int = int(p_v)
			var pn: Node3D = _find_player_node(pid)
			if pn != null and pn.global_position.distance_to(pad_pos) <= VACUUM_SPLIT_RADIUS:
				near.append(pid)
		if not near.is_empty():
			recipients = near
	var disp_count: int = sold_count if sold_count > 0 else item_ids.size()
	var share: int = maxi(1, int(floor(float(total) / float(maxi(1, recipients.size())))))
	for pid: int in recipients:
		_ensure_wallet(pid)
		_host_set_wallet(pid, int(_wallets[pid]) + share, share, "Vacuum sold %d item(s) (+$%d)" % [disp_count, share])

	_busy_vacuums.erase(shop_id)
	_rpc_finish_vacuum.rpc(shop_id, item_ids, total)


@rpc("authority", "call_local", "reliable")
func _rpc_play_vacuum(shop_id: String, item_ids: Array, item_world_pos: Array, total: int, _buyer_peer: int, item_count: int) -> void:
	var sp: Node = _spawner()
	var vac: Node = sp.call("find_vacuum", shop_id) as Node if (sp != null and sp.has_method("find_vacuum")) else null
	if vac != null and vac.has_method("play_synced_vacuum"):
		vac.call("play_synced_vacuum", item_ids, item_world_pos, total, item_count)


@rpc("authority", "call_local", "reliable")
func _rpc_finish_vacuum(shop_id: String, item_ids: Array, total: int) -> void:
	var sp: Node = _spawner()
	var vac: Node = sp.call("find_vacuum", shop_id) as Node if (sp != null and sp.has_method("find_vacuum")) else null
	if vac != null and vac.has_method("finish_synced_vacuum"):
		vac.call("finish_synced_vacuum", item_ids, total)


# ==============================================================================
# CASINO SLOT MACHINE (HOST-ONLY 30/70 RNG, SYNCED REELS)
# ==============================================================================

func request_slot_spin(machine_id: String, bet: int) -> void:
	if not is_online():
		return
	if is_host():
		_handle_slot_spin(1, machine_id, bet)
	else:
		_rpc_req_slot_spin.rpc_id(1, machine_id, bet)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_req_slot_spin(machine_id: String, bet: int) -> void:
	if not is_host():
		return
	_handle_slot_spin(multiplayer.get_remote_sender_id(), machine_id, bet)


func _handle_slot_spin(peer_id: int, machine_id: String, bet: int) -> void:
	if _spinning_slots.has(machine_id):
		return
	if not (bet in SlotScript.STAKES):
		return
	_ensure_wallet(peer_id)
	var cur_bal: int = int(_wallets[peer_id])
	if cur_bal < bet:
		_host_toast(peer_id, "Need $%d to spin" % bet)
		return
	_spinning_slots[machine_id] = true
	_host_set_wallet(peer_id, cur_bal - bet, -bet, "")

	# Hidden 30% win / 70% loss rolled STRICTLY on Host!
	var outcome: Dictionary = SlotScript.roll_outcome(_rng, bet)
	var target_reels: Array = outcome.get("reels", ["O", "D", "C"]) as Array
	var payout: int = int(outcome.get("payout", 0))
	var is_jackpot: bool = bool(outcome.get("jackpot", false))

	_rpc_play_slot_spin.rpc(machine_id, target_reels, payout, is_jackpot, peer_id, bet)
	_host_finish_slot_after_delay(machine_id, peer_id, payout, is_jackpot)


func _host_finish_slot_after_delay(machine_id: String, peer_id: int, payout: int, is_jackpot: bool) -> void:
	await get_tree().create_timer(1.52).timeout
	if not is_inside_tree():
		return
	if payout > 0:
		_ensure_wallet(peer_id)
		var lbl: String = "JACKPOT +$%d!" % payout if is_jackpot else "WIN +$%d!" % payout
		_host_set_wallet(peer_id, int(_wallets[peer_id]) + payout, payout, lbl)
	await get_tree().create_timer(0.8).timeout
	_spinning_slots.erase(machine_id)


@rpc("authority", "call_local", "reliable")
func _rpc_play_slot_spin(machine_id: String, target_reels: Array, payout: int, is_jackpot: bool, player_peer: int, bet: int) -> void:
	var sp: Node = _spawner()
	var slot: Node = sp.call("find_slot", machine_id) as Node if (sp != null and sp.has_method("find_slot")) else null
	if slot != null and slot.has_method("play_synced_spin"):
		slot.call("play_synced_spin", target_reels, payout, is_jackpot, bet, player_peer == my_id())


# ==============================================================================
# 3RD-PERSON WEAPON STATE, AIM PITCH, SHOOTING, KNIFE, RELOAD
# ==============================================================================

func notify_local_weapon_state(slot: int, wid: String, silenced: bool, scoped: bool, pitch: float) -> void:
	if not is_online():
		return
	if is_host():
		_sync_host_arsenal_from_ctrl()
		_broadcast_weapon_state_from_host(1, slot, wid, silenced, scoped, pitch)
	else:
		_rpc_update_weapon_state.rpc_id(1, slot, wid, silenced, scoped, pitch)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_update_weapon_state(slot: int, wid: String, silenced: bool, scoped: bool, pitch: float) -> void:
	if not is_host():
		return
	var sender: int = multiplayer.get_remote_sender_id()
	var ars: Dictionary = _ensure_arsenal(sender)
	ars["active_slot"] = slot if (slot >= 1 and slot <= 3) else 0
	if wid != "" and not Catalog.by_id(wid).is_empty():
		var spec: Dictionary = Catalog.by_id(wid)
		var s: int = int(spec.get("slot", slot))
		if ars.get(s) == null:
			# Ignore unauthorized weapon claims not granted by host
			ars["active_slot"] = 0
			_broadcast_weapon_state_from_host(sender, 0, "", false, false, pitch)
			return
		var entry: Dictionary = ars[s] as Dictionary
		entry["silenced"] = silenced
		_broadcast_weapon_state_from_host(sender, s, str(entry.get("id", wid)), silenced, scoped, pitch)
	else:
		_broadcast_weapon_state_from_host(sender, 0, "", false, false, pitch)


func _broadcast_weapon_state_from_host(peer_id: int, slot: int, wid: String, silenced: bool, scoped: bool, pitch: float) -> void:
	_peer_weapon_states[peer_id] = {
		"slot": slot,
		"wid": wid,
		"silenced": silenced,
		"scoped": scoped,
		"pitch": pitch,
	}
	for p: int in _other_peers(peer_id):
		_rpc_peer_weapon_state.rpc_id(p, peer_id, slot, wid, silenced, scoped, pitch)


@rpc("authority", "call_remote", "reliable")
func _rpc_peer_weapon_state(peer_id: int, slot: int, wid: String, silenced: bool, scoped: bool, pitch: float) -> void:
	if peer_id == my_id():
		return
	_apply_remote_mount_state(peer_id, slot, wid, silenced, scoped, pitch)


func notify_local_aim_pitch(pitch: float) -> void:
	if not is_online():
		return
	if is_host():
		if _peer_weapon_states.has(1):
			(_peer_weapon_states[1] as Dictionary)["pitch"] = pitch
		for p: int in _other_peers(1):
			_rpc_peer_aim_pitch.rpc_id(p, 1, pitch)
	else:
		_rpc_update_aim_pitch.rpc_id(1, pitch)


@rpc("any_peer", "call_remote", "unreliable_ordered")
func _rpc_update_aim_pitch(pitch: float) -> void:
	if not is_host():
		return
	var sender: int = multiplayer.get_remote_sender_id()
	var cp: float = clampf(pitch, -1.52, 1.52)
	if _peer_weapon_states.has(sender):
		(_peer_weapon_states[sender] as Dictionary)["pitch"] = cp
	var mount: Node3D = get_remote_mount(sender)
	if mount != null:
		mount.call("set_aim_pitch", cp)
	for p: int in _other_peers(sender):
		_rpc_peer_aim_pitch.rpc_id(p, sender, cp)


@rpc("authority", "call_remote", "unreliable_ordered")
func _rpc_peer_aim_pitch(peer_id: int, pitch: float) -> void:
	if peer_id == my_id():
		return
	if _peer_weapon_states.has(peer_id):
		(_peer_weapon_states[peer_id] as Dictionary)["pitch"] = pitch
	var mount: Node3D = get_remote_mount(peer_id)
	if mount != null:
		mount.call("set_aim_pitch", pitch)


func host_broadcast_shot(shooter_peer: int, wid: String, silenced: bool, muzzle_world: Vector3, hit_positions_world: Array, hit_normals: Array, hit_flesh: bool, wav_name: String) -> void:
	if not is_host() or not is_online():
		return
	for p: int in _other_peers(shooter_peer):
		_rpc_broadcast_shot.rpc_id(p, shooter_peer, wid, silenced, muzzle_world, hit_positions_world, hit_normals, hit_flesh, wav_name)


func request_fire(wid: String, world_origin: Vector3, aim_dir: Vector3, silenced: bool, scoped: bool) -> void:
	if not is_online() or is_host():
		return
	_rpc_req_fire.rpc_id(1, wid, world_origin, aim_dir.normalized(), silenced, scoped)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_req_fire(wid: String, world_origin: Vector3, aim_dir: Vector3, silenced: bool, scoped: bool) -> void:
	if not is_host():
		return
	var sender: int = multiplayer.get_remote_sender_id()
	var spec: Dictionary = Catalog.by_id(wid)
	if spec.is_empty() or str(spec.get("kind", "")) != "gun":
		return
	var ars: Dictionary = _ensure_arsenal(sender)
	var slot: int = int(spec.get("slot", 1))
	var entry_v: Variant = ars.get(slot)
	if not (entry_v is Dictionary):
		return
	var entry: Dictionary = entry_v as Dictionary
	if str(entry.get("id", "")) != wid:
		return
	var ammo: int = int(entry.get("ammo", 0))
	if ammo <= 0:
		return
	# Host rate-of-fire guard (85% of cycle time to allow jitter)
	var now_ms: int = Time.get_ticks_msec()
	var min_gap_ms: int = int(float(spec.get("rate", 0.1)) * 850.0)
	var last_ms: int = int(_last_fire_ms.get(sender, 0))
	if now_ms - last_ms < min_gap_ms:
		return
	_last_fire_ms[sender] = now_ms
	entry["ammo"] = ammo - 1

	var w: Node3D = _world()
	if w == null:
		return
	var from: Vector3 = FloatingOrigin.to_local_of(w, world_origin)
	var fwd: Vector3 = aim_dir.normalized() if aim_dir.length_squared() > 0.001 else Vector3.FORWARD
	var sil: bool = wid == "m4a1" and silenced
	var spread: float = float(spec.get("spread_scoped", 0.0008)) if scoped else float(spec.get("spread_stand", 0.014))
	var dmg: float = float(spec.get("damage_sil", spec.get("damage", 32.0))) if sil else float(spec.get("damage", 32.0))
	var pellets: int = int(spec.get("pellets", 1))
	var max_range: float = float(spec.get("range", 250.0))

	var exclude: Array[RID] = []
	var shooter_node: Node3D = _find_player_node(sender)
	if shooter_node is CollisionObject3D:
		exclude.append((shooter_node as CollisionObject3D).get_rid())
	var space: PhysicsDirectSpaceState3D = w.get_world_3d().direct_space_state
	var hit_positions: Array = []
	var hit_normals: Array = []
	var any_flesh: bool = false

	var right: Vector3 = fwd.cross(Vector3.UP).normalized()
	if right.length_squared() < 0.01:
		right = Vector3.RIGHT
	var up: Vector3 = right.cross(fwd).normalized()

	var glass: Node = w.get_node_or_null(^"Glass")
	var ctrl: Node = mod_root.get("_weapon_ctrl") as Node if mod_root != null else null
	if ctrl != null and ctrl.has_method("scare_wildlife"):
		var s_rad: float = float(ctrl.call("gunshot_scare_radius", wid, sil))
		ctrl.call("scare_wildlife", w, from, s_rad, false)
	for _p in pellets:
		var dir: Vector3 = (fwd + right * _rng.randf_range(-spread, spread) + up * _rng.randf_range(-spread, spread)).normalized()
		var end_local: Vector3 = from + dir * minf(max_range, 120.0)
		var norm: Vector3 = -dir
		if ctrl != null and ctrl.has_method("_trace_bullet_ray"):
			var tr: Dictionary = ctrl.call("_trace_bullet_ray", space, from, dir, max_range, exclude, dmg, glass) as Dictionary
			end_local = tr.get("end", end_local) as Vector3
			norm = tr.get("normal", norm) as Vector3
			if bool(tr.get("flesh", false)):
				any_flesh = true
		else:
			var q: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
				from, from + dir * max_range,
				Layers.WORLD | Layers.PROPS | Layers.VEHICLES | Layers.CHARACTERS | Layers.TRIGGERS
			)
			q.collide_with_areas = true
			q.exclude = exclude
			var hit: Dictionary = space.intersect_ray(q)
			if not hit.is_empty():
				end_local = hit.position as Vector3
				norm = hit.normal as Vector3
		hit_positions.append(FloatingOrigin.to_world_of(w, end_local))
		hit_normals.append(norm)

	var wav_name: String = str(spec.get("shot_sil_wav", "m4a1-1.wav")) if sil else str((spec.get("shot_wavs", [spec.get("shot_wav", "")]) as Array)[0])
	var muzzle_w: Vector3 = world_origin + fwd * 0.45
	var m_node: Node3D = get_remote_mount(sender)
	if m_node != null:
		m_node.call("trigger_muzzle_flash", sil)
		muzzle_w = FloatingOrigin.to_world_of(w, m_node.call("get_muzzle_world_pos") as Vector3)
	_play_3d_shot(wav_name, FloatingOrigin.to_local_of(w, muzzle_w))
	_spawn_remote_fx(w, FloatingOrigin.to_local_of(w, muzzle_w), hit_positions, hit_normals, any_flesh)
	host_broadcast_shot(sender, wid, sil, muzzle_w, hit_positions, hit_normals, any_flesh, wav_name)


@rpc("authority", "call_remote", "reliable")
func _rpc_broadcast_shot(shooter_peer: int, _wid: String, silenced: bool, muzzle_world: Vector3, hit_positions_world: Array, hit_normals: Array, hit_flesh: bool, wav_name: String) -> void:
	if shooter_peer == my_id():
		return
	var w: Node3D = _world()
	if w == null:
		return
	var muzzle_local: Vector3 = FloatingOrigin.to_local_of(w, muzzle_world)
	var m_node: Node3D = get_remote_mount(shooter_peer)
	if m_node != null:
		m_node.call("trigger_muzzle_flash", silenced)
		muzzle_local = m_node.call("get_muzzle_world_pos") as Vector3
	_play_3d_shot(wav_name, muzzle_local)
	_spawn_remote_fx(w, muzzle_local, hit_positions_world, hit_normals, hit_flesh)
	var ctrl_sc: Node = mod_root.get("_weapon_ctrl") as Node if mod_root != null else null
	if ctrl_sc != null and ctrl_sc.has_method("scare_wildlife"):
		var s_rad_c: float = float(ctrl_sc.call("gunshot_scare_radius", _wid, silenced))
		ctrl_sc.call("scare_wildlife", w, muzzle_local, s_rad_c, true)


func _spawn_remote_fx(w: Node3D, muzzle_local: Vector3, hit_positions_world: Array, hit_normals: Array, hit_flesh: bool) -> void:
	var ctrl: Node = mod_root.get("_weapon_ctrl") as Node if mod_root != null else null
	for i in hit_positions_world.size():
		var hp_local: Vector3 = FloatingOrigin.to_local_of(w, hit_positions_world[i] as Vector3)
		var norm: Vector3 = hit_normals[i] as Vector3 if i < hit_normals.size() else Vector3.UP
		if ctrl != null and ctrl.has_method("_spawn_tracer"):
			ctrl.call("_spawn_tracer", muzzle_local, hp_local)
		if not hit_flesh:
			HOLES.mark(w, hp_local, norm, (hp_local - muzzle_local).normalized(), 0.5)


func _play_3d_shot(wav_name: String, at_local: Vector3) -> void:
	var stream: AudioStream = Catalog.load_wav(wav_name)
	var w: Node3D = _world()
	if stream == null or w == null:
		return
	var p: AudioStreamPlayer3D = AudioStreamPlayer3D.new()
	p.stream = stream
	p.volume_db = 1.0
	p.unit_size = 9.0
	p.max_distance = 140.0
	p.bus = &"Effects" if AudioServer.get_bus_index(&"Effects") >= 0 else &"Master"
	w.add_child(p)
	p.global_position = at_local
	p.finished.connect(p.queue_free)
	p.play()


func request_knife(heavy: bool, world_origin: Vector3, aim_dir: Vector3) -> void:
	if not is_online():
		return
	if is_host():
		var w: Node3D = _world()
		var wav: String = "knife_stab.wav" if heavy else "knife_slash1.wav"
		host_broadcast_action(1, "knife_heavy" if heavy else "knife", "knife", wav, world_origin)
	else:
		_rpc_req_knife.rpc_id(1, heavy, world_origin, aim_dir.normalized())


@rpc("any_peer", "call_remote", "reliable")
func _rpc_req_knife(heavy: bool, world_origin: Vector3, aim_dir: Vector3) -> void:
	if not is_host():
		return
	var sender: int = multiplayer.get_remote_sender_id()
	var spec: Dictionary = Catalog.by_id("knife")
	var w: Node3D = _world()
	if w == null:
		return
	var from: Vector3 = FloatingOrigin.to_local_of(w, world_origin)
	var dir: Vector3 = aim_dir.normalized() if aim_dir.length_squared() > 0.001 else Vector3.FORWARD
	var reach: float = float(spec.get("stab_range", 1.7)) if heavy else float(spec.get("range", 2.1))
	var q: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
		from, from + dir * reach,
		Layers.WORLD | Layers.PROPS | Layers.VEHICLES | Layers.CHARACTERS | Layers.TRIGGERS
	)
	var shooter_node: Node3D = _find_player_node(sender)
	if shooter_node is CollisionObject3D:
		q.exclude = [(shooter_node as CollisionObject3D).get_rid()]
	var hit: Dictionary = w.get_world_3d().direct_space_state.intersect_ray(q)
	var wav: String = "knife_stab.wav" if heavy else "knife_slash1.wav"
	if not hit.is_empty():
		var k_glass: Node = w.get_node_or_null(^"Glass")
		if k_glass != null and k_glass.has_method("strike"):
			k_glass.call("strike", from, hit.position as Vector3, 1.2 if heavy else 0.7)
		var dmg: float = float(spec.get("stab_damage", 65.0)) if heavy else float(spec.get("damage", 20.0))
		var ctrl: Node = mod_root.get("_weapon_ctrl") as Node if mod_root != null else null
		if ctrl != null and ctrl.has_method("_apply_hit"):
			var flesh: bool = bool(ctrl.call("_apply_hit", hit.collider as Node, hit.position as Vector3, hit.normal as Vector3, dir, dmg, true))
			wav = ("knife_stab.wav" if heavy else "knife_hit1.wav") if flesh else "knife_hitwall1.wav"
	var m_node: Node3D = get_remote_mount(sender)
	if m_node != null:
		m_node.call("trigger_action", "knife_heavy" if heavy else "knife")
	_play_3d_shot(wav, from)
	host_broadcast_action(sender, "knife_heavy" if heavy else "knife", "knife", wav, world_origin)


func request_reload(wid: String) -> void:
	if not is_online():
		return
	var pn: Node3D = _find_player_node(my_id())
	var wpos: Vector3 = FloatingOrigin.to_world_of(pn, pn.global_position) if pn != null else Vector3.ZERO
	if is_host():
		host_broadcast_action(1, "reload", wid, "", wpos)
	else:
		_rpc_req_reload.rpc_id(1, wid)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_req_reload(wid: String) -> void:
	if not is_host():
		return
	var sender: int = multiplayer.get_remote_sender_id()
	var spec: Dictionary = Catalog.by_id(wid)
	if spec.is_empty() or str(spec.get("kind", "")) != "gun":
		return
	var ars: Dictionary = _ensure_arsenal(sender)
	var slot: int = int(spec.get("slot", 1))
	var entry_v: Variant = ars.get(slot)
	if entry_v is Dictionary and str((entry_v as Dictionary).get("id", "")) == wid:
		var mag: int = int(spec.get("mag", 30))
		var cur_a: int = int((entry_v as Dictionary).get("ammo", 0))
		var cur_r: int = int((entry_v as Dictionary).get("reserve", 0))
		var max_take: int = 1 if bool(spec.get("shell_reload", false)) else mag
		var take: int = mini(max_take, mini(mag - cur_a, cur_r))
		if take > 0:
			(entry_v as Dictionary)["ammo"] = cur_a + take
			(entry_v as Dictionary)["reserve"] = cur_r - take
	var pn: Node3D = _find_player_node(sender)
	var wpos: Vector3 = FloatingOrigin.to_world_of(pn, pn.global_position) if pn != null else Vector3.ZERO
	var m_node: Node3D = get_remote_mount(sender)
	if m_node != null:
		m_node.call("trigger_action", "reload")
	host_broadcast_action(sender, "reload", wid, "", wpos)


func host_broadcast_shatter(world_pos: Vector3, dir: Vector3, tint: Color, is_clay: bool, has_liquid: bool) -> void:
	if not is_host() or not is_online():
		return
	_rpc_shatter_fx.rpc(world_pos, dir, tint, is_clay, has_liquid)


@rpc("authority", "call_remote", "reliable")
func _rpc_shatter_fx(world_pos: Vector3, dir: Vector3, tint: Color, is_clay: bool, has_liquid: bool) -> void:
	var w: Node3D = _world()
	if w == null or mod_root == null:
		return
	var ctrl: Node = mod_root.get("_weapon_ctrl") as Node
	if ctrl != null and ctrl.get_script() != null:
		var scr: GDScript = ctrl.get_script() as GDScript
		var local_pos: Vector3 = FloatingOrigin.to_local_of(w, world_pos)
		scr.call("spawn_shatter_fx", w, local_pos, dir, tint, is_clay, has_liquid)


func host_broadcast_action(peer_id: int, action: String, wid: String, wav_name: String, world_pos: Vector3) -> void:
	if not is_host() or not is_online():
		return
	for p: int in _other_peers(peer_id):
		_rpc_broadcast_action.rpc_id(p, peer_id, action, wid, wav_name, world_pos)


@rpc("authority", "call_remote", "reliable")
func _rpc_broadcast_action(peer_id: int, action: String, _wid: String, wav_name: String, world_pos: Vector3) -> void:
	if peer_id == my_id():
		return
	var m_node: Node3D = get_remote_mount(peer_id)
	if m_node != null:
		m_node.call("trigger_action", action)
	if wav_name != "":
		var w: Node3D = _world()
		if w != null:
			_play_3d_shot(wav_name, FloatingOrigin.to_local_of(w, world_pos))
