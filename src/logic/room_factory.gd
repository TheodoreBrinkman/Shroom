extends RefCounted
class_name RoomFactory

## 9 + 16.2 (WP-6): a reset is a *construction*, never a mutation and never an undo store.
## The room file is the only seed: `build()` reads the parser's `Room` and produces a fresh
## Logic in which every fact is an authored fact. That is why the frost-painted ice disappears
## on its own — terrain is re-read from the `grid:` rows, and `i` painted by `frost` is
## simulation state, not terrain data (13).
##
## The attempt counter lives here, beside the room, not inside it: Logic is thrown away at
## reset, so a counter in Logic could not survive the very thing it counts. "Nothing outside
## the room resets" (9) is exactly this separation — attempts, bests and pack progression
## sit next to the room, never in it.
##
## The caller owns the old Logic's lifetime: free it, keep the View pointed at the new one
## (14.4 — the View is one node that re-points, so a reset never rebuilds the picture).

const OFFER_AFTER_ATTEMPTS := 3   # 9: after 3 failures the reveal is offered, never forced

var source: RoomParser.Room = null   # the parsed file every attempt re-reads
var attempts := 0                    # 9: the "Uh-oh" counter


static func build(room: RoomParser.Room) -> Logic:
	var l := Logic.new()
	l.room_id = room.room_id
	l.theme_id = room.theme
	l.set_size(room.size_tiles.x, room.size_tiles.y)
	_paint_grid(l, room)
	for e in room.entities:
		_place(l, e)
	return l


func seed(room: RoomParser.Room) -> Logic:
	## First load of a room: attempts stays where it was, because a first attempt has not
	## failed yet. RoomRunner (WP-13) calls this; the tests call it to prove purity.
	source = room
	return build(room)


func reset() -> Logic:
	if source == null:
		push_error("RoomFactory.reset: no room was seeded - a reset re-reads the file it loaded")
		return null
	attempts += 1
	return build(source)


## 9: the offer gate. The counter alone decides whether the hint is available; the reveal
## itself (the 5 s push sequence, the settings toggle, the `x` event) is dialog work later.
func offer_reveal() -> bool:
	return attempts >= OFFER_AFTER_ATTEMPTS


static func _paint_grid(l: Logic, room: RoomParser.Room) -> void:
	## Terrain comes back from the file, so nothing the simulation painted onto it — a
	## `frost` shot turning floor into `i` — can outlive a reset.
	for y in mini(room.grid_rows.size(), l.height_tiles):
		var row: String = room.grid_rows[y]
		for x in mini(row.length(), l.width_tiles):
			l.terrain[y * l.width_tiles + x] = row.unicode_at(x)


static func _place(l: Logic, e: Dictionary) -> void:
	var at := Vector2i(int(e["x"]), int(e["y"]))
	match String(e["kind"]):
		"hero":
			l.hero.subtile = at
			l.hero.dir = _dir_of(e["params"])
			l.hero.state = SimEnums.HERO_STATE.IDLE   # 9: authored facing, state IDLE
			l.hero.inventory.clear()                  # 9: one-use tools are gone too
		"crate":
			l.add_crate(at, String(e["params"].get("kind", "crate")))
		"key":
			l.add_key(at)
		"door":
			l.add_door(at, _dir_of(e["params"]))
		"bee", "patrol", "spider", "lobber", "chompah":
			# 7.4: the cadence a body acts on comes from KindTable.CADENCE unless the room
			# authored an override, so the factory - not Logic - resolves the default. That
			# keeps annex H.1's rule true: no cadence literal anywhere under src/logic.
			var kind := String(e["kind"])
			var p: Dictionary = e["params"]
			l.add_enemy(at, kind, _int_of(p, "phase"), _cadence_of(kind, p),
				_int_of(p, "recharge"), _authored_of(kind, p, at))
		"frost":
			# 7: frost contributes no body of its own to Logic - it is the rule that paints
			# `i` under the hero's path, and the flag that turns that rule on.
			l.frost_present = true
		"water_row":
			# 11.3 rule 3: the liquid surface itself is authored in `grid:` (`~` / `v`), and
			# the lethality flag is read from the terrain row in KindTable. The entity row
			# exists so the kind table has one entry for the code path, never a body.
			pass
		_:
			# 23 item 11: a `future` kind parses and warns (the parser already said so) but has
			# no Logic body yet, so it is skipped rather than silently invented.
			pass


static func _dir_of(params: Dictionary) -> int:
	match String(params.get("dir", "N")):
		"E":
			return SimEnums.DIR.E
		"S":
			return SimEnums.DIR.S
		"W":
			return SimEnums.DIR.W
	return SimEnums.DIR.N


static func _int_of(params: Dictionary, key: String) -> int:
	# 13: the parser keeps every authored value as text, so the factory is where text
	# becomes a number. An absent param is 0 here; the cadence default is resolved
	# separately in _cadence_of, never by a literal in this file.
	return int(params.get(key, 0))


static func _cadence_of(kind: String, params: Dictionary) -> int:
	# 7.4: `speed` is patrol's authored override, `n` is lobber's, `period` is chompah's;
	# bee and spider have no authored cadence, so the table row is the only source.
	var row := KindTable.cadence(kind)
	match kind:
		"patrol":
			return int(params.get("speed", int(row.get("ticks", 1))))
		"lobber":
			return int(params.get("n", int(row.get("ticks", 1))))
		"chompah":
			return int(params.get("period", int(row.get("ticks", 1))))
	return int(row.get("ticks", 1))


static func _authored_of(kind: String, params: Dictionary, at: Vector2i) -> Dictionary:
	# Geometry the parser cannot type-check (a point, a point list) is turned into real
	# values here. A malformed point reads as (0,0), which the entry test then refuses
	# on every step: the room is inert rather than invented. WP-12's validator is what
	# rejects it outright.
	var out := {}
	if params.has("dir"):
		out["dir"] = _dir_of(params)
	if params.has("a"):
		out["a"] = _pair_of(String(params["a"]))
	if params.has("b"):
		out["b"] = _pair_of(String(params["b"]))
	if kind == "spider":
		out["anchor"] = at   # 7.4: the authored cell is the top the body hangs from
	if kind == "bee" and params.has("loop"):
		out["loop"] = _loop_of(String(params["loop"]))
	if kind == "spider":
		out["depth"] = int(params.get("depth", 0))
		out["hold"] = int(params.get("hold", 0))   # 0 = the table's hold, read in enemy.gd
	if params.has("armed_after_key"):
		out["armed_after_key"] = true   # 7.4 dormancy: the clock starts at the first armed tick
	return out


static func _pair_of(value: String) -> Vector2i:
	var parts := value.split(",")
	if parts.size() != 2:
		return Vector2i.ZERO
	return Vector2i(parts[0].to_int(), parts[1].to_int())


static func _loop_of(value: String) -> Array[Vector2i]:
	# 14: `;` separates waypoints inside one token, because a space would end the token.
	var out: Array[Vector2i] = []
	for hop in value.split(";"):
		var point := _pair_of(hop.strip_edges(true, true))
		if hop.strip_edges(true, true) == "":
			continue
		out.append(point)
	return out
