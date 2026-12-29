extends McpTestSuite

## WP-3 gate (annex H.4 row "12 goldens"): the room-file grammar of DESIGN 13 read
## line by line. Each golden is a whole file, because the grammar is positional:
## `size:` must precede `grid:`, the grid block ends where an entity line begins, and
## the `proof:` block is excluded from the hash. 23 item 11 says a `future` glyph or
## kind must *warn*, never error, so an older client can still read a newer room.


func suite_name() -> String:
	return "parser_goldens"


# --- golden file texts ------------------------------------------------------

# G1: the L.4 reference room (packs/meadow/world1_007.shroom.txt), verbatim shape.
const G1 := [
	"@ room 007",
	"author: Theo",
	"guid: 4k2m7q9x3b5c6d8e0f1a2b3c4d5e6f7a",
	"version: 1.0.0",
	"name: Berry Cellar",
	"size: 9x9",
	"theme: grass",
	"grid:",
	".........               # row 1: 9 chars, terrain glyphs only",
	".........",
	"..~~.....",
	".........",
	".........",
	"#########",
	".........",
	".........",
	".........",
	"# entities: sub-tile top-left, then parameters",
	"hero    4,12 dir=N",
	"key     12,2",
	"door    16,6 dir=W",
	"crate   10,12",
	"crate   8,4 kind=barrel",
	"chompah 10,2 dir=S period=14 recharge=7",
	"proof:",
	"  hash:   sha256:0f1a2b3c4d5e6f7a0f1a2b3c4d5e6f7a",
	"  solver: 1.3.0",
	"  min_moves: 34",
	"  min_ticks: 118",
	"  twitch: false",
	"  solution: rec/meadow_world1_007.proof.stream",
]

# G2: G1 with one comment reworded. Semantics identical, hash different.
const G2 := [
	"@ room 007",
	"author: Theo",
	"guid: 4k2m7q9x3b5c6d8e0f1a2b3c4d5e6f7a",
	"version: 1.0.0",
	"name: Berry Cellar",
	"size: 9x9",
	"theme: grass",
	"grid:",
	".........               # row 1: floor only",
	".........",
	"..~~.....",
	".........",
	".........",
	"#########",
	".........",
	".........",
	".........",
	"# entities: sub-tile top-left, then parameters",
	"hero    4,12 dir=N",
	"key     12,2",
	"door    16,6 dir=W",
	"crate   10,12",
	"crate   8,4 kind=barrel",
	"chompah 10,2 dir=S period=14 recharge=7",
	"proof:",
	"  hash:   sha256:0f1a2b3c4d5e6f7a0f1a2b3c4d5e6f7a",
	"  solver: 1.3.0",
	"  min_moves: 34",
	"  min_ticks: 118",
	"  twitch: false",
	"  solution: rec/meadow_world1_007.proof.stream",
]

# G3: the flush-with-the-frame boundary, 2W-2 and 2H-2 = 16 for a 9x9 room.
const G3 := [
	"@ room 008",
	"version: 1.0.0",
	"name: Edge Door",
	"size: 9x9",
	"theme: grass",
	"grid:",
	".........",
	"#########",
	".........",
	".........",
	".........",
	".........",
	".........",
	".........",
	".........",
	"hero    0,0 dir=N",
	"door    16,6 dir=W",
	"crate   16,16",
]

# G4: one glyph past the field: 17 > 2*9-2.
const G4 := [
	"@ room 008",
	"version: 1.0.0",
	"name: Edge Door",
	"size: 9x9",
	"theme: grass",
	"grid:",
	".........",
	"#########",
	".........",
	".........",
	".........",
	".........",
	".........",
	".........",
	".........",
	"door    17,6 dir=W",
]

# G5: an authored work-in-progress room: no proof block at all.
const G5 := [
	"@ room 009",
	"version: 1.0.0",
	"name: Unproven Cellar",
	"size: 3x3",
	"theme: grass",
	"grid:",
	"###",
	"#.#",
	"###",
	"hero    2,2 dir=N",
	"door    4,2 dir=E",
]

# G6: the 23 item 11 glyphs, legal in the table but unimplemented until M5/M6.
const G6 := [
	"@ room 010",
	"version: 1.2.0",
	"name: Flower Bed",
	"size: 4x3",
	"theme: garden",
	"grid:",
	".fs>",
	"c>is",
	"#..#",
	"hero    2,2 dir=N",
	"door    6,4 dir=E",
]

