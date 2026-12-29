extends McpTestSuite

## WP-3 freeze (DESIGN 14.7 + its tail): the hash normalisation rules. Normalising anything
## else - leading indent, blank lines, comment text, entity order, key casing - would
## let a proof survive an edit, and the same bytes pin an accepted record (16.4), so both
## would drift at the same moment. These tests are the contract: they are *frozen*, and
## changing them means re-proving every pack.

## A small room is enough; only the line bytes matter.
const ROOM := [
	"@ room 007",
	"version: 1.0.0",
	"name: Berry Cellar",
	"size: 3x3",
	"theme: grass",
	"grid:",
	"###",
	"#.#",
	"###",
	"hero    2,2 dir=N",
	"door    4,2 dir=E",
	"proof:",
	"  hash:   sha256:aaaa",
	"  solver: 1.3.0",
]

func suite_name() -> String:
	return "room_hash_sensitivity"

func test_hash_is_hex_sha256() -> void:
	var h := RoomHash.hash_text(_t(ROOM))
	assert_eq(h.length(), 64, "SHA-256 hex digest is 64 chars")
	assert_eq(h, h.to_lower(), "lowercase, so two writers agree byte for byte")

func test_hash_line_carries_the_scheme_prefix() -> void:
	var line := RoomHash.hash_line(_t(ROOM))
	assert_true(line.begins_with("sha256:"), "13 sample writes `hash: sha256:...`")

func test_proof_block_is_excluded_from_the_hash() -> void:
	# A block cannot contain its own hash, so the proof never takes part in it.
	var a := _t(ROOM)
	var b := _t(ROOM + ["  min_moves: 999"])
	assert_eq(RoomHash.hash_text(a), RoomHash.hash_text(b), "proof keys are outside the hash")
	var c := _t(ROOM.slice(0, ROOM.size()).slice(0, 11) + ["proof:", "  solver: 9.9.9"])
	assert_eq(RoomHash.hash_text(a), RoomHash.hash_text(c), "any proof content hashes the same")

func test_normalised_lines_stop_at_the_proof_marker() -> void:
	var lines := RoomHash.normalised_lines(_t(ROOM))
	assert_eq(lines.size(), 11, "11 authored lines, proof: and below excluded")
	for line in lines:
		assert_false(line.strip_edges(true, true) == "proof:", "the marker itself is out")

func test_comment_only_edit_moves_the_hash() -> void:
	# 14.7: "moving one `#` in a comment" invalidates the proof.
	var edited := []
	edited.append_array(ROOM)
	edited[9] = "hero    2,2 dir=N   # hero starts north"
	assert_ne(RoomHash.hash_text(_t(ROOM)), RoomHash.hash_text(_t(edited)), "comments are hashed")

func test_renaming_the_room_moves_the_hash() -> void:
	var edited := []
	edited.append_array(ROOM)
	edited[2] = "name: Berry Vault"
	assert_ne(RoomHash.hash_text(_t(ROOM)), RoomHash.hash_text(_t(edited)), "name: is hashed")

func test_reordering_two_entity_lines_moves_the_hash() -> void:
	var swapped := [
		"@ room 007",
		"version: 1.0.0",
		"name: Berry Cellar",
		"size: 3x3",
		"theme: grass",
		"grid:",
		"###",
		"#.#",
		"###",
		"door    4,2 dir=E",
		"hero    2,2 dir=N",
		"proof:",
		"  hash:   sha256:aaaa",
		"  solver: 1.3.0",
	]
	assert_ne(RoomHash.hash_text(_t(ROOM)), RoomHash.hash_text(_t(swapped)), "file order is hashed")

func test_trailing_whitespace_does_not_move_the_hash() -> void:
	var padded := []
	for line in ROOM:
		padded.append(line + "   ")
	assert_eq(RoomHash.hash_text(_t(ROOM)), RoomHash.hash_text("\n".join(padded) + "\n"),
		"trailing whitespace is the first normalisation")

func test_leading_indent_does_move_the_hash() -> void:
	# The normalisation list is exactly two rules; indent is not one of them, so an
	# editor that re-indents a room is an edit and must re-prove it.
	var indented := []
	for line in ROOM:
		indented.append(" " + line)
	assert_ne(RoomHash.hash_text(_t(ROOM)), RoomHash.hash_text("\n".join(indented) + "\n"),
		"only trailing whitespace and newline style are normalised")

func test_crlf_and_final_newline_style_do_not_move_the_hash() -> void:
	var crlf := _t(ROOM).replace("\n", "\r\n")
	assert_eq(RoomHash.hash_text(_t(ROOM)), RoomHash.hash_text(crlf), "newline style is normalised")
	assert_eq(RoomHash.hash_text(_t(ROOM)), RoomHash.hash_text(_t(ROOM) + "\n\n\n"),
		"a run of final newlines is not part of the hashed bytes")

func test_blank_line_count_is_hashed() -> void:
	var with_blank := []
	with_blank.append_array(ROOM.slice(0, 9))
	with_blank.append("")
	with_blank.append_array(ROOM.slice(9, ROOM.size()))
	assert_ne(RoomHash.hash_text(_t(ROOM)), RoomHash.hash_text(_t(with_blank)),
		"interior blank lines are hashed, only trailing ones are trimmed")

func test_hash_matches_the_parser_view_of_the_file() -> void:
	# The parser applies the same two normalisations, so a hash taken over its stored
	# lines agrees with a hash taken over the text - which is what the writer leans on.
	var room := RoomParser.new().parse_text(_t(ROOM))
	assert_eq(RoomHash.of_lines(room.source_lines), RoomHash.hash_text(_t(ROOM)),
		"parser source_lines and hash_text agree")

func _t(lines: Array) -> String:
	return "\n".join(lines) + "\n"
