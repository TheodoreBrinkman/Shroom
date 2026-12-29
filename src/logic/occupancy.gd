extends RefCounted
class_name Occupancy

## WP-2 (DESIGN 14.3): occupancy lives on the fine grid — a W x H tile field has a
## 2W x 2H sub-tile field. Every collision test in this game is a 2x2 footprint test
## against this grid, never a tile test (4.1, 5.1).
##
## A body's position is the top-left sub-tile of its 2x2 footprint, so legal top-lefts
## are 0 .. 2W-2 and 0 .. 2H-2 (13, "a footprint that runs past the frame is an error").

var width_tiles: int = 1
var height_tiles: int = 1

# WP-4 (DESIGN 14.3): the backing buffer, deferred from WP-2 until the first collision
# test needed it. One int per sub-tile: 0 = free, otherwise the id of the body occupying
# it (hero = 1, then crate/enemy ids in Logic order). Rebuilt from the body list every
# tick rather than patched, so a missed "unmark" can never leak into the next step test.
var cells: PackedInt32Array


func setup(tiles_w: int, tiles_h: int) -> void:
	width_tiles = maxi(tiles_w, 1)
	height_tiles = maxi(tiles_h, 1)
	cells.resize(subtile_w() * subtile_h())
	cells.fill(0)


func clear_marks() -> void:
	cells.fill(0)


func subtile_w() -> int:
	return width_tiles * 2


func subtile_h() -> int:
	return height_tiles * 2


## Largest legal top-left: keeps the whole 2x2 footprint inside the field.
func max_top_left() -> Vector2i:
	return Vector2i(subtile_w() - 2, subtile_h() - 2)


func cell_index(cell: Vector2i) -> int:
	return cell.y * subtile_w() + cell.x


## Is a single sub-tile inside the field?
func in_field(cell: Vector2i) -> bool:
	return cell.x >= 0 and cell.y >= 0 and cell.x < subtile_w() and cell.y < subtile_h()


## Is a 2x2 top-left a legal authored position? (15: top-left beyond 2W-2 / 2H-2 is an error.)
func in_top_left_range(cell: Vector2i) -> bool:
	var limit := max_top_left()
	return cell.x >= 0 and cell.y >= 0 and cell.x <= limit.x and cell.y <= limit.y


## The four sub-tiles a body at `cell` covers.
func footprint(cell: Vector2i) -> Array[Vector2i]:
	return [
		cell,
		cell + Vector2i(1, 0),
		cell + Vector2i(0, 1),
		cell + Vector2i(1, 1),
	]


## Does the whole 2x2 footprint fit the field?
func footprint_in_field(cell: Vector2i) -> bool:
	for sub in footprint(cell):
		if not in_field(sub):
			return false
	return true


## Snap an authored position to the legal range (used by the editor; the parser errors instead).
func clamp_top_left(cell: Vector2i) -> Vector2i:
	var limit := max_top_left()
	return Vector2i(clampi(cell.x, 0, limit.x), clampi(cell.y, 0, limit.y))


## Mark one 2x2 body footprint with `id`. Callers rebuild every tick in Logic order.
func mark(cell: Vector2i, id: int) -> void:
	for sub in footprint(cell):
		if not in_field(sub):
			continue  # an authored out-of-field body is a validator error, not a crash here
		cells[cell_index(sub)] = id


## 7.4: the chompah shot is a 1x1 hazard token, not a 2x2 body, so it marks a single
## sub-tile. It still joins the same per-tick footprint pass, which is why the hero reads
## it as a blocker without any parallel collision path.
func mark_cell(cell: Vector2i, id: int) -> void:
	if not in_field(cell):
		return
	cells[cell_index(cell)] = id


## Free iff every sub-tile of the footprint is in-field and unmarked (4.1's step test).
func footprint_free(cell: Vector2i) -> bool:
	if not in_top_left_range(cell):
		return false
	for sub in footprint(cell):
		if cells[cell_index(sub)] != 0:
			return false
	return true


## Which body blocks the footprint, 0 when free, -1 when the frame itself blocks.
func blocker_at(cell: Vector2i) -> int:
	if not in_top_left_range(cell):
		return -1
	for sub in footprint(cell):
		var id: int = cells[cell_index(sub)]
		if id != 0:
			return id
	return 0

