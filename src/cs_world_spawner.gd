extends Node3D

const Catalog = preload("res://mods/cs_shop_mod/cs_weapon_catalog.gd")
const ShopScript = preload("res://mods/cs_shop_mod/cs_shop.gd")
const SlotScript = preload("res://mods/cs_shop_mod/cs_slot_machine.gd")

const SHOP_EVERY: int = 14
const SLOT_EVERY: int = 7
const ROAD_HALF: float = 3.75
const SHOP_NEAR: float = 450.0
const SHOP_FAR: float = 650.0
const SLOT_NEAR: float = 350.0
const SLOT_FAR: float = 500.0

var world: Node3D
var road: Node3D
var world_seed: int = 1337

var _start_shop_done: bool = false
var _start_tries: int = 0
var _start_shop: Node3D = null
var _start_shop_world_pos: Vector3 = Vector3.ZERO
var _start_shop_world_basis: Basis = Basis.IDENTITY
var _shops: Dictionary = {}
var _slots: Dictionary = {}
var _t: float = 0.0
var _client_synced: bool = false


func clear_world() -> void:
	_client_synced = false
	_start_shop_done = false
	if is_instance_valid(_start_shop):
		_start_shop.queue_free()
	_start_shop = null
	for k in _shops.keys():
		if is_instance_valid(_shops[k]):
			(_shops[k] as Node).queue_free()
	_shops.clear()
	for k in _slots.keys():
		if is_instance_valid(_slots[k]):
			(_slots[k] as Node).queue_free()
	_slots.clear()


func find_shop(sid: String) -> Node3D:
	if sid == "start_shop" and is_instance_valid(_start_shop):
		return _start_shop
	for k in _shops.keys():
		var n: Node3D = _shops[k] as Node3D
		if is_instance_valid(n) and str(n.get("shop_id")) == sid:
			return n
	return null


func find_vacuum(sid: String) -> Node3D:
	var sh: Node3D = find_shop(sid)
	return sh.get_node_or_null(^"VacuumSeller") as Node3D if sh != null else null


func find_slot(mid: String) -> Node3D:
	if mid.ends_with(":slot"):
		var sid: String = mid.substr(0, mid.length() - 5)
		var sh: Node3D = find_shop(sid)
		return sh.get_node_or_null(^"ShopSlotMachine") as Node3D if sh != null else null
	for k in _slots.keys():
		var n: Node3D = _slots[k] as Node3D
		if is_instance_valid(n) and str(n.get("machine_id")) == mid:
			return n
	return null


func get_snapshot_data() -> Dictionary:
	var shop_rows: Array = []
	for k in _shops.keys():
		var s: Node3D = _shops[k] as Node3D
		if is_instance_valid(s):
			shop_rows.append({
				"k": int(k),
				"shop_id": str(s.get("shop_id")),
				"pos": FloatingOrigin.to_world_of(s, s.global_position),
				"quat": s.global_basis.orthonormalized().get_rotation_quaternion(),
			})
	var slot_rows: Array = []
	for k in _slots.keys():
		var m: Node3D = _slots[k] as Node3D
		if is_instance_valid(m):
			slot_rows.append({
				"k": int(k),
				"machine_id": str(m.get("machine_id")),
				"pos": FloatingOrigin.to_world_of(m, m.global_position),
				"quat": m.global_basis.orthonormalized().get_rotation_quaternion(),
			})
	var start_info: Variant = null
	if is_instance_valid(_start_shop):
		start_info = {
			"pos": FloatingOrigin.to_world_of(_start_shop, _start_shop.global_position),
			"quat": _start_shop.global_basis.orthonormalized().get_rotation_quaternion(),
		}
	return {
		"world_seed": world_seed,
		"start_shop": start_info,
		"shops": shop_rows,
		"slots": slot_rows,
	}


