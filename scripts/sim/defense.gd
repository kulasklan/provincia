extends RefCounted
## Defense as logistics: garrison supply each month, the Smithy's weapons switch, and the
## defense rating of every tile (palisade + watchtower + garrison nearby).
## Numbers: data/defense.json and the "defense" block of each building in data/buildings.json.

const KIND_ORDER := ["palisade", "watchtower", "garrison"]


static func _cfg() -> Dictionary:
	return GameData.defense


static func _gcfg() -> Dictionary:
	return _cfg().get("garrison", {})


static func is_defense_building(id: String) -> bool:
	return GameData.buildings.get(id, {}).has("defense")


static func any_defense(sim) -> bool:
	for b in sim.buildings.values():
		if is_defense_building(b["id"]):
			return true
	return false


static func barracks_list(sim) -> Array:
	var out := []
	for b in sim.buildings.values():
		if sim.type_of(b) == "barracks":
			out.append(b)
	return out


# ---------- garrison (monthly) ----------

## Each barracks takes wheat and weapons from the stores and is paid. Strength rises when
## fed, armed and paid, and falls when not. Strength never exceeds the share of soldiers present.
static func monthly(sim, st: Dictionary) -> void:
	var g := _gcfg()
	var supply: Dictionary = g.get("supply_per_month", {})
	var pay_total := 0.0
	var list := barracks_list(sim)
	list.sort_custom(func(a, c): return a["uid"] < c["uid"])
	for b in list:
		if not b.has("strength"):
			b["strength"] = float(g.get("start_strength", 0.2))
		var soldiers: float = sim.staff_ratio(b)
		var got := {}
		for good in supply:
			var need := float(supply[good]) * soldiers
			var ok: bool = need <= 0.0 or sim.stock.get(good, 0.0) >= need
			if ok and need > 0.0:
				sim.stock[good] -= need
				st["used"][good] = st["used"].get(good, 0.0) + need
				if not st["used_by"].has(good):
					st["used_by"][good] = {}
				st["used_by"][good]["barracks"] = st["used_by"][good].get("barracks", 0.0) + need
			got[good] = ok
		var pay := float(g.get("pay_per_month", 0)) * soldiers
		var paid: bool = sim.funds >= 0.0   # a treasury in debt can't pay its soldiers
		sim.funds -= pay
		pay_total += pay
		var fed: bool = got.get("food", true)
		var armed: bool = got.get("weapons", true)
		var s: float = b["strength"]
		if soldiers <= 0.0:
			s = 0.0
		elif fed and armed and paid:
			s += float(g.get("gain_per_month", 0.15))
		else:
			if not fed:
				s -= float(g.get("loss_hungry", 0.2))
			if not armed:
				s -= float(g.get("loss_unarmed", 0.15))
			if not paid:
				s -= float(g.get("loss_unpaid", 0.2))
		b["strength"] = clampf(s, 0.0, soldiers)
		b["supply"] = {"fed": fed, "armed": armed, "paid": paid}
	if pay_total > 0.0:
		st["cost_by"]["garrison_pay"] = pay_total
	st["garrison_pay"] = pay_total


## Problems of one barracks in plain words, e.g. ["hungry - no wheat in store", "unpaid"].
static func supply_problems(sim, b: Dictionary) -> Array:
	var out := []
	if not b["connected"]:
		return ["no road access"]
	if sim.staff_ratio(b) <= 0.0:
		return ["no soldiers (no free workers)"]
	var s: Dictionary = b.get("supply", {})
	if s.is_empty():
		return []
	if not s.get("fed", true):
		out.append("hungry - not enough wheat in store")
	if not s.get("armed", true):
		out.append("unarmed - not enough weapons (Iron Mine -> Smithy)")
	if not s.get("paid", true):
		out.append("unpaid - the treasury is in debt")
	return out


static func fully_supplied(sim, b: Dictionary) -> bool:
	return supply_problems(sim, b).is_empty() and not b.get("supply", {}).is_empty()


# ---------- weapons ----------

## Weapons the garrison should keep in store (a few months of supply). 0 without barracks.
static func weapons_reserve(sim) -> float:
	var per := float(_gcfg().get("supply_per_month", {}).get("weapons", 0))
	var months := float(_cfg().get("weapons", {}).get("reserve_months", 3))
	return per * months * barracks_list(sim).size()


## The Smithy forges weapons instead of tools while the armoury is below its reserve.
static func makes_weapons(sim, b: Dictionary) -> bool:
	var w: Dictionary = _cfg().get("weapons", {})
	return b["id"] == w.get("maker", "") and sim.stock.get("weapons", 0.0) < weapons_reserve(sim)


static func produces_for(sim, b: Dictionary, def: Dictionary) -> Dictionary:
	if makes_weapons(sim, b):
		return _cfg().get("weapons", {}).get("produces", {})
	return def.get("produces", {})


# ---------- defense rating ----------

static func _center(b: Dictionary) -> Vector2:
	return Vector2(b["x"] + (b["w"] - 1) * 0.5, b["y"] + (b["h"] - 1) * 0.5)


## 0..1: how much of a building's defense counts right now.
static func _factor(sim, b: Dictionary, kind: String) -> float:
	match kind:
		"watchtower":
			return sim.staff_ratio(b)
		"garrison":
			return float(b.get("strength", 0.0)) if b["connected"] else 0.0
	return 1.0


