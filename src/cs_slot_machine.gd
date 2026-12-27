extends Node3D

const Catalog = preload("res://mods/cs_shop_mod/cs_weapon_catalog.gd")
const InteractBtnScript = preload("res://mods/cs_shop_mod/cs_interact_button.gd")

const WIN_PROBABILITY: float = 0.30
const STAKES: Array[int] = [25, 50, 100, 250, 500]
const SYMBOLS: Array[String] = ["7", "BAR", "*", "D", "C", "O"]
# Calibration offset so band 0 ("7") aligns squarely in the front glass window
const REEL_BAND_SHIFT: int = -1

var machine_id: String = "slot_0"
var _stake_idx: int = 1  # $50 default
var _spinning: bool = false
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()

var _reels: Array[Node3D] = []
var _lever: Node3D = null
var _status_label: Label3D
var _marquee_light: OmniLight3D


static func roll_outcome(rng: RandomNumberGenerator, bet: int) -> Dictionary:
	var is_win: bool = rng.randf() < WIN_PROBABILITY
	if is_win:
		var tier_r: float = rng.randf()
		var mult: int = 2
		var sym: String = "O"
		var jackpot: bool = false
		if tier_r < 0.55:
			mult = 2
			sym = "O"
		elif tier_r < 0.85:
			mult = 3
			sym = "D"
		elif tier_r < 0.97:
			mult = 5
			sym = "*"
		else:
			mult = 10
			sym = "7"
			jackpot = true
		return {
			"win": true,
			"jackpot": jackpot,
			"multiplier": mult,
			"payout": bet * mult,
			"reels": [sym, sym, sym],
		}
	var r0: String = SYMBOLS[rng.randi() % SYMBOLS.size()]
	var r1: String = SYMBOLS[rng.randi() % SYMBOLS.size()]
	var r2: String = SYMBOLS[rng.randi() % SYMBOLS.size()]
	if r0 == r1 and r1 == r2:
		r2 = SYMBOLS[(SYMBOLS.find(r2) + 1) % SYMBOLS.size()]
	return {
		"win": false,
		"jackpot": false,
		"multiplier": 0,
		"payout": 0,
		"reels": [r0, r1, r2],
	}


func _ready() -> void:
	_rng.randomize()
	add_to_group(&"cs_mod_structure")
	set_meta(&"cs_protected", true)
	_build_from_blender_glb()
	_build_interactions()


func _build_from_blender_glb() -> void:
	var cab: Node3D = Catalog.load_model_scene("cs_slot_machine.glb")
	if cab != null:
		cab.name = "SlotModel"
		add_child(cab)
		_reels.clear()
		for i in 3:
			var r: Node3D = cab.find_child("Reel%d" % i, true, false) as Node3D
			if r != null:
				_reels.append(r)
				_set_reel_symbol(i, "7")
		_lever = cab.find_child("LeverPivot", true, false) as Node3D

	# Compact status readout resting cleanly on the front console fascia (NO odds/percentages!)
	_status_label = Label3D.new()
	_status_label.text = "BET: $%d" % _current_stake()
	_status_label.font_size = 28
	_status_label.pixel_size = 0.0030
	_status_label.modulate = Color(1.0, 0.88, 0.35)
	_status_label.outline_size = 6
	_status_label.position = Vector3(0.0, 0.72, 0.42)
	add_child(_status_label)

	_marquee_light = OmniLight3D.new()
	_marquee_light.light_color = Color(1.0, 0.74, 0.28)
	_marquee_light.light_energy = 0.45
	_marquee_light.omni_range = 4.5
	_marquee_light.position = Vector3(0.0, 1.85, 0.65)
	add_child(_marquee_light)


