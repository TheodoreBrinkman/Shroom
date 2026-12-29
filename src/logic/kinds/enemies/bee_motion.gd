extends EnemyKind
class_name BeeMotion

## 7.4 flutter: one authored waypoint of the loop per cadence tick, in order, forever.
## The waypoint index is the bee's whole memory, and it is only consumed when the move
## is legal: a refused waypoint leaves the index alone, so the loop keeps its phase
## instead of skipping the cell it wanted (7.4).

func step(e: Logic.Enemy) -> void:
	if e.loop.is_empty():
		return
	var next := (e.waypoint + 1) % e.loop.size()
	var target: Vector2i = e.loop[next]
	if not _entry_ok(e, target):
		return   # the waypoint index is not consumed, so the loop keeps its phase
	e.subtile = target
	e.waypoint = next
