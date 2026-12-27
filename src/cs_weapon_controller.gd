extends Node

const Catalog = preload("res://mods/cs_shop_mod/cs_weapon_catalog.gd")
const HOLES = preload("res://addons/tld_items/tld_bullet_holes.gd")
const InputProxyScript = preload("res://mods/cs_shop_mod/cs_input_proxy.gd")

const HUD_SLOT_SCALE: float = 0.5
const HUD_SLOT_NAMES: Dictionary = {
	"ak47": "AK-47",
	"m4a1": "M4A1",
	"deagle": "Desert Eagle",
	"awp": "AWP",
	"mp5": "MP5 Navy",
	"m3": "M3 Super 90",
	"knife": "Knife",
}

var mod_root: Node
var hud: CanvasLayer
var viewmodel: CanvasLayer

var _world: Node3D = null
var _player: Node3D = null
var _interactor: Interactor = null
var _input_proxy: Node = null
var _tld_hud_node: Node = null
var _tld_slots_view: Control = null
var _hud_icon_cache: Dictionary = {}

# CS 1.6 loadout slots: 1=Primary, 2=Secondary, 3=Melee
var arsenal: Dictionary = {1: null, 2: null, 3: null}
var active_slot: int = 0  # 0 or 4 = holstered TLD hands
var prev_slot: int = 0

var _trigger_down: bool = false
var _fire_cd: float = 0.0
var _draw_lock: float = 0.0
var _reload_t: float = 0.0
var _silencer_t: float = 0.0
var _pending_silenced: bool = false

# M3 shotgun shell-by-shell reload state: 0=none, 1=start, 2=inserting, 3=pump
var _m3_reload_phase: int = 0

# AWP 2-stage zoom state (0 = unscoped, 1 = 40 deg, 2 = 15 deg)
var _awp_zoom: int = 0
var _awp_rezoom: int = 0
var _base_fov: float = 75.0
var _saved_fov: bool = false

# Authentic CS 1.6 recoil / burst spread tracking
var _shots_fired: int = 0
var _recoil_decay_t: float = 0.0
var _punch_pitch: float = 0.0
var _punch_yaw: float = 0.0
var _shoot_idx: int = 0
var _knife_idx: int = 0
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _net_pitch_t: float = 0.0
var _last_sent_pitch: float = 999.0


func _cs_net() -> Node:
	if mod_root != null and mod_root.has_method("get_net"):
		return mod_root.call("get_net") as Node
	return null


func _is_mp_online() -> bool:
	var cn: Node = _cs_net()
	return cn != null and bool(cn.call("is_online"))


func _is_mp_host() -> bool:
	var cn: Node = _cs_net()
	return cn == null or not bool(cn.call("is_online")) or bool(cn.call("is_host"))


func _current_aim_pitch() -> float:
	if _refresh_player():
		var pv: Variant = _player.get("pitch")
		if pv is float or pv is int:
			return float(pv)
	return 0.0


func _notify_net_weapon_state() -> void:
	var cn: Node = _cs_net()
	if cn == null or not bool(cn.call("is_online")):
		return
	var entry: Dictionary = _active_entry()
	if entry.is_empty():
		cn.call("notify_local_weapon_state", 0, "", false, false, 0.0)
		return
	var wid: String = str(entry.get("id", ""))
	var sil: bool = wid == "m4a1" and bool(entry.get("silenced", false))
	var scoped: bool = wid == "awp" and _awp_zoom > 0
	var p: float = _current_aim_pitch()
	_last_sent_pitch = p
	cn.call("notify_local_weapon_state", active_slot, wid, sil, scoped, p)


func _ready() -> void:
	process_priority = 1005
	_rng.randomize()
	InputSetup.add_action(&"tld_reload", [InputSetup.key(KEY_R)])


func _purge_legacy_tokens() -> void:
	if _world == null or not is_instance_valid(_world):
		return
	var tld_hud: Node = _world.get_node_or_null(^"Hud")
	if tld_hud != null:
		var hs_v: Variant = tld_hud.get("slots")
		if hs_v is Array:
			var hs: Array = hs_v as Array
			var cleared: bool = false
			for i in hs.size():
				var obj: Variant = hs[i]
				if is_instance_valid(obj) and obj is Node and (obj as Node).has_meta(&"cs_token"):
					hs[i] = null
					cleared = true
			if cleared:
				var sv: Variant = tld_hud.get("_slots_view")
				if is_instance_valid(sv) and sv is CanvasItem:
					(sv as CanvasItem).queue_redraw()
	if _refresh_player() and _interactor.held != null and _interactor.held.has_meta(&"cs_token"):
		_interactor.drop()
	var old_root: Node = _world.get_node_or_null(^"CsArsenalTokens")
	if old_root != null:
		old_root.queue_free()


func bind_world(world: Node3D) -> void:
	if _world != null and is_instance_valid(_world) and _world != world:
		if _world.child_entered_tree.is_connected(_on_world_child_entered):
			_world.child_entered_tree.disconnect(_on_world_child_entered)
	_detach_tld_slots_draw()
	_world = world
	_player = null
	_interactor = null
	_input_proxy = null
	if _world != null and is_instance_valid(_world):
		_input_proxy = _world.get_node_or_null(^"CsInputProxy")
		if _input_proxy == null:
			_input_proxy = Node.new()
			_input_proxy.name = "CsInputProxy"
			_input_proxy.set_script(InputProxyScript)
			_world.add_child(_input_proxy)
		_input_proxy.set("controller", self)
		if not _world.child_entered_tree.is_connected(_on_world_child_entered):
			_world.child_entered_tree.connect(_on_world_child_entered)
		_keep_proxy_last()
		_purge_legacy_tokens()
		_attach_tld_slots_draw()
	_clear_timers()
	_restore_fov()
	_sync_viewmodel()
	_sync_cs_arsenal_hud(false)


func _on_world_child_entered(child: Node) -> void:
	call_deferred("_keep_proxy_last")
	if str(child.name) == "Hud":
		call_deferred("_purge_legacy_tokens")
		call_deferred("_attach_tld_slots_draw")
		call_deferred("_sync_cs_arsenal_hud", false)


func _detach_tld_slots_draw() -> void:
	if is_instance_valid(_tld_slots_view) and _tld_slots_view.draw.is_connected(_draw_cs_slots_on_tld_hud):
		_tld_slots_view.draw.disconnect(_draw_cs_slots_on_tld_hud)
	_tld_slots_view = null
	_tld_hud_node = null


func _attach_tld_slots_draw() -> void:
	if _world == null or not is_instance_valid(_world):
		_detach_tld_slots_draw()
		return
	var tld_hud: Node = _world.get_node_or_null(^"Hud")
	if tld_hud == null:
		return
	var sv_v: Variant = tld_hud.get("_slots_view")
	var sv: Control = sv_v as Control if (is_instance_valid(sv_v) and sv_v is Control) else null
	if sv == null:
		return
	if sv != _tld_slots_view:
		_detach_tld_slots_draw()
		_tld_hud_node = tld_hud
		_tld_slots_view = sv
		if not _tld_slots_view.draw.is_connected(_draw_cs_slots_on_tld_hud):
			_tld_slots_view.draw.connect(_draw_cs_slots_on_tld_hud)
		_tld_slots_view.queue_redraw()


func _get_hud_icon(wid: String) -> Texture2D:
	if wid == "":
		return null
	if _hud_icon_cache.has(wid):
		return _hud_icon_cache[wid] as Texture2D
	var tex: Texture2D = Catalog.load_tex("icon_" + wid + ".png")
	_hud_icon_cache[wid] = tex
	return tex


func _draw_cs_slots_on_tld_hud() -> void:
	if not is_instance_valid(_tld_slots_view) or not is_instance_valid(_tld_hud_node):
		return
	var size: Vector2 = _tld_slots_view.size
	var font: Font = ThemeDB.fallback_font
	var w: float = roundf(clampf(size.x * 0.142, 120.0, 320.0) * HUD_SLOT_SCALE)
	var h: float = roundf(w * 0.39)
	var gap: float = roundf(maxf(size.x * 0.005, 4.0))
	var tag: float = roundf(h * 0.27)
	var top: float = float(_tld_hud_node.call("_slots_top", size)) if _tld_hud_node.has_method("_slots_top") else 10.0

	for s: int in [1, 2, 3]:
		var entry_v: Variant = arsenal.get(s)
		if not (entry_v is Dictionary):
			continue
		var i: int = s - 1
		var wid: String = str((entry_v as Dictionary).get("id", ""))
		var label: String = str(HUD_SLOT_NAMES.get(wid, wid.to_upper()))
		var r: Rect2 = Rect2(Vector2(gap * 0.8 + i * (w + gap), top), Vector2(w, h))

		var tex: Texture2D = _get_hud_icon(wid)
		if tex != null:
			var max_w: float = maxf(8.0, w - tag - 8.0)
			var max_h: float = maxf(8.0, h - 6.0)
			var tw: float = float(tex.get_width())
			var th: float = float(tex.get_height())
			if tw > 0.0 and th > 0.0:
				var sc: float = minf(max_w / tw, max_h / th)
				var dw: float = tw * sc
				var dh: float = th * sc
				var ix: float = r.position.x + tag + 4.0 + (max_w - dw) * 0.5
				var iy: float = r.position.y + (h - dh) * 0.5
				_tld_slots_view.draw_texture_rect(tex, Rect2(Vector2(ix, iy), Vector2(dw, dh)), false)

		var ls: int = int(maxf(h * 0.24, 11.0))
		var lw: float = font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, ls).x
		var at: Vector2 = r.position + Vector2(maxf((w - lw) * 0.5, 2.0), h + ls * 1.05)
		var ol: int = maxi(int(ls * 0.45), 5)
		_tld_slots_view.draw_string_outline(font, at, label, HORIZONTAL_ALIGNMENT_LEFT, w, ls, ol, Color.BLACK)
		_tld_slots_view.draw_string(font, at, label, HORIZONTAL_ALIGNMENT_LEFT, w, ls, Color.WHITE)


