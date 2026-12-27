extends Node3D

const Catalog = preload("res://mods/cs_shop_mod/cs_weapon_catalog.gd")
const VacuumScript = preload("res://mods/cs_shop_mod/cs_vacuum_seller.gd")
const SlotScript = preload("res://mods/cs_shop_mod/cs_slot_machine.gd")
const InteractBtnScript = preload("res://mods/cs_shop_mod/cs_interact_button.gd")

var shop_id: String = "start_shop"
var _buy_counter: int = 0
var _display_models: Array[Node3D] = []
var _spawn_point: Node3D
var _t: float = 0.0


func _ready() -> void:
	add_to_group(&"cs_mod_structure")
	set_meta(&"cs_protected", true)
	_build_structure_from_glb()
	_build_collisions()
	_build_lighting()
	_build_weapon_rack()
	_build_ammo_trigger()
	_attach_vacuum_and_casino()


func _build_structure_from_glb() -> void:
	var bld: Node3D = Catalog.load_model_scene("cs_shop_building.glb")
	if bld != null:
		bld.name = "ShopBuildingModel"
		add_child(bld)

	# Counter drop-off point for bought weapons (left-center clear surface on top of counter!)
	_spawn_point = Node3D.new()
	_spawn_point.name = "CounterSpawnPoint"
	_spawn_point.position = Vector3(-1.35, 1.32, 1.62)
	add_child(_spawn_point)


func _add_col_box(parent: Node, sz: Vector3, pos: Vector3) -> void:
	var cs: CollisionShape3D = CollisionShape3D.new()
	var sh: BoxShape3D = BoxShape3D.new()
	sh.size = sz
	cs.shape = sh
	cs.position = pos
	parent.add_child(cs)


func _build_collisions() -> void:
	var sb: StaticBody3D = StaticBody3D.new()
	sb.name = "ShopCollision"
	sb.collision_layer = Layers.WORLD
	add_child(sb)
	# Extended foundation slab (Blender X=0.45, Y=-0.10 -> Godot X=0.45, Z=0.10)
	_add_col_box(sb, Vector3(13.4, 2.40, 5.8), Vector3(0.45, -1.02, 0.10))
	# Back wall (Blender Y=+1.85 -> Godot Z=-1.85)
	_add_col_box(sb, Vector3(6.60, 3.00, 0.36), Vector3(0.0, 1.68, -1.85))
	# Left wall (Blender X=-3.13 -> Godot X=-3.13)
	_add_col_box(sb, Vector3(0.36, 3.00, 3.80), Vector3(-3.13, 1.68, -0.12))
	# Right wall piers (leaving doorway clear!)
	_add_col_box(sb, Vector3(0.36, 3.00, 1.25), Vector3(3.13, 1.68, -1.395))
	_add_col_box(sb, Vector3(0.36, 3.00, 1.45), Vector3(3.13, 1.68, 1.055))
	# Front counter (Blender Y=-1.62 -> Godot Z=+1.62)
	_add_col_box(sb, Vector3(4.54, 1.18, 1.06), Vector3(0.0, 0.72, 1.62))
	# Front flanking piers
	_add_col_box(sb, Vector3(1.15, 3.22, 0.36), Vector3(-2.72, 1.79, 1.62))
	_add_col_box(sb, Vector3(1.15, 3.22, 0.36), Vector3(2.72, 1.79, 1.62))
	# Roof slab
	_add_col_box(sb, Vector3(7.44, 0.25, 5.36), Vector3(0.0, 3.35, 0.0))


func _build_lighting() -> void:
	# Warm hanging industrial bulbs directly under the 2 modeled Blender lamp shades
	for lx: float in [-1.55, 1.55]:
		var bulb: OmniLight3D = OmniLight3D.new()
		bulb.light_color = Color(1.0, 0.88, 0.62)
		bulb.light_energy = 1.9
		bulb.omni_range = 8.5
		bulb.position = Vector3(lx, 2.82, 2.15)
		add_child(bulb)
	# Interior pegboard showcase light
	var inner: OmniLight3D = OmniLight3D.new()
	inner.light_color = Color(1.0, 0.94, 0.80)
	inner.light_energy = 1.6
	inner.omni_range = 7.5
	inner.position = Vector3(0.0, 2.72, -0.85)
	add_child(inner)


