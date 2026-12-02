extends CanvasLayer
## Top bar (clickable numbers with breakdowns), build toolbar, goals, tile/building info
## (hover, or click to pin), alerts list, warnings, messages and the Stores & Trade window.
## All explanation text comes from advisor.gd.

const TradePanel = preload("res://scripts/trade_panel.gd")
const FactionsPanel = preload("res://scripts/ui/factions_panel.gd")
const InboxPanel = preload("res://scripts/ui/inbox_panel.gd")
const InboxDetail = preload("res://scripts/ui/inbox_detail.gd")
const LEFT_WIDTH := 500.0    # info panel text width (left column)
const RIGHT_WIDTH := 440.0   # breakdown text width (right column) - together they fit in 1280 px
const Advisor = preload("res://scripts/advisor.gd")
const Defense = preload("res://scripts/sim/defense.gd")
const HELP := "Left-click / drag: build    Right-click or Esc: cancel tool\nWASD / arrows / middle-drag: move    Wheel: zoom    Space: pause\nHover or click a building to see how it is doing and why.\nClick the numbers in the top bar for a breakdown.\nRed dot = needs a road. Orange dot = short of workers or goods."

var sim
var view
var scenario
var main
var _goals_panel: PanelContainer
var _goals: Label
var _funds: Button
var _pop: Button
var _workers: Button
var _food: Button
var _favor: Button   # compact faction meters in the top bar
var _date: Label
var _info: Label
var _warn: Label
var _msg: Label
var _msg_time := 0.0
var _tool_buttons := {}
var _speed_buttons := {}
var _trade_panel: PanelContainer
var _trade_button: Button
var _alerts_box: VBoxContainer
var _breakdown: PanelContainer
var _breakdown_title: Label
var _breakdown_body: Label
var _breakdown_kind := ""
var _alerts_panel: PanelContainer
var _factions_panel: PanelContainer
var _factions_button: Button
var _side := ""          # right-column window: "", "trade" or "factions"
var _side_before := ""   # restored when the breakdown closes
var _inbox_panel: VBoxContainer
var _inbox_detail: CenterContainer
var _pinned_uid := -1
var _refresh_pending := false


func setup(s, v, sc, m) -> void:
	sim = s
	view = v
	scenario = sc
	main = m
	_build_ui()
	sim.stats_changed.connect(_queue_refresh)
	sim.message.connect(show_message)
	scenario.changed.connect(_queue_refresh)
	main.politics.changed.connect(_queue_refresh)
	view.tool_changed.connect(_on_tool_changed)
	view.hover_changed.connect(_on_hover)
	view.tile_clicked.connect(_on_tile_clicked)
	_refresh()


## Many changes can happen in one frame (e.g. dragging a long road); redraw the HUD once.
func _queue_refresh() -> void:
	_refresh_pending = true


func _process(delta: float) -> void:
	if _refresh_pending:
		_refresh_pending = false
		_refresh()
	if _msg_time > 0.0:
		_msg_time -= delta
		_msg.modulate.a = clampf(_msg_time, 0.0, 1.0)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		if _inbox_detail.is_open():
			_inbox_detail.close()
			return
		pin(-1)
		close_breakdown()


func show_message(text: String) -> void:
	_msg.text = text
	_msg_time = 3.0


# ---------- layout ----------

