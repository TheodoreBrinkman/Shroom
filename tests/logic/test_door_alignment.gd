extends McpTestSuite

## WP-6 gate (DESIGN 6): the goal pair and its two deliberately different contact rules.
##
## The key is taken by any overlap of the two 2x2 footprints - a half-tile graze is enough.
## The door is the mirror image: it opens only at exact coincidence (dx == 0, dy == 0), and
## a graze of the doorway is ordinary floor that must *not* end the room. Both bodies are
## tile-sized and neither is ever marked in occupancy: the key is walkable floor before and
## after it is taken, and the doorway is floor until the step that lands in it is refused.

func suite_name() -> String:
	return "door_alignment"

func _goal_room() -> Logic:
	var l := Logic.new()
	track(l)
	l.set_size(9, 9)
	l.room_id = "007"
	return l

func _motion(l: Logic) -> HeroMotion:
	var m := HeroMotion.new()
	m.setup(l)
	return m

func test_locked_door_blocks_then_graze_walks() -> void:
	var l := _goal_room()
	var cards: Array[Dictionary] = []
	l.room_complete.connect(func(info: Dictionary) -> void: cards.append(info))
	l.hero.subtile = Vector2i(14, 6)
	l.add_door(Vector2i(16, 6), SimEnums.DIR.W)
	var m := _motion(l)
	assert_true(m.step_legal(Vector2i(15, 6)),
		"a half-tile graze of the doorway is floor: blocking overlap would make the door unreachable forever")
	m.press(SimEnums.DIR.E)
	assert_true(m.tick(), "the graze step happens")
	assert_eq(l.hero.subtile, Vector2i(15, 6), "the hero now touches the doorway")
	assert_eq(cards.size(), 0, "and a graze never opens the room")
	assert_false(m.step_legal(Vector2i(16, 6)), "locked: the coincident cell is impassable")
	m.press(SimEnums.DIR.E)
	assert_false(m.tick(), "pressing into a locked door bumps")
	assert_eq(m.blocked_reason_now(), HeroMotion.BLOCK.DOOR,
		"the reason is the door, not the frame - the thud is the doorway")
	assert_eq(l.hero.subtile, Vector2i(15, 6), "the hero stays out of the doorway")
	assert_eq(l.moves_used, 1, "a bump is not a move")
	assert_eq(l.tick_count, 2, "every tick counts, bump included")

func test_aligned_step_with_key_completes_once() -> void:
	var l := _goal_room()
	var cards: Array[Dictionary] = []
	l.room_complete.connect(func(info: Dictionary) -> void: cards.append(info))
	l.hero.subtile = Vector2i(15, 6)
	l.add_door(Vector2i(16, 6), SimEnums.DIR.W)
	l.hero.has_key = true
	var m := _motion(l)
	assert_true(m.step_legal(Vector2i(16, 6)), "unlocked + aligned: the doorway is enterable")
	m.press(SimEnums.DIR.E)
	assert_true(m.tick(), "the aligned step lands in the doorway")
	assert_eq(l.hero.subtile, Vector2i(16, 6), "coincident with the door, exactly (6)")
	assert_eq(cards.size(), 1, "ROOM_COMPLETE fired on that tick")
	var card: Dictionary = cards[0]
	assert_eq(card["id"], "007", "the tally card carries the room id")
	assert_eq(card["moves_used"], 1, "one move used so far")
	assert_eq(int(card["time_ms"]), Sim.LOGIC_STEP, "and the room clock, in milliseconds")
	assert_true(l.room_complete_now, "the room is over")
	m.press(SimEnums.DIR.E)
	assert_false(m.tick(), "the hero cannot walk out of the field past the doorway")
	assert_true(l.room_complete_now, "still standing in an open doorway")
	assert_eq(cards.size(), 1, "a second signal would double-advance the pack: the guard holds")
	assert_eq(l.moves_used, 1, "the post-completion bump adds no move")

func test_key_is_taken_on_overlap_not_alignment() -> void:
	var l := _goal_room()
	l.hero.subtile = Vector2i(13, 4)
	l.add_key(Vector2i(12, 2))
	var m := _motion(l)
	assert_false(l.hero.has_key, "the room starts keyless")
	assert_true(m.step_legal(Vector2i(12, 2)), "the key is walkable floor before it is taken")
	var before := l.state_digest()
	assert_false(m.tick(), "no key pressed: nothing happens, and nearness alone does not collect")
	assert_false(l.hero.has_key, "distance to the key is not collection")
	m.press(SimEnums.DIR.N)
	assert_true(m.tick(), "one step north-west of the key cell")
	assert_eq(l.hero.subtile, Vector2i(13, 3), "a diagonal graze, never coincident")
	assert_true(l.key.taken, "taken: overlap is enough (6)")
	assert_true(l.hero.has_key, "and the hero carries it")
	assert_true(m.step_legal(Vector2i(12, 2)), "still walkable floor after it is taken")
	assert_ne(l.state_digest(), before, "has_key rides the inventory mask, so the digest moved")

func test_key_is_walkable_floor_before_and_after() -> void:
	var l := _goal_room()
	l.hero.subtile = Vector2i(13, 6)
	l.add_key(Vector2i(14, 6))
	var m := _motion(l)
	assert_true(m.step_legal(Vector2i(14, 6)),
		"the key is never marked in occupancy: its cell is floor even before it is taken")
	m.press(SimEnums.DIR.E)
	assert_true(m.tick(), "the hero walks onto the key cell")
	assert_eq(l.hero.subtile, Vector2i(14, 6), "coincident with the key")
	assert_true(l.key.taken, "coincidence is overlap, so the key is taken")
	assert_true(m.step_legal(Vector2i(16, 6)),
		"and the cell the key sat on stays walkable floor afterwards (6)")

func test_crate_may_not_be_parked_in_the_doorway() -> void:
	# 5.2 "not the door": the doorway is the one cell the hero must be able to reach while
	# carrying the key, so cargo may never occupy it.
	var l := _goal_room()
	l.hero.subtile = Vector2i(13, 6)
	l.add_door(Vector2i(16, 6), SimEnums.DIR.W)
	var crate := l.add_crate(Vector2i(15, 6), "crate")
	var m := _motion(l)
	m.press(SimEnums.DIR.E)
	assert_false(m.tick(),
		"with the door there the push is refused outright")
	assert_eq(crate.subtile, Vector2i(15, 6), "the crate never enters the doorway")
	assert_eq(l.hero.subtile, Vector2i(13, 6), "and the hero stays where it was")
	assert_eq(m.blocked_reason_now(), HeroMotion.BLOCK.CRATE,
		"the hero reads it as a crate bump: the refusal happens in the crate's rules, not the hero's")

