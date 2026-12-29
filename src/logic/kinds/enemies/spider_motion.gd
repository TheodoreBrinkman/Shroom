extends EnemyKind
class_name SpiderMotion

## 7.4 hang: down the authored column one sub-tile every cadence ticks, hold at full
## extension (table default unless the room authored an override), back up at the same
## rate, hold at the top. The whole cycle is derived from the room clock, so a hold needs
## no state at all, and a blocked column stops at the deepest legal point without re-
## anchoring - the phase of the rest of the cycle is untouched.

func step(e: Logic.Enemy) -> void:
	if e.depth <= 0:
		return
	var cadence := maxi(e.period, 1)
	var hold_ticks := e.hold if e.hold > 0 else KindTable.cadence_hold("spider")
	var run := e.depth * cadence
	var cycle := 2 * run + 2 * hold_ticks
	var stage := posmod(logic.tick_count - e.armed_at_tick + e.phase, cycle)
	var offset := 0
	if stage < run:
		offset = int(stage / cadence)
	elif stage < run + hold_ticks:
		offset = e.depth
	elif stage < 2 * run + hold_ticks:
		offset = e.depth - int((stage - run - hold_ticks) / cadence)
	# A blocked column stops at the deepest legal point and waits there - it does not
	# re-anchor, so the phase of the rest of the cycle is untouched.
	while offset > 0 and not _entry_ok(e, e.anchor + Vector2i(0, offset)):
		offset -= 1
	var target := e.anchor + Vector2i(0, offset)
	if not _entry_ok(e, target):
		return
	e.subtile = target
