extends Node
class_name Logic

## WP-2 logic state (DESIGN 14.3): terrain grid + entity footprints + the hero, with no
## rendering and no nodes per body. Deterministic: same inputs, same ticks, same state.
##
## 14.3 data list, field for field:
##   hero   -> subtile, dir, has_key, inventory, state
##   crate  -> subtile, kind, pushed_by   (no push_history: there is no undo to serve, 5.4)
##   enemy  -> subtile, pattern, tick, phase, period, recharge
##
## Enemy `tick` is not packed into the state digest: it is derived from Sim.tick, so two
## runs at the same tick cannot disagree about it.
##
## WP-6 adds the two goal bodies (DESIGN 6): one `key` and one `door` per room (15). They
## are authored cells that never move, and the only simulation fact about them is whether
## the hero is holding the key — which is already `hero.has_key`, inside the 14.3 inventory
## mask. So `pack_state()` keeps its WP-2 byte layout: the key's and the door's authored
## positions are deliberately *not* packed, and that is what keeps every accepted record
## (16.1) and every ghost (16.3) valid across this milestone.

signal room_complete(info: Dictionary)   # 6: {id, moves_used, time_ms}

const POS_STRIDE := 1444          # annex H.2: max hero positions in a 19x19 room (38x38)
const MAX_CRATES := 4             # 14.3 "hero + <=4 crates + enemies in ~40 bytes"
const MAX_ENEMIES := 8

var width_tiles: int = 1
var height_tiles: int = 1
var terrain: PackedInt32Array = PackedInt32Array()   # W*H tile glyphs as codepoints (14.3)
var occupancy := Occupancy.new()
var hero := Hero.new()
var crates: Array[Crate] = []
var enemies: Array[Enemy] = []
var room_id: String = ""
var theme_id: String = ""

# 7.4: the 1x1 shot tokens live beside the bodies, not among them: they are not pushable
# and not bumpable, but they are marked in the same occupancy grid every tick.
var hazards: Array[Hazard] = []

# 7.4 canon frozen flag: "nothing moves before the hero's first move". The room clock
# still runs (a bump costs time, 6), but no enemy evaluates until the hero has stepped.
var hero_ever_moved := false

# 7: a `frost` body paints `i` under the hero's path. Painted terrain is simulation state
# (13), which is why a reset re-reads the grid: rows (WP-6 memory).
var frost_present := false

# 6: the goal pair. One of each per room (15); authored once, never moved by the sim.
# The classes are named *Body because `Key` is a built-in Godot type (the keycode enum),
# and an inner class that shadows it makes the return types fail to match at parse time.
var key := KeyBody.new()
var door := DoorBody.new()
var key_present := false
var door_present := false

# 6: the ROOM_COMPLETE tally card. Both counters die with the room — the reset (§9) builds
# a fresh Logic, which is why they live here and the attempt counter does not.
var moves_used := 0          # hero steps that actually changed the sub-tile
var tick_count := 0          # room clock; time_ms = tick_count * Sim.LOGIC_STEP
var room_complete_now := false


class KeyBody:
	var subtile := Vector2i.ZERO         # authored top-left of the 2x2 body
	var taken := false                   # 6: taken = the cell is now walkable floor


class DoorBody:
	var subtile := Vector2i.ZERO         # the exact-coincidence target for the hero (6)
	var dir: int = SimEnums.DIR.N        # authored dir=: which frame edge the doorway sits on


class Hero:
	var subtile := Vector2i.ZERO          # top-left of the 2x2 footprint
	var dir: int = SimEnums.DIR.N
	var has_key := false
	var inventory: Array[String] = []     # 3 slots max (8.x); ids from KindTable
	var state: int = SimEnums.HERO_STATE.IDLE


class Crate:
	var subtile := Vector2i.ZERO
	var kind := "crate"                 # crate | barrel | ice | spiked (13)
	var pushed_by: int = -1             # DIR of the hero pushing it, -1 = nobody


class Enemy:
	var subtile := Vector2i.ZERO
	var pattern := "patrol"             # authored kind id from KindTable.ENTITIES
	var tick := 0                     # derived from the room clock, never packed (WP-2 note)
	var phase := 0                    # 7.4: (tick + phase) mod cadence == 0 is the trigger
	var period := 1                   # the cadence in ticks, resolved from KindTable.CADENCE
	var recharge := 0                 # chompah: ticks the lane stays unsafe after a shot
	# --- WP-7 authored geometry (7.4). The room file is the source, so none of this is
	# packed: a state digest at tick T plus the authored body reproduces every position.
	var dir: int = SimEnums.DIR.N       # chompah mouth / lane direction
	var seg_a := Vector2i.ZERO          # patrol segment / lobber endpoint A
	var seg_b := Vector2i.ZERO          # patrol segment / lobber endpoint B
	var anchor := Vector2i.ZERO         # spider: the column top the body hangs from
	var loop: Array[Vector2i] = []      # bee: closed authored waypoint loop
	var waypoint := 0                   # bee: which waypoint the body sits on
	var depth := 0                    # spider authored reach, in sub-tiles
	var hold := 0                     # authored hold override; 0 = table default
	var heading := Vector2i.ZERO        # patrol: the step direction it is currently taking
	var lob_side := 0                 # lobber: which endpoint the body currently occupies
	# --- WP-7 stamps. A stamp is compared against the room clock; it is never advanced
	# on its own, because one room-global clock drives every body (7.4, A10).
	var armed := true                 # dormancy: an `armed_after_key` body starts unarmed
	var armed_at_tick := 0            # its clock starts at the first armed tick, not at load
	var last_shot_tick := -1          # chompah: the tick of the shot that made the lane unsafe
	var own_hazard := -1              # one projectile per mouth on screen (7.4)