func _build_ui() -> void:
	var top := PanelContainer.new()
	add_child(top)
	top.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	var tb := HBoxContainer.new()
	tb.add_theme_constant_override("separation", 10)
	top.add_child(tb)
	_funds = _stat_button(tb, "funds")
	_pop = _stat_button(tb, "population")
	_workers = _stat_button(tb, "workers")
	_food = _stat_button(tb, "good:food")
	_favor = Button.new()
	_favor.flat = true
	_favor.focus_mode = Control.FOCUS_NONE
	_favor.tooltip_text = "Faction approval: Plebs, Merchants, Veterans, Senate. Click for details."
	_favor.pressed.connect(func(): _toggle_side("factions"))
	tb.add_child(_favor)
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
	_trade_button.pressed.connect(func(): _toggle_side("trade"))
	_factions_button = _button(bb, "Politics")
	_factions_button.tooltip_text = "Faction approval and policies (taxes, tariffs, military, tribute)."
	_factions_button.pressed.connect(func(): _toggle_side("factions"))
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
	_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_info.custom_minimum_size.x = LEFT_WIDTH   # fixed width so it never runs under the right column
	info_box.add_child(_info)
	_warn = Label.new()
	_warn.add_theme_color_override("font_color", Color(1, 0.55, 0.4))
	info_box.add_child(_warn)

	# Right column: alerts, then the Stores & Trade window.
	var right := VBoxContainer.new()
	right.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(right)
	right.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	right.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	right.offset_top = 48
	right.offset_right = -8
	right.add_theme_constant_override("separation", 6)
	_inbox_panel = InboxPanel.new()   # message cards: newest events, above the alerts
	right.add_child(_inbox_panel)
	_inbox_panel.setup(main.inbox, func(id): _inbox_detail.open(id))
	_alerts_panel = PanelContainer.new()
	right.add_child(_alerts_panel)
	_alerts_box = VBoxContainer.new()
	_alerts_box.add_theme_constant_override("separation", 2)
	_alerts_panel.add_child(_alerts_box)
	_trade_panel = TradePanel.new()
	right.add_child(_trade_panel)
	_trade_panel.size_flags_horizontal = Control.SIZE_SHRINK_END
	_trade_panel.setup(sim, func(g): show_breakdown("good:" + g, null))
	_trade_panel.visible = false
	_factions_panel = FactionsPanel.new()
	right.add_child(_factions_panel)
	_factions_panel.size_flags_horizontal = Control.SIZE_SHRINK_END
	_factions_panel.setup(main.politics, func(id): show_breakdown("faction:" + id, null))
	_factions_panel.visible = false

	# Breakdown window (opened from the top bar): fixed in the right column, never over the info panel.
	_breakdown = PanelContainer.new()
	right.add_child(_breakdown)
	_breakdown.size_flags_horizontal = Control.SIZE_SHRINK_END
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.12, 0.11, 0.1, 0.96)
	style.border_color = Color(0.78, 0.62, 0.3)
	style.set_border_width_all(1)
	style.set_corner_radius_all(4)
	style.set_content_margin_all(12)
	_breakdown.add_theme_stylebox_override("panel", style)
	var bvb := VBoxContainer.new()
	_breakdown.add_child(bvb)
	_breakdown_title = Label.new()
	_breakdown_title.add_theme_font_size_override("font_size", 18)
	_breakdown_title.add_theme_color_override("font_color", Color(0.95, 0.8, 0.45))
	bvb.add_child(_breakdown_title)
	_breakdown_body = Label.new()
	_breakdown_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_breakdown_body.custom_minimum_size.x = RIGHT_WIDTH
	bvb.add_child(_breakdown_body)
	var close := _button(bvb, "Close", false)
	close.size_flags_horizontal = Control.SIZE_SHRINK_END
	close.pressed.connect(close_breakdown)
	_breakdown.visible = false

	# Full text of a message, opened from its card. Doesn't pause or dim the game.
	_inbox_detail = InboxDetail.new()
	add_child(_inbox_detail)
	_inbox_detail.setup(main.inbox, sim)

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


## A top-bar number that opens its breakdown when clicked.
func _stat_button(parent: Control, kind: String) -> Button:
	var b := Button.new()
	b.flat = true
	b.focus_mode = Control.FOCUS_NONE
	b.tooltip_text = "Click for a breakdown"
	b.pressed.connect(func(): show_breakdown(kind, b))
	parent.add_child(b)
	return b


func _report(error: String, ok_text: String) -> void:
	show_message(ok_text if error == "" else error)


func _button(parent: Control, text: String, toggle := true) -> Button:
	var b := Button.new()
	b.text = text
	b.toggle_mode = toggle
	b.focus_mode = Control.FOCUS_NONE   # so Space doesn't press buttons
	parent.add_child(b)
	return b


## Right column shows one window at a time: Stores & Trade or Factions.
func _toggle_side(panel: String) -> void:
	if _breakdown.visible:
		_breakdown.visible = false
		_alerts_panel.visible = true
		_set_side(panel)
		return
	_set_side("" if _side == panel else panel)


func _set_side(panel: String) -> void:
	_side = panel
	_trade_panel.visible = panel == "trade"
	_factions_panel.visible = panel == "factions"
	_trade_button.set_pressed_no_signal(panel == "trade")
	_factions_button.set_pressed_no_signal(panel == "factions")
	if _trade_panel.visible:
		_trade_panel.refresh()
	if _factions_panel.visible:
		_factions_panel.refresh()
	_inbox_panel.set_compact(_side != "" or _breakdown.visible)


func _select(id: String) -> void:
	view.set_tool("" if view.tool == id else id)


func _on_tool_changed(t: String) -> void:
	for id in _tool_buttons:
		_tool_buttons[id].set_pressed_no_signal(id == t)


# ---------- breakdowns ----------

func show_breakdown(kind: String, _anchor = null) -> void:
	if _breakdown.visible and _breakdown_kind == kind:
		close_breakdown()
		return
	if not _breakdown.visible:
		_side_before = _side
	_breakdown_kind = kind
	_breakdown.visible = true
	_alerts_panel.visible = false
	_trade_panel.visible = false
	_factions_panel.visible = false
	_inbox_panel.set_compact(true)
	_refresh_breakdown()


func close_breakdown() -> void:
	if not _breakdown.visible:
		return
	_breakdown.visible = false
	_alerts_panel.visible = true
	_set_side(_side_before)


func _refresh_breakdown() -> void:
	if not _breakdown.visible:
		return
	var bd: Dictionary = Advisor.breakdown(sim, scenario, _breakdown_kind)
	_breakdown_title.text = bd["title"]
	_breakdown_body.text = "\n".join(PackedStringArray(bd["lines"]))


# ---------- selection / info ----------

