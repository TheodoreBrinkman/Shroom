extends RefCounted
class_name RoomParser

## WP-3: the normative room-file reader (DESIGN 13). One file = one room (annex C):
## the pack name, room count and room order live in the pack manifest, not here.
##
## Parsing is *understanding*, not judgement. This file fills `errors` / `warnings`
## (severity + code + 1-based line number) and keeps the original text of every line
## above `proof:` in `source_lines`, which is what lets `room_writer.gd` reproduce a
## room's comments byte for byte. The 15 verdicts (unsolvable, unproven, thin corridor,
## theme registered ...) belong to `src/validate/validator.gd` in WP-12.
##
## 23 item 11 is the load-bearing rule here: a glyph or kind the engine does not implement
## yet (`f s > c`, `frost shot egg warp`) parses and *warns*. A room from a newer build is
## therefore readable by an older one instead of silently dropping a body.


const DIRS := ["N", "E", "S", "W"]

## Authoring gate (DESIGN 6 / 13, tightened by WP-7): when true, the parser refuses text
## the editor could not have produced — a body off the main grid, a doorway anywhere but
## the north wall, authored geometry on a half-tile. Default false, because a room written
## before this rule exists must keep playing: the load path stays permissive and only the
## creation path (`room_host` / the WP-13 editor, and through them the WP-12 validator)
## turns those into errors. See `src/logic/placement.gd` for the rules themselves.
var authoring := false

## Param keys that must hold an integer / a direction. Anything else is stored verbatim
## (`patrol a=16,20 b=22,20` is a sub-tile pair, not an int).
const INT_PARAMS := ["phase", "period", "recharge", "speed", "depth", "hold", "n"]
const DIR_PARAMS := ["dir"]


class Problem:
	var line := 0
	var severity := "error"
	var code := ""
	var text := ""


class Room:
	# Everything above `proof:` in file order, trailing whitespace trimmed, newlines
	# normalised. `room_writer.gd` replays exactly this, which is what makes it byte-stable.
	var source_lines: Array[String] = []
	var proof_lines: Array[String] = []
	var proof := {}                       # 14.7 proof block keys, as authored
	var proof_start := -1                 # line index of `proof:`, -1 when absent

	var room_id := ""                     # `@ room 007`, kept for display/back-compat
	var name := ""
	var author := ""
	var guid := ""                        # stable across edits (annex C)
	var version := ""                     # 13.1 load gate: minimum app version
	var dlc: Array[String] = []            # 13.1 load gate: required expansions
	var mode := ""                        # reserved (20): any value is refused
	var theme := ""
	var size_tiles := Vector2i(0, 0)
	var grid_rows: Array[String] = []     # terrain runs, file order
	var entities: Array[Dictionary] = []  # {kind, x, y, params, line}
	var dialog: Array[String] = []        # presentation only (13), not part of the sim

	var errors: Array[Problem] = []
	var warnings: Array[Problem] = []

	func has_proof() -> bool:
		return proof_start >= 0

	func error_codes() -> Array[String]:
		var out: Array[String] = []
		for e in errors:
			out.append(e.code)
		return out

	func warning_codes() -> Array[String]:
		var out: Array[String] = []
		for w in warnings:
			out.append(w.code)
		return out

	func entity_kinds() -> Array[String]:
		var out: Array[String] = []
		for e in entities:
			out.append(e["kind"])
		return out


func parse_text(text: String) -> Room:
	var room := Room.new()
	var lines := _normalise(text)

	# Split the file at the `proof:` line: the block never takes part in the room hash
	# (a block cannot contain its own hash), and the writer regenerates it separately.
	var proof_at := -1
	for i in lines.size():
		if lines[i].strip_edges(true, true) == "proof:":
			proof_at = i
			break

	var body: Array[String] = []
	for i in lines.size():
		if proof_at >= 0 and i >= proof_at:
			room.proof_lines.append(lines[i])
		else:
			body.append(lines[i])

	if proof_at >= 0:
		room.proof_start = proof_at
	room.source_lines = body
	_parse_proof_block(room)

	_parse_body(room, body)
	_check_file_rules(room)
	return room