## 7 (the only body-size exception): the chompah projectile is a 1x1 sub-tile hazard token.
## Not a body the hero can bump or push, but it joins the same per-tick footprint pass, so
## there is no parallel collision path (A4).
class Hazard:
	var subtile := Vector2i.ZERO          # the single sub-tile the token covers
	var step := Vector2i.ZERO             # authored lane direction, unit sub-tiles
	var stride := 2                     # 7.4: 2 sub-tiles per tick (rate still unmeasured *)
	var mouth := -1                     # enemy index that fired it
	var born_tick := 0                    # expiry timer anchor on the room clock
	var alive := true


func set_size(tiles_w: int, tiles_h: int) -> void:
	width_tiles = maxi(tiles_w, 1)
	height_tiles = maxi(tiles_h, 1)
	terrain = PackedInt32Array()
	terrain.resize(width_tiles * height_tiles)
	terrain.fill(46)   # "." floor
	occupancy.setup(width_tiles, height_tiles)


func add_crate(subtile: Vector2i, kind: String) -> Crate:
	var crate := Crate.new()
	crate.subtile = subtile
	crate.kind = kind
	crates.append(crate)
	return crate


## 7.4: authored geometry arrives as a dict because every kind carries its own. Keys mirror
## the authored param names in KindTable (`a`, `b`, `loop`, `anchor`, `depth`, `hold`,
## `armed_after_key`); `period` is the resolved cadence in ticks, so the caller (RoomFactory
## or a test) reads KindTable.CADENCE when the room authored no override.
func add_enemy(subtile: Vector2i, pattern: String, phase: int, period: int, recharge: int,
	authored: Dictionary = {}) -> Enemy:
	var enemy := Enemy.new()
	enemy.subtile = subtile
	enemy.pattern = pattern
	enemy.phase = phase
	enemy.period = maxi(period, 1)
	enemy.recharge = recharge
	if authored.has("dir"):
		enemy.dir = int(authored["dir"])
	if authored.has("a"):
		enemy.seg_a = authored["a"]
	if authored.has("b"):
		enemy.seg_b = authored["b"]
	if authored.has("anchor"):
		enemy.anchor = authored["anchor"]
	if authored.has("loop"):
		enemy.loop = authored["loop"]
	if authored.has("depth"):
		enemy.depth = int(authored["depth"])
	if authored.has("hold"):
		enemy.hold = int(authored["hold"])
	if authored.has("armed_after_key"):
		enemy.armed = false
	enemies.append(enemy)
	return enemy


## 7.4: one shot per mouth on screen, so the caller (EnemyMotion) fires only when the mouth
## owns no live token. Tokens are derived state: never packed, never authored.
func spawn_hazard(subtile: Vector2i, step: Vector2i, mouth: int, stride: int) -> Hazard:
	var h := Hazard.new()
	h.subtile = subtile
	h.step = step
	h.stride = maxi(stride, 1)
	h.mouth = mouth
	h.born_tick = tick_count
	h.alive = true
	hazards.append(h)
	return h


func add_key(subtile: Vector2i) -> KeyBody:
	key.subtile = subtile
	key.taken = false
	key_present = true
	return key


func add_door(subtile: Vector2i, dir: int) -> DoorBody:
	## 6: the door's own `dir=` names the frame edge it is set in; it is presentation for
	## the arrow and the unlock jingle, not a collision axis — collision is the 2x2 cell.
	door.subtile = subtile
	door.dir = dir
	door_present = true
	return door


## 6: stepping into an open, aligned doorway. This is the minimal tally card and nothing
## more — the room runner owns the advance. Emitting once is load-bearing: the hero can
## keep taking steps inside the doorway before the room changes, and a second signal would
## double-advance the pack.
func complete_room() -> void:
	if room_complete_now:
		return
	room_complete_now = true
	room_complete.emit({
		"id": room_id,
		"moves_used": moves_used,
		"time_ms": tick_count * Sim.LOGIC_STEP,
	})


func tile_at(tx: int, ty: int) -> String:
	if tx < 0 or ty < 0 or tx >= width_tiles or ty >= height_tiles:
		return "#"   # outside the field reads as wall; frames are not authored (11.1)
	return String.chr(terrain[ty * width_tiles + tx])


