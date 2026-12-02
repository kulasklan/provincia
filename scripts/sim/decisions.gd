extends RefCounted
## Political decision events from data/decisions.json: conditions, picking one, the
## trade-off hint shown on each choice, and applying the chosen effects.

const Seasons = preload("res://scripts/sim/seasons.gd")


static func find(id: String) -> Dictionary:
	for e in GameData.decisions.get("events", []):
		if e.get("id", "") == id:
			return e
	return {}


## Green events are minor and optional; they come on their own, more frequent timer.
static func is_minor(e: Dictionary) -> bool:
	return e.get("priority", "yellow") == "green"


static func eligible(sim, pol, minor := false) -> Array:
	var out := []
	for e in GameData.decisions.get("events", []):
		if pol.used_events.has(e.get("id", "")) or is_minor(e) != minor:
			continue
		if conditions_met(sim, pol, e.get("conditions", {})):
			out.append(e)
	return out


## A weighted pick among eligible events; repeatable for the same map and month.
static func pick(sim, pol, minor := false) -> Dictionary:
	var list := eligible(sim, pol, minor)
	if list.is_empty():
		return {}
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("%s-%d-decision-%s" % [sim.map_name, sim.year * 12 + sim.month, minor])
	var total := 0.0
	for e in list:
		total += float(e.get("weight", 1))
	var r := rng.randf() * total
	for e in list:
		r -= float(e.get("weight", 1))
		if r <= 0.0:
			return e
	return list[-1]


static func conditions_met(sim, pol, c: Dictionary) -> bool:
	if c.has("min_population") and sim.population < int(c["min_population"]):
		return false
	if c.has("max_population") and sim.population > int(c["max_population"]):
		return false
	if c.has("min_months") and pol.months < int(c["min_months"]):
		return false
	if c.has("season") and not c["season"].has(Seasons.season(sim.month).get("id", "")):
		return false
	for g in c.get("stock_below", {}):
		if sim.stock.get(g, 0.0) >= float(c["stock_below"][g]):
			return false
	for g in c.get("stock_above", {}):
		if sim.stock.get(g, 0.0) <= float(c["stock_above"][g]):
			return false
	if c.has("funds_above") and sim.funds <= float(c["funds_above"]):
		return false
	if c.has("funds_below") and sim.funds >= float(c["funds_below"]):
		return false
	for f in c.get("faction_below", {}):
		if pol.approval.get(f, 50.0) >= float(c["faction_below"][f]):
			return false
	for f in c.get("faction_above", {}):
		if pol.approval.get(f, 50.0) <= float(c["faction_above"][f]):
			return false
	if c.has("flag") and not pol.flags.has(c["flag"]):
		return false
	if c.has("not_flag") and pol.flags.has(c["not_flag"]):
		return false
	if c.has("has_building"):
		var found := false
		for b in sim.buildings.values():
			if b["id"] == c["has_building"]:
				found = true
				break
		if not found:
			return false
	if c.has("river_effect"):
		if sim.river_effect.get("id", "") != c["river_effect"] or int(sim.river_effect.get("months_left", 0)) <= 0:
			return false
	if c.has("recent_river"):
		var lr: Dictionary = sim.last_river
		var now: int = sim.year * 12 + sim.month
		if lr.get("id", "") != c["recent_river"] or now - int(lr.get("month_index", -100)) > 6:
			return false
	return true


## Short trade-off text for a choice, built from its effects so it is always accurate:
## "Plebs +10, Wheat -30, Denarii -50".
static func hint(effects: Dictionary) -> String:
	var parts := PackedStringArray()
	for f in effects.get("factions", {}):
		parts.append("%s %+d" % [faction_name(f), int(effects["factions"][f])])
	if effects.has("funds"):
		parts.append("Denarii %+d" % int(effects["funds"]))
	for g in effects.get("goods", {}):
		parts.append("%s %+d" % [GameData.good_name(g), int(effects["goods"][g])])
	if effects.has("settlers"):
		parts.append("+%d settlers" % int(effects["settlers"]))
	if effects.has("embargo"):
		parts.append("trade closed %d months" % int(effects["embargo"]))
	return ", ".join(parts)


static func faction_name(id: String) -> String:
	for f in GameData.factions.get("factions", []):
		if f["id"] == id:
			return f.get("name", id)
	return id


## "" if the city can afford a choice, otherwise why not.
static func blocked_reason(sim, effects: Dictionary) -> String:
	if float(effects.get("funds", 0)) < 0 and sim.funds < -float(effects["funds"]):
		return "not enough denarii"
	for g in effects.get("goods", {}):
		var amount := float(effects["goods"][g])
		if amount < 0 and sim.stock.get(g, 0.0) < -amount:
			return "not enough %s" % GameData.good_name(g).to_lower()
	return ""


static func apply(sim, pol, effects: Dictionary, label: String) -> void:
	pol.add_effects(effects.get("factions", {}), label, int(GameData.decisions.get("modifier_months", 12)))
	sim.funds += float(effects.get("funds", 0))
	for g in effects.get("goods", {}):
		if sim.stock.has(g):
			sim.stock[g] = maxf(0.0, sim.stock[g] + float(effects["goods"][g]))
	if effects.has("embargo"):
		sim.embargo_months = maxi(sim.embargo_months, int(effects["embargo"]))
	if effects.has("flag"):
		pol.flags[effects["flag"]] = true
	if effects.has("settlers"):
		_add_settlers(sim, int(effects["settlers"]))


## Move new people into houses that have room.
static func _add_settlers(sim, n: int) -> void:
	var uids: Array = sim.buildings.keys()
	uids.sort()
	for u in uids:
		if n <= 0:
			break
		var h: Dictionary = sim.buildings[u]
		if sim.type_of(h) != "house" or not h["connected"]:
			continue
		var room: int = sim.house_capacity(h) - h["pop"]
		var add := mini(room, n)
		h["pop"] += add
		n -= add
	var total := 0
	for b in sim.buildings.values():
		if sim.type_of(b) == "house":
			total += b["pop"]
	sim.population = total