func _keep_proxy_last() -> void:
	if _world == null or not is_instance_valid(_world):
		return
	if _input_proxy == null or not is_instance_valid(_input_proxy):
		return
	if _input_proxy.get_parent() != _world:
		return
	var last_idx: int = _world.get_child_count() - 1
	if _input_proxy.get_index() != last_idx:
		_world.move_child(_input_proxy, last_idx)


func _cancel_boxing_and_stow_held() -> void:
	if _world != null and is_instance_valid(_world):
		var boxing: Node = _world.get_node_or_null(^"Boxing")
		if boxing != null:
			boxing.set("_charging", false)
			boxing.set("_queued", false)
			if boxing.has_method("_bar"):
				boxing.call("_bar", -1.0)
	if _refresh_player() and _interactor.held != null:
		var held_body: RigidBody3D = _interactor.held
		var tld_hud: Node = _world.get_node_or_null(^"Hud") if (_world != null and is_instance_valid(_world)) else null
		_interactor.drop()
		if tld_hud != null and tld_hud.has_method("stow") and not held_body.has_meta(&"cs_token"):
			tld_hud.call("stow", held_body)


func _sync_cs_arsenal_hud(flash_slots: bool = true, sync_hud_sel: bool = true) -> void:
	_attach_tld_slots_draw()
	if _world != null and is_instance_valid(_world):
		var tld_hud: Node = _world.get_node_or_null(^"Hud")
		if tld_hud != null:
			var hs_v: Variant = tld_hud.get("slots")
			var hs: Array = hs_v as Array if hs_v is Array else []
			# Relocate any real vanilla item sitting in a slot occupied by a CS weapon so icons never overlap.
			for s: int in [1, 2, 3]:
				if not (arsenal.get(s) is Dictionary):
					continue
				var idx: int = s - 1
				if idx < hs.size() and is_instance_valid(hs[idx]):
					for dst: int in [3, 2, 1, 0]:
						if dst != idx and dst < hs.size() and not (arsenal.get(dst + 1) is Dictionary) and not is_instance_valid(hs[dst]):
							hs[dst] = hs[idx]
							hs[idx] = null
							break

			if sync_hud_sel:
				if active_slot >= 1 and active_slot <= 3:
					tld_hud.set("selected", active_slot - 1)
				else:
					var cur_sel: int = int(tld_hud.get("selected"))
					if cur_sel >= 0 and cur_sel < 3 and (arsenal.get(cur_sel + 1) is Dictionary):
						if not (_refresh_player() and _interactor.held != null):
							var free_idx: int = 3
							for cand: int in [3, 2, 1, 0]:
								if not (arsenal.get(cand + 1) is Dictionary):
									free_idx = cand
									break
							tld_hud.set("selected", free_idx)

			if flash_slots and tld_hud.has_method("show_slots"):
				tld_hud.call("show_slots")
			elif is_instance_valid(_tld_slots_view):
				_tld_slots_view.queue_redraw()
	_keep_proxy_last()


func _select_vanilla_slot(idx: int) -> void:
	if _world == null or not is_instance_valid(_world) or idx < 0 or idx > 3:
		return
	var tld_hud: Node = _world.get_node_or_null(^"Hud")
	if tld_hud == null:
		return
	if tld_hud.has_method("select"):
		var hs_v: Variant = tld_hud.get("slots")
		var has_item: bool = false
		if hs_v is Array and idx < (hs_v as Array).size():
			var obj: Variant = (hs_v as Array)[idx]
			has_item = is_instance_valid(obj) and (not (obj is Node) or not (obj as Node).has_meta(&"cs_token"))
		if has_item and int(tld_hud.get("selected")) == idx and _refresh_player() and _interactor.held == null:
			tld_hud.set("selected", (idx + 1) % 4)
		tld_hud.call("select", idx)
	else:
		tld_hud.set("selected", idx)
		if tld_hud.has_method("show_slots"):
			tld_hud.call("show_slots")


func _tld_slot_has_item(slot_num: int) -> bool:
	if _world == null or not is_instance_valid(_world):
		return false
	var tld_hud: Node = _world.get_node_or_null(^"Hud")
	if tld_hud == null:
		return false
	var hs_v: Variant = tld_hud.get("slots")
	if not (hs_v is Array):
		return false
	var hs: Array = hs_v as Array
	var idx: int = slot_num - 1
	if idx < 0 or idx >= hs.size():
		return false
	var obj: Variant = hs[idx]
	return obj != null and is_instance_valid(obj) and (not (obj is Node) or not (obj as Node).has_meta(&"cs_token"))


func reset_arsenal() -> void:
	arsenal = {1: null, 2: null, 3: null}
	active_slot = 0
	prev_slot = 0
	_clear_timers()
	_restore_fov()
	_sync_viewmodel()
	_sync_cs_arsenal_hud(false)
	_update_hud()
	_notify_net_weapon_state()


func _clear_timers() -> void:
	_trigger_down = false
	_fire_cd = 0.0
	_draw_lock = 0.0
	_reload_t = 0.0
	_silencer_t = 0.0
	_m3_reload_phase = 0
	_awp_zoom = 0
	_awp_rezoom = 0
	_shots_fired = 0
	_punch_pitch = 0.0
	_punch_yaw = 0.0


func _refresh_player() -> bool:
	if _world == null or not is_instance_valid(_world) or not _world.is_inside_tree():
		_player = null
		_interactor = null
		return false
	var cur_p: Node3D = null
	var p: Variant = _world.get("player")
	if is_instance_valid(p) and p is Node3D:
		cur_p = p as Node3D
	elif _is_mp_online():
		var net: Node = get_node_or_null("/root/Net")
		if net != null and net.has_method("player_node") and net.has_method("my_id"):
			var np: Variant = net.call("player_node", int(net.call("my_id")))
			if is_instance_valid(np) and np is Node3D:
				cur_p = np as Node3D
	if cur_p == null:
		var any_p: Node3D = null
		for cand_n: Node in get_tree().get_nodes_in_group(&"player"):
			if is_instance_valid(cand_n) and cand_n is Node3D:
				if any_p == null:
					any_p = cand_n as Node3D
				if not bool(cand_n.get("remote")):
					cur_p = cand_n as Node3D
					break
		if cur_p == null:
			cur_p = any_p
	if cur_p != _player:
		_player = cur_p
		_interactor = null
		_saved_fov = false
	if is_instance_valid(_player) and (not is_instance_valid(_interactor) or _interactor.get_parent() != _player):
		_interactor = null
		for ch: Node in _player.get_children():
			if ch is Interactor:
				_interactor = ch as Interactor
				break
	return is_instance_valid(_interactor) and is_instance_valid(_player)


func _target_takes_wheel() -> bool:
	if not _refresh_player():
		return false
	var t: Variant = _interactor.get("target")
	var n: Node = t as Node if (is_instance_valid(t) and t is Node) else null
	while n != null:
		if n.has_method("takes_wheel"):
			return bool(n.call("takes_wheel"))
		n = n.get_parent()
	return false


func _is_third_person() -> bool:
	if not _refresh_player():
		return false
	var rig: Node = _player.find_child("CameraRig", true, false)
	if rig != null and rig.has_method("is_third_person_view"):
		return bool(rig.call("is_third_person_view"))
	return false


func _ui_blocks_input() -> bool:
	if get_tree().paused:
		return true
	if not _mouse_captured():
		return true
	var vp: Viewport = get_viewport()
	if vp != null:
		var fo: Control = vp.gui_get_focus_owner()
		if fo is LineEdit or fo is TextEdit:
			return true
	var menu: Node = get_node_or_null("/root/Menu")
	if menu != null and bool(menu.get("capturing_input")):
		return true
	var tf: Node = get_node_or_null("/root/TldFrame")
	if tf != null:
		var tui: Variant = tf.get("ui")
		if is_instance_valid(tui) and tui is CanvasItem and (tui as CanvasItem).visible:
			return true
	return false


func _match_slot_key(event: InputEvent, ke: InputEventKey) -> int:
	var slot_actions: Array[StringName] = [&"tld_slot_1", &"tld_slot_2", &"tld_slot_3", &"tld_slot_4"]
	var has_any_action: bool = false
	for i in slot_actions.size():
		var act: StringName = slot_actions[i]
		if InputMap.has_action(act):
			has_any_action = true
			if event.is_action_pressed(act, false):
				return i + 1
	if not has_any_action or ke.physical_keycode == KEY_NONE:
		if ke.keycode == KEY_1 or ke.physical_keycode == KEY_1:
			return 1
		elif ke.keycode == KEY_2 or ke.physical_keycode == KEY_2:
			return 2
		elif ke.keycode == KEY_3 or ke.physical_keycode == KEY_3:
			return 3
		elif ke.keycode == KEY_4 or ke.physical_keycode == KEY_4:
			return 4
	return 0


func _mouse_captured() -> bool:
	var core: Node = get_node_or_null("/root/Core")
	if core != null and core.has_method("mouse_should_be_captured"):
		return bool(core.call("mouse_should_be_captured"))
	return Input.mouse_mode == Input.MOUSE_MODE_CAPTURED


func _is_seated() -> bool:
	if not _refresh_player():
		return false
	return _player.get("seat") != null and is_instance_valid(_player.get("seat"))