func apply_host_snapshot(snap: Dictionary) -> void:
	_client_synced = true
	if snap.has("world_seed"):
		world_seed = int(snap.get("world_seed", world_seed))
	var ss: Variant = snap.get("start_shop", null)
	if ss is Dictionary:
		var d: Dictionary = ss as Dictionary
		var wpos: Vector3 = d.get("pos", Vector3.ZERO) as Vector3
		var q: Quaternion = d.get("quat", Quaternion.IDENTITY) as Quaternion
		var lpos: Vector3 = FloatingOrigin.to_local_of(self, wpos)
		_start_shop_done = true
		if is_instance_valid(_start_shop):
			_start_shop.global_transform = Transform3D(Basis(q), lpos)
		else:
			_spawn_start_shop_at(Transform3D(Basis(q), lpos))
	var shops_list: Variant = snap.get("shops", [])
	if shops_list is Array:
		for row_v in (shops_list as Array):
			if not (row_v is Dictionary):
				continue
			var row: Dictionary = row_v as Dictionary
			var k: int = int(row.get("k", 0))
			var sid: String = str(row.get("shop_id", "shop_%d" % k))
			var lpos: Vector3 = FloatingOrigin.to_local_of(self, row.get("pos", Vector3.ZERO) as Vector3)
			var q: Quaternion = row.get("quat", Quaternion.IDENTITY) as Quaternion
			if _shops.has(k) and is_instance_valid(_shops[k]):
				(_shops[k] as Node3D).global_transform = Transform3D(Basis(q), lpos)
			else:
				var s_node: Node3D = Node3D.new()
				s_node.name = "RoadsideCsShop_%d" % k
				s_node.set_script(ShopScript)
				s_node.set("shop_id", sid)
				add_child(s_node)
				s_node.global_transform = Transform3D(Basis(q), lpos)
				_shops[k] = s_node
	var slots_list: Variant = snap.get("slots", [])
	if slots_list is Array:
		for row_v in (slots_list as Array):
			if not (row_v is Dictionary):
				continue
			var row: Dictionary = row_v as Dictionary
			var k: int = int(row.get("k", 0))
			var mid: String = str(row.get("machine_id", "slot_%d" % k))
			var lpos: Vector3 = FloatingOrigin.to_local_of(self, row.get("pos", Vector3.ZERO) as Vector3)
			var q: Quaternion = row.get("quat", Quaternion.IDENTITY) as Quaternion
			if _slots.has(k) and is_instance_valid(_slots[k]):
				(_slots[k] as Node3D).global_transform = Transform3D(Basis(q), lpos)
			else:
				var m_node: Node3D = Node3D.new()
				m_node.name = "RoadsideSlot_%d" % k
				m_node.set_script(SlotScript)
				m_node.set("machine_id", mid)
				add_child(m_node)
				m_node.global_transform = Transform3D(Basis(q), lpos)
				_slots[k] = m_node


