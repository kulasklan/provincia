extends CanvasLayer
## Top bar (money, people, workers, food, date, speed), build toolbar, tile info,
## warnings, messages and the Stores & Trade window.

const TradePanel = preload("res://scripts/trade_panel.gd")
const HELP := "Left-click / drag: build    Right-click or Esc: cancel tool\nWASD / arrows / middle-drag: move    Wheel: zoom    Space: pause\nHover a building to see how it is doing.\nRed dot = needs a road. Orange dot = short of workers or goods."

var sim
var view
var scenario
var main
var _goals_panel: PanelContainer
var _goals: Label
var _funds: Label
var _pop: Label
var _workers: Label
var _food: Label
var _budget: Label
var _date: Label
var _info: Label
var _warn: Label
var _msg: Label
var _msg_time := 0.0
var _tool_buttons := {}
var _speed_buttons := {}
var _trade_panel: PanelContainer
var _trade_button: Button


func setup(s, v, sc, m) -> void:
	sim = s
	view = v
	scenario = sc
	main = m
	_build_ui()
	sim.stats_changed.connect(_refresh)
	scenario.changed.connect(_refresh)
	sim.message.connect(show_message)
	view.tool_changed.connect(_on_tool_changed)
	view.hover_changed.connect(_on_hover)
	_refresh()


func _process(delta: float) -> void:
	if _msg_time > 0.0:
		_msg_time -= delta
		_msg.modulate.a = clampf(_msg_time, 0.0, 1.0)


func show_message(text: String) -> void:
	_msg.text = text
	_msg_time = 3.0


# ---------- layout ----------

func _build_ui() -> void:
	var top := PanelContainer.new()
	add_child(top)
	top.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	var tb := HBoxContainer.new()
	tb.add_theme_constant_override("separation", 22)
	top.add_child(tb)
	_funds = _label(tb)
	_pop = _label(tb)
	_workers = _label(tb)
	_food = _label(tb)
	_budget = _label(tb)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tb.add_child(spacer)
	_date = _label(tb)
	for s in [[0, "Pause"], [1, "1x"], [3, "3x"]]:
		var sb := _button(tb, s[1])
		sb.pressed.connect(func(): sim.set_speed(s[0]))
		_speed_buttons[s[0]] = sb

	var bottom := PanelContainer.new()
	add_child(bottom)
	bottom.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	bottom.grow_vertical = Control.GROW_DIRECTION_BEGIN
	var bb := HFlowContainer.new()
	bb.add_theme_constant_override("h_separation", 6)
	bb.add_theme_constant_override("v_separation", 4)
	bottom.add_child(bb)
	for id in GameData.building_order:
		var def: Dictionary = GameData.buildings[id]
		if not def.get("buildable", true):
			continue
		var b := _button(bb, "%s %d" % [def["name"], int(def.get("cost", 0))])
		var tip: String = def.get("description", "")
		if int(def.get("workers", 0)) > 0:
			tip += "\nWorkers: %d" % int(def["workers"])
		if def.get("upkeep", 0) > 0:
			tip += "\nUpkeep: %s / month" % str(def["upkeep"])
		b.tooltip_text = tip
		b.pressed.connect(func(): _select(id))
		_tool_buttons[id] = b
	var bz := _button(bb, "Clear / Demolish")
	bz.tooltip_text = "Remove buildings or clear forest. Drag to clear an area."
	bz.pressed.connect(func(): _select(view.BULLDOZE))
	_tool_buttons[view.BULLDOZE] = bz
	_trade_button = _button(bb, "Stores & Trade")
	_trade_button.pressed.connect(_toggle_trade_panel)
	var save_b := _button(bb, "Save", false)
	save_b.pressed.connect(func(): _report(main.save_game(), "Game saved"))
	var load_b := _button(bb, "Load", false)
	load_b.pressed.connect(func(): _report(main.load_game(), "Game loaded"))
	var menu_b := _button(bb, "Menu", false)
	menu_b.pressed.connect(func(): main.ask_return_to_menu())

	# Left column: scenario goals, then tile info and warnings.
	var left := VBoxContainer.new()
	left.mouse_filter = Control.MOUSE_FILTER_IGNORE
	left.position = Vector2(8, 48)
	left.add_theme_constant_override("separation", 6)
	add_child(left)
	_goals_panel = PanelContainer.new()
	_goals_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	left.add_child(_goals_panel)
	_goals = Label.new()
	_goals_panel.add_child(_goals)
	var info_panel := PanelContainer.new()
	info_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	left.add_child(info_panel)
	var info_box := VBoxContainer.new()
	info_panel.add_child(info_box)
	_info = Label.new()
	info_box.add_child(_info)
	_warn = Label.new()
	_warn.add_theme_color_override("font_color", Color(1, 0.55, 0.4))
	info_box.add_child(_warn)

	_trade_panel = TradePanel.new()
	add_child(_trade_panel)
	_trade_panel.setup(sim)
	_trade_panel.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	_trade_panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_trade_panel.offset_top = 48
	_trade_panel.offset_right = -8
	_trade_panel.visible = false

	_msg = Label.new()
	add_child(_msg)
	_msg.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	_msg.offset_top = 90
	_msg.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_msg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_msg.add_theme_font_size_override("font_size", 20)
	_msg.add_theme_color_override("font_color", Color(1, 0.85, 0.4))
	_msg.add_theme_constant_override("outline_size", 6)
	_msg.add_theme_color_override("font_outline_color", Color.BLACK)
	_msg.modulate.a = 0.0


