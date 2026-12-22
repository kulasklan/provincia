extends RefCounted
## The "Why?" system. Turns the city state into plain-language explanations:
## tile/building details, top-bar breakdowns, and the list of most important alerts.

const Seasons = preload("res://scripts/sim/seasons.gd")
const Defense = preload("res://scripts/sim/defense.gd")
const Factors = preload("res://scripts/sim/faction_factors.gd")

const FLOOD_NOTE := "In the flood zone: a great flood may sweep it away."
const POLITICS_LABELS := {
	"tariffs": "Tariffs on trade", "senate_grant": "Funding from the Senate",
	"tribute": "Tribute to Rome", "military": "Military spending (policy)",
	"garrison_pay": "Soldiers' pay (barracks)",
}


static func _cfg(key: String, default_value):
	return GameData.advisor.get(key, default_value)


static func need_name(need: String) -> String:
	return "water" if need == "water" else GameData.good_name(need).to_lower()


## Name of the building type that provides a need, e.g. "Well" or "Market".
static func provider_name(need: String) -> String:
	for id in GameData.building_order:
		var def: Dictionary = GameData.buildings[id]
		if def.get("service", "") == need or def.get("distributes", []).has(need):
			return def.get("name", id)
	return "service building"


static func _bname(id: String) -> String:
	return GameData.buildings.get(id, {}).get("name", id)


static func _count_buildings(sim, id: String) -> int:
	var n := 0
	for b in sim.buildings.values():
		if b["id"] == id:
			n += 1
	return n


# ---------- tiles and buildings ----------

static func describe_tile(sim, t: Vector2i) -> Array:
	var u: int = sim.uid_at(t)
	if u == -1:
		var td: Dictionary = sim.terrain_def(t)
		var note := "you can build here"
		if not td.get("buildable", true):
			note = "clear it first (%d denarii)" % int(td.get("clear_cost", 0)) if td.get("clearable", false) else "only special buildings or roads"
		var out := ["%s - %s" % [td.get("name", "?"), note]]
		if sim.tile_in_flood_zone(t):
			out.append("Flood zone: great floods can sweep away buildings here.")
		return out
	var b: Dictionary = sim.buildings[u]
	var lines: Array = house_lines(sim, b) if sim.type_of(b) == "house" else building_lines(sim, b)
	if sim.type_of(b) != "road" and sim.in_flood_zone(b):
		lines.append(FLOOD_NOTE)
	if not sim.type_of(b) in ["road", "wall"] and Defense.any_defense(sim):
		lines.append(Defense.explain(sim, t))
	return lines


static func house_lines(sim, h: Dictionary) -> Array:
	var tiers := GameData.housing_tiers
	var tier: Dictionary = tiers[h["tier"]]
	var cap: int = sim.house_capacity(h)
	var lines := ["%s - %d / %d residents" % [tier["name"], h["pop"], cap]]
	if not h["connected"]:
		lines.append("Not growing: no road next to the house - people are leaving")
	elif h["pop"] >= cap:
		lines.append("Full. A better level gives room for more people.")
	elif sim.stats.get("immigration_blocked", false):
		lines.append("Not growing: too many unemployed in the city, settlers stay away")
	else:
		lines.append("Growing: +%d settlers per month" % (int(GameData.econ("immigration_per_month", 2)) * h["w"] * h["h"]))
	var have := []
	for service in GameData.services:
		have.append("%s: %s" % [service.capitalize(), "yes" if h.get(service, false) else "no"])
	for g in GameData.goods_order:
		if not Seasons.is_consumed(g):
			continue
		if Seasons.per_resident(g, sim.month) <= 0.0:
			have.append("%s: not needed in %s" % [GameData.good_name(g), Seasons.season_name(sim.month).to_lower()])
		else:
			have.append("%s: %s" % [GameData.good_name(g), "yes" if h.get(g, false) else "no"])
	lines.append("    ".join(PackedStringArray(have)))
	var sources: Array = Factors.appeal_sources(sim)
	if not sources.is_empty():
		lines.append("Near a fountain: " + ("yes - the Plebs like it" if Factors.house_has_appeal(sim, h, sources) else "no"))
	if h["tier"] + 1 >= tiers.size():
		lines.append("Top level reached.")
		return lines
	var nxt: Dictionary = tiers[h["tier"] + 1]
	lines.append("To become %s:" % nxt["name"])
	var blocked := false
	for need in nxt.get("needs", []):
		var why := need_blocker(sim, h, need)
		if why == "":
			lines.append("   ok - has %s" % need_name(need))
		else:
			lines.append("   x  " + why)
			blocked = true
	if not blocked:
		lines.append("   All needs met - it upgrades next month.")
	return lines


