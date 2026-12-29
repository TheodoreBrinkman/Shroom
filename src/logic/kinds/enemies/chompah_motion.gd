extends EnemyKind
class_name ChompahMotion

## 7.4 mouth: a static body that never moves - only its shot does. One projectile per
## mouth on screen, so the gate is the mouth's own token, not a shared count: a mouth
## cannot fire while its own fireball is aloft. The shot is a 1x1 hazard token the
## hazard half of the tick (WaterMotion) carries down the lane.

func step(e: Logic.Enemy) -> void:
	for h in logic.hazards:
		if h.alive and h.mouth == logic.enemies.find(e):
			return   # one shot per mouth on screen
	var step_dir := _lane_unit(e.dir)
	var stride := KindTable.cadence_stride("chompah")   # 2 sub-tiles per tick (rate is *)
	logic.spawn_hazard(e.subtile + step_dir, step_dir, logic.enemies.find(e), stride)
	e.last_shot_tick = logic.tick_count   # the lane is unsafe for `recharge` ticks (7.4)


## 7.4: the lane stays unsafe until the recharge window closes. Logic never consults
## this - the token itself is the hazard - the View uses it for the telegraph flash.
func lane_unsafe_ticks(e: Logic.Enemy) -> int:
	if e.last_shot_tick < 0:
		return 0
	return maxi(e.recharge - (logic.tick_count - e.last_shot_tick), 0)
