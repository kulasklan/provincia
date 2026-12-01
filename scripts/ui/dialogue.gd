extends CanvasLayer
## Story window: a title, a few paragraphs and buttons. Messages queue up and show one at a time.
## Each button is [text, callable or null].

signal opened
signal all_closed

var _queue := []
var _root: Control
var _title: Label
var _body: Label
var _buttons: HBoxContainer
var _choices: VBoxContainer   # used instead of _buttons for decisions (long choice texts)


func _ready() -> void:
	layer = 10
	_root = Control.new()
	add_child(_root)
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.55)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP   # blocks clicks on the map
	_root.add_child(dim)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var center := CenterContainer.new()
	_root.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var panel := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.15, 0.12, 0.09)
	style.border_color = Color(0.78, 0.62, 0.3)
	style.set_border_width_all(2)
	style.set_corner_radius_all(6)
	style.set_content_margin_all(24)
	panel.add_theme_stylebox_override("panel", style)
	center.add_child(panel)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 14)
	panel.add_child(vb)
	_title = Label.new()
	_title.add_theme_font_size_override("font_size", 26)
	_title.add_theme_color_override("font_color", Color(0.95, 0.8, 0.45))
	vb.add_child(_title)
	vb.add_child(HSeparator.new())
	_body = Label.new()
	_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_body.custom_minimum_size = Vector2(620, 0)
	_body.add_theme_font_size_override("font_size", 17)
	_body.add_theme_color_override("font_color", Color(0.93, 0.9, 0.84))
	vb.add_child(_body)
	_buttons = HBoxContainer.new()
	_buttons.alignment = BoxContainer.ALIGNMENT_END
	_buttons.add_theme_constant_override("separation", 10)
	vb.add_child(_buttons)
	_choices = VBoxContainer.new()
	_choices.add_theme_constant_override("separation", 6)
	vb.add_child(_choices)
	_root.visible = false


## buttons: [[text, callable or null, optional disabled reason]].
## vertical = one full-width button per line (for decision choices).
func open(title: String, paragraphs: Array, buttons: Array, vertical := false) -> void:
	_queue.append([title, paragraphs, buttons, vertical])
	if not _root.visible:
		_show_next()
		opened.emit()


func is_open() -> bool:
	return _root.visible


func _show_next() -> void:
	if _queue.is_empty():
		_root.visible = false
		all_closed.emit()
		return
	var item: Array = _queue.pop_front()
	_title.text = item[0]
	_body.text = "\n\n".join(PackedStringArray(item[1]))
	for c in _buttons.get_children() + _choices.get_children():
		c.queue_free()
	var vertical: bool = item[3]
	var box: BoxContainer = _choices if vertical else _buttons
	var specs: Array = item[2]
	var all_blocked := true
	for spec in specs:
		if spec.size() < 3 or spec[2] == "":
			all_blocked = false
	for i in specs.size():
		var spec: Array = specs[i]
		var b := Button.new()
		b.text = spec[0]
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(140, 36)
		if vertical:
			b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		# Never leave the player stuck: if every choice is blocked, the last one stays open.
		var reason: String = spec[2] if spec.size() >= 3 else ""
		b.disabled = reason != "" and not (all_blocked and i == specs.size() - 1)
		b.pressed.connect(_on_button.bind(spec[1]))
		box.add_child(b)
	_root.visible = true


func _on_button(callback) -> void:
	_show_next()
	if callback is Callable and callback.is_valid():
		callback.call()