func _build_interactions() -> void:
	# Main cabinet collision
	var sb: StaticBody3D = StaticBody3D.new()
	sb.name = "CabinetBody"
	sb.collision_layer = Layers.WORLD
	add_child(sb)
	var col: CollisionShape3D = CollisionShape3D.new()
	var sh: BoxShape3D = BoxShape3D.new()
	sh.size = Vector3(0.88, 1.92, 0.78)
	col.shape = sh
	col.position = Vector3(0.0, 0.96, 0.0)
	sb.add_child(col)

	# Green spin button (front-right of angled console)
	var spin_btn: StaticBody3D = StaticBody3D.new()
	spin_btn.name = "SpinButton"
	spin_btn.set_script(InteractBtnScript)
	spin_btn.collision_layer = Layers.INTERACT | Layers.WORLD
	spin_btn.position = Vector3(0.20, 0.96, 0.42)
	var sc: CollisionShape3D = CollisionShape3D.new()
	var ssh: BoxShape3D = BoxShape3D.new()
	ssh.size = Vector3(0.32, 0.28, 0.34)
	sc.shape = ssh
	spin_btn.add_child(sc)
	spin_btn.set("prompt_callable", Callable(self, "_spin_prompt"))
	spin_btn.set("action_callable", Callable(self, "_on_spin"))
	add_child(spin_btn)

	# Right-side lever also spins!
	var lever_btn: StaticBody3D = StaticBody3D.new()
	lever_btn.name = "LeverButton"
	lever_btn.set_script(InteractBtnScript)
	lever_btn.collision_layer = Layers.INTERACT
	lever_btn.position = Vector3(0.54, 1.32, 0.04)
	var lc: CollisionShape3D = CollisionShape3D.new()
	var lsh: BoxShape3D = BoxShape3D.new()
	lsh.size = Vector3(0.24, 0.65, 0.28)
	lc.shape = lsh
	lever_btn.add_child(lc)
	lever_btn.set("prompt_callable", Callable(self, "_spin_prompt"))
	lever_btn.set("action_callable", Callable(self, "_on_spin"))
	add_child(lever_btn)

	# Amber bet selector button (front-left of angled console)
	var bet_btn: StaticBody3D = StaticBody3D.new()
	bet_btn.name = "StakeButton"
	bet_btn.set_script(InteractBtnScript)
	bet_btn.collision_layer = Layers.INTERACT | Layers.WORLD
	bet_btn.position = Vector3(-0.21, 0.96, 0.42)
	var bc: CollisionShape3D = CollisionShape3D.new()
	var bsh: BoxShape3D = BoxShape3D.new()
	bsh.size = Vector3(0.30, 0.28, 0.34)
	bc.shape = bsh
	bet_btn.add_child(bc)
	bet_btn.set("prompt_callable", Callable(self, "_stake_prompt"))
	bet_btn.set("action_callable", Callable(self, "_on_change_stake"))
	add_child(bet_btn)


func _angle_for_symbol(sym: String) -> float:
	var idx: int = SYMBOLS.find(sym)
	if idx < 0:
		idx = 0
	return float(idx + REEL_BAND_SHIFT) * (TAU / 6.0)


func _set_reel_symbol(idx: int, sym: String) -> void:
	if idx < 0 or idx >= _reels.size():
		return
	var r: Node3D = _reels[idx]
	r.rotation.x = _angle_for_symbol(sym)


func _current_stake() -> int:
	return STAKES[_stake_idx]


func _next_stake() -> int:
	return STAKES[(_stake_idx + 1) % STAKES.size()]


func _spin_prompt() -> String:
	if _spinning:
		return "Spinning..."
	return "Spin ($%d)" % _current_stake()


func _stake_prompt() -> String:
	if _spinning:
		return "Spinning..."
	return "Change Bet ($%d -> $%d)" % [_current_stake(), _next_stake()]


func _on_change_stake(_controller: Node) -> void:
	if _spinning:
		return
	_stake_idx = (_stake_idx + 1) % STAKES.size()
	_status_label.text = "BET: $%d" % _current_stake()
	_status_label.modulate = Color(1.0, 0.88, 0.35)
	_play_3d("ui_click.wav", -3.0)


func is_spinning() -> bool:
	return _spinning


