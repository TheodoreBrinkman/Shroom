extends Node
class_name Sim

## WP-1 (DESIGN 14.2): the one clock. Integer milliseconds only — no delta, no float
## accumulator, no variable step. Views render between the last two logic states using
## `alpha`; the speed setting is a View scale factor and never touches this file (§22).

const LOGIC_STEP := 70  # ms per logic tick (14.2, 16.2 rule 3)

signal tick_advanced(tick: int)
signal frame_interpol(alpha: float)

var tick: int = 0
var alpha: float = 0.0

var _accumulator: int = 0
var _last_ms: int = 0


func _ready() -> void:
	_last_ms = Time.get_ticks_msec()


func _process(_delta: float) -> void:
	# Time.get_ticks_msec() is the authority (moved off Engine in 4.5+); _delta unused.
	var now: int = Time.get_ticks_msec()
	feed(now - _last_ms)
	_last_ms = now


## Advance the clock by a whole number of milliseconds. Tests call this directly
## at 15/30/144 Hz and with jittered feeds; the tick count for a given total ms
## is identical either way (§22 freeze: tick count canonical at every speed).
func feed(elapsed_ms: int) -> int:
	var stepped := 0
	_accumulator += maxi(elapsed_ms, 0)
	while _accumulator >= LOGIC_STEP:
		_accumulator -= LOGIC_STEP
		tick += 1
		stepped += 1
		tick_advanced.emit(tick)
	alpha = float(_accumulator) / float(LOGIC_STEP)
	if stepped > 0:
		frame_interpol.emit(alpha)
	return stepped


## The two logic states a View lerps between. Logic keeps them; Sim only counts.
func last_two_ticks() -> Vector2i:
	var curr: int = tick
	var prev: int = maxi(tick - 1, 0)
	return Vector2i(prev, curr)


## Diagnostics for the clock test: remainder is always an integer < LOGIC_STEP.
func remainder_ms() -> int:
	return _accumulator
