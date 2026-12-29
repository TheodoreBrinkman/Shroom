extends RefCounted
class_name Placement

## Level-creation contract (DESIGN 6 / 13, tightened with WP-7): while a room is being
## authored, bodies sit on the main tile grid and the doorway sits in the north wall. Sub-
## tile accuracy is therefore never needed to *make* a room, and the editor can snap to
## tiles without a toggle.
##
## This is creation, not movement. The fine grid of 14.2 is untouched: inside a running
## room a pushed crate and a walking hero stand on half-tiles, and `Logic.add_*` still
## accepts any sub-tile the simulation can produce. The rules below are enforced where
## authored text becomes bodies (the parser, and through it the validator of WP-12 and
## the editor of WP-13), which is what lets an old room file keep playing while a new one
## cannot be written badly.
##
## The hero spawn is the one exempt position: the hero is the body a level is built
## around, and 4.1 lets it stand on a half-tile without the room needing half-tile
## placement anywhere else.

const NORTH := "N"


## A body's top-left sub-tile is on the main grid when both coordinates are even.
static func on_main_grid(at: Vector2i) -> bool:
	return at.x % 2 == 0 and at.y % 2 == 0


## Every kind but the hero must obey that.
static func must_be_on_main_grid(kind: String) -> bool:
	return kind != "hero"


## 6: one opening in the top wall, facing north into the field. `dir` is the authored
## text; an absent `dir` reads as N, which is where the door faces anyway.
static func door_is_in_north_wall(at: Vector2i, dir: String) -> bool:
	return on_main_grid(at) and at.y == 0 and (dir == NORTH or dir == "")


## Authored geometry - a patrol/lobber segment end - lives on the same grid as the body
## it steers. A malformed pair is not this rule's business: it reads false here and the
## caller's own geometry rule reports it.
static func pair_is_on_main_grid(value: String) -> bool:
	var parts := value.split(",", false)
	if parts.size() != 2:
		return false
	return is_even_component(parts[0]) and is_even_component(parts[1])


## A bee loop is several waypoints inside one token (`;`-separated, because a space would
## end the token in the parser). Every waypoint obeys the same rule as the body's own cell.
static func loop_is_on_main_grid(value: String) -> bool:
	var seen := false
	for hop in value.split(";"):
		var point := hop.strip_edges(true, true)
		if point == "":
			continue
		if not pair_is_on_main_grid(point):
			return false
		seen = true
	return seen


## A spider's authored reach is a whole number of tiles, counted in sub-tiles. A direction
## is not part of the rule: the sign of `depth` says which way the thread runs.
static func amount_is_whole_tiles(n: int) -> bool:
	return n % 2 == 0


static func is_even_component(text: String) -> bool:
	var t := text.strip_edges(true, true)
	if t.is_empty():
		return false
	var digits := t
	if digits.substr(0, 1) == "-" or digits.substr(0, 1) == "+":
		digits = digits.substr(1)
	if digits.is_empty():
		return false
	for i in digits.length():
		if digits.substr(i, 1) < "0" or digits.substr(i, 1) > "9":
			return false
	return digits.to_int() % 2 == 0
