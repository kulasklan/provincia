extends RefCounted
## Little animations drawn on top of the city: rippling water in wells and fountains,
## chimney smoke, and the river's slow movement. Decoration only.
## Positions and numbers: data/effects.json. Called from CityView._draw (ci = the canvas).

const Iso = preload("res://scripts/iso.gd")


static func _cfg(key: String) -> Dictionary:
	return GameData.effects.get(key, {})


## Effects for one building. origin = world position of the picture's top-left corner,
## s = picture pixels -> world. For placeholder boxes, top = top centre of the box.
static func draw_for_building(ci: CanvasItem, sim, b: Dictionary, sprite: String, origin: Vector2, s: float, top: Vector2, time: float) -> void:
	var active: bool = b["pop"] > 0 if sim.type_of(b) == "house" else sim.staff_ratio(b) > 0.0
	var seed := float(b["uid"]) * 1.7
	var list: Array = GameData.effects.get("sprites", {}).get(sprite, []) if sprite != "" else []
	if list.is_empty():
		list = GameData.effects.get("buildings", {}).get(b["id"], [])
	for e in list:
		var at := top
		if e.has("at"):
			at = origin + Vector2(e["at"][0], e["at"][1]) * s
		match e.get("type", ""):
			"water":
				if b["connected"]:
					water(ci, at, Vector2(e["size"][0], e["size"][1]) * s, time + seed)
			"spout":
				if b["connected"]:
					spout(ci, origin + Vector2(e["from"][0], e["from"][1]) * s, origin + Vector2(e["to"][0], e["to"][1]) * s, time + seed)
			"smoke":
				if active:
					smoke(ci, at, time + seed)


## Glints moving over a small pool of water.
static func water(ci: CanvasItem, center: Vector2, half: Vector2, time: float) -> void:
	for i in 3:
		var ph := time * 1.3 + i * 2.1
		var p := center + Vector2(cos(ph) * half.x * 0.55, sin(ph * 1.7) * half.y * 0.5)
		var a := 0.25 + 0.25 * sin(time * 3.0 + i)
		var len := half.x * 0.35
		ci.draw_line(p - Vector2(len * 0.5, 0), p + Vector2(len * 0.5, 0), Color(1, 1, 1, a), maxf(1.0, half.y * 0.18))


## Drops falling from a spout into the basin.
static func spout(ci: CanvasItem, from: Vector2, to: Vector2, time: float) -> void:
	for i in 4:
		var k := fmod(time * 1.6 + i * 0.25, 1.0)
		var p := from.lerp(to, k) + Vector2(0, -sin(k * PI) * 2.0)
		ci.draw_circle(p, 1.6, Color(0.85, 0.93, 1.0, 0.75))


## Puffs of smoke rising and fading.
static func smoke(ci: CanvasItem, at: Vector2, time: float) -> void:
	var cfg := _cfg("smoke")
	var n := int(cfg.get("puffs", 5))
	var rise := float(cfg.get("rise", 70)) * Iso.SCALE * 0.5
	var col := Color(cfg.get("color", "#d8d4cc"))
	var period := float(cfg.get("seconds", 3.0))
	for i in n:
		var age := fmod(time / period + float(i) / n, 1.0)
		var p := at + Vector2(sin(age * 4.0 + time * 0.5) * 4.0 + age * 10.0, -age * rise)
		col.a = float(cfg.get("alpha", 0.45)) * (1.0 - age)
		ci.draw_circle(p, (2.5 + age * 8.0) * Iso.SCALE * 0.5 * float(cfg.get("size", 1.0)), col)


## Slow light streaks drifting along the river.
static func river(ci: CanvasItem, tiles: Array, time: float) -> void:
	var cfg := _cfg("river")
	var n := int(cfg.get("streaks_per_tile", 2))
	var speed := float(cfg.get("speed", 0.25))
	for t in tiles:
		var tv: Vector2i = t
		var shade := 0.05 + 0.04 * sin(time * 0.8 + (tv.x + tv.y) * 0.6)
		ci.draw_colored_polygon(Iso.footprint(tv.x, tv.y, 1, 1), Color(1, 1, 1, shade))
		for i in n:
			var k := fmod(time * speed + i / float(n) + (tv.x * 0.37 + tv.y * 0.71), 1.0)
			var p := Iso.tile_to_world(tv.x - 0.5 + k, tv.y - 0.25 + i * 0.5 / n)
			var a := 0.22 * sin(k * PI)
			ci.draw_line(p, p + Vector2(Iso.TILE_W * 0.12, Iso.TILE_H * 0.06), Color(0.85, 0.95, 1.0, a), 1.5 * Iso.SCALE)
