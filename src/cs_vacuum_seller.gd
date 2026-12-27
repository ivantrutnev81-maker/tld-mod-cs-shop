extends Node3D

const Catalog = preload("res://mods/cs_shop_mod/cs_weapon_catalog.gd")
const Pricing = preload("res://mods/cs_shop_mod/cs_item_pricing.gd")
const InteractBtnScript = preload("res://mods/cs_shop_mod/cs_interact_button.gd")

const NOZZLE_TOP_Y: float = 1.62
const NOZZLE_DOWN_Y: float = 0.72
const COLLAR_ANCHOR_Y: float = 2.88
const ACCORDION_BASE_Y: float = 0.34
const ACCORDION_HEIGHT: float = 1.17

var shop_id: String = "start_shop"
var _busy: bool = false
var _scan_t: float = 0.0
var _preview_count: int = 0
var _preview_value: int = 0
var _preview_detail: String = ""

var _pad_zone: Area3D
var _nozzle_pivot: Node3D
var _accordion: Node3D
var _ring_mat: StandardMaterial3D
var _status_label: Label3D
var _beacon_light: OmniLight3D
var _suction_particles: CPUParticles3D


func _ready() -> void:
	add_to_group(&"cs_mod_structure")
	set_meta(&"cs_protected", true)
	_build_from_blender_glbs()
	_build_collisions()
	_build_pad_zone()
	_build_control_trigger()


func _build_from_blender_glbs() -> void:
	var station: Node3D = Catalog.load_model_scene("cs_vacuum_station.glb")
	if station != null:
		station.name = "VacuumStationModel"
		add_child(station)

	_nozzle_pivot = Node3D.new()
	_nozzle_pivot.name = "NozzlePivot"
	_nozzle_pivot.position = Vector3(0.0, NOZZLE_TOP_Y, 0.0)
	add_child(_nozzle_pivot)

	var nozzle: Node3D = Catalog.load_model_scene("cs_vacuum_nozzle.glb")
	if nozzle != null:
		nozzle.name = "VacuumNozzleModel"
		_nozzle_pivot.add_child(nozzle)
		_accordion = nozzle.find_child("VacuumAccordion", true, false) as Node3D
		# Grab NozzleRingMat so we can smoothly switch green (ready) / orange-cyan (active)
		var ring_node: Node = nozzle.find_child("VacuumGlowRing", true, false)
		if ring_node is MeshInstance3D:
			var mi: MeshInstance3D = ring_node as MeshInstance3D
			var orig_m: Material = mi.get_active_material(0)
			if orig_m is StandardMaterial3D:
				_ring_mat = (orig_m as StandardMaterial3D).duplicate() as StandardMaterial3D
			else:
				_ring_mat = StandardMaterial3D.new()
			_ring_mat.emission_enabled = true
			_ring_mat.albedo_color = Color(0.22, 0.94, 0.34)
			_ring_mat.emission = Color(0.18, 0.92, 0.30)
			_ring_mat.emission_energy_multiplier = 1.6
			mi.material_override = _ring_mat
	_set_nozzle_y(NOZZLE_TOP_Y)

	# Swirling upward suction particles inside the nozzle bell
	_suction_particles = CPUParticles3D.new()
	_suction_particles.emitting = false
	_suction_particles.amount = 42
	_suction_particles.lifetime = 0.65
	_suction_particles.position = Vector3(0.0, 0.18, 0.0)
	_suction_particles.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	_suction_particles.emission_sphere_radius = 0.62
	_suction_particles.direction = Vector3(0.0, 1.0, 0.0)
	_suction_particles.spread = 14.0
	_suction_particles.gravity = Vector3.ZERO
	_suction_particles.initial_velocity_min = 2.6
	_suction_particles.initial_velocity_max = 4.4
	_suction_particles.scale_amount_min = 0.04
	_suction_particles.scale_amount_max = 0.09
	var pmesh: BoxMesh = BoxMesh.new()
	pmesh.size = Vector3(0.06, 0.06, 0.06)
	var pmat: StandardMaterial3D = StandardMaterial3D.new()
	pmat.albedo_color = Color(0.55, 0.90, 1.0, 0.85)
	pmat.emission_enabled = true
	pmat.emission = Color(0.35, 0.85, 1.0)
	pmat.emission_energy_multiplier = 2.0
	pmesh.material = pmat
	_suction_particles.mesh = pmesh
	add_child(_suction_particles)

	_beacon_light = OmniLight3D.new()
	_beacon_light.light_color = Color(0.30, 0.95, 0.42)
	_beacon_light.light_energy = 0.55
	_beacon_light.omni_range = 5.0
	_beacon_light.position = Vector3(0.0, 2.2, 0.55)
	add_child(_beacon_light)

	# Clean status display mounted squarely in front of the top gantry beam (zero occlusion!)
	_status_label = Label3D.new()
	_status_label.text = "BUYBACK PAD"
	_status_label.font_size = 34
	_status_label.pixel_size = 0.0046
	_status_label.modulate = Color(0.35, 1.0, 0.45)
	_status_label.outline_size = 8
	_status_label.position = Vector3(0.0, 3.08, 0.34)
	add_child(_status_label)