func _label(parent: Control) -> Label:
	var l := Label.new()
	parent.add_child(l)
	return l


func _report(error: String, ok_text: String) -> void:
	show_message(ok_text if error == "" else error)


func _button(parent: Control, text: String, toggle := true) -> Button:
	var b := Button.new()
	b.text = text
	b.toggle_mode = toggle
	b.focus_mode = Control.FOCUS_NONE   # so Space doesn't press buttons
	parent.add_child(b)
	return b


func _toggle_trade_panel() -> void:
	_trade_panel.visible = _trade_button.button_pressed
	_trade_panel.refresh()


func _select(id: String) -> void:
	view.set_tool("" if view.tool == id else id)


func _on_tool_changed(t: String) -> void:
	for id in _tool_buttons:
		_tool_buttons[id].set_pressed_no_signal(id == t)


# ---------- content ----------

func _refresh() -> void:
	var st: Dictionary = sim.stats
	_funds.text = "Denarii: %d" % int(sim.funds)
	_funds.add_theme_color_override("font_color", Color(1, 0.4, 0.4) if sim.funds < 0 else Color(1, 0.9, 0.5))
	_pop.text = "Population: %d" % sim.population
	_workers.text = "Workers: %d   Jobs: %d" % [int(st.get("labor", 0)), int(st.get("jobs", 0))]
	var food_name := GameData.good_name("food")
	_food.text = "%s: %d  (+%d / -%d)" % [food_name, int(sim.stock.get("food", 0)),
		roundi(st.get("made", {}).get("food", 0)), roundi(st.get("used", {}).get("food", 0))]
	_budget.text = "Last month: +%d / -%d" % [int(st.get("income", 0)), int(st.get("expense", 0))]
	_date.text = sim.date_text()
	for s in _speed_buttons:
		_speed_buttons[s].set_pressed_no_signal(s == sim.speed)

	var warnings := []
	if st.get("immigration_blocked", false):
		warnings.append("Too many unemployed (%d) - new settlers stay away. Build workplaces!" % int(st["unemployed"]))
	elif int(st.get("unemployed", 0)) > 0:
		warnings.append("Unemployed: %d" % int(st["unemployed"]))
	if int(st.get("jobs", 0)) > int(st.get("labor", 0)):
		warnings.append("Not enough workers - %d jobs empty, buildings work slower." % (int(st["jobs"]) - int(st["labor"])))
	if sim.funds < 0:
		var limit := int(scenario.data.get("lose_if_debt_months", 0))
		if limit > 0:
			warnings.append("In debt for %d of %d months allowed - then you are recalled!" % [scenario.debt_months, limit])
		else:
			warnings.append("The treasury is in debt - you can't build.")
	if sim.embargo_months > 0:
		warnings.append("Trade routes closed for %d more months." % sim.embargo_months)
	_warn.text = "\n".join(PackedStringArray(warnings))
	_workers.add_theme_color_override("font_color", Color(1, 0.55, 0.4) if warnings.size() > 0 and sim.funds >= 0 else Color.WHITE)

	for id in _tool_buttons:
		if id != view.BULLDOZE:
			_tool_buttons[id].visible = sim.is_allowed(id)
	_refresh_goals()
	if _trade_panel.visible:
		_trade_panel.refresh()
	_on_hover(view.hover)


