extends RefCounted
class_name EnemyField

## WP-7 enemies and hazards (DESIGN 7 intro, 7.4, 4.5): the ground every kind stands on.
##
## One kind per subclass: the *arithmetic* of a pattern lives in its own file in this
## folder, so no enemy is described by a shared switch. What stays here is only what is
## genuinely common to all of them - the room reference, the 2x2 contact test, the one
## entry gate no body may step through (7.4), and the swept-pair read a shot uses.
## Nothing here decides what a kind does.
##
## Cadence numbers come from KindTable.CADENCE (7.2: one table, single source of truth),
## and per-body state (`heading`, `waypoint`, `armed_at_tick`, `last_shot_tick`) lives on
## Logic.Enemy (14.2: Logic owns state), so no subclass carries a clock of its own. A
## body holds stamps, never a timer, which is why "a blocked body waits and keeps its
## phase" needs no bookkeeping at all: the trigger is read from the room clock.

var logic: Logic


func setup(owner: Logic) -> void:
	logic = owner


## The 2x2 test used everywhere in this game: a body reads as a full tile, which is also
## why a half-tile straddle of an enemy counts as contact (7, rule 2).
func _touch(a: Vector2i, b: Vector2i) -> bool:
	return absi(a.x - b.x) < 2 and absi(a.y - b.y) < 2


## 7.4: a body may not begin a motion into an occupied sub-tile, so this is the one gate
## every kind passes through. Walls, both liquids, grass (`f`, impassable to enemies by
## themselves), crates, the door, other enemies and an aloft shot all refuse it. Enemies
## read live positions, not a snapshot: that is what makes declaration order observable.
func _entry_ok(e: Logic.Enemy, target: Vector2i) -> bool:
	var occ: Occupancy = logic.occupancy
	if not occ.in_top_left_range(target):
		return false
	for sub: Vector2i in occ.footprint(target):
		match logic.tile_at(sub.x >> 1, sub.y >> 1):
			"#", "~", "v", "f":
				return false
	for crate: Logic.Crate in logic.crates:
		if _touch(crate.subtile, target):
			return false   # 5.2: liquid and crate alike refuse a body; nothing is destroyed
	if logic.door_present and _touch(logic.door.subtile, target):
		return false
	for other: Logic.Enemy in logic.enemies:
		if other == e:
			continue
		if _touch(other.subtile, target):
			return false
	for h in logic.hazards:
		if h.alive and occ.in_field(h.subtile) \
				and h.subtile.x >= target.x and h.subtile.x <= target.x + 1 \
				and h.subtile.y >= target.y and h.subtile.y <= target.y + 1:
			return false
	return true


## The lane a mouth points down, as one sub-tile per tick.
func _lane_unit(dir: int) -> Vector2i:
	match dir:
		SimEnums.DIR.N:
			return Vector2i(0, -1)
		SimEnums.DIR.E:
			return Vector2i(1, 0)
		SimEnums.DIR.S:
			return Vector2i(0, 1)
		SimEnums.DIR.W:
			return Vector2i(-1, 0)
	return Vector2i.ZERO


## A segment end read as a position, not as a bounce counter: heading is the sign of the
## remaining distance on the axis that still has one.
func _unit_toward(from: Vector2i, to: Vector2i) -> Vector2i:
	if to.x != from.x:
		return Vector2i(signi(to.x - from.x), 0)
	if to.y != from.y:
		return Vector2i(0, signi(to.y - from.y))
	return Vector2i.ZERO


## What a single sub-tile reads as, for a shot's swept-pair test. "" is free lane.
func _hit_token(cell: Vector2i) -> String:
	var occ: Occupancy = logic.occupancy
	if not occ.in_field(cell):
		return "wall"
	match logic.tile_at(cell.x >> 1, cell.y >> 1):
		"#":
			return "wall"
		"~", "v":
			return "wall"
	for crate: Logic.Crate in logic.crates:
		if cell.x >= crate.subtile.x and cell.x <= crate.subtile.x + 1 \
				and cell.y >= crate.subtile.y and cell.y <= crate.subtile.y + 1:
			return "crate"
	for e: Logic.Enemy in logic.enemies:
		if cell.x >= e.subtile.x and cell.x <= e.subtile.x + 1 \
				and cell.y >= e.subtile.y and cell.y <= e.subtile.y + 1:
			return "enemy"
	var hero := logic.hero.subtile
	if cell.x >= hero.x and cell.x <= hero.x + 1 and cell.y >= hero.y and cell.y <= hero.y + 1:
		return "hero"
	return ""