# G7: a glyph that is in no table.
const G7 := [
	"@ room 011",
	"version: 1.0.0",
	"name: Typo",
	"size: 3x3",
	"theme: grass",
	"grid:",
	"###",
	"#x#",
	"###",
	"hero    2,2 dir=N",
	"door    4,2 dir=E",
]

# G8: an entity kind that is not in the kind table, and a stray parameter.
const G8 := [
	"@ room 012",
	"version: 1.0.0",
	"name: Penguin Room",
	"size: 3x3",
	"theme: grass",
	"grid:",
	"###",
	"#.#",
	"###",
	"penguin 2,2 flap=1",
	"hero    2,2 dir=N flap=1",
	"door    4,2 dir=E",
]

# G9/G10: `mode:` is reserved by 20 and refused by this build either way.
const G9 := [
	"@ room 013",
	"version: 1.0.0",
	"mode: coop",
	"name: Two Heroes",
	"size: 3x3",
	"theme: grass",
	"grid:",
	"###",
	"#.#",
	"###",
	"hero    2,2 dir=N",
	"door    4,2 dir=E",
]

const G10 := [
	"@ room 014",
	"version: 1.0.0",
	"mode: duel",
	"name: Two Heroes",
	"size: 3x3",
	"theme: grass",
	"grid:",
	"###",
	"#.#",
	"###",
	"hero    2,2 dir=N",
	"door    4,2 dir=E",
]

# G11: 13.1 load gate - a file that cannot state its requirement is assumed to need
# the newest build, so an absent `version:` is an error, not a default.
const G11 := [
	"@ room 015",
	"name: Ancient File",
	"size: 3x3",
	"theme: grass",
	"grid:",
	"###",
	"#.#",
	"###",
	"hero    2,2 dir=N",
	"door    4,2 dir=E",
]

# G12: a torn grid - one row 8 glyphs, and only 8 rows for size: 9x9.
const G12 := [
	"@ room 016",
	"version: 1.0.0",
	"name: Torn Grid",
	"size: 9x9",
	"theme: grass",
	"grid:",
	"........",
	".........",
	".........",
	".........",
	".........",
	".........",
	".........",
	".........",
	"hero    4,4 dir=N",
	"door    16,6 dir=W",
]


func _parse(lines: Array) -> RoomParser.Room:
	## Every golden is a *file*: the writer's convention is one final LF, and the hash
	## ignores it, so both are tested the same way.
	var parser := RoomParser.new()
	return parser.parse_text("\n".join(lines) + "\n")


func test_g1_canonical_room_is_clean() -> void:
	var room := _parse(G1)
	assert_eq(room.errors.size(), 0, "canonical room must not error: %s" % str(room.error_codes()))
	assert_eq(room.warnings.size(), 0, "canonical room must not warn: %s" % str(room.warning_codes()))
	assert_eq(room.room_id, "007", "the `@ room NNN` line is kept for display/back-compat")
	assert_eq(room.guid, "4k2m7q9x3b5c6d8e0f1a2b3c4d5e6f7a", "guid survives the parse (annex C)")
	assert_eq(room.name, "Berry Cellar", "name: read")
	assert_eq(room.size_tiles, Vector2i(9, 9), "size: WxH read")
	assert_eq(room.theme, "grass", "theme: read")
	assert_eq(room.version, "1.0.0", "version: load gate read")
	assert_eq(room.grid_rows.size(), 9, "grid: block must hold H rows")

func test_g1_entities_carry_coords_and_params() -> void:
	var room := _parse(G1)
	assert_eq(room.entities.size(), 6, "hero/key/door/2 crates/chompah")
	var hero: Dictionary = room.entities[0]
	assert_eq(hero["kind"], "hero")
	assert_eq(hero["x"], 4)
	assert_eq(hero["y"], 12)
	assert_has_key(hero["params"], "dir", "hero dir= is a parameter")
	var door: Dictionary = room.entities[2]
	assert_eq(door["x"], 16, "door sits flush with the right frame")
	var barrel: Dictionary = room.entities[4]
	assert_eq(barrel["params"]["kind"], "barrel", "crate sub-kind survives")
	var chompah: Dictionary = room.entities[5]
	assert_eq(chompah["params"]["period"], "14", "int params are kept as authored text")