func _active_entry() -> Dictionary:
	if active_slot < 1 or active_slot > 3:
		return {}
	var v: Variant = arsenal.get(active_slot)
	return v as Dictionary if v is Dictionary else {}


func _has_any_weapon() -> bool:
	return arsenal.get(1) != null or arsenal.get(2) != null or arsenal.get(3) != null


func equip_weapon_id(wid: String, ammo_override: int = -1, reserve_override: int = -1, auto_select: bool = true) -> bool:
	var spec: Dictionary = Catalog.by_id(wid)
	if spec.is_empty():
		return false
	var s: int = int(spec.get("slot", 1))
	var entry: Dictionary = {
		"id": wid,
		"ammo": int(spec.get("mag", 0)) if ammo_override < 0 else ammo_override,
		"reserve": int(spec.get("reserve", 0)) if reserve_override < 0 else reserve_override,
		"silenced": false,
	}
	var was_same_slot: bool = (active_slot == s)
	arsenal[s] = entry
	if auto_select:
		if was_same_slot:
			_cancel_boxing_and_stow_held()
			_clear_timers()
			_restore_fov()
			_sync_viewmodel()
			_sync_cs_arsenal_hud(true)
			var spec2: Dictionary = Catalog.by_id(wid)
			_draw_lock = float(spec2.get("draw_time", 0.90))
			if viewmodel != null:
				var dlist: Array = ["draw_unsil", "draw"] if wid == "m4a1" else ["draw"]
				viewmodel.call("play_seq", dlist, true, false, true)
			_update_hud()
			_notify_net_weapon_state()
		else:
			select_slot(s)
	else:
		_sync_cs_arsenal_hud(true)
	return true


func select_slot(slot: int, sync_hud_sel: bool = true) -> bool:
	if slot == 4 or slot == 0:
		if active_slot != 0:
			prev_slot = active_slot
		active_slot = 0
		_clear_timers()
		_restore_fov()
		_sync_viewmodel()
		_sync_cs_arsenal_hud(true, sync_hud_sel)
		_update_hud()
		_notify_net_weapon_state()
		return true
	if slot < 1 or slot > 3 or arsenal.get(slot) == null:
		return false
	_cancel_boxing_and_stow_held()
	if active_slot != slot:
		if active_slot >= 1 and active_slot <= 3:
			prev_slot = active_slot
		active_slot = slot
		_clear_timers()
		_restore_fov()
		_sync_viewmodel()
		var entry: Dictionary = _active_entry()
		var wid: String = str(entry.get("id", ""))
		var spec: Dictionary = Catalog.by_id(wid)
		var sil: bool = bool(entry.get("silenced", false))
		_draw_lock = float(spec.get("draw_time", 0.90))
		if viewmodel != null:
			var draw_list: Array = ["draw" if sil else "draw_unsil", "draw"] if wid == "m4a1" else ["draw"]
			viewmodel.call("play_seq", draw_list, true, sil, true)
	_sync_cs_arsenal_hud(true)
	_update_hud()
	_notify_net_weapon_state()
	return true


func drop_active_weapon() -> RigidBody3D:
	var entry: Dictionary = _active_entry()
	if entry.is_empty() or _world == null:
		return null
	var wid: String = str(entry.get("id", ""))
	var ammo: int = int(entry.get("ammo", 0))
	var reserve: int = int(entry.get("reserve", 0))
	var old_slot: int = active_slot
	var cam: Camera3D = get_viewport().get_camera_3d()
	var xf: Transform3D = Transform3D.IDENTITY
	var fwd: Vector3 = Vector3.FORWARD
	if cam != null:
		fwd = -cam.global_basis.z
		xf = Transform3D(cam.global_basis, cam.global_position + fwd * 1.15 - Vector3.UP * 0.15)
	if _is_mp_online():
		var cn: Node = _cs_net()
		if cn != null:
			var wpos: Vector3 = FloatingOrigin.to_world_of(_world, xf.origin)
			cn.call("request_drop_weapon", old_slot, wpos, fwd)
	arsenal[active_slot] = null
	active_slot = 0
	_clear_timers()
	_restore_fov()
	_sync_viewmodel()
	_sync_cs_arsenal_hud(true)
	_update_hud()
	_notify_net_weapon_state()
	if _is_mp_online():
		if hud != null:
			var spec_mp: Dictionary = Catalog.by_id(wid)
			hud.call("show_toast", "Dropped %s (slot %d)" % [str(spec_mp.get("name", wid)), old_slot])
		return null
	var body: RigidBody3D = Catalog.spawn_weapon_body(wid, _world, xf, ammo, reserve)
	if body != null:
		if cam != null:
			body.linear_velocity = -cam.global_basis.z * 3.2 + Vector3.UP * 0.8
		if mod_root != null and mod_root.has_method("register_purchased_weapon"):
			mod_root.call("register_purchased_weapon", body)
		_keep_proxy_last()
	if hud != null:
		var spec: Dictionary = Catalog.by_id(wid)
		hud.call("show_toast", "Dropped %s (slot %d)" % [str(spec.get("name", wid)), old_slot])
	return body


func get_ammo_refill_state() -> String:
	var entry: Dictionary = _active_entry()
	if entry.is_empty():
		return "no_weapon"
	var spec: Dictionary = Catalog.by_id(str(entry.get("id", "")))
	if str(spec.get("kind")) != "gun":
		return "no_weapon"
	var mag: int = int(spec.get("mag", 30))
	var res: int = int(spec.get("reserve", 90))
	if int(entry.get("ammo", 0)) >= mag and int(entry.get("reserve", 0)) >= res:
		return "full"
	return "ok"


func can_refill_active_ammo() -> bool:
	return get_ammo_refill_state() == "ok"


func refill_active_ammo() -> bool:
	var entry: Dictionary = _active_entry()
	if entry.is_empty():
		return false
	var spec: Dictionary = Catalog.by_id(str(entry.get("id", "")))
	if str(spec.get("kind")) != "gun":
		return false
	entry["ammo"] = int(spec.get("mag", 30))
	entry["reserve"] = int(spec.get("reserve", 90))
	_update_hud()
	return true


func toggle_m4a1_silencer() -> bool:
	var entry: Dictionary = _active_entry()
	if entry.is_empty() or str(entry.get("id", "")) != "m4a1":
		return false
	if _silencer_t > 0.0 or _reload_t > 0.0 or _draw_lock > 0.0:
		return false
	var spec: Dictionary = Catalog.by_id("m4a1")
	var was_sil: bool = bool(entry.get("silenced", false))
	_pending_silenced = not was_sil
	_silencer_t = float(spec.get("silencer_time", 2.03))
	_trigger_down = false
	if viewmodel != null:
		var seq: String = "add_silencer" if _pending_silenced else "detach_silencer"
		viewmodel.call("play_seq", [seq], true, _pending_silenced, true)
	_update_hud()
	return true


func cycle_awp_zoom() -> int:
	var entry: Dictionary = _active_entry()
	if entry.is_empty() or str(entry.get("id", "")) != "awp":
		return 0
	if _reload_t > 0.0 or _draw_lock > 0.0:
		return 0
	_awp_zoom = (_awp_zoom + 1) % 3  # 0 -> 1 (40°) -> 2 (15°) -> 0
	_apply_awp_fov()
	_play_2d("zoom.wav", -2.0)
	_update_hud()
	_notify_net_weapon_state()
	return _awp_zoom


func _apply_awp_fov() -> void:
	var cam: Camera3D = get_viewport().get_camera_3d()
	if cam == null:
		return
	if not _saved_fov:
		_base_fov = cam.fov
		_saved_fov = true
	if _awp_zoom == 1:
		cam.fov = 40.0
	elif _awp_zoom == 2:
		cam.fov = 15.0
	else:
		cam.fov = _base_fov


func _restore_fov() -> void:
	var cam: Camera3D = get_viewport().get_camera_3d()
	if cam != null and _saved_fov:
		cam.fov = _base_fov
	_saved_fov = false
	if hud != null:
		hud.call("set_scoped", false)
	if viewmodel != null:
		viewmodel.call("set_suppressed", false)


func compute_live_spread(spec: Dictionary, scoped: bool = false) -> float:
	if str(spec.get("kind")) == "melee":
		return 0.0
	var base: float = float(spec.get("spread_stand", 0.014))
	if scoped:
		base = float(spec.get("spread_scoped", 0.0008))
	if _refresh_player():
		var on_floor: bool = true
		if _player.has_method("is_on_floor"):
			on_floor = bool(_player.call("is_on_floor"))
		var vel_v: Variant = _player.get("velocity")
		var hspeed: float = 0.0
		if vel_v is Vector3:
			var vv: Vector3 = vel_v as Vector3
			hspeed = Vector2(vv.x, vv.z).length()
		var crouched: bool = bool(_player.get("crouched"))
		if not on_floor:
			base = maxf(base, float(spec.get("spread_jump", 0.14)))
		elif hspeed > 1.2:
			base = maxf(base, float(spec.get("spread_move", 0.04)))
		elif crouched and not scoped:
			base = float(spec.get("spread_crouch", base * 0.72))
	var burst_add: float = float(_shots_fired) * float(spec.get("burst_spread", 0.007))
	return clampf(base + burst_add, 0.0005, 0.28)


func serialize_arsenal() -> Dictionary:
	return {
		"active_slot": active_slot,
		"slots": {
			"1": arsenal.get(1),
			"2": arsenal.get(2),
			"3": arsenal.get(3),
		},
	}


