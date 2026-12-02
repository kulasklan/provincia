extends Control
## Title screen: campaign intro, scenario list with details, free build, continue, quit.

const Scenario = preload("res://scripts/scenario.gd")
const SaveSystem = preload("res://scripts/save_system.gd")
const CitySim = preload("res://scripts/city_sim.gd")
const GAME_SCENE := "res://scenes/Main.tscn"
const GOLD := Color(0.95, 0.8, 0.45)

var _selected := ""
var _choice_buttons := {}   # path -> Button
var _d_title: Label
var _d_sub: Label
var _d_body: Label


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var bg := ColorRect.new()
	bg.color = Color(0.11, 0.09, 0.07)
	add_child(bg)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var margin := MarginContainer.new()
	add_child(margin)
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 40)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 40)
	margin.add_child(row)

	# Left column
	var left := VBoxContainer.new()
	left.custom_minimum_size.x = 430
	left.add_theme_constant_override("separation", 10)
	row.add_child(left)
	var title := _label(left, String(GameData.campaign.get("title", "Provincia")).to_upper(), 54, GOLD)
	title.add_theme_constant_override("outline_size", 8)
	title.add_theme_color_override("font_outline_color", Color(0.3, 0.18, 0.05))
	_label(left, GameData.campaign.get("tagline", ""), 18, Color(0.85, 0.75, 0.6))
	_wrap(_label(left, GameData.campaign.get("intro", ""), 15, Color(0.85, 0.83, 0.78)))
	left.add_child(HSeparator.new())
	_label(left, "Campaign", 20, GOLD)
	var done: Dictionary = GameData.completed_scenarios()
	var numerals := ["I", "II", "III", "IV", "V", "VI", "VII", "VIII", "IX", "X"]
	var paths: Array = GameData.campaign.get("scenarios", [])
	for i in paths.size():
		var sc: Dictionary = GameData.load_json(paths[i])
		var text := "%s.  %s" % [numerals[i] if i < numerals.size() else str(i + 1), sc.get("title", "?")]
		if done.has(sc.get("id", "")):
			text += "   (completed)"
		_add_choice(left, paths[i], text)
	_label(left, "Other", 20, GOLD)
	var sandbox: String = GameData.campaign.get("sandbox", "")
	if sandbox != "":
		_add_choice(left, sandbox, "Free Build (no goals)")
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left.add_child(spacer)
	var red_pause := CheckBox.new()
	red_pause.text = "Red (important) events pause the game"
	red_pause.tooltip_text = "Off: red events only slow 3x down to 1x. On: they pause the game until you press 1x or Space."
	red_pause.focus_mode = Control.FOCUS_NONE
	red_pause.button_pressed = GameData.settings.get("red_events_pause", false)
	red_pause.toggled.connect(func(on): GameData.set_setting("red_events_pause", on))
	left.add_child(red_pause)
	var cont := _button(left, _continue_text())
	cont.disabled = not SaveSystem.exists()
	cont.pressed.connect(_continue)
	var quit_b := _button(left, "Quit")
	quit_b.pressed.connect(func(): get_tree().quit())

	# Right column: details of the selected scenario
	var panel := PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.17, 0.14, 0.1)
	style.border_color = Color(0.6, 0.48, 0.25)
	style.set_border_width_all(2)
	style.set_corner_radius_all(6)
	style.set_content_margin_all(28)
	panel.add_theme_stylebox_override("panel", style)
	row.add_child(panel)
	var right := VBoxContainer.new()
	right.add_theme_constant_override("separation", 12)
	panel.add_child(right)
	_d_title = _label(right, "", 32, GOLD)
	_d_sub = _label(right, "", 16, Color(0.8, 0.7, 0.55))
	right.add_child(HSeparator.new())
	_d_body = _wrap(_label(right, "", 17, Color(0.92, 0.9, 0.85)))
	_d_body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var begin := _button(right, "Begin")
	begin.custom_minimum_size = Vector2(200, 44)
	begin.size_flags_horizontal = Control.SIZE_SHRINK_END
	begin.pressed.connect(_start_selected)

	if paths.size() > 0:
		_select(paths[0])


func _add_choice(parent: Control, path: String, text: String) -> void:
	var b := _button(parent, text)
	b.toggle_mode = true
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.pressed.connect(func(): _select(path))
	_choice_buttons[path] = b


func _select(path: String) -> void:
	_selected = path
	for p in _choice_buttons:
		_choice_buttons[p].set_pressed_no_signal(p == path)
	var sc: Dictionary = GameData.load_json(path)
	_d_title.text = sc.get("title", "?")
	_d_sub.text = sc.get("subtitle", "")
	var lines := [sc.get("description", "")]
	var goals: Array = sc.get("goals", [])
	if not goals.is_empty():
		var when := "at the end of the time limit" if sc.get("win_mode", "reach") == "survive" else "to win"
		lines.append("Goals %s:" % when)
		for g in goals:
			lines.append("   -  " + Scenario.describe_goal(g))
	var months := int(sc.get("time_limit_months", 0))
	if months > 0:
		lines.append("Time limit: %s" % (("%d years" % (months / 12.0)) if months % 12 == 0 else ("%d months" % months)))
	else:
		lines.append("No time limit.")
	lines.append("Starting treasury: %d denarii" % int(sc.get("start_funds", 0)))
	var debt := int(sc.get("lose_if_debt_months", 0))
	if debt > 0:
		lines.append("You are recalled after %d months in debt." % debt)
	if sc.has("allowed_buildings"):
		lines.append("Only some buildings are available here.")
	if not sc.get("events", []).is_empty():
		lines.append("Expect trouble along the way.")
	_d_body.text = "\n\n".join(PackedStringArray([lines[0], "\n".join(PackedStringArray(lines.slice(1)))]))


func _start_selected() -> void:
	GameData.current_scenario_path = _selected
	GameData.load_on_start = false
	get_tree().change_scene_to_file(GAME_SCENE)


func _continue() -> void:
	GameData.load_on_start = true
	get_tree().change_scene_to_file(GAME_SCENE)


func _continue_text() -> String:
	var data := SaveSystem.read()
	if data.is_empty():
		return "Continue saved game"
	var path: String = data.get("scenario", {}).get("path", "")
	var sc: Dictionary = GameData.load_json(path) if path != "" else {"title": "Free Build"}   # older saves had no scenario
	var m := clampi(int(data.get("month", 0)), 0, 11)
	return "Continue: %s (%s %d AD)" % [sc.get("title", "saved game"), CitySim.MONTHS[m], int(data.get("year", 0))]


func _label(parent: Control, text: String, font_size: int, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", color)
	parent.add_child(l)
	return l


func _wrap(l: Label) -> Label:
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l


func _button(parent: Control, text: String) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size.y = 36
	parent.add_child(b)
	return b
