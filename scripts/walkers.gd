extends RefCounted
## Small citizens walking along roads between houses and workplaces, markets and wells.
## Decoration only: they read the map but never change anything in the game.
## Numbers: "walkers" in data/effects.json.

const Iso = preload("res://scripts/iso.gd")
const DIRS := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]

var list := []    # {path: Array[Vector2i], i: int, t: float, step: float, color: Color, side: float}
var _spawn_acc := 0.0
var _rng := RandomNumberGenerator.new()


func _cfg() -> Dictionary:
	return GameData.effects.get("walkers", {})


func clear() -> void:
	list.clear()


## Move everyone; spawn new walkers while there are fewer than the city's population allows.
func update(sim, delta: float) -> void:
	if sim.speed <= 0:
		return   # paused: everyone stands still
	var cfg := _cfg()
	var pace: float = float(cfg.get("tiles_per_second", 1.4)) * (1.0 + 0.25 * (sim.speed - 1))
	for w in list:
		w["t"] += delta * pace
		w["step"] += delta * pace
		while w["t"] >= 1.0 and w["i"] < w["path"].size() - 1:
			w["t"] -= 1.0
			w["i"] += 1
	list = list.filter(func(w): return w["i"] < w["path"].size() - 1 and sim.is_road(w["path"][w["i"]]))
	var wanted := mini(int(cfg.get("max", 60)), sim.population / maxi(1, int(cfg.get("people_per_walker", 12))))
	_spawn_acc += delta * float(cfg.get("spawn_per_second", 2.0))
	while _spawn_acc >= 1.0:
		_spawn_acc -= 1.0
		if list.size() < wanted:
			_spawn(sim)


func _spawn(sim) -> void:
	var houses := []
	var places := []
	for b in sim.buildings.values():
		if not b["connected"]:
			continue
		var type: String = sim.type_of(b)
		if type == "house":
			if b["pop"] > 0:
				houses.append(b)
		elif not type in ["road", "wall"]:
			places.append(b)
	if houses.is_empty() or places.is_empty():
		return
	var a: Dictionary = houses[_rng.randi() % houses.size()]
	var b: Dictionary = places[_rng.randi() % places.size()]
	if _rng.randf() < 0.5:
		var tmp := a
		a = b
		b = tmp   # half of them walk home
	var path := _road_path(sim, a, b)
	if path.size() < 2:
		return
	var tunics: Array = _cfg().get("tunics", ["#9c3b2f"])
	list.append({"path": path, "i": 0, "t": 0.0, "step": _rng.randf() * 10.0,
		"color": Color(tunics[_rng.randi() % tunics.size()]), "side": 0.18 if _rng.randf() < 0.5 else -0.18})


## Shortest road route from a road next to building a to a road next to building b.
func _road_path(sim, a: Dictionary, b: Dictionary) -> Array:
	var goal := {}
	for t in sim.adjacent_tiles(b):
		if sim.is_road(t):
			goal[t] = true
	var parent := {}
	var queue := []
	for t in sim.adjacent_tiles(a):
		if sim.is_road(t) and not parent.has(t):
			parent[t] = t
			queue.append(t)
	var max_len := int(_cfg().get("max_trip_tiles", 40))
	var head := 0
	while head < queue.size() and head < max_len * 40:
		var cur: Vector2i = queue[head]
		head += 1
		if goal.has(cur):
			var path := [cur]
			while parent[path[0]] != path[0]:
				path.push_front(parent[path[0]])
			return path if path.size() <= max_len else []
		for d in DIRS:
			var n: Vector2i = cur + d
			if not parent.has(n) and sim.is_road(n):
				parent[n] = cur
				queue.append(n)
	return []


## Where a walker is, in tile coordinates (fractional), shifted to its side of the road.
func tile_pos(w: Dictionary) -> Vector2:
	var p: Array = w["path"]
	var a := Vector2(p[w["i"]])
	var b := Vector2(p[mini(w["i"] + 1, p.size() - 1)])
	var dir := (b - a).normalized()
	return a.lerp(b, w["t"]) + Vector2(-dir.y, dir.x) * w["side"]


## A little person: head, tunic and two legs that swap every step (two-frame walk).
func draw_walker(ci: CanvasItem, w: Dictionary) -> void:
	var tp := tile_pos(w)
	var feet := Iso.tile_to_world(tp.x, tp.y)
	var hgt := float(_cfg().get("height_px", 20))
	var u := hgt / 20.0
	var frame := int(w["step"] * 4.0) % 2
	var leg := Color(0.35, 0.25, 0.18)
	var hip := feet + Vector2(0, -7 * u)
	var spread := 3.0 * u if frame == 0 else 1.0 * u
	ci.draw_line(hip, feet + Vector2(-spread, 0), leg, 1.6 * u)
	ci.draw_line(hip, feet + Vector2(spread, 0), leg, 1.6 * u)
	var c: Color = w["color"]
	ci.draw_colored_polygon(PackedVector2Array([
		hip + Vector2(-3.5 * u, 1 * u), hip + Vector2(3.5 * u, 1 * u),
		hip + Vector2(2.5 * u, -8 * u), hip + Vector2(-2.5 * u, -8 * u)]), c)
	ci.draw_circle(hip + Vector2(0, -10.5 * u), 2.6 * u, Color(0.85, 0.66, 0.5))
