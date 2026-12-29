extends EnemyKind
class_name LobberMotion

## 7.4 arc: an arc is one tick of logic, and only the landing footprint is ever occupied.
## Mid-arc cells are therefore never dangerous and never blocked: the test is the landing
## alone, which is also why a blocked landing makes the body wait instead of dropping
## through - the side it will try again is unchanged, so the phase holds (7.4).

func step(e: Logic.Enemy) -> void:
	var target := e.seg_b if e.lob_side == 0 else e.seg_a
	if not _entry_ok(e, target):
		return
	e.subtile = target
	e.lob_side = 1 - e.lob_side
