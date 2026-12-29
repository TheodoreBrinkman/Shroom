extends RefCounted
class_name KindTable

## WP-2 skeleton of the one shared table DESIGN 7.2/13 demands: id, glyph, params,
## `status in {live, future}`. 23 item 11: a `future` row parses without error and warns,
## so an older client reading a newer room never silently drops a body.
##
## Terrain glyphs and entity kinds both live here, because 13 says one table feeds the
## editor palette, the parser and the validator.


const STATUS_LIVE := "live"
const STATUS_FUTURE := "future"

# glyph -> {id, status}. Terrain lives in the grid block only (13: entities carry half-offsets).
const TERRAIN := {
	".": {"id": "floor", "status": STATUS_LIVE},
	"#": {"id": "wall", "status": STATUS_LIVE},
	"~": {"id": "water", "status": STATUS_LIVE, "lethal": false},
	"l": {"id": "lily", "status": STATUS_LIVE, "lethal": false},
	"i": {"id": "ice", "status": STATUS_LIVE, "lethal": false},
	"v": {"id": "lava", "status": STATUS_LIVE, "lethal": true},
	"f": {"id": "flower", "status": STATUS_FUTURE},
	"s": {"id": "sand", "status": STATUS_FUTURE},
	">": {"id": "arrow", "status": STATUS_FUTURE},
	"c": {"id": "crumble", "status": STATUS_FUTURE},
}

# Entity kinds: the only way to place a body. `params` are the authored key=value pairs.
const ENTITIES := {
	"hero": {"params": ["dir"], "status": STATUS_LIVE},
	"crate": {"params": ["kind"], "status": STATUS_LIVE},
	"key": {"params": [], "status": STATUS_LIVE},
	"door": {"params": ["dir"], "status": STATUS_LIVE},
	"boulder": {"params": [], "status": STATUS_LIVE},
	"statue": {"params": [], "status": STATUS_LIVE},
	"bee": {"params": ["dir", "phase", "loop"], "status": STATUS_LIVE},
	"patrol": {"params": ["a", "b", "phase", "speed"], "status": STATUS_LIVE},
	"spider": {"params": ["phase", "depth", "hold"], "status": STATUS_LIVE},
	"lobber": {"params": ["a", "b", "phase", "n"], "status": STATUS_LIVE},
	"chompah": {"params": ["dir", "phase", "period", "recharge", "armed_after_key"], "status": STATUS_LIVE},
	"temp_key": {"params": [], "status": STATUS_LIVE},
	"frost": {"params": [], "status": STATUS_LIVE},
	# 11.3 rule 3: `water_row` and `lava_row` are one kind with a flag, so there is no
	# `lava_row` row here. The glyphs `~` / `v` are how a row is authored in `grid:`;
	# this row is what the entity table calls the same code path.
	"water_row": {"params": ["lethal"], "status": STATUS_LIVE},
	"shot": {"params": [], "status": STATUS_FUTURE},
	"egg": {"params": [], "status": STATUS_FUTURE},
	"warp": {"params": [], "status": STATUS_FUTURE},
	# 7.3 / 23 item 11: canon-faithful kinds the parser must accept and the validator
	# must refuse to build, so they are rows with `status = future`, not missing entries.
	"snakey": {"params": ["phase"], "status": STATUS_FUTURE},	#rename 'blocker'
	#"leeper": {"params": ["phase"], "status": STATUS_FUTURE},	#rename 'sleeper'
	#"gol": {"params": ["phase", "shot_speed"], "status": STATUS_FUTURE},	#rename 'shooter'
	"skull": {"params": ["phase"], "status": STATUS_FUTURE},	#rename 'hunter'
	"alma": {"params": ["phase"], "status": STATUS_FUTURE},		#rename 'chaser'
	"rocky": {"params": ["phase"], "status": STATUS_FUTURE},	#rename 'pusher'
	"medusa": {"params": ["dir"], "status": STATUS_FUTURE},		#rename 'watcher'
	"don_medusa": {"params": ["phase", "speed"], "status": STATUS_FUTURE},	#rename 'walker'
	"moby": {"params": ["phase"], "status": STATUS_FUTURE},		#rename 'puller'
}

# 7.2: the cadence table is part of the kind table, so the parser (13), the validator (15)
# and the solver (14.5/14.7) all read the same numbers. WP-7 freeze: these are the only
# cadence constants; a later emulator measurement is a `solver:` bump (23 item 10), never
# a second copy here or in src/sim.
#
# `ticks` is the LOGIC_STEP stride at which a body acts ((tick + phase) mod ticks == 0,
# 7.4); `frames` is the canon NES figure annex H.1 cites for the same body (8 frames/sub-tile
# = 133 ms = 2 ticks at LOGIC_STEP = canon `walk`), kept so the ladder's 1:2:4:8 reading
# stays checkable.
const CADENCE := {
	"patrol": {"ticks": 2, "frames": 8},        # 7.4: walk default; speed=4 is the push rate
	"bee": {"ticks": 7},                      # 7.4: one authored waypoint every 7 ticks
	"spider": {"ticks": 6, "hold": 20},       # 7.4: down a column, hold at full extension
	"lobber": {"ticks": 16},                    # 7.4: arcs between two authored positions
	"chompah": {"ticks": 28, "stride": 2, "recharge": 14},   # 7.4: fire, 1x1 shot, lane
	# Canoncial Lolo enemies for compatibility
	"snakey": {"ticks": 12},
	#"leeper": {"ticks": 12},
	#"gol": {"ticks": 12},
	"skull": {"ticks": 10},
	"alma": {"ticks": 10},
	"rocky": {"ticks": 10},
	"medusa": {"ticks": 1},
	"don_medusa": {"ticks": 9},
	"moby": {"ticks": 12},
}

# `crate kind=` sub-kinds (13). Unknown sub-kind is a parse error, not a silent default.
const CRATE_KINDS := {
	"crate": STATUS_LIVE,
	"barrel": STATUS_LIVE,
	"ice": STATUS_LIVE,
	"spiked": STATUS_LIVE,
}


static func terrain_status(glyph: String) -> String:
	if not TERRAIN.has(glyph):
		return "unknown"
	return TERRAIN[glyph]["status"]


static func entity_status(kind: String) -> String:
	if not ENTITIES.has(kind):
		return "unknown"
	return ENTITIES[kind]["status"]


static func is_known_entity(kind: String) -> bool:
	return ENTITIES.has(kind)


static func entity_params(kind: String) -> Array:
	if not ENTITIES.has(kind):
		return []
	return ENTITIES[kind]["params"]


static func is_known_terrain(glyph: String) -> bool:
	return TERRAIN.has(glyph)


## 11.3 rule 3: water and lava are the same code path; only the flag differs. Callers ask
## this instead of matching a glyph literal, so the two liquids cannot drift apart.
static func is_lethal_terrain(glyph: String) -> bool:
	if not TERRAIN.has(glyph):
		return false
	return TERRAIN[glyph].get("lethal", false) == true


## The per-kind cadence row (7.4). Empty dict = the kind has no cadence (hero, crate, key).
static func cadence(kind: String) -> Dictionary:
	return CADENCE.get(kind, {})


## Stride in ticks at which this kind acts. 0 = no cadence, so the caller never moves it.
static func cadence_ticks(kind: String) -> int:
	return int(CADENCE.get(kind, {}).get("ticks", 0))


static func cadence_hold(kind: String) -> int:
	return int(CADENCE.get(kind, {}).get("hold", 0))


static func cadence_stride(kind: String) -> int:
	return int(CADENCE.get(kind, {}).get("stride", 1))
