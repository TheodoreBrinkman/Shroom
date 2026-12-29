extends RefCounted
class_name HeroMotion

## WP-4 movement (DESIGN 4.1-4.5, 3.4): the hero's step rules plus the render blend.
##
## One Sim tick (LOGIC_STEP = 70 ms) is exactly one sub-tile step (3.4: 0.070 s per half
## tile, 0.140 s per tile), so "advance one step" is the tick unit, and the four parity
## classes of 3.1 are the reachable states 4.1 promises rather than animation frames.
##
## Input-lead (4.5, 23 item 5) — the frozen decision: the logic sub-tile changes at step
## START; only the render trails behind. Hazard/enemy contact tests (WP-7) read
## `hero.subtile`, never render_pos(). Death is anchored to render position (9).

const STEP_MS := 70           # 3.4: one sub-tile step
const TILE_MS := 140          # 3.4: two steps = one tile
const FLASH_MS := 350         # 3.4: hurt flash; does not pause the simulation
const DEATH_MS := 450         # 3.4: death animation, then room reset (WP-6)
const NUDGE_SUBTILES := 0.25  # 4.2 BLOCKED "1 step nudge": render-only, logic never moves

enum BLOCK { NONE, FRAME, WALL, LIQUID, CRATE, BODY, DOOR }

var logic: Logic
var hero: Logic.Hero
var push_rule := CrateMotion.new()   # WP-5 (5.1-5.3): the crate side of a hero step
var enemy_rule := EnemyMotion.new()  # WP-7 (7 intro, 7.4): bodies, hazards, contact

var step_dir := -1               # -1 = no step in flight (4.2 IDLE)
var step_from := Vector2i.ZERO
var step_to := Vector2i.ZERO
var blocked_reason := BLOCK.NONE
var queue: Array[int] = []       # 4.3 input buffer, max 2 queued turns
var is_arc := false              # this step is a blended half-corner (4.4)
var arc_a := 0.0                 # radians at this step's arc entry
var arc_b := 0.0                 # radians at this step's arc exit
var arc_pivot := Vector2.ZERO    # the corner sub-tile both halves turn about
var has_resume := false          # previous step left an arc half to continue
var resume_angle := 0.0
var resume_pivot := Vector2.ZERO
var last_dir := -1
var bump_dir := -1               # direction of a BLOCKED nudge, for render only


func setup(owner: Logic) -> void:
	logic = owner
	hero = owner.hero
	push_rule.setup(owner)
	enemy_rule.setup(owner)
	step_from = hero.subtile
	step_to = hero.subtile


## 4.3: input arrives as a queued turn. Cap at 2 so a mashed key never builds a backlog
## of latent moves that outlives the player's intent.
func press(dir: int) -> void:
	if dir < 0 or dir > 3:
		return
	if queue.size() > 0 and queue[queue.size() - 1] == dir:
		return  # a held key is one step per tick, not a queue pile-up
	if queue.size() >= 2:
		return
	queue.append(dir)


## 4.5: occupancy is rebuilt from the body list every tick (not patched), with the hero
## excluded — a step's target footprint legally overlaps the hero's own current footprint,
## which is what any half-tile step does.
func sync_occupancy() -> void:
	var occ: Occupancy = logic.occupancy
	occ.clear_marks()
	for crate: Logic.Crate in logic.crates:
		occ.mark(crate.subtile, 2)
	for enemy: Logic.Enemy in logic.enemies:
		occ.mark(enemy.subtile, 3)
	for h in logic.hazards:
		# 7.4: the shot is a 1x1 hazard token in the same grid, so the hero reads it as a
		# blocker without bumping or pushing it - no parallel collision path (A4).
		if h.alive:
			occ.mark_cell(h.subtile, 4)


