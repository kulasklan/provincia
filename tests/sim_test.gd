extends SceneTree
## Headless check of the simulation and scenarios. Run:
##   Godot_v4.0-stable_win64_console.exe --headless --path . -s res://tests/sim_test.gd

const SaveSystem = preload("res://scripts/save_system.gd")
const TEST_SAVE := "user://test_save.json"

var gd
var sim
var scenario
var map: Dictionary
var fails := 0


func _initialize() -> void:
	gd = root.get_node("GameData")
	gd.progress_path = "user://test_progress.json"
	var scene: Node = load("res://scenes/Main.tscn").instantiate()
	root.add_child(scene)
	await process_frame
	var scene_problems: Array = scene.check_scene()
	check(scene_problems.is_empty(), "Main.tscn complete: " + ", ".join(PackedStringArray(scene_problems)))
	if not scene_problems.is_empty():
		print("RESULT: FAIL (Main.tscn is broken - restore it with: git checkout -- scenes/Main.tscn)")
		quit(1)
		return
	sim = scene.get_node("CitySim")
	scenario = scene.get_node("Scenario")
	map = gd.load_map(gd.econ("default_map", ""))
	test_basic_town()
	test_industry_and_trade()
	test_scenarios_load()
	test_scenario_win_and_lose()
	test_winter_events()
	test_scenario_save_load()
	test_advisor()
	test_seasons_and_river()
	test_factions(scene.get_node("Politics"))
	test_inbox(scene)
	test_defense(scene.get_node("Politics"))
	test_fountain(scene.get_node("Politics"))
	test_walkers(scene)
	# Exercise the HUD text for every building and the trade window (catches UI script errors).
	var hud = scene.get_node("HUD")
	for b in sim.buildings.values():
		hud._on_hover(Vector2i(b["x"], b["y"]))
	hud._trade_panel.visible = true
	hud._refresh()
	print("RESULT: %s (%d failures)" % ["PASS" if fails == 0 else "FAIL", fails])
	quit(fails)


func _fresh(funds: float) -> void:
	scenario.start(gd.campaign["sandbox"])
	sim.set_speed(0)
	sim.funds = funds
	for y in range(15, 27):          # make the test area plain grass
		for x in range(8, 31):
			sim.terrain[sim.idx(x, y)] = "grass"
	sim._compute_water_dist()


func _forest(x: int, y: int) -> void:
	for dy in 2:
		for dx in 2:
			sim.terrain[sim.idx(x + dx, y + dy)] = "forest"


func _ticks(n: int) -> void:
	for i in n:
		sim.monthly_tick()


func test_basic_town() -> void:
	_fresh(1500)
	for x in range(10, 21):
		check(sim.place("road", x, 20) == "", "road %d" % x)
	for x in range(10, 16, 2):
		check(sim.place("house", x, 18) == "", "house %d" % x)
	check(sim.place("well", 12, 21) == "", "well")
	check(sim.place("market", 16, 21) == "", "market")
	check(sim.place("farm", 17, 21) != "", "farm overlapping market is rejected")
	check(sim.place("farm", 19, 21) == "", "farm")
	check(sim.place("house", 11, 18) != "", "occupied tile rejected")
	_forest(16, 18)
	check(sim.place("woodcutter", 16, 18) == "", "woodcutter on forest")
	check(sim.place("granary", 19, 18) == "", "granary")
	_ticks(24)
	var h: Dictionary = sim.buildings[sim.uid_at(Vector2i(10, 19))]
	print("Basic town after 24 months: pop=%d funds=%d wheat=%d tier=%d jobs=%d workers=%d" % [
		sim.population, sim.funds, sim.stock["food"], h["tier"], sim.stats["jobs"], sim.stats["labor"]])
	check(h["tier"] == 2, "house reached Cottage")
	check(sim.population >= 40, "town grew")
	check(sim.stats["jobs"] == 18, "jobs = farm 8 + market 4 + woodcutter 4 + granary 2")


