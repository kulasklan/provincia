extends Node
## City state and the monthly simulation: placement, coverage, food, housing, budget.

signal map_changed
signal stats_changed
signal message(text: String)

const MONTHS := ["Ianuarius", "Februarius", "Martius", "Aprilis", "Maius", "Iunius",
	"Iulius", "Augustus", "September", "October", "November", "December"]
const DIRS := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]

var width := 0
var height := 0
var map_name := ""
var terrain := []       # terrain id per tile
var owner_uid := []     # building uid per tile, -1 = empty
var buildings := {}     # uid -> instance dictionary
var next_uid := 1

var funds := 0.0
var food_stock := 0.0
var month := 0
var year := 112
var population := 0
var last_income := 0
var last_expense := 0
var last_food_made := 0
var last_food_eaten := 0
var speed := 1          # 0 = paused
var _time_acc := 0.0


# ---------- setup ----------

func setup(map_data: Dictionary) -> void:
	width = int(map_data.get("width", 32))
	height = int(map_data.get("height", 32))
	map_name = map_data.get("name", "Map")
	terrain.resize(width * height)
	owner_uid.resize(width * height)
	var rows: Array = map_data.get("rows", [])
	for y in height:
		var row: String = rows[y] if y < rows.size() else ""
		for x in width:
			var sym: String = row[x] if x < row.length() else "."
			terrain[idx(x, y)] = GameData.terrain_id_for_symbol(sym)
			owner_uid[idx(x, y)] = -1
	funds = float(map_data.get("start_funds", GameData.econ("start_funds", 3000)))
	food_stock = float(map_data.get("start_food", 0))
	year = int(map_data.get("start_year", 112))
	month = 0
	buildings.clear()
	next_uid = 1
	population = 0
	map_changed.emit()
	stats_changed.emit()


func _process(delta: float) -> void:
	if speed <= 0 or width == 0:
		return
	_time_acc += delta * speed
	var spm: float = GameData.econ("seconds_per_month", 4.0)
	if _time_acc >= spm:
		_time_acc -= spm
		monthly_tick()


func set_speed(s: int) -> void:
	speed = s
	stats_changed.emit()


# ---------- queries ----------

func idx(x: int, y: int) -> int:
	return y * width + x


func in_bounds(x: int, y: int) -> bool:
	return x >= 0 and y >= 0 and x < width and y < height


func uid_at(t: Vector2i) -> int:
	if not in_bounds(t.x, t.y):
		return -1
	return owner_uid[idx(t.x, t.y)]


func terrain_def(t: Vector2i) -> Dictionary:
	return GameData.terrain[terrain[idx(t.x, t.y)]]


func def_of(b: Dictionary) -> Dictionary:
	return GameData.buildings[b["id"]]


func type_of(b: Dictionary) -> String:
	return def_of(b).get("type", "")


func is_road(t: Vector2i) -> bool:
	var u := uid_at(t)
	return u != -1 and type_of(buildings[u]) == "road"


func footprint(id: String) -> Vector2i:
	var s: Array = GameData.buildings[id].get("size", [1, 1])
	return Vector2i(int(s[0]), int(s[1]))


func house_capacity(b: Dictionary) -> int:
	return int(GameData.housing_tiers[b["tier"]].get("capacity", 0))


# ---------- placement ----------

## Returns "" if the building can be placed, otherwise a reason.
func check_place(id: String, x: int, y: int) -> String:
	var def: Dictionary = GameData.buildings[id]
	var size := footprint(id)
	for ty in range(y, y + size.y):
		for tx in range(x, x + size.x):
			if not in_bounds(tx, ty):
				return "Outside the map"
			if owner_uid[idx(tx, ty)] != -1:
				return "Something is already built there"
			var t := terrain_def(Vector2i(tx, ty))
			if not t.get("buildable", true):
				return "Can't build on %s" % String(t.get("name", "that")).to_lower()
	if funds < float(def.get("cost", 0)):
		return "Not enough denarii"
	return ""


func place(id: String, x: int, y: int) -> String:
	var reason := check_place(id, x, y)
	if reason != "":
		return reason
	var size := footprint(id)
	var b := {"uid": next_uid, "id": id, "x": x, "y": y, "w": size.x, "h": size.y,
		"pop": 0, "tier": 0, "water": false, "food": false, "connected": false}
	buildings[next_uid] = b
	for ty in range(y, y + size.y):
		for tx in range(x, x + size.x):
			owner_uid[idx(tx, ty)] = next_uid
	next_uid += 1
	funds -= float(GameData.buildings[id].get("cost", 0))
	_refresh_connections()
	map_changed.emit()
	stats_changed.emit()
	return ""