## "" if the house has this need, otherwise the exact reason it doesn't.
static func need_blocker(sim, h: Dictionary, need: String) -> String:
	if h.get(need, false):
		return ""
	var nn := need_name(need)
	var pname := provider_name(need)
	if not h["connected"]:
		return "Needs %s: the house has no road" % nn
	var provs: Array = sim.providers_of(need)
	if provs.is_empty():
		return "Needs %s: no %s built yet" % [nn, pname]
	var dist: Dictionary = sim.road_distances(h, int(_cfg("search_distance", 60)))
	var nearest := -1
	var near_b = null
	var covered := false
	for p in provs:
		var d: int = sim.road_gap(dist, p)
		if d == -1:
			continue
		if d <= sim.service_range(p):
			covered = true
		if nearest == -1 or d < nearest:
			nearest = d
			near_b = p
	if covered:
		if need == "water":
			return "Needs water: a %s reaches it now - water arrives next month" % pname
		if h["pop"] <= 0:
			return "Needs %s: no residents yet" % nn
		var per: float = Seasons.per_resident(need, sim.month)
		var have: float = sim.stock.get(need, 0.0)
		if have < h["pop"] * per:
			return "Needs %s: a %s reaches it, but the stores are empty (%d left)" % [nn, pname, int(have)]
		return "Needs %s: a %s reaches it - arrives next month" % [nn, pname]
	if near_b == null:
		return "Needs %s: no %s is connected to this road" % [nn, pname]
	var reach: int = sim.service_range(near_b)
	var full := int(sim.def_of(near_b).get("range", 0))
	if reach < full:
		return "Needs %s: nearest %s is %d road tiles away (reach only %d of %d - short of workers)" % [nn, pname, nearest, reach, full]
	return "Needs %s: nearest %s is %d road tiles away (max %d)" % [nn, pname, nearest, full]


