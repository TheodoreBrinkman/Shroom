extends McpTestSuite

## WP-6 gate (DESIGN 9): the deliberate give-up. The dismiss key — the same Esc / Start that
## closes dialog with one press (18) — held for one full second while inside a room. It works
## from anywhere, including a soft-lock, and needs nothing from the hero: holding a direction
## must not block it. Hero input lives in HeroMotion's queue, the gesture in its own clock,
## and the separation is what the last test below proves.

func suite_name() -> String:
	return "giveup_gesture"

func test_one_second_is_the_boundary() -> void:
	var g := GiveUpGesture.new()
	assert_eq(GiveUpGesture.GIVEUP_MS, 1000, "one second, straight from the rules")
	assert_false(g.ready_to_give_up(), "nothing is held yet")
	g.feed(900)
	assert_false(g.ready_to_give_up(), "an unheld clock does not accumulate")
	g.press()
	g.feed(999)
	assert_false(g.ready_to_give_up(), "999 ms is not a second")
	g.feed(1)
	assert_true(g.ready_to_give_up(), "1000 ms is")
	g.feed(500)
	assert_true(g.ready_to_give_up(), "it stays armed while the key is still down")
	g.reset()
	assert_false(g.ready_to_give_up(), "the room runner clears it after taking the reset")

func test_a_tap_can_never_fire_a_giveup() -> void:
	# 18 shares this key: dialog closes on a single press, so the same key must not be able
	# to reset a room by accident.
	var g := GiveUpGesture.new()
	g.press()
	g.feed(600)
	g.release()
	g.feed(900)
	assert_false(g.ready_to_give_up(), "a released tap stops accumulating")
	g.press()
	g.feed(999)
	assert_false(g.ready_to_give_up(), "and a new hold restarts from zero")

func test_direction_input_does_not_block_giveup() -> void:
	var l := Logic.new()
	track(l)
	l.set_size(5, 5)
	l.hero.subtile = Vector2i(0, 0)   # soft-locked against the field edge: the 9 worst case
	var m := HeroMotion.new()
	m.setup(l)
	var g := GiveUpGesture.new()
	g.press()
	var ticks := 0
	while ticks < 20 and not g.ready_to_give_up():
		m.press(SimEnums.DIR.N)   # the hero holds a direction into the wall, every tick
		m.tick()
		g.feed(Sim.LOGIC_STEP)
		ticks += 1
	assert_eq(ticks, 15, "14 ticks is 980 ms, not enough; the 15th tick reaches 1050 ms")
	assert_eq(l.hero.subtile, Vector2i(0, 0), "the hero never moved: the give-up asked nothing of it")
	assert_eq(l.moves_used, 0, "and no move was counted, so the tally confirms the soft-lock")
	assert_eq(l.tick_count, 15, "the room clock kept running while the player held the key")