func restore_arsenal(data: Dictionary) -> void:
	arsenal = {1: null, 2: null, 3: null}
	var sl: Variant = data.get("slots", {})
	if sl is Dictionary:
		for k in ["1", "2", "3"]:
			var item: Variant = (sl as Dictionary).get(k)
			if item is Dictionary:
				arsenal[int(k)] = (item as Dictionary).duplicate()
	var act: int = int(data.get("active_slot", 0))
	active_slot = act if (act >= 1 and act <= 3 and arsenal.get(act) != null) else 0
	_sync_viewmodel()
	_sync_cs_arsenal_hud(false)
	_update_hud()
	_notify_net_weapon_state()


func _sync_viewmodel() -> void:
	if viewmodel == null:
		return
	var entry: Dictionary = _active_entry()
	if entry.is_empty():
		viewmodel.call("clear_weapon")
		return
	var wid: String = str(entry.get("id", ""))
	viewmodel.call("show_weapon", wid, Catalog.by_id(wid), bool(entry.get("silenced", false)))


func _update_hud() -> void:
	if hud == null:
		return
	var entry: Dictionary = _active_entry()
	if entry.is_empty():
		hud.call("set_weapon_hud", "", "", "", false)
		hud.call("set_scoped", false)
		return
	var wid: String = str(entry.get("id", ""))
	var spec: Dictionary = Catalog.by_id(wid)
	var dname: String = str(spec.get("name", wid.to_upper()))
	if wid == "m4a1" and bool(entry.get("silenced", false)):
		dname += " [SIL]"
	if str(spec.get("kind")) == "melee":
		hud.call("set_weapon_hud", dname, "KNIFE", "[LMB] Slash  [RMB] Stab  [4] Hands", true)
		hud.call("set_scoped", false)
		return
	var ammo: int = int(entry.get("ammo", 0))
	var res: int = int(entry.get("reserve", 0))
	var ammo_str: String = "RELOAD" if (_reload_t > 0.0 or _m3_reload_phase > 0) else ("%d | %d" % [ammo, res])
	if _silencer_t > 0.0:
		ammo_str = "SILENCER"
	var hint: String = "[LMB] Fire  [R] Reload  [G] Drop  [4] Hands"
	if wid == "m4a1":
		hint = "[LMB] Fire  [RMB] Silencer  [R] Reload  [G] Drop"
	elif wid == "awp":
		hint = "[LMB] Fire  [RMB] Zoom x%d  [R] Reload" % (_awp_zoom if _awp_zoom > 0 else 1)
	hud.call("set_weapon_hud", dname, ammo_str, hint, true)
	var is_awp_scope: bool = _awp_zoom > 0 and wid == "awp" and _reload_t <= 0.0 and _draw_lock <= 0.0
	hud.call("set_scoped", is_awp_scope)
	if viewmodel != null:
		viewmodel.call("set_suppressed", is_awp_scope)


func handle_input(event: InputEvent) -> void:
	if _ui_blocks_input():
		_trigger_down = false
		return

	# While seated in a vehicle, handle one-tap [I] engine start/stop cleanly and never eat other driving/radio/camera inputs.
	if _is_seated():
		_trigger_down = false
		if active_slot != 0:
			select_slot(0)
		_handle_seated_ignition(event)
		return

	if event is InputEventKey:
		var ke_mod: InputEventKey = event as InputEventKey
		if ke_mod.ctrl_pressed or ke_mod.alt_pressed or ke_mod.meta_pressed:
			return

	# Allow BOTH [E] and [F] to equip dropped CS weapons directly (ready to shoot!).
	if _refresh_player() and _interactor.held == null:
		var tg: Variant = _interactor.get("target")
		if is_instance_valid(tg) and tg is RigidBody3D and (tg as Node).has_meta(&"cs_weapon_id"):
			var f_shift: bool = (event is InputEventKey) and (event as InputEventKey).shift_pressed
			if not f_shift:
				var pick_act: StringName = StringName(str(_interactor.get("action_pick_up")))
				var is_pick_f: bool = (pick_act != &"" and event.is_action_pressed(pick_act, false))
				if not is_pick_f and event is InputEventKey:
					var fke: InputEventKey = event as InputEventKey
					is_pick_f = fke.pressed and not fke.echo and (fke.keycode == KEY_F or fke.physical_keycode == KEY_F)
				if is_pick_f and mod_root != null and mod_root.has_method("equip_world_weapon"):
					mod_root.call("equip_world_weapon", tg as RigidBody3D)
					get_viewport().set_input_as_handled()
					return

	if event is InputEventKey:
		var ke: InputEventKey = event as InputEventKey
		if ke.pressed and not ke.echo:
			var slot_key: int = _match_slot_key(event, ke)
			if slot_key >= 1 and slot_key <= 3:
				if arsenal.get(slot_key) != null:
					if active_slot == slot_key and _tld_slot_has_item(slot_key):
						select_slot(0, false)
						_select_vanilla_slot(slot_key - 1)
						get_viewport().set_input_as_handled()
						return
					select_slot(slot_key)
					get_viewport().set_input_as_handled()
					return
				elif active_slot != 0:
					select_slot(0, false)
					_select_vanilla_slot(slot_key - 1)
					get_viewport().set_input_as_handled()
					return
			if slot_key == 4 and active_slot >= 1 and active_slot <= 3:
				select_slot(0, false)
				_select_vanilla_slot(3)
				get_viewport().set_input_as_handled()
				return
			if not ke.shift_pressed and (ke.keycode == KEY_Q or ke.physical_keycode == KEY_Q) and active_slot >= 1 and active_slot <= 3:
				var target: int = prev_slot if (prev_slot >= 1 and prev_slot <= 3 and arsenal.get(prev_slot) != null and prev_slot != active_slot) else 4
				select_slot(target)
				get_viewport().set_input_as_handled()
				return
			if not ke.shift_pressed and active_slot >= 1 and active_slot <= 3:
				var is_drop: bool = InputMap.has_action(&"tld_grab") and event.is_action_pressed(&"tld_grab", false)
				if not is_drop and (ke.keycode == KEY_G or ke.physical_keycode == KEY_G):
					is_drop = true
				if is_drop:
					drop_active_weapon()
					get_viewport().set_input_as_handled()
					return

	var entry: Dictionary = _active_entry()
	if entry.is_empty():
		return
	var wid: String = str(entry.get("id", ""))
	var spec: Dictionary = Catalog.by_id(wid)

	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			_trigger_down = mb.pressed
			if mb.pressed and _m3_reload_phase > 0 and int(entry.get("ammo", 0)) > 0:
				# CS 1.6 shotgun shell reload can be cancelled with LMB to shoot!
				_m3_reload_phase = 0
				_reload_t = 0.0
				_update_hud()
			if mb.pressed and _can_fire_now():
				_try_attack(entry, spec)
			get_viewport().set_input_as_handled()
			return
		if mb.button_index == MOUSE_BUTTON_RIGHT:
			var uses_rmb: bool = (wid == "m4a1" or wid == "awp" or str(spec.get("kind")) == "melee")
			if uses_rmb:
				if mb.pressed:
					if wid == "m4a1":
						toggle_m4a1_silencer()
					elif wid == "awp":
						cycle_awp_zoom()
					elif str(spec.get("kind")) == "melee":
						if _can_fire_now():
							_swing_knife(spec, true)
				get_viewport().set_input_as_handled()
				return
		if mb.pressed and not mb.ctrl_pressed and not _is_seated() and not _is_third_person() and not _target_takes_wheel() and not Input.is_action_pressed(&"crouch") and not Input.is_action_pressed(&"head_move") and (mb.button_index == MOUSE_BUTTON_WHEEL_UP or mb.button_index == MOUSE_BUTTON_WHEEL_DOWN):
			_cycle_slot(1 if mb.button_index == MOUSE_BUTTON_WHEEL_DOWN else -1)
			get_viewport().set_input_as_handled()
			return

	if str(spec.get("kind")) == "gun":
		if event is InputEventKey:
			var rke_mod: InputEventKey = event as InputEventKey
			if rke_mod.shift_pressed or rke_mod.ctrl_pressed or rke_mod.alt_pressed or rke_mod.meta_pressed:
				return
		var is_reload: bool = event.is_action_pressed(&"tld_reload", false)
		if not is_reload and event is InputEventKey:
			var rke: InputEventKey = event as InputEventKey
			is_reload = rke.pressed and not rke.echo and (rke.keycode == KEY_R or rke.physical_keycode == KEY_R)
		if is_reload:
			_start_reload(entry, spec)
			get_viewport().set_input_as_handled()


func _handle_seated_ignition(event: InputEvent) -> void:
	if not InputMap.has_action(&"vehicle_ignition") or not event.is_action(&"vehicle_ignition") or event.is_echo():
		return
	if event is InputEventKey:
		var ke: InputEventKey = event as InputEventKey
		if ke.ctrl_pressed or ke.alt_pressed or ke.meta_pressed:
			return
	if not _refresh_player():
		return
	var seat_v: Variant = _player.get("seat")
	if not is_instance_valid(seat_v) or not (seat_v is Node):
		return
	var veh_v: Variant = (seat_v as Node).get("vehicle")
	if not is_instance_valid(veh_v) or not (veh_v is Node):
		return
	var veh: Node = veh_v as Node
	if not veh.has_method("turn_key") or not veh.has_method("seat_of"):
		return
	if int(veh.call("seat_of", _player)) != 0:
		return
	if str(veh.get("vclass")) == "trailer":
		return
	if event.is_pressed():
		var running: bool = bool(veh.get("engine_on")) or bool(veh.get("starter"))
		if not running and veh.has_method("has_battery") and not bool(veh.call("has_battery")):
			if hud != null:
				hud.call("show_toast", "Нет аккумулятора!")
		else:
			if veh.has_method("_car_do"):
				veh.call("_car_do", "key")
			else:
				veh.call("turn_key")
			if not running:
				var no_fuel: bool = false
				if veh.has_method("can_run"):
					no_fuel = not bool(veh.call("can_run"))
				elif veh.has_method("_can_run"):
					no_fuel = not bool(veh.call("_can_run"))
				if no_fuel and hud != null:
					hud.call("show_toast", "Нет топлива в баке!")
	get_viewport().set_input_as_handled()


