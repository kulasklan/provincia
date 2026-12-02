extends Node
## Message inbox: decisions and story events arrive as cards while the game keeps running.
##   green  = optional; if ignored it simply expires.
##   yellow = decision with a deadline; if ignored, its "default_choice" happens.
##   red    = important (story chain, floods, raids, dismissal); same deadline rule.
## Settings live in data/decisions.json ("inbox" and each event's priority/expires/default).

const Decisions = preload("res://scripts/sim/decisions.gd")
const PRIORITY_RANK := {"red": 0, "yellow": 1, "green": 2}

signal changed
signal arrived(item: Dictionary)

var sim
var politics
var items := []     # {"id", "priority", "title", "text", "event_id", "deadline", "read"}
var months := 0     # months since the scenario started (deadlines count in these)
var next_id := 1


## Call before the scenario and politics connect to month_ended, so deadlines
## tick before the month's new messages arrive.
func setup(s, pol, sc) -> void:
	sim = s
	politics = pol
	sim.inbox = self
	sim.month_ended.connect(_on_month)
	sc.started.connect(clear)


func _cfg() -> Dictionary:
	return GameData.decisions.get("inbox", {})


func clear() -> void:
	items = []
	months = 0
	changed.emit()


# ---------- arriving ----------

func add_decision(ev: Dictionary) -> void:
	var p: String = ev.get("priority", "yellow")
	var expires := int(ev.get("expires_in_months", _cfg().get("default_expires_months", {}).get(p, 4)))
	var item := _new_item(p, ev.get("title", "Decision"), ev.get("text", []), expires)
	item["event_id"] = ev.get("id", "")
	_push(item)


## A story message without choices (scenario events, river warnings, warnings).
func add_story(title: String, paragraphs: Array, priority: String) -> void:
	if not PRIORITY_RANK.has(priority):
		priority = "red"
	var expires := int(_cfg().get("info_expires_months", {}).get(priority, 6))
	_push(_new_item(priority, title, paragraphs, expires))


func _new_item(priority: String, title: String, text: Array, expires: int) -> Dictionary:
	var item := {"id": next_id, "priority": priority, "title": title, "text": text,
		"event_id": "", "deadline": months + expires if expires > 0 else -1, "read": false}
	next_id += 1
	return item


func _push(item: Dictionary) -> void:
	items.append(item)
	arrived.emit(item)
	changed.emit()


# ---------- reading ----------

func find(id: int) -> Dictionary:
	for it in items:
		if int(it["id"]) == id:
			return it
	return {}


func event_of(item: Dictionary) -> Dictionary:
	var eid: String = item.get("event_id", "")
	return Decisions.find(eid) if eid != "" else {}


func is_decision(item: Dictionary) -> bool:
	return not event_of(item).is_empty()


func months_left(item: Dictionary) -> int:
	var d := int(item.get("deadline", -1))
	return -1 if d < 0 else maxi(0, d - months)


## "3 months left" / "last month" / "".
func deadline_text(item: Dictionary) -> String:
	var left := months_left(item)
	if left < 0:
		return ""
	if left <= 1:
		return "last month"
	return "%d months left" % left


## Index of the choice that happens if the player does nothing, or -1 (nothing happens).
func default_index(item: Dictionary) -> int:
	var ev := event_of(item)
	var d = ev.get("default_choice", null)
	if d == null or int(d) < 0 or int(d) >= ev.get("choices", []).size():
		return -1
	return int(d)


## What the card promises will happen if the player does nothing.
func default_text(item: Dictionary) -> String:
	if not is_decision(item):
		return ""
	var i := default_index(item)
	if i < 0:
		return "If ignored: it simply expires, no harm done."
	var c: Dictionary = event_of(item)["choices"][i]
	var hint := Decisions.hint(c.get("effects", {}))
	return "If ignored: \"%s\"%s" % [c.get("label", "?"), ("  (%s)" % hint) if hint != "" else ""]


## One short line for the card. Decisions with a deadline say what happens if ignored;
## everything else shows the start of the first paragraph.
func preview(item: Dictionary, max_chars := 60) -> String:
	var text: Array = item.get("text", [])
	var s: String = String(text[0]) if not text.is_empty() else ""
	var d := default_index(item)
	if d >= 0:
		s = "If ignored: " + String(event_of(item)["choices"][d].get("label", ""))
	s = s.replace("\"", "")
	if s.length() > max_chars:
		s = s.substr(0, max_chars).rstrip(" ,.;:-") + "..."
	return s


## Cards in display order: red first, then yellow, then green; newest first within each.
func sorted_items() -> Array:
	var out := items.duplicate()
	out.sort_custom(_display_before)
	return out


func _display_before(a: Dictionary, b: Dictionary) -> bool:
	var ra: int = PRIORITY_RANK.get(a["priority"], 1)
	var rb: int = PRIORITY_RANK.get(b["priority"], 1)
	if ra != rb:
		return ra < rb
	return int(a["id"]) > int(b["id"])


func unread_count() -> int:
	var n := 0
	for it in items:
		if not it.get("read", false):
			n += 1
	return n


func mark_read(id: int) -> void:
	var it := find(id)
	if not it.is_empty() and not it["read"]:
		it["read"] = true
		changed.emit()


# ---------- answering ----------

func choose(id: int, index: int) -> void:
	var it := find(id)
	var ev := event_of(it)
	if ev.is_empty():
		return
	_remove(id)
	politics.choose(ev, index)
	changed.emit()


## Remove a card without answering (story messages, or green events the player turns down).
func dismiss(id: int) -> void:
	_remove(id)
	changed.emit()


func _remove(id: int) -> void:
	items = items.filter(func(it): return int(it["id"]) != id)


func _on_month() -> void:
	months += 1
	for it in items.duplicate():
		if int(it["deadline"]) >= 0 and months >= int(it["deadline"]):
			_expire(it)
	changed.emit()


func _expire(item: Dictionary) -> void:
	_remove(int(item["id"]))
	var i := default_index(item)
	if i < 0:
		return
	var ev := event_of(item)
	politics.choose(ev, i, true)
	sim.message.emit("No answer to \"%s\": %s" % [ev.get("title", ""), ev["choices"][i].get("label", "")])


# ---------- save / load ----------

func to_dict() -> Dictionary:
	return {"items": items, "months": months, "next_id": next_id}


func from_dict(d: Dictionary) -> void:
	items = []
	for it in d.get("items", []):
		it["id"] = int(it.get("id", 0))
		it["deadline"] = int(it.get("deadline", -1))
		items.append(it)
	months = int(d.get("months", 0))
	next_id = int(d.get("next_id", items.size() + 1))
	changed.emit()