static func building_lines(sim, b: Dictionary) -> Array:
	var def: Dictionary = sim.def_of(b)
	var lines := [def.get("name", "?")]
	var workers := int(def.get("workers", 0))
	if workers > 0:
		var staff := roundi(b.get("staff", 0.0))
		lines.append("Workers: %d / %d%s" % [staff, workers, "" if staff >= workers else "  (short %d)" % (workers - staff)])
	if not b["connected"] and def.get("type", "") != "road":
		lines.append("No road access - it cannot work. Build a road next to it.")
	match def.get("type", ""):
		"road":
			lines.append("Services reach houses along roads.")
		"producer":
			lines.append(_recipe_text(def))
			if b["id"] == GameData.defense.get("weapons", {}).get("maker", ""):
				var reserve: float = Defense.weapons_reserve(sim)
				if reserve > 0.0:
					lines.append("Forges weapons instead while the armoury holds less than %d (now %d) - %d months for the garrison." % [
						roundi(reserve), int(sim.stock.get("weapons", 0)), int(GameData.defense["weapons"].get("reserve_months", 3))])
			lines.append("Status: %s  (%d%% of normal output)" % [b.get("status", "-"), roundi(b.get("output", 0.0) * 100)])
			if def.has("season_curve"):
				lines.append(_harvest_text(sim, b, def))
			for g in def.get("consumes", {}):
				lines.append("%s in store: %d (needs %d per month)" % [GameData.good_name(g), int(sim.stock.get(g, 0)), int(def["consumes"][g])])
		"service":
			var reach: int = sim.service_range(b)
			var full := int(def.get("range", 0))
			lines.append("Serves %d houses within %d road tiles" % [sim.houses_served_by(b).size(), reach])
			if reach < full:
				lines.append("Reach is %d instead of %d because it is short of workers." % [reach, full])
			if not def.get("distributes", []).is_empty():
				var names := PackedStringArray()
				for g in def["distributes"]:
					names.append("%s (%d in store)" % [GameData.good_name(g).to_lower(), int(sim.stock.get(g, 0))])
				lines.append("Hands out: " + ", ".join(names))
		"storage":
			var stor: Dictionary = def.get("storage", {})
			var names := PackedStringArray()
			for g in stor.get("goods", []):
				names.append(GameData.good_name(g))
			if sim.staff_ratio(b) > 0.0:
				lines.append("Adds room for %d of: %s" % [int(stor.get("capacity", 0)), ", ".join(names)])
			else:
				lines.append("Not working (no road or workers): its space does not count.")
		"prestige":
			var on: bool = sim.staff_ratio(b) > 0.0
			lines.append("Prestige for the Senate: +%d%s" % [int(def.get("prestige", 0)), "" if on else " (only when staffed and on a road)"])
		"trade":
			var capacity := float(def.get("trade_capacity", 0))
			lines.append("Moves up to %d goods / month (now %d)" % [int(capacity), roundi(capacity * sim.staff_ratio(b))])
			if sim.embargo_months > 0:
				lines.append("Trade routes are closed for %d more months." % sim.embargo_months)
			lines.append("Set what to trade in 'Stores & Trade'.")
		"wall":
			lines.append("Blocks roads (use a Gate). Adds defense within %d tiles." % int(def.get("defense", {}).get("radius", 0)))
		"defense":
			var d: Dictionary = def.get("defense", {})
			lines.append("Adds up to +%d defense within %d tiles; now +%d (%d%% staffed)." % [
				int(d.get("points", 0)), int(d.get("radius", 0)), roundi(float(d.get("points", 0)) * sim.staff_ratio(b)), roundi(sim.staff_ratio(b) * 100)])
		"barracks":
			lines.append_array(barracks_lines(sim, b))
	if def.has("appeal"):
		lines.append("Pleasant: houses within %d tiles count as 'near a fountain' (the Plebs like it)." % int(def["appeal"].get("radius", 0)))
	if float(def.get("upkeep", 0)) > 0:
		lines.append("Upkeep: %s / month" % str(def["upkeep"]))
	return lines


static func barracks_lines(sim, b: Dictionary) -> Array:
	var d: Dictionary = sim.def_of(b).get("defense", {})
	var g: Dictionary = GameData.defense.get("garrison", {})
	var strength := float(b.get("strength", g.get("start_strength", 0.2)))
	var lines := ["Garrison strength: %d%%  (adds +%d defense within %d tiles, up to +%d)" % [
		roundi(strength * 100), roundi(float(d.get("points", 0)) * strength), int(d.get("radius", 0)), int(d.get("points", 0))]]
	var need := PackedStringArray()
	var supply: Dictionary = g.get("supply_per_month", {})
	for good in supply:
		need.append("%d %s (%d in store)" % [int(supply[good]), GameData.good_name(good).to_lower(), int(sim.stock.get(good, 0))])
	lines.append("Needs each month: %s, and %d denarii pay." % [", ".join(need), int(g.get("pay_per_month", 0))])
	var probs := Defense.supply_problems(sim, b)
	if b.get("supply", {}).is_empty() and probs.is_empty():
		lines.append("New garrison: first supplies next month.")
	elif probs.is_empty():
		lines.append("Fed, armed and paid: strength rises %d%% a month (max = share of soldiers present)." % roundi(float(g.get("gain_per_month", 0.15)) * 100))
	else:
		lines.append("Garrison weakening: " + ", ".join(PackedStringArray(probs)) + ". The Veterans notice.")
	return lines


static func _harvest_text(sim, b: Dictionary, def: Dictionary) -> String:
	var mult: float = Seasons.output_mult(sim, b, sim.month)
	var text := "Harvest this month: %d%% of average. Best months: %s." % [roundi(mult * 100), Seasons.peak_months(def["season_curve"])]
	var eff: Dictionary = sim.river_effect
	if int(eff.get("months_left", 0)) > 0:
		var ev: Dictionary = Seasons.river_event(eff.get("id", ""))
		if ev.has("harvest_mult"):
			text += "\n%s: harvests x%s for %d more months." % [ev.get("name", ""), str(ev["harvest_mult"]), int(eff["months_left"])]
		elif ev.has("harvest_bonus"):
			var near: bool = sim.near_water(b, int(GameData.river.get("fertile_distance", 3)))
			text += "\n%s: %s" % [ev.get("name", ""), ("river mud gives +%d%% here for %d more months." % [roundi(float(ev["harvest_bonus"]) * 100), int(eff["months_left"])]) if near else "too far from the river to benefit."]
	return text