## Removes a building or clears forest. Returns "" on success, "none" if nothing there.
func demolish(x: int, y: int) -> String:
	var t := Vector2i(x, y)
	if not in_bounds(x, y):
		return "none"
	var u := uid_at(t)
	if u == -1:
		var td := terrain_def(t)
		if not td.get("clearable", false):
			return "none"
		var cost := float(td.get("clear_cost", 0))
		if funds < cost:
			return "Not enough denarii"
		funds -= cost
		terrain[idx(x, y)] = td.get("clears_to", "grass")
	else:
		var cost := float(GameData.econ("demolish_cost", 0))
		if funds < cost:
			return "Not enough denarii"
		funds -= cost
		var b: Dictionary = buildings[u]
		for ty in range(b["y"], b["y"] + b["h"]):
			for tx in range(b["x"], b["x"] + b["w"]):
				owner_uid[idx(tx, ty)] = -1
		buildings.erase(u)
		_refresh_connections()
	map_changed.emit()
	stats_changed.emit()
	return ""


# ---------- roads & coverage ----------

func _adjacent_tiles(b: Dictionary) -> Array:
	var out := []
	for tx in range(b["x"], b["x"] + b["w"]):
		out.append(Vector2i(tx, b["y"] - 1))
		out.append(Vector2i(tx, b["y"] + b["h"]))
	for ty in range(b["y"], b["y"] + b["h"]):
		out.append(Vector2i(b["x"] - 1, ty))
		out.append(Vector2i(b["x"] + b["w"], ty))
	return out


func _refresh_connections() -> void:
	for b in buildings.values():
		if type_of(b) == "road":
			b["connected"] = true
			continue
		b["connected"] = false
		for t in _adjacent_tiles(b):
			if is_road(t):
				b["connected"] = true
				break


## Road tiles reachable from a building within its range: tile -> distance.
func road_reach(b: Dictionary) -> Dictionary:
	var max_dist := int(def_of(b).get("range", 0))
	var dist := {}
	var queue := []
	for t in _adjacent_tiles(b):
		if is_road(t) and not dist.has(t):
			dist[t] = 1
			queue.append(t)
	var head := 0
	while head < queue.size():
		var cur: Vector2i = queue[head]
		head += 1
		if dist[cur] >= max_dist:
			continue
		for d in DIRS:
			var n: Vector2i = cur + d
			if is_road(n) and not dist.has(n):
				dist[n] = dist[cur] + 1
				queue.append(n)
	return dist


## Houses served by one service building: uid -> true.
func houses_served_by(b: Dictionary) -> Dictionary:
	var out := {}
	for r in road_reach(b):
		for d in DIRS:
			var u := uid_at(r + d)
			if u != -1 and type_of(buildings[u]) == "house":
				out[u] = true
	return out


func _coverage(service: String) -> Dictionary:
	var covered := {}
	for b in buildings.values():
		if def_of(b).get("service", "") == service:
			covered.merge(houses_served_by(b))
	return covered


# ---------- monthly simulation ----------

func monthly_tick() -> void:
	_refresh_connections()
	var econ := GameData.economy

	# 1. Production
	var made := 0.0
	for b in buildings.values():
		if type_of(b) == "producer" and b["connected"]:
			made += float(def_of(b).get("produces", {}).get("food", 0))
	food_stock = minf(food_stock + made, float(econ.get("food_storage_max", 1000)))

	# 2. Services and food distribution
	var water := _coverage("water")
	var markets := _coverage("food")
	var per_person := float(econ.get("food_per_resident", 0.5))
	var eaten := 0.0
	var houses := []
	for b in buildings.values():
		if type_of(b) == "house":
			houses.append(b)
	houses.sort_custom(func(a, c): return a["uid"] < c["uid"])
	for h in houses:
		h["water"] = water.has(h["uid"])
		h["food"] = false
		if markets.has(h["uid"]) and h["pop"] > 0:
			var need: float = h["pop"] * per_person
			if food_stock >= need:
				food_stock -= need
				eaten += need
				h["food"] = true

	# 3. Housing evolution and migration
	population = 0
	for h in houses:
		var target := _best_tier(h)
		if target > h["tier"]:
			h["tier"] += 1          # grow one step per month
		elif target < h["tier"]:
			h["tier"] = target      # decline immediately
		var cap := house_capacity(h)
		if not h["connected"]:
			h["pop"] = maxi(0, h["pop"] - int(econ.get("emigration_per_month", 1)))
		elif h["pop"] < cap:
			h["pop"] = mini(cap, h["pop"] + int(econ.get("immigration_per_month", 2)))
		elif h["pop"] > cap:
			h["pop"] = cap
		population += h["pop"]

	# 4. Budget
	var income := population * float(econ.get("tax_per_resident", 0.5))
	var expense := 0.0
	for b in buildings.values():
		expense += float(def_of(b).get("upkeep", 0))
	funds += income - expense
	last_income = int(round(income))
	last_expense = int(round(expense))
	last_food_made = int(round(made))
	last_food_eaten = int(round(eaten))

	# 5. Calendar
	month += 1
	if month >= 12:
		month = 0
		year += 1
	map_changed.emit()
	stats_changed.emit()


