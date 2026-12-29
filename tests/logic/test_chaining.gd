extends McpTestSuite

## WP-4 gate (DESIGN 4.3, 4.5): held keys chain with no dead frames.
##
## A held directional key repeats every tick until something stops it, and a turn queued
## mid-step is consumed by that step. The old Sokoban habit of one keypress = one move
## (with an idle tick in between) is exactly what this suite forbids.


func suite_name() -> String:
	return "chaining"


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


func test_held_key_repeats_every_tick() -> void:
	var l := _room()
	var m := _hero_on(l, Vector2i(4, 6))
	var steps := 0
	for i in 5:
		m.press(SimEnums.DIR.N)
		if m.tick():
			steps += 1
	assert_eq(steps, 5, "five held ticks, five steps, no idle tick in between")
	assert_eq(l.hero.subtile, Vector2i(4, 1), "5 sub-tiles north of the start")


func test_queued_turn_is_consumed_during_the_step() -> void:
	var l := _room()
	var m := _hero_on(l, Vector2i(4, 4))
	m.press(SimEnums.DIR.N)
	m.press(SimEnums.DIR.E)
	assert_true(m.tick(), "step 1 north")
	assert_true(m.tick(), "step 2 east, straight after: no key release needed")
	assert_true(m.queue.is_empty(), "the queued turn was spent, not stashed")


func test_no_dead_frames_between_steps() -> void:
	var l := _room()
	var m := _hero_on(l, Vector2i(4, 6))
	m.press(SimEnums.DIR.N)
	m.tick()
	var idle_ticks := 0
	for i in 3:
		m.press(SimEnums.DIR.N)
		if not m.tick():
			idle_ticks += 1
	assert_eq(idle_ticks, 0, "a held key never burns a tick without moving")


func test_wall_chain_stops_and_idles() -> void:
	var l := _room()
	var m := _hero_on(l, Vector2i(0, 2))
	var moved := 0
	for i in 6:
		m.press(SimEnums.DIR.N)
		if m.tick():
			moved += 1
	assert_true(moved < 6, "the frame stops the chain instead of sliding the hero")
	assert_eq(moved, 2, "(0,2) -> (0,1) -> (0,0), then the frame refuses")
	assert_eq(l.hero.subtile, Vector2i(0, 0), "flush against the frame, the last legal top-left")


func test_queue_caps_at_two_turns() -> void:
	var l := _room()
	var m := _hero_on(l, Vector2i(4, 4))
	for d in [SimEnums.DIR.N, SimEnums.DIR.E, SimEnums.DIR.S, SimEnums.DIR.W]:
		m.press(d)
	assert_eq(m.queue.size(), 2, "no latent backlog beyond two turns")


func test_held_same_key_does_not_stack_the_queue() -> void:
	var l := _room()
	var m := _hero_on(l, Vector2i(4, 4))
	for i in 4:
		m.press(SimEnums.DIR.N)
	assert_eq(m.queue.size(), 1, "a held key is one queued step, not a pile")


func test_input_lead_logic_moves_at_step_start() -> void:
	var l := _room()
	var m := _hero_on(l, Vector2i(4, 4))
	m.press(SimEnums.DIR.E)
	m.tick()
	assert_eq(l.hero.subtile, Vector2i(5, 4), "logic sits at the new sub-tile already")
	var mid: Vector2 = m.render_pos(0.0)
	assert_true(mid.distance_to(Vector2(5, 4)) > 0.9, "only the render trails behind (4.5)")
