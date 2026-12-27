extends CanvasLayer

const Catalog = preload("res://mods/cs_shop_mod/cs_weapon_catalog.gd")

var _container: SubViewportContainer
var _viewport: SubViewport
var _cam: Camera3D
var _rig: Node3D
var _vm_node: Node3D = null
var _anim: AnimationPlayer = null
var _flash_mesh: MeshInstance3D
var _flash_light: OmniLight3D

var _active_id: String = ""
var _idle_anim: String = "idle1"
var _cur_anim: String = ""
var _anim_token: int = 0
var _flash_t: float = 0.0
var _bob_t: float = 0.0
var _bob_speed: float = 0.0
var _visible_flag: bool = false
var _suppressed: bool = false
var _proc_anim: String = ""
var _proc_t: float = 0.0
var _proc_dur: float = 0.35
var _base_pos: Vector3 = Vector3.ZERO


func _ready() -> void:
	layer = 4
	_container = SubViewportContainer.new()
	_container.set_anchors_preset(Control.PRESET_FULL_RECT)
	_container.stretch = true
	_container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_container.focus_mode = Control.FOCUS_NONE
	_container.set_process_input(false)
	_container.set_process_unhandled_input(false)
	add_child(_container)

	_viewport = SubViewport.new()
	_viewport.transparent_bg = true
	_viewport.own_world_3d = true
	_viewport.msaa_3d = Viewport.MSAA_2X
	_viewport.gui_disable_input = true
	_viewport.handle_input_locally = false
	_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_container.add_child(_viewport)

	var env: Environment = Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.90, 0.88, 0.84)
	env.ambient_light_energy = 1.15
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var wenv: WorldEnvironment = WorldEnvironment.new()
	wenv.environment = env
	_viewport.add_child(wenv)

	var sun: DirectionalLight3D = DirectionalLight3D.new()
	sun.light_color = Color(1.0, 0.96, 0.90)
	sun.light_energy = 1.15
	sun.rotation_degrees = Vector3(-40.0, 32.0, 0.0)
	_viewport.add_child(sun)

	var fill: DirectionalLight3D = DirectionalLight3D.new()
	fill.light_color = Color(0.75, 0.82, 0.92)
	fill.light_energy = 0.45
	fill.rotation_degrees = Vector3(24.0, -145.0, 0.0)
	_viewport.add_child(fill)

	# Classic CS 1.6 viewmodel camera (origin at eye, looking down -Z)
	_cam = Camera3D.new()
	_cam.fov = 74.0
	_cam.near = 0.01
	_cam.far = 10.0
	_cam.current = true
	_viewport.add_child(_cam)

	_rig = Node3D.new()
	_rig.name = "CS16ViewmodelRig"
	_viewport.add_child(_rig)

	_build_muzzle_flash()
	visible = false


func _build_muzzle_flash() -> void:
	_flash_mesh = MeshInstance3D.new()
	var q: QuadMesh = QuadMesh.new()
	q.size = Vector2(0.18, 0.18)
	_flash_mesh.mesh = q
	var fmat: StandardMaterial3D = StandardMaterial3D.new()
	fmat.albedo_color = Color(1.0, 0.82, 0.28, 0.92)
	fmat.emission_enabled = true
	fmat.emission = Color(1.0, 0.72, 0.16)
	fmat.emission_energy_multiplier = 6.0
	fmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	fmat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	_flash_mesh.material_override = fmat
	_flash_mesh.visible = false
	_rig.add_child(_flash_mesh)

	_flash_light = OmniLight3D.new()
	_flash_light.light_color = Color(1.0, 0.78, 0.35)
	_flash_light.light_energy = 0.0
	_flash_light.omni_range = 3.0
	_flash_light.visible = false
	_rig.add_child(_flash_light)


