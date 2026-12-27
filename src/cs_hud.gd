extends CanvasLayer

const GOLD: Color = Color(1.0, 0.78, 0.22, 1.0)
const GREEN: Color = Color(0.32, 1.0, 0.42, 1.0)
const RED: Color = Color(1.0, 0.34, 0.30, 1.0)
const BG: Color = Color(0.06, 0.08, 0.06, 0.80)
const BORDER: Color = Color(0.95, 0.72, 0.18, 0.75)

var _target_balance: float = 800.0
var _display_balance: float = 800.0
var _delta_timer: float = 0.0
var _toast_timer: float = 0.0
var _scoped: bool = false
var _gameplay_visible: bool = false
var _crosshair_active: bool = false
var _crosshair_bloom: float = 0.0

var _margin: MarginContainer
var _money_panel: PanelContainer
var _money_label: Label
var _delta_label: Label
var _toast_panel: PanelContainer
var _toast_label: Label
var _weapon_panel: PanelContainer
var _weapon_title: Label
var _weapon_ammo: Label
var _weapon_hint: Label
var _scope_overlay: Control
var _crosshair: Control


func _ready() -> void:
	layer = 6
	_build_ui()
	visible = false


func _build_ui() -> void:
	var root: Control = Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	# Full-screen AWP scope overlay (edge-to-edge)
	_scope_overlay = Control.new()
	_scope_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_scope_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_scope_overlay.visible = false
	_scope_overlay.draw.connect(_draw_scope)
	root.add_child(_scope_overlay)

	# Dynamic Counter-Strike green crosshair
	_crosshair = Control.new()
	_crosshair.set_anchors_preset(Control.PRESET_FULL_RECT)
	_crosshair.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_crosshair.visible = false
	_crosshair.draw.connect(_draw_crosshair)
	root.add_child(_crosshair)

	# Safe-area MarginContainer so NOTHING ever clips on 1280x720 or 1920x1080!
	_margin = MarginContainer.new()
	_margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	_margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_margin.add_theme_constant_override("margin_left", 28)
	_margin.add_theme_constant_override("margin_right", 28)
	_margin.add_theme_constant_override("margin_top", 22)
	_margin.add_theme_constant_override("margin_bottom", 74)
	root.add_child(_margin)

	var layout: Control = Control.new()
	layout.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_margin.add_child(layout)

	# TOP-RIGHT: Compact money counter + delta popup (NO duplicate inventory bar!)
	var top_right: VBoxContainer = VBoxContainer.new()
	top_right.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_right.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	top_right.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	top_right.alignment = BoxContainer.ALIGNMENT_END
	top_right.add_theme_constant_override("separation", 6)
	layout.add_child(top_right)

	_money_panel = PanelContainer.new()
	_money_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_money_panel.custom_minimum_size = Vector2(140.0, 44.0)
	_money_panel.add_theme_stylebox_override("panel", _make_style(BG, BORDER, 2, 14, 6))
	top_right.add_child(_money_panel)

	_money_label = Label.new()
	_money_label.text = "$ 800"
	_money_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_money_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_money_label.add_theme_font_size_override("font_size", 26)
	_money_label.add_theme_color_override("font_color", GREEN)
	_money_label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.85))
	_money_label.add_theme_constant_override("shadow_offset_x", 2)
	_money_label.add_theme_constant_override("shadow_offset_y", 2)
	_money_panel.add_child(_money_label)

	_delta_label = Label.new()
	_delta_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_delta_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_delta_label.add_theme_font_size_override("font_size", 20)
	_delta_label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.9))
	_delta_label.add_theme_constant_override("shadow_offset_x", 1)
	_delta_label.add_theme_constant_override("shadow_offset_y", 1)
	_delta_label.visible = false
	top_right.add_child(_delta_label)

	# TOP-CENTER: Toast banner
	_toast_panel = PanelContainer.new()
	_toast_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toast_panel.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_toast_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_toast_panel.add_theme_stylebox_override("panel", _make_style(Color(0.05, 0.06, 0.05, 0.85), BORDER, 1, 16, 6))
	_toast_panel.visible = false
	layout.add_child(_toast_panel)

	_toast_label = Label.new()
	_toast_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_toast_label.add_theme_font_size_override("font_size", 17)
	_toast_label.add_theme_color_override("font_color", GOLD)
	_toast_panel.add_child(_toast_label)

	# BOTTOM-RIGHT: Clean Counter-Strike weapon/ammo block (NEVER clipped!)
	_weapon_panel = PanelContainer.new()
	_weapon_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_weapon_panel.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_weapon_panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_weapon_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_weapon_panel.add_theme_stylebox_override("panel", _make_style(BG, BORDER, 2, 16, 10))
	_weapon_panel.visible = false
	layout.add_child(_weapon_panel)

	var wbox: VBoxContainer = VBoxContainer.new()
	wbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	wbox.add_theme_constant_override("separation", 2)
	_weapon_panel.add_child(wbox)

	_weapon_title = Label.new()
	_weapon_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_weapon_title.add_theme_font_size_override("font_size", 14)
	_weapon_title.add_theme_color_override("font_color", Color(0.95, 0.86, 0.55))
	wbox.add_child(_weapon_title)

	_weapon_ammo = Label.new()
	_weapon_ammo.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_weapon_ammo.add_theme_font_size_override("font_size", 32)
	_weapon_ammo.add_theme_color_override("font_color", GOLD)
	_weapon_ammo.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.85))
	_weapon_ammo.add_theme_constant_override("shadow_offset_x", 2)
	_weapon_ammo.add_theme_constant_override("shadow_offset_y", 2)
	wbox.add_child(_weapon_ammo)

	_weapon_hint = Label.new()
	_weapon_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_weapon_hint.add_theme_font_size_override("font_size", 12)
	_weapon_hint.add_theme_color_override("font_color", Color(0.78, 0.80, 0.76))
	wbox.add_child(_weapon_hint)