func _refresh_goals() -> void:
	var goals: Array = scenario.goals()
	_goals_panel.visible = not goals.is_empty()
	if goals.is_empty():
		return
	var lines := [scenario.title()]
	var left: int = scenario.months_left()
	if scenario.result == "won":
		lines.append("COMPLETED")
	elif scenario.result == "lost":
		lines.append("FAILED")
	elif left >= 0:
		var when := "at the end" if scenario.data.get("win_mode", "reach") == "survive" else "before time runs out"
		lines.append("%d months left - reach goals %s:" % [left, when])
	for g in goals:
		var p: Dictionary = scenario.goal_progress(g)
		lines.append("%s %s   (%d / %d)" % ["[x]" if p["done"] else "[  ]", p["label"], int(p["current"]), int(p["target"])])
	_goals.text = "\n".join(PackedStringArray(lines))


func _on_hover(t: Vector2i) -> void:
	if not sim.in_bounds(t.x, t.y):
		_info.text = HELP
		return
	var u: int = sim.uid_at(t)
	if u == -1:
		var td: Dictionary = sim.terrain_def(t)
		var note := "can build" if td.get("buildable", true) else ("clear it first" if td.get("clearable", false) else "can't build houses here")
		_info.text = "%s  (%s)\n\n%s" % [td.get("name", "?"), note, HELP]
		return
	var b: Dictionary = sim.buildings[u]
	var def: Dictionary = sim.def_of(b)
	var lines := [def.get("name", "?")]
	var workers := int(def.get("workers", 0))
	if workers > 0:
		lines.append("Workers: %d / %d" % [roundi(b.get("staff", 0.0)), workers])
	match def.get("type", ""):
		"house":
			_house_lines(b, lines)
		"producer":
			lines.append(_recipe_text(def))
			lines.append("Status: %s  (%d%%)" % [b.get("status", "-"), roundi(b.get("output", 0.0) * 100)])
		"service":
			lines.append("Serves %d houses (reach %d of %d road tiles)" % [
				sim.houses_served_by(b).size(), sim.service_range(b), int(def.get("range", 0))])
		"storage":
			var stor: Dictionary = def.get("storage", {})
			var names := PackedStringArray()
			for g in stor.get("goods", []):
				names.append(GameData.good_name(g))
			lines.append("Room for %d more of: %s" % [int(stor.get("capacity", 0)), ", ".join(names)])
		"trade":
			lines.append("Moves up to %d goods / month (now %d)" % [
				int(def.get("trade_capacity", 0)), roundi(float(def.get("trade_capacity", 0)) * sim.staff_ratio(b))])
			lines.append("Set up trade in 'Stores & Trade'")
	if not b["connected"]:
		lines.append("! Needs a road next to it")
	if def.get("upkeep", 0) > 0:
		lines.append("Upkeep: %s / month" % str(def["upkeep"]))
	_info.text = "\n".join(PackedStringArray(lines))


func _house_lines(b: Dictionary, lines: Array) -> void:
	var tiers := GameData.housing_tiers
	var tier: Dictionary = tiers[b["tier"]]
	lines.append("%s - %d / %d residents" % [tier["name"], b["pop"], sim.house_capacity(b)])
	var have := ["Water: %s" % ("yes" if b["water"] else "no")]
	for g in GameData.goods_order:
		if float(GameData.goods[g].get("consumed_per_resident", 0)) > 0:
			have.append("%s: %s" % [GameData.good_name(g), "yes" if b.get(g, false) else "no"])
	lines.append("    ".join(PackedStringArray(have)))
	if b["tier"] + 1 < tiers.size():
		var nxt: Dictionary = tiers[b["tier"] + 1]
		var needs := PackedStringArray()
		for n in nxt.get("needs", []):
			needs.append("water" if n == "water" else GameData.good_name(n).to_lower())
		lines.append("To become %s it needs: %s" % [nxt["name"], ", ".join(needs)])


func _recipe_text(def: Dictionary) -> String:
	var outs := PackedStringArray()
	for g in def.get("produces", {}):
		outs.append("%d %s" % [int(def["produces"][g]), GameData.good_name(g).to_lower()])
	var ins := PackedStringArray()
	for g in def.get("consumes", {}):
		ins.append("%d %s" % [int(def["consumes"][g]), GameData.good_name(g).to_lower()])
	var text := "Makes " + ", ".join(outs)
	if ins.size() > 0:
		text += " from " + ", ".join(ins)
	return text + " / month (full staff)"