## One step per tick. Reads the queue at step start (4.3), moves the logic position
## immediately (4.5), and leaves the shape of the path to render_pos() (4.4).
## Returns true only when the hero's logic position actually changed.
##
## WP-5: the hero step resolves first, then ice crates that have taken contact keep
## sliding (5.3). Ordering matters for determinism — a crate never moves twice in one
## tick, and the crate that just took its contact step is skipped by the slide pass.
##
## WP-6: the same tick also carries the room tally (`tick_count`, `moves_used`) and the
## key pickup, both read from `logic` so the room clock and the ROOM_COMPLETE card have
## exactly one source. Returns true only when the hero's logic position actually changed.
##
## WP-7: the enemy half of the tick runs here, after the hero's queued step of the same
## tick (4.5 / 7.4). Contact resolves to death, and death owns the clock, so an aligned
## doorway on that same tick does not complete the room.
func tick() -> bool:
	sync_occupancy()
	logic.tick_count += 1
	if hero.state == SimEnums.HERO_STATE.DEAD:
		step_dir = -1
		is_arc = false
		return false                      # death owns the clock until the room resets
	push_rule.last_pushed = -1
	var moved := _step_hero()
	if moved:
		logic.moves_used += 1
		logic.hero_ever_moved = true      # 7.4: nothing moves before the hero's first move
	_collect_key()
	_paint_frost()
	if enemy_rule.advance():
		return moved   # contact killed the hero: the doorway cannot complete the room now
	if _stands_in_open_door():
		# 6: fires on the tick the hero lands aligned in an unlocked doorway, after the
		# tally has taken this step — Logic's own guard makes a second call a no-op.
		logic.complete_room()
	_slide_ice()
	return moved


## 7: a `frost` body paints `i` wherever the hero has walked. The paint is simulation
## state, not terrain data (13) - which is why WP-6 reset purity already asserts the
## floor glyph again after RESET, and why nothing here is packed.
func _paint_frost() -> void:
	if not logic.frost_present:
		return
	for sub: Vector2i in logic.occupancy.footprint(hero.subtile):
		if not logic.occupancy.in_field(sub):
			continue
		var idx := (sub.y >> 1) * logic.width_tiles + (sub.x >> 1)
		if logic.terrain[idx] == 46:   # "." only: ice, liquid and walls are never painted
			logic.terrain[idx] = 105  # "i"


## 6: the hero can only be standing coincident with the door by having stepped in legally
## while unlocked, so this is the whole condition — no event memory is needed.
func _stands_in_open_door() -> bool:
	if not logic.door_present:
		return false
	return logic.door.subtile == hero.subtile and hero.has_key


func _slide_ice() -> void:
	for i in logic.crates.size():
		if i == push_rule.last_pushed:
			continue   # its contact step is already this tick's advance
		push_rule.slide_step(logic.crates[i])


## 6: the key is taken when the hero's footprint *overlaps* the key's footprint — a half-tile
## graze is enough, unlike the door, which demands exact coincidence. Taking it is not an
## event that needs its own state: `has_key` is already packed in the inventory mask.
## The key is never marked in occupancy, so it is walkable floor before and after (§6).
func _collect_key() -> void:
	if not logic.key_present or logic.key.taken:
		return
	var k := logic.key.subtile
	if absi(k.x - hero.subtile.x) < 2 and absi(k.y - hero.subtile.y) < 2:
		logic.key.taken = true
		hero.has_key = true