static func _recipe_text(def: Dictionary) -> String:
	var outs := PackedStringArray()
	for g in def.get("produces", {}):
		outs.append("%d %s" % [int(def["produces"][g]), GameData.good_name(g).to_lower()])
	var ins := PackedStringArray()
	for g in def.get("consumes", {}):
		ins.append("%d %s" % [int(def["consumes"][g]), GameData.good_name(g).to_lower()])
	var text := "Makes " + ", ".join(outs)
	if ins.size() > 0:
		text += " from " + ", ".join(ins)
	return text + " per month with full staff"


# ---------- top-bar breakdowns ----------

## kind: "funds", "population", "workers" or "good:<id>". Returns {"title", "lines"}.
static func breakdown(sim, scenario, kind: String) -> Dictionary:
	if kind == "funds":
		return _funds_breakdown(sim, scenario)
	if kind == "population":
		return _population_breakdown(sim)
	if kind == "workers":
		return _workers_breakdown(sim)
	if kind.begins_with("good:"):
		return _good_breakdown(sim, kind.substr(5))
	if kind.begins_with("faction:") and sim.politics != null:
		return sim.politics.explain(kind.substr(8))
	return {"title": "?", "lines": []}


static func _sorted_desc(d: Dictionary) -> Array:
	var keys := d.keys()
	keys.sort_custom(func(a, b): return d[a] > d[b])
	return keys


static func _funds_breakdown(sim, scenario) -> Dictionary:
	var st: Dictionary = sim.stats
	var inc := int(st.get("income", 0))
	var costs := int(st.get("expense", 0))
	var lines := ["Last month: +%d income, -%d costs  =  %+d" % [inc, costs, inc - costs], "", "Income:"]
	var income_by: Dictionary = st.get("income_by", {})
	for k in _sorted_desc(income_by):
		var label: String = POLITICS_LABELS.get(k, k)
		if k == "tax":
			label = "Taxes (%d residents x %s, %s taxes)" % [sim.population, str(GameData.econ("tax_per_resident", 0)),
				String(sim.politics.option("tax_level").get("label", "normal")).to_lower() if sim.politics != null else "normal"]
		elif k.begins_with("export:"):
			label = "Exports: " + GameData.good_name(k.substr(7))
		lines.append("   +%d  %s" % [roundi(income_by[k]), label])
	if income_by.is_empty():
		lines.append("   none yet")
	lines.append("Costs:")
	var cost_by: Dictionary = st.get("cost_by", {})
	for k in _sorted_desc(cost_by):
		var label: String = POLITICS_LABELS.get(k, k)
		if k.begins_with("upkeep:"):
			var id: String = k.substr(7)
			label = "Upkeep: %s x%d" % [_bname(id), _count_buildings(sim, id)]
		elif k.begins_with("import:"):
			label = "Imports: " + GameData.good_name(k.substr(7))
		lines.append("   -%s  %s" % [_num(cost_by[k]), label])
	if cost_by.is_empty():
		lines.append("   none yet")
	if sim.funds < 0:
		var limit := int(scenario.data.get("lose_if_debt_months", 0))
		lines.append("")
		lines.append("In debt! You can't build." + (" Recalled after %d months (now %d)." % [limit, scenario.debt_months] if limit > 0 else ""))
	return {"title": "Treasury: %d denarii" % int(sim.funds), "lines": lines}


static func _num(v: float) -> String:
	return str(roundi(v)) if v >= 1.0 or v == 0.0 else "%.1f" % v


