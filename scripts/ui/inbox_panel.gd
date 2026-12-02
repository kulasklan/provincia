extends VBoxContainer
## The inbox cards on the right side: subject + one-line preview, coloured by priority.
## New cards slide in from the right; unread red cards pulse. Click a card to open it.

const CARD_W := 340.0
const CARD_H := 50.0
const COLORS := {
	"green": Color(0.35, 0.75, 0.35),
	"yellow": Color(0.95, 0.78, 0.25),
	"red": Color(0.95, 0.3, 0.25),
}

var inbox
var _on_open: Callable          # called with an item id
var _compact := false           # a side window is open: show fewer cards
var _expanded := false          # player clicked "+N more"
var _seen := {}                 # ids already shown (only new ones slide in)
var _pulsing := []              # [card, item id] for unread red cards
var _time := 0.0


func setup(ib, on_open: Callable) -> void:
	inbox = ib
	_on_open = on_open
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_theme_constant_override("separation", 4)
	size_flags_horizontal = Control.SIZE_SHRINK_END
	inbox.changed.connect(refresh)
	refresh()


func set_compact(c: bool) -> void:
	if c != _compact:
		_compact = c
		refresh()


func _process(delta: float) -> void:
	_time += delta
	var glow := (sin(_time * 5.0) + 1.0) * 0.5
	for p in _pulsing:
		if is_instance_valid(p[0]):
			p[0].modulate = Color(1, 1, 1).lerp(Color(1.45, 1.15, 1.15), glow)


func refresh() -> void:
	for c in get_children():
		c.queue_free()
	_pulsing = []
	var list: Array = inbox.sorted_items()
	visible = not list.is_empty()
	if list.is_empty():
		_expanded = false
		return
	var cfg: Dictionary = GameData.decisions.get("inbox", {})
	var limit := int(cfg.get("max_cards_with_window_open", 1)) if _compact else int(cfg.get("max_cards", 5))
	if _expanded and not _compact:
		limit = list.size()
	for i in mini(limit, list.size()):
		_add_card(list[i])
	var hidden := list.size() - mini(limit, list.size())
	if hidden > 0 or _expanded:
		var more := Button.new()
		more.flat = true
		more.focus_mode = Control.FOCUS_NONE
		more.size_flags_horizontal = Control.SIZE_SHRINK_END
		more.text = ("+%d more" % hidden) if hidden > 0 else "show fewer"
		more.add_theme_color_override("font_color", Color(0.95, 0.8, 0.45))
		more.pressed.connect(_on_more.bind(hidden > 0))
		add_child(more)


func _on_more(expand: bool) -> void:
	_expanded = expand
	refresh()


func _on_card_input(ev: InputEvent, id: int) -> void:
	if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
		_on_open.call(id)


func _add_card(item: Dictionary) -> void:
	var col: Color = COLORS.get(item["priority"], COLORS["yellow"])
	# A plain Control holds the card so it can slide sideways without the container fighting it.
	var slot := Control.new()
	slot.custom_minimum_size = Vector2(CARD_W, CARD_H)
	slot.size_flags_horizontal = Control.SIZE_SHRINK_END
	slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(slot)

	var card := PanelContainer.new()
	card.size = Vector2(CARD_W, CARD_H)
	card.mouse_filter = Control.MOUSE_FILTER_STOP
	card.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	card.tooltip_text = "Click to read" + ("\n" + inbox.default_text(item) if inbox.is_decision(item) else "")
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.13, 0.11, 0.09, 0.95) if item.get("read", false) else Color(0.19, 0.15, 0.1, 0.97)
	style.border_color = col
	style.border_width_left = 6
	style.border_width_top = 1
	style.border_width_bottom = 1
	style.border_width_right = 1
	style.set_corner_radius_all(4)
	style.content_margin_left = 12
	style.content_margin_right = 8
	style.content_margin_top = 4
	style.content_margin_bottom = 4
	card.add_theme_stylebox_override("panel", style)
	slot.add_child(card)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 0)
	vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(vb)
	var top := HBoxContainer.new()
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_child(top)
	var subject := Label.new()
	subject.text = item["title"]
	subject.clip_text = true
	subject.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	subject.add_theme_font_size_override("font_size", 15)
	subject.add_theme_color_override("font_color", col.lightened(0.35))
	top.add_child(subject)
	var when: String = inbox.deadline_text(item) if inbox.is_decision(item) else ""
	if when != "":
		var t := Label.new()
		t.text = when
		t.add_theme_font_size_override("font_size", 12)
		t.add_theme_color_override("font_color", col)
		top.add_child(t)
	var prev := Label.new()
	prev.text = inbox.preview(item)
	prev.clip_text = true
	prev.add_theme_font_size_override("font_size", 13)
	prev.add_theme_color_override("font_color", Color(0.78, 0.76, 0.72))
	vb.add_child(prev)

	var id: int = item["id"]
	card.gui_input.connect(_on_card_input.bind(id))
	if item["priority"] == "red" and not item.get("read", false):
		_pulsing.append([card, id])
	if not _seen.has(id):
		_seen[id] = true
		card.position.x = CARD_W + 40.0   # start off-screen, slide in
		var tw := card.create_tween()
		tw.tween_property(card, "position:x", 0.0, 0.35).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
