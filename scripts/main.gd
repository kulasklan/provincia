extends Node2D
## Game scene: wires the simulation, scenario, map view, camera, HUD and story window.
## Starts the scenario chosen in the menu (or the sandbox when run directly with F6).

const Iso = preload("res://scripts/iso.gd")
const SaveSystem = preload("res://scripts/save_system.gd")
const MENU_SCENE := "res://scenes/Menu.tscn"

@onready var sim = $CitySim
@onready var scenario = $Scenario
@onready var view = $CityView
@onready var cam: Camera2D = $Camera
@onready var hud = $HUD
@onready var dialogue = $Dialogue
@onready var politics = $Politics

const Decisions = preload("res://scripts/sim/decisions.gd")

const Seasons = preload("res://scripts/sim/seasons.gd")

var _speed_before_dialogue := 1
var _tint: CanvasModulate


func _ready() -> void:
	_tint = CanvasModulate.new()   # season colour over the map (the HUD is not affected)
	add_child(_tint)
	view.set_sim(sim)
	scenario.setup(sim)
	politics.setup(sim, scenario)
	hud.setup(sim, view, scenario, self)
	scenario.story.connect(_on_story)
	politics.decision.connect(_on_decision)
	sim.story.connect(func(title, paragraphs): _on_story(title, paragraphs, "event"))
	sim.stats_changed.connect(func(): _tint.color = Seasons.tint(sim.month))
	dialogue.opened.connect(_on_dialogue_opened)
	dialogue.all_closed.connect(_on_dialogue_closed)
	if GameData.load_on_start:
		GameData.load_on_start = false
		if load_game() == "":
			return
	var path: String = GameData.current_scenario_path
	if path == "":
		path = GameData.campaign.get("sandbox", "")
	start_scenario(path)


func start_scenario(path: String) -> void:
	var err: String = scenario.start(path)
	if err != "":
		push_error(err)
		hud.show_message(err)
		return
	_center_camera()
	sim.set_speed(1)   # a restarted scenario must not stay paused
	scenario.show_intro()


func save_game() -> String:
	return SaveSystem.save(sim, scenario)


func load_game() -> String:
	var err: String = SaveSystem.load_into(sim, scenario)
	if err == "":
		_center_camera()
	return err


func ask_return_to_menu() -> void:
	dialogue.open("Leave the province?", ["Anything you have not saved will be lost."],
		[["Stay", null], ["Return to menu", go_to_menu]])


func go_to_menu() -> void:
	get_tree().change_scene_to_file(MENU_SCENE)


## Move the camera to a tile (used by the Alerts list).
func focus_tile(t: Vector2i) -> void:
	cam.position = Iso.tile_to_world(t.x, t.y)
	cam._clamp()


func _center_camera() -> void:
	var w: float = sim.width
	var h: float = sim.height
	cam.bounds = Rect2(Vector2(-h * Iso.TILE_W * 0.5, 0), Vector2((w + h) * Iso.TILE_W * 0.5, (w + h) * Iso.TILE_H * 0.5))
	cam.position = Iso.tile_to_world(w * 0.5, h * 0.5)
	cam.make_current()


func _on_story(title: String, paragraphs: Array, kind: String) -> void:
	var buttons := []
	match kind:
		"intro":
			buttons = [["Begin", null]]
		"won":
			buttons = [["Keep building", null], ["Return to menu", go_to_menu]]
		"lost":
			buttons = [["Try again", func(): start_scenario(scenario.path)], ["Return to menu", go_to_menu]]
		_:
			buttons = [["Continue", null]]
	dialogue.open(title, paragraphs, buttons)


## A political decision: one button per choice, with its trade-offs spelled out.
func _on_decision(ev: Dictionary) -> void:
	var buttons := []
	var choices: Array = ev.get("choices", [])
	for i in choices.size():
		var c: Dictionary = choices[i]
		var effects: Dictionary = c.get("effects", {})
		var hint: String = Decisions.hint(effects)
		var reason: String = Decisions.blocked_reason(sim, effects)
		var text: String = c.get("label", "?")
		if hint != "":
			text += "      (%s)" % hint
		if reason != "":
			text += "  - %s" % reason
		buttons.append([text, func(): politics.choose(ev, i), reason])
	dialogue.open(ev.get("title", "Decision"), ev.get("text", []), buttons, true)


func _on_dialogue_opened() -> void:
	_speed_before_dialogue = sim.speed   # if you had paused, it stays paused afterwards
	sim.set_speed(0)


func _on_dialogue_closed() -> void:
	if scenario.result != "lost":
		sim.set_speed(_speed_before_dialogue)


func _unhandled_input(event: InputEvent) -> void:
	if dialogue.is_open():
		return
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_SPACE:
		sim.set_speed(0 if sim.speed > 0 else 1)