func _process(dt: float) -> void:
	if world == null or not is_instance_valid(world):
		return
	var mod: Node = get_node_or_null("/root/CsShopMod")
	if mod != null and mod.has_method("get_net"):
		var cs_net: Node = mod.call("get_net") as Node
		if cs_net != null and bool(cs_net.call("is_online")) and not bool(cs_net.call("is_host")) and not _client_synced:
			return
	if not _start_shop_done:
		_try_spawn_start_shop()

	_t -= dt
	if _t > 0.0:
		return
	_t = 0.65

	if road == null or not is_instance_valid(road):
		road = world.get_node_or_null(^"Road") as Node3D
	if road == null or not bool(road.get("_started")):
		return

	var viewers: Array = _viewers()
	if viewers.is_empty():
		return

	var want_shops: Dictionary = {}
	var want_slots: Dictionary = {}

	for v_obj: Variant in viewers:
		var v: Node3D = v_obj as Node3D
		if v == null:
			continue
		var wpos: Vector3 = FloatingOrigin.to_world_of(self, v.global_position)
		var nearest_seg: float = float(road.call("_nearest", v.get_instance_id() + 73, wpos))

		var sk0: int = roundi(nearest_seg / float(SHOP_EVERY))
		var sn: int = ceili(SHOP_FAR / (float(SHOP_EVERY) * 100.0)) + 1
		for k in range(sk0 - sn, sk0 + sn + 1):
			var at_shop: Variant = _shop_place(k)
			if at_shop is Transform3D:
				var xf: Transform3D = at_shop as Transform3D
				var d: float = Vector2(xf.origin.x - wpos.x, xf.origin.z - wpos.z).length()
				if d < SHOP_NEAR or (d < SHOP_FAR and _shops.has(k)):
					want_shops[k] = xf

		var lk0: int = roundi(nearest_seg / float(SLOT_EVERY))
		var ln: int = ceili(SLOT_FAR / (float(SLOT_EVERY) * 100.0)) + 1
		for k in range(lk0 - ln, lk0 + ln + 1):
			var at_slot: Variant = _slot_place(k)
			if at_slot is Transform3D:
				var xf: Transform3D = at_slot as Transform3D
				var d: float = Vector2(xf.origin.x - wpos.x, xf.origin.z - wpos.z).length()
				if d < SLOT_NEAR or (d < SLOT_FAR and _slots.has(k)):
					want_slots[k] = xf

	for k in _shops.keys():
		if not want_shops.has(k):
			if is_instance_valid(_shops[k]):
				(_shops[k] as Node).queue_free()
			_shops.erase(k)
	for k in _slots.keys():
		if not want_slots.has(k):
			if is_instance_valid(_slots[k]):
				(_slots[k] as Node).queue_free()
			_slots.erase(k)

	for k in want_shops:
		if not _shops.has(k):
			var s_node: Node3D = Node3D.new()
			s_node.name = "RoadsideCsShop_%d" % k
			s_node.set_script(ShopScript)
			s_node.set("shop_id", "shop_%d" % int(k))
			add_child(s_node)
			var xf: Transform3D = want_shops[k] as Transform3D
			s_node.global_transform = Transform3D(xf.basis, FloatingOrigin.to_local_of(self, xf.origin))
			_shops[k] = s_node
			return

	for k in want_slots:
		if not _slots.has(k):
			var m_node: Node3D = Node3D.new()
			m_node.name = "RoadsideSlot_%d" % k
			m_node.set_script(SlotScript)
			m_node.set("machine_id", "slot_%d" % int(k))
			add_child(m_node)
			var xf: Transform3D = want_slots[k] as Transform3D
			m_node.global_transform = Transform3D(xf.basis, FloatingOrigin.to_local_of(self, xf.origin))
			_slots[k] = m_node
			return


func _try_spawn_start_shop() -> void:
	var house: Node3D = world.get("house") as Node3D
	if house == null:
		house = world.get_node_or_null(^"StartHouse") as Node3D
	if house == null or not is_instance_valid(house):
		_start_tries += 1
		if _start_tries > 120:
			_start_shop_done = true
		return
	_start_shop_done = true

	var hr: Node = world.get_node_or_null(^"HouseRoad")
	var candidates: Array[Vector3] = [
		Vector3(18.0, 0.0, -13.0),
		Vector3(18.0, 0.0, 13.0),
		Vector3(-19.0, 0.0, -16.5),
		Vector3(22.0, 0.0, 0.0),
	]
	var chosen_local: Vector3 = house.global_transform * candidates[0]
	for off: Vector3 in candidates:
		var test_local: Vector3 = house.global_transform * off
		var test_world: Vector3 = FloatingOrigin.to_world_of(self, test_local)
		if hr == null or not bool(hr.call("near", test_world, 10.5)):
			chosen_local = test_local
			break

	var world_pt: Vector3 = FloatingOrigin.to_world_of(self, chosen_local)
	var gen: Object = _generator()
	if gen != null:
		world_pt.y = float(gen.call("height", world_pt.x, world_pt.z))
	var local_pt: Vector3 = FloatingOrigin.to_local_of(self, world_pt)

	var look_target: Vector3 = house.global_position
	look_target.y = local_pt.y
	var shop_basis: Basis = Basis.IDENTITY
	if look_target.distance_to(local_pt) > 0.5:
		shop_basis = Basis.looking_at(local_pt - look_target, Vector3.UP)

	var shop_xf: Transform3D = Transform3D(shop_basis, local_pt)
	_start_shop_world_pos = world_pt
	_start_shop_world_basis = shop_basis
	_spawn_start_shop_at(shop_xf)