static func _population_breakdown(sim) -> Dictionary:
	var tiers := GameData.housing_tiers
	var counts := []
	var people := []
	for i in tiers.size():
		counts.append(0)
		people.append(0)
	var room := 0
	var no_road := 0
	var houses := 0
	for b in sim.buildings.values():
		if sim.type_of(b) != "house":
			continue
		houses += 1
		counts[b["tier"]] += 1
		people[b["tier"]] += b["pop"]
		room += maxi(0, sim.house_capacity(b) - b["pop"])
		if not b["connected"]:
			no_road += 1
	var lines := ["%d houses" % houses]
	for i in tiers.size():
		if counts[i] > 0:
			lines.append("   %s: %d houses, %d people" % [tiers[i]["name"], counts[i], people[i]])
	lines.append("")
	lines.append("Room for %d more people in today's houses." % room)
	if no_road > 0:
		lines.append("%d houses have no road: they don't grow and people leave." % no_road)
	if sim.politics != null and int(sim.mods.get("extra_emigration", 0)) > 0:
		lines.append("Plebs unrest: %s." % sim.politics.effect_text("plebs"))
	if sim.stats.get("immigration_blocked", false):
		lines.append("Settlers stay away: too many unemployed. Build workplaces.")
	elif room > 0:
		var plot: Vector2i = sim.footprint("house")
		lines.append("Each house with a road gains up to %d settlers a month." % (int(GameData.econ("immigration_per_month", 2)) * plot.x * plot.y))
	var needs := PackedStringArray()
	for t in tiers:
		for n in t.get("needs", []):
			if not needs.has(need_name(n)):
				needs.append(need_name(n))
	lines.append("Houses grow bigger when they get: %s." % ", ".join(needs))
	return {"title": "Population: %d" % sim.population, "lines": lines}


static func _workers_breakdown(sim) -> Dictionary:
	var st: Dictionary = sim.stats
	var labor := int(st.get("labor", 0))
	var jobs := int(st.get("jobs", 0))
	var lines := [
		"Workers: %d  (%d%% of %d residents)" % [labor, roundi(float(GameData.econ("worker_share", 0.4)) * 100), sim.population],
		"Jobs: %d" % jobs, ""]
	var jobs_by: Dictionary = st.get("jobs_by", {})
	if not jobs_by.is_empty():
		lines.append("Jobs filled by building type:")
		for id in jobs_by:
			var e: Array = jobs_by[id]
			lines.append("   %s x%d: %d / %d" % [_bname(id), _count_buildings(sim, id), roundi(e[0]), int(e[1])])
		lines.append("")
	if jobs > labor:
		lines.append("Short of %d workers: every workplace runs at %d%%." % [jobs - labor, roundi(100.0 * labor / jobs)])
		lines.append("More houses (and bigger ones) bring more workers.")
	elif labor > jobs:
		var limit := roundi(float(GameData.econ("max_unemployment", 0.45)) * 100)
		lines.append("%d unemployed. Above %d%% unemployed, settlers stop coming." % [labor - jobs, limit])
	else:
		lines.append("Every worker has a job.")
	return {"title": "Workers %d / Jobs %d" % [labor, jobs], "lines": lines}


static func _good_breakdown(sim, g: String) -> Dictionary:
	var st: Dictionary = sim.stats
	var cap: Dictionary = sim.storage_capacity()
	var stock: float = sim.stock.get(g, 0.0)
	var lines := ["In store: %d of %d room" % [int(stock), int(cap.get(g, 0))], "", "Made last month:"]
	var made_by: Dictionary = st.get("made_by", {}).get(g, {})
	for id in _sorted_desc(made_by):
		lines.append("   +%d  %s x%d" % [roundi(made_by[id]), _bname(id), _count_buildings(sim, id)])
	if made_by.is_empty():
		lines.append("   nothing")
	lines.append("Used last month:")
	var used_by: Dictionary = st.get("used_by", {}).get(g, {})
	for id in _sorted_desc(used_by):
		lines.append("   -%d  %s" % [roundi(used_by[id]), "Houses" if id == "house" else _bname(id)])
	if used_by.is_empty():
		lines.append("   nothing")
	var traded: float = st.get("traded", {}).get(g, 0.0)
	if traded > 0:
		lines.append("Imported: +%d" % roundi(traded))
	elif traded < 0:
		lines.append("Exported: -%d" % roundi(-traded))
	var net := float(roundi(st.get("made", {}).get(g, 0.0) + traded - st.get("used", {}).get(g, 0.0)))
	lines.append("")
	if net < 0 and stock > 0:
		lines.append("Falling by %d a month: lasts about %d more months." % [roundi(-net), int(stock / -net)])
	elif net < 0:
		lines.append("Running short: demand is higher than supply.")
	elif stock >= cap.get(g, 0) and st.get("made", {}).get(g, 0.0) > 0:
		lines.append("Storage is full: extra production is wasted. Build more storage or export.")
	else:
		lines.append("Stable or growing (%+d last month)." % roundi(net))
	if g == "food":
		lines.append("%s: farms harvest most in %s, nothing in winter." % [Seasons.season_name(sim.month), Seasons.peak_months("grain")])
		lines.append("Granaries must carry the city through winter.")
	if Seasons.is_seasonal(g):
		var per: Dictionary = GameData.goods[g]["consumed_by_season"]
		lines.append("Each resident needs per month: winter %s, spring %s, summer %s, autumn %s." % [
			str(per.get("winter", 0)), str(per.get("spring", 0)), str(per.get("summer", 0)), str(per.get("autumn", 0))])
	return {"title": GameData.good_name(g), "lines": lines}


