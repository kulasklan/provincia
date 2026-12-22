extends Node
## Loads all game content (buildings, terrain, housing, economy) from res://data.
## Logic code reads stats from here; nothing is hard-coded.

var buildings := {}          # id -> definition
var building_order := []     # ids in the order they appear in the JSON (toolbar order)
var services := []           # area services houses can be covered by: water, entertainment, security...
var terrain := {}            # id -> definition
var terrain_by_symbol := {}  # map symbol -> terrain id
var housing_tiers := []      # index = tier level
var goods := {}              # id -> definition (prices, storage, consumption)
var goods_order := []
var economy := {}
var campaign := {}           # scenario list and campaign text (data/campaign.json)
var advisor := {}            # alert priorities and limits (data/advisor.json)
var seasons := {}            # seasons, map tints, harvest curves (data/seasons.json)
var river := {}              # yearly river events (data/river.json)
var factions := {}           # factions, policies, approval effects, reactions (data/factions.json)
var decisions := {}          # political decision events (data/decisions.json)
var defense := {}            # defense rating, garrison supply, weapons (data/defense.json)
var effects := {}            # decoration: water, smoke, river, walkers (data/effects.json)
var sprites := {}            # imported sprite anchors (data/sprites.json, written by tools/import_sprites)

var progress_path := "user://progress.json"   # tests point this elsewhere
var settings_path := "user://settings.json"

# Player options, remembered between sessions.
var settings := {"red_events_pause": false}

# Set by the menu before switching to the game scene.
var current_scenario_path := ""
var load_on_start := false


func _ready() -> void:
	load_all()
	load_settings()


func load_settings() -> void:
	if not FileAccess.file_exists(settings_path):
		return
	var parsed = JSON.parse_string(FileAccess.open(settings_path, FileAccess.READ).get_as_text())
	if typeof(parsed) == TYPE_DICTIONARY:
		for k in parsed:
			settings[k] = parsed[k]


func set_setting(key: String, value) -> void:
	settings[key] = value
	var f := FileAccess.open(settings_path, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(settings, "\t"))


func load_all() -> void:
	buildings.clear()
	building_order.clear()
	services.clear()
	for e in _load_json("res://data/buildings.json").get("buildings", []):
		e["_color"] = Color(e.get("color", "#ff00ff"))
		buildings[e["id"]] = e
		building_order.append(e["id"])
		var service: String = e.get("service", "")
		if service != "" and service != "market" and not services.has(service):
			services.append(service)

	terrain.clear()
	terrain_by_symbol.clear()
	for e in _load_json("res://data/terrain.json").get("terrain", []):
		e["_color"] = Color(e.get("color", "#ff00ff"))
		terrain[e["id"]] = e
		terrain_by_symbol[e["symbol"]] = e["id"]

	housing_tiers = _load_json("res://data/housing.json").get("tiers", [])
	for t in housing_tiers:
		t["_color"] = Color(t.get("color", "#ff00ff"))

	goods.clear()
	goods_order.clear()
	for g in _load_json("res://data/goods.json").get("goods", []):
		g["_color"] = Color(g.get("color", "#ff00ff"))
		goods[g["id"]] = g
		goods_order.append(g["id"])

	economy = _load_json("res://data/economy.json")
	campaign = _load_json("res://data/campaign.json")
	advisor = _load_json("res://data/advisor.json")
	seasons = _load_json("res://data/seasons.json")
	for s in seasons.get("seasons", []):
		s["_tint"] = Color(s.get("tint", "#ffffff"))
		var months := []
		for m in s.get("months", []):
			months.append(int(m))   # JSON numbers are floats
		s["months"] = months
	river = _load_json("res://data/river.json")
	factions = _load_json("res://data/factions.json")
	for f in factions.get("factions", []):
		f["_color"] = Color(f.get("color", "#ffffff"))
	decisions = _load_json("res://data/decisions.json")
	defense = _load_json("res://data/defense.json")
	effects = _load_json("res://data/effects.json")
	if FileAccess.file_exists("res://data/sprites.json"):
		sprites = _load_json("res://data/sprites.json")


func load_json(path: String) -> Dictionary:
	return _load_json(path)


## Scenario ids the player has won, remembered between sessions.
func completed_scenarios() -> Dictionary:
	if not FileAccess.file_exists(progress_path):
		return {}
	var parsed = JSON.parse_string(FileAccess.open(progress_path, FileAccess.READ).get_as_text())
	return parsed.get("completed", {}) if typeof(parsed) == TYPE_DICTIONARY else {}


func mark_completed(id: String) -> void:
	var done := completed_scenarios()
	done[id] = true
	var f := FileAccess.open(progress_path, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify({"completed": done}, "\t"))


func month_name(i: int) -> String:
	return preload("res://scripts/city_sim.gd").MONTHS[posmod(i, 12)]


func good_name(id: String) -> String:
	return goods.get(id, {}).get("name", id)


func econ(key: String, default_value = 0):
	return economy.get(key, default_value)


func terrain_id_for_symbol(symbol: String) -> String:
	return terrain_by_symbol.get(symbol, terrain_by_symbol.get(".", "grass"))


func load_map(path: String) -> Dictionary:
	return _load_json(path)


func _load_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		push_error("Missing data file: " + path)
		return {}
	var f := FileAccess.open(path, FileAccess.READ)
	var parsed = JSON.parse_string(f.get_as_text())
	if typeof(parsed) != TYPE_DICTIONARY:
		push_error("Could not parse JSON: " + path)
		return {}
	return parsed
