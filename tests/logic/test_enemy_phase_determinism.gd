extends McpTestSuite

## WP-7 gate (DESIGN 7.4, 4.5, A10): every enemy pattern is `phase + period`, and the
## `period` is read off the one room-global clock (Logic.tick_count) - never off a move
## counter, never off delta time, never off a clock the body carries.
##
## Consequences these tests pin down: the trigger is `(tick_count - armed_at_tick + phase)
## % cadence == 0`; nothing evaluates at all before the hero's first step (the canon frozen
## flag "nothing moves before the hero's first move"); and a body that cannot enter its
## next cell simply does not act, so its phase is never re-anchored - it resumes on the
## next global cadence tick, not one cadence interval after the block cleared.

func suite_name() -> String:
	return "enemy_phase_determinism"

func _twitch_room() -> Logic:
	var l := Logic.new()
	track(l)
	l.set_size(9, 9)
	l.hero.subtile = Vector2i(2, 2)
	return l

func _patrol(l: Logic, a: Vector2i, b: Vector2i, cadence: int, phase: int) -> Logic.Enemy:
	var e := l.add_enemy(a, "patrol", phase, cadence, 0)
	e.seg_a = a
	e.seg_b = b
	return e

func _motion(l: Logic) -> HeroMotion:
	var m := HeroMotion.new()
	m.setup(l)
	return m

func test_cadence_ticks_are_the_room_clock() -> void:
	var l := _twitch_room()
	var e := _patrol(l, Vector2i(2, 4), Vector2i(8, 4), 2, 0)
	var m := _motion(l)
	var seen := ""
	for i in 8:
		m.press(SimEnums.DIR.E)
		assert_true(m.tick(), "the hero steps every tick along row 2")
		seen += str(e.subtile.x) + ","
	assert_eq(seen, "2,3,3,4,4,5,5,6,",
		"cadence 2, phase 0: the body acts on the even ticks of the room clock")
	assert_eq(l.tick_count, 8, "the room clock is the only clock")
	assert_eq(l.moves_used, 8, "and the hero's moves are a different count entirely")

func test_nothing_moves_before_the_hero_steps() -> void:
	var l := _twitch_room()
	var e := _patrol(l, Vector2i(4, 6), Vector2i(8, 6), 1, 0)
	var m := _motion(l)
	for i in 4:
		assert_false(m.tick(), "no key pressed: an idle tick still costs time (6)")
	assert_eq(l.tick_count, 4, "the clock ran")
	assert_eq(e.subtile, Vector2i(4, 6),
		"7.4 canon frozen flag: nothing moves before the hero's first move")
	m.press(SimEnums.DIR.E)
	assert_true(m.tick(), "tick 5: the hero's step happens first in this tick (4.5)")
	assert_eq(e.subtile, Vector2i(5, 6), "cadence 1: the body acts in the same tick, after")

func test_a_blocked_body_keeps_its_phase() -> void:
	# A wall in the lane refuses the entry, so the body waits. When the lane opens again
	# it resumes on the next *global* cadence tick: had the body re-anchored its own
	# clock, the first legal step would be one full cadence later.
	var l := Logic.new()
	track(l)
	l.set_size(4, 4)   # sub-tile field 8x8
	l.hero.subtile = Vector2i(0, 1)   # a column the lane never touches
	var e := _patrol(l, Vector2i(2, 4), Vector2i(6, 4), 2, 0)
	# tile (3,2) sits under the patrol's lane: x=5 and x=6 straddle it, x=2..4 do not.
	var blocked_at: int = (2 * 4) + 3
	l.terrain[blocked_at] = 35   # "#"
	var m := _motion(l)
	for i in 8:
		m.press(SimEnums.DIR.S)
		m.tick()
	assert_eq(e.subtile.x, 4, "it stopped at the last legal cell, not short of it")
	l.terrain[blocked_at] = 46   # "." the lane reopens; the room clock is now at tick 8
	for i in 2:
		m.press(SimEnums.DIR.S)
		m.tick()
	assert_eq(e.subtile.x, 5,
		"tick 10 is the next cadence tick of the room clock, so it resumed without re-anchoring")

func test_move_counter_and_display_cannot_drift_the_bodies() -> void:
	# The acceptance test in PLAN WP-7 ("two runs at different display fps produce
	# identical enemy positions") reduces, inside Logic, to one claim: enemy positions are
	# a function of tick_count alone. So two rooms with the same bodies and the same tick
	# count but wildly different move counts - one hero walks, the other bumps - must end
	# with identical bodies, because neither delta time nor moves_used is an enemy clock.
	var a := _twitch_room()
	var ea := _patrol(a, Vector2i(2, 4), Vector2i(8, 4), 3, 1)
	var ma := _motion(a)
	for i in 9:
		ma.press(SimEnums.DIR.E)
		assert_true(ma.tick(), "this hero walks: nine real moves")
	var b := _twitch_room()
	b.hero.subtile = Vector2i(1, 1)
	var eb := _patrol(b, Vector2i(2, 4), Vector2i(8, 4), 3, 1)
	var mb := _motion(b)
	for i in 9:
		mb.press(SimEnums.DIR.W)
		mb.tick()   # the first press walks, the rest bump the frame
	assert_eq(a.tick_count, b.tick_count, "the room clock is the same length in both runs")
	assert_eq(a.moves_used, 9, "nine moves here")
	assert_eq(b.moves_used, 1, "one move and eight bumps there")
	assert_ne(a.hero.subtile, b.hero.subtile, "the heroes are nowhere near each other")
	assert_eq(ea.subtile, eb.subtile,
		"phase 1, cadence 3: both bodies acted on ticks 2, 5, 8 and cannot tell them apart")