# ---------- alerts ----------

## The most important problems right now: [{"text", "tile" (Vector2i or null), "priority"}].
static func alerts(sim, scenario) -> Array:
	var pr: Dictionary = _cfg("priorities", {})
	var st: Dictionary = sim.stats
	var out := []
	if sim.funds < 0:
		out.append(_alert("The treasury is in debt - building is stopped.", null, pr.get("debt", 100)))
	var left: int = scenario.months_left()
	if not scenario.goals().is_empty() and scenario.result == "" and left >= 0 \
			and left <= int(_cfg("goal_warning_months", 12)) and not scenario.all_goals_done():
		out.append(_alert("%d months left and the goals are not met yet." % left, null, pr.get("goal_deadline", 90)))
	var food_used: float = st.get("used", {}).get("food", 0.0)
	var food_made: float = st.get("made", {}).get("food", 0.0)
	var food: float = sim.stock.get("food", 0.0)
	if food_used > food_made and food < (food_used - food_made) * float(_cfg("food_warning_months", 3)):
		out.append(_alert("Wheat runs out in about %d months - build farms or import." % int(food / maxf(food_used - food_made, 1.0)),
			null, pr.get("food_running_out", 88)))

	var no_road := []
	var idle := []
	var full := []
	for b in sim.buildings.values():
		var type: String = sim.type_of(b)
		if type == "road":
			continue
		if not b["connected"]:
			no_road.append(b)
		elif type == "producer" and String(b.get("status", "")).begins_with("Idle"):
			idle.append(b)
		elif type == "producer" and String(b.get("status", "")).begins_with("Storage full"):
			full.append(b)
	if not no_road.is_empty():
		out.append(_group_alert(no_road, "%s has no road access", "%d buildings have no road access", pr.get("no_road", 80)))
	if st.get("immigration_blocked", false):
		out.append(_alert("Too many unemployed (%d): settlers stay away. Build workplaces." % int(st.get("unemployed", 0)),
			null, pr.get("immigration_blocked", 75)))
	if not idle.is_empty():
		var b: Dictionary = idle[0]
		var more := "" if idle.size() == 1 else " (+%d more)" % (idle.size() - 1)
		out.append(_alert("%s - %s%s" % [_bname(b["id"]), String(b["status"]).to_lower(), more], _tile(b), pr.get("idle_workplace", 70)))
	if int(st.get("jobs", 0)) > int(st.get("labor", 0)):
		out.append(_alert("Short of %d workers: workplaces run slower." % (int(st["jobs"]) - int(st["labor"])),
			null, pr.get("labor_shortage", 65)))
	for b in Defense.barracks_list(sim):
		var probs := Defense.supply_problems(sim, b)
		if not probs.is_empty() and b["connected"]:
			out.append(_alert("Barracks: soldiers %s" % probs[0], _tile(b), pr.get("garrison_unsupplied", 76)))
			break
	if not full.is_empty():
		var b: Dictionary = full[0]
		out.append(_alert("%s - %s" % [_bname(b["id"]), String(b["status"]).to_lower()], _tile(b), pr.get("storage_full", 60)))
	_house_need_alerts(sim, out, pr.get("houses_missing_need", 50))
	if sim.embargo_months > 0:
		out.append(_alert("Trade routes closed for %d more months." % sim.embargo_months, null, pr.get("embargo", 40)))
	if sim.politics != null:
		out.append_array(sim.politics.alerts(pr))
	_river_alert(sim, out, pr.get("river_warning", 85))
	_winter_alerts(sim, out, pr.get("winter_coming", 72))

	out.sort_custom(func(a, b): return a["priority"] > b["priority"])
	return out.slice(0, int(_cfg("max_alerts", 5)))