func _step_hero() -> bool:
	if queue.is_empty():
		step_dir = -1
		is_arc = false
		has_resume = false
		hero.state = SimEnums.HERO_STATE.IDLE
		step_from = hero.subtile
		step_to = hero.subtile
		return false
	step_dir = queue[0]
	queue.remove_at(0)
	hero.dir = step_dir
	step_from = hero.subtile
	step_to = step_from + _delta(step_dir)
	var reason: int = _blocked_reason(step_to)
	if reason == BLOCK.CRATE:
		# WP-5 (5.1): a crate in the way is a contact decision, not a hard stop. Aligned,
		# touching and pressing -> both bodies advance one sub-tile; anything else is the
		# 5.1 bump, which is the same BLOCKED nudge 4.2 already draws.
		if push_rule.resolve_contact(step_from, step_dir) == CrateMotion.RESOLVE.PUSH:
			reason = BLOCK.NONE
	var pushed := reason == BLOCK.NONE and push_rule.last_pushed >= 0
	if reason != BLOCK.NONE:
		# 11.3 rule 3: `lava_row` and `water_row` are one code path with a lethal flag. The
		# refusal is identical; only the consequence differs, and it comes from the flag on
		# the terrain row, not from a second kind or a second collision branch.
		if reason == BLOCK.LIQUID and _liquid_is_lethal(step_to):
			hero.state = SimEnums.HERO_STATE.DEAD
			blocked_reason = reason
			bump_dir = -1
			is_arc = false
			has_resume = false
			step_to = step_from
			return false
		# 4.2 BLOCKED: 1-step nudge + bump, then idle. Logic position does not move.
		blocked_reason = reason
		bump_dir = step_dir
		is_arc = false
		has_resume = false
		step_to = step_from
		hero.state = SimEnums.HERO_STATE.BLOCKED
		return false
	_plan_arc(step_dir)
	hero.subtile = step_to
	hero.state = SimEnums.HERO_STATE.PUSHING if pushed else SimEnums.HERO_STATE.WALKING
	last_dir = step_dir
	return true


## 4.1: legal iff the 2x2 footprint entered is free — in the field, no wall sub-tile, no
## liquid sub-tile, no locked door and no other body's footprint. Crates read as CRATE
## here: WP-5's contact rule turns the aligned case into PUSHING, WP-8's passage power-ups
## (temp_key, pogo) are what open the rest.
func step_legal(target: Vector2i) -> bool:
	return _blocked_reason(target) == BLOCK.NONE


func _blocked_reason(target: Vector2i) -> int:
	var occ: Occupancy = logic.occupancy
	if not occ.in_top_left_range(target):
		return BLOCK.FRAME
	for sub: Vector2i in occ.footprint(target):
		match logic.tile_at(sub.x >> 1, sub.y >> 1):
			"#":
				return BLOCK.WALL
			"~", "v":
				return BLOCK.LIQUID
	var blocker: int = occ.blocker_at(target)
	if blocker == 2:
		return BLOCK.CRATE
	if blocker != 0:
		return BLOCK.BODY
	var door_block := _door_block(target)
	if door_block != BLOCK.NONE:
		return door_block
	return BLOCK.NONE


## 11.3 rule 3: both liquids are a stop (5.2 treats liquid as a body, so a crate can never
## be pushed into either); only a lethal row also kills the hero. The flag lives on the
## terrain row in KindTable, so `~` stays a stop and `v` becomes instant death.
func _liquid_is_lethal(target: Vector2i) -> bool:
	for sub: Vector2i in logic.occupancy.footprint(target):
		var glyph := logic.tile_at(sub.x >> 1, sub.y >> 1)
		if glyph == "~" or glyph == "v":
			if KindTable.is_lethal_terrain(glyph):
				return true
	return false


## 6: the doorway carries two rules, and the shape of the test follows from the second one.
## The hero steps one sub-tile at a time, so any footprint that reaches the doorway overlaps
## it — blocking on overlap would make the door unreachable forever. The door therefore
## tests *exact coincidence* only: the coincident cell is refused while locked (the key is
## what opens it) and is the room's end while unlocked. A half-tile graze of the doorway is
## ordinary floor, and it never completes the room. That is the mirror image of the key,
## which is taken on any overlap.
func _door_block(target: Vector2i) -> int:
	if not logic.door_present:
		return BLOCK.NONE
	if logic.door.subtile != target:
		return BLOCK.NONE                        # a graze is floor, never an entrance
	if not hero.has_key:
		return BLOCK.DOOR                        # locked
	return BLOCK.NONE                            # unlocked + aligned: the room is over


