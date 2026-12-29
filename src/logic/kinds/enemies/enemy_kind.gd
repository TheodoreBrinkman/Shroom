extends EnemyField
class_name EnemyKind

## 7.4: the shape every kind subclass implements - one call per tick the body is due to
## act, and the body it was given is the only state it reads or writes (besides the room).
## The base does nothing: a registered kind whose behaviour is not implemented yet (7.3
## `future` rows) is never reached, and a subclass that cannot enter its next cell simply
## returns, which is what "waits, keeping phase" means here.
func step(e: Logic.Enemy) -> void:
	pass


## 7.4 presentation hook: how many more ticks the lane stays unsafe after a shot. The
## token itself is the hazard, so Logic never consults this; the View telegraph does.
## Kinds that fire nothing answer 0; the mouth that fires overrides it.
func lane_unsafe_ticks(e: Logic.Enemy) -> int:
	return 0