func _build_weapon_rack() -> void:
	var weapons: Array[Dictionary] = Catalog.WEAPONS
	for i in weapons.size():
		var spec: Dictionary = weapons[i]
		var wid: String = str(spec.get("id"))
		var wname: String = str(spec.get("name"))
		var price: int = int(spec.get("price"))
		var x: float = -2.40 + float(i) * 0.80

		# Real detailed Blender .glb weapon mounted cleanly on the pegboard hooks!
		var vis: Node3D = Catalog.instantiate_visual(wid)
		vis.position = Vector3(x, 2.08, -1.52)
		vis.rotation_degrees = Vector3(0.0, 90.0, 0.0)
		var sc: float = 0.68 if (wid == "awp" or wid == "m3") else (0.78 if (wid == "ak47" or wid == "m4a1") else 1.0)
		vis.scale = Vector3.ONE * sc
		add_child(vis)
		_display_models.append(vis)

		# Small clean price tag directly below the weapon on the pegboard
		var tag: Label3D = Label3D.new()
		tag.text = "%s\n$%d" % [wid.to_upper(), price]
		tag.font_size = 24
		tag.pixel_size = 0.0034
		tag.modulate = Color(1.0, 0.86, 0.30)
		tag.outline_size = 6
		tag.position = Vector3(x, 1.56, -1.56)
		add_child(tag)

		# Reachable counter buy button strip along the front edge (easy [E] access!)
		var cx: float = -1.92 + float(i) * 0.50
		var buy_btn: StaticBody3D = StaticBody3D.new()
		buy_btn.name = "Buy_" + wid
		buy_btn.set_script(InteractBtnScript)
		buy_btn.collision_layer = Layers.INTERACT | Layers.WORLD
		buy_btn.position = Vector3(cx, 1.24, 1.85)
		var cs: CollisionShape3D = CollisionShape3D.new()
		var sh: BoxShape3D = BoxShape3D.new()
		sh.size = Vector3(0.46, 0.42, 0.62)
		cs.shape = sh
		buy_btn.add_child(cs)
		buy_btn.set("prompt_callable", func() -> String:
			return "Buy %s ($%d)" % [wname, price])
		buy_btn.set("action_callable", func(_ctrl: Node) -> void:
			_buy_weapon(spec))
		add_child(buy_btn)

		var card: Label3D = Label3D.new()
		card.text = "%s\n$%d" % [wid.to_upper(), price]
		card.font_size = 20
		card.pixel_size = 0.0024
		card.modulate = Color(0.35, 1.0, 0.45)
		card.outline_size = 5
		card.position = Vector3(cx, 1.04, 2.16)
		add_child(card)


func _build_ammo_trigger() -> void:
	# Aligned directly onto the modeled olive ammo crate on the right side of the counter!
	var pos: Vector3 = Vector3(1.78, 1.35, 1.62)
	var lbl: Label3D = Label3D.new()
	lbl.text = "AMMO $%d" % Catalog.AMMO_REFILL_PRICE
	lbl.font_size = 22
	lbl.pixel_size = 0.0028
	lbl.modulate = Color(1.0, 0.86, 0.24)
	lbl.outline_size = 5
	lbl.position = pos + Vector3(0.0, 0.28, 0.0)
	add_child(lbl)

	var btn: StaticBody3D = StaticBody3D.new()
	btn.name = "BuyAmmo"
	btn.set_script(InteractBtnScript)
	btn.collision_layer = Layers.INTERACT | Layers.WORLD
	btn.position = pos
	var cs: CollisionShape3D = CollisionShape3D.new()
	var sh: BoxShape3D = BoxShape3D.new()
	sh.size = Vector3(0.62, 0.56, 0.62)
	cs.shape = sh
	btn.add_child(cs)
	btn.set("prompt_callable", func() -> String:
		return "Refill CS Ammo ($%d)" % Catalog.AMMO_REFILL_PRICE)
	btn.set("action_callable", Callable(self, "_buy_ammo"))
	add_child(btn)


