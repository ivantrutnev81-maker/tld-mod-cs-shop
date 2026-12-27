class_name CsItemPricing
extends RefCounted

const BLOCKED_NAME_PREFIXES: PackedStringArray = [
	"startcar", "car0", "car1", "bus0", "bike0", "utan_futo", "targonca",
	"player", "human", "starthouse", "road", "terrain",
]

const BLOCKED_DEBRIS_PREFIXES: PackedStringArray = [
	"shard", "cactuspiece", "nestpiece", "hosepiece",
	"turd", "tumbleweed", "crategib", "glassgib", "crowwing",
]

const BLOCKED_ANCESTOR_PREFIXES: PackedStringArray = [
	"crategib_", "glassgib", "shards",
]

const LIQUID_RATES: Dictionary = {
	"oil": 5.5,
	"alcohol": 4.5,
	"fuel": 4.0,
	"diesel": 3.5,
	"milk": 2.2,
	"water": 0.8,
	"blood": 0.3,
}

const LIQUID_DISPLAY_NAMES: Dictionary = {
	"fuel": "Gas",
	"diesel": "Diesel",
	"oil": "Oil",
	"alcohol": "Alcohol",
	"milk": "Milk",
	"water": "Water",
	"blood": "Blood",
}

const CARCASS_PRICES: Dictionary = {
	"wheelborg": 95,
	"worker": 75,
	"ratbug": 65,
	"rabbit": 55,
	"crow": 40,
}

const CARCASS_LABELS: Dictionary = {
	"wheelborg": "Dead Wheelborg",
	"worker": "Dead Worker",
	"ratbug": "Dead Ratbug",
	"rabbit": "Dead Rabbit",
	"crow": "Dead Crow",
}

const PRICE_RULES: Array[Array] = [
	# [substring, price] — first match wins (higher value / specific first)
	["gold", 550],
	["trophy", 260],
	["szelveny", 120],
	["magnum", 260],
	["revolver", 220],
	["shotgun", 240],
	["geppityu", 250],
	["exhaustbow", 180],
	["katana", 210],
	["bbgun", 140],
	["legpuska", 140],
	["crowbar", 95],
	["shovel", 85],
	["firearm/", 200],
	# Dead animals / creatures (bounty pricing; deduplicated per carcass)
	["wheelborg", 95],
	["workercorpse", 75],
	["ratbug", 65],
	["rabbit", 55],
	["crowcorpse", 40],
	# Vehicle parts
	["engine", 160],
	["motor", 160],
	["radiator", 110],
	["battery", 90],
	["wheel", 95],
	["tire", 75],
	["gumi", 75],
	["felni", 80],
	["rim", 80],
	["bumper", 75],
	["hood", 85],
	["trunk", 80],
	["door", 80],
	["headlight", 65],
	["mirror", 55],
	["coolant", 75],
	["tank", 90],
	["parts/", 70],
	["ujtv", 115],
	["c64", 110],
	["metal_detector", 95],
	["radio", 75],
	["clock", 55],
	["tavcso", 65],
	["compass", 60],
	["flashlight", 50],
	["regizseblampa", 50],
	["lamp", 48],
	["lights/", 50],
	# Empty liquid containers (liquid contents priced separately by exact liters & %)
	["benzineskanna", 18],
	["barrel", 20],
	["oil_can", 10],
	["oilcan", 10],
	["vodor", 10],
	["szifon", 12],
	["beer", 4],
	["palack", 4],
	["pohar", 5],
	["cans/", 8],
	# Food
	["kolbasz", 32],
	["szalonna", 36],
	["csoki", 24],
	["cigi", 40],
	["kiflike", 18],
	["zsemle", 18],
	["linzer", 20],
	["food/", 24],
	# Common wooden / household props (prevent mass fallback overpay)
	["fridge", 60],
	["bed", 50],
	["wc", 28],
	["toilet", 28],
	["raklap", 25],
	["box", 20],
	["deszka", 10],
	["sunglasses", 16],
	["hat", 16],
	["cap", 16],
	["focilabda", 14],
	["ball", 14],
	["book", 10],
	["konyv", 10],
	["tusk", 6],
	["stick", 6],
	["branch", 6],
]

# Matches TLD's max_carry_mass (120 kg) so full 80L barrels can be sold while vehicles stay blocked.
const MAX_SELLABLE_MASS: float = 125.0