func _on_spin(_controller: Node) -> void:
	if _spinning:
		return
	var bet: int = _current_stake()
	var mod: Node = get_node_or_null("/root/CsShopMod")
	if mod != null:
		var cs_net: Node = mod.call("get_net") as Node if mod.has_method("get_net") else null
		if cs_net != null and bool(cs_net.call("is_online")):
			cs_net.call("request_slot_spin", machine_id, bet)
			return
	if mod == null or not bool(mod.call("spend_money", bet, "")):
		_status_label.text = "NEED $%d" % bet
		_status_label.modulate = Color(1.0, 0.35, 0.30)
		_play_3d("ui_error.wav", -2.0)
		if mod != null:
			mod.call("toast", "Need $%d to spin" % bet)
		return

	_spinning = true
	_status_label.text = "SPINNING..."
	_status_label.modulate = Color(1.0, 0.85, 0.25)
	_pull_lever()
	var outcome: Dictionary = roll_outcome(_rng, bet)
	_run_spin(outcome, false)


func play_synced_spin(target_reels: Array, payout: int, is_jackpot: bool, _bet: int, _is_my_spin: bool) -> void:
	_spinning = true
	_status_label.text = "SPINNING..."
	_status_label.modulate = Color(1.0, 0.85, 0.25)
	_pull_lever()
	var outcome: Dictionary = {
		"reels": target_reels,
		"payout": payout,
		"jackpot": is_jackpot,
	}
	_run_spin(outcome, true)


func _pull_lever() -> void:
	if _lever == null or not is_instance_valid(_lever):
		return
	var tw: Tween = create_tween()
	tw.tween_property(_lever, "rotation:x", 1.15, 0.22).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(_lever, "rotation:x", 0.0, 0.42).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _run_spin(outcome: Dictionary, is_synced_mp: bool = false) -> void:
	_play_3d("slot_spin.wav", 0.0)
	var final_reels: Array = outcome.get("reels", ["O", "D", "C"]) as Array
	var stops: Array[float] = [0.65, 1.05, 1.45]
	var elapsed: float = 0.0
	while elapsed < 1.48 and is_inside_tree():
		await get_tree().process_frame
		var dt: float = get_process_delta_time()
		elapsed += dt
		for i in _reels.size():
			var r: Node3D = _reels[i]
			if elapsed < stops[i]:
				r.rotation.x += dt * (14.0 + float(i) * 2.5)
			else:
				_set_reel_symbol(i, str(final_reels[i]))
	for i in _reels.size():
		_set_reel_symbol(i, str(final_reels[i]))

	var payout: int = int(outcome.get("payout", 0))
	var is_jackpot: bool = bool(outcome.get("jackpot", false))
	var mod: Node = get_node_or_null("/root/CsShopMod")
	if payout > 0:
		var label: String = "JACKPOT +$%d!" % payout if is_jackpot else "WIN +$%d!" % payout
		if not is_synced_mp and mod != null:
			mod.call("add_money", payout, label)
		_status_label.text = label
		_status_label.modulate = Color(0.32, 1.0, 0.42)
		_play_3d("slot_jackpot.wav" if is_jackpot else "slot_win.wav", 1.5)
		_flash_marquee()
	else:
		_status_label.text = "NO WIN"
		_status_label.modulate = Color(1.0, 0.38, 0.32)
		_play_3d("slot_lose.wav", 0.0)

	await get_tree().create_timer(0.8).timeout
	if not is_inside_tree():
		return
	_spinning = false


func _flash_marquee() -> void:
	var tw: Tween = create_tween()
	tw.tween_property(_marquee_light, "light_energy", 4.2, 0.12)
	tw.tween_property(_marquee_light, "light_energy", 1.1, 0.20)
	tw.tween_property(_marquee_light, "light_energy", 4.2, 0.12)
	tw.tween_property(_marquee_light, "light_energy", 1.1, 0.35)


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
	p.global_position = global_position + Vector3(0.0, 1.4, 0.0)
	p.finished.connect(p.queue_free)
	p.play()
