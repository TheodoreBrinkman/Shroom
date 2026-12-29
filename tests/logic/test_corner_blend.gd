extends McpTestSuite

## WP-4 gate (DESIGN 4.3, 4.4): the corner blend, the one hard movement requirement.
##
## A turn queued during a step is consumed by that step, not after it: up-then-right at
## full speed must cost two ticks with no pause frame between, and the render path must
## stay continuous, never move more than one sub-tile per step, and never show zero
## velocity at the corner.


func suite_name() -> String:
	return "corner_blend"


func _room() -> Logic:
	var l := Logic.new()
	track(l)
	l.set_size(4, 4)
	return l


func _hero_on(l: Logic, cell: Vector2i) -> HeroMotion:
	l.hero.subtile = cell
	var m := HeroMotion.new()
	m.setup(l)
	return m


func test_up_then_right_costs_two_ticks() -> void:
	var l := _room()
	var m := _hero_on(l, Vector2i(4, 4))
	m.press(SimEnums.DIR.N)
	m.press(SimEnums.DIR.E)
	assert_true(m.tick(), "step 1: north")
	assert_eq(l.hero.subtile, Vector2i(4, 3), "logic is already one sub-tile north")
	assert_true(m.tick(), "step 2: east, no dwell tick inserted")
	assert_eq(l.hero.subtile, Vector2i(5, 3), "corner landed, same cadence as two straight steps")


func test_corner_never_exceeds_one_subtile_per_step() -> void:
	var l := _room()
	var m := _hero_on(l, Vector2i(4, 4))
	m.press(SimEnums.DIR.N)
	m.press(SimEnums.DIR.E)
	m.tick()
	var prev: Vector2 = m.render_pos(0.0)
	var worst := 0.0
	for i in 11:
		var here: Vector2 = m.render_pos(i * 0.1)
		worst = maxf(worst, here.distance_to(prev))
		prev = here
	assert_true(worst <= 1.0001, "no snapping: the biggest sample jump is under one sub-tile")
	assert_true(worst > 0.05, "and the arc really moves, it is not a frozen step")


func test_render_is_continuous_across_the_step_boundary() -> void:
	var l := _room()
	var m := _hero_on(l, Vector2i(4, 4))
	m.press(SimEnums.DIR.N)
	m.press(SimEnums.DIR.E)
	m.tick()
	var end_first: Vector2 = m.render_pos(1.0)
	m.tick()
	var start_second: Vector2 = m.render_pos(0.0)
	assert_true(end_first.distance_to(start_second) < 0.0001, "distance(prev_end, next_start) == 0")


func test_no_zero_velocity_frame_at_the_corner() -> void:
	var l := _room()
	var m := _hero_on(l, Vector2i(4, 4))
	m.press(SimEnums.DIR.N)
	m.press(SimEnums.DIR.E)
	m.tick()
	var samples: Array[Vector2] = []
	for i in 11:
		samples.append(m.render_pos(i * 0.1))
	m.tick()
	# i starts at 1: the shared boundary point is identical by construction (that is the
	# continuity rule, tested separately), not a stalled frame.
	for i in range(1, 11):
		samples.append(m.render_pos(i * 0.1))
	var stalls := 0
	for i in range(1, samples.size()):
		if samples[i].distance_to(samples[i - 1]) <= 0.0001:
			stalls += 1
	assert_eq(stalls, 0, "a turn produces no frame where velocity is zero")


func test_facing_flips_at_the_turn() -> void:
	var l := _room()
	var m := _hero_on(l, Vector2i(4, 4))
	m.press(SimEnums.DIR.N)
	m.press(SimEnums.DIR.E)
	m.tick()
	assert_eq(l.hero.dir, SimEnums.DIR.N, "facing follows the step actually taken")
	m.tick()
	assert_eq(l.hero.dir, SimEnums.DIR.E, "facing flipped at the turn, not before it")


func test_reversal_does_not_rubber_band_past_the_boundary() -> void:
	var l := _room()
	var m := _hero_on(l, Vector2i(4, 4))
	m.press(SimEnums.DIR.N)
	m.tick()
	m.press(SimEnums.DIR.S)
	assert_true(m.tick(), "reversal is a real step, not a bounce")
	var lowest := 99.0
	for i in 11:
		lowest = minf(lowest, m.render_pos(i * 0.1).y)
	assert_true(lowest >= 2.999, "the render path never crosses north of the corner it reached")
	assert_eq(l.hero.subtile, Vector2i(4, 4), "logic went straight back to the lattice point")