static func gunshot_scare_radius(wid: String, silenced: bool) -> float:
	if silenced:
		return 18.0
	match wid:
		"awp", "m3":
			return 105.0
		"deagle", "ak47", "m4a1":
			return 80.0
		"mp5":
			return 65.0
		_:
			return 75.0


static func scare_wildlife(world: Node, origin: Vector3, radius: float, crows_only: bool = false) -> Dictionary:
	var counts: Dictionary = {"crows": 0, "rabbits": 0, "ratbugs": 0, "wasps": 0}
	if world == null or not is_instance_valid(world) or not world.is_inside_tree():
		return counts
	var tree: SceneTree = world.get_tree()
	if tree == null:
		return counts

	# 1. Crows (StartHouse/Crows + DesertCrows sites & carrion)
	var crow_nodes: Array[Node] = []
	var seen_cn: Dictionary = {}
	var sh_crows: Node = world.get_node_or_null(^"StartHouse/Crows")
	if sh_crows != null:
		seen_cn[sh_crows.get_instance_id()] = true
		crow_nodes.append(sh_crows)
	var house_v: Variant = world.get("house")
	if is_instance_valid(house_v) and house_v is Node:
		var hc: Node = (house_v as Node).get_node_or_null(^"Crows")
		if hc != null and not seen_cn.has(hc.get_instance_id()):
			seen_cn[hc.get_instance_id()] = true
			crow_nodes.append(hc)
	var dcrows: Node = world.get_node_or_null(^"DesertCrows")
	if dcrows != null:
		for ch: Node in dcrows.get_children():
			var cr: Node = ch.get_node_or_null(^"Crows")
			if cr != null and not seen_cn.has(cr.get_instance_id()):
				seen_cn[cr.get_instance_id()] = true
				crow_nodes.append(cr)

	for cn: Node in crow_nodes:
		if not is_instance_valid(cn) or not (cn is Node3D) or not cn.has_method("_scatter"):
			continue
		var groups_v: Variant = cn.get("_groups")
		if not (groups_v is Array):
			continue
		var local_orig: Vector3 = (cn as Node3D).to_local(origin)
		for g_v: Variant in (groups_v as Array).duplicate():
			if not (g_v is Object):
				continue
			var g: Object = g_v as Object
			var st: int = int(g.get("st"))
			var crows_arr_v: Variant = g.get("crows")
			var crows_arr: Array = crows_arr_v as Array if crows_arr_v is Array else []
			if st == 2: # St.GROUND
				var close: bool = false
				for c_v: Variant in crows_arr:
					if c_v is Object:
						var cnode: Variant = (c_v as Object).get("node")
						if is_instance_valid(cnode) and cnode is Node3D:
							if (cnode as Node3D).position.distance_to(local_orig) <= radius:
								close = true
								break
				if close:
					cn.call("_scatter", g, local_orig)
					counts["crows"] = int(counts["crows"]) + crows_arr.size()
			elif st == 1: # St.DESCEND
				var gpos_d: Vector3 = g.get("pos") as Vector3
				if gpos_d.distance_to(local_orig) <= radius:
					cn.call("_scatter", g, local_orig)
					counts["crows"] = int(counts["crows"]) + crows_arr.size()
			elif st == 0: # St.FLY
				var gpos_f: Vector3 = g.get("pos") as Vector3
				if gpos_f.distance_to(local_orig) <= radius * 0.8:
					var away_f: Vector3 = gpos_f - local_orig
					away_f.y = 0.0
					if away_f.length_squared() < 0.01:
						away_f = Vector3(randf_range(-1.0, 1.0), 0.0, randf_range(-1.0, 1.0))
					var new_t: Vector3 = gpos_f + away_f.normalized() * randf_range(40.0, 75.0)
					new_t.y = maxf(gpos_f.y + randf_range(6.0, 16.0), 16.0)
					g.set("target", new_t)
					if cn.has_method("_caw") and not crows_arr.is_empty():
						cn.call("_caw", crows_arr[0])
					counts["crows"] = int(counts["crows"]) + crows_arr.size()

	if crows_only:
		return counts

	# 2. Rabbits (tld_rabbit.gd: Do.DEAD=5, Do.FLEE=6, Do.DOWN=7)
	for r_n: Node in tree.get_nodes_in_group(&"tld_rabbit"):
		if not is_instance_valid(r_n) or not (r_n is Node3D) or bool(r_n.get("_remote")):
			continue
		var r_do: int = int(r_n.get("doing"))
		if r_do == 5 or r_do == 7:
			continue
		var r3: Node3D = r_n as Node3D
		if r3.global_position.distance_to(origin) <= radius:
			var away_r: Vector3 = r3.global_position - origin
			away_r.y = 0.0
			if away_r.length_squared() < 0.01:
				away_r = Vector3(randf_range(-1.0, 1.0), 0.0, randf_range(-1.0, 1.0))
			away_r = away_r.normalized().rotated(Vector3.UP, randf_range(-0.35, 0.35))
			r3.set("_goal", r3.global_position + away_r * 45.0)
			r3.set("_target", null)
			r3.set("_calm", 10.0)
			if r3.has_method("_do"):
				r3.call("_do", 6, randf_range(6.0, 9.0))
			counts["rabbits"] = int(counts["rabbits"]) + 1

	# 3. Ratbugs (tld_ratbug.gd: Do.FLEE=5, Do.DEAD=9)
	for rb_n: Node in tree.get_nodes_in_group(&"tld_ratbug"):
		if not is_instance_valid(rb_n) or not (rb_n is Node3D) or bool(rb_n.get("_remote")):
			continue
		if int(rb_n.get("doing")) == 9:
			continue
		var rb3: Node3D = rb_n as Node3D
		if rb3.global_position.distance_to(origin) <= radius and rb3.has_method("_flee_from"):
			rb3.call("_flee_from", origin)
			counts["ratbugs"] = int(counts["ratbugs"]) + 1

	# 4. Wasps (tld_wasp.gd: State.INSIDE=4, State.DEAD=5, State.FLEE=10)
	var wasp_r: float = radius * 0.45
	for w_n: Node in tree.get_nodes_in_group(&"tld_wasp"):
		if not is_instance_valid(w_n) or not (w_n is Node3D) or bool(w_n.get("remote")):
			continue
		var w_st: int = int(w_n.get("state"))
		if w_st == 4 or w_st == 5:
			continue
		var w3: Node3D = w_n as Node3D
		if w3.global_position.distance_to(origin) <= wasp_r and w3.has_method("_set_state"):
			w3.set("_flee_from", origin)
			w3.call("_set_state", 10)
			counts["wasps"] = int(counts["wasps"]) + 1

	return counts


func _can_fire_now() -> bool:
	return _fire_cd <= 0.0 and _draw_lock <= 0.0 and _reload_t <= 0.0 and _silencer_t <= 0.0 and _m3_reload_phase == 0


func _cycle_slot(dir: int) -> void:
	var order: Array[int] = []
	for s in [1, 2, 3]:
		if arsenal.get(s) != null:
			order.append(s)
	order.append(4)
	if order.size() <= 1:
		return
	var cur: int = 4 if active_slot == 0 else active_slot
	var idx: int = order.find(cur)
	if idx < 0:
		idx = 0
	select_slot(order[(idx + dir + order.size()) % order.size()])


