extends PanelContainer
## "Stores & Trade" window: what's in the city stores, and import/export settings per good.

const MODES := ["none", "import", "export"]
const MODE_TEXT := {"none": "No trade", "import": "Import", "export": "Export"}
const KEEP_STEP := 10

var sim
var _rows := {}      # good id -> {"stock", "flow", "traded", "mode", "keep"}
var _summary: Label


func setup(s, on_good_clicked: Callable) -> void:
	sim = s
	var vb := VBoxContainer.new()
	add_child(vb)
	var title := Label.new()
	title.text = "Stores & Trade"
	title.add_theme_font_size_override("font_size", 18)
	vb.add_child(title)
	var help := Label.new()
	help.text = "Import: buy until you have the 'Keep' amount.   Export: sell everything above 'Keep'.\nTrading needs a Trade Post with workers."
	vb.add_child(help)
	var grid := GridContainer.new()
	grid.columns = 8
	grid.add_theme_constant_override("h_separation", 14)
	vb.add_child(grid)
	for h in ["Good", "In store", "Made / used", "Traded", "Buy at", "Sell at", "Trade", "Keep"]:
		var l := _label(grid, h)
		l.add_theme_color_override("font_color", Color(1, 0.9, 0.6))
	for g in GameData.goods_order:
		var def: Dictionary = GameData.goods[g]
		var name_b := Button.new()
		name_b.text = def.get("name", g)
		name_b.flat = true
		name_b.focus_mode = Control.FOCUS_NONE
		name_b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		name_b.tooltip_text = "Click for where it comes from and where it goes"
		name_b.add_theme_color_override("font_color", def["_color"].lightened(0.3))
		name_b.pressed.connect(func(): on_good_clicked.call(g))
		grid.add_child(name_b)
		var row := {}
		row["stock"] = _label(grid, "")
		row["flow"] = _label(grid, "")
		row["traded"] = _label(grid, "")
		_label(grid, "%d" % int(def.get("buy_price", 0)))
		_label(grid, "%d" % int(def.get("sell_price", 0)))
		var mode_b := Button.new()
		mode_b.focus_mode = Control.FOCUS_NONE
		mode_b.custom_minimum_size.x = 84
		mode_b.pressed.connect(func(): _cycle_mode(g))
		grid.add_child(mode_b)
		row["mode"] = mode_b
		var keep_box := HBoxContainer.new()
		grid.add_child(keep_box)
		var minus := _small_button(keep_box, "-")
		minus.pressed.connect(func(): _change_keep(g, -KEEP_STEP))
		row["keep"] = _label(keep_box, "")
		row["keep"].custom_minimum_size.x = 36
		row["keep"].horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		var plus := _small_button(keep_box, "+")
		plus.pressed.connect(func(): _change_keep(g, KEEP_STEP))
		_rows[g] = row
	_summary = _label(vb, "")
	refresh()


func refresh() -> void:
	if sim == null:
		return
	var cap: Dictionary = sim.storage_capacity()
	var st: Dictionary = sim.stats
	for g in _rows:
		if not sim.trade.has(g):
			continue   # map not loaded yet
		var row: Dictionary = _rows[g]
		row["stock"].text = "%d / %d" % [int(sim.stock.get(g, 0)), int(cap.get(g, 0))]
		row["flow"].text = "+%d / -%d" % [roundi(st.get("made", {}).get(g, 0)), roundi(st.get("used", {}).get(g, 0))]
		var tr: float = st.get("traded", {}).get(g, 0)
		row["traded"].text = ("bought %d" % roundi(tr)) if tr > 0 else (("sold %d" % roundi(-tr)) if tr < 0 else "-")
		var t: Dictionary = sim.trade[g]
		row["mode"].text = MODE_TEXT.get(t["mode"], "?")
		row["keep"].text = str(t["keep"])
	var has_post := false
	for b in sim.buildings.values():
		if sim.type_of(b) == "trade":
			has_post = true
	if not sim.is_allowed("trade_post"):
		_summary.text = "There are no trade routes in this province yet."
	elif sim.embargo_months > 0:
		_summary.text = "Trade routes are closed for %d more months." % sim.embargo_months
	elif not has_post:
		_summary.text = "No Trade Post built - trading is off."
	else:
		_summary.text = "Last month: exports +%d denarii, imports -%d denarii" % [roundi(st.get("trade_in", 0)), roundi(st.get("trade_out", 0))]


func _cycle_mode(g: String) -> void:
	var t: Dictionary = sim.trade[g]
	var next: String = MODES[(MODES.find(t["mode"]) + 1) % MODES.size()]
	sim.set_trade(g, next, t["keep"])


func _change_keep(g: String, delta: int) -> void:
	var t: Dictionary = sim.trade[g]
	sim.set_trade(g, t["mode"], t["keep"] + delta)


func _label(parent: Control, text: String) -> Label:
	var l := Label.new()
	l.text = text
	parent.add_child(l)
	return l


func _small_button(parent: Control, text: String) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size.x = 26
	parent.add_child(b)
	return b