func show_weapon(wid: String, spec: Dictionary, silenced: bool = false) -> void:
	if wid == "":
		clear_weapon()
		return
	if wid == _active_id and _visible_flag:
		return
	_clear_vm()
	_active_id = wid
	_vm_node = Catalog.instantiate_viewmodel(wid)
	if _vm_node == null:
		_visible_flag = false
		visible = false
		return
	_vm_node.name = "CS16View_" + wid
	_rig.add_child(_vm_node)
	_base_pos = _vm_node.position
	_vm_node.position = Vector3.ZERO
	_rig.position = _base_pos
	_rig.rotation = Vector3.ZERO

	_anim = _vm_node.find_child("AnimationPlayer", true, false) as AnimationPlayer
	if _anim != null:
		_anim.animation_finished.connect(_on_anim_finished)

	var muz: Vector3 = spec.get("muzzle_pos", Vector3(0.13, -0.09, -0.60)) as Vector3
	_flash_mesh.position = muz
	_flash_light.position = muz

	_update_idle_name(silenced)
	_visible_flag = true
	visible = not _is_ui_hidden()
	set_suppressed(_suppressed)


func _update_idle_name(silenced: bool) -> void:
	if _anim == null:
		return
	if _active_id == "m4a1":
		_idle_anim = _find_anim(["idle" if silenced else "idle_unsil", "idle", "idle1"])
	else:
		_idle_anim = _find_anim(["idle1", "idle"])


func _find_anim(candidates: Array) -> String:
	if _anim == null:
		return ""
	for c_v: Variant in candidates:
		var c: String = str(c_v)
		if _anim.has_animation(c):
			return c
	var all_list: PackedStringArray = _anim.get_animation_list()
	return str(all_list[0]) if not all_list.is_empty() else ""


func list_animations() -> PackedStringArray:
	if _anim != null:
		return _anim.get_animation_list()
	return PackedStringArray()


func play_seq(seq_candidates: Array, force_restart: bool = true, is_silenced: bool = false, fire_events: bool = true) -> String:
	if _anim == null:
		var tag := str(seq_candidates[0]) if not seq_candidates.is_empty() else "idle"
		if "idle" in tag:
			return tag
		_proc_anim = tag
		_proc_t = 0.0
		if "draw" in tag:
			_proc_dur = 0.34
		elif "reload" in tag or "insert" in tag or "start_reload" in tag:
			_proc_dur = 0.85
		elif "silencer" in tag:
			_proc_dur = 0.55
		elif "stab" in tag:
			_proc_dur = 0.42
		elif "slash" in tag or "midslash" in tag:
			_proc_dur = 0.28
		else:
			_proc_dur = 0.14
		return tag
	_update_idle_name(is_silenced)
	var chosen: String = _find_anim(seq_candidates)
	if chosen == "":
		return ""
	if not force_restart and _cur_anim == chosen and _anim.is_playing():
		return chosen
	_cur_anim = chosen
	_anim_token += 1
	var my_token: int = _anim_token
	_anim.stop()
	var res_anim: Animation = _anim.get_animation(chosen)
	if res_anim != null:
		res_anim.loop_mode = Animation.LOOP_LINEAR if chosen == _idle_anim else Animation.LOOP_NONE
	_anim.play(chosen)
	if fire_events and chosen != _idle_anim:
		_schedule_sound_events(chosen, my_token)
	return chosen


func _schedule_sound_events(seq_name: String, my_token: int) -> void:
	var evs: Array = Catalog.seq_events(_active_id, seq_name)
	for ev_v: Variant in evs:
		if not (ev_v is Dictionary):
			continue
		var ev: Dictionary = ev_v as Dictionary
		var t_sec: float = float(ev.get("time", 0.0))
		var wav_file: String = str(ev.get("wav", ""))
		if wav_file == "":
			continue
		_play_event_delayed(wav_file, t_sec, my_token)


func _play_event_delayed(wav_file: String, delay: float, my_token: int) -> void:
	if delay > 0.01:
		await get_tree().create_timer(delay).timeout
	if not is_inside_tree() or my_token != _anim_token or not _visible_flag:
		return
	var stream: AudioStream = Catalog.load_wav(wav_file)
	if stream == null:
		return
	var p: AudioStreamPlayer = AudioStreamPlayer.new()
	p.stream = stream
	p.volume_db = -1.5
	p.bus = &"Effects" if AudioServer.get_bus_index(&"Effects") >= 0 else &"Master"
	add_child(p)
	p.finished.connect(p.queue_free)
	p.play()


