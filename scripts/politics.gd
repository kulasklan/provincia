extends Node
## Factions and political decisions. Four approval meters (0-100) move each month toward a
## target made of factors (what each faction sees in the city), policies, and lingering
## memories of decisions and events. Approval changes the game through sim.mods.
## All numbers and texts: data/factions.json and data/decisions.json.

const Factors = preload("res://scripts/sim/faction_factors.gd")
const Decisions = preload("res://scripts/sim/decisions.gd")
const Seasons = preload("res://scripts/sim/seasons.gd")

signal changed
signal decision(event: Dictionary)
signal notice(title: String, paragraphs: Array, priority: String)   # e.g. dismissal warning

var sim
var scenario
var approval := {}         # faction id -> 0..100
var target := {}           # faction id -> where it is heading
var trend := {}            # faction id -> change last month
var policies := {}         # policy id -> option id
var modifiers := []        # [{"faction", "amount", "months_left", "label"}]
var flags := {}            # story flags set by decisions (conspiracy chain)
var used_events := []      # decision ids already shown
var months := 0            # months played in this scenario
var next_decision := 0     # month when the next decision (yellow/red) may come
var next_minor := 0        # month when the next minor (green) event may come
var senate_low_months := 0
var reactions_done := {}   # reaction keys already applied (once per winter / flood)
var decisions_enabled := true


func setup(s, sc) -> void:
	sim = s
	scenario = sc
	sim.politics = self
	sim.month_ended.connect(_on_month)
	scenario.started.connect(func(): reset(scenario.data))


func _cfg() -> Dictionary:
	return GameData.factions


func faction_defs() -> Array:
	return _cfg().get("factions", [])


func reset(scenario_data: Dictionary) -> void:
	var start: Dictionary = scenario_data.get("factions_start", {})
	approval.clear()
	target.clear()
	trend.clear()
	for f in faction_defs():
		approval[f["id"]] = float(start.get(f["id"], _cfg().get("start_approval", 50)))
		target[f["id"]] = approval[f["id"]]
		trend[f["id"]] = 0.0
	policies.clear()
	for p in _cfg().get("policies", []):
		policies[p["id"]] = p.get("default", p["options"][0]["id"])
	modifiers = []
	flags = {}
	used_events = []
	months = 0
	next_decision = int(GameData.decisions.get("first_after_months", 6))
	next_minor = int(GameData.decisions.get("first_minor_after_months", 3))
	senate_low_months = 0
	reactions_done = {}
	decisions_enabled = scenario_data.get("decisions", true)
	apply_mods()
	changed.emit()


# ---------- policies ----------

func policy_def(id: String) -> Dictionary:
	for p in _cfg().get("policies", []):
		if p["id"] == id:
			return p
	return {}


## The chosen option of a policy, e.g. {"id": "high", "tax_mult": 1.35, ...}.
func option(policy_id: String) -> Dictionary:
	var p := policy_def(policy_id)
	for o in p.get("options", []):
		if o["id"] == policies.get(policy_id, ""):
			return o
	return p.get("options", [{}])[0] if not p.is_empty() else {}


func cycle_policy(policy_id: String) -> void:
	var opts: Array = policy_def(policy_id).get("options", [])
	if opts.is_empty():
		return
	var i := 0
	for k in opts.size():
		if opts[k]["id"] == policies.get(policy_id, ""):
			i = k
	policies[policy_id] = opts[(i + 1) % opts.size()]["id"]
	_update_targets()
	apply_mods()
	changed.emit()
	sim.stats_changed.emit()


# ---------- monthly ----------

func _on_month() -> void:
	if sim.width == 0 or approval.is_empty():
		return
	months += 1
	_money_flows()
	_season_and_river_reactions()
	for m in modifiers:
		m["months_left"] = int(m["months_left"]) - 1
	modifiers = modifiers.filter(func(m): return m["months_left"] > 0)
	_update_targets()
	var drift := float(_cfg().get("drift_per_month", 4))
	for id in approval:
		var old: float = approval[id]
		approval[id] = clampf(old + clampf(target[id] - old, -drift, drift), 0.0, 100.0)
		trend[id] = approval[id] - old
	apply_mods()
	_check_dismissal()
	_maybe_decision()
	changed.emit()


