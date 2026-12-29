extends EnemyField
class_name EnemyMotion

## WP-7 enemies and hazards (DESIGN 7 intro, 7.4, 11.3 rule 3, 4.5): the parent rule that
## runs the enemy half of a tick. It owns the clock gates and the ordering, and nothing
## else - each kind's motion lives in its own subclass, chosen by `EnemyKinds`, so adding
## a kind is one file plus one registry line (the split the WP-7 review asked for).
##
## Every enemy is a 2x2 body on the same fine grid and the same clock as the hero, and
## every pattern is `phase + period`: there is no RNG anywhere in this folder.
##
## One room-global clock (Logic.tick_count) drives every body's per-tick action test (7.4,
## A10). A body holds stamps (`armed_at_tick`, `last_shot_tick`), never a clock of its own,
## so "a blocked body waits and keeps its phase" needs no bookkeeping at all: the trigger
## is read from the room clock, and on a tick where the body cannot enter its next cell
## the body simply does not act. Nothing is re-synced, because nothing was left behind.
##
## Ordering (7.4 / 4.5): the hero's queued step happens first in the tick, then bodies
## move in authored declaration order - which is part of the room file and therefore part
## of the room hash (14.7): two rooms with the same bodies declared in another order are
## different rooms and can behave differently. Contact is evaluated last, after every
## participant has moved, so a would-be place-swap cannot be executed and an enemy that
## walks into the hero's footprint resolves as contact, not as a bump.
##
## Cadence numbers come from KindTable.CADENCE (7.2: one table is the single source of
## truth), so nothing in this folder contains a cadence literal - the freeze in annex H.1
## is a `solver:` bump, not an edit here.

var actors: Dictionary = {}      # pattern -> the one EnemyKind that runs it
var water := WaterMotion.new()   # the hazard half of the tick (7 / 11.3 rule 3)


func setup(owner: Logic) -> void:
	super.setup(owner)
	water.setup(owner)


## The whole enemy half of a tick. Returns true when contact killed the hero, which is
## how HeroMotion decides that the doorway cannot complete the room on this tick.
func advance() -> bool:
	# 7.4 canon frozen flag: "nothing moves before the hero's first move". The room clock
	# still runs (a bump costs time, 6), but no body evaluates until the hero has stepped.
	if not logic.hero_ever_moved:
		return false
	for i in logic.enemies.size():   # authored declaration order, not sorted, not hashed
		_advance_body(logic.enemies[i])
	water.advance()
	return _contact()


func _advance_body(e: Logic.Enemy) -> void:
	if not e.armed:
		# 7.4 dormancy: motion AND phase are frozen until the wake trigger, and an armed
		# body starts its clock at the first armed tick - never at room load, or a proof
		# would depend on how long the player spent collecting the key (Pillar 1).
		if logic.hero.has_key:
			e.armed = true
			e.armed_at_tick = logic.tick_count
		return
	var cadence := maxi(e.period, 1)
	if (logic.tick_count - e.armed_at_tick + e.phase) % cadence != 0:
		return
	var actor := _actor_for(e.pattern)
	if actor == null:
		return   # 7.3: a `future` kind parses, and the validator refuses to build it
	actor.step(e)


## One instance per pattern, built by the registry and pointed at this room. A body's
## memory is never here: `heading`, `waypoint`, `lob_side` and the stamps all live on
## Logic.Enemy, which is what keeps the pack bytes of 14.3 honest across resets.
func _actor_for(pattern: String) -> EnemyKind:
	if actors.has(pattern):
		return actors[pattern]
	var actor: EnemyKind = EnemyKinds.make(pattern)
	if actor == null:
		return null
	actor.setup(logic)
	actors[pattern] = actor
	return actor


## The View's telegraph for a mouth's lane (7.4). The arithmetic belongs to the kind that
## fires, so the parent only forwards: a kind that fires nothing answers 0.
func lane_unsafe_ticks(e: Logic.Enemy) -> int:
	var actor := _actor_for(e.pattern)
	if actor == null:
		return 0
	return actor.lane_unsafe_ticks(e)


## 7 rule 1: contact is hero footprint intersect body footprint, checked after every
## participant has moved this tick, with a body read as a full tile so a straddle counts
## (rule 2). Rule 3, the place-swap, needs no separate test: the hero's own step is refused
## by the live occupancy mark, so a trade of places cannot be executed at all - and if the
## enemy arrives at the hero anyway, this same test calls it contact, never a bump.
func _contact() -> bool:
	var hero := logic.hero.subtile
	for e: Logic.Enemy in logic.enemies:
		if _touch(hero, e.subtile):
			logic.hero.state = SimEnums.HERO_STATE.DEAD
			return true
	for h in logic.hazards:
		if not h.alive:
			continue
		if h.subtile.x >= hero.x and h.subtile.x <= hero.x + 1 \
				and h.subtile.y >= hero.y and h.subtile.y <= hero.y + 1:
			logic.hero.state = SimEnums.HERO_STATE.DEAD
			return true
	return false