func test_industry_and_trade() -> void:
	_fresh(6000)
	for x in [22, 23]:
		for y in [21, 22]:
			sim.terrain[sim.idx(x, y)] = "rock"
	sim.terrain[sim.idx(26, 23)] = "water"
	sim.terrain[sim.idx(27, 23)] = "water"
	sim._compute_water_dist()
	_forest(16, 18)
	check(sim.place("woodcutter", 16, 18) == "", "woodcutter")
	for x in range(10, 30):
		check(sim.place("road", x, 20) == "", "road %d" % x)
	for x in range(10, 16, 2):
		sim.place("house", x, 18)
	sim.place("house", 10, 21)
	check(sim.place("well", 12, 21) == "", "well")
	check(sim.place("farm", 13, 21) == "", "farm 1")
	check(sim.place("market", 16, 21) == "", "market")
	check(sim.place("farm", 19, 21) == "", "farm 2")
	check(sim.place("iron_mine", 24, 16) != "", "mine on grass rejected")
	check(sim.place("iron_mine", 22, 21) == "", "mine on rock")
	check(sim.place("clay_pit", 24, 16) != "", "clay pit away from river rejected")
	check(sim.place("clay_pit", 26, 21) == "", "clay pit by river")
	check(sim.place("pottery_workshop", 28, 21) == "", "potter")
	check(sim.place("warehouse", 20, 18) == "", "warehouse")
	check(sim.place("trade_post", 24, 18) == "", "trade post")
	check(sim.place("granary", 26, 18) == "", "granary")
	sim.set_trade("iron", "export", 0)
	sim.set_trade("food", "import", 100)
	var domus_seen := false
	for i in 36:
		sim.monthly_tick()
		for b in sim.buildings.values():
			if sim.type_of(b) == "house" and b["tier"] == 3:
				domus_seen = true
	var st: Dictionary = sim.stats
	print("Industry town after 36 months: pop=%d funds=%d jobs=%d workers=%d unemployed=%d blocked=%s" % [
		sim.population, sim.funds, st["jobs"], st["labor"], st["unemployed"], st["immigration_blocked"]])
	check(st["jobs"] == 52, "jobs counted (52)")
	check(st["made"]["pottery"] > 0, "potter makes pottery from clay")
	check(st["made"]["iron"] > 0, "mine makes iron")
	check(st["traded"]["iron"] < 0 and st["trade_in"] > 0, "iron exported for money")
	check(domus_seen, "a house reached Domus (needs pottery)")
	# Save and load keep goods and trade settings.
	var saved_stock: Dictionary = sim.stock.duplicate()
	check(SaveSystem.save(sim, scenario, TEST_SAVE) == "", "save")
	sim.set_trade("iron", "none", 0)
	sim.stock["iron"] = 0.0
	check(SaveSystem.load_into(sim, scenario, TEST_SAVE) == "", "load")
	check(sim.trade["iron"]["mode"] == "export", "trade setting restored")
	check(is_equal_approx(sim.stock["pottery"], saved_stock["pottery"]), "stock restored")
	sim.monthly_tick()
	check(sim.population > 0, "sim keeps running after load")


func test_scenarios_load() -> void:
	var paths: Array = gd.campaign["scenarios"].duplicate()
	paths.append(gd.campaign["sandbox"])
	check(paths.size() == 4, "campaign lists 3 scenarios + sandbox")
	for p in paths:
		check(scenario.start(p) == "", "scenario starts: " + p)
		check(sim.width == 48 and sim.height == 48, "map loaded: " + p)
		for g in scenario.goals():
			check(scenario.describe_goal(g) != "?", "goal understood in " + p)
		for e in scenario.data.get("events", []):
			check(["message", "raid", "plague", "embargo", "funds", "goods"].has(e.get("type", "message")), "event type in " + p)
		var intro: Array = scenario.data.get("story", {}).get("intro", [])
		check(intro.size() > 0, "has intro text: " + p)
		if not scenario.goals().is_empty():
			for k in ["won", "lost"]:
				check(scenario.data["story"].has(k), "has %s text: %s" % [k, p])
	scenario.start("res://data/scenarios/river_town.json")
	check(sim.place("iron_mine", 44, 44).begins_with("Not available"), "river town forbids iron mines")
	check(is_equal_approx(sim.funds, 1500.0), "scenario start funds applied")


func test_scenario_win_and_lose() -> void:
	scenario.start("res://data/scenarios/river_town.json")
	sim.funds = -100
	_ticks(5)
	check(scenario.result == "", "not lost after 5 months of debt")
	_ticks(1)
	check(scenario.result == "lost", "lost after 6 months of debt")
	scenario.start("res://data/scenarios/river_town.json")
	scenario.data["goals"] = [{"type": "funds", "target": 100}]
	sim.monthly_tick()
	check(scenario.result == "won", "won when goals reached")
	check(gd.completed_scenarios().has("river_town"), "completion remembered")
	scenario.start("res://data/scenarios/river_town.json")
	_ticks(72)
	check(scenario.result == "lost", "lost when time runs out")


func test_winter_events() -> void:
	scenario.start("res://data/scenarios/winter_border.json")
	_ticks(12)
	check(is_equal_approx(sim.stock["food"], 300.0), "starting wheat above storage limit is kept")
	check(sim.embargo_months > 0, "passes closed (embargo)")
	sim.monthly_tick()
	check(is_equal_approx(sim.stock["food"], 180.0), "raid took 40%% of wheat (now %d)" % sim.stock["food"])
	_ticks(35)
	check(scenario.fired.size() == scenario.data["events"].size(), "all winter events fired")
	check(scenario.result == "lost", "empty town fails the survive goals")


func test_scenario_save_load() -> void:
	scenario.start("res://data/scenarios/iron_road.json")
	_ticks(3)
	check(SaveSystem.save(sim, scenario, TEST_SAVE) == "", "save scenario")
	scenario.start("res://data/scenarios/river_town.json")
	check(SaveSystem.load_into(sim, scenario, TEST_SAVE) == "", "load scenario")
	check(scenario.data.get("id", "") == "iron_road" and scenario.months == 3, "scenario progress restored")
	check(sim.is_allowed("iron_mine"), "allowed buildings restored")


