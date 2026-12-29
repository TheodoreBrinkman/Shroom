extends McpTestSuite

## WP-5 gate (DESIGN 5.1-5.3): the push rule that makes this a puzzle, not Sokoban.
##
## Contact, alignment and direction are all required (5.1); exactly one crate may move at a
## time (5.2); an ice crate glides until any part of its footprint leaves `i` (5.3); and a
## liquid refuses a crate without ever destroying it. Measured in sub-tiles throughout:
## two 2x2 footprints that touch sit PUSH_CONTACT = 2 apart.


func suite_name() -> String:
	return "push"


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


func _paint(l: Logic, x0: int, y0: int, x1: int, y1: int, glyph: String) -> void:
	for ty in range(y0, y1 + 1):
		for tx in range(x0, x1 + 1):
			_terrain(l, tx, ty, glyph)


func test_push_contact() -> void:
	var l := _room(6, 6)
	var m := _hero_on(l, Vector2i(2, 4))
	var crate := l.add_crate(Vector2i(4, 4), "crate")
	assert_eq(CrateMotion.PUSH_CONTACT, 2, "contact is 2 sub-tiles apart (5.1)")
	m.press(SimEnums.DIR.E)
	assert_true(m.tick(), "touching + aligned + pressing = a push, not a bump")
	assert_eq(l.hero.subtile, Vector2i(3, 4), "hero advanced one sub-tile")
	assert_eq(crate.subtile, Vector2i(5, 4), "crate advanced the same sub-tile")
	assert_eq(hero_state(l), SimEnums.HERO_STATE.PUSHING, "the state machine says PUSHING")
	assert_eq(crate.pushed_by, SimEnums.DIR.E, "the crate records who is pushing it")
	m.press(SimEnums.DIR.E)
	m.tick()
	assert_eq(crate.subtile, Vector2i(6, 4), "a held key keeps contact, so the push continues")
	assert_eq(l.hero.subtile, Vector2i(4, 4), "hero stays in contact, 2 subtiles behind")
	m.press(SimEnums.DIR.N)
	m.tick()
	assert_eq(crate.subtile, Vector2i(6, 4), "turning ends the push: the crate stays put (5.2)")
	assert_eq(crate.pushed_by, SimEnums.DIR.E, "nobody is pushing it any more, and no pull exists")


func hero_state(l: Logic) -> int:
	return l.hero.state


func test_bump_half_overlap() -> void:
	var l := _room(6, 6)
	var m := _hero_on(l, Vector2i(2, 4))
	var crate := l.add_crate(Vector2i(4, 5), "crate")
	assert_false(m.tick(), "no key pressed: nothing happens")
	m.press(SimEnums.DIR.E)
	assert_false(m.tick(), "a half-overlap band bumps instead of pushing (5.1)")
	assert_eq(l.hero.subtile, Vector2i(2, 4), "the bump leaves the hero exactly where it was")
	assert_eq(crate.subtile, Vector2i(4, 5), "and leaves the crate unmoved")
	assert_eq(m.blocked_reason_now(), HeroMotion.BLOCK.CRATE, "the reason is the crate, for the thud")
	var other := _room(6, 6)
	var m2 := _hero_on(other, Vector2i(2, 4))
	other.add_crate(Vector2i(4, 6), "crate")
	m2.press(SimEnums.DIR.E)
	assert_true(m2.tick(), "bands exactly flush: a legal shoulder pass, no push")
	assert_eq(m2.hero.subtile, Vector2i(3, 4), "hero passes beside the crate band")


func test_ice_rest() -> void:
	var l := _room(6, 6)
	_paint(l, 2, 1, 3, 2, "i")   # an `i` patch spanning sub-tiles x 4..7, y 2..5
	var m := _hero_on(l, Vector2i(2, 4))
	var crate := l.add_crate(Vector2i(4, 4), "ice")
	m.press(SimEnums.DIR.E)
	assert_true(m.tick(), "ice engages on contact like any crate")
	assert_eq(crate.subtile, Vector2i(5, 4), "the contact step puts it on ice")
	assert_eq(crate.pushed_by, SimEnums.DIR.E, "still sliding: whole footprint on `i`")
	m.tick()
	assert_eq(crate.subtile, Vector2i(6, 4), "the hero stopped, the ice crate did not (5.3)")
	assert_eq(l.hero.subtile, Vector2i(3, 4), "the hero is idle, so it is the crate that moved")
	m.tick()
	assert_eq(crate.subtile, Vector2i(7, 4), "it rests straddling the edge of the `i` patch")
	assert_eq(crate.pushed_by, -1, "rest is recorded as nobody pushing it")
	for i in 4:
		m.tick()
	assert_eq(crate.subtile, Vector2i(7, 4), "a parked ice crate stays parked, half-tile is legal")


func test_water_blocks_crate() -> void:
	var l := _room(6, 6)
	var m := _hero_on(l, Vector2i(2, 4))
	var crate := l.add_crate(Vector2i(4, 4), "crate")
	_terrain(l, 4, 2, "~")   # sub-tiles x 8..9, y 4..5: the crate's destination
	m.press(SimEnums.DIR.E)
	assert_true(m.tick(), "the crate takes the legal sub-tiles up to the water line")
	assert_eq(crate.subtile, Vector2i(5, 4), "one sub-tile of progress")
	m.press(SimEnums.DIR.E)
	m.tick()
	assert_eq(crate.subtile, Vector2i(6, 4), "the last footprint clear of `~`")
	m.press(SimEnums.DIR.E)
	assert_false(m.tick(), "a push line into `~` is BLOCKED (5.2)")
	assert_eq(crate.subtile, Vector2i(6, 4), "the crate never enters the water")
	assert_eq(l.crates.size(), 1, "water blocks a crate; it never destroys one")
	assert_eq(crate.kind, "crate", "the kind survives the refusal")
	assert_eq(m.blocked_reason_now(), HeroMotion.BLOCK.CRATE, "the hero thuds into its own crate")


func test_two_crates_do_not_train() -> void:
	var l := _room(6, 6)
	var m := _hero_on(l, Vector2i(2, 4))
	var pushed := l.add_crate(Vector2i(4, 4), "crate")
	var ahead := l.add_crate(Vector2i(6, 4), "crate")
	m.press(SimEnums.DIR.E)
	assert_false(m.tick(), "pushing crate A into crate B fails: no trains, in any world (5.2)")
	assert_eq(l.hero.subtile, Vector2i(2, 4), "nothing moved at all")
	assert_eq(pushed.subtile, Vector2i(4, 4), "the near crate is not nudged")
	assert_eq(ahead.subtile, Vector2i(6, 4), "the far crate is not nudged either")
	assert_eq(m.blocked_reason_now(), HeroMotion.BLOCK.CRATE, "the whole line reads as one bump")
