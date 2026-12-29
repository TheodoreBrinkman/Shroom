extends EnemyField
class_name WaterMotion

## The hazard half of a tick (DESIGN 7, 11.3 rule 3). A shot is a 1x1 token owned by the
## mouth that fired it; the liquid surface itself is authored terrain, never a body, so
## this file only advances live tokens.

## 7.4 canon, measured: a shot's hitbox spans two half-tiles, because at the `shot` stride
## it covers two consecutive sub-tiles inside one tick. The advance is therefore evaluated
## as a swept pair: if the two cells belong to two different bodies, the shot straddles
## them and hits nothing.
func advance() -> void:
	var occ: Occupancy = logic.occupancy
	for h in logic.hazards:
		if not h.alive:
			continue
		var cell_a := h.subtile + h.step
		var cell_b := h.subtile + h.step * maxi(h.stride, 1)
		var hit_a := _hit_token(cell_a)
		var hit_b := _hit_token(cell_b)
		if hit_a == "hero" or hit_b == "hero":
			# The hero sits in the swept pair: contact kills on this tick, and the token
			# stays at the body it hit rather than passing through it.
			logic.hero.state = SimEnums.HERO_STATE.DEAD
			continue
		if hit_a != "" and hit_b != "" and hit_a != hit_b:
			pass   # straddle: the two halves belong to different bodies, so it hits nothing
		elif hit_a != "" or hit_b != "":
			h.alive = false  # deflected by a wall, a crate or an enemy body (7.4)
			continue
		if not occ.in_field(cell_b):
			h.alive = false  # the lane's own end: exits with the lane
			continue
		h.subtile = cell_b