func _process(dt: float) -> void:
	if get_tree().paused:
		_trigger_down = false
		return
	if _fire_cd > 0.0:
		_fire_cd = maxf(0.0, _fire_cd - dt)
		# Classic CS 1.6 AWP post-shot re-zoom right after bolt cycle completes
		if _fire_cd <= 0.0 and _awp_rezoom > 0 and str(_active_entry().get("id", "")) == "awp":
			_awp_zoom = _awp_rezoom
			_awp_rezoom = 0
			_apply_awp_fov()
			_update_hud()
	if _draw_lock > 0.0:
		_draw_lock = maxf(0.0, _draw_lock - dt)

	# Decay burst counter & smooth CS recoil recovery
	if _recoil_decay_t > 0.0:
		_recoil_decay_t = maxf(0.0, _recoil_decay_t - dt)
		if _recoil_decay_t <= 0.0:
			_shots_fired = maxi(0, _shots_fired - 1)
			if _shots_fired > 0:
				_recoil_decay_t = 0.075
	_punch_pitch = move_toward(_punch_pitch, 0.0, dt * 6.0)
	_punch_yaw = move_toward(_punch_yaw, 0.0, dt * 5.0)

	# Safety catch: if a dropped CS weapon ever lands in vanilla Interactor.held, equip it cleanly.
	if _refresh_player() and is_instance_valid(_interactor.held) and _interactor.held.has_meta(&"cs_weapon_id"):
		var w_held: RigidBody3D = _interactor.held
		_interactor.drop()
		if _world != null and is_instance_valid(_world):
			var tld_h: Node = _world.get_node_or_null(^"Hud")
			if tld_h != null:
				var hsv: Variant = tld_h.get("slots")
				if hsv is Array:
					var hsa: Array = hsv as Array
					for si in hsa.size():
						if hsa[si] == w_held:
							hsa[si] = null
		if mod_root != null and mod_root.has_method("equip_world_weapon"):
			mod_root.call("equip_world_weapon", w_held)
		return

	var entry: Dictionary = _active_entry()
	if entry.is_empty():
		return
	if _is_seated():
		# Auto-holster CS weapon when entering a vehicle seat so car/radio controls work cleanly
		select_slot(0)
		return
	if _refresh_player() and _interactor.held != null:
		# Player picked up a vanilla TLD item — auto-holster CS weapon gracefully
		select_slot(0)
		return
	var wid: String = str(entry.get("id", ""))
	var spec: Dictionary = Catalog.by_id(wid)

	if _player != null and is_instance_valid(_player) and viewmodel != null:
		var vel_v: Variant = _player.get("velocity")
		var spd: float = (vel_v as Vector3).length() if vel_v is Vector3 else 0.0
		viewmodel.call("set_walk_speed", spd, dt)
		var is_tp: bool = false
		var rig: Node = _player.find_child("CameraRig", true, false)
		if rig != null and rig.has_method("is_third_person_view"):
			is_tp = bool(rig.call("is_third_person_view"))
		var is_awp_scope: bool = _awp_zoom > 0 and wid == "awp" and _reload_t <= 0.0 and _draw_lock <= 0.0
		viewmodel.call("set_suppressed", is_tp or is_awp_scope)

	if _silencer_t > 0.0:
		_silencer_t = maxf(0.0, _silencer_t - dt)
		if _silencer_t <= 0.0:
			entry["silenced"] = _pending_silenced
			_update_hud()
			_notify_net_weapon_state()

	# Throttled aim_pitch broadcast (~15 Hz) when online
	if _is_mp_online():
		_net_pitch_t -= dt
		if _net_pitch_t <= 0.0:
			_net_pitch_t = 0.066
			var cur_p: float = _current_aim_pitch()
			if absf(cur_p - _last_sent_pitch) > 0.015:
				_last_sent_pitch = cur_p
				var cn_p: Node = _cs_net()
				if cn_p != null:
					cn_p.call("notify_local_aim_pitch", cur_p)

	if _m3_reload_phase > 0:
		_reload_t = maxf(0.0, _reload_t - dt)
		if _reload_t <= 0.0:
			_advance_m3_reload(entry, spec)
	elif _reload_t > 0.0:
		_reload_t = maxf(0.0, _reload_t - dt)
		if _reload_t <= 0.0:
			_finish_reload(entry, spec)

	if _trigger_down and _ui_blocks_input():
		_trigger_down = false
	if _trigger_down and bool(spec.get("auto", false)) and _can_fire_now() and _mouse_captured():
		_try_attack(entry, spec)


func _try_attack(entry: Dictionary, spec: Dictionary) -> void:
	if str(spec.get("kind")) == "melee":
		_swing_knife(spec, false)
	else:
		_fire_gun(entry, spec)


func _fire_gun(entry: Dictionary, spec: Dictionary) -> void:
	var wid: String = str(spec.get("id", ""))
	var ammo: int = int(entry.get("ammo", 0))
	if ammo <= 0:
		_play_2d(str(spec.get("dry_wav", "")), -2.5)
		_fire_cd = 0.25
		if int(entry.get("reserve", 0)) > 0:
			_start_reload(entry, spec)
		return

	var sil: bool = wid == "m4a1" and bool(entry.get("silenced", false))
	var was_scoped: bool = (wid == "awp" and _awp_zoom > 0)
	var live_spread: float = compute_live_spread(spec, was_scoped)

	entry["ammo"] = ammo - 1
	_fire_cd = float(spec.get("rate", 0.10))
	_shots_fired = mini(14, _shots_fired + 1)
	_recoil_decay_t = 0.24

	# Authentic CS 1.6 viewmodel shoot sequence
	if viewmodel != null:
		_shoot_idx = (_shoot_idx + 1) % 3
		if wid == "deagle" and ammo - 1 == 0:
			viewmodel.call("play_seq", ["shoot_empty", "shoot1"], true, sil, false)
		elif sil:
			viewmodel.call("play_seq", ["shoot%d" % (_shoot_idx + 1), "shoot1"], true, true, false)
		elif wid == "m4a1":
			viewmodel.call("play_seq", ["shoot%d_unsil" % (_shoot_idx + 1), "shoot1_unsil"], true, false, false)
		else:
			viewmodel.call("play_seq", ["shoot%d" % (_shoot_idx + 1), "shoot1"], true, false, false)
		if not sil and not was_scoped:
			viewmodel.call("trigger_muzzle_flash")

	# Authentic CS 1.6 gunshot WAV
	if sil:
		_play_2d(str(spec.get("shot_sil_wav", "m4a1-1.wav")), 0.0)
	else:
		var wavs: Array = spec.get("shot_wavs", [spec.get("shot_wav", "")]) as Array
		_play_2d(str(wavs[_rng.randi() % wavs.size()]), 1.0)

	# AWP auto-unscopes during bolt cycle & queues re-zoom!
	if was_scoped:
		_awp_rezoom = _awp_zoom
		_awp_zoom = 0
		_apply_awp_fov()

	if hud != null:
		hud.call("add_crosshair_bloom", clampf(live_spread * 190.0, 4.0, 16.0))
	_update_hud()

	var cam: Camera3D = get_viewport().get_camera_3d()
	if cam == null or not _refresh_player():
		return

	# Authentic CS 1.6 recoil kick (pitch climb + lateral spray drift after bullet 3)
	var rp: float = float(spec.get("recoil_pitch", 1.8)) * (0.012 + _shots_fired * 0.0022)
	var ry: float = float(spec.get("recoil_yaw", 0.4)) * (_rng.randf_range(-1.0, 1.0) * (0.004 if _shots_fired < 3 else 0.012))
	var pitch_v: Variant = _player.get("pitch")
	if pitch_v is float or pitch_v is int:
		_player.set("pitch", clampf(float(pitch_v) + rp, -1.48, 1.48))
	var rot_y: float = _player.rotation.y + ry
	_player.rotation.y = rot_y

	var dmg: float = float(spec.get("damage_sil", spec.get("damage", 32.0))) if sil else float(spec.get("damage", 32.0))
	var pellets: int = int(spec.get("pellets", 1))
	var max_range: float = float(spec.get("range", 250.0))
	var from: Vector3 = cam.global_position
	var fwd: Vector3 = -cam.global_basis.z
	var mp_online: bool = _is_mp_online()
	var mp_host: bool = _is_mp_host()
	var hit_positions_w: Array = []
	var hit_normals_w: Array = []
	var any_flesh_w: bool = false
	var scare_r: float = gunshot_scare_radius(wid, sil)
	if _world != null:
		scare_wildlife(_world, from, scare_r, mp_online and not mp_host)

	if mp_online and not mp_host:
		# Client predicts visual tracer locally; Host performs authoritative raycast, damage & broadcast!
		var cn_f: Node = _cs_net()
		if cn_f != null and _world != null:
			cn_f.call("request_fire", wid, FloatingOrigin.to_world_of(_world, from), fwd, sil, was_scoped)
		_spawn_tracer(from + cam.global_basis.x * 0.12 - cam.global_basis.y * 0.08 - fwd * 0.2, from + fwd * minf(max_range, 120.0))
	else:
		var exclude: Array[RID] = []
		if _player is CollisionObject3D:
			exclude.append((_player as CollisionObject3D).get_rid())
		var scene: Node = get_tree().current_scene
		var glass: Node = scene.get_node_or_null(^"Glass") if scene != null else null
		var space: PhysicsDirectSpaceState3D = _player.get_world_3d().direct_space_state

		for p in pellets:
			var dir: Vector3 = (fwd + cam.global_basis.x * _rng.randf_range(-live_spread, live_spread) + cam.global_basis.y * _rng.randf_range(-live_spread, live_spread)).normalized()
			var res: Dictionary = _trace_bullet_ray(space, from, dir, max_range, exclude, dmg, glass)
			var end_pt: Vector3 = res.get("end", from + dir * minf(max_range, 120.0)) as Vector3
			var hnorm: Vector3 = res.get("normal", -dir) as Vector3
			if bool(res.get("flesh", false)):
				any_flesh_w = true
			if _world != null:
				if p == 0 and end_pt.distance_to(from) > 15.0 and end_pt.distance_to(from) < max_range - 1.0:
					scare_wildlife(_world, end_pt, scare_r * 0.55, false)
				hit_positions_w.append(FloatingOrigin.to_world_of(_world, end_pt))
				hit_normals_w.append(hnorm)
			_spawn_tracer(from + cam.global_basis.x * 0.12 - cam.global_basis.y * 0.08 - fwd * 0.2, end_pt)

		if mp_online and mp_host and _world != null:
			var cn_h: Node = _cs_net()
			if cn_h != null:
				var wav_b: String = str(spec.get("shot_sil_wav", "m4a1-1.wav")) if sil else str((spec.get("shot_wavs", [spec.get("shot_wav", "")]) as Array)[0])
				var muzzle_w: Vector3 = FloatingOrigin.to_world_of(_world, from + cam.global_basis.x * 0.12 - cam.global_basis.y * 0.08 + fwd * 0.5)
				cn_h.call("host_broadcast_shot", 1, wid, sil, muzzle_w, hit_positions_w, hit_normals_w, any_flesh_w, wav_b)

	if ammo - 1 <= 0 and int(entry.get("reserve", 0)) > 0 and not bool(spec.get("shell_reload", false)):
		_start_reload(entry, spec)


