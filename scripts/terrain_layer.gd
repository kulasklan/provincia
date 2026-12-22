extends Node2D
## The flat ground (grass, river, hills) under the city. Drawn behind CityView and only
## redrawn when the map or the season changes, so the city can animate every frame cheaply.
## Trees and rocks stand up, so CityView draws them depth-sorted with the buildings.

const Iso = preload("res://scripts/iso.gd")

var sim
var _textures := {}


func set_sim(s) -> void:
	sim = s
	sim.map_changed.connect(queue_redraw)
	sim.stats_changed.connect(queue_redraw)   # monthly: season tints change
	queue_redraw()


func _draw() -> void:
	if sim == null or sim.width == 0:
		return
	for y in sim.height:
		for x in sim.width:
			var tid: String = sim.terrain[sim.idx(x, y)]
			var td: Dictionary = GameData.terrain[tid]
			var pts := Iso.footprint(x, y, 1, 1)
			var tex := _texture(td.get("sprite", ""))
			if tex:
				draw_texture(tex, pts[2] - Vector2(tex.get_width() / 2.0, tex.get_height()))
				continue
			var c: Color = sim.terrain_color(tid)
			if (x + y) % 2 == 1:
				c = c.darkened(0.05)
			draw_colored_polygon(pts, c)


func _texture(path: String) -> Texture2D:
	if path == "":
		return null
	if not _textures.has(path):
		_textures[path] = load(path) if ResourceLoader.exists(path) else null
	return _textures[path]