## Announced river event for the coming spring.
static func _river_alert(sim, out: Array, priority) -> void:
	if sim.river_forecast == "" or sim.river_forecast == "calm":
		return
	var ev: Dictionary = Seasons.river_event(sim.river_forecast)
	var text: String = ev.get("alert", ev.get("name", "River event expected"))
	var tile = null
	if sim.river_forecast == "bad_flood":
		var zone: Array = Seasons.buildings_in_flood_zone(sim)
		text = text % zone.size()
		if not zone.is_empty():
			tile = _tile(zone[0])
	out.append(_alert("%s (%s)" % [text, GameData.month_name(Seasons.event_month())], tile, priority))


## In autumn: will the stores last through winter?
static func _winter_alerts(sim, out: Array, priority) -> void:
	if Seasons.season(sim.month).get("id", "") != "autumn":
		return
	var winter_month := -1
	for s in GameData.seasons.get("seasons", []):
		if s["id"] == "winter":
			winter_month = s["months"][0]
	if winter_month == -1:
		return
	for g in GameData.goods_order:
		if not Seasons.is_seasonal(g):
			continue
		var per: float = Seasons.per_resident(g, winter_month)
		var people := 0
		for h in sim.buildings.values():
			if sim.type_of(h) == "house" and _house_wants(h, g):
				people += h["pop"]
		var need := per * people * 3.0
		var have: float = sim.stock.get(g, 0.0)
		if need > 0.0 and have < need:
			out.append(_alert("Winter is coming: %d %s in store, about %d needed" % [int(have), GameData.good_name(g).to_lower(), roundi(need)], null, priority))
	var eaten: float = sim.stats.get("used", {}).get("food", 0.0)
	var food: float = sim.stock.get("food", 0.0)
	if eaten > 0.0 and food < eaten * 3.0:
		out.append(_alert("Winter is coming: wheat in store lasts only about %d months without a harvest" % int(food / eaten), null, priority))


static func _house_wants(h: Dictionary, good: String) -> bool:
	var tiers := GameData.housing_tiers
	for i in [h["tier"], h["tier"] + 1]:
		if i < tiers.size() and tiers[i].get("needs", []).has(good):
			return true
	return false


## One alert per need that is holding houses back (e.g. "6 houses can't grow: no water").
static func _house_need_alerts(sim, out: Array, priority: int) -> void:
	var tiers := GameData.housing_tiers
	var missing := {}   # need -> [houses]
	for h in sim.buildings.values():
		if sim.type_of(h) != "house" or h["pop"] <= 0 or not h["connected"] or h["tier"] + 1 >= tiers.size():
			continue
		for need in tiers[h["tier"] + 1].get("needs", []):
			if not h.get(need, false):
				if not missing.has(need):
					missing[need] = []
				missing[need].append(h)
	for need in missing:
		var list: Array = missing[need]
		var text := "%d %s can't grow: no %s" % [list.size(), "house" if list.size() == 1 else "houses", need_name(need)]
		out.append(_alert(text, _tile(list[0]), priority))


static func _group_alert(list: Array, one: String, many: String, priority: int) -> Dictionary:
	var b: Dictionary = list[0]
	var text := one % _bname(b["id"]) if list.size() == 1 else many % list.size()
	return _alert(text, _tile(b), priority)


static func _tile(b: Dictionary) -> Vector2i:
	return Vector2i(b["x"], b["y"])


static func _alert(text: String, tile, priority) -> Dictionary:
	return {"text": text, "tile": tile, "priority": int(priority)}