func _swing_knife(spec: Dictionary, heavy: bool) -> void:
	_fire_cd = float(spec.get("stab_rate", 1.10)) if heavy else float(spec.get("rate", 0.40))
	var cam: Camera3D = get_viewport().get_camera_3d()
	if cam == null or not _refresh_player():
		return
	var reach: float = float(spec.get("stab_range", 1.7)) if heavy else float(spec.get("range", 2.1))
	var from: Vector3 = cam.global_position
	var dir: Vector3 = -cam.global_basis.z
	if _is_mp_online() and not _is_mp_host():
		var cn_k: Node = _cs_net()
		if cn_k != null and _world != null:
			cn_k.call("request_knife", heavy, FloatingOrigin.to_world_of(_world, from), dir)
		if viewmodel != null:
			if heavy:
				viewmodel.call("play_seq", ["stab_miss"], true, false, false)
			else:
				_knife_idx = (_knife_idx + 1) % 2
				viewmodel.call("play_seq", ["midslash%d" % (_knife_idx + 1), "slash1"], true, false, false)
		var k_slashes: Array = spec.get("shot_wavs", ["knife_slash1.wav"]) as Array
		_play_2d(str(k_slashes[_rng.randi() % k_slashes.size()]), -1.0)
		return
	var q: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
		from,
		from + dir * reach,
		Layers.WORLD | Layers.PROPS | Layers.VEHICLES | Layers.CHARACTERS | Layers.TRIGGERS
	)
	var exclude: Array[RID] = []
	if _player is CollisionObject3D:
		exclude.append((_player as CollisionObject3D).get_rid())
	q.exclude = exclude
	var hit: Dictionary = _player.get_world_3d().direct_space_state.intersect_ray(q)
	if viewmodel != null:
		if heavy:
			viewmodel.call("play_seq", ["stab" if not hit.is_empty() else "stab_miss"], true, false, false)
		else:
			_knife_idx = (_knife_idx + 1) % 2
			viewmodel.call("play_seq", ["midslash%d" % (_knife_idx + 1), "slash1"], true, false, false)
	if _is_mp_online() and _is_mp_host() and _world != null:
		var cn_kh: Node = _cs_net()
		if cn_kh != null:
			cn_kh.call("request_knife", heavy, FloatingOrigin.to_world_of(_world, from), dir)
	if hit.is_empty():
		var slashes: Array = spec.get("shot_wavs", ["knife_slash1.wav"]) as Array
		_play_2d(str(slashes[_rng.randi() % slashes.size()]), -1.0)
		return
	var dmg: float = float(spec.get("stab_damage", 65.0)) if heavy else float(spec.get("damage", 20.0))
	var k_scene: Node = get_tree().current_scene
	var k_glass: Node = k_scene.get_node_or_null(^"Glass") if k_scene != null else null
	if k_glass != null and k_glass.has_method("strike"):
		k_glass.call("strike", from, hit.position as Vector3, 1.2 if heavy else 0.7)
	var flesh: bool = _apply_hit(hit.collider as Node, hit.position as Vector3, hit.normal as Vector3, dir, dmg, true)
	if flesh:
		if heavy:
			_play_2d(str(spec.get("stab_wav", "knife_stab.wav")), 0.5)
		else:
			var hits: Array = spec.get("hit_wavs", ["knife_hit1.wav"]) as Array
			_play_2d(str(hits[_rng.randi() % hits.size()]), 0.5)
	else:
		_play_2d(str(spec.get("wall_wav", "knife_hitwall1.wav")), 0.0)


func _trace_bullet_ray(
	space: PhysicsDirectSpaceState3D,
	from: Vector3,
	dir: Vector3,
	max_range: float,
	exclude: Array[RID],
	dmg: float,
	glass: Node
) -> Dictionary:
	var start: Vector3 = from
	var ex: Array[RID] = exclude.duplicate()
	var end_pt: Vector3 = from + dir * minf(max_range, 120.0)
	var hnorm: Vector3 = -dir
	var any_flesh: bool = false
	for _hop in 4:
		var q: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
			start,
			from + dir * max_range,
			Layers.WORLD | Layers.PROPS | Layers.VEHICLES | Layers.CHARACTERS | Layers.TRIGGERS
		)
		q.collide_with_areas = true
		q.exclude = ex
		var hit: Dictionary = space.intersect_ray(q)
		if hit.is_empty():
			break
		var o: Node = hit.collider as Node
		var at: Vector3 = hit.position as Vector3
		var norm: Vector3 = hit.normal as Vector3
		if o is Area3D and not _has_damageable_ancestor(o):
			ex.append((o as CollisionObject3D).get_rid())
			start = at + dir * 0.02
			continue
		end_pt = at
		hnorm = norm
		var through: bool = o != null and (o.is_in_group(&"Glass") or o.is_in_group(&"Plant") or o.is_in_group(&"Cobweb"))
		if o != null:
			var is_fl: bool = _apply_hit(o, at, norm, dir, dmg, false)
			any_flesh = any_flesh or is_fl
		if not through:
			break
		if o is CollisionObject3D:
			ex.append((o as CollisionObject3D).get_rid())
		start = at + dir * 0.02
		end_pt = from + dir * minf(max_range, 120.0)
	if glass != null and is_instance_valid(glass) and glass.has_method("strike"):
		glass.call("strike", from, end_pt, clampf(dmg / 25.0, 1.0, 2.0))
	return {"end": end_pt, "normal": hnorm, "flesh": any_flesh}


func _has_damageable_ancestor(n: Node) -> bool:
	var cur: Node = n
	var root_n: Node = get_tree().root if is_inside_tree() else null
	while cur != null and cur != root_n:
		if cur.has_method("hurt") or cur.has_method("shot"):
			return true
		cur = cur.get_parent()
	return false


func _find_rigid_body(col: Node) -> RigidBody3D:
	var cur: Node = col
	var scene_n: Node = get_tree().current_scene if is_inside_tree() else null
	var root_n: Node = get_tree().root if is_inside_tree() else null
	while cur != null and cur != scene_n and cur != root_n:
		if cur is RigidBody3D:
			return cur as RigidBody3D
		cur = cur.get_parent()
	return null


static func is_fragile_glass(rb: RigidBody3D) -> bool:
	if rb == null or not is_instance_valid(rb):
		return false
	if (
		rb.freeze
		or rb.has_meta(&"smashed")
		or rb.has_meta(&"cs_protected")
		or rb.has_meta(&"carried_by")
		or rb.has_meta(&"grabbed_by")
		or rb.has_meta(&"locked_for_sale")
		or rb.has_meta(&"cs_weapon_id")
	):
		return false
	var hay: String = str(rb.name).to_lower()
	if rb.has_meta(&"tld_item_scene"):
		hay += " " + str(rb.get_meta(&"tld_item_scene")).to_lower()
	for ch: Node in rb.get_children():
		if ch.scene_file_path != "":
			hay += " " + ch.scene_file_path.to_lower()
	if hay.contains("beer") or hay.contains("pohar") or hay.contains("kocsog"):
		return true
	return rb.find_child("Uveg", true, false) != null


func shatter_fragile_body(rb: RigidBody3D, at: Vector3, dir: Vector3) -> void:
	if rb == null or not is_instance_valid(rb) or rb.has_meta(&"smashed"):
		return
	rb.set_meta(&"smashed", true)
	var hay: String = str(rb.name).to_lower()
	if rb.has_meta(&"tld_item_scene"):
		hay += " " + str(rb.get_meta(&"tld_item_scene")).to_lower()
	var is_clay: bool = hay.contains("kocsog")
	var tint: Color = Color(0.68, 0.44, 0.28, 1.0) if is_clay else (
		Color(0.82, 0.92, 0.96, 0.62) if hay.contains("pohar") else Color(0.18, 0.56, 0.16, 0.72)
	)
	var has_liquid: bool = false
	if rb.has_meta(&"liquid"):
		var lv: Variant = rb.get_meta(&"liquid")
		if lv is Dictionary and float((lv as Dictionary).get("amount", 0.0)) > 0.05:
			has_liquid = true
	var scene_3d: Node3D = get_tree().current_scene as Node3D
	if scene_3d == null and is_instance_valid(_world):
		scene_3d = _world
	if scene_3d != null:
		spawn_shatter_fx(scene_3d, at, dir, tint, is_clay, has_liquid)
		if _is_mp_online() and _is_mp_host():
			var cn_s: Node = _cs_net()
			if cn_s != null and cn_s.has_method("host_broadcast_shatter"):
				cn_s.call("host_broadcast_shatter", FloatingOrigin.to_world_of(scene_3d, at), dir, tint, is_clay, has_liquid)
	var net: Node = get_node_or_null("/root/Net")
	if _is_mp_online() and net != null and net.has_method("entity_of"):
		var ent: Node = net.call("entity_of", rb) as Node
		if ent != null:
			net.call("despawn", int(ent.get("net_id")))
			return
	rb.queue_free()