func test_g1_proof_block_is_read_but_excluded_from_source_lines() -> void:
	var room := _parse(G1)
	assert_true(room.has_proof(), "this golden ships a proof")
	assert_has_key(room.proof, "solver", "proof keys are read")
	assert_eq(room.proof["solver"], "1.3.0", "value normalised")
	assert_has_key(room.proof, "solution", "the replayable stream is named (14.6)")
	for line in room.source_lines:
		assert_false(line.strip_edges(true, true) == "proof:", "source_lines stop at proof:")

func test_g2_comment_only_edit_is_clean_and_semantically_identical() -> void:
	var a := _parse(G1)
	var b := _parse(G2)
	assert_eq(b.errors.size(), 0, "a comment rewording must not error")
	assert_eq(a.grid_rows, b.grid_rows, "grid rows identical")
	assert_eq(a.entities.size(), b.entities.size(), "same entities")
	assert_ne(RoomHash.hash_text(_text(G1)), RoomHash.hash_text(_text(G2)), "14.7: a comment rewording still moves the hash")

func test_g3_boundary_entities_are_accepted() -> void:
	var room := _parse(G3)
	assert_eq(room.errors.size(), 0, "2W-2,2H-2 = 16,16 is inside the field: %s" % str(room.error_codes()))
	assert_eq(room.entities.size(), 3, "hero/door/crate at the edges")

func test_g4_entity_past_the_field_is_an_error() -> void:
	var room := _parse(G4)
	assert_eq(room.errors.size(), 1, "one out-of-range entity line")
	assert_eq(room.errors[0].code, "room.footprint_out_of_range", "15: top-left must not exceed 2W-2,2H-2")

func test_g5_missing_proof_parses_and_reports_absent() -> void:
	var room := _parse(G5)
	assert_false(room.has_proof(), "no proof block in the file")
	assert_eq(room.errors.size(), 0, "legal to edit; only shipping needs a proof (14.7)")

func test_g6_future_glyphs_warn_instead_of_erroring() -> void:
	var room := _parse(G6)
	assert_eq(room.errors.size(), 0, "23 item 11: a future glyph must parse: %s" % str(room.error_codes()))
	assert_gt(room.warnings.size(), 0, "and must warn")
	for w in room.warnings:
		assert_eq(w.code, "glyph.status_future", "one deduped warning per glyph")

func test_g7_glyph_absent_from_the_table_is_an_error() -> void:
	var room := _parse(G7)
	assert_eq(room.errors.size(), 1, "'x' is in no table")
	assert_eq(room.errors[0].code, "room.unknown_glyph", "unknown terrain glyph")

func test_g8_unknown_kind_and_unknown_param_are_errors() -> void:
	var room := _parse(G8)
	assert_true(room.error_codes().has("room.unknown_kind"), "penguin is not a body")
	assert_true(room.error_codes().has("room.unknown_param"), "hero takes no flap=")

func test_g9_mode_coop_is_refused_as_reserved() -> void:
	var room := _parse(G9)
	assert_true(room.error_codes().has("room.mode_reserved"), "20: coop is reserved, not loadable here")

func test_g10_mode_with_another_value_is_an_unknown_key() -> void:
	var room := _parse(G10)
	assert_true(room.error_codes().has("room.unknown_key"), "only coop is named as reserved")

func test_g11_absent_version_is_an_error() -> void:
	var room := _parse(G11)
	assert_true(room.error_codes().has("room.version_absent"), "13.1: no stated minimum = needs newest")

func test_g12_torn_grid_reports_width_and_count() -> void:
	var room := _parse(G12)
	assert_true(room.error_codes().has("room.grid_row_width"), "one row is 8 glyphs for a 9-wide room")
	assert_true(room.error_codes().has("room.grid_row_count"), "and only 8 rows were given")

func test_duplicate_hero_or_door_is_refused() -> void:
	var room := _parse(G5 + ["hero    4,4 dir=S"])
	assert_true(room.error_codes().has("room.duplicate_body"), "15: exactly one hero")

func test_dialog_lines_are_read_and_capped_at_four() -> void:
	var room := _parse(G5 + ["dialog: one", "dialog: two", "dialog: three", "dialog: four", "dialog: five"])
	assert_eq(room.errors.size(), 0, "dialog is presentation only")
	assert_true(room.warning_codes().has("room.dialog_long"), "13 caps dialog at 4 lines")

func _text(lines: Array) -> String:
	return "\n".join(lines) + "\n"
