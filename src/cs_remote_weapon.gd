extends Node3D
## Third-person CS 1.6 weapon mount attached to remote players' CharacterController.
## Displays original p_*.glb (or w_*.glb fallback), tracks aim_pitch, muzzle flash, and action animations.

const Catalog = preload("res://mods/cs_shop_mod/cs_weapon_catalog.gd")

var peer_id: int = 0
var weapon_id: String = ""
var slot: int = 0
var silenced: bool = false
var scoped: bool = false
var aim_pitch: float = 0.0

var _smooth_pitch: float = 0.0
var _recoil_kick: float = 0.0
var _flash_t: float = 0.0
var _action_anim_t: float = 0.0
var _action_dur: float = 0.35
var _action_kind: String = ""

var _weapon_node: Node3D = null
var _muzzle_pivot: Node3D = null
var _flash_mesh: MeshInstance3D = null
var _flash_light: OmniLight3D = null


func _ready() -> void:
	name = &"CsRemoteWeaponMount"
	top_level = true
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF


func set_weapon_state(p_slot: int, p_wid: String, p_silenced: bool, p_scoped: bool, p_pitch: float) -> void:
	slot = p_slot
	silenced = p_silenced
	scoped = p_scoped
	aim_pitch = clampf(p_pitch, -1.52, 1.52)

	var want_show: bool = p_slot >= 1 and p_slot <= 3 and p_wid != ""
	if not want_show:
		weapon_id = ""
		_clear_model()
		visible = false
		return

	if p_wid != weapon_id or _weapon_node == null or not is_instance_valid(_weapon_node):
		weapon_id = p_wid
		_rebuild_model(p_wid)
	visible = _weapon_node != null


func set_aim_pitch(p_pitch: float) -> void:
	aim_pitch = clampf(p_pitch, -1.52, 1.52)


func _clear_model() -> void:
	if _weapon_node != null and is_instance_valid(_weapon_node):
		_weapon_node.queue_free()
	_weapon_node = null
	if _muzzle_pivot != null and is_instance_valid(_muzzle_pivot):
		_muzzle_pivot.queue_free()
	_muzzle_pivot = null
	_flash_mesh = null
	_flash_light = null


func _rebuild_model(p_wid: String) -> void:
	_clear_model()
	var model: Node3D = Catalog.instantiate_player_model(p_wid)
	if model == null:
		return
	model.name = "RemoteWeaponModel"
	add_child(model)
	_weapon_node = model

	# Muzzle flash marker at exact barrel tip of p_*.glb
	var mp: Vector3 = Catalog.p_muzzle_pos(p_wid)
	_muzzle_pivot = Node3D.new()
	_muzzle_pivot.name = "MuzzleFlash"
	_muzzle_pivot.position = mp
	add_child(_muzzle_pivot)

	_flash_mesh = MeshInstance3D.new()
	var quad: BoxMesh = BoxMesh.new()
	quad.size = Vector3(0.11, 0.11, 0.02)
	_flash_mesh.mesh = quad
	var fmat: StandardMaterial3D = StandardMaterial3D.new()
	fmat.albedo_color = Color(1.0, 0.88, 0.42, 0.92)
	fmat.emission_enabled = true
	fmat.emission = Color(1.0, 0.72, 0.22)
	fmat.emission_energy_multiplier = 4.5
	fmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_flash_mesh.material_override = fmat
	_flash_mesh.visible = false
	_muzzle_pivot.add_child(_flash_mesh)

	_flash_light = OmniLight3D.new()
	_flash_light.light_color = Color(1.0, 0.78, 0.34)
	_flash_light.light_energy = 2.8
	_flash_light.omni_range = 6.0
	_flash_light.visible = false
	_muzzle_pivot.add_child(_flash_light)


func trigger_muzzle_flash(is_silenced: bool = false) -> void:
	_recoil_kick = minf(0.14, _recoil_kick + 0.075)
	if is_silenced:
		return
	_flash_t = 0.055
	if _flash_mesh != null:
		_flash_mesh.rotation.z = randf() * TAU
		_flash_mesh.visible = true
	if _flash_light != null:
		_flash_light.visible = true