func _build_collisions() -> void:
	var pad_sb: StaticBody3D = StaticBody3D.new()
	pad_sb.name = "PadCollision"
	pad_sb.collision_layer = Layers.WORLD
	add_child(pad_sb)
	var pcs: CollisionShape3D = CollisionShape3D.new()
	var psh: BoxShape3D = BoxShape3D.new()
	psh.size = Vector3(1.78, 0.12, 1.78)
	pcs.shape = psh
	pcs.position = Vector3(0.0, 0.06, 0.0)
	pad_sb.add_child(pcs)
	for sx: float in [-1.02, 1.02]:
		var lcs: CollisionShape3D = CollisionShape3D.new()
		var lsh: BoxShape3D = BoxShape3D.new()
		lsh.size = Vector3(0.20, 3.12, 0.20)
		lcs.shape = lsh
		lcs.position = Vector3(sx, 1.56, 0.0)
		pad_sb.add_child(lcs)


func _build_pad_zone() -> void:
	_pad_zone = Area3D.new()
	_pad_zone.name = "PadZone"
	_pad_zone.collision_layer = 0
	_pad_zone.collision_mask = Layers.PROPS | Layers.INTERACT | Layers.VEHICLES | Layers.CHARACTERS
	_pad_zone.monitoring = true
	_pad_zone.monitorable = false
	add_child(_pad_zone)
	var cs: CollisionShape3D = CollisionShape3D.new()
	var sh: BoxShape3D = BoxShape3D.new()
	sh.size = Vector3(1.62, 1.65, 1.62)
	cs.shape = sh
	cs.position = Vector3(0.0, 0.88, 0.0)
	_pad_zone.add_child(cs)


func _build_control_trigger() -> void:
	# Aligned directly onto the Blender control box on the right leg (+1.18, 1.32, +0.28 in Godot)
	var btn: StaticBody3D = StaticBody3D.new()
	btn.name = "VacuumActivateButton"
	btn.set_script(InteractBtnScript)
	btn.collision_layer = Layers.INTERACT | Layers.WORLD
	btn.position = Vector3(1.18, 1.32, 0.28)
	var bcol: CollisionShape3D = CollisionShape3D.new()
	var bsh: BoxShape3D = BoxShape3D.new()
	bsh.size = Vector3(0.50, 0.72, 0.45)
	bcol.shape = bsh
	btn.add_child(bcol)
	btn.set("prompt_callable", Callable(self, "_get_prompt"))
	btn.set("action_callable", Callable(self, "_on_activate"))
	add_child(btn)


func _set_nozzle_y(ny: float) -> void:
	if _nozzle_pivot != null and is_instance_valid(_nozzle_pivot):
		_nozzle_pivot.position.y = ny
	if _accordion != null and is_instance_valid(_accordion):
		var desired_h: float = maxf(0.25, COLLAR_ANCHOR_Y - (ny + ACCORDION_BASE_Y))
		var sy: float = desired_h / ACCORDION_HEIGHT
		_accordion.scale = Vector3(1.0, sy, 1.0)
		_accordion.position.y = ACCORDION_BASE_Y * (1.0 - sy)


func _get_prompt() -> String:
	if _busy:
		return "Vacuum active..."
	if _preview_count == 1 and _preview_detail != "":
		return "Sell %s (+$%d)" % [_preview_detail, _preview_value]
	if _preview_count > 0:
		return "Sell %d item(s) (+$%d)" % [_preview_count, _preview_value]
	return "Vacuum Buyback (drop items on pad)"


func _collect_sellable(controller: Node) -> Array[RigidBody3D]:
	var out: Array[RigidBody3D] = []
	var seen_carcasses: Dictionary = {}
	var interactor: Node = controller.get_node_or_null("Interactor") if controller != null else null
	var world: Node = get_tree().current_scene
	for b: Node3D in _pad_zone.get_overlapping_bodies():
		if not Pricing.is_sellable(b, world, interactor):
			continue
		var rb: RigidBody3D = b as RigidBody3D
		var croot: Node = Pricing.carcass_root(rb)
		if croot != null:
			var cid: int = croot.get_instance_id()
			if seen_carcasses.has(cid):
				var prev_idx: int = int(seen_carcasses[cid])
				if rb.mass > out[prev_idx].mass:
					out[prev_idx] = rb
				continue
			seen_carcasses[cid] = out.size()
		out.append(rb)
	return out