static func spawn_shatter_fx(world_3d: Node3D, at: Vector3, dir: Vector3, tint: Color, is_clay: bool, has_liquid: bool) -> void:
	if world_3d == null or not is_instance_valid(world_3d):
		return
	var holder: Node3D = Node3D.new()
	holder.name = "GlassShards_Bottle_%d" % (Time.get_ticks_usec() % 10000000)
	world_3d.add_child(holder)

	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.albedo_color = tint
	if not is_clay:
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.roughness = 0.12
	else:
		mat.roughness = 0.88
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.randomize()
	var n_dir: Vector3 = dir.normalized() if dir.length_squared() > 0.001 else Vector3.FORWARD

	for i in 7:
		var sh: RigidBody3D = RigidBody3D.new()
		sh.name = "Shard%02d" % i
		sh.mass = 0.04
		sh.collision_layer = Layers.PROPS
		sh.collision_mask = Layers.WORLD
		var mi: MeshInstance3D = MeshInstance3D.new()
		var bm: BoxMesh = BoxMesh.new()
		bm.size = Vector3(rng.randf_range(0.03, 0.07), rng.randf_range(0.006, 0.014), rng.randf_range(0.03, 0.08))
		mi.mesh = bm
		mi.material_override = mat
		sh.add_child(mi)
		var cs: CollisionShape3D = CollisionShape3D.new()
		var bx: BoxShape3D = BoxShape3D.new()
		bx.size = bm.size
		cs.shape = bx
		sh.add_child(cs)
		holder.add_child(sh)
		sh.global_position = at + Vector3(rng.randf_range(-0.06, 0.06), rng.randf_range(-0.04, 0.08), rng.randf_range(-0.06, 0.06))
		sh.rotation = Vector3(rng.randf_range(0.0, TAU), rng.randf_range(0.0, TAU), rng.randf_range(0.0, TAU))
		sh.linear_velocity = n_dir * rng.randf_range(1.4, 3.0) + Vector3(rng.randf_range(-1.8, 1.8), rng.randf_range(0.6, 2.2), rng.randf_range(-1.8, 1.8))
		sh.angular_velocity = Vector3(rng.randf_range(-8.0, 8.0), rng.randf_range(-8.0, 8.0), rng.randf_range(-8.0, 8.0))

	if has_liquid:
		var sp: CPUParticles3D = CPUParticles3D.new()
		sp.one_shot = true
		sp.explosiveness = 0.9
		sp.amount = 18
		sp.lifetime = 0.45
		sp.direction = n_dir + Vector3.UP * 0.4
		sp.spread = 55.0
		sp.initial_velocity_min = 1.5
		sp.initial_velocity_max = 3.5
		var pm: BoxMesh = BoxMesh.new()
		pm.size = Vector3(0.03, 0.03, 0.03)
		var pmat: StandardMaterial3D = StandardMaterial3D.new()
		pmat.albedo_color = Color(0.88, 0.72, 0.25, 0.85)
		pm.material = pmat
		sp.mesh = pm
		holder.add_child(sp)
		sp.global_position = at
		sp.emitting = true

	var snd_path: String = "res://Audio/glassbreak.ogg"
	if not ResourceLoader.exists(snd_path):
		snd_path = "res://assets/shared/sounds/collide08.ogg"
	if ResourceLoader.exists(snd_path):
		var strm: AudioStream = load(snd_path) as AudioStream
		if strm != null:
			var ap: AudioStreamPlayer3D = AudioStreamPlayer3D.new()
			ap.stream = strm
			ap.unit_size = 5.0
			ap.bus = &"Effects" if AudioServer.get_bus_index(&"Effects") >= 0 else &"Master"
			holder.add_child(ap)
			ap.global_position = at
			ap.play()

	var tree: SceneTree = world_3d.get_tree()
	if tree != null:
		tree.create_timer(25.0).timeout.connect(func() -> void:
			if is_instance_valid(holder):
				holder.queue_free())


func _apply_hit(col: Node, at: Vector3, normal: Vector3, dir: Vector3, dmg: float, is_melee: bool) -> bool:
	if col == null or not is_instance_valid(col):
		return false
	var scene_3d: Node3D = get_tree().current_scene as Node3D
	if scene_3d == null and is_instance_valid(_world):
		scene_3d = _world

	var wk: Node = col
	while wk != null and wk != get_tree().root and not wk.has_method("shot"):
		wk = wk.get_parent()
	if wk != null and wk != get_tree().root:
		var hits_val: float = maxf(0.8, dmg / 25.0)
		wk.call("shot", dir, at, hits_val)
		if scene_3d != null:
			HOLES.hurt_fx(scene_3d, HOLES.sound_for(wk), at, dir, minf(1.5, hits_val))
		return true

	var who: Node = col
	while who != null and who != get_tree().root and not who.has_method("hurt"):
		who = who.get_parent()
	if who != null and who != get_tree().root:
		who.call("hurt", maxf(1.0, dmg * 0.05), dir * (3.5 if is_melee else 2.8), 0.0)
		if scene_3d != null:
			HOLES.hurt_fx(scene_3d, HOLES.flesh_sound(), at, dir, 0.7)
		return true

	var rb: RigidBody3D = _find_rigid_body(col)
	if rb != null and rb.is_in_group(&"tld_breakable") and not rb.has_meta(&"smashed"):
		var br: Node = scene_3d.get_node_or_null(^"Breakables") if scene_3d != null else null
		if br != null and br.has_method("smash"):
			if not is_melee or dmg >= 40.0:
				br.call("smash", rb, dir * 2.8)
				return false
			var chits: int = int(rb.get_meta(&"cs_crate_hits", 0)) + 1
			rb.set_meta(&"cs_crate_hits", chits)
			if chits >= 2:
				br.call("smash", rb, dir * 2.2)
				return false

	if rb != null and is_fragile_glass(rb):
		shatter_fragile_body(rb, at, dir)
		return false

	if not is_melee and scene_3d != null and not col.is_in_group(&"Glass"):
		HOLES.mark(scene_3d, at, normal, dir, 0.5)
	if rb != null and not rb.freeze and rb.mass <= 150.0:
		rb.apply_impulse(dir * clampf(dmg * 0.14, 1.5, 16.0), at - rb.global_position)
	return false


func _spawn_tracer(from: Vector3, to: Vector3) -> void:
	if _world == null or not is_instance_valid(_world):
		return
	var len_m: float = from.distance_to(to)
	if len_m < 0.8:
		return
	var mi: MeshInstance3D = MeshInstance3D.new()
	var cyl: CylinderMesh = CylinderMesh.new()
	cyl.top_radius = 0.007
	cyl.bottom_radius = 0.007
	cyl.height = len_m
	mi.mesh = cyl
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.albedo_color = Color(1.0, 0.86, 0.42, 0.80)
	mat.emission_enabled = true
	mat.emission = Color(1.0, 0.78, 0.25)
	mat.emission_energy_multiplier = 3.2
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mi.material_override = mat
	_world.add_child(mi)
	var mid: Vector3 = (from + to) * 0.5
	var dir: Vector3 = (to - from).normalized()
	var up_ref: Vector3 = Vector3.UP if absf(dir.y) < 0.98 else Vector3.RIGHT
	var b: Basis = Basis.looking_at(dir, up_ref) * Basis(Vector3.RIGHT, PI * 0.5)
	mi.global_transform = Transform3D(b, mid)
	var tw: Tween = create_tween()
	tw.tween_property(mat, "albedo_color:a", 0.0, 0.055)
	tw.tween_callback(mi.queue_free)


func _start_reload(entry: Dictionary, spec: Dictionary) -> void:
	if _reload_t > 0.0 or _m3_reload_phase > 0 or _silencer_t > 0.0:
		return
	var mag: int = int(spec.get("mag", 0))
	if int(entry.get("ammo", 0)) >= mag or int(entry.get("reserve", 0)) <= 0:
		return
	_awp_zoom = 0
	_awp_rezoom = 0
	_restore_fov()

	if bool(spec.get("shell_reload", false)):
		_m3_reload_phase = 1
		_reload_t = 0.50
		if viewmodel != null:
			viewmodel.call("play_seq", ["start_reload"], true, false, true)
		_update_hud()
		return

	var wid: String = str(spec.get("id", ""))
	var sil: bool = wid == "m4a1" and bool(entry.get("silenced", false))
	_reload_t = float(spec.get("reload_time", 2.4))
	if viewmodel != null:
		var r_list: Array = ["reload" if sil else "reload_unsil", "reload"] if wid == "m4a1" else ["reload"]
		viewmodel.call("play_seq", r_list, true, sil, true)
	if _is_mp_online():
		var cn_r: Node = _cs_net()
		if cn_r != null:
			cn_r.call("request_reload", wid)
	_update_hud()


func _advance_m3_reload(entry: Dictionary, spec: Dictionary) -> void:
	var mag: int = int(spec.get("mag", 8))
	var ammo: int = int(entry.get("ammo", 0))
	var res: int = int(entry.get("reserve", 0))
	if _m3_reload_phase == 1 or _m3_reload_phase == 2:
		if _m3_reload_phase == 2 and res > 0 and ammo < mag:
			entry["ammo"] = ammo + 1
			entry["reserve"] = res - 1
			ammo += 1
			res -= 1
			if _is_mp_online():
				var cn_m3: Node = _cs_net()
				if cn_m3 != null:
					cn_m3.call("request_reload", str(spec.get("id", "m3")))
		if ammo < mag and res > 0:
			_m3_reload_phase = 2
			_reload_t = float(spec.get("reload_time", 0.43))
			if viewmodel != null:
				viewmodel.call("play_seq", ["insert"], true, false, true)
			_update_hud()
		else:
			_m3_reload_phase = 3
			_reload_t = 0.85
			if viewmodel != null:
				viewmodel.call("play_seq", ["after_reload"], true, false, true)
			_update_hud()
	else:
		_m3_reload_phase = 0
		_update_hud()


func _finish_reload(entry: Dictionary, spec: Dictionary) -> void:
	var mag: int = int(spec.get("mag", 0))
	var ammo: int = int(entry.get("ammo", 0))
	var res: int = int(entry.get("reserve", 0))
	var take: int = mini(maxi(0, mag - ammo), res)
	entry["ammo"] = ammo + take
	entry["reserve"] = res - take
	_update_hud()


func _play_2d(filename: String, db: float) -> void:
	var stream: AudioStream = Catalog.load_wav(filename)
	if stream == null:
		return
	var p: AudioStreamPlayer = AudioStreamPlayer.new()
	p.stream = stream
	p.volume_db = db
	p.bus = &"Effects" if AudioServer.get_bus_index(&"Effects") >= 0 else &"Master"
	add_child(p)
	p.finished.connect(p.queue_free)
	p.play()
