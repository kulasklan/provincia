extends Node
## Runs the current scenario: loads it from JSON, counts months, fires story events,
## and checks the win/lose goals. All content lives in data/scenarios/*.json.

signal changed
signal started
signal story(title: String, paragraphs: Array, kind: String)   # big windows: intro, won, lost
signal notice(title: String, paragraphs: Array, priority: String)   # events during play: inbox cards

var sim
var path := ""
var data := {}
var months := 0          # months played in this scenario
var debt_months := 0     # months in a row with negative funds
var exported := {}       # good id -> units sold to traders so far
var fired := []          # indexes of events already fired
var result := ""         # "", "won" or "lost"


func setup(s) -> void:
	sim = s
	sim.month_ended.connect(_on_month)


## Loads a scenario file and its map into the city. Returns "" or an error.
func start(scenario_path: String) -> String:
	var sc: Dictionary = GameData.load_json(scenario_path)
	if sc.is_empty():
		return "Scenario file not found: " + scenario_path
	var map: Dictionary = GameData.load_map(sc.get("map", ""))
	if map.is_empty():
		return "Map not found for scenario: " + scenario_path
	for k in ["start_funds", "start_goods", "start_year", "allowed_buildings", "river_schedule"]:
		if sc.has(k):
			map[k] = sc[k]
	path = scenario_path
	data = sc
	months = 0
	debt_months = 0
	exported = {}
	fired = []
	result = ""
	sim.setup(map)
	started.emit()
	changed.emit()
	return ""


func show_intro() -> void:
	story.emit(data.get("title", ""), data.get("story", {}).get("intro", []), "intro")


func title() -> String:
	return data.get("title", "")


func goals() -> Array:
	return data.get("goals", [])


func time_limit() -> int:
	return int(data.get("time_limit_months", 0))


func months_left() -> int:
	return maxi(0, time_limit() - months) if time_limit() > 0 else -1


# ---------- goals ----------

func goal_progress(goal: Dictionary) -> Dictionary:
	var cur := 0.0
	match goal.get("type", ""):
		"population":
			cur = sim.population
		"stock":
			cur = sim.stock.get(goal.get("good", ""), 0.0)
		"funds":
			cur = sim.funds
		"exported":
			cur = exported.get(goal.get("good", ""), 0.0)
		"houses":
			for b in sim.buildings.values():
				if sim.type_of(b) == "house" and b["tier"] >= int(goal.get("tier", 0)):
					cur += sim.house_share(b)   # an old 1-tile house counts as a quarter
	var target := float(goal.get("target", 0))
	return {"label": describe_goal(goal), "current": cur, "target": target, "done": cur >= target}


func all_goals_done() -> bool:
	if goals().is_empty():
		return false
	for g in goals():
		if not goal_progress(g)["done"]:
			return false
	return true


## Human text for a goal; also used by the menu (static, needs no running city).
static func describe_goal(goal: Dictionary) -> String:
	if goal.has("label"):
		return goal["label"]
	var target := int(goal.get("target", 0))
	match goal.get("type", ""):
		"population":
			return "Population of %d" % target
		"stock":
			return "%d %s in store" % [target, GameData.good_name(goal.get("good", "")).to_lower()]
		"funds":
			return "%d denarii in the treasury" % target
		"exported":
			return "Export %d %s" % [target, GameData.good_name(goal.get("good", "")).to_lower()]
		"houses":
			var tiers := GameData.housing_tiers
			var t := clampi(int(goal.get("tier", 0)), 0, tiers.size() - 1)
			return "%d houses of %s level or better" % [target, tiers[t]["name"]]
	return "?"


# ---------- monthly ----------

func _on_month() -> void:
	if data.is_empty() or result != "":
		return
	months += 1
	var traded: Dictionary = sim.stats.get("traded", {})
	for g in traded:
		if traded[g] < 0:
			exported[g] = exported.get(g, 0.0) - traded[g]
	debt_months = debt_months + 1 if sim.funds < 0 else 0
	_fire_events()
	_check_end()
	changed.emit()


func _fire_events() -> void:
	var events: Array = data.get("events", [])
	for i in events.size():
		var e: Dictionary = events[i]
		if fired.has(i) or months < int(e.get("month", 0)):
			continue
		fired.append(i)
		_apply_event(e)
		var default_priority: String = GameData.decisions.get("inbox", {}).get("story_default_priority", "red")
		notice.emit(e.get("title", ""), e.get("text", []), e.get("priority", default_priority))


func _apply_event(e: Dictionary) -> void:
	var frac := clampf(float(e.get("fraction", 0.0)), 0.0, 1.0)
	match e.get("type", "message"):
		"raid":       # lose a share of stored goods (more if the Veterans are unhappy)
			var loss := clampf(frac * float(sim.mods.get("raid_mult", 1.0)), 0.0, 1.0)
			for g in e.get("goods", GameData.goods_order):
				if sim.stock.has(g):
					sim.stock[g] *= 1.0 - loss
		"plague":     # lose a share of residents
			var total := 0
			for b in sim.buildings.values():
				if sim.type_of(b) == "house":
					b["pop"] = int(b["pop"] * (1.0 - frac))
					total += b["pop"]
			sim.population = total
		"embargo":    # trade routes closed
			sim.embargo_months = int(e.get("months", 6))
		"funds":      # grant (+) or fine (-)
			sim.funds += float(e.get("amount", 0))
		"goods":      # a gift of goods
			var add: Dictionary = e.get("add", {})
			for g in add:
				if sim.stock.has(g):
					sim.stock[g] += float(add[g])
	if e.has("factions") and sim.politics != null:
		sim.politics.add_effects(e["factions"], e.get("title", "Event"), int(e.get("faction_months", 12)))
	sim.map_changed.emit()
	sim.stats_changed.emit()


func _check_end() -> void:
	if result != "":
		return
	var debt_limit := int(data.get("lose_if_debt_months", 0))
	if debt_limit > 0 and debt_months >= debt_limit:
		_finish("lost", "lose_debt")
		return
	if goals().is_empty():
		return   # free build: no end
	var done := all_goals_done()
	if data.get("win_mode", "reach") == "reach" and done:
		_finish("won", "won")
	elif time_limit() > 0 and months >= time_limit():
		_finish("won" if done else "lost", "won" if done else "lost")


## Lose for a reason outside the goals (e.g. dismissed by the Senate).
func fail(story_key: String, fallback_text: Array) -> void:
	if result != "":
		return
	_finish("lost", story_key, fallback_text)
	changed.emit()


func _finish(r: String, story_key: String, fallback_text := []) -> void:
	result = r
	if r == "won":
		GameData.mark_completed(data.get("id", path))
	var st: Dictionary = data.get("story", {})
	var text: Array = st.get(story_key, fallback_text if not fallback_text.is_empty() else st.get(r, []))
	var heading := "%s - %s" % [title(), "Victory" if r == "won" else "Defeat"]
	story.emit(heading, text, r)


# ---------- save / load ----------

func to_dict() -> Dictionary:
	return {"path": path, "months": months, "debt_months": debt_months,
		"exported": exported, "fired": fired, "result": result}


func from_dict(d: Dictionary) -> void:
	path = d.get("path", GameData.campaign.get("sandbox", ""))
	data = GameData.load_json(path) if path != "" else {}
	months = int(d.get("months", 0))
	debt_months = int(d.get("debt_months", 0))
	exported = d.get("exported", {})
	fired = []
	for i in d.get("fired", []):
		fired.append(int(i))
	result = d.get("result", "")
	changed.emit()
