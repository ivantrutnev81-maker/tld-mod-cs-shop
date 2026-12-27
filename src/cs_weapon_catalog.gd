class_name CsWeaponCatalog
extends RefCounted

const MODELS_DIR: String = "res://mods/cs_shop_mod/assets/models/"
const TEXTURES_DIR: String = "res://mods/cs_shop_mod/assets/textures/"
const SOUNDS_DIR: String = "res://mods/cs_shop_mod/assets/sounds/"
const META_PATH: String = "res://mods/cs_shop_mod/assets/cs16_weapons_meta.json"

const AMMO_REFILL_PRICE: int = 150

# Authentic Counter-Strike 1.6 weapon stats (units adapted cleanly to TLD meter/damage scale)
const WEAPONS: Array[Dictionary] = [
	{
		"id": "knife",
		"name": "Knife",
		"slot": 3,
		"price": 200,
		"kind": "melee",
		"auto": false,
		"mag": 0,
		"reserve": 0,
		"damage": 20.0,         # CS 1.6 primary slash (front)
		"stab_damage": 65.0,    # CS 1.6 secondary stab (front)
		"pellets": 1,
		"rate": 0.40,           # CS 1.6 slash cycle time
		"stab_rate": 1.10,      # CS 1.6 stab cycle time
		"range": 2.1,
		"stab_range": 1.7,
		"draw_time": 0.75,
		"reload_time": 0.0,
		"recoil_pitch": 0.0,
		"recoil_yaw": 0.0,
		"mass": 0.6,
		"v_model": "knife.scn",
		"w_model": "knife.scn",
		"p_model": "knife.scn",
		"shot_wav": "knife_slash1.wav",
		"shot_wavs": ["knife_slash1.wav", "knife_slash2.wav"],
		"hit_wav": "knife_hit1.wav",
		"hit_wavs": ["knife_hit1.wav", "knife_hit2.wav"],
		"stab_wav": "knife_stab.wav",
		"wall_wav": "knife_hitwall1.wav",
		"draw_wav": "knife_deploy1.wav",
		"dry_wav": "",
	},
	{
		"id": "deagle",
		"name": "Desert Eagle",
		"slot": 2,
		"price": 650,
		"kind": "gun",
		"auto": false,
		"mag": 7,
		"reserve": 35,
		"damage": 54.0,         # CS 1.6 base damage
		"pellets": 1,
		"rate": 0.225,          # CS 1.6 cycle time (~267 RPM)
		"reload_time": 2.20,    # CS 1.6 v_deagle reload duration
		"draw_time": 1.00,
		"spread_stand": 0.008,
		"spread_crouch": 0.006,
		"spread_move": 0.040,
		"spread_jump": 0.150,
		"burst_spread": 0.012,
		"recoil_pitch": 2.8,
		"recoil_yaw": 0.35,
		"range": 220.0,
		"mass": 1.8,
		"muzzle_pos": Vector3(0.11, -0.08, -0.45),
		"v_model": "deagle.scn",
		"w_model": "deagle.scn",
		"p_model": "deagle.scn",
		"shot_wav": "deagle-1.wav",
		"shot_wavs": ["deagle-1.wav", "deagle-2.wav"],
		"draw_wav": "de_deploy.wav",
		"dry_wav": "dryfire_pistol.wav",
	},
	{
		"id": "mp5",
		"name": "MP5 Navy",
		"slot": 1,
		"price": 1500,
		"kind": "gun",
		"auto": true,
		"mag": 30,
		"reserve": 120,
		"damage": 26.0,         # CS 1.6 base damage
		"pellets": 1,
		"rate": 0.075,          # CS 1.6 cycle time (800 RPM)
		"reload_time": 2.66,    # CS 1.6 v_mp5 reload duration
		"draw_time": 0.89,
		"spread_stand": 0.016,
		"spread_crouch": 0.012,
		"spread_move": 0.022,
		"spread_jump": 0.110,
		"burst_spread": 0.0045,
		"recoil_pitch": 1.05,
		"recoil_yaw": 0.35,
		"range": 180.0,
		"mass": 2.9,
		"muzzle_pos": Vector3(0.13, -0.09, -0.52),
		"v_model": "mp5.scn",
		"w_model": "mp5.scn",
		"p_model": "mp5.scn",
		"shot_wav": "mp5-1.wav",
		"shot_wavs": ["mp5-1.wav", "mp5-2.wav"],
		"draw_wav": "mp5_slideback.wav",
		"dry_wav": "dryfire_rifle.wav",
	},
	{
		"id": "m3",
		"name": "M3 Super 90",
		"slot": 1,
		"price": 1700,
		"kind": "gun",
		"auto": false,
		"mag": 8,
		"reserve": 32,
		"damage": 20.0,         # CS 1.6 per pellet
		"pellets": 9,           # CS 1.6 9 pellets per shell
		"rate": 0.875,          # CS 1.6 cycle time
		"reload_time": 0.43,    # per-shell insert timing
		"shell_reload": true,
		"draw_time": 1.03,
		"spread_stand": 0.062,
		"spread_crouch": 0.056,
		"spread_move": 0.072,
		"spread_jump": 0.120,
		"burst_spread": 0.008,
		"recoil_pitch": 3.4,
		"recoil_yaw": 0.40,
		"range": 90.0,
		"mass": 3.5,
		"muzzle_pos": Vector3(0.13, -0.09, -0.58),
		"v_model": "m3.scn",
		"w_model": "m3.scn",
		"p_model": "m3.scn",
		"shot_wav": "m3-1.wav",
		"shot_wavs": ["m3-1.wav"],
		"draw_wav": "m3_pump.wav",
		"dry_wav": "dryfire_rifle.wav",
	},
	{
		"id": "ak47",
		"name": "AK-47",
		"slot": 1,
		"price": 2500,
		"kind": "gun",
		"auto": true,
		"mag": 30,
		"reserve": 90,
		"damage": 36.0,         # CS 1.6 base damage
		"pellets": 1,
		"rate": 0.0955,         # CS 1.6 cycle time (~600 RPM)
		"reload_time": 2.46,    # CS 1.6 v_ak47 reload duration
		"draw_time": 1.03,
		"spread_stand": 0.014,
		"spread_crouch": 0.010,
		"spread_move": 0.045,
		"spread_jump": 0.160,
		"burst_spread": 0.0085,
		"recoil_pitch": 2.0,
		"recoil_yaw": 0.65,
		"range": 280.0,
		"mass": 4.1,
		"muzzle_pos": Vector3(0.14, -0.09, -0.68),
		"v_model": "ak47.scn",
		"w_model": "ak47.scn",
		"p_model": "ak47.scn",
		"shot_wav": "ak47-1.wav",
		"shot_wavs": ["ak47-1.wav", "ak47-2.wav"],
		"draw_wav": "ak47_boltpull.wav",
		"dry_wav": "dryfire_rifle.wav",
	},
	{
		"id": "m4a1",
		"name": "M4A1",
		"slot": 1,
		"price": 3100,
		"kind": "gun",
		"auto": true,
		"mag": 30,
		"reserve": 90,
		"damage": 32.0,         # CS 1.6 unsilenced base damage
		"damage_sil": 33.0,     # CS 1.6 silenced base damage
		"pellets": 1,
		"rate": 0.0875,         # CS 1.6 cycle time (~685 RPM)
		"reload_time": 3.08,    # CS 1.6 v_m4a1 reload duration
		"draw_time": 1.02,
		"silencer_time": 2.03,  # CS 1.6 add/detach_silencer duration
		"has_silencer": true,
		"spread_stand": 0.011,
		"spread_crouch": 0.008,
		"spread_move": 0.036,
		"spread_jump": 0.145,
		"burst_spread": 0.0068,
		"recoil_pitch": 1.65,
		"recoil_yaw": 0.45,
		"range": 290.0,
		"mass": 3.6,
		"muzzle_pos": Vector3(0.13, -0.09, -0.68),
		"v_model": "m4a1.scn",
		"w_model": "m4a1.scn",
		"p_model": "m4a1.scn",
		"shot_wav": "m4a1_unsil-1.wav",
		"shot_wavs": ["m4a1_unsil-1.wav", "m4a1_unsil-2.wav"],
		"shot_sil_wav": "m4a1-1.wav",
		"draw_wav": "m4a1_deploy.wav",
		"dry_wav": "dryfire_rifle.wav",
	},
	{
		"id": "awp",
		"name": "AWP",
		"slot": 1,
		"price": 4750,
		"kind": "gun",
		"auto": false,
		"mag": 10,
		"reserve": 30,
		"damage": 115.0,        # CS 1.6 base damage
		"pellets": 1,
		"rate": 1.455,          # CS 1.6 bolt cycle time
		"reload_time": 2.93,    # CS 1.6 v_awp reload duration
		"draw_time": 1.03,
		"spread_stand": 0.085,  # Unscoped CS 1.6 inaccuracy
		"spread_crouch": 0.065,
		"spread_scoped": 0.0008,
		"spread_move": 0.140,
		"spread_jump": 0.240,
		"burst_spread": 0.015,
		"recoil_pitch": 3.6,
		"recoil_yaw": 0.20,
		"zoom_fovs": [40.0, 15.0],  # Authentic CS 1.6 2-stage zoom
		"range": 450.0,
		"mass": 5.0,
		"muzzle_pos": Vector3(0.14, -0.08, -0.78),
		"v_model": "awp.scn",
		"w_model": "awp.scn",
		"p_model": "awp.scn",
		"shot_wav": "awp1.wav",
		"shot_wavs": ["awp1.wav"],
		"draw_wav": "awp_deploy.wav",
		"dry_wav": "dryfire_rifle.wav",
	},
]

