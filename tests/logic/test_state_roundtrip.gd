extends McpTestSuite

## WP-2 gate (annex H.4): digest stability of the 14.3 state packing.
##
## The packing is a contract, not an implementation detail: replay (16.3), the ghosts and
## the two-machine determinism check all compare these bytes, so changing it orphans every
## accepted record (the WP-2 freeze).


func suite_name() -> String:
	return "state_roundtrip"


func _fresh() -> Logic:
	var room := Logic.new()
	track(room)
	room.set_size(9, 9)
	return room


func _fill(room: Logic) -> void:
	room.hero.subtile = Vector2i(4, 12)
	room.hero.dir = SimEnums.DIR.N
	room.hero.state = SimEnums.HERO_STATE.WALKING
	room.hero.has_key = true
	room.add_crate(Vector2i(10, 12), "crate")
	room.add_crate(Vector2i(8, 4), "barrel")
	room.add_enemy(Vector2i(10, 2), "chompah", 0, 14, 7)


func test_serialized_size_within_64() -> void:
	var room := _fresh()
	_fill(room)
	assert_true(room.serialized_size() <= 64,
		"14.3 budget: hero + <=4 crates + enemies must stay <= 64 bytes, got %d" % room.serialized_size())


func test_state_roundtrip() -> void:
	var a := _fresh()
	_fill(a)
	var b := _fresh()
	b.unpack_state(a.pack_state())
	assert_eq(b.pack_state(), a.pack_state(), "re-pack must be byte-identical")
	assert_eq(b.hero.subtile, a.hero.subtile, "hero subtile")
	assert_eq(b.hero.has_key, true, "has_key")
	assert_eq(b.crates.size(), 2, "crate count")
	assert_eq(b.crates[0].kind, "barrel", "crates come back in sorted-position order")
	assert_eq(b.crates[0].subtile, Vector2i(8, 4), "crate subtile")
	assert_eq(b.enemies[0].period, 14, "authored period survives")
	assert_eq(b.enemies[0].recharge, 7, "authored recharge survives")


func test_digest_is_stable_and_position_sensitive() -> void:
	var a := _fresh()
	_fill(a)
	var b := _fresh()
	_fill(b)
	assert_eq(a.state_digest(), b.state_digest(), "same state, same digest")
	assert_eq(a.state_hash(), b.state_hash(), "same state, same sha256")
	b.hero.subtile = Vector2i(4, 11)
	assert_ne(a.state_digest(), b.state_digest(), "one sub-tile step must move the digest")


func test_crate_order_in_state_does_not_change_digest() -> void:
	var a := _fresh()
	_fill(a)
	var b := _fresh()
	b.hero.subtile = Vector2i(4, 12)
	b.add_crate(Vector2i(8, 4), "barrel")
	b.add_crate(Vector2i(10, 12), "crate")
	b.add_enemy(Vector2i(10, 2), "chompah", 0, 14, 7)
	b.hero.has_key = true
	b.hero.state = SimEnums.HERO_STATE.WALKING
	assert_eq(a.state_digest(), b.state_digest(),
		"crates pack sorted (H.2), so insertion order must not matter")