static func _is_crate_board(lname: String) -> bool:
	if not lname.begins_with("board"):
		return false
	var rest: String = lname.substr(5)
	if rest.is_empty():
		return false
	for i in rest.length():
		var ch: String = rest[i]
		if not ((ch >= "0" and ch <= "9") or ch == "_"):
			return false
	return true


static func carcass_root(node: Node) -> Node:
	if node == null or not is_instance_valid(node):
		return null
	var cur: Node = node
	while cur != null:
		if cur.is_in_group(&"tld_carcass"):
			return cur
		cur = cur.get_parent()
	var lname: String = str(node.name).to_lower()
	if lname.begins_with("crowcorpse"):
		return node
	return null


static func _carcass_key(node: Node) -> String:
	if node == null or not is_instance_valid(node):
		return ""
	var lname: String = str(node.name).to_lower()
	for k: String in CARCASS_PRICES.keys():
		if lname.contains(k):
			return k
	return ""


static func related_bodies(body: RigidBody3D) -> Array[RigidBody3D]:
	var out: Array[RigidBody3D] = []
	if body == null or not is_instance_valid(body):
		return out
	var root: Node = carcass_root(body)
	if root != null and root.is_in_group(&"tld_carcass"):
		for ch: Node in root.find_children("*", "RigidBody3D", true, false):
			if is_instance_valid(ch) and ch is RigidBody3D:
				out.append(ch as RigidBody3D)
		if out.is_empty():
			out.append(body)
		return out
	out.append(body)
	var bname: String = str(body.name)
	if bname.to_lower().begins_with("crowcorpse_"):
		var idx: String = bname.substr(11)
		var par: Node = body.get_parent()
		if par != null and idx != "":
			var wpref: String = "crowwing_" + idx + "_"
			for sib: Node in par.get_children():
				if is_instance_valid(sib) and sib is RigidBody3D and sib != body:
					if str(sib.name).to_lower().begins_with(wpref):
						out.append(sib as RigidBody3D)
	return out


static func is_sellable(node: Node, _world: Node = null, interactor: Node = null) -> bool:
	if node == null or not is_instance_valid(node) or node.is_queued_for_deletion():
		return false
	if not (node is RigidBody3D):
		return false
	var body: RigidBody3D = node as RigidBody3D
	if not body.is_inside_tree():
		return false
	if interactor != null and is_instance_valid(interactor):
		var held: Variant = interactor.get("held")
		if held == body:
			return false
	if body.freeze:
		return false
	if body.get("can_be_picked_up") == false and not body.has_meta(&"cs_weapon_id"):
		return false
	if body.mass <= 0.0 or body.mass > MAX_SELLABLE_MASS:
		return false
	if (
		body.has_meta(&"cs_protected")
		or body.has_meta(&"cs_vacuum_consuming")
		or body.has_meta(&"locked_for_sale")
		or body.has_meta(&"smashed")
		or body.has_meta(&"cs_token")
		or body.has_meta(&"tld_worn")
		or body.has_meta(&"carried_by")
		or body.has_meta(&"grabbed_by")
	):
		return false
	if body.is_in_group(&"player") or body.is_in_group(&"cs_mod_structure"):
		return false
	if (body.collision_layer & Layers.VEHICLES) != 0:
		return false
	if (body.collision_layer & Layers.CHARACTERS) != 0:
		return false
	if body is Vehicle:
		return false

	var lname: String = str(body.name).to_lower()
	for pref: String in BLOCKED_NAME_PREFIXES:
		if lname.begins_with(pref):
			return false
	for dpref: String in BLOCKED_DEBRIS_PREFIXES:
		if lname.begins_with(dpref):
			return false
	if _is_crate_board(lname):
		return false

	var anc: Node = body.get_parent()
	while anc != null:
		if anc is Vehicle or anc.is_in_group(&"player") or anc.is_in_group(&"cs_mod_structure"):
			return false
		var aname: String = str(anc.name).to_lower()
		for apref: String in BLOCKED_ANCESTOR_PREFIXES:
			if aname.begins_with(apref):
				return false
		anc = anc.get_parent()

	return true