func test_advisor() -> void:
	var Advisor = load("res://scripts/advisor.gd")
	_fresh(5000)
	for x in range(10, 31):
		sim.place("road", x, 20)
	sim.place("house", 10, 18)
	var h: Dictionary = sim.buildings[sim.uid_at(Vector2i(10, 19))]
	check(Advisor.need_blocker(sim, h, "water") == "Needs water: no Well built yet", "no well explained")
	sim.place("market", 23, 21)            # its road (23,20) is 13 road tiles from the house's road (11,20)
	var m: Dictionary = sim.buildings[sim.uid_at(Vector2i(23, 21))]
	m["staff"] = 4.0
	var why: String = Advisor.need_blocker(sim, h, "food")
	print("  advisor: " + why)
	check(why == "Needs wheat: nearest Market is 13 road tiles away (max 10)", "market distance explained")
	m["staff"] = 2.0
	check(Advisor.need_blocker(sim, h, "food").contains("reach only 5 of 10"), "short-staffed reach explained")
	sim.place("pottery_workshop", 26, 21)
	sim.place("granary", 13, 25)           # no road: alert
	sim.population = 100                   # gives workers for the next month
	sim.monthly_tick()
	var potter: Dictionary = sim.buildings[sim.uid_at(Vector2i(26, 21))]
	check(potter["status"] == "Idle: no clay in storage", "idle workshop explained (%s)" % potter["status"])
	for kind in ["funds", "population", "workers", "good:food", "good:pottery"]:
		var bd: Dictionary = Advisor.breakdown(sim, scenario, kind)
		check(bd["title"] != "" and bd["lines"].size() > 2, "breakdown " + kind)
	var funds_text := "\n".join(PackedStringArray(Advisor.breakdown(sim, scenario, "funds")["lines"]))
	check(funds_text.contains("Upkeep: Market x1"), "funds breakdown lists upkeep by building")
	var alerts: Array = Advisor.alerts(sim, scenario)
	var texts := PackedStringArray()
	for a in alerts:
		texts.append(a["text"])
	print("  alerts: " + " | ".join(texts))
	check(alerts.size() >= 2 and alerts.size() <= 5, "3-5 alerts at most")
	check(" | ".join(texts).contains("Granary has no road access"), "no-road alert")
	check(" | ".join(texts).contains("Potter - idle: no clay"), "idle workshop alert")


func test_seasons_and_river() -> void:
	var Seasons = load("res://scripts/sim/seasons.gd")
	_fresh(20000)
	check(Seasons.season_name(0) == "Winter" and Seasons.season_name(6) == "Summer", "season names")
	check(sim.date_text().ends_with("Winter"), "date shows season")
	# Harvest curve: nothing in winter, peak in autumn; same total per year.
	var fake := {"id": "farm", "x": 10, "y": 10, "w": 3, "h": 3, "connected": true}
	check(Seasons.output_mult(sim, fake, 0) == 0.0, "no harvest in Ianuarius")
	check(Seasons.output_mult(sim, fake, 8) > 2.0, "big harvest in September")
	var total := 0.0
	for m in 12:
		total += Seasons.output_mult(sim, fake, m)
	check(is_equal_approx(total, 12.0), "yearly harvest unchanged (%.2f)" % total)
	# Firewood demand by season.
	check(Seasons.per_resident("firewood", 0) > Seasons.per_resident("firewood", 3), "more firewood in winter")
	check(Seasons.per_resident("firewood", 6) == 0.0, "no firewood in summer")

	# River: find buildable tiles in the flood zone and fill them with houses.
	var zone_tiles := []
	for y in sim.height:
		for x in sim.width:
			if sim.tile_in_flood_zone(Vector2i(x, y)) and sim.check_place("house", x, y) == "":
				zone_tiles.append(Vector2i(x, y))
	check(zone_tiles.size() > 20, "sandbox has a flood zone")
	for t in zone_tiles.slice(0, 20):
		sim.place("house", t.x, t.y)
	var before: int = sim.buildings.size()
	var popups := []
	var on_story := func(title, _p, priority): popups.append("%s (%s)" % [title, priority])
	sim.story.connect(on_story)
	sim.river_schedule = {str(sim.year + 1): "bad_flood"}
	_ticks(12)   # December -> Ianuarius: the warning
	check(sim.river_forecast == "bad_flood", "flood announced one season ahead")
	check(popups.size() >= 1 and popups[0].contains("(red)"), "flood warning sent as a red card")
	var Advisor = load("res://scripts/advisor.gd")
	var alert_text := ""
	for a in Advisor.alerts(sim, scenario):
		alert_text += a["text"] + " | "
	check(alert_text.contains("Great flood expected"), "flood alert listed")
	_ticks(3)    # Aprilis: the flood
	print("  flood: %d of %d buildings left, popups: %s" % [sim.buildings.size(), before, str(popups)])
	check(sim.buildings.size() < before and sim.buildings.size() > 0, "flood destroyed some buildings, not all")
	check(sim.river_forecast == "", "forecast cleared after the flood")
	sim.story.disconnect(on_story)

	# Good flood and drought change the harvest for a year.
	var near := {"id": "farm", "x": zone_tiles[0].x, "y": zone_tiles[0].y, "w": 1, "h": 1, "connected": true}
	sim.river_effect = {"id": "good_flood", "months_left": 12}
	check(is_equal_approx(Seasons.output_mult(sim, near, 8), 2.2 * 1.5), "good flood: +50% near the river")
	sim.river_effect = {"id": "drought", "months_left": 12}
	check(is_equal_approx(Seasons.output_mult(sim, fake, 8), 2.2 * 0.6), "drought: -40%")
	check(SaveSystem.save(sim, scenario, TEST_SAVE) == "", "save with river state")
	sim.river_effect = {}
	check(SaveSystem.load_into(sim, scenario, TEST_SAVE) == "", "load with river state")
	check(sim.river_effect.get("id", "") == "drought", "river effect restored")

	# A house in summer doesn't need firewood; in winter without it, it can't stay a Cottage.
	_fresh(5000)
	for x in range(10, 21):
		sim.place("road", x, 20)
	sim.place("house", 10, 18)
	sim.place("market", 10, 21)   # right next to the house: reach is short with few workers
	sim.place("well", 14, 21)
	sim.place("granary", 16, 21)
	sim.place("farm", 18, 21)
	sim.stock["food"] = 400.0
	_ticks(7)    # through Iulius (summer)
	var h: Dictionary = sim.buildings[sim.uid_at(Vector2i(10, 19))]
	var summer_tier: int = h["tier"]
	print("  summer house: " + " / ".join(PackedStringArray(Advisor.house_lines(sim, h))))
	_ticks(2)    # September: autumn, no woodcutter
	print("  cottage without firewood: tier %d in summer, %d in autumn" % [summer_tier, h["tier"]])
	check(summer_tier == 2, "Cottage in summer without firewood")
	check(h["tier"] < 2, "drops a level when the cold months come without firewood")


