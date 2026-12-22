extends SceneTree
## Imports every raw building picture listed in sprite_map.json.
## Run (from the project folder):
##   <godot console exe> --headless --path . -s res://tools/import_sprites/import_sprites.gd
## or double-click tools/import_sprites/import_sprites.bat.
## Writes the finished sprites to assets/sprites/ and their anchors to data/sprites.json,
## then prints a report: imported files, files skipped (and why), and files not in the map.

const Importer = preload("res://tools/import_sprites/sprite_importer.gd")
const MAP := "res://tools/import_sprites/sprite_map.json"


func _initialize() -> void:
	var cfg: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(MAP))
	var tile_w := float(cfg.get("import_tile_w", 256))
	var raw_dir: String = cfg["raw_dir"]
	var out_dir: String = cfg["out_dir"]
	var map: Dictionary = cfg["sprites"]
	var manifest := {"_help": "Written by tools/import_sprites. anchor = pixel of the plinth's bottom corner.",
		"import_tile_w": tile_w, "sprites": {}}
	if FileAccess.file_exists(cfg["manifest"]):
		var old = JSON.parse_string(FileAccess.get_file_as_string(cfg["manifest"]))
		if old is Dictionary and old.get("import_tile_w", 0) == tile_w:
			manifest["sprites"] = old.get("sprites", {})   # keep earlier imports whose raw file is gone
	var report := PackedStringArray()
	var raw_files := DirAccess.get_files_at(raw_dir)
	for f in raw_files:
		if not f.to_lower().ends_with(".png"):
			continue
		var name := f.get_basename()
		if not map.has(name):
			report.append("?  %s: not in sprite_map.json - add it with its footprint" % f)
			continue
		var fp: Array = map[name]["footprint"]
		var r: Dictionary = Importer.process(ProjectSettings.globalize_path(raw_dir + "/" + f), Vector2i(fp[0], fp[1]), tile_w)
		if not r["ok"]:
			report.append("X  %s: SKIPPED - %s" % [f, "; ".join(PackedStringArray(r["problems"]))])
			continue
		var out_path := "%s/%s.png" % [out_dir, name]
		r["image"].save_png(ProjectSettings.globalize_path(out_path))
		_write_import_settings(out_path)
		manifest["sprites"][out_path] = {"anchor": r["anchor"], "footprint": fp,
			"size": [r["image"].get_width(), r["image"].get_height()]}
		var line := "OK %s -> %s (%dx%d, plinth %d px, scale %.3f)" % [f, out_path,
			r["image"].get_width(), r["image"].get_height(), r["plinth_w"], r["scale"]]
		for n in r["notes"]:
			line += "\n     note: " + n
		report.append(line)
	for name in map:
		if not raw_files.has(name + ".png"):
			report.append("-  %s.png: no raw file yet (%s)" % [name, map[name].get("for", "")])
	var mf := FileAccess.open(cfg["manifest"], FileAccess.WRITE)
	mf.store_string(JSON.stringify(manifest, "  ", false))
	mf.close()
	print("\n".join(report))
	quit()


## Mipmaps keep the big sprites smooth when zoomed out. Godot reads this file on import.
func _write_import_settings(png_path: String) -> void:
	var p := ProjectSettings.globalize_path(png_path + ".import")
	if FileAccess.file_exists(p):
		return
	var f := FileAccess.open(p, FileAccess.WRITE)
	f.store_string("[remap]\n\nimporter=\"texture\"\ntype=\"CompressedTexture2D\"\n\n[deps]\n\nsource_file=\"%s\"\n\n[params]\n\ncompress/mode=0\nmipmaps/generate=true\n" % png_path)
	f.close()