static func _raw_liquid_dict(body: RigidBody3D) -> Dictionary:
	if body.has_meta(&"liquid"):
		var lv: Variant = body.get_meta(&"liquid")
		if lv is Dictionary:
			return lv as Dictionary
	if body is VehiclePart:
		var dv: Variant = body.get("data")
		if dv is Dictionary:
			var load_v: Variant = (dv as Dictionary).get("load", null)
			if load_v is Dictionary:
				var ld: Dictionary = load_v as Dictionary
				if ld.has("coolant"):
					return {"kind": "water", "amount": maxf(0.0, float(ld.get("coolant", 0.0))), "size": maxf(float(ld.get("size", 5.0)), maxf(float(ld.get("coolant", 0.0)), 5.0))}
				if ld.has("fuel"):
					var o: float = maxf(0.0, float(ld.get("fuel_oil", 0.0)))
					var d: float = maxf(0.0, float(ld.get("fuel_diesel", 0.0)))
					var w: float = maxf(0.0, float(ld.get("water", 0.0)))
					var f: float = maxf(0.0, float(ld.get("fuel", 0.0)) - o - d)
					var total: float = f + o + d + w
					var mix: Dictionary = {}
					for kv: Array in [["fuel", f], ["oil", o], ["diesel", d], ["water", w]]:
						if float(kv[1]) > 0.001:
							mix[str(kv[0])] = float(kv[1])
					var cap: float = maxf(float(ld.get("size", 0.0)), maxf(total, 26.0))
					var best_k: String = "fuel"
					var best_v: float = -1.0
					for k: String in mix.keys():
						if float(mix[k]) > best_v:
							best_v = float(mix[k])
							best_k = k
					var res: Dictionary = {"kind": best_k, "amount": total, "size": cap}
					if mix.size() > 1:
						res["mix"] = mix
					return res
	return {}


static func extract_liquid_info(body: RigidBody3D) -> Dictionary:
	var liq: Dictionary = _raw_liquid_dict(body)
	if liq.is_empty():
		return {}
	var size: float = float(liq.get("size", 0.0))
	if size <= 0.0:
		size = 100.0
	var amount: float = clampf(float(liq.get("amount", 0.0)), 0.0, size)
	var fill_pct: float = clampf((amount / size) * 100.0, 0.0, 100.0)
	var shares: Dictionary = {}
	var liters: Dictionary = {}
	if amount > 0.001:
		var mix_v: Variant = liq.get("mix", null)
		if mix_v is Dictionary and not (mix_v as Dictionary).is_empty():
			var mix: Dictionary = mix_v as Dictionary
			var mix_sum: float = 0.0
			for kv: Variant in mix.keys():
				var mv: float = maxf(0.0, float(mix[kv]))
				if mv > 0.0:
					mix_sum += mv
			if mix_sum > 0.0001:
				for kv: Variant in mix.keys():
					var mv2: float = maxf(0.0, float(mix[kv]))
					if mv2 > 0.0:
						var lk: String = str(kv).to_lower()
						var sh: float = mv2 / mix_sum
						shares[lk] = float(shares.get(lk, 0.0)) + sh
						liters[lk] = float(liters.get(lk, 0.0)) + amount * sh
		if shares.is_empty():
			var kind: String = str(liq.get("kind", "water")).to_lower()
			shares[kind] = 1.0
			liters[kind] = amount
	return {
		"amount": amount,
		"size": size,
		"fill_pct": fill_pct,
		"shares": shares,
		"liters": liters,
	}


static func _liquid_value(body: RigidBody3D) -> float:
	var info: Dictionary = extract_liquid_info(body)
	if info.is_empty():
		return 0.0
	var amount: float = float(info.get("amount", 0.0))
	if amount <= 0.001:
		return 0.0
	var shares: Dictionary = info.get("shares", {}) as Dictionary
	var liters: Dictionary = info.get("liters", {}) as Dictionary
	var raw_val: float = 0.0
	var dominant_share: float = 0.0
	var non_trivial_kinds: int = 0
	for k_v: Variant in shares.keys():
		var k: String = str(k_v)
		var sh: float = float(shares[k])
		var l_amt: float = float(liters.get(k, 0.0))
		if sh > 0.005:
			non_trivial_kinds += 1
		if sh > dominant_share:
			dominant_share = sh
		raw_val += l_amt * float(LIQUID_RATES.get(k, 0.5))

	var purity: float = 1.0
	if non_trivial_kinds > 1:
		var oil_share: float = float(shares.get("oil", 0.0))
		if non_trivial_kinds == 2 and shares.has("fuel") and shares.has("oil") and oil_share >= 0.015 and oil_share <= 0.08:
			purity = 1.05  # Authentic 2-stroke gas+oil mix bonus
		else:
			purity = clampf(0.40 + 0.60 * dominant_share, 0.45, 1.0)
	return raw_val * purity