const InteractBtnScript = preload("res://mods/cs_shop_mod/cs_interact_button.gd")
const DroppedWeaponScript = preload("res://mods/cs_shop_mod/cs_dropped_weapon.gd")

static var _wav_cache: Dictionary = {}
static var _tex_cache: Dictionary = {}
static var _scene_cache: Dictionary = {}
static var _meta_cache: Dictionary = {}
static var _meta_loaded: bool = false


static func by_id(id: String) -> Dictionary:
	for w: Dictionary in WEAPONS:
		if str(w.get("id", "")) == id:
			return w
	return {}


static func _ensure_meta() -> void:
	if _meta_loaded:
		return
	_meta_loaded = true
	if FileAccess.file_exists(META_PATH):
		var txt: String = FileAccess.get_file_as_string(META_PATH)
		var parsed: Variant = JSON.parse_string(txt)
		if parsed is Dictionary:
			_meta_cache = parsed as Dictionary


static func weapon_meta(id: String) -> Dictionary:
	_ensure_meta()
	var ws: Variant = _meta_cache.get("weapons", {})
	if ws is Dictionary:
		var entry: Variant = (ws as Dictionary).get(id, {})
		if entry is Dictionary:
			return entry as Dictionary
	return {}


static func seq_events(id: String, seq_name: String) -> Array:
	var wm: Dictionary = weapon_meta(id)
	var v: Variant = wm.get("v", {})
	if not (v is Dictionary):
		return []
	var seqs: Variant = (v as Dictionary).get("sequences", [])
	if not (seqs is Array):
		return []
	for s: Variant in (seqs as Array):
		if s is Dictionary and str((s as Dictionary).get("name", "")) == seq_name:
			var evs: Variant = (s as Dictionary).get("events", [])
			return evs as Array if evs is Array else []
	return []


