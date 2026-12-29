extends EnemyKind
class_name PatrolMotion

## 7.4 walk: one sub-tile per cadence tick along the authored segment a -> b, reversing
## at the ends. The ends are read as positions, not as a bounce counter, which keeps the
## pattern a pure function of the room clock: nothing is counted, so a body refused by
## the entry gate simply waits where it was and its phase is untouched (7.4).

func step(e: Logic.Enemy) -> void:
	if e.heading == Vector2i.ZERO:
		e.heading = _unit_toward(e.subtile, e.seg_b)
	var target := e.subtile + e.heading
	if not _entry_ok(e, target):
		return   # waits, keeping phase
	e.subtile = target
	# Reverses at the ends of the authored segment.
	if e.subtile == e.seg_b or e.subtile == e.seg_a:
		e.heading = -e.heading
