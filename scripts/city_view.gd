extends Node2D
## Draws the map and buildings as placeholder iso shapes, and handles build tools.
## If a data entry has a valid `sprite` path, that texture is drawn instead of the shape.

const Iso = preload("res://scripts/iso.gd")
const Defense = preload("res://scripts/sim/defense.gd")
const Effects = preload("res://scripts/view_effects.gd")
const Walkers = preload("res://scripts/walkers.gd")
const BULLDOZE := "bulldoze"

signal tool_changed(tool: String)
signal hover_changed(tile: Vector2i)
signal tile_clicked(tile: Vector2i)   # left click with no build tool

var selected_uid := -1   # building outlined as "selected" (pinned in the info panel)

var sim
var tool := ""
var hover := Vector2i(-9999, -9999)
var dragging := false
var drag_start := Vector2i.ZERO
var _textures := {}
var _font: Font
var _defense_grid := PackedFloat32Array()   # cached ratings for the defense overlay
var _defense_dirty := true
var _flat := []           # roads and other flat buildings (drawn first)
var _sorted := []         # [depth key, kind, ref] for buildings, trees and rocks, back to front
var _order_dirty := true
var _terrain: Node2D
var _water_tiles := []    # river tiles (animated)
var _walkers = Walkers.new()   # decoration only
var _time := 0.0

const KIND_BUILDING := 0
const KIND_DECOR := 1


func _ready() -> void:
	_font = ThemeDB.fallback_font
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS   # big sprites drawn small stay smooth


func set_sim(s) -> void:
	sim = s
	_terrain = Node2D.new()
	_terrain.name = "Terrain"
	_terrain.set_script(load("res://scripts/terrain_layer.gd"))
	_terrain.show_behind_parent = true
	add_child(_terrain)
	_terrain.set_sim(sim)
	sim.map_changed.connect(queue_redraw)
	sim.map_changed.connect(func(): _order_dirty = true)
	sim.map_changed.connect(func(): _defense_dirty = true)
	sim.stats_changed.connect(func(): _defense_dirty = true)


func set_tool(t: String) -> void:
	tool = t
	dragging = false
	tool_changed.emit(tool)
	queue_redraw()


func _process(delta: float) -> void:
	_time += delta
	if sim != null:
		_walkers.update(sim, delta)
	queue_redraw()   # water, smoke and walkers move every frame
	var t := Iso.world_to_tile(get_global_mouse_position())
	if t != hover:
		hover = t
		hover_changed.emit(hover)
		queue_redraw()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed and tool == "":
				tile_clicked.emit(hover)
			elif event.pressed and tool != "":
				dragging = true
				drag_start = hover
				queue_redraw()
			elif not event.pressed and dragging:
				_apply()
				dragging = false
				queue_redraw()
		elif event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
			if dragging:
				dragging = false
				queue_redraw()
			else:
				set_tool("")
	elif event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		set_tool("")


# ---------- placement ----------

func _tool_size() -> Vector2i:
	return Vector2i.ONE if tool == BULLDOZE else sim.footprint(tool)


## Anchor tiles the current tool would act on (single click, line, or area drag).
func _placements() -> Array:
	if tool == "":
		return []
	var mode: String = "area" if tool == BULLDOZE else GameData.buildings[tool].get("placement", "single")
	var size := _tool_size()
	var offset := Vector2i(floori((size.x - 1) / 2.0), floori((size.y - 1) / 2.0))   # centre the footprint on the cursor
	if not dragging or mode == "single":
		return [hover - offset]
	var a := drag_start
	var b := hover
	var out := []
	if mode == "line":
		var p := a
		out.append(p)
		while p.x != b.x:
			p.x += signi(b.x - a.x)
			out.append(p)
		while p.y != b.y:
			p.y += signi(b.y - a.y)
			out.append(p)
	else:
		for y in range(mini(a.y, b.y), maxi(a.y, b.y) + 1, size.y):
			for x in range(mini(a.x, b.x), maxi(a.x, b.x) + 1, size.x):
				out.append(Vector2i(x, y) - offset)
	return out


func _apply() -> void:
	var first_error := ""
	for p in _placements():
		var err: String
		if tool == BULLDOZE:
			err = sim.demolish(p.x, p.y)
			if err == "none":
				err = ""
		else:
			err = sim.place(tool, p.x, p.y)
		if err != "" and first_error == "":
			first_error = err
	if first_error != "":
		sim.message.emit(first_error)


# ---------- drawing ----------

