extends McpTestSuite

## WP-6 gate (DESIGN 9 + 16.2): a reset is a fresh `Logic` seeded by the same file - not a
## mutation of the old one, and not an undo store (5.4). Everything the simulation did inside
## the room disappears: hero cell and facing, crate kind, enemy phase, inventory, and the
## `i` painted onto floor by a `frost` shot, because terrain comes back from the `grid:` rows
## (13: frost-painted ice is simulation state, not terrain data). The attempt counter and the
## room's identity live beside the room, so they survive.

const ROOM := [
	"@ room 012",
	"author: Theo",
	"version: 1.0.0",
	"name: Frost Cellar",
	"size: 5x5",
	"theme: ice",
	"grid:",
	".....",
	".....",
	".....",
	".....",
	".....",
	"hero  2,6 dir=S",
	"key   4,4",
	"door  8,6 dir=E",
	"crate 4,8",
	"chompah 6,2 dir=N period=14 recharge=7",
]

func suite_name() -> String:
	return "reset_purity"

func _seed_room() -> RoomParser.Room:
	return RoomParser.new().parse_text("\n".join(ROOM) + "\n")   # RefCounted: freed automatically

func _live(l: Logic) -> Logic:
	track(l)               # Logic is a Node - untracked instances leak at exit
	return l

func test_reset_purity() -> void:
	var room := _seed_room()
	assert_true(room.errors.is_empty(),
		"the seed file must parse clean: %s" % [room.error_codes()])
	var f := RoomFactory.new()
	var a := _live(f.seed(room))
	var clean := a.pack_state()
	var clean_digest := a.state_digest()
	a.hero.subtile = Vector2i(6, 8)
	a.hero.dir = SimEnums.DIR.W
	a.hero.state = SimEnums.HERO_STATE.DEAD
	a.hero.has_key = true
	a.hero.inventory.append("pogo")
	a.key.taken = true
	a.crates[0].subtile = Vector2i(6, 6)
	a.crates[0].kind = "ice"
	a.enemies[0].phase = 9
	a.terrain[3 * a.width_tiles + 2] = "i".unicode_at(0)   # a frost shot turned floor to ice
	assert_ne(a.state_digest(), clean_digest, "the room really was dirtied")
	var b := _live(f.reset())
	assert_eq(b.pack_state(), clean,
		"a reset is byte-identical to a fresh load of the same file (16.2 determinism)")
	assert_eq(a.terrain[3 * a.width_tiles + 2], "i".unicode_at(0),
		"the old Logic kept its dirt: nothing was rolled back inside it")
	assert_eq(b.tile_at(2, 3), ".", "the frost painting is gone, because terrain re-reads grid:")
	assert_eq(b.hero.subtile, Vector2i(2, 6), "authored hero cell")
	assert_eq(b.hero.dir, SimEnums.DIR.S, "authored facing")
	assert_eq(b.hero.state, SimEnums.HERO_STATE.IDLE, "state IDLE, not DEAD")
	assert_false(b.hero.has_key, "inventory cleared")
	assert_eq(b.hero.inventory.size(), 0, "one-use tools are gone too")
	assert_false(b.key.taken, "the key is back on the floor")
	assert_eq(b.key.subtile, Vector2i(4, 4), "authored key cell")
	assert_eq(b.door.subtile, Vector2i(8, 6), "authored door cell")
	assert_eq(b.door.dir, SimEnums.DIR.E, "authored door facing")
	assert_eq(b.crates[0].kind, "crate", "crate back at its authored kind")
	assert_eq(b.crates[0].subtile, Vector2i(4, 8), "authored crate cell")
	assert_eq(b.enemies[0].phase, 0, "authored phase, not the phase it died in")
	assert_eq(b.enemies[0].period, 14, "authored period survives")
	assert_eq(b.tick_count, 0, "the room clock restarts")
	assert_eq(b.moves_used, 0, "so does the move tally")
	assert_false(b.room_complete_now, "and ROOM_COMPLETE can arm again")

func test_attempts_live_outside_the_room() -> void:
	var room := _seed_room()
	var f := RoomFactory.new()
	var l := _live(f.seed(room))
	assert_eq(f.attempts, 0, "a first attempt has not failed yet")
	var first_digest := l.state_digest()
	l = _live(f.reset())
	assert_eq(f.attempts, 1, "the Uh-oh counter rides the reset (9)")
	assert_eq(l.state_digest(), first_digest, "and the room is the same room it loaded")
	l = _live(f.reset())
	l = _live(f.reset())
	assert_eq(f.attempts, 3, "three failures")
	assert_true(f.offer_reveal(), "after 3 failures the reveal is offered, never forced (9)")
	var again := _live(RoomFactory.build(room))
	assert_eq(again.pack_state(), l.pack_state(), "build() is pure: same Room, same bytes")
	assert_eq(room.entities.size(), 5, "and a build never mutates the parser's Room")