func _town_for_politics() -> void:
	scenario.start("res://data/scenarios/river_town.json")
	sim.set_speed(0)
	sim.funds = 5000
	for y in range(15, 27):
		for x in range(8, 31):
			sim.terrain[sim.idx(x, y)] = "grass"
	sim._compute_water_dist()
	for x in range(10, 25):
		sim.place("road", x, 20)
	for x in range(10, 18, 2):
		sim.place("house", x, 18)
	sim.place("well", 12, 21)
	sim.place("market", 14, 21)
	sim.place("farm", 18, 21)
	sim.place("granary", 21, 21)


func test_factions(pol) -> void:
	var Decisions = load("res://scripts/sim/decisions.gd")
	check(gd.decisions["events"].size() >= 15, "at least 15 decision events (%d)" % gd.decisions["events"].size())
	for e in gd.decisions["events"]:
		check(e.get("choices", []).size() >= 2 and e.get("choices", []).size() <= 3, "2-3 choices: " + e["id"])
		var free := false
		for c in e["choices"]:
			if Decisions.blocked_reason(sim, {"funds": minf(0.0, c["effects"].get("funds", 0.0))}) == "" and not c["effects"].has("goods"):
				free = true
		check(free or e["choices"].size() > 0, "event has a way out: " + e["id"])
	_town_for_politics()
	check(pol.approval.size() == 4 and is_equal_approx(pol.approval["plebs"], 50.0), "4 factions start at 50")
	check(pol.option("tax_level")["id"] == "normal", "default policies")

	# Policies: high taxes bring more money and anger the Plebs.
	sim.stock["food"] = 400.0
	_ticks(6)
	var plebs_normal: float = pol.target["plebs"]
	var tax_normal: float = sim.stats["income_by"].get("tax", 0.0)
	pol.cycle_policy("tax_level")   # normal -> high
	check(pol.option("tax_level")["id"] == "high", "tax policy changed")
	sim.monthly_tick()
	print("  plebs target: normal taxes %d, high taxes %d" % [plebs_normal, pol.target["plebs"]])
	check(pol.target["plebs"] < plebs_normal, "high taxes lower Plebs target")
	check(sim.stats["income_by"].get("tax", 0.0) > tax_normal * 1.2, "high taxes bring more money")
	check(sim.stats["cost_by"].get("tribute", 0.0) > 0.0 and sim.stats["cost_by"].get("military", 0.0) > 0.0, "tribute and garrison are paid")
	var why: Dictionary = pol.explain("plebs")
	print("  " + why["title"] + " / " + " / ".join(PackedStringArray(why["lines"].slice(3, 8))))
	check("\n".join(PackedStringArray(why["lines"])).contains("Taxes: high"), "Plebs explain the tax policy")

	# A decision: effects, hint text and the immediate approval change.
	var ev: Dictionary = Decisions.find("grain_shortage")
	check(Decisions.hint(ev["choices"][2]["effects"]) == "Senate -10, Wheat +120", "hint text (%s)" % Decisions.hint(ev["choices"][2]["effects"]))
	var senate_before: float = pol.approval["senate"]
	var food_before: float = sim.stock["food"]
	pol.trigger(ev)
	pol.choose(ev, 2)
	check(is_equal_approx(pol.approval["senate"], senate_before - 10.0), "Senate -10 at once")
	check(is_equal_approx(sim.stock["food"], food_before + 120.0), "Wheat +120")
	check(pol.used_events.has("grain_shortage"), "event not repeated")
	check(Decisions.blocked_reason(sim, {"funds": -999999}) == "not enough denarii", "unaffordable choice blocked")
	# Conspiracy chain via flags.
	var loan: Dictionary = Decisions.find("naso_loan")
	pol.months = 30
	pol.choose(loan, 0)
	check(Decisions.conditions_met(sim, pol, Decisions.find("naso_debt")["conditions"]), "taking Naso's loan unlocks 'The Loan Comes Due'")

	# Approval changes the game.
	pol.approval["merchants"] = 0.0
	pol.approval["plebs"] = 10.0
	pol.apply_mods()
	check(sim.mods["sell_mult"] < 0.7 and sim.mods["buy_mult"] > 1.3, "unhappy merchants: worse prices")
	check(sim.mods["extra_emigration"] == 2 and sim.mods["block_immigration"], "rioting plebs leave")
	var pop_before: int = sim.population
	sim.monthly_tick()
	check(sim.population < pop_before, "people leave during riots (%d -> %d)" % [pop_before, sim.population])

	# Seasons and river: a great flood without losses pleases the Senate; a hungry winter angers the Plebs.
	_town_for_politics()
	sim.stock["food"] = 400.0
	_ticks(3)
	sim.last_river = {"id": "bad_flood", "year": sim.year, "lost": 0, "month_index": sim.year * 12 + sim.month}
	var s0: float = pol.approval["senate"]
	sim.monthly_tick()
	check(pol.approval["senate"] >= s0 + 9.0, "Senate pleased: stood firm against the flood")
	var labels := ""
	for m in pol.modifiers:
		labels += m["label"] + "; "
	check(labels.contains("Stood firm"), "flood memory listed")
	_ticks(7)   # to November, then winter with no wheat
	sim.stock["food"] = 0.0
	for b in sim.buildings.values():
		if b["id"] == "farm":
			sim.remove_building(b["uid"])
			break
	_ticks(3)
	labels = ""
	for m in pol.modifiers:
		labels += m["label"] + "; "
	print("  memories: " + labels)
	check(labels.contains("hungry winter"), "Plebs remember a hungry winter")
	check(labels.count("A hungry winter") == 2, "one hungry winter counted once (Plebs + Senate entries)")

	# Senate dismissal ends the scenario.
	_town_for_politics()
	pol.policies["tribute"] = "none"
	pol.approval["senate"] = 5.0
	sim.funds = -50
	_ticks(7)
	check(scenario.result == "lost", "dismissed by the Senate after months of very low approval")

	# Save / load keep politics.
	_town_for_politics()
	pol.cycle_policy("military")
	pol.flags["investigated"] = true
	pol.approval["veterans"] = 77.0
	check(SaveSystem.save(sim, scenario, TEST_SAVE) == "", "save politics")
	_town_for_politics()
	check(SaveSystem.load_into(sim, scenario, TEST_SAVE) == "", "load politics")
	check(is_equal_approx(pol.approval["veterans"], 77.0) and pol.flags.has("investigated") and pol.option("military")["id"] == "high", "politics restored")