## Tribute, garrison pay, tariffs and Senate funding, shown in the Denarii breakdown.
func _money_flows() -> void:
	var st: Dictionary = sim.stats
	var tribute: float = sim.population * float(option("tribute").get("per_resident", 0.0))
	var military := float(option("military").get("monthly_cost", 0))
	var tariffs := (float(st.get("trade_in", 0)) + float(st.get("trade_out", 0))) * float(option("tariffs").get("tariff_rate", 0.0))
	var grant := senate_grant()
	sim.funds += tariffs + grant - tribute - military
	for pair in [["tariffs", tariffs, "income_by"], ["senate_grant", grant, "income_by"], ["tribute", tribute, "cost_by"], ["military", military, "cost_by"]]:
		if pair[1] > 0.0:
			st[pair[2]][pair[0]] = pair[1]
	st["income"] = int(st.get("income", 0)) + roundi(tariffs + grant)
	st["expense"] = int(st.get("expense", 0)) + roundi(tribute + military)


func senate_grant() -> float:
	var fx: Dictionary = _cfg().get("effects", {}).get("senate", {})
	var s: float = approval.get("senate", 50.0)
	var above := float(fx.get("grant_above", 55))
	return (s - 50.0) * float(fx.get("grant_per_point", 1.5)) if s >= above else 0.0


func _update_targets() -> void:
	for f in faction_defs():
		var sum := 0.0
		for c in Factors.contributions(sim, scenario, self, f):
			sum += c["value"]
		for m in modifiers:
			if m["faction"] == f["id"]:
				sum += float(m["amount"])
		target[f["id"]] = clampf(50.0 + sum, 0.0, 100.0)


## Immediate change plus a memory that keeps pulling the meter for a while.
func add_effects(effects: Dictionary, label: String, duration: int) -> void:
	for f in effects:
		if not approval.has(f):
			continue
		var amount := float(effects[f])
		approval[f] = clampf(approval[f] + amount, 0.0, 100.0)
		modifiers.append({"faction": f, "amount": amount, "months_left": duration, "label": label})
	apply_mods()
	changed.emit()


func _react(reaction_id: String, key: String) -> void:
	if reactions_done.has(key):
		return
	var r: Dictionary = _cfg().get("reactions", {}).get(reaction_id, {})
	if r.is_empty():
		return
	reactions_done[key] = true
	add_effects(r.get("effects", {}), r.get("label", reaction_id), int(r.get("months", 6)))
	sim.message.emit("%s: %s" % [r.get("label", ""), Decisions.hint({"factions": r.get("effects", {})})])


## Factions remember hungry or cold winters, full granaries, and what the river did.
func _season_and_river_reactions() -> void:
	if sim.population <= 0:
		return
	var prev := posmod(sim.month - 1, 12)   # the month that was just simulated
	var prev_season: String = Seasons.season(prev).get("id", "")
	var now_season: String = Seasons.season(sim.month).get("id", "")
	var prev_year: int = sim.year - 1 if sim.month == 0 else sim.year   # year of the month just simulated
	var winter_year: int = prev_year if prev >= 6 else prev_year - 1     # Dec 112 + Jan/Feb 113 = winter 112
	# A brand-new settlement isn't blamed for its first winter.
	var settled: bool = months > int(_cfg().get("reaction_grace_months", 9))
	if prev_season == "winter" and settled:
		if _someone_lacks("food") and sim.stock.get("food", 0.0) < 1.0:
			_react("winter_hunger", "hunger-%d" % winter_year)
		if _someone_lacks("firewood"):
			_react("winter_cold", "cold-%d" % winter_year)
	if now_season == "winter" and prev_season != "winter":
		var need: float = sim.population * Seasons.per_resident("food", sim.month) * 3.0
		if sim.stock.get("food", 0.0) >= need:
			_react("full_granaries", "full-%d" % sim.year)
	var lr: Dictionary = sim.last_river
	if not lr.is_empty():
		var key := "river-%d" % int(lr.get("year", 0))
		match lr.get("id", ""):
			"bad_flood":
				_react("flood_no_losses" if int(lr.get("lost", 0)) == 0 else "flood_losses", key)
			"good_flood":
				_react("good_flood", key)
			"drought":
				_react("drought", key)


func _someone_lacks(good: String) -> bool:
	for h in sim.buildings.values():
		if sim.type_of(h) == "house" and h["pop"] > 0 and Factors.house_wants(h, good) and not h.get(good, false):
			return true
	return false


# ---------- effects of approval ----------