func pin(uid: int) -> void:
	_pinned_uid = uid if sim.buildings.has(uid) else -1
	view.selected_uid = _pinned_uid
	view.queue_redraw()
	_show_info(view.hover)


func _on_tile_clicked(t: Vector2i) -> void:
	pin(sim.uid_at(t))


func _on_hover(t: Vector2i) -> void:
	_show_info(t)


func _show_info(hover: Vector2i) -> void:
	if _pinned_uid != -1 and not sim.buildings.has(_pinned_uid):
		_pinned_uid = -1   # demolished
		view.selected_uid = -1
	if _pinned_uid != -1:
		var b: Dictionary = sim.buildings[_pinned_uid]
		var lines: Array = Advisor.describe_tile(sim, Vector2i(b["x"], b["y"]))
		lines.append("")
		lines.append("(selected - click empty ground or press Esc to clear)")
		_info.text = "\n".join(PackedStringArray(lines))
	elif sim.in_bounds(hover.x, hover.y):
		var lines: Array = Advisor.describe_tile(sim, hover)
		if view.defense_tool_selected() and sim.uid_at(hover) == -1:
			lines.append(Defense.explain(sim, hover))
			lines.append("Map colours: red = no defense, yellow = weak, green = strong.")
		elif sim.uid_at(hover) == -1:
			lines.append("")
			lines.append(HELP)
		_info.text = "\n".join(PackedStringArray(lines))
	else:
		_info.text = HELP


# ---------- refresh ----------

func _refresh() -> void:
	var st: Dictionary = sim.stats
	_funds.text = "Denarii: %d  (%+d)" % [int(sim.funds), int(st.get("income", 0)) - int(st.get("expense", 0))]
	_funds.add_theme_color_override("font_color", Color(1, 0.4, 0.4) if sim.funds < 0 else Color(1, 0.9, 0.5))
	_pop.text = "Population: %d" % sim.population
	_workers.text = "Workers: %d  Jobs: %d" % [int(st.get("labor", 0)), int(st.get("jobs", 0))]
	_food.text = "%s: %d  (+%d / -%d)" % [GameData.good_name("food"), int(sim.stock.get("food", 0)),
		roundi(st.get("made", {}).get("food", 0)), roundi(st.get("used", {}).get("food", 0))]
	_refresh_favor()
	_date.text = sim.date_text()
	for s in _speed_buttons:
		_speed_buttons[s].set_pressed_no_signal(s == sim.speed)
	var labor_problem: bool = st.get("immigration_blocked", false) or int(st.get("jobs", 0)) > int(st.get("labor", 0))
	_workers.add_theme_color_override("font_color", Color(1, 0.55, 0.4) if labor_problem else Color.WHITE)

	var warnings := []
	if sim.funds < 0:
		var limit := int(scenario.data.get("lose_if_debt_months", 0))
		if limit > 0:
			warnings.append("In debt for %d of %d months allowed - then you are recalled!" % [scenario.debt_months, limit])
	_warn.text = "\n".join(PackedStringArray(warnings))
	_warn.visible = not warnings.is_empty()

	for id in _tool_buttons:
		if id != view.BULLDOZE:
			_tool_buttons[id].visible = sim.is_allowed(id)
	_refresh_goals()
	_inbox_panel.set_compact(_side != "" or _breakdown.visible)
	_refresh_alerts()
	_refresh_breakdown()
	if _trade_panel.visible:
		_trade_panel.refresh()
	if _factions_panel.visible:
		_factions_panel.refresh()
	_show_info(view.hover)


## "P 62  M 48  V 50  S 55" in the top bar, red when a faction is unhappy.
func _refresh_favor() -> void:
	var pol = main.politics
	var parts := PackedStringArray()
	var low := false
	for f in pol.faction_defs():
		var a: float = pol.approval.get(f["id"], 50.0)
		parts.append("%s %d" % [String(f.get("name", "?")).substr(0, 1), roundi(a)])
		if a < 30.0:
			low = true
	_favor.text = "Favor: " + "  ".join(parts)
	_favor.add_theme_color_override("font_color", Color(1, 0.55, 0.4) if low else Color(0.85, 0.85, 1.0))


func _refresh_alerts() -> void:
	for c in _alerts_box.get_children():
		c.queue_free()
	var list: Array = Advisor.alerts(sim, scenario)
	var title := Label.new()
	title.text = "Alerts" if not list.is_empty() else "No problems right now"
	title.add_theme_color_override("font_color", Color(0.95, 0.8, 0.45))
	_alerts_box.add_child(title)
	for a in list:
		var b := Button.new()
		b.flat = true
		b.focus_mode = Control.FOCUS_NONE
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.text = "! " + a["text"]
		b.add_theme_color_override("font_color", Color(1, 0.6, 0.45) if a["priority"] >= 75 else Color(1, 0.85, 0.6))
		if a["tile"] != null:
			b.tooltip_text = "Click to go there"
			var t: Vector2i = a["tile"]
			b.pressed.connect(func(): _jump_to(t))
		_alerts_box.add_child(b)


func _jump_to(t: Vector2i) -> void:
	main.focus_tile(t)
	pin(sim.uid_at(t))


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