func _draw() -> void:
	if sim == null or sim.width == 0:
		return
	if _order_dirty:
		_rebuild_order()
	Effects.river(self, _water_tiles, _time)
	for b in _flat:
		_draw_building(b)
	_draw_defense_overlay()
	_draw_flood_zone()
	_draw_service_reach()
	# Walkers are merged into the back-to-front order so buildings in front hide them.
	var people := []
	for w in _walkers.list:
		var p: Vector2 = _walkers.tile_pos(w)
		people.append([2.0 * (p.x + p.y) + 0.01, w])
	people.sort_custom(func(a, c): return a[0] < c[0])
	var wi := 0
	for item in _sorted:
		while wi < people.size() and people[wi][0] < item[0]:
			_walkers.draw_walker(self, people[wi][1])
			wi += 1
		if item[1] == KIND_BUILDING:
			_draw_building(item[2])
		else:
			_draw_decor(item[2])
	while wi < people.size():
		_walkers.draw_walker(self, people[wi][1])
		wi += 1
	_draw_selection()
	_draw_preview()


## Blue tint on tiles a great flood can reach: shown while building, or when a flood is announced.
func _draw_flood_zone() -> void:
	if (tool == "" or tool == BULLDOZE) and sim.river_forecast != "bad_flood":
		return
	var col := Color(0.25, 0.5, 1.0, 0.22)
	for y in sim.height:
		for x in sim.width:
			if sim.tile_in_flood_zone(Vector2i(x, y)):
				draw_colored_polygon(Iso.footprint(x, y, 1, 1), col)


func defense_tool_selected() -> bool:
	return tool != "" and tool != BULLDOZE and Defense.is_defense_building(tool)


## While placing a palisade, gate, watchtower or barracks: every tile coloured by its
## defense rating, from red (none) through yellow to green (strong).
func _draw_defense_overlay() -> void:
	if not defense_tool_selected():
		return
	if _defense_dirty or _defense_grid.size() != sim.width * sim.height:
		_defense_grid = Defense.rating_grid(sim)
		_defense_dirty = false
	var cap := float(GameData.defense.get("max_rating", 100))
	var water: String = GameData.river.get("water_terrain", "water")
	for y in sim.height:
		for x in sim.width:
			var i: int = sim.idx(x, y)
			if sim.terrain[i] == water:
				continue
			var v: float = _defense_grid[i] / cap
			var col: Color
			if v <= 0.0:
				col = Color(0.9, 0.15, 0.1, 0.22)
			elif v < 0.5:
				col = Color(0.95, 0.45, 0.1).lerp(Color(0.95, 0.85, 0.2), v * 2.0)
				col.a = 0.32
			else:
				col = Color(0.95, 0.85, 0.2).lerp(Color(0.2, 0.85, 0.3), (v - 0.5) * 2.0)
				col.a = 0.36
			draw_colored_polygon(Iso.footprint(x, y, 1, 1), col)


func _draw_selection() -> void:
	if not sim.buildings.has(selected_uid):
		return
	var b: Dictionary = sim.buildings[selected_uid]
	var h := _height_of(b)
	var pts := Iso.footprint(b["x"], b["y"], b["w"], b["h"])
	draw_polyline(_closed(pts), Color(1, 0.9, 0.2), 2.5)
	if h > 0.0:
		var up := Vector2(0, -h)
		var top := PackedVector2Array([pts[0] + up, pts[1] + up, pts[2] + up, pts[3] + up])
		draw_polyline(_closed(top), Color(1, 0.9, 0.2), 2.5)
		for i in 4:
			draw_line(pts[i], top[i], Color(1, 0.9, 0.2), 1.5)


## Depth key: twice the footprint's centre (x + y). For square footprints that don't overlap,
## the one further back always gets the smaller key, so drawing in key order is correct.
static func depth_key(x: float, y: float, w: int, h: int) -> float:
	return 2.0 * x + w - 1 + 2.0 * y + h - 1


func _rebuild_order() -> void:
	_order_dirty = false
	_flat.clear()
	_sorted.clear()
	_water_tiles.clear()
	var water: String = GameData.river.get("water_terrain", "water")
	for y in sim.height:
		for x in sim.width:
			if sim.terrain[sim.idx(x, y)] == water:
				_water_tiles.append(Vector2i(x, y))
	for b in sim.buildings.values():
		if _height_of(b) <= 0.0:
			_flat.append(b)
		else:
			_sorted.append([depth_key(b["x"], b["y"], b["w"], b["h"]), KIND_BUILDING, b])
	for y in sim.height:
		for x in sim.width:
			var i: int = sim.idx(x, y)
			if sim.owner_uid[i] == -1 and GameData.terrain[sim.terrain[i]].get("decor", "") != "":
				_sorted.append([depth_key(x, y, 1, 1), KIND_DECOR, Vector2i(x, y)])
	_sorted.sort_custom(func(a, c): return a[0] < c[0])