func _best_tier(h: Dictionary) -> int:
	var tiers := GameData.housing_tiers
	for i in range(tiers.size() - 1, -1, -1):
		var ok := true
		for need in tiers[i].get("needs", []):
			if not h.get(need, false):
				ok = false
				break
		if ok:
			return i
	return 0


# ---------- save / load ----------

var save_path := "user://provincia_save.json"   # tests point this elsewhere
const SAVE_VERSION := 1


func save_game() -> String:
	var list := []
	for b in buildings.values():
		var copy: Dictionary = b.duplicate()
		list.append(copy)
	var data := {
		"version": SAVE_VERSION, "map_name": map_name, "width": width, "height": height,
		"terrain": terrain, "buildings": list, "next_uid": next_uid,
		"funds": funds, "food_stock": food_stock, "month": month, "year": year,
		"last_income": last_income, "last_expense": last_expense,
		"last_food_made": last_food_made, "last_food_eaten": last_food_eaten,
	}
	_extra_save(data)
	var f := FileAccess.open(save_path, FileAccess.WRITE)
	if f == null:
		return "Could not write the save file"
	f.store_string(JSON.stringify(data, "\t"))
	return ""


func has_save() -> bool:
	return FileAccess.file_exists(save_path)


func load_game() -> String:
	if not has_save():
		return "No saved game yet"
	var f := FileAccess.open(save_path, FileAccess.READ)
	var data = JSON.parse_string(f.get_as_text())
	if typeof(data) != TYPE_DICTIONARY or not data.has("terrain"):
		return "Save file is damaged"
	width = int(data["width"])
	height = int(data["height"])
	map_name = data.get("map_name", "Map")
	terrain = data["terrain"]
	owner_uid.resize(width * height)
	owner_uid.fill(-1)
	buildings.clear()
	for b in data["buildings"]:
		if not GameData.buildings.has(b.get("id", "")):
			continue   # building type no longer exists in data files
		for k in ["uid", "x", "y", "w", "h", "pop", "tier"]:
			b[k] = int(b.get(k, 0))
		b["tier"] = clampi(b["tier"], 0, GameData.housing_tiers.size() - 1)
		buildings[b["uid"]] = b
		for ty in range(b["y"], b["y"] + b["h"]):
			for tx in range(b["x"], b["x"] + b["w"]):
				owner_uid[idx(tx, ty)] = b["uid"]
	next_uid = int(data.get("next_uid", buildings.size() + 1))
	funds = float(data.get("funds", 0))
	food_stock = float(data.get("food_stock", 0))
	month = int(data.get("month", 0))
	year = int(data.get("year", 112))
	last_income = int(data.get("last_income", 0))
	last_expense = int(data.get("last_expense", 0))
	last_food_made = int(data.get("last_food_made", 0))
	last_food_eaten = int(data.get("last_food_eaten", 0))
	_extra_load(data)
	_refresh_connections()
	population = 0
	for b in buildings.values():
		population += b["pop"]
	_time_acc = 0.0
	map_changed.emit()
	stats_changed.emit()
	return ""


## Hooks for systems added later (goods, trade) to store their own state.
func _extra_save(_data: Dictionary) -> void:
	pass


func _extra_load(_data: Dictionary) -> void:
	pass


func date_text() -> String:
	return "%s, %d AD" % [MONTHS[month], year]
