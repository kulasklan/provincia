extends Node2D
## Game scene: wires the simulation, scenario, map view, camera, HUD and story window.
## Starts the scenario chosen in the menu (or the sandbox when run directly with F6).

const Iso = preload("res://scripts/iso.gd")
const SaveSystem = preload("res://scripts/save_system.gd")
const Inbox = preload("res://scripts/inbox.gd")
const Seasons = preload("res://scripts/sim/seasons.gd")
const MENU_SCENE := "res://scenes/Menu.tscn"

## Child nodes scenes/Main.tscn must have, and the script each must carry.
const REQUIRED_NODES := {
	"CitySim": "res://scripts/city_sim.gd",
	"Scenario": "res://scripts/scenario.gd",
	"Politics": "res://scripts/politics.gd",
	"CityView": "res://scripts/city_view.gd",
	"Camera": "res://scripts/camera_controller.gd",
	"HUD": "res://scripts/hud.gd",
	"Dialogue": "res://scripts/ui/dialogue.gd",
}

# get_node_or_null: a missing node gives a clear message below instead of a crash.
@onready var sim = get_node_or_null("CitySim")
@onready var scenario = get_node_or_null("Scenario")
@onready var view = get_node_or_null("CityView")
@onready var cam: Camera2D = get_node_or_null("Camera")
@onready var hud = get_node_or_null("HUD")
@onready var dialogue = get_node_or_null("Dialogue")
@onready var politics = get_node_or_null("Politics")

var inbox   # created in code (not in Main.tscn), so the editor can't lose it
var _speed_before_dialogue := 1
var _tint: CanvasModulate
var _ready_ok := false


## Lists missing nodes or nodes with the wrong script. Empty = the scene is complete.
func check_scene() -> Array:
	var problems := []
	for node_name in REQUIRED_NODES:
		var n := get_node_or_null(node_name)
		if n == null:
			problems.append("missing node '%s'" % node_name)
		elif n.get_script() == null or n.get_script().resource_path != REQUIRED_NODES[node_name]:
			problems.append("node '%s' should use %s" % [node_name, REQUIRED_NODES[node_name]])
	return problems


func _show_fatal(problems: Array) -> void:
	var msg := "scenes/Main.tscn is incomplete: %s.\n\nThis usually means Godot saved an old copy of the scene that it still had open.\n\nTo fix it:\n1. Close Godot.\n2. In the project folder run:  git checkout -- scenes/Main.tscn\n3. Open the project again (if Godot asks about files changed on disk, choose Reload)." % ", ".join(PackedStringArray(problems))
	push_error(msg.replace("\n", " "))
	var layer := CanvasLayer.new()
	layer.layer = 100
	add_child(layer)
	var bg := ColorRect.new()
	bg.color = Color(0.25, 0.05, 0.05)
	layer.add_child(bg)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var label := Label.new()
	label.text = "The game cannot start\n\n" + msg
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_size_override("font_size", 20)
	layer.add_child(label)
	label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	label.offset_left = 40
	label.offset_top = 40
	label.offset_right = -40


func _ready() -> void:
	var problems := check_scene()
	if not problems.is_empty():
		_show_fatal(problems)
		return
	_ready_ok = true
	_tint = CanvasModulate.new()   # season colour over the map (the HUD is not affected)
	add_child(_tint)
	view.set_sim(sim)
	inbox = Inbox.new()
	inbox.name = "Inbox"
	add_child(inbox)
	inbox.setup(sim, politics, scenario)   # first, so deadlines tick before new messages arrive
	scenario.setup(sim)
	politics.setup(sim, scenario)
	hud.setup(sim, view, scenario, self)
	scenario.story.connect(_on_story)
	# Events during play go to the inbox; the game keeps running.
	politics.decision.connect(inbox.add_decision)
	politics.notice.connect(inbox.add_story)
	scenario.notice.connect(inbox.add_story)
	sim.story.connect(inbox.add_story)
	inbox.arrived.connect(_on_inbox_arrived)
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
	cam.zoom = Vector2(0.6, 0.6)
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


## A red card slows 3x down to 1x (or pauses, if the player chose that in the menu).
func _on_inbox_arrived(item: Dictionary) -> void:
	if item.get("priority", "") != "red" or dialogue.is_open():
		return
	if GameData.settings.get("red_events_pause", false):
		sim.set_speed(0)
	else:
		var slow := int(GameData.decisions.get("inbox", {}).get("slow_to_speed_on_red", 1))
		if sim.speed > slow:
			sim.set_speed(slow)


func _on_dialogue_opened() -> void:
	_speed_before_dialogue = sim.speed   # if you had paused, it stays paused afterwards
	sim.set_speed(0)


func _on_dialogue_closed() -> void:
	if scenario.result != "lost":
		sim.set_speed(_speed_before_dialogue)


func _unhandled_input(event: InputEvent) -> void:
	if not _ready_ok or dialogue.is_open():
		return
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_SPACE:
		sim.set_speed(0 if sim.speed > 0 else 1)