func _parse_body(room: Room, lines: Array[String]) -> void:
	var in_grid := false
	var future_glyphs := {}   # dedupe so a 9x9 field full of `f` warns once

	for i in lines.size():
		var raw := lines[i]
		var t := raw.strip_edges(true, true)
		if t == "":
			continue

		if in_grid:
			var token := _first_token(t)
			if room.grid_rows.size() < room.size_tiles.y and not _looks_like_comment(t):
				# The block still needs rows, so this line *is* a row however misshapen:
				# `#x#` in a 3x3 room is a wall row with a typo in it, never a comment.
				# A real comment opens with `# ` and is kept in source_lines regardless.
				if _is_grid_row(token, room.size_tiles.x):
					room.grid_rows.append(token)
					_check_glyphs(room, i + 1, token, future_glyphs)
					continue
				if token.length() != room.size_tiles.x:
					# 15: "terrain rows are not all W chars". A row of the wrong width is
					# not counted, so a torn file also reports the missing row count.
					_err(room, i + 1, "room.grid_row_width",
						"grid row has %d glyphs, size: says %d" % [token.length(), room.size_tiles.x])
				else:
					room.grid_rows.append(token)   # right width, wrong glyph: still a row
				_check_glyphs(room, i + 1, token, future_glyphs)
				continue
			if _looks_like_comment(t):
				continue   # a comment between rows: kept for the hash, not a row
			in_grid = false  # grid block ended; fall through and read this line normally

		if t.begins_with("#"):
			continue

		if t.begins_with("@"):
			var parts := _tokens(t)
			if parts.size() >= 3:
				room.room_id = parts[2]
			else:
				_err(room, i + 1, "room.room_header", "'@ room NNN' needs a room number")
			continue

		if t.contains(":"):
			if _parse_key_line(room, i + 1, t):
				in_grid = true
			continue

		_parse_entity_line(room, i + 1, t)


func _parse_key_line(room: Room, line_no: int, t: String) -> bool:
	## Returns true when this line opened the `grid:` block.
	var colon := t.find(":")
	var key := t.substr(0, colon).strip_edges(true, true)
	var value := _strip_comment(t.substr(colon + 1)).strip_edges(true, true)

	match key:
		"name":
			room.name = value
		"size":
			_parse_size(room, line_no, value)
		"theme":
			room.theme = value
		"author":
			room.author = value
		"guid":
			room.guid = value
		"version":
			room.version = value
		"dlc":
			for d in value.split(",", false):
				var name := d.strip_edges(true, true)
				if name != "":
					room.dlc.append(name)
		"mode":
			# 20: cooperative rooms are deferred, so the key itself is not legal today.
			room.mode = value
			if value == "coop":
				_err(room, line_no, "room.mode_reserved",
					"mode: coop is reserved for cooperative rooms (20/23) and this build does not load them")
			else:
				_err(room, line_no, "room.unknown_key", "unknown key 'mode:' (only coop is reserved)")
		"dialog":
			room.dialog.append(value)
			if room.dialog.size() > 4:
				_warn(room, line_no, "room.dialog_long", "dialog: is capped at 4 lines (13)")
		"grid":
			if room.size_tiles.x <= 0:
				_err(room, line_no, "room.size_before_grid", "size: must precede grid:")
			return true
		"proof":
			pass   # handled by the block splitter
		_:
			_err(room, line_no, "room.unknown_key", "unknown key '%s:' in the room header" % key)
	return false


func _parse_size(room: Room, line_no: int, value: String) -> void:
	var parts := value.split("x", false)
	if parts.size() != 2:
		_err(room, line_no, "room.size_form", "size: must read like 'size: 9x9', got '%s'" % value)
		return
	var w := parts[0].strip_edges(true, true).to_int()
	var h := parts[1].strip_edges(true, true).to_int()
	if w < 1 or h < 1 or parts[0].strip_edges(true, true) != str(w) or parts[1].strip_edges(true, true) != str(h):
		_err(room, line_no, "room.size_form", "size: needs two positive integers, got '%s'" % value)
		return
	room.size_tiles = Vector2i(w, h)


