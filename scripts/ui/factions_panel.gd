extends PanelContainer
## Factions & Policies window: an approval meter per faction (click a name for "why"),
## what that approval does right now, and the four policy switches.

var politics
var _on_faction_clicked: Callable
var _rows := {}        # faction id -> {"bar", "value", "effect"}
var _policy_buttons := {}


func setup(pol, on_faction_clicked: Callable) -> void:
	politics = pol
	_on_faction_clicked = on_faction_clicked
	custom_minimum_size.x = 440
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 4)
	add_child(vb)
	var title := Label.new()
	title.text = "Factions  (click a name: why?)"
	title.add_theme_font_size_override("font_size", 17)
	title.add_theme_color_override("font_color", Color(0.95, 0.8, 0.45))
	vb.add_child(title)
	for f in politics.faction_defs():
		var id: String = f["id"]
		var row := HBoxContainer.new()
		vb.add_child(row)
		var name_b := Button.new()
		name_b.text = f.get("name", id)
		name_b.flat = true
		name_b.focus_mode = Control.FOCUS_NONE
		name_b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		name_b.custom_minimum_size.x = 100
		name_b.tooltip_text = f.get("description", "")
		name_b.add_theme_color_override("font_color", f["_color"])
		name_b.pressed.connect(func(): _on_faction_clicked.call(id))
		row.add_child(name_b)
		var bar := ProgressBar.new()
		bar.min_value = 0
		bar.max_value = 100
		bar.show_percentage = false
		bar.custom_minimum_size = Vector2(170, 18)
		bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		var fill := StyleBoxFlat.new()
		fill.bg_color = f["_color"]
		bar.add_theme_stylebox_override("fill", fill)
		row.add_child(bar)
		var value := Label.new()
		value.custom_minimum_size.x = 110
		row.add_child(value)
		var effect := Label.new()
		effect.add_theme_font_size_override("font_size", 12)
		effect.add_theme_color_override("font_color", Color(0.8, 0.78, 0.72))
		effect.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		effect.custom_minimum_size.x = 420
		vb.add_child(effect)
		_rows[id] = {"bar": bar, "value": value, "effect": effect}
	vb.add_child(HSeparator.new())
	var ptitle := Label.new()
	ptitle.text = "Policies  (click to change, hover for effects)"
	ptitle.add_theme_color_override("font_color", Color(0.95, 0.8, 0.45))
	vb.add_child(ptitle)
	var grid := GridContainer.new()
	grid.columns = 4   # two policies per row keeps the panel short
	grid.add_theme_constant_override("h_separation", 6)
	vb.add_child(grid)
	for p in GameData.factions.get("policies", []):
		var pid: String = p["id"]
		var l := Label.new()
		l.text = p.get("name", pid)
		l.custom_minimum_size.x = 64
		grid.add_child(l)
		var b := Button.new()
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size.x = 140
		b.pressed.connect(func(): politics.cycle_policy(pid))
		grid.add_child(b)
		_policy_buttons[pid] = b
	refresh()


func refresh() -> void:
	if politics == null or politics.approval.is_empty():
		return
	for id in _rows:
		var a: float = politics.approval.get(id, 50.0)
		_rows[id]["bar"].value = a
		_rows[id]["value"].text = "%d  %s" % [roundi(a), politics.trend_word(id)]
		_rows[id]["effect"].text = politics.effect_text(id)
	for pid in _policy_buttons:
		var opt: Dictionary = politics.option(pid)
		var b: Button = _policy_buttons[pid]
		b.text = opt.get("label", "?")
		b.tooltip_text = _policy_tip(pid)


## Every option with its effects, so the trade-off is visible before clicking.
func _policy_tip(pid: String) -> String:
	var lines := PackedStringArray()
	for o in politics.policy_def(pid).get("options", []):
		var parts := PackedStringArray()
		for k in ["tax_mult", "tariff_rate", "monthly_cost", "per_resident"]:
			if o.has(k):
				var label: String = {"tax_mult": "taxes x%s", "tariff_rate": "tariff %s of trade", "monthly_cost": "%s denarii/month", "per_resident": "%s denarii per resident/month"}[k]
				parts.append(label % str(o[k]))
		for f in o.get("factions", {}):
			parts.append("%s %+d" % [politics.faction_def(f).get("name", f), int(o["factions"][f])])
		lines.append("%s: %s" % [o.get("label", "?"), ", ".join(parts)])
	return "\n".join(lines)