func apply_mods() -> void:
	var fx: Dictionary = _cfg().get("effects", {})
	var m := {"tax_mult": float(option("tax_level").get("tax_mult", 1.0))}
	var p: float = approval.get("plebs", 50.0)
	var pfx: Dictionary = fx.get("plebs", {})
	if p < float(pfx.get("riot_below", 15)):
		m["extra_emigration"] = int(pfx.get("riot_emigration", 2))
	elif p < float(pfx.get("unrest_below", 30)):
		m["extra_emigration"] = int(pfx.get("unrest_emigration", 1))
	m["block_immigration"] = p < float(pfx.get("no_immigration_below", 20))
	var penalty := float(fx.get("merchants", {}).get("price_penalty_at_zero", 0.4)) * maxf(0.0, 50.0 - approval.get("merchants", 50.0)) / 50.0
	m["sell_mult"] = 1.0 - penalty
	m["buy_mult"] = 1.0 + penalty
	var v: float = minf(approval.get("veterans", 50.0), 50.0) / 50.0
	var vfx: Dictionary = fx.get("veterans", {})
	m["guard_reach_mult"] = lerpf(float(vfx.get("guard_reach_at_zero", 0.5)), 1.0, v)
	m["raid_mult"] = lerpf(float(vfx.get("raid_mult_at_zero", 1.5)), 1.0, v)
	sim.mods = m


func _check_dismissal() -> void:
	var fx: Dictionary = _cfg().get("effects", {}).get("senate", {})
	if approval.get("senate", 50.0) < float(fx.get("dismiss_below", 15)):
		senate_low_months += 1
		var warn: Dictionary = _cfg().get("dismissal_warning", {})
		if senate_low_months == 1 and not warn.is_empty() and not scenario.goals().is_empty():
			notice.emit(warn.get("title", "Warning"), warn.get("text", []), "red")
	else:
		senate_low_months = 0
	if senate_low_months >= int(fx.get("dismiss_months", 6)) and not scenario.goals().is_empty():
		scenario.fail("lose_dismissed", _cfg().get("dismissal_story", []))


func dismissal_months_left() -> int:
	var fx: Dictionary = _cfg().get("effects", {}).get("senate", {})
	return int(fx.get("dismiss_months", 6)) - senate_low_months


# ---------- decisions ----------

## Two timers: real decisions (yellow/red) every 8-12 months, minor green events every 4-6.
func _maybe_decision() -> void:
	if not decisions_enabled or scenario.result != "":
		return
	var fired := false
	if months >= next_decision:
		var ev := Decisions.pick(sim, self, false)
		if ev.is_empty():
			next_decision = months + 1   # nothing fits right now; try again next month
		else:
			trigger(ev)
			fired = true
	if months >= next_minor:
		if fired:
			next_minor = months + 1      # never two new events in the same month
			return
		var minor := Decisions.pick(sim, self, true)
		if minor.is_empty():
			next_minor = months + 1
		else:
			trigger(minor)


func trigger(ev: Dictionary) -> void:
	used_events.append(ev["id"])
	var minor := Decisions.is_minor(ev)
	var gap: Array = GameData.decisions.get("minor_interval_months" if minor else "interval_months", [4, 6] if minor else [8, 12])
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("%s-%d-gap-%s" % [sim.map_name, months, minor])
	var next := months + rng.randi_range(int(gap[0]), int(gap[1]))
	if minor:
		next_minor = next
	else:
		next_decision = next
	decision.emit(ev)


## ignored = the deadline passed and the event's default choice happened.
func choose(ev: Dictionary, index: int, ignored := false) -> void:
	var choice: Dictionary = ev["choices"][index]
	var label := "%s: %s" % [ev.get("title", ""), choice.get("label", "")]
	if ignored:
		label += " (no answer sent)"
	Decisions.apply(sim, self, choice.get("effects", {}), label)
	_update_targets()
	changed.emit()
	sim.stats_changed.emit()
	sim.map_changed.emit()


# ---------- explanations (used by the advisor) ----------

func faction_def(id: String) -> Dictionary:
	for f in faction_defs():
		if f["id"] == id:
			return f
	return {}


func trend_word(id: String) -> String:
	var t: float = trend.get(id, 0.0)
	if t > 0.5:
		return "rising"
	if t < -0.5:
		return "falling"
	return "steady"