func _set_ring_color(col: Color, energy: float) -> void:
	if _ring_mat != null:
		_ring_mat.albedo_color = col
		_ring_mat.emission = col
		_ring_mat.emission_energy_multiplier = energy
	_beacon_light.light_color = col


func _process(dt: float) -> void:
	if _busy:
		_beacon_light.light_energy = 1.4 + 0.9 * sin(Time.get_ticks_msec() * 0.016)
		return
	_scan_t -= dt
	if _scan_t > 0.0:
		return
	_scan_t = 0.25
	var items: Array[RigidBody3D] = _collect_sellable(get_tree().get_first_node_in_group(&"player"))
	var total: int = 0
	for b: RigidBody3D in items:
		total += Pricing.price_of(b)
	_preview_count = items.size()
	_preview_value = total
	_preview_detail = Pricing.label_of(items[0]) if items.size() == 1 else ""
	if _preview_count > 0:
		_status_label.text = "%d ITEM(S)  +$%d" % [_preview_count, _preview_value]
		_status_label.modulate = Color(0.35, 1.0, 0.45)
		_set_ring_color(Color(0.22, 1.0, 0.36), 2.8)
	else:
		_status_label.text = "BUYBACK PAD"
		_status_label.modulate = Color(1.0, 0.85, 0.30)
		_set_ring_color(Color(0.22, 0.92, 0.34), 1.4)


func is_busy() -> bool:
	return _busy


func collect_sellable_host() -> Array[RigidBody3D]:
	return _collect_sellable(null)


func _on_activate(controller: Node) -> void:
	if _busy:
		return
	var mod: Node = get_node_or_null("/root/CsShopMod")
	if mod != null:
		var cs_net: Node = mod.call("get_net") as Node if mod.has_method("get_net") else null
		if cs_net != null and bool(cs_net.call("is_online")):
			cs_net.call("request_vacuum_buyback", shop_id)
			return
	var items: Array[RigidBody3D] = _collect_sellable(controller)
	if items.is_empty():
		_play_3d("ui_error.wav", -2.0)
		if mod != null:
			mod.call("toast", "Place sellable items on the buyback pad first")
		return

	_busy = true
	var total: int = 0
	var count: int = items.size()
	var anim_items: Array[RigidBody3D] = []
	var start_positions: Array[Vector3] = []
	var start_scales: Array[Vector3] = []
	var delete_roots: Array[Node] = []
	var seen_anim: Dictionary = {}
	for b: RigidBody3D in items:
		total += Pricing.price_of(b)
		var croot: Node = Pricing.carcass_root(b)
		if croot != null and croot.is_in_group(&"tld_carcass") and not delete_roots.has(croot):
			delete_roots.append(croot)
		for rb: RigidBody3D in Pricing.related_bodies(b):
			if not is_instance_valid(rb):
				continue
			var rid: int = rb.get_instance_id()
			if seen_anim.has(rid):
				continue
			seen_anim[rid] = true
			rb.set_meta(&"locked_for_sale", true)
			rb.set_meta(&"cs_vacuum_consuming", true)
			rb.freeze = true
			rb.collision_layer = 0
			rb.collision_mask = 0
			anim_items.append(rb)
			start_positions.append(rb.global_position)
			start_scales.append(rb.scale)

	_status_label.text = "VACUUMING..."
	_status_label.modulate = Color(1.0, 0.65, 0.18)
	_set_ring_color(Color(1.0, 0.56, 0.14), 3.6)
	_play_3d("lever_pull.wav", -1.0)
	_run_vacuum_sequence(anim_items, start_positions, start_scales, total, count, false, delete_roots)