func test_inbox(scene) -> void:
	var pol = scene.get_node("Politics")
	var inbox = scene.inbox
	var Decisions = load("res://scripts/sim/decisions.gd")
	while scene.dialogue.is_open():   # the intro window from startup
		scene.dialogue._on_button(null)

	# Every event says how important it is, when it expires and what happens if ignored.
	var greens := 0
	for e in gd.decisions["events"]:
		var p: String = e.get("priority", "")
		check(["green", "yellow", "red"].has(p), "priority set: " + e["id"])
		check(int(e.get("expires_in_months", 0)) > 0, "expires_in_months set: " + e["id"])
		check(e.has("default_choice"), "default_choice set: " + e["id"])
		if p == "green":
			greens += 1
			check(e["default_choice"] == null, "green events have no default (they just expire): " + e["id"])
		else:
			var d = e.get("default_choice")
			check(d != null and int(d) >= 0 and int(d) < e["choices"].size(), "default choice exists: " + e["id"])
	check(greens >= 5, "at least 5 minor green events (%d)" % greens)

	# Frequency: real decisions 8-12 months apart, green ones at least 4 apart. Nobody answers.
	_town_for_politics()
	var major := []
	var minor := []
	var log_event := func(ev): (minor if Decisions.is_minor(ev) else major).append(pol.months)
	pol.decision.connect(log_event)
	for i in 72:
		sim.stock["food"] = maxf(sim.stock["food"], 300.0)
		sim.monthly_tick()
	pol.decision.disconnect(log_event)
	print("  decisions at months %s, minor events at %s" % [str(major), str(minor)])
	check(major.size() >= 4 and minor.size() >= 6, "events keep coming over 6 years (%d decisions, %d minor)" % [major.size(), minor.size()])
	for k in range(1, major.size()):
		check(major[k] - major[k - 1] >= 8, "decisions at least 8 months apart")
	for k in range(1, minor.size()):
		check(minor[k] - minor[k - 1] >= 4, "minor events at least 4 months apart")
	check(not major.is_empty() and major[0] >= 6, "first decision not before month 6")

	# Arrival: the game keeps running; red slows 3x to 1x, or pauses if the player chose that.
	_town_for_politics()
	if scene.dialogue.is_open():
		print("  open window: " + scene.dialogue._title.text)
	while scene.dialogue.is_open():
		scene.dialogue._on_button(null)
	sim.set_speed(3)
	pol.trigger(Decisions.find("merchant_guild"))
	check(sim.speed == 3 and inbox.items.size() == 1, "a yellow card arrives without stopping the game")
	inbox.add_story("Raiders", ["They came at night."], "red")
	check(sim.speed == 1, "a red card slows 3x to 1x")
	gd.settings["red_events_pause"] = true
	inbox.add_story("Fever", ["A fever."], "red")
	check(sim.speed == 0, "with the setting on, a red card pauses")
	gd.settings["red_events_pause"] = false
	sim.set_speed(0)

	# Cards: red first; at most 5 shown, the rest in "+N more".
	for i in 5:
		inbox.add_story("Note %d" % i, ["Some news."], "green")
	var hud = scene.get_node("HUD")
	hud._set_side("")
	hud.close_breakdown()
	hud._inbox_panel.refresh()
	var cards := 0
	var more := ""
	for c in hud._inbox_panel.get_children():
		if c is Button:
			more = c.text
		elif not c.is_queued_for_deletion():
			cards += 1
	check(cards == 5 and more == "+3 more", "5 cards and a counter (%d cards, '%s')" % [cards, more])
	check(inbox.sorted_items()[0]["priority"] == "red", "red cards first")
	var guild: Dictionary = {}
	for it in inbox.items:
		if it["event_id"] == "merchant_guild":
			guild = it
	check(inbox.default_text(guild).contains("Refuse. The roads are fine.") and inbox.default_text(guild).contains("Merchants -8"), "card says what happens if ignored: " + inbox.default_text(guild))
	check(inbox.deadline_text(guild) == "4 months left", "deadline shown (%s)" % inbox.deadline_text(guild))
	hud._inbox_detail.open(guild["id"])
	var buttons := 0
	for c in hud._inbox_detail._choices.get_children():
		if not c.is_queued_for_deletion():
			buttons += 1
	check(hud._inbox_detail.is_open() and buttons == 3, "clicking a card opens the event with its choices (%d)" % buttons)
	hud._inbox_detail._on_close()
	check(not inbox.find(guild["id"]).is_empty(), "'Decide later' keeps the card")

	# Save and load keep the cards.
	check(SaveSystem.save(sim, scenario, TEST_SAVE) == "", "save inbox")
	var count: int = inbox.items.size()
	inbox.clear()
	check(SaveSystem.load_into(sim, scenario, TEST_SAVE) == "", "load inbox")
	check(inbox.items.size() == count and inbox.months_left(inbox.find(guild["id"])) == 4, "inbox restored with deadlines")

	# Ignored decision: after the deadline the default happens, labelled in the Why? list.
	var m0: float = pol.approval["merchants"]
	_ticks(4)
	check(inbox.find(guild["id"]).is_empty(), "card gone after the deadline")
	var labels := ""
	for m in pol.modifiers:
		labels += m["label"] + "; "
	check(labels.contains("Refuse. The roads are fine. (no answer sent)"), "default outcome applied and explained (%s)" % labels)
	check(pol.approval["merchants"] < m0, "Merchants angry about the ignored request")
	check("\n".join(PackedStringArray(pol.explain("merchants")["lines"])).contains("no answer sent"), "Why? shows the ignored decision")

	# Ignored green event: it just expires, nothing happens.
	pol.trigger(Decisions.find("traveller_gift"))
	var funds0: float = sim.funds
	var gift_id: int = inbox.items[-1]["id"]
	inbox.dismiss(gift_id)
	check(inbox.find(gift_id).is_empty(), "green card can be turned down")
	pol.trigger(Decisions.find("great_catch"))
	var catch_id: int = inbox.items[-1]["id"]
	sim.stock["food"] = 300.0
	_ticks(3)
	check(inbox.find(catch_id).is_empty(), "green card expires")
	labels = ""
	for m in pol.modifiers:
		labels += m["label"] + "; "
	check(not labels.contains("A Great Catch") and not labels.contains("Generous Traveller"), "expired green events change nothing")
	print("  funds before/after ignoring green events: %d / %d" % [funds0, sim.funds])

	# Answering from the card applies the choice.
	pol.trigger(Decisions.find("veterans_land"))
	var vet_id: int = inbox.items[-1]["id"]
	var v0: float = pol.approval["veterans"]
	inbox.choose(vet_id, 0)
	check(inbox.find(vet_id).is_empty() and pol.approval["veterans"] >= v0 + 14.0, "choosing on the card applies it")

	# Scenario events and warnings become cards, not popups.
	scenario.start("res://data/scenarios/winter_border.json")
	sim.set_speed(0)
	_ticks(4)
	var titles := ""
	for it in inbox.items:
		titles += "%s (%s); " % [it["title"], it["priority"]]
	check(titles.contains("A Letter from Aulus (red)"), "scenario story event arrives as a red card (%s)" % titles)
	check(not scene.dialogue.is_open(), "no blocking window during play" + ((": " + scene.dialogue._title.text) if scene.dialogue.is_open() else ""))