func _spawn_start_shop_at(xf: Transform3D) -> void:
	var shop: Node3D = Node3D.new()
	shop.name = "StartCsShop"
	shop.set_script(ShopScript)
	shop.set("shop_id", "start_shop")
	add_child(shop)
	shop.global_transform = xf
	_start_shop = shop
	_add_road_sign(shop)


func _add_road_sign(shop: Node3D) -> void:
	var sign_node: Node3D = Catalog.load_model_scene("cs_road_sign.glb")
	if sign_node == null:
		return
	sign_node.name = "StartRoadSign"
	sign_node.position = Vector3(8.2, 0.0, 2.5)
	sign_node.rotation_degrees = Vector3(0.0, -18.0, 0.0)
	shop.add_child(sign_node)


func _shop_place(k: int) -> Variant:
	if k == 0 or _rand(k, 1, "shop") > 0.65:
		return null
	var i: int = k * SHOP_EVERY
	if _blocked(i):
		return null
	var f: Array = road.call("_frame", i)
	var fwd: Vector3 = road.call("_dir", float(f[1]))
	var side: float = 1.0 if _rand(k, 2, "shop") < 0.5 else -1.0
	var right: Vector3 = Vector3(-fwd.z, 0.0, fwd.x) * side
	var at: Vector3 = (f[0] as Vector3) + right * (ROAD_HALF + 14.5)
	var gen: Object = _generator()
	if gen != null:
		at.y = float(gen.call("height", at.x, at.z))
	var b: Basis = Basis.looking_at(right, Vector3.UP)
	return Transform3D(b, at)


func _slot_place(k: int) -> Variant:
	if k == 0 or (k * SLOT_EVERY) % SHOP_EVERY == 0:
		return null
	if _rand(k, 1, "slot") > 0.70:
		return null
	var i: int = k * SLOT_EVERY
	if _blocked(i):
		return null
	var f: Array = road.call("_frame", i)
	var fwd: Vector3 = road.call("_dir", float(f[1]))
	var side: float = -1.0 if _rand(k, 2, "slot") < 0.5 else 1.0
	var right: Vector3 = Vector3(-fwd.z, 0.0, fwd.x) * side
	var at: Vector3 = (f[0] as Vector3) + right * (ROAD_HALF + 8.5)
	var gen: Object = _generator()
	if gen != null:
		at.y = float(gen.call("height", at.x, at.z))
	var b: Basis = Basis.looking_at(right, Vector3.UP)
	return Transform3D(b, at)


func _blocked(i: int) -> bool:
	var vl: Node = world.get_node_or_null(^"Villages")
	if vl != null and vl.has_method("near_junction") and bool(vl.call("near_junction", i, 3)):
		return true
	var bl: Node = world.get_node_or_null(^"Buildings")
	if bl != null and bl.has_method("_segment_of"):
		var sp: int = int(bl.get("SPACING"))
		var j: int = roundi(float(i) / float(sp))
		for jj: int in [j - 1, j, j + 1]:
			if jj != 0 and absi(int(bl.call("_segment_of", jj)) - i) <= 2:
				return true
	return false


func _rand(k: int, n: int, tag: String) -> float:
	var h: int = hash([world_seed, k, n, tag])
	return float(h & 16777215) / float(16777216)


func _viewers() -> Array:
	var out: Array = []
	var cam: Camera3D = get_viewport().get_camera_3d()
	if cam != null:
		out.append(cam)
	for p: Node in get_tree().get_nodes_in_group(&"player"):
		if p is Node3D and not out.has(p):
			out.append(p)
	return out


func _generator() -> Object:
	var t: Node = world.get("terrain") as Node
	if t == null:
		t = world.get_node_or_null(^"Terrain")
	return t.get("generator") as Object if t != null else null
