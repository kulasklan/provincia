extends SceneTree
## Headless check of the simulation. Run:
##   Godot_v4.0-stable_win64_console.exe --headless --path . -s res://tests/sim_test.gd

func _initialize() -> void:
	var scene: Node = load("res://scenes/Main.tscn").instantiate()
	root.add_child(scene)
	await process_frame
	var sim = scene.get_node("CitySim")
	sim.set_speed(0)
	sim.save_path = "user://test_save.json"
	var fails := 0
	# Road along y = 20 from x = 10..20, houses above it, well and market below, farm further down.
	for x in range(10, 21):
		fails += _check(sim.place("road", x, 20) == "", "road %d" % x)
	for x in range(10, 16):
		fails += _check(sim.place("house", x, 19) == "", "house %d" % x)
	fails += _check(sim.place("well", 12, 21) == "", "well")
	fails += _check(sim.place("market", 16, 21) == "", "market")
	fails += _check(sim.place("farm", 17, 21) != "", "farm overlaps market -> rejected")
	fails += _check(sim.place("farm", 18, 21) == "", "farm")
	fails += _check(sim.place("house", 11, 19) != "", "occupied tile rejected")
	var start_funds: float = sim.funds
	for i in 24:
		sim.monthly_tick()
	var h: Dictionary = sim.buildings[sim.uid_at(Vector2i(10, 19))]
	print("After 24 months: pop=%d funds=%d food=%d house tier=%d water=%s food=%s date=%s" % [
		sim.population, sim.funds, sim.food_stock, h["tier"], h["water"], h["food"], sim.date_text()])
	fails += _check(h["tier"] == 2, "house reached top tier")
	fails += _check(sim.population == 6 * 16, "population full")
	fails += _check(sim.funds > start_funds, "taxes exceed upkeep")
	# Save, change things, load: state must come back.
	var saved_pop: int = sim.population
	var saved_funds: float = sim.funds
	var saved_count: int = sim.buildings.size()
	fails += _check(sim.save_game() == "", "save")
	fails += _check(sim.demolish(19, 22) == "", "demolish farm")
	fails += _check(sim.load_game() == "", "load")
	fails += _check(sim.buildings.size() == saved_count, "buildings restored")
	fails += _check(sim.population == saved_pop and is_equal_approx(sim.funds, saved_funds), "pop/funds restored")
	fails += _check(sim.uid_at(Vector2i(19, 22)) != -1, "farm back after load")
	sim.monthly_tick()
	fails += _check(sim.population == saved_pop, "sim keeps running after load")
	print("RESULT: %s (%d failures)" % ["PASS" if fails == 0 else "FAIL", fails])
	quit(fails)


func _check(ok: bool, what: String) -> int:
	if not ok:
		print("FAIL: " + what)
	return 0 if ok else 1