func _parse_entity_line(room: Room, line_no: int, t: String) -> void:
	var tokens := _tokens(_strip_comment(t))
	if tokens.is_empty():
		return
	var kind := tokens[0]
	var status := KindTable.entity_status(kind)
	if status == "unknown":
		_err(room, line_no, "room.unknown_kind", "entity kind '%s' is not in the kind table" % kind)
		return
	if status == KindTable.STATUS_FUTURE:
		_warn(room, line_no, "kind.status_future",
			"entity '%s' parses as a future kind (M5/M6), not as an error" % kind)

	if tokens.size() < 2:
		_err(room, line_no, "room.entity_no_coords", "'%s' needs sub-tile coords 'x,y'" % kind)
		return

	# 13: the pair names the top-left sub-tile of the body's 2x2 footprint.
	# 15 row 4: that top-left may never exceed (2W-2, 2H-2).
	var pair := _parse_pair(tokens[1])
	if pair.size() != 2:
		_err(room, line_no, "room.entity_coords", "'%s' needs sub-tile coords 'x,y', got '%s'" % [kind, tokens[1]])
		return
	var x: int = pair[0]
	var y: int = pair[1]
	if x < 0 or y < 0 or x > 2 * room.size_tiles.x - 2 or y > 2 * room.size_tiles.y - 2:
		_err(room, line_no, "room.footprint_out_of_range",
			"%s top-left (%d,%d) exceeds 2W-2,2H-2 = (%d,%d)" % [kind, x, y,
				2 * room.size_tiles.x - 2, 2 * room.size_tiles.y - 2])

	var params := {}
	for p in range(2, tokens.size()):
		var kv := tokens[p]
		if not kv.contains("="):
			_err(room, line_no, "room.entity_param", "parameter '%s' is not key=value" % kv)
			continue
		var eq := kv.find("=")
		var pkey := kv.substr(0, eq)
		var pval := kv.substr(eq + 1)
		if not KindTable.entity_params(kind).has(pkey):
			_err(room, line_no, "room.unknown_param", "'%s' takes no parameter '%s'" % [kind, pkey])
			continue
		if params.has(pkey):
			_err(room, line_no, "room.duplicate_param", "'%s' sets '%s' twice" % [kind, pkey])
			continue
		if DIR_PARAMS.has(pkey):
			if not DIRS.has(pval):
				_err(room, line_no, "room.bad_dir", "dir must be one of N E S W, got '%s'" % pval)
		elif INT_PARAMS.has(pkey):
			if not _is_int(pval):
				_err(room, line_no, "room.bad_int", "%s must be an integer, got '%s'" % [pkey, pval])
		elif pkey == "kind" and kind == "crate":
			if not KindTable.CRATE_KINDS.has(pval):
				_err(room, line_no, "room.bad_crate_kind", "crate kind must be crate/barrel/ice/spiked, got '%s'" % pval)
		params[pkey] = pval

	if authoring:
		_check_placement(room, line_no, kind, x, y, params)

	if kind == "hero" or kind == "door":
		for e in room.entities:
			if e["kind"] == kind:
				_err(room, line_no, "room.duplicate_body", "a room has exactly one '%s' (15)" % kind)
				break

	room.entities.append({"kind": kind, "x": x, "y": y, "params": params, "line": line_no})


func _check_placement(room: Room, line_no: int, kind: String, x: int, y: int, params: Dictionary) -> void:
	## The 6/13 creation contract, read through `Placement`. The hero is exempt (4.1 lets the
	## body a room is built around stand on a half-tile); everything else, including the
	## authored points a kind steers between, must land on an even sub-tile.
	if kind == "door":
		var dir := String(params.get("dir", ""))
		if not Placement.door_is_in_north_wall(Vector2i(x, y), dir):
			_err(room, line_no, "room.door_not_north",
				"an authored door sits in the north wall facing N: got (%d,%d) dir=%s"
				% [x, y, dir if dir != "" else "N"])
		return
	if Placement.must_be_on_main_grid(kind) and not Placement.on_main_grid(Vector2i(x, y)):
		_err(room, line_no, "room.entity_off_grid",
			"%s must stand on the main grid: (%d,%d) is a sub-tile" % [kind, x, y])
	for pkey in ["a", "b"]:
		if params.has(pkey) and not Placement.pair_is_on_main_grid(String(params[pkey])):
			_err(room, line_no, "room.geometry_off_grid",
				"%s %s=%s must name a main-grid cell" % [kind, pkey, String(params[pkey])])
	if params.has("loop") and not Placement.loop_is_on_main_grid(String(params["loop"])):
		_err(room, line_no, "room.geometry_off_grid",
			"%s loop=%s must name main-grid waypoints" % [kind, String(params["loop"])])
	if kind == "spider" and params.has("depth") \
			and not Placement.amount_is_whole_tiles(int(String(params["depth"]))):
		_err(room, line_no, "room.depth_not_whole_tiles",
			"spider depth=%s is not a whole number of tiles" % String(params["depth"]))


func _check_glyphs(room: Room, line_no: int, row: String, seen: Dictionary) -> void:
	for i in row.length():
		var glyph := row.substr(i, 1)
		if not KindTable.is_known_terrain(glyph):
			_err(room, line_no, "room.unknown_glyph", "terrain glyph '%s' is not in the 13 table" % glyph)
		elif KindTable.terrain_status(glyph) == KindTable.STATUS_FUTURE:
			if not seen.has(glyph):
				seen[glyph] = true
				_warn(room, line_no, "glyph.status_future",
					"terrain glyph '%s' parses as future (M5/M6), not as an error" % glyph)