## Defense of one tile, with the reasons: {"total", "label", "parts": [[name, points]], "missing": [text]}.
static func rating_at(sim, t: Vector2i) -> Dictionary:
	var best := {}       # kind -> [points, building]
	var in_range := {}   # kind -> true (something of that kind reaches here, even if weak)
	var radius := {}     # kind -> radius (for the "no X within N tiles" text)
	for id in GameData.building_order:
		var d: Dictionary = GameData.buildings[id].get("defense", {})
		if not d.is_empty():
			radius[d["kind"]] = maxi(int(radius.get(d["kind"], 0)), int(d.get("radius", 0)))
	for b in sim.buildings.values():
		var d: Dictionary = sim.def_of(b).get("defense", {})
		if d.is_empty():
			continue
		var kind: String = d.get("kind", "")
		if Vector2(t).distance_to(_center(b)) > float(d.get("radius", 0)) + 0.5:
			continue
		in_range[kind] = true
		var pts := float(d.get("points", 0)) * _factor(sim, b, kind)
		if not best.has(kind) or pts > best[kind][0]:
			best[kind] = [pts, b]
	var total := 0.0
	var parts := []
	var missing := []
	var kinds: Dictionary = _cfg().get("kinds", {})
	for kind in KIND_ORDER:
		var kc: Dictionary = kinds.get(kind, {})
		if not radius.has(kind) or not sim.is_allowed(_building_of_kind(kind)):
			continue
		if not in_range.has(kind):
			missing.append(String(kc.get("missing", "no %s within %d tiles")) % int(radius[kind]))
			continue
		var pts: float = best[kind][0]
		var b: Dictionary = best[kind][1]
		total += pts
		parts.append([kc.get("name", kind), roundi(pts)])
		var full := float(sim.def_of(b)["defense"].get("points", 0))
		if pts < full - 0.5:
			missing.append(_weak_text(sim, b, kind, kc))
	total = minf(total, float(_cfg().get("max_rating", 100)))
	return {"total": roundi(total), "label": label_for(total), "parts": parts, "missing": missing}


static func _building_of_kind(kind: String) -> String:
	for id in GameData.building_order:
		if GameData.buildings[id].get("defense", {}).get("kind", "") == kind:
			return id
	return ""


static func _weak_text(sim, b: Dictionary, kind: String, kc: Dictionary) -> String:
	if kind == "garrison":
		var probs: Array = supply_problems(sim, b)
		var text := String(kc.get("weak", "garrison at %d%% strength")) % roundi(float(b.get("strength", 0.0)) * 100)
		if not probs.is_empty():
			text += " - " + ", ".join(PackedStringArray(probs))
		elif float(b.get("strength", 0.0)) < sim.staff_ratio(b) - 0.01:
			text += " - still training"
		return text
	if kind == "watchtower":
		if not b["connected"]:
			return "watchtower has no road access (no lookouts)"
		return String(kc.get("weak", "watchtower short of workers (%d%%)")) % roundi(sim.staff_ratio(b) * 100)
	return ""


static func label_for(total: float) -> String:
	var out := ""
	for l in _cfg().get("rating_labels", []):
		if total >= float(l.get("from", 0)):
			out = l.get("label", "")
	return out


## "Weak defense (25): palisade +25. Missing: no watchtower within 8 tiles, garrison unsupplied".
static func explain(sim, t: Vector2i) -> String:
	var r := rating_at(sim, t)
	var text := "%s (%d)" % [r["label"], r["total"]]
	if not r["parts"].is_empty():
		var p := PackedStringArray()
		for part in r["parts"]:
			p.append("%s +%d" % [part[0], part[1]])
		text += ": " + ", ".join(p)
	if not r["missing"].is_empty():
		text += ".  Weak spots: " + "; ".join(PackedStringArray(r["missing"]))
	return text


## Ratings for the whole map (overlay), computed by stamping each defense building's radius.
static func rating_grid(sim) -> PackedFloat32Array:
	var n: int = sim.width * sim.height
	var per_kind := {}
	for kind in KIND_ORDER:
		var arr := PackedFloat32Array()
		arr.resize(n)
		arr.fill(0.0)
		per_kind[kind] = arr
	for b in sim.buildings.values():
		var d: Dictionary = sim.def_of(b).get("defense", {})
		if d.is_empty() or not per_kind.has(d.get("kind", "")):
			continue
		var kind: String = d["kind"]
		var pts := float(d.get("points", 0)) * _factor(sim, b, kind)
		if pts <= 0.0:
			continue
		var c := _center(b)
		var r := float(d.get("radius", 0)) + 0.5
		var arr: PackedFloat32Array = per_kind[kind]
		for y in range(maxi(0, floori(c.y - r)), mini(sim.height, ceili(c.y + r) + 1)):
			for x in range(maxi(0, floori(c.x - r)), mini(sim.width, ceili(c.x + r) + 1)):
				if Vector2(x, y).distance_to(c) <= r:
					var i: int = sim.idx(x, y)
					if pts > arr[i]:
						arr[i] = pts
		per_kind[kind] = arr
	var out := PackedFloat32Array()
	out.resize(n)
	var cap := float(_cfg().get("max_rating", 100))
	for i in n:
		var s := 0.0
		for kind in KIND_ORDER:
			s += per_kind[kind][i]
		out[i] = minf(s, cap)
	return out