func _on_anim_finished(finished_name: StringName) -> void:
	if str(finished_name) != _idle_anim and _anim != null and _idle_anim != "":
		# M3 shell reload chains handled by controller; return to idle otherwise
		if _active_id == "m3" and (str(finished_name) == "start_reload" or str(finished_name) == "insert"):
			return
		_cur_anim = _idle_anim
		var idle_res: Animation = _anim.get_animation(_idle_anim)
		if idle_res != null:
			idle_res.loop_mode = Animation.LOOP_LINEAR
		_anim.play(_idle_anim)


func trigger_muzzle_flash() -> void:
	_flash_mesh.visible = true
	_flash_mesh.rotation.z = randf() * TAU
	_flash_mesh.scale = Vector3.ONE * randf_range(0.85, 1.30)
	_flash_light.visible = true
	_flash_light.light_energy = 8.0
	_flash_t = 0.045


func set_walk_speed(speed: float, dt: float) -> void:
	_bob_speed = lerpf(_bob_speed, clampf(speed / 5.5, 0.0, 1.0), minf(1.0, dt * 8.0))
	if speed > 0.4:
		_bob_t += dt * clampf(speed * 2.1, 4.0, 11.0)


func set_suppressed(flag: bool) -> void:
	_suppressed = flag
	if _container != null:
		_container.visible = not flag


func clear_weapon() -> void:
	_anim_token += 1
	_clear_vm()
	_active_id = ""
	_cur_anim = ""
	_visible_flag = false
	visible = false


func _clear_vm() -> void:
	if _vm_node != null and is_instance_valid(_vm_node):
		_vm_node.queue_free()
	_vm_node = null
	_anim = null


func _is_ui_hidden() -> bool:
	var core: Node = get_node_or_null("/root/Core")
	return core != null and bool(core.get("ui_hidden"))


func _process(dt: float) -> void:
	var want_vis: bool = _visible_flag and not _is_ui_hidden()
	if visible != want_vis:
		visible = want_vis
	if not visible:
		return

	if _flash_t > 0.0:
		_flash_t = maxf(0.0, _flash_t - dt)
		_flash_light.light_energy = _flash_t * 160.0
		if _flash_t <= 0.0:
			_flash_mesh.visible = false
			_flash_light.visible = false

	var bob_x: float = cos(_bob_t) * 0.008 * _bob_speed
	var bob_y: float = absf(sin(_bob_t)) * -0.009 * _bob_speed
	var bob_z: float = sin(_bob_t * 0.5) * 0.010 * _bob_speed
	var off := Vector3.ZERO
	var rot := Vector3.ZERO
	if _proc_anim != "":
		_proc_t += dt
		var u := clampf(_proc_t / maxf(_proc_dur, 0.05), 0.0, 1.0)
		var s := sin(u * PI)
		if "draw" in _proc_anim:
			var inv := (1.0 - u) * (1.0 - u)
			off.y -= 0.18 * inv
			rot.x -= 0.35 * inv
		elif "reload" in _proc_anim or "insert" in _proc_anim or "start_reload" in _proc_anim:
			off.y -= 0.14 * s
			rot.x -= 0.42 * s
			rot.z += 0.28 * s
		elif "silencer" in _proc_anim:
			off.y -= 0.08 * s
			rot.y -= 0.24 * s
		elif "stab" in _proc_anim:
			off.z -= 0.18 * s
			rot.x -= 0.20 * s
		elif "slash" in _proc_anim or "midslash" in _proc_anim:
			off.x -= 0.12 * s
			rot.z += 0.45 * s
			rot.y += 0.35 * s
		else:
			# Crisp recoil kickback + muzzle rise on shoot
			var kick := (1.0 - u) * (1.0 - u)
			off.z += 0.055 * kick
			off.y += 0.012 * kick
			rot.x += 0.11 * kick
		if u >= 1.0:
			_proc_anim = ""
	_rig.position = _base_pos + Vector3(bob_x, bob_y, bob_z) + off
	_rig.rotation = rot
