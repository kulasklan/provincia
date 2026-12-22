extends Node
## City state: map, buildings, stores, trade settings, placement rules, roads and
## service coverage, save/load. The monthly rules live in sim/monthly.gd.

const Monthly = preload("res://scripts/sim/monthly.gd")
const Seasons = preload("res://scripts/sim/seasons.gd")

signal map_changed
signal stats_changed
signal month_ended
@warning_ignore("unused_signal")
signal message(text: String)   # sent by the view, seasons and politics
signal story(title: String, paragraphs: Array, priority: String)   # river warnings, floods (inbox cards)

const MONTHS := ["Ianuarius", "Februarius", "Martius", "Aprilis", "Maius", "Iunius",
	"Iulius", "Augustus", "September", "October", "November", "December"]
const DIRS := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
const SAVE_VERSION := 2

var width := 0
var height := 0
var map_name := ""
var terrain := []       # terrain id per tile
var owner_uid := []     # building uid per tile, -1 = empty
var buildings := {}     # uid -> instance dictionary
var next_uid := 1

var funds := 0.0
var stock := {}         # good id -> amount in city stores
var trade := {}         # good id -> {"mode": "none" | "import" | "export", "keep": int}
var month := 0
var year := 112
var population := 0

# Results of the last month, shown in the HUD.
var stats := {}

var allowed_buildings := []   # empty = everything may be built
var terrain_colors := {}      # terrain id -> Color, per-map look (e.g. snow)
var embargo_months := 0       # months left with trade routes closed

# River (see sim/seasons.gd and data/river.json)
var river_forecast := ""      # event announced for this spring ("" = none pending)
var river_effect := {}        # {"id", "months_left"}: good flood or drought in effect
var river_schedule := {}      # scenario-fixed events: {"113": "good_flood"}
var water_dist := PackedInt32Array()   # per tile: road-free distance to the river (0 = water)
var last_river := {}          # last spring's river event: {"id", "year", "lost"} (factions react to it)

# Politics (scripts/politics.gd) sets these; the monthly rules read them.
var politics = null
var inbox = null   # scripts/inbox.gd, saved with the city
var mods := {}   # tax_mult, sell_mult, buy_mult, guard_reach_mult, raid_mult, extra_emigration, block_immigration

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
	funds = float(map_data.get("start_funds", GameData.econ("start_funds", 1500)))
	_reset_goods(map_data.get("start_goods", {}), {})
	year = int(map_data.get("start_year", 112))
	month = 0
	buildings.clear()
	next_uid = 1
	population = 0
	embargo_months = 0
	river_forecast = ""
	river_effect = {}
	last_river = {}
	river_schedule = map_data.get("river_schedule", {})
	_compute_water_dist()
	allowed_buildings = map_data.get("allowed_buildings", [])
	_set_terrain_colors(map_data.get("terrain_colors", {}))
	stats = Monthly.empty_stats()
	_time_acc = 0.0
	map_changed.emit()
	stats_changed.emit()


func _set_terrain_colors(hex: Dictionary) -> void:
	terrain_colors.clear()
	for id in hex:
		terrain_colors[id] = Color(hex[id])


func terrain_color(id: String) -> Color:
	return terrain_colors.get(id, GameData.terrain[id]["_color"])


func is_allowed(id: String) -> bool:
	return allowed_buildings.is_empty() or allowed_buildings.has(id)


func _reset_goods(start_stock: Dictionary, saved_trade: Dictionary) -> void:
	stock.clear()
	trade.clear()
	for g in GameData.goods_order:
		stock[g] = float(start_stock.get(g, 0))
		var t: Dictionary = saved_trade.get(g, {})
		trade[g] = {
			"mode": t.get("mode", "none"),
			"keep": int(t.get("keep", GameData.goods[g].get("default_keep", 50))),
		}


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


func monthly_tick() -> void:
	_refresh_connections()
	Monthly.run(self)
	month += 1
	if month >= 12:
		month = 0
		year += 1
	var popups: Array = Seasons.after_month(self)
	month_ended.emit()
	map_changed.emit()
	stats_changed.emit()
	for p in popups:
		story.emit(p[0], p[1], p[2])


# ---------- river ----------

func _compute_water_dist() -> void:
	var water_id: String = GameData.river.get("water_terrain", "water")
	water_dist.resize(width * height)
	water_dist.fill(9999)
	var queue := []
	for y in height:
		for x in width:
			if terrain[idx(x, y)] == water_id:
				water_dist[idx(x, y)] = 0
				queue.append(Vector2i(x, y))
	var head := 0
	while head < queue.size():
		var cur: Vector2i = queue[head]
		head += 1
		var d := water_dist[idx(cur.x, cur.y)]
		if d >= 8:
			continue
		for dir in DIRS:
			var n: Vector2i = cur + dir
			if in_bounds(n.x, n.y) and water_dist[idx(n.x, n.y)] > d + 1:
				water_dist[idx(n.x, n.y)] = d + 1
				queue.append(n)


func tile_water_dist(t: Vector2i) -> int:
	return water_dist[idx(t.x, t.y)] if in_bounds(t.x, t.y) else 9999