static func load_wav(filename: String) -> AudioStream:
	if filename == "":
		return null
	var base: String = filename.get_file().get_basename() + ".res"
	if _wav_cache.has(base):
		return _wav_cache[base] as AudioStream
	var res_path: String = SOUNDS_DIR + base
	var stream: AudioStream = null
	if ResourceLoader.exists(res_path):
		var loaded: Resource = load(res_path)
		if loaded is AudioStream:
			stream = loaded as AudioStream
	if stream == null:
		var abs_path: String = ProjectSettings.globalize_path(res_path)
		if FileAccess.file_exists(abs_path):
			stream = AudioStreamWAV.load_from_file(abs_path)
	if stream != null:
		_wav_cache[base] = stream
	return stream


static func load_tex(filename: String) -> Texture2D:
	if filename == "":
		return null
	var key: String = filename.get_basename() + ".res"
	if _tex_cache.has(key):
		return _tex_cache[key] as Texture2D
	var res_path: String = TEXTURES_DIR + key
	var tex: Texture2D = null
	if ResourceLoader.exists(res_path):
		var loaded: Resource = load(res_path)
		if loaded is Texture2D:
			tex = loaded as Texture2D
	if tex == null:
		var abs_path: String = ProjectSettings.globalize_path(res_path)
		if FileAccess.file_exists(abs_path):
			var img: Image = Image.load_from_file(abs_path)
			if img != null and not img.is_empty():
				tex = ImageTexture.create_from_image(img)
	if tex != null:
		_tex_cache[key] = tex
	return tex


