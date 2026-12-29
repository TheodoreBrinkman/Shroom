extends RefCounted
class_name CrateMotion

## WP-5 push rule (DESIGN 5.1-5.3): contact measured in sub-tiles, exactly one crate may
## move per push, walls/liquids/bodies refuse it, and an ice crate keeps sliding until any
## part of its footprint leaves `i`.
##
## Deliberately absent: any undo support (5.4 - there is no crate history; the WP-6 room
## restart is the only reversal) and the barrel's half-speed cadence (5.3 marks it [M3,
## optional], so a barrel takes the plain contact rule here).
##
## Momentum is carried in `Crate.pushed_by`, which 14.3 already packs, rather than in a
## new field: a sliding ice crate is "a crate still being pushed", and the packed state
## stays byte-identical to the WP-2 contract.


const PUSH_CONTACT := 2   # 5.1: two 2x2 footprints that touch sit 2 sub-tiles apart


# What a step whose target footprint a crate occupies resolves to (5.1).
enum RESOLVE { BUMP, PUSH }

var logic: Logic
var last_pushed := -1   # index into logic.crates of the crate this call moved, -1 = none


func setup(owner: Logic) -> void:
	logic = owner


func _delta(dir: int) -> Vector2i:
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


## 5.1 the whole contact rule in one call. The hero's step target already read as
## BLOCK.CRATE in HeroMotion, so a crate is in the way; only the bands decide whether
## it is a push or the "soft thud" bump. A refused push moves nothing at all - hero
## and crate both stay put.
func resolve_contact(from: Vector2i, dir: int) -> int:
	last_pushed = -1
	var index := _contact_index(from, dir)
	if index < 0:
		return RESOLVE.BUMP   # cannot classify the blocker: treat it as a bump
	if _band(from, logic.crates[index].subtile, dir) != 0:
		return RESOLVE.BUMP   # half-overlap band (1) bumps; flush bands never overlap
	if not _push(index, dir, from):
		return RESOLVE.BUMP   # wrong distance, or a blocked destination (5.1)
	return RESOLVE.PUSH


## The crate whose footprint the hero's target would enter.
func _contact_index(from: Vector2i, dir: int) -> int:
	var probe := from + _delta(dir)
	for i in logic.crates.size():
		if _footprints_touch(probe, logic.crates[i].subtile):
			return i
	return -1


## Perpendicular offset between the two top-lefts, i.e. the band of 5.1:
## 0 aligned (push available), 1 half-overlap (bump), 2 bands flush (a shoulder
## pass that HeroMotion already allows, because those footprints do not overlap).
func _band(from: Vector2i, crate: Vector2i, dir: int) -> int:
	match dir:
		SimEnums.DIR.E, SimEnums.DIR.W:
			return absi(crate.y - from.y)
		SimEnums.DIR.N, SimEnums.DIR.S:
			return absi(crate.x - from.x)
	return -1


## Leading corner -> trailing corner along the axis of travel, in sub-tiles (5.1's
## `d`). Only PUSH_CONTACT is a push; below it the two bodies are already overlapping,
## which 4.1 forbids, so an authored state like that is not pushed by accident.
func _along(from: Vector2i, crate: Vector2i, dir: int) -> int:
	match dir:
		SimEnums.DIR.E:
			return crate.x - from.x
		SimEnums.DIR.W:
			return from.x - crate.x
		SimEnums.DIR.S:
			return crate.y - from.y
		SimEnums.DIR.N:
			return from.y - crate.y
	return -1


## 5.2 hero and crate each advance one sub-tile. The crate moves first here so the hero's
## own step test cannot see the crate still standing in its target.
func _push(index: int, dir: int, from: Vector2i) -> bool:
	var crate: Logic.Crate = logic.crates[index]
	if _along(from, crate.subtile, dir) != PUSH_CONTACT:
		return false   # not touching (>= 3 is a free walk) or already overlapping (4.1)
	var target := crate.subtile + _delta(dir)
	if not _destination_free(crate, target):
		return false   # 5.2 no trains, no water, no wall, no door, no frame
	crate.subtile = target
	crate.pushed_by = dir
	last_pushed = index
	return true


## 5.3 ice: engagement needs contact, the slide does not. Once an ice crate has taken a
## push it keeps advancing one sub-tile per tick and comes to rest the moment any part of
## its 2x2 footprint is off `i`, so it can legally park straddling the edge of an `i`
## patch. A wall, liquid, body or the frame also ends the slide.
func slide_step(crate: Logic.Crate) -> bool:
	if crate.kind != "ice" or crate.pushed_by < 0:
		return false
	var dir := crate.pushed_by
	var target := crate.subtile + _delta(dir)
	if not _destination_free(crate, target):
		crate.pushed_by = -1   # rests against the obstruction
		return false
	crate.subtile = target
	if not _whole_footprint_on_ice(crate):
		crate.pushed_by = -1   # 5.3 rest rule, checked after the step lands
	return true


## Where a crate may be put: inside the field, on walkable terrain only, and clear of
## every other body. Walls and both liquids refuse a crate (5.2: crates are never
## destroyed by accident); `l` lily and `i` ice are walkable. WP-6 adds the door: a crate
## may never be parked in the doorway, because that is the one cell the hero must be able
## to reach while carrying the key — the exit is not cargo space.
func _destination_free(crate: Logic.Crate, target: Vector2i) -> bool:
	var occ: Occupancy = logic.occupancy
	if not occ.in_top_left_range(target):
		return false
	for sub: Vector2i in occ.footprint(target):
		match logic.tile_at(sub.x >> 1, sub.y >> 1):
			"#", "~", "v":
				return false
	if logic.door_present and _footprints_touch(logic.door.subtile, target):
		return false   # 5.2 "not the door": the doorway stays clear of crates
	for other: Logic.Crate in logic.crates:
		if other == crate:
			continue
		if _footprints_touch(other.subtile, target):
			return false   # 5.2 exactly one crate may be pushed at a time, in any world
	for enemy: Logic.Enemy in logic.enemies:
		if _footprints_touch(enemy.subtile, target):
			return false
	return true


func _whole_footprint_on_ice(crate: Logic.Crate) -> bool:
	for sub: Vector2i in logic.occupancy.footprint(crate.subtile):
		if logic.tile_at(sub.x >> 1, sub.y >> 1) != "i":
			return false
	return true


## Two 2x2 footprints overlap iff their top-lefts are within 1 sub-tile on both axes.
func _footprints_touch(a: Vector2i, b: Vector2i) -> bool:
	return absi(a.x - b.x) < 2 and absi(a.y - b.y) < 2
