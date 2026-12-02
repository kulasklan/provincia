extends RefCounted
## Writes and reads the save file: city state plus scenario progress.

const DEFAULT_PATH := "user://provincia_save.json"


static func exists(path := DEFAULT_PATH) -> bool:
	return FileAccess.file_exists(path)


static func save(sim, scenario, path := DEFAULT_PATH) -> String:
	var data: Dictionary = sim.to_dict()
	data["scenario"] = scenario.to_dict()
	if sim.politics != null:
		data["politics"] = sim.politics.to_dict()
	if sim.inbox != null:
		data["inbox"] = sim.inbox.to_dict()
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return "Could not write the save file"
	f.store_string(JSON.stringify(data, "\t"))
	return ""


static func read(path := DEFAULT_PATH) -> Dictionary:
	if not exists(path):
		return {}
	var f := FileAccess.open(path, FileAccess.READ)
	var data = JSON.parse_string(f.get_as_text())
	return data if typeof(data) == TYPE_DICTIONARY else {}


static func load_into(sim, scenario, path := DEFAULT_PATH) -> String:
	if not exists(path):
		return "No saved game yet"
	var data := read(path)
	if data.is_empty():
		return "Save file is damaged"
	var err: String = sim.from_dict(data)
	if err != "":
		return err
	scenario.from_dict(data.get("scenario", {}))
	if sim.politics != null:
		sim.politics.from_dict(data.get("politics", {}))   # older saves: factions start fresh
	if sim.inbox != null:
		sim.inbox.from_dict(data.get("inbox", {}))         # older saves: empty inbox
	return ""