## A tree or rock standing on a tile.
func _draw_decor(t: Vector2i) -> void:
	var tid: String = sim.terrain[sim.idx(t.x, t.y)]
	var c: Color = sim.terrain_color(tid)
	var base := Iso.tile_to_world(t.x, t.y)
	match GameData.terrain[tid].get("decor", ""):
		"tree":
			draw_colored_polygon(PackedVector2Array([
				base + Iso.SCALE * Vector2(-9, 4), base + Iso.SCALE * Vector2(9, 4), base + Iso.SCALE * Vector2(0, -22)]), c.darkened(0.35))
		"rock":
			draw_colored_polygon(PackedVector2Array([
				base + Iso.SCALE * Vector2(-16, 6), base + Iso.SCALE * Vector2(14, 6), base + Iso.SCALE * Vector2(-2, -10)]), c.lightened(0.15))
			draw_colored_polygon(PackedVector2Array([
				base + Iso.SCALE * Vector2(-2, 6), base + Iso.SCALE * Vector2(14, 6), base + Iso.SCALE * Vector2(-2, -10)]), c.darkened(0.2))


func _height_of(b: Dictionary) -> float:
	var def: Dictionary = GameData.buildings[b["id"]]
	if def.get("type", "") == "house":
		return float(GameData.housing_tiers[b["tier"]].get("height", 10)) * Iso.SCALE
	return float(def.get("height", 10)) * Iso.SCALE


func _draw_building(b: Dictionary) -> void:
	var def: Dictionary = GameData.buildings[b["id"]]
	var is_house: bool = def.get("type", "") == "house"
	var color: Color
	var sprite: String
	var label: String
	if is_house:
		var tier: Dictionary = GameData.housing_tiers[b["tier"]]
		color = tier["_color"]
		sprite = tier.get("sprite", "")
		label = str(b["pop"]) if b["pop"] > 0 else ""
		if b["pop"] == 0:
			color = color.lerp(Color(0.6, 0.6, 0.6), 0.5)   # empty plot looks faded
	else:
		color = def["_color"]
		sprite = def.get("sprite", "")
		label = def.get("label", "")
	var h := _height_of(b)
	var pts := Iso.footprint(b["x"], b["y"], b["w"], b["h"])
	var tex := _texture(sprite)
	var top_center: Vector2 = (pts[0] + pts[2]) * 0.5 - Vector2(0, h)
	if tex:
		var faded: bool = is_house and b["pop"] == 0   # empty plot: a pale picture
		var top: float = _draw_sprite(tex, sprite, pts[2], b["w"] + b["h"], Color(1, 1, 1, 0.55) if faded else Color.WHITE)
		top_center.y = minf(top_center.y, top + 12.0 * Iso.SCALE)
		label = ""   # the picture says what it is (house numbers are in the info panel)
		var fr := _sprite_frame(tex, sprite, pts[2], b["w"] + b["h"])
		Effects.draw_for_building(self, sim, b, sprite, fr[0], fr[1], top_center, _time)
	else:
		_draw_box(pts, h, color)
		Effects.draw_for_building(self, sim, b, "", Vector2.ZERO, 1.0, top_center, _time)
	if label != "":
		_draw_text(top_center + Vector2(0, 4) * Iso.SCALE, label, roundi(11 * Iso.SCALE), Color.WHITE)
	if not b["connected"] and def.get("type", "") != "road":
		draw_circle(top_center - Vector2(0, 10) * Iso.SCALE, 5 * Iso.SCALE, Color(0.9, 0.15, 0.1))   # red: needs a road
	elif _has_problem(b, def):
		draw_circle(top_center - Vector2(0, 10) * Iso.SCALE, 5 * Iso.SCALE, Color(1.0, 0.6, 0.1))    # orange: workers/input/storage problem


func _has_problem(b: Dictionary, def: Dictionary) -> bool:
	if int(def.get("workers", 0)) > 0 and sim.staff_ratio(b) < 0.999:
		return true
	var status: String = b.get("status", "Working")
	return def.get("type", "") == "producer" and not status.begins_with("Working") \
		and status != "Waiting for next month"


func _draw_box(pts: PackedVector2Array, h: float, color: Color) -> void:
	var up := Vector2(0, -h)
	if h > 0.0:
		draw_colored_polygon(PackedVector2Array([pts[3], pts[2], pts[2] + up, pts[3] + up]), color.darkened(0.35))
		draw_colored_polygon(PackedVector2Array([pts[2], pts[1], pts[1] + up, pts[2] + up]), color.darkened(0.2))
	var top := PackedVector2Array([pts[0] + up, pts[1] + up, pts[2] + up, pts[3] + up, pts[0] + up])
	draw_colored_polygon(top.slice(0, 4), color)
	draw_polyline(top, color.darkened(0.45), 1.0)


