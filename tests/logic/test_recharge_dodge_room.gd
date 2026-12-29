extends McpTestSuite

## WP-7 gate (DESIGN 7.4 chompah, 11.3, 22): the fire is a cadence, the wait is a stamp
## on the room clock, and the shot is a 1x1 token that moves 2 sub-tiles a tick. A lane
## crossing is therefore a timing puzzle the test player can solve - and the same numbers
## that make it solvable make an early crossing fatal.

func suite_name() -> String:
	return "recharge_dodge"

func _twitch_room() -> Logic:
	var l := Logic.new()
	track(l)
	l.set_size(9, 9)
	l.hero.subtile = Vector2i(2, 2)
	return l

func _chompah(l: Logic, period: int, recharge: int) -> Logic.Enemy:
	# 7.4: `period` / `recharge` come from the room's authored override when present,
	# otherwise KindTable.CADENCE - the caller resolves the default, Logic never guesses.
	return l.add_enemy(Vector2i(2, 6), "chompah", 0, period, recharge,
		{"dir": SimEnums.DIR.E})

func _live(l: Logic) -> int:
	var n := 0
	for h in l.hazards:
		if h.alive:
			n += 1
	return n

func _motion(l: Logic) -> HeroMotion:
	var m := HeroMotion.new()
	m.setup(l)
	return m

func test_the_shot_moves_on_the_room_clock_and_recharge_is_a_stamp() -> void:
	var l := _twitch_room()
	var e := _chompah(l, 6, 4)
	var m := _motion(l)
	var stride := KindTable.cadence_stride("chompah")
	assert_eq(stride, 2, "7.4: the projectile covers 2 sub-tiles per tick")

	for i in 5:
		m.press(SimEnums.DIR.E)
		m.tick()                       # ticks 1-5: nothing has fired yet
	assert_eq(_live(l), 0, "phase 0 / period 6: the first fire is tick 6, not earlier")

	m.press(SimEnums.DIR.E)
	m.tick()                       # tick 6
	assert_eq(_live(l), 1, "the mouth fired once on its cadence tick")
	assert_eq(l.hazards[0].subtile, Vector2i(5, 6),
		"spawned one step out of the mouth, then took that same tick's advance")
	assert_eq(m.enemy_rule.lane_unsafe_ticks(e), 4,
		"22: the lane is unsafe for `recharge` ticks, counted on the room clock")

	m.press(SimEnums.DIR.E)
	m.tick()                       # tick 7
	assert_eq(l.hazards[0].subtile.x, 5 + stride, "one stride per tick")
	m.press(SimEnums.DIR.E)
	m.tick()                       # tick 8
	assert_eq(l.hazards[0].subtile.x, 5 + 2 * stride, "and never a fraction of a tick")
	assert_eq(m.enemy_rule.lane_unsafe_ticks(e), 2, "the wait counts down, no private clock")

	for i in 4:
		m.press(SimEnums.DIR.E)
		m.tick()                       # ticks 9-12
	assert_eq(_live(l), 1,
		"tick 12 is a cadence tick, but one token per mouth: the wait is still running")
	assert_eq(l.hazards[0].subtile, Vector2i(17, 6), "it reached the far edge of the field")

	m.press(SimEnums.DIR.E)
	m.tick()                       # tick 13
	assert_eq(_live(l), 0, "a shot that leaves the field is gone, not bounced back")
	for i in 5:
		m.press(SimEnums.DIR.E)
		m.tick()                       # ticks 14-18
	assert_eq(_live(l), 1, "the mouth is free again, so tick 18 fires once")
	assert_eq(l.hazards.size(), 2, "spent tokens stay as inert history, they are not deleted")

func test_a_hero_parked_in_the_lane_is_caught_by_the_sweep() -> void:
	var l := _twitch_room()
	_chompah(l, 6, 4)
	l.hero.subtile = Vector2i(8, 4)
	var m := _motion(l)
	m.press(SimEnums.DIR.S)
	assert_true(m.tick(), "tick 1")
	m.press(SimEnums.DIR.S)
	assert_true(m.tick(), "tick 2: the hero is standing in the lane at y=6")
	assert_eq(l.hero.state, SimEnums.HERO_STATE.WALKING, "still alive while the shot is west")
	for i in 5:
		m.tick()                       # ticks 3-7: idle, the body still advances
	assert_ne(l.hero.state, SimEnums.HERO_STATE.DEAD, "the token is at x=7, not in reach yet")
	m.tick()                       # tick 8: the swept pair now covers the hero
	assert_eq(l.hero.state, SimEnums.HERO_STATE.DEAD,
		"7.4: the swept pair belongs to the body it hits, so a hero in the lane dies")
	assert_eq(l.tick_count, 8, "the death lands on the room clock, not on a frame count")
	assert_eq(l.hazards[0].subtile, Vector2i(7, 6), "the token stops at the body it hit")
	assert_eq(l.hero.subtile, Vector2i(8, 6), "and the hero was never knocked sideways")

func test_waiting_then_crossing_beats_the_lane_once() -> void:
	var l := _twitch_room()
	_chompah(l, 6, 4)
	l.hero.subtile = Vector2i(8, 4)
	l.hero.has_key = true
	l.add_door(Vector2i(16, 10), SimEnums.DIR.E)
	var cards: Array[Dictionary] = []
	l.room_complete.connect(func(info: Dictionary) -> void: cards.append(info))
	var m := _motion(l)
	m.press(SimEnums.DIR.N)
	assert_true(m.tick(), "tick 1: the hero steps, which is what starts every body")
	for i in 7:
		m.tick()                       # ticks 2-8: the hero waits north of the lane
	assert_eq(_live(l), 1, "the first shot is east of the crossing column by now")
	assert_eq(l.hero.subtile, Vector2i(8, 3), "waiting costs ticks, never positions")
	for i in 3:
		m.press(SimEnums.DIR.S)
		m.tick()                       # ticks 9-11: cross, one step per tick
	assert_eq(l.hero.subtile, Vector2i(8, 6), "the hero is in the lane again, behind the shot")
	assert_eq(l.hero.state, SimEnums.HERO_STATE.WALKING, "and the sweep never touched it")
	for i in 4:
		m.press(SimEnums.DIR.S)
		m.tick()                       # ticks 12-15: south of the lane, on the door row
	assert_eq(l.hero.subtile, Vector2i(8, 10), "clear of the lane")
	assert_eq(_live(l), 0, "the first shot leaves the lane and dies at the field edge")
	for i in 8:
		m.press(SimEnums.DIR.E)
		m.tick()                       # ticks 16-23: walk east along y=10
	assert_eq(l.hero.subtile, Vector2i(16, 10), "at the doorway column")
	assert_eq(_live(l), 1, "the mouth is free again, so tick 18 fires once more, four rows north")
	assert_eq(cards.size(), 1, "7: the lane is beatable once, and the card fires exactly once")
	assert_eq(l.hero.state, SimEnums.HERO_STATE.WALKING,
		"contact would have vetoed the completion, so the crossing really was clean")
