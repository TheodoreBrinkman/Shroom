extends McpTestSuite

## WP-2 gate (annex H.4): the 2x2 footprint and the 0..2W-2 clamp (DESIGN 13, 15).
##
## Everything in this game stands on the fine grid: a 9x9 tile field is an 18x18 sub-tile
## field, and a body sits on four sub-tiles. 15 turns "runs past the frame" into a hard
## error, so the legal top-left range has to be exact.


func suite_name() -> String:
	return "footprint_range"


func _field(w: int, h: int) -> Occupancy:
	var occ := Occupancy.new()
	track(occ)
	occ.setup(w, h)
	return occ


func test_subtile_field_is_double() -> void:
	var occ := _field(9, 9)
	assert_eq(occ.subtile_w(), 18, "9 tiles -> 18 sub-tiles across")
	assert_eq(occ.subtile_h(), 18, "9 tiles -> 18 sub-tiles down")
	assert_eq(_field(19, 19).subtile_w(), 38, "the 19x19 ceiling still fits the 16-bit plan")


func test_footprint_range_is_zero_to_two_w_minus_two() -> void:
	var occ := _field(9, 9)
	var legal := 0
	var illegal := 0
	for y in occ.subtile_h():
		for x in occ.subtile_w():
			if occ.in_top_left_range(Vector2i(x, y)):
				legal += 1
			else:
				illegal += 1
	assert_eq(legal, 17 * 17, "17 x 17 legal top-lefts across and down")
	assert_eq(illegal, 18 * 18 - 17 * 17, "the last row and column are all illegal")


func test_max_top_left_is_two_w_minus_two() -> void:
	var occ := _field(9, 9)
	assert_eq(occ.max_top_left(), Vector2i(16, 16), "2W-2, 2H-2 for a 9x9 field")
	# PLAN 13 sample: `door 16,6` is legal and flush with the right frame.
	assert_true(occ.in_top_left_range(Vector2i(16, 6)), "the doc sample must be legal")
	assert_false(occ.in_top_left_range(Vector2i(17, 6)), "17 is one past the legal top-left")
	assert_false(occ.in_top_left_range(Vector2i(16, 17)), "same on the other axis")


func test_footprint_covers_four_sub_tiles() -> void:
	var occ := _field(9, 9)
	var cells := occ.footprint(Vector2i(4, 12))
	assert_eq(cells.size(), 4, "a body covers exactly four sub-tiles")
	assert_true(cells.has(Vector2i(4, 12)), "top-left itself")
	assert_true(cells.has(Vector2i(5, 13)), "and the diagonally opposite one")


func test_footprint_at_edge_is_in_field_but_past_edge() -> void:
	var occ := _field(9, 9)
	assert_true(occ.footprint_in_field(Vector2i(16, 16)), "flush against the frame is fine")
	assert_false(occ.footprint_in_field(Vector2i(17, 16)), "one step further hangs out")


func test_clamp_snaps_to_legal_range() -> void:
	var occ := _field(9, 9)
	assert_eq(occ.clamp_top_left(Vector2i(17, 16)), Vector2i(16, 16), "editor clamp: right edge")
	assert_eq(occ.clamp_top_left(Vector2i(-3, -1)), Vector2i(0, 0), "editor clamp: left edge")
	assert_eq(occ.clamp_top_left(Vector2i(7, 8)), Vector2i(7, 8), "inside stays put")