func tile_in_flood_zone(t: Vector2i) -> bool:
	var d := tile_water_dist(t)
	return d > 0 and d <= int(GameData.river.get("flood_zone_distance", 2))


## True if any tile of the building is within `dist` tiles of the river.
func near_water(b: Dictionary, dist: int) -> bool:
	for ty in range(b["y"], b["y"] + b["h"]):
		for tx in range(b["x"], b["x"] + b["w"]):
			if tile_water_dist(Vector2i(tx, ty)) <= dist:
				return true
	return false


func in_flood_zone(b: Dictionary) -> bool:
	return near_water(b, int(GameData.river.get("flood_zone_distance", 2)))


func set_trade(good: String, mode: String, keep: int) -> void:
	trade[good] = {"mode": mode, "keep": maxi(0, keep)}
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
	return roundi(float(GameData.housing_tiers[b["tier"]].get("capacity", 0)) * house_share(b))


## How much of a full housing plot this house is: 1 for a normal plot, 0.25 for a
## 1-tile house from an old save (plots used to be 1x1).
func house_share(b: Dictionary) -> float:
	var full := footprint("house")
	return float(b["w"] * b["h"]) / float(maxi(1, full.x * full.y))


func workers_of(b: Dictionary) -> int:
	return int(def_of(b).get("workers", 0))


## 0..1: how well staffed a building is. Buildings that need no workers count as 1 if on a road.
func staff_ratio(b: Dictionary) -> float:
	if not b["connected"]:
		return 0.0
	var w := workers_of(b)
	if w <= 0:
		return 1.0
	return float(b.get("staff", 0.0)) / w


## Storage limit per good: base amount plus every staffed granary/warehouse.
func storage_capacity() -> Dictionary:
	var cap := {}
	for g in GameData.goods_order:
		cap[g] = float(GameData.goods[g].get("base_storage", 0))
	for b in buildings.values():
		var st: Dictionary = def_of(b).get("storage", {})
		if st.is_empty() or staff_ratio(b) <= 0.0:
			continue
		for g in st.get("goods", []):
			if cap.has(g):
				cap[g] += float(st.get("capacity", 0))
	return cap


# ---------- placement ----------

## Returns "" if the building can be placed, otherwise a reason.
func check_place(id: String, x: int, y: int) -> String:
	var def: Dictionary = GameData.buildings[id]
	if not is_allowed(id):
		return "Not available in this province"
	var size := footprint(id)
	var allowed: Array = def.get("allowed_terrain", [])
	var replaces: Array = def.get("replaces", [])   # e.g. a Gate goes on a Palisade
	for ty in range(y, y + size.y):
		for tx in range(x, x + size.x):
			if not in_bounds(tx, ty):
				return "Outside the map"
			if not replaces.is_empty():
				var under: int = owner_uid[idx(tx, ty)]
				if under == -1 or not replaces.has(buildings[under]["id"]):
					return def.get("placement_hint", "Must be placed on " + ", ".join(PackedStringArray(replaces)))
				continue
			if owner_uid[idx(tx, ty)] != -1:
				return "Something is already built there"
			var tid: String = terrain[idx(tx, ty)]
			var t: Dictionary = GameData.terrain[tid]
			if allowed.size() > 0:
				if not allowed.has(tid):
					return def.get("placement_hint", "Can't build on %s" % String(t.get("name", "that")).to_lower())
			elif not t.get("buildable", true):
				return "Can't build on %s" % String(t.get("name", "that")).to_lower()
	var near: String = def.get("requires_adjacent_terrain", "")
	if near != "":
		var found := false
		for n in _adjacent_rect(x, y, size.x, size.y):
			if in_bounds(n.x, n.y) and terrain[idx(n.x, n.y)] == near:
				found = true
				break
		if not found:
			return def.get("placement_hint", "Must be next to " + near)
	if funds < float(def.get("cost", 0)):
		return "Not enough denarii"
	return ""


func place(id: String, x: int, y: int) -> String:
	var reason := check_place(id, x, y)
	if reason != "":
		return reason
	var size := footprint(id)
	if not GameData.buildings[id].get("replaces", []).is_empty():
		for ty in range(y, y + size.y):
			for tx in range(x, x + size.x):
				remove_building(owner_uid[idx(tx, ty)])
	var b := {"uid": next_uid, "id": id, "x": x, "y": y, "w": size.x, "h": size.y,
		"pop": 0, "tier": 0, "water": false, "connected": false,
		"staff": 0.0, "output": 0.0, "status": "Waiting for next month"}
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
		remove_building(u)
	map_changed.emit()
	stats_changed.emit()
	return ""


## Removes a building without cost (demolish, floods).
func remove_building(u: int) -> void:
	if not buildings.has(u):
		return
	var b: Dictionary = buildings[u]
	for ty in range(b["y"], b["y"] + b["h"]):
		for tx in range(b["x"], b["x"] + b["w"]):
			owner_uid[idx(tx, ty)] = -1
	buildings.erase(u)
	_refresh_connections()


# ---------- roads & coverage ----------