func _check_file_rules(room: Room) -> void:
	# 13.1: a file that cannot state its requirement is assumed to need the newest build.
	if room.version == "":
		_err(room, 0, "room.version_absent",
			"version: is absent - the load gate (13.1) treats a file with no stated minimum as needing the newest build")
	if room.size_tiles.x <= 0:
		_err(room, 0, "room.size_absent", "size: is missing or unparseable")
	if room.grid_rows.is_empty():
		_err(room, 0, "room.grid_missing", "no grid: block was found")
	elif room.grid_rows.size() != room.size_tiles.y and room.size_tiles.y > 0:
		_err(room, 0, "room.grid_row_count", "grid: has %d rows, size: says %d" % [room.grid_rows.size(), room.size_tiles.y])


func _parse_proof_block(room: Room) -> void:
	for raw in room.proof_lines:
		var t := raw.strip_edges(true, true)
		if t == "" or t == "proof:" or t.begins_with("#"):
			continue
		var colon := t.find(":")
		if colon < 0:
			continue
		var key := t.substr(0, colon).strip_edges(true, true)
		var value := _strip_comment(t.substr(colon + 1)).strip_edges(true, true)
		room.proof[key] = value


func _err(room: Room, line_no: int, code: String, text: String) -> void:
	var p := Problem.new()
	p.line = line_no
	p.severity = "error"
	p.code = code
	p.text = text
	room.errors.append(p)


func _warn(room: Room, line_no: int, code: String, text: String) -> void:
	var p := Problem.new()
	p.line = line_no
	p.severity = "warning"
	p.code = code
	p.text = text
	room.warnings.append(p)


# --- text helpers -----------------------------------------------------------

static func _normalise(text: String) -> Array[String]:
	## Newline style and trailing whitespace are the only two normalisations the
	## 14.7 hash allows, and the parser applies the same ones, so `parse(write(x))`
	## and `parse(x)` agree on the bytes the hash sees.
	var out: Array[String] = []
	for raw in text.split("\n"):
		out.append(_rtrim(raw.replace("\r", "")))
	while out.size() > 0 and out[out.size() - 1] == "":
		out.remove_at(out.size() - 1)
	return out


static func _tokens(s: String) -> Array[String]:
	var out: Array[String] = []
	var start := -1
	for i in s.length():
		var is_ws := _is_ws(s.substr(i, 1))
		if not is_ws and start < 0:
			start = i
		elif is_ws and start >= 0:
			out.append(s.substr(start, i - start))
			start = -1
	if start >= 0:
		out.append(s.substr(start))
	return out


static func _first_token(s: String) -> String:
	var tokens := _tokens(s)
	return tokens[0] if not tokens.is_empty() else ""


static func _is_grid_row(token: String, width: int) -> bool:
	## A row is exactly `width` characters, every one of them a table glyph. A wall
	## row (`#########`) is therefore a row, which is why this test runs *before* the
	## comment rule: a comment's first token is either not all glyphs (`# rows elided`)
	## or not the right width.
	if token.length() != width or width < 1:
		return false
	for i in token.length():
		if not KindTable.is_known_terrain(token.substr(i, 1)):
			return false
	return true


static func _looks_like_comment(t: String) -> bool:
	## A comment line opens with `# ` or is a bare `#`. A wall row (`###`) or a wall row
	## with a typo in it (`#x#`) never matches, which is what keeps the grid block
	## unambiguous: rows are contiguous glyph runs, comments always have the space.
	if t == "#":
		return true
	return t.begins_with("# ")


static func _strip_comment(s: String) -> String:
	## A trailing comment starts at `#` that follows whitespace (or opens the line);
	## `#` inside a value (`name: C# Cellar`) is kept.
	var cut := -1
	for i in s.length():
		if s.substr(i, 1) == "#":
			if i == 0 or _is_ws(s.substr(i - 1, 1)):
				cut = i
				break
	return s.substr(0, cut) if cut >= 0 else s


static func _rtrim(s: String) -> String:
	var end := s.length()
	while end > 0 and _is_ws(s.substr(end - 1, 1)):
		end -= 1
	return s.substr(0, end)


static func _is_ws(c: String) -> bool:
	return c == " " or c == "\t"


static func _parse_pair(s: String) -> Array:
	## "16,6" -> [16, 6]; anything else -> [] so the caller can report the line.
	var parts := s.split(",", false)
	if parts.size() != 2:
		return []
	var a := parts[0].strip_edges(true, true)
	var b := parts[1].strip_edges(true, true)
	if not _is_int(a) or not _is_int(b):
		return []
	return [a.to_int(), b.to_int()]


static func _is_int(s: String) -> bool:
	if s.is_empty():
		return false
	var start := 0
	if s.substr(0, 1) == "-" or s.substr(0, 1) == "+":
		start = 1
	if start >= s.length():
		return false
	for i in range(start, s.length()):
		if s.substr(i, 1) < "0" or s.substr(i, 1) > "9":
			return false
	return true