## When hovering a well or market (no tool selected), show the roads it reaches.
func _draw_service_reach() -> void:
	if tool != "":
		return
	var u: int = sim.uid_at(hover)
	if u == -1:
		return
	var b: Dictionary = sim.buildings[u]
	if sim.type_of(b) != "service":
		return
	for r in sim.road_reach(b):
		draw_colored_polygon(Iso.footprint(r.x, r.y, 1, 1), Color(1, 0.95, 0.3, 0.45))
	for hu in sim.houses_served_by(b):
		var hb: Dictionary = sim.buildings[hu]
		draw_polyline(_closed(Iso.footprint(hb["x"], hb["y"], hb["w"], hb["h"])), Color(1, 0.95, 0.3), 2.0)


func _draw_preview() -> void:
	if not sim.in_bounds(hover.x, hover.y) and not dragging:
		return
	if tool == "":
		draw_polyline(_closed(Iso.footprint(hover.x, hover.y, 1, 1)), Color(1, 1, 1, 0.7), 1.5)
		return
	var size := _tool_size()
	var list := _placements()
	var total := 0
	var cost := 0 if tool == BULLDOZE else int(GameData.buildings[tool].get("cost", 0))
	for p in list:
		var ok: bool
		if tool == BULLDOZE:
			ok = sim.in_bounds(p.x, p.y) and (sim.uid_at(p) != -1 or sim.terrain_def(p).get("clearable", false))
		else:
			ok = sim.check_place(tool, p.x, p.y) == ""
			if ok:
				total += cost
		var col := Color(0.3, 1, 0.4, 0.5) if ok else Color(1, 0.25, 0.2, 0.5)
		if tool == BULLDOZE and ok:
			col = Color(1, 0.55, 0.1, 0.55)
		draw_colored_polygon(Iso.footprint(p.x, p.y, size.x, size.y), col)
	if tool != BULLDOZE and total > 0:
		_draw_text(Iso.tile_to_world(hover.x, hover.y) - Vector2(0, 30) * Iso.SCALE, "%d denarii" % total, roundi(13 * Iso.SCALE), Color(1, 1, 0.7))


func _draw_text(center: Vector2, text: String, font_size: int, color: Color) -> void:
	var w := 120.0 * Iso.SCALE
	var pos := center + Vector2(-w / 2.0, font_size * 0.35)
	draw_string_outline(_font, pos, text, HORIZONTAL_ALIGNMENT_CENTER, w, font_size, 3, Color(0, 0, 0, 0.8))
	draw_string(_font, pos, text, HORIZONTAL_ALIGNMENT_CENTER, w, font_size, color)


func _closed(pts: PackedVector2Array) -> PackedVector2Array:
	var c := pts.duplicate()
	c.append(pts[0])
	return c


## Stand a sprite on its tiles: its anchor (plinth bottom corner, from data/sprites.json)
## goes on the footprint's bottom corner. Imported sprites are drawn at a higher resolution
## than the tile, so they are scaled down here and stay sharp when zooming in.
## fp_sum = footprint width + height in tiles; a sprite drawn for another size is scaled to fit.
## Returns the y of the picture's top edge.
func _draw_sprite(tex: Texture2D, path: String, bottom: Vector2, fp_sum: int, tint := Color.WHITE) -> float:
	var fr := _sprite_frame(tex, path, bottom, fp_sum)
	draw_texture_rect(tex, Rect2(fr[0], tex.get_size() * fr[1]), false, tint)
	return fr[0].y


## [top-left corner in the world, scale] for a sprite standing with its anchor on bottom.
func _sprite_frame(tex: Texture2D, path: String, bottom: Vector2, fp_sum: int) -> Array:
	var info: Dictionary = GameData.sprites.get("sprites", {}).get(path, {})
	if info.is_empty():
		return [bottom - Vector2(tex.get_width() / 2.0, tex.get_height()), 1.0]
	var s: float = Iso.TILE_W / float(GameData.sprites.get("import_tile_w", Iso.TILE_W))
	s *= float(fp_sum) / float(info["footprint"][0] + info["footprint"][1])
	return [bottom - Vector2(info["anchor"][0], info["anchor"][1]) * s, s]


func _texture(path: String) -> Texture2D:
	if path == "":
		return null
	if not _textures.has(path):
		_textures[path] = load(path) if ResourceLoader.exists(path) else null
	return _textures[path]