static func _stack_count(body: RigidBody3D) -> int:
	var st: Node = body.get_node_or_null(^"Stack")
	if st != null:
		var nv: Variant = st.get("n")
		if nv is int or nv is float:
			return clampi(int(nv), 1, 50)
	if body.has_meta(&"stack"):
		var sv: Variant = body.get_meta(&"stack")
		if sv is int or sv is float:
			return clampi(int(sv), 1, 50)
		if sv is Array:
			return clampi((sv as Array).size(), 1, 50)
	return 1


static func price_of(body: RigidBody3D) -> int:
	if body == null or not is_instance_valid(body):
		return 0
	if body.has_meta(&"cs_weapon_id") and body.has_meta(&"cs_price"):
		return maxi(50, int(round(float(body.get_meta(&"cs_price")) * 0.55)))

	var croot: Node = carcass_root(body)
	if croot != null:
		var ckey: String = _carcass_key(croot)
		if ckey != "" and CARCASS_PRICES.has(ckey):
			return int(CARCASS_PRICES[ckey])

	var haystack: String = str(body.name).to_lower()
	if body.has_meta(&"tld_item_scene"):
		haystack += " " + str(body.get_meta(&"tld_item_scene")).to_lower()
	for ch: Node in body.get_children():
		if ch.scene_file_path != "":
			haystack += " " + ch.scene_file_path.to_lower()

	var base_price: int = -1
	for rule: Array in PRICE_RULES:
		var needle: String = str(rule[0])
		if haystack.contains(needle):
			base_price = int(rule[1])
			break

	if base_price < 0:
		base_price = clampi(roundi(8.0 + body.mass * 3.0), 8, 60)

	var mult: float = 1.0
	if body.has_meta(&"bite"):
		mult *= maxf(0.25, 1.0 - float(body.get_meta(&"bite")) * 0.25)
	if body.has_meta(&"pellets") and float(body.get_meta(&"pellets")) <= 0.0:
		mult *= 0.35
	elif body.has_meta(&"fa_ammo") and float(body.get_meta(&"fa_ammo")) <= 0.0:
		mult *= 0.35
	if body.has_meta(&"paint_left"):
		mult *= clampf(float(body.get_meta(&"paint_left")), 0.15, 1.0)

	var single_val: int = maxi(1, roundi(float(base_price) * mult))
	var liq_val: int = roundi(_liquid_value(body))
	var total: int = single_val + liq_val
	return total * _stack_count(body)


static func label_of(body: RigidBody3D) -> String:
	if body == null or not is_instance_valid(body):
		return "Item"
	var croot: Node = carcass_root(body)
	if croot != null:
		var ckey: String = _carcass_key(croot)
		if ckey != "" and CARCASS_LABELS.has(ckey):
			return str(CARCASS_LABELS[ckey])
	var base: String = str(body.name)
	if body.has_meta(&"cs_display_name"):
		base = str(body.get_meta(&"cs_display_name"))
	else:
		var names_script: GDScript = load("res://addons/tld_items/tld_item_names.gd") as GDScript
		if names_script != null:
			var lbl: String = str(names_script.call("of", body))
			if lbl != "" and lbl != "Item":
				base = lbl
	var info: Dictionary = extract_liquid_info(body)
	if not info.is_empty():
		var amount: float = float(info.get("amount", 0.0))
		var fill_pct: float = float(info.get("fill_pct", 0.0))
		if amount <= 0.05:
			base += " [Empty 0%]"
		else:
			var shares: Dictionary = info.get("shares", {}) as Dictionary
			var keys: Array = shares.keys()
			keys.sort_custom(func(a: Variant, b: Variant) -> bool: return float(shares[a]) > float(shares[b]))
			var parts: PackedStringArray = []
			for k_v: Variant in keys:
				var k: String = str(k_v)
				var pc: int = roundi(float(shares[k]) * 100.0)
				if pc > 0:
					parts.append("%d%% %s" % [pc, str(LIQUID_DISPLAY_NAMES.get(k, k.capitalize()))])
			base += " [%d%% | %.1fL: %s]" % [roundi(fill_pct), amount, ", ".join(parts)]
	return base
