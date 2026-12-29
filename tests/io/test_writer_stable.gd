extends McpTestSuite

## WP-3 gate (PLAN H.3): the two byte-stability laws of the pack store.
##   parse(write(parse(x))) == parse(x)      - in hash terms, since `hash:` is re-minted
##   write(parse(write(x)))  == write(x)     - byte for byte, the store's dedup path
## A room file is a *diff-friendly text artifact* (annex C, 16.4 accepted records): if a
## save reflowed it, every pack upgrade would look like an edit and re-prove itself.

const ROOM := [
	"@ room 007",
	"author: Theo",
	"version: 1.0.0",
	"name: Berry Cellar",
	"size: 3x3",
	"theme: grass",
	"grid:",
	"###                     # the frame",
	"#.#",
	"###",
	"# entities below, top-left sub-tile first",
	"hero    2,2 dir=N",
	"door    4,2 dir=E",
	"proof:",
	"  hash:   sha256:aaaa",
	"  solver: 1.3.0",
	"  min_moves: 6",
	"  min_ticks: 21",
	"  twitch: false",
	"  solution: rec/meadow_world1_007.proof.stream",
]

func suite_name() -> String:
	return "writer_stable"

func _parse(text: String) -> RoomParser.Room:
	return RoomParser.new().parse_text(text)

func test_law_one_parse_write_parse_agrees() -> void:
	var once := _parse(_t(ROOM))
	var written := RoomWriter.write_text(once)
	var twice := _parse(written)
	assert_eq(RoomHash.hash_text(_t(ROOM)), RoomHash.hash_text(written),
		"a save must not move the hash of an untouched room")
	assert_eq(RoomHash.hash_text(written), RoomHash.hash_text(RoomWriter.write_text(twice)),
		"hash terms: parse(write(parse(x))) == parse(x)")
	assert_eq(twice.entities.size(), once.entities.size(), "same entities after a round trip")
	assert_eq(twice.grid_rows, once.grid_rows, "same grid rows")

func test_law_two_write_parse_write_is_byte_identical() -> void:
	var first := RoomWriter.write_text(_parse(_t(ROOM)))
	var second := RoomWriter.write_text(_parse(first))
	assert_eq(first, second, "write(parse(write(x))) == write(x)")

func test_comments_survive_a_save() -> void:
	var written := RoomWriter.write_text(_parse(_t(ROOM)))
	assert_true(written.contains("# the frame"), "grid comment reproduced")
	assert_true(written.contains("# entities below, top-left sub-tile first"),
		"standalone comment reproduced")

func test_trailing_whitespace_is_normalised_once_and_stays() -> void:
	# The first save trims; the second has nothing to trim, so the laws can hold.
	var sloppy := []
	for line in ROOM:
		sloppy.append(line + "\t")
	var first := RoomWriter.write_text(_parse("\n".join(sloppy) + "\n"))
	assert_false(first.contains("\t\n"), "trailing tabs trimmed")
	assert_eq(first, RoomWriter.write_text(_parse(first)), "stable from the first save on")

func test_proof_block_is_rewritten_in_the_canonical_order() -> void:
	var room := _parse(_t(ROOM))
	var lines := RoomWriter.write_lines(room)
	var proof_at := -1
	for i in lines.size():
		if lines[i] == "proof:":
			proof_at = i
	assert_gt(proof_at, -1, "proof block present")
	assert_eq(lines[proof_at + 1], "  hash: sha256:aaaa", "canonical `  hash: <value>` line")
	assert_true(lines[proof_at + 2].begins_with("  solver: 1.3.0"), "solver next")
	var tail := lines.slice(proof_at, lines.size())
	assert_true(tail.has("  solution: rec/meadow_world1_007.proof.stream"), "solution last of the known keys")

func test_writer_never_mints_a_hash() -> void:
	# 14.7: an edit *drops* the proof. Silently writing a fresh digest would hide an
	# unproven room behind a plausible one, so that job belongs to tools/prove_all.gd.
	var room := _parse(_t(ROOM))
	var written := RoomWriter.write_text(room)
	var real := RoomHash.hash_text(_t(ROOM))
	assert_ne(room.proof["hash"], "sha256:" + real, "the authored digest is carried, not recomputed")
	assert_true(written.contains("  hash: sha256:aaaa"), "the authored digest text is preserved")

func test_a_room_without_a_proof_stays_without_one() -> void:
	var body := []
	body.append_array(ROOM.slice(0, 13))
	var room := _parse("\n".join(body) + "\n")
	assert_false(room.has_proof(), "no proof in the file")
	assert_eq(room.errors.size(), 0, "legal to edit (14.7: only shipping needs a proof)")
	var written := RoomWriter.write_text(room)
	assert_false(written.contains("proof:"), "the writer does not add one")
	assert_true(RoomParser.new().parse_text(written).errors.is_empty(), "still parses clean")

func test_proof_keys_the_writer_does_not_know_are_kept() -> void:
	var room := _parse(_t(ROOM + ["  future_key: 7"]))
	var written := RoomWriter.write_text(room)
	assert_true(written.contains("  future_key: 7"),
		"a newer proof key must not be silently dropped by an older writer")

func _t(lines: Array) -> String:
	return "\n".join(lines) + "\n"
