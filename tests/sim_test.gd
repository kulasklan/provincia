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


func _ticks(n: int) -> void:
	for i in n:
		sim.monthly_tick()


func test_basic_town() -> void:
	_fresh(1500)
	for x in range(10, 21):
		check(sim.place("road", x, 20) == "", "road %d" % x)
	for x in range(10, 16):
		check(sim.place("house", x, 19) == "", "house %d" % x)
	check(sim.place("well", 12, 21) == "", "well")
	check(sim.place("market", 16, 21) == "", "market")
	check(sim.place("farm", 17, 21) != "", "farm overlapping market is rejected")
	check(sim.place("farm", 18, 21) == "", "farm")
	check(sim.place("house", 11, 19) != "", "occupied tile rejected")
	_ticks(24)
	var h: Dictionary = sim.buildings[sim.uid_at(Vector2i(10, 19))]
	print("Basic town after 24 months: pop=%d funds=%d wheat=%d tier=%d jobs=%d workers=%d" % [
		sim.population, sim.funds, sim.stock["food"], h["tier"], sim.stats["jobs"], sim.stats["labor"]])
	check(h["tier"] == 2, "house reached Cottage")
	check(sim.population >= 40, "town grew")
	check(sim.stats["jobs"] == 12, "jobs = farm 8 + market 4")


func test_industry_and_trade() -> void:
	_fresh(6000)
	for x in [22, 23]:
		for y in [21, 22]:
			sim.terrain[sim.idx(x, y)] = "rock"
	sim.terrain[sim.idx(26, 23)] = "water"
	sim.terrain[sim.idx(27, 23)] = "water"
	for x in range(10, 30):
		check(sim.place("road", x, 20) == "", "road %d" % x)
	for x in range(10, 16):
		sim.place("house", x, 19)
	sim.place("house", 10, 21)
	sim.place("house", 11, 21)
	check(sim.place("well", 12, 21) == "", "well")
	check(sim.place("farm", 13, 21) == "", "farm 1")
	check(sim.place("market", 16, 21) == "", "market")
	check(sim.place("farm", 18, 21) == "", "farm 2")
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
	check(st["jobs"] == 48, "jobs counted (48)")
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
	sim.place("house", 10, 19)
	var h: Dictionary = sim.buildings[sim.uid_at(Vector2i(10, 19))]
	check(Advisor.need_blocker(sim, h, "water") == "Needs water: no Well built yet", "no well explained")
	sim.place("market", 22, 21)            # its road (22,20) is 13 road tiles from the house's road (10,20)
	var m: Dictionary = sim.buildings[sim.uid_at(Vector2i(22, 21))]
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


func check(ok: bool, what: String) -> void:
	if not ok:
		print("FAIL: " + what)
		fails += 1