func explain(id: String) -> Dictionary:
	var f := faction_def(id)
	_update_targets()
	var lines := [f.get("description", ""), "",
		"Heading towards %d (moves up to %d points a month)." % [roundi(target.get(id, 50.0)), int(_cfg().get("drift_per_month", 4))],
		"Why (50 is neutral):"]
	var parts := []
	for c in Factors.contributions(sim, scenario, self, f):
		parts.append([c["value"], "%s: %s" % [c["label"], c["detail"]]])
	for m in modifiers:
		if m["faction"] == id:
			parts.append([float(m["amount"]), "%s (%d more months)" % [m["label"], int(m["months_left"])]])
	parts.sort_custom(func(a, b): return absf(a[0]) > absf(b[0]))
	for p in parts:
		lines.append("   %+d  %s" % [roundi(p[0]), p[1]])
	if parts.is_empty():
		lines.append("   nothing yet")
	lines.append("")
	lines.append("Effect now: " + effect_text(id))
	return {"title": "%s: %d (%s)" % [f.get("name", id), roundi(approval.get(id, 50.0)), trend_word(id)], "lines": lines}


func effect_text(id: String) -> String:
	var fx: Dictionary = _cfg().get("effects", {}).get(id, {})
	var a: float = approval.get(id, 50.0)
	match id:
		"plebs":
			if a < float(fx.get("riot_below", 15)):
				return "riots - %d people leave every house each month, no newcomers" % int(fx.get("riot_emigration", 2))
			if a < float(fx.get("unrest_below", 30)):
				return "unrest - %d person leaves every house each month%s" % [int(fx.get("unrest_emigration", 1)), ", no newcomers" if a < float(fx.get("no_immigration_below", 20)) else ""]
			return "content - no unrest (below %d: people start leaving)" % int(fx.get("unrest_below", 30))
		"merchants":
			if a < 50.0:
				var pen: float = 1.0 - sim.mods.get("sell_mult", 1.0)
				return "worse trade prices - you sell %d%% cheaper and buy %d%% dearer" % [roundi(pen * 100), roundi(pen * 100)]
			return "fair trade prices"
		"veterans":
			if a < 50.0:
				return "guards patrol %d%% of normal reach; raids hit %d%% harder" % [roundi(sim.mods.get("guard_reach_mult", 1.0) * 100), roundi((sim.mods.get("raid_mult", 1.0) - 1.0) * 100)]
			return "guards at full strength"
		"senate":
			var grant := senate_grant()
			if a < float(fx.get("dismiss_below", 15)):
				return "DISMISSAL in %d months unless approval rises above %d!" % [dismissal_months_left(), int(fx.get("dismiss_below", 15))]
			if grant > 0.0:
				return "Rome sends %d denarii a month" % roundi(grant)
			return "no extra funding (above %d, Rome sends money every month)" % int(fx.get("grant_above", 55))
	return ""


## Low-approval warnings for the Alerts list.
func alerts(priorities: Dictionary) -> Array:
	var out := []
	var fx: Dictionary = _cfg().get("effects", {})
	if approval.get("senate", 50.0) < float(fx.get("senate", {}).get("dismiss_below", 15)):
		out.append({"text": "Senate furious (%d): dismissal in %d months!" % [roundi(approval["senate"]), dismissal_months_left()],
			"tile": null, "priority": int(priorities.get("senate_dismissal", 95))})
	for f in faction_defs():
		var a: float = approval.get(f["id"], 50.0)
		if a < 30.0 and not (f["id"] == "senate" and a < float(fx.get("senate", {}).get("dismiss_below", 15))):
			out.append({"text": "%s unhappy (%d): %s" % [f["name"], roundi(a), effect_text(f["id"])],
				"tile": null, "priority": int(priorities.get("faction_low", 78))})
	return out


# ---------- save / load ----------

func to_dict() -> Dictionary:
	return {"approval": approval, "trend": trend, "policies": policies, "modifiers": modifiers,
		"flags": flags, "used_events": used_events, "months": months, "next_decision": next_decision, "next_minor": next_minor,
		"senate_low_months": senate_low_months, "reactions_done": reactions_done,
		"decisions_enabled": decisions_enabled}


func from_dict(d: Dictionary) -> void:
	reset(scenario.data)   # defaults first; older saves have no politics
	if d.is_empty():
		return
	for id in d.get("approval", {}):
		approval[id] = float(d["approval"][id])
	for id in d.get("trend", {}):
		trend[id] = float(d["trend"][id])
	for id in d.get("policies", {}):
		policies[id] = d["policies"][id]
	modifiers = d.get("modifiers", [])
	flags = d.get("flags", {})
	used_events = d.get("used_events", [])
	months = int(d.get("months", 0))
	next_decision = int(d.get("next_decision", months + 3))
	next_minor = int(d.get("next_minor", months + 2))
	senate_low_months = int(d.get("senate_low_months", 0))
	reactions_done = d.get("reactions_done", {})
	decisions_enabled = d.get("decisions_enabled", true)
	_update_targets()
	apply_mods()
	changed.emit()