func _make_style(bg: Color, border: Color, bw: int, pad_x: int, pad_y: int) -> StyleBoxFlat:
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(bw)
	sb.set_corner_radius_all(4)
	sb.content_margin_left = pad_x
	sb.content_margin_right = pad_x
	sb.content_margin_top = pad_y
	sb.content_margin_bottom = pad_y
	return sb


func _is_ui_hidden() -> bool:
	var core: Node = get_node_or_null("/root/Core")
	return core != null and bool(core.get("ui_hidden"))


func set_gameplay_visible(flag: bool) -> void:
	_gameplay_visible = flag
	visible = flag and not _is_ui_hidden()


func set_balance(new_balance: int, delta: int = 0, reason: String = "") -> void:
	_target_balance = float(new_balance)
	if delta == 0:
		_display_balance = _target_balance
		_update_money_text()
		return
	_delta_label.text = ("+%d $" if delta > 0 else "%d $") % delta
	_delta_label.add_theme_color_override("font_color", GREEN if delta > 0 else RED)
	_delta_label.modulate.a = 1.0
	_delta_label.visible = true
	_delta_timer = 2.0
	if reason != "":
		show_toast(reason, GREEN if delta > 0 else GOLD)


func show_toast(text: String, color: Color = GOLD) -> void:
	if text == "":
		return
	_toast_label.text = text
	_toast_label.add_theme_color_override("font_color", color)
	_toast_panel.modulate.a = 1.0
	_toast_panel.visible = true
	_toast_timer = 2.4


func set_weapon_hud(title: String, ammo_text: String, hint_text: String, crosshair_on: bool) -> void:
	if title == "":
		_weapon_panel.visible = false
	else:
		_weapon_title.text = title.to_upper()
		_weapon_ammo.text = ammo_text
		_weapon_hint.text = hint_text
		_weapon_panel.visible = true
	_crosshair_active = crosshair_on
	_crosshair.visible = crosshair_on and not _scoped


# Back-compat no-ops: CS weapons are rendered directly in vanilla top-left Hud.slots.
func show_slots(_active_slot: int, _owned: Dictionary) -> void:
	pass


func update_arsenal_bar(_active_slot: int, _owned: Dictionary, _flash: bool = true) -> void:
	pass


func add_crosshair_bloom(amount: float) -> void:
	_crosshair_bloom = minf(18.0, _crosshair_bloom + amount)


