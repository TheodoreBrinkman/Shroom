extends RefCounted
class_name GiveUpGesture

## 9 (WP-6): the deliberate give-up. The dismiss key — the same Esc, or Start on a gamepad,
## that closes dialog with a single press (18) — held for one full second while inside a
## room. It works from anywhere, including a soft-lock, and it always exists.
##
## The gesture is a clock, not an input event: `feed(ms)` is driven with real elapsed
## milliseconds, the same authority Sim uses (Time.get_ticks_msec). Hero input lives in
## HeroMotion's direction queue and never touches this state, so holding a direction while
## holding the dismiss key costs nothing — "direction input does not block it" is the
## absence of a shared variable, and this file is where that stays true.
const GIVEUP_MS := 1000

var held := false
var held_ms := 0
var fired := false


func press() -> void:
	held = true


func release() -> void:
	held = false
	held_ms = 0


## Frame-driven accumulation. Only a held key accumulates; releasing clears the hold, so a
## tap (the dialog dismiss of 18) can never fire a reset by accident.
func feed(elapsed_ms: int) -> void:
	if not held:
		held_ms = 0
		return
	held_ms += maxi(elapsed_ms, 0)
	if held_ms >= GIVEUP_MS:
		fired = true


## Once fired it stays armed until the room runner takes the reset and calls reset(): the
## player is still holding the key, so a second trigger must not queue a second reset.
func ready_to_give_up() -> bool:
	return fired


func reset() -> void:
	held = false
	held_ms = 0
	fired = false
