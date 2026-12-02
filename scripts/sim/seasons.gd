extends RefCounted
## Seasons (harvest curves, seasonal demand, map tint) and the yearly river events.
## All numbers come from data/seasons.json and data/river.json.


static func season(month: int) -> Dictionary:
	for s in GameData.seasons.get("seasons", []):
		if s["months"].has(month):
			return s
	return {"id": "", "name": "", "_tint": Color.WHITE, "tint_strength": 0.0}


static func season_name(month: int) -> String:
	return season(month).get("name", "")


static func tint(month: int) -> Color:
	var s := season(month)
	return Color.WHITE.lerp(s["_tint"], float(s.get("tint_strength", 0.0)))


# ---------- harvest ----------

## Output multiplier for a building this month: harvest curve x river effects.
static func output_mult(sim, b: Dictionary, month: int) -> float:
	var def: Dictionary = sim.def_of(b)
	var curve_id: String = def.get("season_curve", "")
	if curve_id == "":
		return 1.0
	var curve: Array = GameData.seasons.get("curves", {}).get(curve_id, [])
	var m := float(curve[month]) if month < curve.size() else 1.0
	var eff: Dictionary = sim.river_effect
	if int(eff.get("months_left", 0)) > 0:
		var ev := river_event(eff.get("id", ""))
		m *= float(ev.get("harvest_mult", 1.0))
		if ev.has("harvest_bonus") and sim.near_water(b, int(GameData.river.get("fertile_distance", 3))):
			m *= 1.0 + float(ev["harvest_bonus"])
	return m


## Months (names) where a curve is at its best, for explanations.
static func peak_months(curve_id: String) -> String:
	var curve: Array = GameData.seasons.get("curves", {}).get(curve_id, [])
	var names := PackedStringArray()
	for i in curve.size():
		if float(curve[i]) >= 1.5:
			names.append(GameData.month_name(i))
	return ", ".join(names)


# ---------- seasonal demand ----------

static func is_seasonal(good: String) -> bool:
	return GameData.goods.get(good, {}).has("consumed_by_season")


## Goods each resident uses per month in this month's season.
static func per_resident(good: String, month: int) -> float:
	var def: Dictionary = GameData.goods.get(good, {})
	if def.has("consumed_by_season"):
		return float(def["consumed_by_season"].get(season(month).get("id", ""), 0.0))
	return float(def.get("consumed_per_resident", 0.0))


static func is_consumed(good: String) -> bool:
	return is_seasonal(good) or float(GameData.goods.get(good, {}).get("consumed_per_resident", 0.0)) > 0.0


# ---------- river ----------

static func river_event(id: String) -> Dictionary:
	for e in GameData.river.get("events", []):
		if e.get("id", "") == id:
			return e
	return {}


static func warning_month() -> int:
	return posmod(int(GameData.river.get("event_month", 3)) - int(GameData.river.get("warning_months_ahead", 3)), 12)


static func event_month() -> int:
	return int(GameData.river.get("event_month", 3))


## Called after the calendar moves to a new month. Returns inbox cards [[title, paragraphs, priority]].
static func after_month(sim) -> Array:
	var popups := []
	var eff: Dictionary = sim.river_effect
	if int(eff.get("months_left", 0)) > 0:
		eff["months_left"] = int(eff["months_left"]) - 1
	if sim.month == warning_month():
		sim.river_forecast = _roll(sim)
		var ev := river_event(sim.river_forecast)
		if ev.has("warning"):
			popups.append(["%s expected" % ev.get("name", "River event"), ev["warning"], ev.get("priority", "red")])
	if sim.month == event_month() and sim.river_forecast != "":
		var id: String = sim.river_forecast
		sim.river_forecast = ""
		var ev := river_event(id)
		sim.last_river = {"id": id, "year": sim.year, "lost": 0, "month_index": sim.year * 12 + sim.month}
		if id == "bad_flood":
			var lost := _flood(sim, float(ev.get("destroy_chance", 0.3)))
			sim.last_river["lost"] = lost.size()
			var text: Array = ev.get("happened", []).duplicate()
			text.append(", ".join(PackedStringArray(lost)) if not lost.is_empty() else "Nothing. Every building stood firm.")
			popups.append([ev.get("name", "Flood"), text, ev.get("priority", "red")])
		elif ev.has("duration_months"):
			sim.river_effect = {"id": id, "months_left": int(ev["duration_months"])}
			sim.message.emit(String(ev.get("happened", ev.get("name", ""))))
	return popups


## This year's river event: from the scenario's schedule if given, else a weighted random roll
## that is the same for the same map and year (so saves and tests are repeatable).
static func _roll(sim) -> String:
	var key := str(sim.year)
	if sim.river_schedule.has(key):
		return sim.river_schedule[key]
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("%s-%d-river" % [sim.map_name, sim.year])
	var events: Array = GameData.river.get("events", [])
	var total := 0.0
	for e in events:
		total += float(e.get("weight", 0))
	var r := rng.randf() * total
	for e in events:
		r -= float(e.get("weight", 0))
		if r <= 0.0:
			return e.get("id", "calm")
	return "calm"


## A great flood: every non-road building in the flood zone may be destroyed. Returns names lost.
static func _flood(sim, chance: float) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("%s-%d-flood" % [sim.map_name, sim.year])
	var uids: Array = sim.buildings.keys()
	uids.sort()
	var lost := []
	for u in uids:
		var b: Dictionary = sim.buildings[u]
		if sim.type_of(b) == "road" or not sim.in_flood_zone(b):
			continue
		if rng.randf() < chance:
			lost.append(sim.def_of(b).get("name", "?"))
			sim.remove_building(u)
	return lost


static func buildings_in_flood_zone(sim) -> Array:
	var out := []
	for b in sim.buildings.values():
		if sim.type_of(b) != "road" and sim.in_flood_zone(b):
			out.append(b)
	return out
