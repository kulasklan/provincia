extends RefCounted
## Turns one raw building picture into a game sprite:
## trim the empty margin, check the background is transparent, find the plinth corners,
## scale so the plinth is exactly as wide as the footprint, and record the anchor
## (the plinth's bottom corner) so the game can stand it on its tiles.

const SOLID := 128   # alpha at or above this counts as "the building"
const FAINT := 10    # alpha below this counts as empty
const MARGIN := 3    # pixels of soft edge kept around the trimmed building


## Returns {"ok", "problems": [text], "notes": [text], "image", "anchor", "plinth_w"}.
static func process(path: String, footprint: Vector2i, tile_w: float) -> Dictionary:
	var out := {"ok": false, "problems": [], "notes": []}
	var img := Image.load_from_file(path)
	if img == null or img.is_empty():
		out["problems"].append("could not read the file")
		return out
	img.convert(Image.FORMAT_RGBA8)
	var w := img.get_width()
	var h := img.get_height()
	var data := img.get_data()

	# 1. Background: the border of the picture must be empty.
	var border := 0
	var border_full := 0
	for x in range(0, w, 4):
		for y in [0, h - 1]:
			border += 1
			if data[(y * w + x) * 4 + 3] >= FAINT:
				border_full += 1
	for y in range(0, h, 4):
		for x in [0, w - 1]:
			border += 1
			if data[(y * w + x) * 4 + 3] >= FAINT:
				border_full += 1
	if border_full > border * 0.05:
		out["problems"].append("background is not transparent (%d%% of the edge is painted)" % roundi(100.0 * border_full / border))
		return out

	# 2. Bounds of the solid building, and how much faint (shadow-like) paint lies outside it.
	var minx := w
	var maxx := -1
	var miny := h
	var maxy := -1
	var faint_count := 0
	var solid_count := 0
	for y in h:
		var row := y * w * 4
		for x in w:
			var a: int = data[row + x * 4 + 3]
			if a >= SOLID:
				solid_count += 1
				if x < minx: minx = x
				if x > maxx: maxx = x
				if y < miny: miny = y
				if y > maxy: maxy = y
			elif a >= FAINT:
				faint_count += 1
	if maxx < 0:
		out["problems"].append("picture is empty")
		return out
	if faint_count > solid_count * 0.08:
		out["problems"].append("has a lot of half-transparent paint (%d%% - probably a ground shadow)" % roundi(100.0 * faint_count / solid_count))
		return out

	# 3. Plinth corners: bottom = lowest solid pixel row (middle of its run), left/right = extremes.
	var bx := _row_middle(data, w, maxy, minx, maxx)
	var left_y := _column_middle(data, w, minx, miny, maxy)
	var right_y := _column_middle(data, w, maxx, miny, maxy)
	var plinth_w := float(maxx - minx)
	# Sanity check against the iso shape: for footprint (fw, fh) the bottom corner sits
	# fw/(fw+fh) of the way across, and the side corners are plinth_w/4 * ... above it.
	var fw := float(footprint.x)
	var fh := float(footprint.y)
	var expect_bx := minx + plinth_w * fh / (fw + fh)
	if absf(bx - expect_bx) > plinth_w * 0.06:
		out["notes"].append("bottom corner is off-centre by %d px - check the anchor" % roundi(bx - expect_bx))
	var expect_drop := plinth_w * 0.5 * fh / (fw + fh)   # bottom corner below the left corner
	var drop := float(maxy - left_y)
	if absf(drop - expect_drop) > plinth_w * 0.06:
		out["notes"].append("plinth slope differs from the 2:1 grid (left corner %d px above bottom, expected %d)" % [roundi(drop), roundi(expect_drop)])
	if absf(float(right_y - left_y)) > plinth_w * 0.06 and footprint.x == footprint.y:
		out["notes"].append("left and right corners are at different heights")

	# 4. Trim, scale, anchor.
	var cx := maxi(0, minx - MARGIN)
	var cy := maxi(0, miny - MARGIN)
	var cw := mini(w, maxx + MARGIN + 1) - cx
	var ch := mini(h, maxy + MARGIN + 1) - cy
	var cropped := img.get_region(Rect2i(cx, cy, cw, ch))
	var target_w := (fw + fh) * tile_w * 0.5
	var s := target_w / plinth_w
	var nw := maxi(1, roundi(cw * s))
	var nh := maxi(1, roundi(ch * s))
	cropped.resize(nw, nh, Image.INTERPOLATE_LANCZOS)
	out["image"] = cropped
	out["anchor"] = [snappedf((bx - cx + 0.5) * s, 0.1), snappedf((maxy - cy + 1) * s, 0.1)]
	out["plinth_w"] = plinth_w
	out["scale"] = s
	out["ok"] = true
	return out


static func _row_middle(data: PackedByteArray, w: int, y: int, x0: int, x1: int) -> float:
	var first := -1
	var last := -1
	for x in range(x0, x1 + 1):
		if data[(y * w + x) * 4 + 3] >= SOLID:
			if first < 0:
				first = x
			last = x
	return (first + last) * 0.5


static func _column_middle(data: PackedByteArray, w: int, x: int, y0: int, y1: int) -> float:
	var first := -1
	var last := -1
	for y in range(y0, y1 + 1):
		if data[(y * w + x) * 4 + 3] >= SOLID:
			if first < 0:
				first = y
			last = y
	return (first + last) * 0.5