static func load_model_scene(filename: String) -> Node3D:
	if filename == "":
		return null
	var res_name: String = filename.get_basename() + ".scn"
	var res_path: String = MODELS_DIR + res_name
	if _scene_cache.has(res_path):
		var cached: PackedScene = _scene_cache[res_path] as PackedScene
		if cached != null:
			return cached.instantiate() as Node3D
	if ResourceLoader.exists(res_path):
		var loaded: Resource = load(res_path)
		if loaded is PackedScene:
			_scene_cache[res_path] = loaded
			return (loaded as PackedScene).instantiate() as Node3D
	var abs_path: String = ProjectSettings.globalize_path(res_path)
	if FileAccess.file_exists(abs_path):
		var doc: GLTFDocument = GLTFDocument.new()
		var state: GLTFState = GLTFState.new()
		var err: Error = doc.append_from_file(abs_path, state)
		if err == OK:
			var gen: Node = doc.generate_scene(state)
			if gen is Node3D:
				return gen as Node3D
	push_error("CsWeaponCatalog: Failed to load model '%s'" % res_path)
	return null


static func instantiate_visual(id: String) -> Node3D:
	# Strictly loads ORIGINAL CS 1.6 w_*.glb (NO custom fallback mesh!)
	var spec: Dictionary = by_id(id)
	var w_file: String = str(spec.get("w_model", "w_%s.glb" % id))
	var node: Node3D = load_model_scene(w_file)
	if node == null:
		push_error("CsWeaponCatalog: Missing original CS 1.6 world model '%s'" % w_file)
	return node


static func instantiate_viewmodel(id: String) -> Node3D:
	# Clean Edition: combines original Blender weapon + matching CT tactical hands.
	var spec: Dictionary = by_id(id)
	var v_file: String = str(spec.get("v_model", "%s.scn" % id))
	var wnode: Node3D = load_model_scene(v_file)
	if wnode == null:
		push_error("CsWeaponCatalog: Missing Blender weapon model '%s'" % v_file)
		return null
	var root := Node3D.new()
	root.name = "CleanVM_" + id
	var hands_file := "viewmodel_hands_rifle.scn"
	var hold_pos := Vector3(0.18, -0.17, -0.38)
	if id == "deagle":
		hands_file = "viewmodel_hands_pistol.scn"
		hold_pos = Vector3(0.14, -0.15, -0.36)
	elif id == "knife":
		hands_file = "viewmodel_hands_knife.scn"
		hold_pos = Vector3(0.16, -0.16, -0.34)
	elif id == "awp":
		hold_pos = Vector3(0.18, -0.17, -0.40)
	var hnode: Node3D = load_model_scene(hands_file)
	if hnode != null:
		hnode.name = "CTHands"
		root.add_child(hnode)
	wnode.name = "WeaponMesh"
	root.add_child(wnode)
	root.position = hold_pos
	return root


static func instantiate_player_model(id: String) -> Node3D:
	# Third-person remote player weapon: prefers ORIGINAL CS 1.6 p_*.glb, falls back to w_*.glb
	var spec: Dictionary = by_id(id)
	var p_file: String = str(spec.get("p_model", "p_%s.glb" % id))
	var node: Node3D = load_model_scene(p_file)
	if node != null:
		return node
	return instantiate_visual(id)