func hero_pos_int() -> int:
	return hero.subtile.y * (2 * width_tiles) + hero.subtile.x


## Canonical byte packing (annex H.2). Order is fixed: hero, crates sorted by packed
## position, inventory mask, enemies in file order. Same layout for digest and hash.
func pack_state() -> PackedByteArray:
	var b := PackedByteArray()
	_put16(b, hero_pos_int())
	b.append(hero.dir)
	b.append(hero.state)
	b.append(crates.size())
	var sorted := crates.duplicate()
	sorted.sort_custom(func(a, c): return _crate_pack(a) < _crate_pack(c))
	for i in sorted.size():
		_put16(b, _crate_pack_at(sorted[i], i))
	b.append(_crate_kind_mask(sorted))
	b.append(_inventory_mask())
	b.append(enemies.size())
	for i in enemies.size():
		_put16(b, enemies[i].subtile.y * (2 * width_tiles) + enemies[i].subtile.x + POS_STRIDE * i)
		b.append(enemies[i].phase)
		b.append(enemies[i].period)
		b.append(enemies[i].recharge)
	return b


func _crate_pack(c: Crate) -> int:
	return c.subtile.y * (2 * width_tiles) + c.subtile.x


func _crate_pack_at(c: Crate, index: int) -> int:
	return _crate_pack(c) + POS_STRIDE * index


func _crate_kind_mask(sorted_crates: Array) -> int:
	var mask := 0
	for i in sorted_crates.size():
		var bit := 0
		match sorted_crates[i].kind:
			"crate": bit = 0
			"barrel": bit = 1
			"ice": bit = 2
			"spiked": bit = 3
		mask = mask | (bit << (i * 2))
	return mask


func _inventory_mask() -> int:
	var mask := 0
	if hero.has_key:
		mask |= 1
	for i in hero.inventory.size():
		mask |= (1 << (i + 1))
	return mask


func _put16(buf: PackedByteArray, value: int) -> void:
	buf.append(value & 0xFF)
	buf.append((value >> 8) & 0xFF)


## Bytes the packed state occupies. 14.3 claims ~40 bytes; the WP-2 test asserts <= 64.
func serialized_size() -> int:
	return pack_state().size()


## FNV-1a over the packed ints, then a 16-bit fold (annex H.2) - cheap per-tick compare.
func state_digest() -> int:
	var bytes := pack_state()
	var h := 2167492618
	for byte in bytes:
		h = (h ^ byte) & 0xFFFFFFFF
		h = (h * 16777619) & 0xFFFFFFFF
	return ((h & 0xFFFF) ^ (h >> 16)) & 0xFFFF


## SHA-256 of the same bytes - used for desync reports (14.3, 16.3).
## 4.8 has no hex helper on PackedByteArray, so the hex is built here.
func state_hash() -> String:
	return _hex(pack_state()).sha256_text()


func _hex(bytes: PackedByteArray) -> String:
	var text := ""
	for byte in bytes:
		text += "%02x" % byte
	return text


## Inverse of pack_state(): rebuilds bodies from the canonical bytes. Used by the roundtrip
## test, by replay (16.3) and by the ghost loader, so the packing stays a real contract.
func unpack_state(bytes: PackedByteArray) -> void:
	var i := 0
	var row := 2 * width_tiles
	var hero_pos := _read16(bytes, i)
	i += 2
	hero.subtile = Vector2i(hero_pos % row, int(hero_pos / row))
	hero.dir = bytes[i]
	i += 1
	hero.state = bytes[i]
	i += 1
	var crate_count := bytes[i]
	i += 1
	crates.clear()
	for c in crate_count:
		var packed := _read16(bytes, i)
		i += 2
		var crate := Crate.new()
		var pos := packed - POS_STRIDE * c
		crate.subtile = Vector2i(pos % row, int(pos / row))
		crates.append(crate)
	var kind_mask := bytes[i]
	i += 1
	for c in crates.size():
		crates[c].kind = ["crate", "barrel", "ice", "spiked"][(kind_mask >> (c * 2)) & 3]
	var inv := bytes[i]
	i += 1
	hero.has_key = (inv & 1) == 1
	hero.inventory.clear()
	for s in range(1, 17):
		if ((inv >> s) & 1) == 1:
			hero.inventory.append("slot_%02d" % s)
	var enemy_count := bytes[i]
	i += 1
	enemies.clear()
	for e in enemy_count:
		var epacked := _read16(bytes, i)
		i += 2
		var enemy := Enemy.new()
		var epos := epacked - POS_STRIDE * e
		enemy.subtile = Vector2i(epos % row, int(epos / row))
		enemy.phase = bytes[i]
		i += 1
		enemy.period = maxi(bytes[i], 1)
		i += 1
		enemy.recharge = bytes[i]
		i += 1
		enemies.append(enemy)


func _read16(bytes: PackedByteArray, index: int) -> int:
	return bytes[index] | (bytes[index + 1] << 8)