func set_scoped(active: bool) -> void:
	if _scoped != active:
		_scoped = active
		_scope_overlay.visible = active
		_scope_overlay.queue_redraw()
		_crosshair.visible = _crosshair_active and not _scoped


func _draw_crosshair() -> void:
	var mid: Vector2 = (_crosshair.size * 0.5).round()
	var gap: float = 5.0 + _crosshair_bloom
	var len_px: float = 8.0
	var col: Color = Color(0.24, 1.0, 0.32, 0.95)
	var out: Color = Color(0.0, 0.0, 0.0, 0.65)
	# 4 outlined classic CS crosshair bars
	for seg: Array in [
		[mid + Vector2(-gap - len_px, 0), mid + Vector2(-gap, 0)],
		[mid + Vector2(gap, 0), mid + Vector2(gap + len_px, 0)],
		[mid + Vector2(0, -gap - len_px), mid + Vector2(0, -gap)],
		[mid + Vector2(0, gap), mid + Vector2(0, gap + len_px)],
	]:
		_crosshair.draw_line(seg[0] as Vector2, seg[1] as Vector2, out, 4.0)
		_crosshair.draw_line(seg[0] as Vector2, seg[1] as Vector2, col, 2.0)
	_crosshair.draw_circle(mid, 1.5, col)


func _draw_scope() -> void:
	var sz: Vector2 = _scope_overlay.size
	var mid: Vector2 = sz * 0.5
	var rad: float = minf(sz.x, sz.y) * 0.39
	var black: Color = Color(0.0, 0.0, 0.0, 0.96)
	_scope_overlay.draw_rect(Rect2(Vector2.ZERO, Vector2(mid.x - rad, sz.y)), black)
	_scope_overlay.draw_rect(Rect2(Vector2(mid.x + rad, 0.0), Vector2(sz.x - (mid.x + rad), sz.y)), black)
	_scope_overlay.draw_rect(Rect2(Vector2(mid.x - rad, 0.0), Vector2(rad * 2.0, mid.y - rad)), black)
	_scope_overlay.draw_rect(Rect2(Vector2(mid.x - rad, mid.y + rad), Vector2(rad * 2.0, sz.y - (mid.y + rad))), black)
	_scope_overlay.draw_arc(mid, rad, 0.0, TAU, 72, Color(0.0, 0.0, 0.0, 1.0), 5.0, true)
	_scope_overlay.draw_line(Vector2(mid.x - rad, mid.y), Vector2(mid.x + rad, mid.y), Color(0, 0, 0, 0.95), 1.5)
	_scope_overlay.draw_line(Vector2(mid.x, mid.y - rad), Vector2(mid.x, mid.y + rad), Color(0, 0, 0, 0.95), 1.5)
	_scope_overlay.draw_circle(mid, 2.5, Color(1.0, 0.18, 0.18, 0.95))


func _update_money_text() -> void:
	_money_label.text = "$ %d" % roundi(_display_balance)


func _process(dt: float) -> void:
	var want_vis: bool = _gameplay_visible and not _is_ui_hidden()
	if visible != want_vis:
		visible = want_vis
	if not visible:
		return

	if absf(_display_balance - _target_balance) > 0.4:
		var diff: float = absf(_target_balance - _display_balance)
		var spd: float = maxf(60.0, diff * 7.5)
		_display_balance = move_toward(_display_balance, _target_balance, spd * dt)
		_update_money_text()
	elif _display_balance != _target_balance:
		_display_balance = _target_balance
		_update_money_text()

	if _crosshair_bloom > 0.0:
		_crosshair_bloom = maxf(0.0, _crosshair_bloom - dt * 38.0)
	if _crosshair.visible:
		_crosshair.queue_redraw()

	if _delta_timer > 0.0:
		_delta_timer = maxf(0.0, _delta_timer - dt)
		_delta_label.modulate.a = clampf(_delta_timer / 0.5, 0.0, 1.0)
		if _delta_timer <= 0.0:
			_delta_label.visible = false

	if _toast_timer > 0.0:
		_toast_timer = maxf(0.0, _toast_timer - dt)
		_toast_panel.modulate.a = clampf(_toast_timer / 0.45, 0.0, 1.0)
		if _toast_timer <= 0.0:
			_toast_panel.visible = false
