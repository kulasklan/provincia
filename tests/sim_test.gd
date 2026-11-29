extends SceneTree
## Headless check of the simulation. Run:
##   Godot_v4.0-stable_win64_console.exe --headless --path . -s res://tests/sim_test.gd

var sim
var map: Dictionary
var fails := 0


func _initialize() -> void:
	var scene: Node = load("res://scenes/Main.tscn").instantiate()
	root.add_child(scene)
	await process_frame
	sim = scene.get_node("CitySim")
	sim.set_speed(0)
	sim.save_path = "user://test_save.json"
	var gd = root.get_node("GameData")
	map = gd.load_map(gd.econ("default_map", ""))
	test_basic_town()
	test_industry_and_trade()
	# Exercise the HUD text for every building and the trade window (catches UI script errors).
	var hud = scene.get_node("HUD")
	for b in sim.buildings.values():
		hud._on_hover(Vector2i(b["x"], b["y"]))
	hud._trade_panel.visible = true
	hud._refresh()
	print("RESULT: %s (%d failures)" % ["PASS" if fails == 0 else "FAIL", fails])
	quit(fails)


func _fresh(funds: float) -> void:
	sim.setup(map)
	sim.funds = funds
	for y in range(15, 27):          # make the test area plain grass
		for x in range(8, 31):
			sim.terrain[sim.idx(x, y)] = "grass"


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
	for i in 24:
		sim.monthly_tick()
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
	print("  stock=%s" % str(sim.stock))
	print("  made=%s traded=%s trade in/out=%d/%d" % [str(st["made"]), str(st["traded"]), st["trade_in"], st["trade_out"]])
	check(st["jobs"] == 48, "jobs counted (48)")
	check(st["made"]["pottery"] > 0, "potter makes pottery from clay")
	check(st["made"]["iron"] > 0, "mine makes iron")
	check(st["traded"]["iron"] < 0 and st["trade_in"] > 0, "iron exported for money")
	check(domus_seen, "a house reached Domus (needs pottery)")
	# Save and load keep goods and trade settings.
	var saved_stock: Dictionary = sim.stock.duplicate()
	check(sim.save_game() == "", "save")
	sim.set_trade("iron", "none", 0)
	sim.stock["iron"] = 0.0
	check(sim.load_game() == "", "load")
	check(sim.trade["iron"]["mode"] == "export", "trade setting restored")
	check(is_equal_approx(sim.stock["pottery"], saved_stock["pottery"]), "stock restored")
	sim.monthly_tick()
	check(sim.population > 0, "sim keeps running after load")


func check(ok: bool, what: String) -> void:
	if not ok:
		print("FAIL: " + what)
		fails += 1