func trigger_action(kind: String) -> void:
	_action_kind = kind
	if kind == "reload":
		_action_dur = 0.65
		_action_anim_t = _action_dur
	elif kind == "knife":
		_action_dur = 0.26
		_action_anim_t = _action_dur
	elif kind == "knife_heavy":
		_action_dur = 0.40
		_action_anim_t = _action_dur


func get_muzzle_world_pos() -> Vector3:
	if _muzzle_pivot != null and is_instance_valid(_muzzle_pivot):
		return _muzzle_pivot.global_position
	return global_position


func _process(dt: float) -> void:
	if _flash_t > 0.0:
		_flash_t = maxf(0.0, _flash_t - dt)
		if _flash_t <= 0.0:
			if _flash_mesh != null:
				_flash_mesh.visible = false
			if _flash_light != null:
				_flash_light.visible = false

	_recoil_kick = move_toward(_recoil_kick, 0.0, dt * 0.65)
	if _action_anim_t > 0.0:
		_action_anim_t = maxf(0.0, _action_anim_t - dt)

	var parent_n: Node3D = get_parent() as Node3D
	if parent_n == null or not is_instance_valid(parent_n) or not visible:
		return

	var yaw: float = float(parent_n.get("yaw")) if "yaw" in parent_n else parent_n.global_rotation.y
	var target_pitch: float = aim_pitch
	if absf(target_pitch) < 0.0001 and "pitch" in parent_n:
		target_pitch = float(parent_n.get("pitch"))
	_smooth_pitch = lerpf(_smooth_pitch, clampf(target_pitch, -1.52, 1.52), clampf(dt * 18.0, 0.0, 1.0))

	var crouched: bool = bool(parent_n.get("crouched")) if "crouched" in parent_n else false
	var eye_pos: Vector3 = parent_n.global_position + Vector3(0.0, 1.05 if crouched else 1.48, 0.0)
	if parent_n.has_method("eye_position"):
		eye_pos = parent_n.call("eye_position") as Vector3

	var yaw_basis: Basis = Basis(Vector3.UP, yaw)
	var aim_basis: Basis = yaw_basis * Basis(Vector3.RIGHT, _smooth_pitch)
	var shoulder_off: Vector3 = Vector3(0.14, -0.14, -0.22) if scoped else Vector3(0.21, -0.21, -0.24)
	var action_pos_off: Vector3 = Vector3.ZERO
	var action_rot: Basis = Basis.IDENTITY

	if _action_anim_t > 0.0 and _action_dur > 0.0:
		var u: float = 1.0 - (_action_anim_t / _action_dur)
		var wave: float = sin(u * PI)
		if _action_kind == "reload":
			action_pos_off = Vector3(-0.04 * wave, -0.10 * wave, 0.05 * wave)
			action_rot = Basis(Vector3.RIGHT, -0.35 * wave) * Basis(Vector3.FORWARD, 0.25 * wave)
		elif _action_kind == "knife" or _action_kind == "knife_heavy":
			var reach: float = 0.24 if _action_kind == "knife_heavy" else 0.14
			action_pos_off = Vector3(-0.06 * wave, -0.02 * wave, -reach * wave)
			action_rot = Basis(Vector3.UP, 0.45 * wave)

	var recoil_off: Vector3 = Vector3(0.0, 0.015 * _recoil_kick, _recoil_kick)
	var recoil_rot: Basis = Basis(Vector3.RIGHT, _recoil_kick * 1.6)

	global_position = eye_pos + yaw_basis * Vector3(shoulder_off.x, 0.0, 0.0) + aim_basis * (Vector3(0.0, shoulder_off.y, shoulder_off.z) + recoil_off + action_pos_off)
	global_basis = (aim_basis * recoil_rot * action_rot).orthonormalized()
