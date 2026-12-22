extends RefCounted
## What each faction looks at in the city. Every factor returns a contribution to the
## faction's target approval (50 = neutral) plus a plain-language reason.
## Factor types and their numbers come from data/factions.json.

const Seasons = preload("res://scripts/sim/seasons.gd")
const Defense = preload("res://scripts/sim/defense.gd")


static func house_wants(h: Dictionary, good: String) -> bool:
	var tiers := GameData.housing_tiers
	for i in [h["tier"], h["tier"] + 1]:
		if i < tiers.size() and tiers[i].get("needs", []).has(good):
			return true
	return false


## All factor results for one faction: [{"label", "value", "detail"}].
static func contributions(sim, scenario, politics, faction: Dictionary) -> Array:
	var out := []
	for f in faction.get("factors", []):
		var r := _factor(sim, scenario, politics, faction["id"], f)
		if not r.is_empty():
			out.append(r)
	return out


static func _lerp_factor(f: Dictionary, share: float) -> float:
	return lerpf(float(f.get("at_zero", 0)), float(f.get("at_full", 0)), clampf(share, 0.0, 1.0))


static func _result(f: Dictionary, value: float, detail: String) -> Dictionary:
	return {"label": f.get("label", "?"), "value": value, "detail": detail}


static func _factor(sim, scenario, politics, faction_id: String, f: Dictionary) -> Dictionary:
	match f.get("type", ""):
		"need_share":
			return _need_share(sim, f)
		"unemployment":
			var labor := int(sim.stats.get("labor", 0))
			if labor <= 0:
				return {}
			var rate := float(sim.stats.get("unemployed", 0)) / labor
			var v := lerpf(float(f.get("at_zero", 0)), float(f.get("at_half", 0)), clampf(rate / 0.5, 0.0, 1.0))
			return _result(f, v, "%d%% unemployed" % roundi(rate * 100))
		"policy":
			var opt: Dictionary = politics.option(f.get("policy", ""))
			var v := float(opt.get("factions", {}).get(faction_id, 0))
			return _result(f, v, String(opt.get("label", "")).to_lower())
		"trade_volume":
			var volume := float(sim.stats.get("trade_in", 0)) + float(sim.stats.get("trade_out", 0))
			var target := float(f.get("target", 500))
			return _result(f, _lerp_factor(f, volume / target), "%d denarii of trade last month (%d is plenty)" % [roundi(volume), int(target)])
		"road_access":
			var total := 0
			var ok := 0
			for b in sim.buildings.values():
				if sim.type_of(b) in ["road", "house", "wall"]:
					continue
				total += 1
				if b["connected"]:
					ok += 1
			if total == 0:
				return {}
			return _result(f, _lerp_factor(f, float(ok) / total), "%d of %d workplaces on a road" % [ok, total])
		"farmland":
			if sim.population <= 0:
				return {}
			var farms := 0
			for b in sim.buildings.values():
				if sim.def_of(b).get("produces", {}).has("food"):
					farms += 1
			var needed := maxf(1.0, sim.population / float(f.get("people_per_farm", 80)))
			return _result(f, _lerp_factor(f, farms / needed), "%d farms for %d people (they want 1 per %d)" % [farms, sim.population, int(f.get("people_per_farm", 80))])
		"goals":
			var goals: Array = scenario.goals()
			if goals.is_empty():
				return {}
			var sum := 0.0
			for g in goals:
				var p: Dictionary = scenario.goal_progress(g)
				sum += clampf(p["current"] / maxf(p["target"], 1.0), 0.0, 1.0)
			var share := sum / goals.size()
			return _result(f, _lerp_factor(f, share), "%d%% of the way" % roundi(share * 100))
		"prestige":
			var total := 0.0
			for b in sim.buildings.values():
				if sim.def_of(b).has("prestige") and sim.staff_ratio(b) > 0.0:
					total += float(sim.def_of(b)["prestige"])
			if total <= 0.0:
				return _result(f, 0.0, "none yet - build a Basilica")
			return _result(f, minf(total, float(f.get("max", 15))), "staffed prestige buildings")
		"garrison":
			var list: Array = Defense.barracks_list(sim)
			if list.is_empty():
				return {}
			var ok := 0
			var problems := {}
			for b in list:
				if Defense.fully_supplied(sim, b):
					ok += 1
				for p in Defense.supply_problems(sim, b):
					problems[String(p).get_slice(" - ", 0)] = true
			var detail := "%d of %d barracks fed, armed and paid" % [ok, list.size()]
			if not problems.is_empty():
				detail += " (soldiers %s)" % ", ".join(PackedStringArray(problems.keys()))
			return _result(f, _lerp_factor(f, float(ok) / list.size()), detail)
		"appeal":
			var counts := appeal_share(sim)
			if counts.is_empty() or counts["total"] <= 0.0:
				return {}   # no fountains (or nobody) yet: nothing to like (no penalty either)
			var share: float = counts["near"] / maxf(1.0, counts["total"])
			return _result(f, _lerp_factor(f, share), "%d%% of people live near a fountain" % roundi(share * 100))
		"treasury":
			if sim.funds >= 0:
				return {}
			return _result(f, float(f.get("in_debt", -15)), "the province owes money")
	return {}


## True if a house lies within the appeal radius of a building with "appeal" (e.g. a Fountain).
static func house_has_appeal(sim, h: Dictionary, sources: Array) -> bool:
	for s in sources:
		var r := int(sim.def_of(s)["appeal"].get("radius", 0))
		var dx := maxi(0, maxi(s["x"] - (h["x"] + h["w"] - 1), h["x"] - (s["x"] + s["w"] - 1)))
		var dy := maxi(0, maxi(s["y"] - (h["y"] + h["h"] - 1), h["y"] - (s["y"] + s["h"] - 1)))
		if maxi(dx, dy) <= r:
			return true
	return false


static func appeal_sources(sim) -> Array:
	var out := []
	for b in sim.buildings.values():
		if sim.def_of(b).has("appeal") and b["connected"]:
			out.append(b)
	return out


## {"near": people near appeal, "total": all people}, or {} if no appeal buildings exist.
static func appeal_share(sim) -> Dictionary:
	var sources := appeal_sources(sim)
	if sources.is_empty():
		return {}
	var near := 0
	var total := 0
	for h in sim.buildings.values():
		if sim.type_of(h) != "house" or h["pop"] <= 0:
			continue
		total += h["pop"]
		if house_has_appeal(sim, h, sources):
			near += h["pop"]
	return {"near": float(near), "total": float(total)}


## Share of people who have a need met: a good from the market, a service, or market access.
static func _need_share(sim, f: Dictionary) -> Dictionary:
	var need: String = f.get("need", "")
	var is_good: bool = GameData.goods.has(need)
	if is_good and Seasons.is_seasonal(need) and Seasons.per_resident(need, posmod(sim.month - 1, 12)) <= 0.0:
		return {}   # e.g. nobody cares about firewood in summer
	var total := 0
	var have := 0
	for h in sim.buildings.values():
		if sim.type_of(h) != "house" or h["pop"] <= 0:
			continue
		if is_good and not house_wants(h, need):
			continue
		total += h["pop"]
		var ok: bool
		if need == "market":
			ok = not h.get("market", []).is_empty()
		else:
			ok = h.get(need, false)
		if ok:
			have += h["pop"]
	if total == 0:
		return {}
	var share := float(have) / total
	return _result(f, _lerp_factor(f, share), "%d%% of people have it" % roundi(share * 100))