static func p_muzzle_pos(id: String) -> Vector3:
	var wm: Dictionary = weapon_meta(id)
	var p_meta: Variant = wm.get("p", {})
	if p_meta is Dictionary:
		var mt: Variant = (p_meta as Dictionary).get("muzzle_tip", null)
		if mt is Array and (mt as Array).size() >= 3:
			var a: Array = mt as Array
			return Vector3(float(a[0]), float(a[1]), float(a[2]))
	var spec: Dictionary = by_id(id)
	var mp: Variant = spec.get("muzzle_pos", Vector3(0.0, 0.02, -0.55))
	return mp as Vector3 if mp is Vector3 else Vector3(0.0, 0.02, -0.55)


static func visual_aabb(node: Node3D) -> AABB:
	if node == null:
		return AABB(Vector3(-0.05, -0.05, -0.2), Vector3(0.1, 0.1, 0.4))
	var acc: AABB = AABB()
	var first: bool = true
	var stack: Array = [[node, Transform3D.IDENTITY]]
	while not stack.is_empty():
		var pair: Array = stack.pop_back() as Array
		var cur: Node = pair[0] as Node
		var xf: Transform3D = pair[1] as Transform3D
		if cur is MeshInstance3D:
			var mi: MeshInstance3D = cur as MeshInstance3D
			if mi.mesh != null:
				var bb: AABB = xf * mi.mesh.get_aabb()
				if first:
					acc = bb
					first = false
				else:
					acc = acc.merge(bb)
		for ch: Node in cur.get_children():
			var cxf: Transform3D = xf
			if ch is Node3D:
				cxf = xf * (ch as Node3D).transform
			stack.append([ch, cxf])
	if first:
		return AABB(Vector3(-0.05, -0.05, -0.2), Vector3(0.1, 0.1, 0.4))
	return acc


static func spawn_weapon_body(
	id: String,
	parent: Node3D,
	xf: Transform3D,
	ammo_override: int = -1,
	reserve_override: int = -1
) -> RigidBody3D:
	var spec: Dictionary = by_id(id)
	if spec.is_empty():
		return null
	var visual: Node3D = instantiate_visual(id)
	if visual == null:
		return null
	var body: RigidBody3D = RigidBody3D.new()
	body.name = "CSWeapon_%s_%d" % [id, Time.get_ticks_usec() % 1000000]
	body.set_script(DroppedWeaponScript)
	body.set("weapon_id", id)
	body.set("display_name", str(spec.get("name", id.to_upper())))
	body.set("slot_num", int(spec.get("slot", 1)))
	body.collision_layer = Layers.PROPS | Layers.INTERACT
	body.collision_mask = Layers.WORLD | Layers.PROPS | Layers.CHARACTERS | Layers.VEHICLES
	body.continuous_cd = true
	body.mass = float(spec.get("mass", 2.5))
	body.add_to_group(&"cs_weapons")

	var mag: int = int(spec.get("mag", 0))
	var res: int = int(spec.get("reserve", 0))
	var ammo_val: int = mag if ammo_override < 0 else ammo_override
	var res_val: int = res if reserve_override < 0 else reserve_override
	var slot_num: int = int(spec.get("slot", 1))
	var dname: String = str(spec.get("name", id.to_upper()))

	body.set_meta(&"cs_weapon_id", id)
	body.set_meta(&"cs_display_name", dname)
	body.set_meta(&"cs_price", int(spec.get("price", 500)))
	body.set_meta(&"cs_ammo", ammo_val)
	body.set_meta(&"cs_reserve", res_val)
	body.set_meta(&"loose_layers", [body.collision_layer, body.collision_mask])

	visual.name = "Visual"
	body.add_child(visual)

	var bb: AABB = visual_aabb(visual)
	var col: CollisionShape3D = CollisionShape3D.new()
	col.name = "Shape0"
	var box: BoxShape3D = BoxShape3D.new()
	box.size = bb.size.max(Vector3(0.06, 0.08, 0.22))
	col.shape = box
	col.position = bb.get_center()
	body.add_child(col)

	if parent != null:
		parent.add_child(body)
		body.global_transform = xf
		body.reset_physics_interpolation()
	return body
