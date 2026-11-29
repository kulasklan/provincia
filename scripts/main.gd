extends Node2D
## Wires the simulation, map view, camera and HUD together and loads the sandbox map.

const Iso = preload("res://scripts/iso.gd")

@onready var sim = $CitySim
@onready var view = $CityView
@onready var cam: Camera2D = $Camera
@onready var hud = $HUD


func _ready() -> void:
	view.set_sim(sim)
	hud.setup(sim, view)
	var map := GameData.load_map(GameData.econ("default_map", "res://data/maps/sandbox.json"))
	sim.setup(map)
	var w: float = sim.width
	var h: float = sim.height
	cam.bounds = Rect2(Vector2(-h * Iso.TILE_W * 0.5, 0), Vector2((w + h) * Iso.TILE_W * 0.5, (w + h) * Iso.TILE_H * 0.5))
	cam.position = Iso.tile_to_world(w * 0.35, h * 0.5)
	cam.make_current()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_SPACE:
		sim.set_speed(0 if sim.speed > 0 else 1)
