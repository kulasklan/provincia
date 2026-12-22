extends RefCounted
## Isometric math helpers. Tile (x, y) has its center at tile_to_world(x, y).

const TILE_W := 128.0
const TILE_H := 64.0
## Pixel sizes in the data (building heights) were made for 64-wide tiles; multiply by this.
const SCALE := TILE_W / 64.0


static func tile_to_world(x: float, y: float) -> Vector2:
	return Vector2((x - y) * TILE_W * 0.5, (x + y) * TILE_H * 0.5)


static func world_to_tile(p: Vector2) -> Vector2i:
	var a := p.x / (TILE_W * 0.5)
	var b := p.y / (TILE_H * 0.5)
	return Vector2i(roundi((a + b) * 0.5), roundi((b - a) * 0.5))


## Diamond outline of a w x h footprint: [top, right, bottom, left].
static func footprint(x: int, y: int, w: int, h: int) -> PackedVector2Array:
	return PackedVector2Array([
		tile_to_world(x - 0.5, y - 0.5),
		tile_to_world(x + w - 0.5, y - 0.5),
		tile_to_world(x + w - 0.5, y + h - 0.5),
		tile_to_world(x - 0.5, y + h - 0.5),
	])
