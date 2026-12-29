extends McpTestSuite

## WP-2 gate (annex H.4): one shared kind table, ids unique, live/future flags correct
## (DESIGN 7.2 "one shared table feeds the palette, the parser and the validator",
## 23 item 11 "a client that meets a future kind parses it and warns, never drops it").


func suite_name() -> String:
	return "kind_table_unique"


func test_kind_table_unique() -> void:
	# Dictionary keys are unique by construction, so the real risk is the same id appearing
	# in both tables, or two glyphs meaning the same thing.
	var ids := {}
	for glyph in KindTable.TERRAIN:
		var tid: String = KindTable.TERRAIN[glyph]["id"]
		assert_false(ids.has(tid), "terrain id used twice: %s" % tid)
		ids[tid] = glyph
	for kind in KindTable.ENTITIES:
		assert_false(ids.has(kind), "id shared by terrain and entity kind: %s" % kind)
		ids[kind] = "kind"
	# Glyphs must be single characters, or the grid block cannot be parsed.
	for glyph in KindTable.TERRAIN:
		assert_eq(glyph.length(), 1, "terrain glyph must be one char: %s" % glyph)


func test_every_entity_row_declares_its_params() -> void:
	for kind in KindTable.ENTITIES:
		var params := KindTable.entity_params(kind)
		assert_true(params is Array, "%s must declare a params array" % kind)
	assert_eq(KindTable.entity_params("hero"), ["dir"])
	assert_eq(KindTable.entity_params("chompah"),
		["dir", "phase", "period", "recharge", "armed_after_key"])
	assert_eq(KindTable.entity_params("nope"), [])


func test_future_rows_parse_as_warnings_not_errors() -> void:
	# 23 item 11: the four canon-faithful terrain flags and the power-ups are authored
	# before the logic exists, so they carry a status, not a missing entry.
	for glyph in ["f", "s", ">", "c"]:
		assert_true(KindTable.is_known_terrain(glyph), "%s must be known" % glyph)
		assert_eq(KindTable.terrain_status(glyph), KindTable.STATUS_FUTURE,
			"%s is future until M5/M6" % glyph)
	for id in ["shot", "egg", "warp"]:
		assert_true(KindTable.is_known_entity(id), "%s must be known" % id)
		assert_eq(KindTable.entity_status(id), KindTable.STATUS_FUTURE, "%s is future" % id)
	# 7.3 / 23 item 11: the deferred canon enemies arrive as future rows at M5/M6.
	for id in ["snakey", "skull", "alma", "rocky", "medusa", "don_medusa", "moby"]:
		assert_true(KindTable.is_known_entity(id), "%s must be known" % id)
		assert_eq(KindTable.entity_status(id), KindTable.STATUS_FUTURE, "%s is future" % id)
	for id in ["hero", "crate", "key", "door", "bee", "patrol", "chompah", "temp_key",
		"spider", "lobber", "frost", "water_row"]:
		assert_eq(KindTable.entity_status(id), KindTable.STATUS_LIVE, "%s is live now" % id)


func test_crate_subkinds_are_the_documented_four() -> void:
	for sub in ["crate", "barrel", "ice", "spiked"]:
		assert_true(KindTable.CRATE_KINDS.has(sub), "missing crate kind: %s" % sub)
	assert_false(KindTable.CRATE_KINDS.has("fridge"), "unknown sub-kind must not be accepted")
