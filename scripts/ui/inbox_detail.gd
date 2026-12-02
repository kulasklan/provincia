extends CenterContainer
## The full text of one inbox message, with its choices. The game keeps running and the
## map stays clickable around it. "Decide later" closes it; the card stays in the inbox.

const Decisions = preload("res://scripts/sim/decisions.gd")
const InboxPanel = preload("res://scripts/ui/inbox_panel.gd")
const TAGS := {"green": "Optional", "yellow": "Decision", "red": "Important"}

var inbox
var sim
var item_id := -1
var _style: StyleBoxFlat
var _tag: Label
var _title: Label
var _body: Label
var _due: Label
var _choices: VBoxContainer
var _close: Button


func setup(ib, s) -> void:
	inbox = ib
	sim = s
	mouse_filter = Control.MOUSE_FILTER_IGNORE   # only the window itself catches clicks
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_style = StyleBoxFlat.new()
	_style.bg_color = Color(0.15, 0.12, 0.09, 0.98)
	_style.set_border_width_all(2)
	_style.border_width_left = 8
	_style.set_corner_radius_all(6)
	_style.set_content_margin_all(20)
	panel.add_theme_stylebox_override("panel", _style)
	add_child(panel)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 10)
	panel.add_child(vb)
	_tag = Label.new()
	_tag.add_theme_font_size_override("font_size", 13)
	vb.add_child(_tag)
	_title = Label.new()
	_title.add_theme_font_size_override("font_size", 24)
	_title.add_theme_color_override("font_color", Color(0.95, 0.8, 0.45))
	vb.add_child(_title)
	_body = Label.new()
	_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_body.custom_minimum_size = Vector2(580, 0)
	_body.add_theme_font_size_override("font_size", 16)
	_body.add_theme_color_override("font_color", Color(0.93, 0.9, 0.84))
	vb.add_child(_body)
	_due = Label.new()
	_due.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_due.custom_minimum_size = Vector2(580, 0)
	_due.add_theme_font_size_override("font_size", 14)
	vb.add_child(_due)
	_choices = VBoxContainer.new()
	_choices.add_theme_constant_override("separation", 6)
	vb.add_child(_choices)
	_close = Button.new()
	_close.focus_mode = Control.FOCUS_NONE
	_close.custom_minimum_size = Vector2(160, 34)
	_close.size_flags_horizontal = Control.SIZE_SHRINK_END
	_close.pressed.connect(_on_close)
	vb.add_child(_close)
	visible = false
	inbox.changed.connect(_refresh)
	sim.stats_changed.connect(_on_stats)   # money/goods change which choices are affordable


func _on_stats() -> void:
	if visible:
		_refresh()


func open(id: int) -> void:
	item_id = id
	inbox.mark_read(id)
	_refresh()


func close() -> void:
	item_id = -1
	visible = false


func is_open() -> bool:
	return visible


func _refresh() -> void:
	var item: Dictionary = inbox.find(item_id) if item_id != -1 else {}
	if item.is_empty():
		close()   # answered, or its deadline passed
		return
	var col: Color = InboxPanel.COLORS.get(item["priority"], InboxPanel.COLORS["yellow"])
	_style.border_color = col
	_tag.text = TAGS.get(item["priority"], "")
	_tag.add_theme_color_override("font_color", col)
	_title.text = item["title"]
	_body.text = "\n\n".join(PackedStringArray(item.get("text", [])))
	for c in _choices.get_children():
		c.queue_free()
	var ev: Dictionary = inbox.event_of(item)
	if ev.is_empty():
		_due.visible = false
		_close.text = "OK"
	else:
		_due.visible = true
		var when: String = inbox.deadline_text(item)
		if when != "":
			when = when.substr(0, 1).to_upper() + when.substr(1) + ".  "
		_due.text = when + inbox.default_text(item)
		_due.add_theme_color_override("font_color", col.lightened(0.3))
		_close.text = "Not now" if inbox.default_index(item) < 0 else "Decide later"
		_add_choices(item, ev)
	visible = true


func _add_choices(item: Dictionary, ev: Dictionary) -> void:
	var choices: Array = ev.get("choices", [])
	var all_blocked := true
	for c in choices:
		if Decisions.blocked_reason(sim, c.get("effects", {})) == "":
			all_blocked = false
	for i in choices.size():
		var c: Dictionary = choices[i]
		var effects: Dictionary = c.get("effects", {})
		var hint := Decisions.hint(effects)
		var reason := Decisions.blocked_reason(sim, effects)
		var b := Button.new()
		b.focus_mode = Control.FOCUS_NONE
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.custom_minimum_size.y = 34
		b.text = c.get("label", "?") + (("      (%s)" % hint) if hint != "" else "") + (("  - %s" % reason) if reason != "" else "")
		# Never leave the player stuck: if every choice is blocked, the last one stays open.
		b.disabled = reason != "" and not (all_blocked and i == choices.size() - 1)
		b.pressed.connect(inbox.choose.bind(int(item["id"]), i))
		_choices.add_child(b)


func _on_close() -> void:
	var item: Dictionary = inbox.find(item_id)
	if not item.is_empty() and not inbox.is_decision(item):
		inbox.dismiss(item_id)   # a story message has been read: remove the card
	close()