func _delta(dir: int) -> Vector2i:
	match dir:
		SimEnums.DIR.N:
			return Vector2i(0, -1)
		SimEnums.DIR.E:
			return Vector2i(1, 0)
		SimEnums.DIR.S:
			return Vector2i(0, 1)
		SimEnums.DIR.W:
			return Vector2i(-1, 0)
	return Vector2i.ZERO


## 4.4 the hard requirement. A corner is ONE quarter arc of radius 1 sub-tile about the
## corner sub-tile (the lattice point the turn happens at), split across the two steps
## that straddle it: the step arriving at the corner draws the first half, the step
## leaving it draws the second half. Both halves share the pivot and the join angle, so
## the turn is consumed *during* the current step (4.3): no dwell frame at the corner,
## |Δrender| per step is the 45° chord 0.765 sub-tiles (under 1, so nothing snaps), and
## velocity is never zero. Chained turns (a new turn queued while still mid-arc) finish
## the incoming arc and then pivot at the lattice point instead of filleting that next
## corner — still continuous and zero-pause, but one sharp corner per chain. Logged in
## PLAN for the view milestone (WP-14) to revisit.
func _plan_arc(dir: int) -> void:
	var next_dir := -1
	if not queue.is_empty():
		next_dir = queue[0]
	var will_turn := next_dir != -1 and next_dir != dir
	var entry_in := has_resume
	is_arc = entry_in or will_turn
	if not is_arc:
		has_resume = false
		return
	if entry_in:
		arc_a = resume_angle
		arc_pivot = resume_pivot
	else:
		arc_a = _entry_angle(dir)
		arc_pivot = Vector2(step_to)
	if will_turn and not entry_in:
		arc_b = _rot_mid(arc_a, _exit_angle(next_dir))
		resume_angle = arc_b
		resume_pivot = arc_pivot
		has_resume = true
	else:
		# Second half of an incoming arc, or a first half with no turn queued: land on
		# the lattice point the arc was heading for.
		arc_b = _exit_angle(dir)
		resume_angle = arc_b
		resume_pivot = arc_pivot
		has_resume = false


## The angle, measured about the corner, of where the arc starts: the step's own entry
## point, which is the corner minus the travel direction.
func _entry_angle(dir: int) -> float:
	return wrapf(_angle(dir) + PI, -PI, PI)


func _exit_angle(dir: int) -> float:
	return _angle(dir)


## Direction vector -> angle in radians, in screen space (y grows downward).
func _angle(dir: int) -> float:
	return Vector2(_delta(dir)).angle()


## Unit vector for an angle, the same screen-space convention as _angle.
func _polar(angle: float) -> Vector2:
	return Vector2(cos(angle), sin(angle))


## Midpoint of the shortest rotation from a to b, in radians.
func _rot_mid(a: float, b: float) -> float:
	return a + _shortest(a, b) * 0.5


func _shortest(a: float, b: float) -> float:
	return wrapf(b - a, -PI, PI)


## 4.4 acceptance rules 1 and 2: |Δrender| never exceeds one sub-tile per step, and
## render_pos is continuous across the step boundary (an arc's exit angle is the next
## step's entry angle, so distance(prev_end, next_start) == 0 by construction).
func render_pos(sub_t: float) -> Vector2:
	var t: float = clampf(sub_t, 0.0, 1.0)
	if hero.state == SimEnums.HERO_STATE.BLOCKED:
		# Nudge out and back within the step; ends exactly on the old position.
		var e: float = sin(t * PI) * NUDGE_SUBTILES
		return Vector2(step_from) + Vector2(_delta(bump_dir)) * e
	if is_arc:
		return arc_pivot + _polar(lerpf(arc_a, arc_b, t))
	# Straight step. A reversal (4.4 rule 4) stays a straight step between two lattice
	# points, so the position never rubber-bands past the sub-tile boundary.
	return Vector2(step_from).lerp(Vector2(step_to), t)


func blocked_reason_now() -> int:
	return blocked_reason


func is_idle() -> bool:
	return step_dir == -1 and queue.is_empty()
