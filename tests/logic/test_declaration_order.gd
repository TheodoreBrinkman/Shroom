extends McpTestSuite

## WP-7 gate (DESIGN 7 rule 1/2/3, 7.4 ordering, 14.7): bodies move in authored
## declaration order on the live grid, so the order is observable behaviour and therefore
## part of the room file. A body reads positions that already include the bodies evaluated
## before it in the same tick - that is what makes the order matter, and it is also why a
## place-swap with the hero cannot be executed: the hero's step is refused by the live
## mark, while an enemy that arrives at the hero anyway reads as contact, never a bump.

func suite_name() -> String:
	return "declaration_order"

func _twitch_room() -> Logic:
	var l := Logic.new()
	track(l)
	l.set_size(9, 9)
	l.hero.subtile = Vector2i(2, 2)
	return l

func _patrol(l: Logic, at: Vector2i, end: Vector2i) -> Logic.Enemy:
	return l.add_enemy(at, "patrol", 0, 1, 0, {"a": at, "b": end})

func _motion(l: Logic) -> HeroMotion:
	var m := HeroMotion.new()
	m.setup(l)
	return m

func test_declaration_order_is_observable_behaviour() -> void:
	# Two rooms, identical bodies, identical presses; only the entity lines are swapped.
	# The follower can only enter the cell the leader has already vacated, so the order
	# decides whether the pair advances as a train or as two independent bodies.
	var a := _twitch_room()
	var follower_a := _patrol(a, Vector2i(2, 6), Vector2i(8, 6))   # declared first
	var leader_a := _patrol(a, Vector2i(4, 6), Vector2i(8, 6))     # declared second
	var ma := _motion(a)
	var run_one := ""
	for i in 4:
		ma.press(SimEnums.DIR.E)
		ma.tick()
		run_one += str(follower_a.subtile.x) + ","
	assert_eq(follower_a.subtile.x, 5, "cadence 1: it lags one tick behind the body ahead")

	var b := _twitch_room()
	var leader_b := _patrol(b, Vector2i(4, 6), Vector2i(8, 6))     # declared first now
	var follower_b := _patrol(b, Vector2i(2, 6), Vector2i(8, 6))
	var mb := _motion(b)
	var run_two := ""
	for i in 4:
		mb.press(SimEnums.DIR.E)
		mb.tick()
		run_two += str(follower_b.subtile.x) + ","
	assert_eq(run_one, "2,3,4,5,",
		"declared first of the pair: it is refused the leader's cell and waits")
	assert_eq(run_two, "3,4,5,6,",
		"declared second: the leader has vacated, so it follows in the same tick")
	assert_ne(run_one, run_two,
		"same bodies, same presses, different declaration order -> different behaviour (14.7)")
	assert_eq(leader_a.subtile, leader_b.subtile, "the leader itself cannot tell the difference")

func test_a_body_arriving_at_the_hero_is_contact_not_a_bump() -> void:
	var l := _twitch_room()
	l.hero.subtile = Vector2i(6, 6)
	var e := _patrol(l, Vector2i(2, 6), Vector2i(8, 6))
	var m := _motion(l)
	m.press(SimEnums.DIR.W)
	assert_true(m.tick(), "tick 1: the hero steps west, then the body acts behind it")
	assert_eq(l.hero.subtile, Vector2i(5, 6), "the hero moved normally")
	assert_eq(e.subtile, Vector2i(3, 6), "and the body acted in the same tick, after")
	assert_eq(l.hero.state, SimEnums.HERO_STATE.WALKING, "two tiles apart is not contact yet")
	assert_false(m.tick(), "tick 2: no press, yet the body walks into the hero (rule 1)")
	assert_eq(l.hero.state, SimEnums.HERO_STATE.DEAD, "contact kills, it does not refuse a step")
	assert_eq(l.hero.subtile, Vector2i(5, 6), "and the hero was never shoved or bumped aside")
	assert_eq(e.subtile, Vector2i(4, 6), "the body completed its step into the hero's footprint")

func test_bodies_never_enter_liquid_crates_or_the_doorway() -> void:
	var l := _twitch_room()
	l.terrain[(2 * l.height_tiles) + 3] = 126   # "~" at tile (3,2), under the lane y=4..5
	var wet := _patrol(l, Vector2i(2, 4), Vector2i(6, 4))
	var m := _motion(l)
	for i in 6:
		m.press(SimEnums.DIR.E)
		m.tick()
	assert_eq(wet.subtile, Vector2i(4, 4),
		"7.4: a body may not enter liquid, so it waits at the last legal cell")

	var c := _twitch_room()
	var box := c.add_crate(Vector2i(5, 4), "crate")
	var stopped := _patrol(c, Vector2i(2, 4), Vector2i(6, 4))
	var mc := _motion(c)
	for i in 6:
		mc.press(SimEnums.DIR.E)
		mc.tick()
	assert_eq(stopped.subtile, Vector2i(3, 4), "5.2: a crate is a body, so the patrol waits")
	assert_eq(box.subtile, Vector2i(5, 4), "and the crate never moved: enemies cannot push")

	var d := _twitch_room()
	d.add_door(Vector2i(16, 4), SimEnums.DIR.E)
	var near := _patrol(d, Vector2i(12, 4), Vector2i(16, 4))
	var md := _motion(d)
	for i in 6:
		md.press(SimEnums.DIR.E)
		md.tick()
	assert_eq(near.subtile, Vector2i(14, 4),
		"a doorway is the goal pair's cell, not an enemy tile: it stops one short")
