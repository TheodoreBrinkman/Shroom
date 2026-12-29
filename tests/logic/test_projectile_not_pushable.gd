extends McpTestSuite

## WP-7 gate (DESIGN 7 rule 4 / 7.4 / A4): a projectile is a 1x1 hazard token in the SAME
## grid the hero reads its marks from. It refuses a step like a body and never like a crate
## - there is exactly one collision pass, so nothing can shove it, chain it or blend a corner
## through it. If a shot reaches the hero it is contact, and contact kills.

func suite_name() -> String:
	return "projectile_not_pushable"

func _twitch_room() -> Logic:
	var l := Logic.new()
	track(l)
	l.set_size(9, 9)
	l.hero.subtile = Vector2i(4, 6)
	return l

func _motion(l: Logic) -> HeroMotion:
	var m := HeroMotion.new()
	m.setup(l)
	return m

func _live(l: Logic) -> int:
	var n := 0
	for h in l.hazards:
		if h.alive:
			n += 1
	return n

func test_the_hero_is_refused_a_shot_instead_of_pushing_it() -> void:
	var l := _twitch_room()
	var h := l.spawn_hazard(Vector2i(8, 5), Vector2i(-1, 0), -1, 1)
	assert_eq(l.crates.size(), 0, "no crate exists anywhere in this room")
	var m := _motion(l)
	m.press(SimEnums.DIR.S)
	assert_true(m.tick(), "tick 1: the hero steps, which starts the bodies")
	assert_eq(h.subtile, Vector2i(7, 5), "the token advances on its own, hero-independent")
	m.press(SimEnums.DIR.N)
	assert_true(m.tick(), "tick 2: back to (4,6), one row under the lane")
	for i in 2:
		m.tick()                       # ticks 3-4: the token travels west along y=5
	assert_eq(h.subtile, Vector2i(4, 5), "directly ahead of the hero's next step")
	assert_ne(l.hero.state, SimEnums.HERO_STATE.DEAD, "a token one row away is not contact")

	m.press(SimEnums.DIR.N)
	assert_false(m.tick(), "tick 5: the step into the shot is refused")
	assert_eq(m.blocked_reason_now(), HeroMotion.BLOCK.BODY,
		"A4: the token is read as a body by the one shared collision pass")
	assert_ne(m.blocked_reason_now(), HeroMotion.BLOCK.CRATE,
		"never CRATE - the push machinery is not in this path at all")
	assert_eq(m.push_rule.last_pushed, -1, "nothing was marked as pushed this tick")
	assert_eq(l.crates.size(), 0, "and no crate was invented or nudged")
	assert_eq(l.hero.subtile, Vector2i(4, 6), "the hero stays put")
	assert_eq(h.subtile, Vector2i(3, 5),
		"the token was not nudged either: it kept its own stride, hero-independent")
	for i in 5:
		m.tick()                       # ticks 6-10: it walks on to the near edge and dies
	assert_eq(_live(l), 0, "the lane ends: the token dies instead of being parked")
	assert_ne(l.hero.state, SimEnums.HERO_STATE.DEAD, "a refused step is not death")

func test_the_shot_shares_the_hero_footprint_pass() -> void:
	var l := _twitch_room()
	var h := l.spawn_hazard(Vector2i(4, 5), Vector2i(-1, 0), -1, 1)
	var box := l.add_crate(Vector2i(10, 10), "crate")
	var m := _motion(l)
	m.press(SimEnums.DIR.S)
	assert_true(m.tick(), "tick 1")
	# `sync_occupancy` rebuilds the marks from every body list every tick; the token is
	# marked with its own id (1x1, so mark_cell, not the 2x2 footprint mark) in that same
	# pass the crates and enemies are marked.
	assert_eq(l.occupancy.blocker_at(Vector2i(4, 5)), 4, "the live token is in the mark grid")
	assert_eq(l.occupancy.blocker_at(Vector2i(10, 10)), 2, "the crate is marked in the same pass")
	assert_ne(l.occupancy.blocker_at(Vector2i(4, 5)),
		l.occupancy.blocker_at(box.subtile), "distinct ids, one grid - no parallel collision path")
	m.tick()                       # tick 2
	assert_eq(h.subtile, Vector2i(2, 5), "and it still moves on its own clock")

func test_a_shot_that_reaches_the_hero_kills_rather_than_being_shoved() -> void:
	var l := _twitch_room()
	l.hero.subtile = Vector2i(1, 6)
	var h := l.spawn_hazard(Vector2i(7, 6), Vector2i(-1, 0), -1, KindTable.cadence_stride("chompah"))
	var m := _motion(l)
	m.press(SimEnums.DIR.W)
	assert_true(m.tick(), "tick 1: the hero moves to the frame edge, then the token closes")
	assert_eq(h.subtile, Vector2i(5, 6), "2 sub-tiles per tick, per KindTable.CADENCE")
	m.tick()                       # tick 2
	assert_eq(h.subtile, Vector2i(3, 6), "still advancing, one tick's stride at a time")
	assert_ne(l.hero.state, SimEnums.HERO_STATE.DEAD, "two cells apart is not contact yet")
	m.tick()                       # tick 3: the swept pair now covers the hero
	assert_eq(l.hero.state, SimEnums.HERO_STATE.DEAD,
		"7: a shot that reaches the hero is contact, and it does not push anything")
	assert_eq(l.hero.subtile, Vector2i(0, 6), "the hero was never displaced by it")
	assert_eq(h.subtile, Vector2i(3, 6), "the token stops at the body it hit")
	assert_eq(l.crates.size(), 0, "nothing was ever pushed in this room")
	assert_eq(m.push_rule.last_pushed, -1, "the crate rule did not run for a hazard token")
