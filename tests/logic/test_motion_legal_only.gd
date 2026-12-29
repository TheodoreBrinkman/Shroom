extends McpTestSuite

## WP-4 gate (DESIGN 4.1, 4.2, 3.1): what a step is allowed to be.
##
## A step is one sub-tile, orthogonal, and legal only when the 2x2 footprint it enters is
## free. Anything else is a BLOCKED bump that leaves the logic position where it was, and
## the four parity classes of 3.1 are states the hero can actually stand in.


func suite_name() -> String:
	return "motion_legal_only"


func _room(w: int, h: int) -> Logic:
	var l := Logic.new()
	track(l)
	l.set_size(w, h)
	return l


func _hero_on(l: Logic, cell: Vector2i) -> HeroMotion:
	l.hero.subtile = cell
	var m := HeroMotion.new()
	m.setup(l)
	return m


func _terrain(l: Logic, tx: int, ty: int, glyph: String) -> void:
	l.terrain[ty * l.width_tiles + tx] = glyph.unicode_at(0)


func test_step_is_one_subtile_orthogonal() -> void:
	var l := _room(4, 4)
	var m := _hero_on(l, Vector2i(4, 4))
	m.press(SimEnums.DIR.N)
	var moved := m.tick()
	assert_true(moved, "a free step moves")
	assert_eq(l.hero.subtile, Vector2i(4, 3), "one sub-tile north, half a tile")


func test_only_orthogonal_targets_reachable() -> void:
	var l := _room(4, 4)
	var m := _hero_on(l, Vector2i(4, 4))
	m.press(SimEnums.DIR.N)
	m.press(SimEnums.DIR.E)
	var seen: Array[Vector2i] = []
	for i in 2:
		m.tick()
		seen.append(l.hero.subtile)
	assert_eq(seen[0], Vector2i(4, 3), "north step")
	assert_eq(seen[1], Vector2i(5, 3), "east step, never the diagonal (5,2)")


func test_frame_blocks_with_no_move() -> void:
	var l := _room(4, 4)
	var m := _hero_on(l, Vector2i(0, 0))
	m.press(SimEnums.DIR.N)
	assert_false(m.tick(), "the frame is not a step target")
	assert_eq(l.hero.subtile, Vector2i(0, 0), "the logic position never moved")
	assert_eq(m.blocked_reason_now(), HeroMotion.BLOCK.FRAME, "reason is the frame")
	assert_eq(l.hero.state, SimEnums.HERO_STATE.BLOCKED, "4.2 BLOCKED state entered")


func test_wall_subtile_blocks() -> void:
	var l := _room(4, 4)
	var m := _hero_on(l, Vector2i(4, 4))
	_terrain(l, 2, 1, "#")
	m.press(SimEnums.DIR.N)
	assert_false(m.tick(), "wall sub-tiles refuse the footprint")
	assert_eq(m.blocked_reason_now(), HeroMotion.BLOCK.WALL, "reason is the wall")


func test_water_subtile_blocks() -> void:
	var l := _room(4, 4)
	var m := _hero_on(l, Vector2i(4, 4))
	_terrain(l, 2, 2, "~")
	m.press(SimEnums.DIR.N)
	assert_false(m.tick(), "water is not walkable either")
	assert_eq(m.blocked_reason_now(), HeroMotion.BLOCK.LIQUID, "reason is liquid")


func test_crate_inside_contact_distance_still_bumps() -> void:
	var l := _room(4, 4)
	var m := _hero_on(l, Vector2i(4, 4))
	l.add_crate(Vector2i(4, 3), "crate")
	m.press(SimEnums.DIR.N)
	assert_false(m.tick(), "the two footprints already overlap: 4.1 forbids it, so no push")
	assert_eq(m.blocked_reason_now(), HeroMotion.BLOCK.CRATE, "reason distinguishes a crate from a wall")


func test_all_four_parity_classes_reachable() -> void:
	var l := _room(4, 4)
	var m := _hero_on(l, Vector2i(4, 4))
	var classes := {}
	for y in [0, 1]:
		for x in [0, 1]:
			classes["%d,%d" % [x, y]] = false
	var p: Vector2i = l.hero.subtile
	classes["%d,%d" % [p.x % 2, p.y % 2]] = true
	for d in [SimEnums.DIR.N, SimEnums.DIR.E, SimEnums.DIR.S, SimEnums.DIR.W]:
		m.press(d)
		m.tick()
		p = l.hero.subtile
		classes["%d,%d" % [p.x % 2, p.y % 2]] = true
	var hit := 0
	for k in classes:
		if classes[k]:
			hit += 1
	assert_eq(hit, 4, "aligned / half-x / half-y / quarter are all aimable states")
