extends McpTestSuite

## WP-1 freeze: tick count is canonical at every feed rate and speed setting (22).
## Drives Sim directly through feed(ms) — no rendering, no real time.

func suite_name() -> String:
	return "clock"


func _total_for(sim: Sim, budgets: Array[int]) -> Dictionary:
	var emitted := {"n": 0}  # dict captures by reference; a bare int would be copied
	sim.tick_advanced.connect(func(_tick: int) -> void: emitted.n += 1)
	for ms in budgets:
		sim.feed(ms)
	return {
		"tick": sim.tick,
		"remainder": sim.remainder_ms(),
		"emitted": emitted.n,
		"alpha": sim.alpha,
	}


func _budgets(base_ms: int, total_ms: int) -> Array[int]:
	## Jittered frame budgets around one divisor, summing to exactly total_ms.
	var out: Array[int] = []
	var remaining := total_ms
	var i := 0
	while remaining > 0:
		var ms: int = base_ms + (i % 2)
		ms = mini(ms, remaining)
		out.append(ms)
		remaining -= ms
		i += 1
	return out


func test_clock_logic_step_is_integer_70() -> void:
	var sim := Sim.new()
	track(sim)
	assert_eq(Sim.LOGIC_STEP, 70, "LOGIC_STEP is 70 integer ms (14.2)")
	assert_eq(sim.remainder_ms(), 0, "fresh clock holds no remainder")
	assert_eq(sim.tick, 0, "fresh clock starts at tick 0")


func test_clock_ticks_match_total_ms_exactly() -> void:
	var sim := Sim.new()
	track(sim)
	# 2500 ms of game time = 35 steps of 70 ms, 50 ms left over.
	sim.feed(500)
	sim.feed(500)
	sim.feed(500)
	sim.feed(500)
	sim.feed(500)
	assert_eq(sim.tick, 35, "2500 ms / 70 ms step")
	assert_eq(sim.remainder_ms(), 50, "leftover stays under one step")
	assert_true(sim.alpha >= 0.0 and sim.alpha < 1.0, "alpha stays in [0,1)")


func test_clock_tick_count_is_feed_rate_invariant() -> void:
	const TOTAL_MS := 7000
	# 15 Hz (~66/67 ms), 30 Hz (~33/34 ms), 144 Hz (~6/7 ms): same total, same ticks.
	var slow := _total_for(_fresh(), _budgets(66, TOTAL_MS))
	var mid := _total_for(_fresh(), _budgets(33, TOTAL_MS))
	var fast := _total_for(_fresh(), _budgets(6, TOTAL_MS))
	assert_eq(slow.tick, 100, "7000 ms / 70 ms step at 15 Hz")
	assert_eq(mid.tick, slow.tick, "30 Hz agrees with 15 Hz")
	assert_eq(fast.tick, slow.tick, "144 Hz agrees with 15 Hz")
	assert_eq(mid.remainder, slow.remainder, "remainder agrees too")
	assert_eq(fast.remainder, slow.remainder, "remainder agrees too")
	assert_eq(slow.emitted, slow.tick, "tick_advanced fired once per step")


func test_clock_alpha_is_bounded_under_jitter() -> void:
	var sim := _fresh()
	for ms in _budgets(6, 7000):
		sim.feed(ms)
		assert_true(sim.alpha >= 0.0 and sim.alpha < 1.0, "alpha bounded after each feed")
		assert_true(sim.remainder_ms() < Sim.LOGIC_STEP, "accumulator never reaches a step")


func test_clock_negative_and_zero_feed_never_rewind() -> void:
	var sim := _fresh()
	sim.feed(300)
	var before: int = sim.tick
	var before_rem: int = sim.remainder_ms()
	sim.feed(-9999)
	sim.feed(0)
	assert_eq(sim.tick, before, "clock never runs backwards")
	assert_eq(sim.remainder_ms(), before_rem, "remainder unchanged by junk feeds")


func _fresh() -> Sim:
	var sim := Sim.new()
	track(sim)
	return sim
