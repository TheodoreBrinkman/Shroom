extends McpTestSuite

## WP-7 creation contract (DESIGN 6 / 13, read through `src/logic/placement.gd`): while a
## room is being authored, bodies stand on the main tile grid and the doorway sits in the
## north wall, so half-tile accuracy is never needed to *make* a room. The rules bite where
## authored text becomes bodies, and only in authoring mode: a room written before the rule
## existed still loads, which is what keeps the WP-3 goldens (`door 16,6 dir=W`) playable.


func suite_name() -> String:
	return "placement_rules"


const HEAD := [
	"@ room 020",
	"version: 1.0.0",
	"name: Grid Contract",
	"size: 5x5",
	"theme: grass",
	"grid:",
	"#####",
	"#...#",
	"#...#",
	"#...#",
	"#####",
	"hero  2,6 dir=N",
]

# A north-wall door at the tile the hero can reach: y=0, even sub-tile, facing N.
const DOOR_NORTH := "door  4,0 dir=N"

# The same room as an older file: door in the east wall, facing E.
const DOOR_EAST := "door  8,4 dir=E"


func _parse(lines: Array, is_authoring := true) -> RoomParser.Room:
	var parser := RoomParser.new()
	parser.authoring = is_authoring
	return parser.parse_text("\n".join(lines) + "\n")


# --- the rules themselves -----------------------------------------------------

func test_main_grid_is_the_even_subtile_lattice() -> void:
	assert_true(Placement.on_main_grid(Vector2i(4, 0)), "4,0 is a tile corner")
	assert_false(Placement.on_main_grid(Vector2i(3, 4)), "3,4 is a half-tile")
	assert_true(Placement.must_be_on_main_grid("patrol"), "every kind but the hero obeys it")
	assert_false(Placement.must_be_on_main_grid("hero"), "4.1: the spawn may stand on a half-tile")


func test_north_wall_is_the_only_door_place() -> void:
	assert_true(Placement.door_is_in_north_wall(Vector2i(4, 0), "N"), "authored shape")
	assert_true(Placement.door_is_in_north_wall(Vector2i(4, 0), ""), "an absent dir reads as N")
	assert_false(Placement.door_is_in_north_wall(Vector2i(4, 0), "E"), "facing out of the side wall")
	assert_false(Placement.door_is_in_north_wall(Vector2i(8, 4), "E"), "the east wall is not authorable")
	assert_false(Placement.door_is_in_north_wall(Vector2i(3, 0), "N"), "a half-tile door")


func test_authored_geometry_follows_the_same_grid() -> void:
	assert_true(Placement.pair_is_on_main_grid("16,20"), "a patrol segment end")
	assert_false(Placement.pair_is_on_main_grid("16,21"), "one half-tile off")
	assert_false(Placement.pair_is_on_main_grid("junk"), "malformed text is the caller's rule, not false-clean")
	assert_true(Placement.loop_is_on_main_grid("4,2;6,2;6,4"), "a bee loop")
	assert_false(Placement.loop_is_on_main_grid("4,2;7,2;6,4"), "one waypoint on a half-tile")
	assert_false(Placement.loop_is_on_main_grid(""), "an empty loop is not a loop")
	assert_true(Placement.amount_is_whole_tiles(-4), "a spider's reach, counted in sub-tiles")
	assert_false(Placement.amount_is_whole_tiles(7), "7 sub-tiles is 3.5 tiles")


# --- the parser enforcing them ------------------------------------------------

func test_north_wall_door_is_clean_when_authoring() -> void:
	var room := _parse(HEAD + [DOOR_NORTH])
	assert_eq(room.errors.size(), 0, "the authored shape must not error: %s" % str(room.error_codes()))


func test_half_tile_body_is_refused_when_authoring() -> void:
	var room := _parse(HEAD + [DOOR_NORTH, "patrol 5,4 a=4,4 b=8,4"])
	assert_true(room.error_codes().has("room.entity_off_grid"), "5,4 is a half-tile patrol")


func test_hero_is_exempt_from_the_grid_rule() -> void:
	var lines: Array = HEAD.duplicate()
	var at := lines.find("hero  2,6 dir=N")
	if at >= 0:
		lines[at] = "hero  3,7 dir=N"   # move the spawn, do not add a second body
	var room := _parse(lines + [DOOR_NORTH])
	assert_false(room.error_codes().has("room.entity_off_grid"), "4.1: the spawn may stand on a half-tile")
	assert_eq(room.errors.size(), 0, "and nothing else about that file is wrong: %s" % str(room.error_codes()))


func test_off_north_wall_door_is_refused_when_authoring() -> void:
	var room := _parse(HEAD + [DOOR_EAST])
	assert_true(room.error_codes().has("room.door_not_north"), "6/13: one opening, in the top wall")


func test_off_grid_authored_geometry_is_refused() -> void:
	var room := _parse(HEAD + [DOOR_NORTH, "patrol 4,2 a=4,3 b=8,4"])
	assert_true(room.error_codes().has("room.geometry_off_grid"), "a segment end on a half-tile")
	var bee := _parse(HEAD + [DOOR_NORTH, "bee 4,2 dir=N loop=4,2;5,2"])
	assert_true(bee.error_codes().has("room.geometry_off_grid"), "a loop waypoint on a half-tile")


func test_spider_depth_must_be_whole_tiles() -> void:
	var odd := _parse(HEAD + [DOOR_NORTH, "spider 4,2 depth=7"])
	assert_true(odd.error_codes().has("room.depth_not_whole_tiles"), "7 sub-tiles is not whole tiles")
	var even := _parse(HEAD + [DOOR_NORTH, "spider 4,2 depth=4 hold=20"])
	assert_eq(even.errors.size(), 0, "the authored shape must not error: %s" % str(even.error_codes()))


func test_load_mode_still_accepts_an_older_room() -> void:
	## The freeze that keeps WP-3 true: reading a pre-contract file must not judge it.
	var room := _parse(HEAD + [DOOR_EAST, "crate 6,4"], false)
	assert_eq(room.errors.size(), 0, "an old file keeps playing: %s" % str(room.error_codes()))
	assert_eq(room.entities.size(), 3, "hero/door/crate all still load")