func _attach_vacuum_and_casino() -> void:
	# Right concrete slab wing (clean daylight gap from roof overhang at X=3.72!)
	var vac: Node3D = Node3D.new()
	vac.name = "VacuumSeller"
	vac.set_script(VacuumScript)
	vac.set("shop_id", shop_id)
	vac.position = Vector3(5.15, 0.18, 0.15)
	add_child(vac)

	# Left concrete slab wing (clean gap >= 0.55m from left wall at X=-3.30!)
	var slot: Node3D = Node3D.new()
	slot.name = "ShopSlotMachine"
	slot.set_script(SlotScript)
	slot.set("machine_id", shop_id + ":slot")
	slot.position = Vector3(-4.45, 0.18, 0.45)
	slot.rotation_degrees = Vector3(0.0, 14.0, 0.0)
	add_child(slot)


func _buy_weapon(spec: Dictionary) -> void:
	var price: int = int(spec.get("price", 0))
	var wid: String = str(spec.get("id", ""))
	var wname: String = str(spec.get("name", wid))
	var mod: Node = get_node_or_null("/root/CsShopMod")
	if mod != null:
		var cs_net: Node = mod.call("get_net") as Node if mod.has_method("get_net") else null
		if cs_net != null and bool(cs_net.call("is_online")):
			cs_net.call("request_buy_weapon", shop_id, wid)
			return
	if mod == null or not bool(mod.call("spend_money", price, "Bought %s (-$%d)" % [wname, price])):
		_play_3d("ui_error.wav", -2.0)
		if mod != null:
			mod.call("toast", "Not enough money ($%d needed)" % price)
		return

	_play_3d("shop_buy.wav", 0.5)
	if mod != null:
		# Equip straight into the player's CS loadout & open CT Viewmodel (and also allows [G] drop!)
		mod.call("equip_purchased_weapon", wid)
		_buy_counter += 1


func _buy_ammo(_controller: Node) -> void:
	var mod: Node = get_node_or_null("/root/CsShopMod")
	if mod == null:
		return
	var cs_net: Node = mod.call("get_net") as Node if mod.has_method("get_net") else null
	if cs_net != null and bool(cs_net.call("is_online")):
		cs_net.call("request_buy_ammo", shop_id)
		return
	var ctrl: Node = mod.get("_weapon_ctrl") as Node
	if ctrl == null:
		return
	var st: String = str(ctrl.call("get_ammo_refill_state")) if ctrl.has_method("get_ammo_refill_state") else "ok"
	if st == "no_weapon":
		_play_3d("ui_error.wav", -2.0)
		mod.call("toast", "Equip a CS 1.6 firearm first to refill ammo")
		return
	if st == "full":
		_play_3d("ui_error.wav", -2.0)
		mod.call("toast", "Ammo is already full")
		return
	if not bool(mod.call("spend_money", Catalog.AMMO_REFILL_PRICE, "Ammo refilled (-$%d)" % Catalog.AMMO_REFILL_PRICE)):
		_play_3d("ui_error.wav", -2.0)
		mod.call("toast", "Not enough money ($%d needed)" % Catalog.AMMO_REFILL_PRICE)
		return
	ctrl.call("refill_active_ammo")
	_play_3d("shop_buy.wav", 0.0)


func _process(dt: float) -> void:
	_t += dt
	var bob: float = sin(_t * 1.6) * 0.015
	for i in _display_models.size():
		var m: Node3D = _display_models[i]
		if is_instance_valid(m):
			m.position.y = 2.08 + bob * (1.0 if (i % 2 == 0) else -1.0)


func _play_3d(filename: String, db: float) -> void:
	var stream: AudioStream = Catalog.load_wav(filename)
	if stream == null:
		return
	var p: AudioStreamPlayer3D = AudioStreamPlayer3D.new()
	p.stream = stream
	p.volume_db = db
	p.unit_size = 5.0
	p.bus = &"Effects" if AudioServer.get_bus_index(&"Effects") >= 0 else &"Master"
	add_child(p)
	p.global_position = global_position + Vector3(0.0, 1.5, 1.5)
	p.finished.connect(p.queue_free)
	p.play()