func _adjacent_rect(x: int, y: int, w: int, h: int) -> Array:
	var out := []
	for tx in range(x, x + w):
		out.append(Vector2i(tx, y - 1))
		out.append(Vector2i(tx, y + h))
	for ty in range(y, y + h):
		out.append(Vector2i(x - 1, ty))
		out.append(Vector2i(x + w, ty))
	return out


func adjacent_tiles(b: Dictionary) -> Array:
	return _adjacent_tiles(b)


func _adjacent_tiles(b: Dictionary) -> Array:
	return _adjacent_rect(b["x"], b["y"], b["w"], b["h"])


func _refresh_connections() -> void:
	for b in buildings.values():
		if type_of(b) in ["road", "wall"]:   # roads and palisades don't need a road
			b["connected"] = true
			continue
		b["connected"] = false
		for t in _adjacent_tiles(b):
			if is_road(t):
				b["connected"] = true
				break


## Road reach of a service: full range when fully staffed, shorter with fewer workers.
func service_range(b: Dictionary) -> int:
	var r := int(def_of(b).get("range", 0))
	var mod_key: String = def_of(b).get("reach_mod", "")
	if mod_key != "":
		r = maxi(1, roundi(r * float(mods.get(mod_key, 1.0))))   # e.g. guards patrol less when Veterans are unhappy
	if workers_of(b) <= 0:
		return r if b["connected"] else 0
	var s := staff_ratio(b)
	return 0 if s <= 0.0 else maxi(1, ceili(r * s))


## Road tiles reachable from a building within its range: tile -> distance.
func road_reach(b: Dictionary) -> Dictionary:
	return road_distances(b, service_range(b))


## Road distance (in road tiles) from a building to every road tile up to max_dist.
## The road touching the building counts as 1.
func road_distances(b: Dictionary, max_dist: int) -> Dictionary:
	var dist := {}
	if max_dist <= 0:
		return dist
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


## Shortest road distance between a building and another (via its touching roads), or -1.
func road_gap(dist_from_a: Dictionary, b: Dictionary) -> int:
	var best := -1
	for t in _adjacent_tiles(b):
		if dist_from_a.has(t) and (best == -1 or dist_from_a[t] < best):
			best = dist_from_a[t]
	return best


## Service buildings that provide a need ("water", or a good handed out by markets).
func providers_of(need: String) -> Array:
	var out := []
	for b in buildings.values():
		var def := def_of(b)
		if def.get("service", "") == need or def.get("distributes", []).has(need):
			out.append(b)
	return out


## Houses served by one service building: uid -> true.
func houses_served_by(b: Dictionary) -> Dictionary:
	var out := {}
	for r in road_reach(b):
		for d in DIRS:
			var u := uid_at(r + d)
			if u != -1 and type_of(buildings[u]) == "house":
				out[u] = true
	return out


# ---------- save / load ----------

## City state as plain data (file writing is done by save_system.gd).
func to_dict() -> Dictionary:
	var list := []
	for b in buildings.values():
		list.append(b.duplicate())
	var colors := {}
	for id in terrain_colors:
		colors[id] = "#" + terrain_colors[id].to_html(false)
	return {
		"version": SAVE_VERSION, "map_name": map_name, "width": width, "height": height,
		"terrain": terrain, "buildings": list, "next_uid": next_uid,
		"funds": funds, "stock": stock, "trade": trade, "month": month, "year": year,
		"stats": stats, "allowed_buildings": allowed_buildings, "terrain_colors": colors,
		"embargo_months": embargo_months,
		"river_forecast": river_forecast, "river_effect": river_effect, "river_schedule": river_schedule,
		"last_river": last_river,
	}


func from_dict(data: Dictionary) -> String:
	if not data.has("terrain"):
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
		b["staff"] = float(b.get("staff", 0.0))
		buildings[b["uid"]] = b
		for ty in range(b["y"], b["y"] + b["h"]):
			for tx in range(b["x"], b["x"] + b["w"]):
				owner_uid[idx(tx, ty)] = b["uid"]
	next_uid = int(data.get("next_uid", buildings.size() + 1))
	funds = float(data.get("funds", 0))
	var saved_stock: Dictionary = data.get("stock", {"food": data.get("food_stock", 0)})   # v1 saves had only food
	_reset_goods(saved_stock, data.get("trade", {}))
	month = int(data.get("month", 0))
	year = int(data.get("year", 112))
	stats = Monthly.empty_stats()
	stats.merge(data.get("stats", {}), true)
	allowed_buildings = data.get("allowed_buildings", [])
	_set_terrain_colors(data.get("terrain_colors", {}))
	embargo_months = int(data.get("embargo_months", 0))
	river_forecast = data.get("river_forecast", "")
	river_effect = data.get("river_effect", {})
	river_schedule = data.get("river_schedule", {})
	last_river = data.get("last_river", {})
	_compute_water_dist()
	_refresh_connections()
	population = 0
	for b in buildings.values():
		population += b["pop"]
	_time_acc = 0.0
	map_changed.emit()
	stats_changed.emit()
	return ""


func date_text() -> String:
	return "%s, %d AD  -  %s" % [MONTHS[month], year, Seasons.season_name(month)]