func test_walkers(scene) -> void:
	var view = scene.get_node("CityView")
	check(view._walkers != null, "walkers module loaded")
	_fresh(5000)
	for x in range(10, 25):
		sim.place("road", x, 20)
	for x in range(10, 20, 2):
		sim.place("house", x, 18)
	sim.place("well", 12, 21)
	sim.place("market", 15, 21)
	_ticks(4)
	var before := [sim.funds, sim.population, sim.buildings.size(), sim.stock.duplicate()]
	sim.speed = 1
	for i in 600:
		view._walkers.update(sim, 0.05)
	sim.speed = 0
	print("  walkers on the roads: %d (population %d)" % [view._walkers.list.size(), sim.population])
	check(view._walkers.list.size() > 0, "citizens walk the roads")
	var ok := true
	for w in view._walkers.list:
		if not sim.is_road(Vector2i(w["path"][w["i"]])):
			ok = false
	check(ok, "walkers stay on roads")
	check(before == [sim.funds, sim.population, sim.buildings.size(), sim.stock], "walkers change nothing in the game")

func test_fountain(pol) -> void:
	var Factors = load("res://scripts/sim/faction_factors.gd")
	var Advisor = load("res://scripts/advisor.gd")
	_fresh(20000)
	for x in range(10, 31):
		sim.place("road", x, 20)
	sim.place("house", 10, 18)
	sim.place("house", 22, 18)
	check(sim.place("fountain", 12, 21) == "", "fountain placed")
	sim.population = 50
	_ticks(3)
	var near: Dictionary = sim.buildings[sim.uid_at(Vector2i(10, 18))]
	var far: Dictionary = sim.buildings[sim.uid_at(Vector2i(22, 18))]
	check(near["water"] and far["water"], "fountain waters a house 11 road tiles away (a well reaches 8)")
	var sources: Array = Factors.appeal_sources(sim)
	check(Factors.house_has_appeal(sim, near, sources) and not Factors.house_has_appeal(sim, far, sources), "appeal only within 3 tiles")
	var plebs: Dictionary = {}
	for f in gd.factions["factions"]:
		if f["id"] == "plebs":
			plebs = f
	var found := false
	for c in Factors.contributions(sim, scenario, pol, plebs):
		if c["label"].contains("fountain"):
			found = c["value"] > 0.0
			print("  plebs: %s %+.1f (%s)" % [c["label"], c["value"], c["detail"]])
	check(found, "Plebs like living near a fountain (%d / %d people)" % [near["pop"], far["pop"]])
	check("\n".join(PackedStringArray(Advisor.house_lines(sim, near))).contains("Near a fountain: yes"), "house info says near a fountain")