func play_synced_vacuum(item_ids: Array, _item_world_pos: Array, total: int, item_count: int) -> void:
	_busy = true
	var net: Node = get_node_or_null("/root/Net")
	var items: Array[RigidBody3D] = []
	var start_positions: Array[Vector3] = []
	var start_scales: Array[Vector3] = []
	var mod: Node = get_node_or_null("/root/CsShopMod")
	var cs_net: Node = mod.call("get_net") as Node if (mod != null and mod.has_method("get_net")) else null
	var dropped_map: Dictionary = {}
	if cs_net != null:
		var dv: Variant = cs_net.get("_dropped_weapons")
		if dv is Dictionary:
			dropped_map = dv as Dictionary
	if net != null or not dropped_map.is_empty():
		var ents: Variant = net.get("entities") if net != null else null
		for id_v in item_ids:
			var nid: int = int(id_v)
			var b: RigidBody3D = null
			if nid > 0 and ents is Dictionary and (ents as Dictionary).has(nid):
				var ent: Node = (ents as Dictionary)[nid] as Node
				b = ent.get("body") as RigidBody3D if ent != null else null
			elif nid <= -100000:
				var drop_id: int = -100000 - nid
				if dropped_map.has(drop_id):
					var d_entry: Variant = dropped_map[drop_id]
					if d_entry is Dictionary:
						var dn: Variant = (d_entry as Dictionary).get("node")
						if is_instance_valid(dn) and dn is RigidBody3D:
							b = dn as RigidBody3D
			if b != null and is_instance_valid(b):
				b.set_meta(&"locked_for_sale", true)
				b.set_meta(&"cs_vacuum_consuming", true)
				b.freeze = true
				b.collision_layer = 0
				b.collision_mask = 0
				items.append(b)
				start_positions.append(b.global_position)
				start_scales.append(b.scale)
	_status_label.text = "VACUUMING..."
	_status_label.modulate = Color(1.0, 0.65, 0.18)
	_set_ring_color(Color(1.0, 0.56, 0.14), 3.6)
	_play_3d("lever_pull.wav", -1.0)
	_run_vacuum_sequence(items, start_positions, start_scales, total, item_count, true)


func finish_synced_vacuum(_item_ids: Array, total: int) -> void:
	_suction_particles.emitting = false
	_status_label.text = "PAID +$%d!" % total
	_status_label.modulate = Color(0.32, 1.0, 0.42)
	_set_ring_color(Color(0.22, 0.92, 0.34), 1.4)
	_beacon_light.light_energy = 0.55
	await get_tree().create_timer(1.1).timeout
	if not is_inside_tree():
		return
	_busy = false


func _run_vacuum_sequence(
	items: Array[RigidBody3D],
	start_positions: Array[Vector3],
	start_scales: Array[Vector3],
	total: int,
	count: int,
	is_synced_mp: bool = false,
	delete_roots: Array[Node] = []
) -> void:
	_play_3d("vacuum_move.wav", 0.0)
	var tw_down: Tween = create_tween()
	tw_down.tween_method(_set_nozzle_y, NOZZLE_TOP_Y, NOZZLE_DOWN_Y, 0.65).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	await tw_down.finished
	if not is_inside_tree():
		return

	_play_3d("vacuum_suction.wav", 1.5)
	_suction_particles.emitting = true
	_set_ring_color(Color(0.28, 0.88, 1.0), 4.0)

	var mouth_world: Vector3 = _nozzle_pivot.global_position + Vector3(0.0, 0.15, 0.0)
	var elapsed: float = 0.0
	var dur: float = 1.35
	while elapsed < dur and is_inside_tree():
		await get_tree().process_frame
		elapsed += get_process_delta_time()
		var t: float = clampf(elapsed / dur, 0.0, 1.0)
		var eased: float = t * t
		for i in items.size():
			var b: RigidBody3D = items[i]
			if not is_instance_valid(b):
				continue
			var angle: float = t * TAU * 1.6 + float(i) * 1.3
			var swirl: Vector3 = Vector3(cos(angle), 0.0, sin(angle)) * (0.26 * (1.0 - t))
			b.global_position = start_positions[i].lerp(mouth_world, eased) + swirl
			b.scale = start_scales[i].lerp(Vector3.ONE * 0.06, eased)

	if not is_synced_mp:
		for dr: Node in delete_roots:
			if is_instance_valid(dr):
				dr.queue_free()
		for b: RigidBody3D in items:
			if is_instance_valid(b):
				b.queue_free()

	_suction_particles.emitting = false
	_play_3d("vacuum_move.wav", 0.0)
	var tw_up: Tween = create_tween()
	tw_up.tween_method(_set_nozzle_y, NOZZLE_DOWN_Y, NOZZLE_TOP_Y, 0.65).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	await tw_up.finished
	if not is_inside_tree():
		return

	_play_3d("cash_gain.wav", 1.5)
	if not is_synced_mp:
		var mod: Node = get_node_or_null("/root/CsShopMod")
		if mod != null:
			mod.call("add_money", total, "Vacuum sold %d item(s) (+$%d)" % [count, total])
		_status_label.text = "PAID +$%d!" % total
		_status_label.modulate = Color(0.32, 1.0, 0.42)
		_set_ring_color(Color(0.22, 0.92, 0.34), 1.4)
		_beacon_light.light_energy = 0.55
		await get_tree().create_timer(1.4).timeout
		if not is_inside_tree():
			return
		_busy = false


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
	p.global_position = global_position + Vector3(0.0, 1.8, 0.0)
	p.finished.connect(p.queue_free)
	p.play()