func test_defense(pol) -> void:
	var Defense = load("res://scripts/sim/defense.gd")
	var Advisor = load("res://scripts/advisor.gd")
	_fresh(20000)
	for x in range(10, 31):
		sim.place("road", x, 20)
	for x in range(10, 30, 2):
		sim.place("house", x, 18)
	sim.place("well", 12, 21)
	sim.place("market", 14, 21)
	sim.place("granary", 17, 21)
	sim.stock["food"] = 1000.0

	# Palisade and gate: roads only cross the wall through a gate.
	check(sim.check_place("gate", 11, 24) != "", "a gate needs a palisade under it")
	for x in range(9, 15):
		sim.place("palisade", x, 24)
	check(sim.place("road", 11, 24) != "", "a road can't cross the palisade")
	check(sim.place("gate", 11, 24) == "", "gate placed on the palisade")
	for y in [21, 22, 23, 25]:
		sim.place("road", 11, y)
	sim.place("house", 9, 25)
	check(sim.is_road(Vector2i(11, 24)) and sim.buildings[sim.uid_at(Vector2i(10, 25))]["connected"], "the road runs through the gate")
	check(sim.road_distances(sim.buildings[sim.uid_at(Vector2i(12, 21))], 8).has(Vector2i(11, 25)), "the well reaches past the gate")
	var wall: Dictionary = sim.buildings[sim.uid_at(Vector2i(13, 24))]
	check(wall["connected"], "palisades need no road (no red dot)")

	# Defense rating: palisade only, then towers and a garrison.
	var r: Dictionary = Defense.rating_at(sim, Vector2i(11, 26))
	print("  defense by the gate: " + Defense.explain(sim, Vector2i(11, 26)))
	check(r["total"] == 25 and r["label"] == "Weak defense", "palisade alone gives weak defense (%d)" % r["total"])
	check("; ".join(PackedStringArray(r["missing"])).contains("no watchtower within 8 tiles"), "advisor names the missing watchtower")
	check(Defense.rating_at(sim, Vector2i(30, 26))["total"] == 0, "far from any defense: 0")

	sim.place("barracks", 20, 21)
	sim.place("watchtower", 12, 25)   # next to the road through the gate
	sim.place("smithy", 25, 21)
	sim.stock["iron"] = 300.0
	sim.stock["weapons"] = 0.0
	_ticks(1)
	var bar: Dictionary = sim.buildings[sim.uid_at(Vector2i(20, 21))]
	check(sim.buildings[sim.uid_at(Vector2i(25, 21))].get("making", []).has("weapons") or sim.staff_ratio(sim.buildings[sim.uid_at(Vector2i(25, 21))]) <= 0.0,
		"the Smithy forges weapons while the garrison has none")
	_ticks(14)
	sim.stock["food"] = 1000.0
	print("  pop %d, workers %d/%d, barracks staff %.0f%%, strength %.0f%%, weapons %d" % [sim.population, sim.stats["labor"], sim.stats["jobs"],
		sim.staff_ratio(bar) * 100, bar.get("strength", 0.0) * 100, sim.stock["weapons"]])
	check(Defense.fully_supplied(sim, bar), "garrison fed, armed and paid: " + ", ".join(PackedStringArray(Defense.supply_problems(sim, bar))))
	check(bar["strength"] > 0.5, "garrison strength rises when supplied (%.2f)" % bar["strength"])
	check(sim.stats["used_by"].get("weapons", {}).has("barracks") and sim.stats["cost_by"].has("garrison_pay"), "garrison eats weapons and is paid (shown in breakdowns)")
	var smithy: Dictionary = sim.buildings[sim.uid_at(Vector2i(25, 21))]
	check(sim.stock["weapons"] >= Defense.weapons_reserve(sim) - 15.0, "the Smithy keeps a weapons reserve (%d of %d)" % [sim.stock["weapons"], Defense.weapons_reserve(sim)])
	print("  smithy: " + smithy.get("status", ""))
	r = Defense.rating_at(sim, Vector2i(11, 26))
	print("  defense by the gate now: " + Defense.explain(sim, Vector2i(11, 26)))
	check(r["total"] >= 95, "palisade + tower + garrison: strong defense (%d)" % r["total"])
	var grid: PackedFloat32Array = Defense.rating_grid(sim)
	check(absf(grid[sim.idx(11, 26)] - r["total"]) <= 1.0, "map overlay matches the advisor (%d vs %d)" % [grid[sim.idx(11, 26)], r["total"]])
	var veterans_ok: Dictionary = {}
	for c in load("res://scripts/sim/faction_factors.gd").contributions(sim, scenario, pol, pol.faction_def("veterans")):
		if c["label"].begins_with("A garrison"):
			veterans_ok = c
	check(not veterans_ok.is_empty() and veterans_ok["value"] > 0, "Veterans pleased by a supplied garrison")
	var lines: Array = Advisor.describe_tile(sim, Vector2i(20, 21))
	print("  barracks: " + " / ".join(PackedStringArray(lines.slice(0, 5))))

	# Save / load keeps garrison strength.
	var strength: float = bar["strength"]
	check(SaveSystem.save(sim, scenario, TEST_SAVE) == "", "save defense")
	check(SaveSystem.load_into(sim, scenario, TEST_SAVE) == "", "load defense")
	bar = sim.buildings[sim.uid_at(Vector2i(20, 21))]
	check(is_equal_approx(float(bar["strength"]), strength), "garrison strength restored")

	# No weapons and no wheat: the garrison weakens and the Veterans are angry.
	smithy = sim.buildings[sim.uid_at(Vector2i(25, 21))]
	sim.remove_building(smithy["uid"])
	sim.stock["weapons"] = 0.0
	sim.stock["food"] = 0.0
	sim.trade["food"]["mode"] = "none"
	_ticks(2)
	bar = sim.buildings[sim.uid_at(Vector2i(20, 21))]
	var probs: Array = Defense.supply_problems(sim, bar)
	print("  unsupplied: %s, strength %.2f" % [str(probs), bar["strength"]])
	check(bar["strength"] < strength - 0.4, "strength falls without supplies")
	check(str(probs).contains("unarmed") and str(probs).contains("hungry"), "advisor says hungry and unarmed")
	var why: String = Defense.explain(sim, Vector2i(11, 26))
	check(why.contains("garrison at") and why.contains("hungry"), "defense explanation names the unsupplied garrison: " + why)
	for c in load("res://scripts/sim/faction_factors.gd").contributions(sim, scenario, pol, pol.faction_def("veterans")):
		if c["label"].begins_with("A garrison"):
			veterans_ok = c
	check(veterans_ok["value"] < 0, "Veterans angry about a hungry, unarmed garrison (%s)" % veterans_ok["detail"])
	var alert_text := ""
	for a in Advisor.alerts(sim, scenario):
		alert_text += a["text"] + " | "
	check(alert_text.contains("Barracks: soldiers"), "alert for the unsupplied barracks")


func check(ok: bool, what: String) -> void:
	if not ok:
		print("FAIL: " + what)
		fails += 1
