# Design Document — **Shroom!**

A top-down, 2D, pixel-art, grid-locked puzzle game in the lineage of *Adventures of Lolo*,
starring a **mushroom hero** (a Hoplo-flavoured forager) who pushes crates across a room to
fetch a key and unlock a door.

Engine: **Godot 4.8**. Assets: **Kenney "Cute Fantasy"** (CC0). Technical sections assume
**GDScript**; see [Assumptions](#24-assumptions-to-confirm).

Document status: normative spec. Sections marked **[M0]**…**[M4]** map to implementation milestones.

---

## How to use this document (implementation handoff)

When implementing, these are the load-bearing rules — a change to any of them is a design change,
so re-read the section that defines it:

| # | Rule | Defined in |
|---|---|---|
| 1 | One simulation grid: **sub-tile = 8 px**, every body is a **2 × 2 sub-tile** footprint at 16 px | §3.1 |
| 2 | Collision is footprint overlap of sub-tile sets, never "same tile" | §4.1 |
| 3 | Push needs **contact** (`d == PUSH_CONTACT`) **and** full alignment; **one crate at a time**, no pull | §5.1 / §5.2 |
| 4 | Corners blend with no pause and no zero-velocity frame | §4.4 |
| 5 | Enemy threat is a rhythm: `period`/`recharge`; twitch rooms are legal from world 3 | §10.1 |
| 6 | Simulation is a pure function of `(room_file, input stream, tick)`; integer state only | §16.2 |
| 7 | Room size comes from the §3.3 palette, never a fixed 15×15; rendering needs integer `K ≥ 2` | §3.3 / §15 |
| 8 | Solvability is **authored**: every shipped room carries a `proof:` bound to `room_hash`; any edit to any line invalidates it | §14.7 / §15 |
| 9 | No undo: the only reversal is the **room restart** (death or give-up), which restores the room completely and never touches pack progress | §5.4 / §9 |
| 10 | No clock on checking a room, but a room **must be solved** before it can be published or shared | §14.7 / §12.3 |
| 11 | Consistency: behaviour depends on kind id + authored parameters only, never on room, world, pack or theme | §7.2 |

Suggested Godot skeleton, matching §14.1:

```
project.godot                # window/stretch/mode="viewport", scale_mode="integer"
src/Main.gd
src/GameMode.gd
src/Room/{Logic.gd, Sim.gd, View.gd, RoomHost.gd}
src/Sim/{Recorder.gd, Ghost.gd}
src/Validate/{Solver.gd, Rules.gd}
src/RoomHost/{Parser.gd}      # §13 text format
themes/<name>/{terrain.png, props.png, bodies.png, meta.json}
locales/<lang>/strings.json
```

Out of scope for v1: cooperative rooms (§20), servers/accounts (§24), C# (§23).

---

## 1. Overview

| | |
|---|---|---|
| Genre | Sokoban-adjacent sliding-puzzle + hazard-avoidance ("Lolo-like") |
| Perspective | Top-down, fixed screen, no camera movement, no scrolling |
| Core verb | Walk in orthogonal straight lines; push crates only when touching them, squarely aligned |
| Core goal | Reach the key, then reach the door. Door opens → next room. |
| Core tension | Crates are the only thing you can move, and you are also fragile: enemies punish mistakes |
| Session unit | A "room" = one puzzle. A "pack" = an ordered set of rooms. |
| Failure unit | Death or soft-lock → give-up restarts the room completely from scratch; pack progress is untouched (Lolo's "Uh-oh" retry, §5.4 / §9) |

The fantasy: a small mushroom forager in a garden room, shoving crates and barrels out of
the way to grab a golden key and open a cottage door.

---

## 2. Design pillars

1. **Checking a room has no clock; publishing one does have a gate.** The author may spend as long as
   needed to examine a room — no timer, no deadline, the solver may run as long as the author wants —
   but a room **must be solved** before it can be published. Nothing ships, is shared, or is rated
   without a current proof (§14.7 / §12.3). The reason this is affordable is that a solver can see the
   whole room: no hidden state, no fog, no off-screen machinery.
2. **Undo is cheap and total.** There is no undo except a give-up that restarts the room; the restart
   returns the room **completely** to its starting state, and progress through the level set is never
   lost. Soft-locks may well be common — they are affordable precisely because the reset is both total
   and cheap (§5.4 / §9).
3. **One rule, felt precisely.** The push rule is the entire identity of the game. It must read
   instantly through the animation, not through a tutorial.
4. **Movement is the toy.** The half-tile glide and corner blending are meant to be pleasant on their
   own; nothing about the feel may introduce acceleration stutter or a "hitch" at corners.
5. **Players can author rooms.** The editor and the share format are first-class features, not an
   afterthought.
6. **A run is reproducible.** Every attempt is an input stream that replays identically (§16); if a
   change to the engine breaks that, it is a bug, not a refactor.
7. **Consistency.** Every object — crate, key, door, terrain, power-up, enemy, projectile — behaves
   **identically in every room, world, pack and theme** (§7.2). Difficulty comes from which objects are
   present and how they are placed, never from an object changing its mind. Once the player learns what
   something does, it stays true for the rest of the game.

---

## 3. Playfield and coordinate system

### 3.1 One grid, one body size

A single spatial resolution, and **every entity has the same apparent size**:

| Unit | Value | Role |
|---|---|---|
| **Tile** | **16 px** | the apparent size of *everything*: hero, crates, keys, power-ups, enemies, door, wall stamps |
| **Sub-tile** | **8 px = ½ tile** | the grid resolution; all positions are sub-tile coordinates |

A tile-sized body occupies **2 × 2 sub-tiles**, so hero and crate both look exactly one tile big,
and *both* may come to rest at any sub-tile — fully over one tile, half over two adjacent tiles, or
a quarter of four tiles. A room of `W × H` tiles is `2W × 2H` sub-tiles.

Consequences the design must respect:

- **Collision is footprint overlap**, not "same cell". A step is legal iff the 2 × 2 sub-tile footprint
  it enters is free of wall sub-tiles and of every other body's footprint.
- **Pushable bodies are not lattice-pinned.** A crate can finish a push on a half-tile offset, because
  a push advances the crate one sub-tile per step — the same cadence as the hero.
- The **contact rule (§5.1) is therefore a measured relation in sub-tiles** — touching means
  `d == PUSH_CONTACT`, never a congruence of tile indices. Re-derive it any time you change a rule:
  see §5.1.
- Half positions appear only where the overlap is legal: never half-inside a wall, a water sub-tile, or
  another crate. In practice this means straddling happens in open floor and while lining up for a
  push — which is a genuine mechanical tool, not a cosmetic artefact.
- Authoring splits the same way (§13): **terrain in tile units**, so humans keep writing 15×13-style
  grids; **bodies in sub-tile coordinates**, so a crate, hero, key or door may sit on a half-tile offset.
  The editor offers a snap-to-tile toggle for authors who prefer whole tiles (§12.1).

### 3.2 Model choice (revisited)

| Option | Model | Verdict |
|---|---|---|
| A. Tile grid, bodies pinned to tiles, sprite lerps at ½ tile | fine animation, coarse rules | **rejected.** Bodies could never rest on half-tiles, so a push could never *end* on a half-tile. Contradicts the requirement |
| B. Sub-tile grid (½ tile), every body 2 × 2 sub-tiles, art drawn 16 px | fine grid, coarse bodies | **adopted** |
| C. Tile grid + a tileset that builds each tile from 4 quadrant pieces | one body per tile cell, art at ½ tile | **kept, demoted**: it is the *art and authoring* half of B (§11.1), not the simulation |

B is the minimal model that satisfies "everything is one tile in size, and everything can be
pushed to half-tile positions": the **grid is fine, the bodies are coarse**. C survives as the
tileset that lets a 16 px tile be stamped at any sub-tile offset and draws the half-offset edges of
walls, floors and water cleanly.

Bookkeeping: position is `Vector2i` sub-tile coordinates; footprint is the offset set
`{(0,0),(1,0),(0,1),(1,1)}`. Two bodies collide iff their footprints share a sub-tile.

### 3.3 Room sizes and integer scaling

Rooms are **not** fixed at 15×15. They come from a size palette chosen so that every supported
desktop resolution can show the whole room at an **integer zoom**, with no fractional pixels and
no scrolling.

| Palette size (tiles) | Tiles | Framed px per dimension at 1× — `(W+2)×16` by `(H+2)×16` |
|---|---|---|
| 9×9 | 81 | 176 |
| 11×11 | 121 | 208 |
| 13×13 | 169 | 240 |
| 15×15 | 225 | 272 |
| 17×17 | 289 | 304 |
| 19×19 | 361 | 336 |

Rectangular rooms are allowed with both dimensions from the palette (e.g. 19×13, 9×17).

Scaling rule, evaluated at room load:

```
K = largest integer with
		(W+2) * 16 * K <= viewport_w
	and (H+2) * 16 * K + HUD * K <= viewport_h
K clamped to [2, 6]; room centred; leftover margin is letterbox, never rescaled.
```

Set `window/stretch/mode = "viewport"` and `window/scale_mode = "integer"` in `project.godot`; recompute
`K` per room so a 9×9 room never borrows the zoom of a 19×19 one.

**Integer guarantee.** sub-tile = 8 px, so every legal player position is `8 px × K`, an integer at
any zoom. Half-block movement is therefore pixel-safe by construction — the crispness problem is
a validator rule (§15), not an art problem.

| Resolution | Viewport height (the HUD scales with `K`) | K for 15×15 | K for 19×19 |
|---|---|---|---|
| 1280×720 | 720 | 2 | 2 |
| 1366×768 | 768 | 2 | 2 |
| 1600×900 | 900 | 3 | 2 |
| 1920×1080 | 1080 | 3 | 3 |
| 2560×1440 | 1440 | 5 | 4 |

Minimum supported resolution: **1280×720**. There is no `K = 1` fallback mode — at `K = 1` the 8 px
sub-tile steps do not read as motion (§3.1). A room that cannot reach `K ≥ 2` at the current window size
is **refused at load** with a "window too small" hint naming the smallest `K ≥ 2` resolution (§15);
the room is never cropped, and `K` is clamped to `[2, 6]`.

### 3.4 Step timing (feel numbers)

| Parameter | Value | Note |
|---|---|---|
| sub-tile step duration | `0.070 s` | Half a tile. Crossing one tile = 2 steps = `0.140 s` |
| Input repeat (held key) | immediate chain, see §4.3 | No dead time between steps |
| Corner blend | fully blended, see §4.4 | Zero pause |
| Push chain speed | crate advances at the same sub-tile cadence as the hero | Same clock everywhere |
| Hurt/replay flash | `0.35 s` | Does not pause simulation |
| Death animation | `0.45 s`, then room reset | See §9 |

---

## 4. Player movement [M0]

### 4.1 Allowed motion

- **Orthogonal only.** Four directions, no diagonals, no facing-driven strafing.
- **One sub-tile (½ tile) per step.** Holding a direction keeps stepping; nothing is rounded to tiles.
- A step is legal iff the 2 × 2 sub-tile footprint it enters is free: no wall sub-tile, no water sub-tile, no
  locked door, no other body's footprint.
- A step into a crate's footprint is legal only under the contact rule (§5.1), or while a §8
  passage power-up is active (`temp_key`, `pogo`); otherwise it is a `BLOCKED` bump.
- The player's resting position is one of four parity classes — aligned / half-x / half-y / quarter
  (§3.1) — and those classes are **reachable, aimable states**, not transient animation frames.

### 4.2 State machine

```
WALKING(step_dir)      -> one sub-tile per step
PUSHING(step_dir)      -> hero and crate advance in lockstep, 1 sub-tile each
BLOCKED                -> 1 step nudge + bump SFX, then idle
DEAD                 -> death animation, then RESET
IDLE                   -> waiting for input
```

### 4.3 Input buffering and chaining

- Directional input (keyboard arrows/WASD, gamepad d-pad) is read at the *start* of a step.
- Holding a direction repeats steps until a wall, a non-pushable obstacle, or a push-rule stop.
- A queued turn is consumed **during** the current step (see §4.4). The player must never have
  to release a key or wait for a beat to turn a corner.

### 4.4 Corner blending (the hard requirement)

Two consecutive perpendicular steps must produce a single continuous path with no dwell at the
corner. Normative implementation:

```
# positions are sub-tile coordinates; sub_t in [0,1] within one sub-tile step
var to_subtile := from_subtile + step_dir                # exactly one sub-tile (half a tile)
if input_queue.next_dir != step_dir and sub_t >= 0.5:
    # blended turn: radius-1-sub-tile arc from step_dir into next_dir
    var theta := lerp(angle_in(step_dir), angle_in(next_dir), ease_in_out(sub_t))
    render_pos = pivot_subtile + Vector2.from_polar(1.0, theta)
else:
    render_pos = from_subtile.lerp(to_subtile, sub_t)    # 8 px steps -> integer device px at any K
```

Because the step unit *is* the sub-tile, the render path and the logic path are the same shape:
there is no separate "animation resolution" to keep in sync, and the corner arc is stated in
the same units the rules use.

Rules of acceptance (write these as tests later):

1. `|Δrender|` never exceeds one sub-tile per sub-tile step (no snapping).
2. `render_pos` is continuous across the step boundary (`distance(prev_end, next_start) == 0`).
3. Turning at a corner produces **no** frame where velocity is zero.
4. Reversal (pressing the opposite direction mid-step) does blend: it decelerates over one sub-tile step
   and resumes; it must not rubber-band past the sub-tile boundary.
5. Sprite facing flips at the moment of the turn; the sprite sheet has no 45° poses, so the flip
   must read as intentional, not jittery.

### 4.5 Input-lead model

The player's **logic sub-tile** updates at step start; only the sprite trails behind. Enemies test
against logic footprints. Consequence the designer must respect: for ~0.07 s the player can be "already
moved" in the rules while still looking like they are mid-step. All hazard contact tests therefore
run on logic footprints, and the death animation must be anchored to render position so it does not
teleport.

---

## 5. Block pushing (the signature rule) [M1]

### 5.1 The contact rule (measured in sub-tiles)

Distances are **sub-tile** units; 1 tile = 2 sub-tiles. Along the axis of travel the hero spans
`[hx, hx+1]` and the crate spans `[cx, cx+1]`, so two bodies that touch without overlapping sit
exactly 2 sub-tiles apart:

```
PUSH_CONTACT = 2              # sub-tiles: footprints abut — touching, not overlapping
d = cx - hx                   # hero leading corner -> crate trailing corner, in sub-tiles
d == PUSH_CONTACT             -> PUSH: hero and crate each advance 1 sub-tile
d >= 3                        -> WALK: close the gap freely, crate untouched
d <  PUSH_CONTACT             -> unreachable: footprints would overlap (§4.1 forbids it)
```

A push engages only when **all three** hold: the hero is touching (`d == PUSH_CONTACT`), fully
aligned with the crate, and pressing toward it. Perpendicular offset decides the rest:

```
|hy - cy| == 0   -> aligned band (top-left to top-left): a push is available
|hy - cy| == 2   -> bands exactly flush: legal "shoulder" pass, no push
|hy - cy| == 1   -> bands half-overlap: bump
```

Rationale: contact + alignment + direction is Lolo's rule and it is what makes the game a puzzle
rather than Sokoban. It must be visible without explanation, so it is sold by **contact animation**,
not by a hint: at contact the hero leans into the crate and the crate wobbles one sub-tile step when
it accepts a push; when a crate refuses a push — wrong band, or a blocked destination — the player
bounces against it with a soft thud.

**Half-tile consequence.** Because the push advances the crate one sub-tile, a crate can be parked
on a half-tile offset, and **half-tile positions are legal resting places**, not transient frames and
not bugs. A mis-parked crate is still pushable, but only along the band its own top-left defines, so
the hero must first step onto that band: re-alignment costs moves, and with contact pushes that cost
is where the puzzle now comes from. The fine grid also earns its keep at the door, which requires
exact coincidence (§6), and in hazard tests, where a straddling footprint is a hit (§4.1). These are
the reasons the fine grid was adopted.

### 5.2 Chain semantics

- On a push step, hero and crate both advance one sub-tile. The crate's destination footprint must be
  free (walkable sub-tiles, no other body, not the door).
- Two crates in a line: pushing crate A into crate B **fails** (bump) — **confirmed: exactly one
  crate may be pushed at a time.** No trains, no chain reactions, in any world.
- Holding the direction preserves contact (`d == PUSH_CONTACT`) automatically, so the push continues
  until blocked; **turning ends the push** and the crate simply stays where it is. There is no pull, ever.
- Pushing into water is blocked (crates are never destroyed by accident); the validator flags
  rooms where a legal push line can strand a crate in water (§15).

### 5.3 Crate variants

| Crate | Behaviour | Cute Fantasy art |
|---|---|---|
| `crate` | standard pushable | wooden crate tile |
| `barrel` | same contact rule (§5.1), but advances 1 sub-tile every **2** ticks — the hero keeps walking, so a barrel push can be aborted by outrunning it **[M3, optional]** | round barrel |
| `ice` | engages on contact like any crate, then **slides while its whole 2 × 2 footprint is on ice**: it comes to rest as soon as any part of the footprint is on a non-ice sub-tile, so it may stop straddling the edge of an `i` patch (§13); it also stops on wall, another body, or the door | glossy pale block |
| `spiked` | pushable; contact kills an *enemy* that touches it, never the hero (overlap with the hero is impossible per §4.1 — the hero must push it away) **[M4, optional]** | crate with spikes |
| `key-holder` | not pushable; decorative pedestal **[skip unless needed]** | — |

### 5.4 There is no undo — the room restart is the undo [Pillar 2]

There is no undo command, no undo buffer, and no crate history. The one and only reversal is the
**room restart** (§9): a death, or a deliberate give-up, returns the room to its authored starting
state — hero spawn and facing, every crate, key, power-up and enemy back at its authored sub-tile and
phase, power-up inventory cleared, `frost`-painted `i` terrain erased — and nothing outside the room
changes.

In-room recovery is *possible* but is not a system: walking around a crate and pushing it back costs
about 4–6 sub-tile steps, and that is meant to feel like work rather than like a rewind. **Soft-locks
are expected** — a crate parked so that no legal contact push can free it is a legal state, the
validator does not forbid it (§15), and the honest exit is the restart, not a clever re-plan.

What the restart protects is **progress through the level set**: pack, world, room index, personal
bests and records all survive it (§16.4 / §19). A restart costs the attempt, never the session.

---

## 6. Goal structure: key, door, room advance

- Each room has exactly one **key** (or a key-equivalent, §8) and one **door**, both tile-sized
  bodies on the fine grid.
- Collecting: the key is taken when the hero's footprint **overlaps** the key's footprint — so a
  half-tile graze is enough. Chime, HUD icon, key becomes walkable floor. The key cannot be dropped.
- The door is impassable while locked. Entering it **requires exact coincidence**: the hero must be
  aligned with the door body (`dx == 0, dy == 0`), which turns the final approach into a small
  alignment beat. Carrying the key and arriving aligned plays the unlock jingle and ends the room.
- Stepping into the open door ends the room: `ROOM_COMPLETE { id, moves_used, time }`.
- Advance to next room in the pack. After the last room: pack complete screen.

**Why key-gating:** it forces a two-phase path (fetch → return), doubling the effective difficulty
of any layout without adding mechanics. Difficulty tuning is mostly door/key placement.

**Variants (later milestones):**
- `temp_key` — collecting it grants a one-step door pass, then vanishes: see §8 power-ups.
- Two keys / two doors for a later-world gate pattern **[M4]**.
- The door may sit at any tile-aligned edge sub-tile position (`0 .. 2W-2` on the frame's inner edge);
  the key may be behind a mandatory push.

---

## 7. Enemies and hazards [M2]

All enemies are tile-sized bodies (2 × 2 sub-tiles, §3.1) on the same fine grid and the same clock,
moving in sub-tile steps of 1 or 2 sub-tiles per tick. The one documented exception to the body-size rule is
the `chompah` **projectile**, a 1 × 1 sub-tile body: it is a hazard token, not an entity the hero can
bump, push, or stand beside. Enemies are deterministic: no RNG in simulation; every pattern is a
phase + period, so replays are identical and authored puzzles are exact.

| id | Behaviour | Danger | Where allowed |
|---|---|---|---|
| `patrol` | walks back and forth between two sub-tile positions on a line, `speed` sub-tiles per tick (1 or 2) | contact kills | corridors between crates |
| `bee` | hovers along a closed loop of sub-tile positions (2-tile or 3-tile circuit) | contact kills | open 2 × 2-tile areas |
| `spider` | descends a column and retracts on a timer; only its current footprint is dangerous | contact kills | column with free row above |
| `lobber` | jumps in an arc between sub-tile positions every `N` ticks; only the landing footprint is dangerous (mid-arc is safe) | teaches "read the rhythm" | wide rooms |
| `chompah` (fire pipe) | sits in a pipe mouth, fires a 1 × 1 sub-tile projectile down a lane every `period` ticks; lane is safe for `recharge` ticks after the shot | contact kills; **the recharge window is the dodge** (§10.1) | along wall lanes |
| `frost` | ambient: paints `i` ice floor under the hero's path (a terrain flag, §13 glyph table). The hero never slides (§4.1); the hazard is what the painted patch does to crates pushed onto it later (§5.3 rest rule) | not lethal, disorienting | cold-world rooms |
| `water_row` | impassable sub-tile rows; the hero may not step in; a `l` lily tile is walkable | blocks routes; crossing needs a lily or the `bridge` power-up (§8) | classic Lolo motif |

Rules of contact:

- Contact check is per tick, hero footprint ∩ enemy footprint ≠ ∅ → `DEAD`. A straddling overlap of
  an enemy's body counts as contact — read the enemy's body as a full tile, not its sprite.
- Hero and enemy may not trade places in one tick; a would-be swap resolves as contact.
- Enemy entry into the hero's footprint also kills (no "enemy walks through you" freedom).
- Enemies never enter sub-tiles occupied by crates, the door, walls, or water.
- On room load, all enemies start at authored `(sub-tile, dir, phase)`.

### 7.1 Water rows

Faithful Lolo behaviour: a water row can only be crossed from a `l` lily tile, and the hero stops
there — the row is a routing constraint, never something to wade. The `bridge` power-up (§8) is the
only way to create a new crossing, and it creates exactly one. No swimming, no auto-bridging, and
water never destroys a crate: a legal push line that would enter water is a `BLOCKED` bump (§5.2),
which is why §15 flags such a line as a warning rather than an error.

### 7.2 Consistency contract (Pillar 7)

Behaviour is keyed to an entity's **kind id and its authored parameters only**. Nothing else may
change what an object does:

- **Never** keyed to: room index or name, world, pack, `theme`, difficulty tier, attempt count,
  milestone, save state, or whether the room was authored or imported. A `lobber` in Attic throws
  exactly like a `lobber` in Meadow; a crate in a community pack takes a push exactly like a crate
  in the shipped pack.
- **What may vary per room** is presence, placement and parameters: which kinds appear, where they
  sit, `period`/`recharge` values (§10.1), grid size, hazards. Varying *these* is how the game
  gets harder; varying behaviour is a bug.
- One **behaviour table per kind** is the single source of truth: the parser (§13), the validator and
  solver (§14.5/§14.7), the editor palette (§12.1) and the logic node (§17) all read it. A kind with
  two code paths in those consumers is a defect, and the fix is to merge the paths, not to add a
  condition.
- Consequences that follow from the contract and are already load-bearing: the ice rest rule is one
  rule for both `i` terrain and the `ice` crate (§5.3); power-up semantics are identical in tutorial
  rooms, worlds and community packs (§8); the art theme swaps tiles only, never behaviour (§11.3);
  the clock speed setting rescales real time but not simulation order (§22); localisation changes
  strings only (§19).
- The contract is versioned: a change to a kind's behaviour is a change of `solver:` version and
  invalidates every proof (§14.7) and orphans every record (§16.4). Consistency over time is enforced
  the same way as consistency across rooms — by re-proving.

Difficulty ramps therefore never introduce a "same object, new rule" moment. If a later world needs
a genuinely new behaviour, it is authored as a **new kind id** with its own glyph and a tutorial room
in §17, so the player is taught it rather than surprised by it.

### 7.3 Canonical Adventures of Lolo 3 enemies (researched)

Source of record for the §24 requirement that every Lolo 1/2/3 room be representable. Behaviour text
below is the canonical series behaviour as documented by the
[Wikipedia Eggerland article](https://en.wikipedia.org/wiki/Eggerland) (gameplay overview + characters
sections) and the [Adventures of Lolo 3 article](https://en.wikipedia.org/wiki/Adventures_of_Lolo_3);
StrategyWiki and the Eggerland wiki corroborate but were unreachable at research time (Cloudflare
challenge), so the Wikipedia text is the citable baseline and each row is marked verified or inferred.

Canon names are kept as the **reference id**, with our Shroom! kind id alongside. The reference id is
what the port tool (§12.3 import format, §23 item 11 coverage limits) emits; the Shroom! id is what
the engine runs.

| Canon enemy | Canonical behaviour | Shroom! kind id | Danger model |
|---|---|---|---|
| `Snakey` | green caterpillar, wanders; **never harms Lolo**, only impedes the way | `snakey` *(new, non-lethal body)* | blocks a sub-tile; hero may not enter, crates may be pushed around it — behaves like a moving `boulder` (§13 immovable body) except it moves |
| `Skull` | **dormant until every collectible in the room is taken**, then prowls and chases Lolo; one touch kills | `skull` *(new, armed chaser)* | contact kills; activation is tied to the room's collectible state, not to a tick (§10.1 dormancy flag, below) |
| `Goll` | dormant until all collectibles taken, then **fires projectiles down its row or column** when Lolo shares that lane; shots burn on contact, and are deflected by enemies, rocks or blocks | `chompah` *(existing, same lane+projectile model)* | contact kills; the deflection rule means a crate in the lane is a shield — a push solves a shooter room |
| `Alma` (Armmas) | when its **axis intersects Lolo's**, it balls up and **rolls at him**; one touch kills; if dodged, it rolls until it hits an obstacle, then resumes pursuit | `alma` *(new, charger)* | contact kills; threat is alignment-triggered, so it reads like the §5.1 contact rule pointed at the hero |
| `Rocky` | stone creature; touching it **does not kill** — it **freezes Lolo in place** until he moves away, then it moves again | `rocky` *(new, non-lethal blocker)* | not `DEAD`; it is a moving wall — resolves as `BLOCKED` (§5.2) with the body as the obstacle |
| `Leeper` / `Leaper` | hops freely within an area; on contact it **falls asleep and stays asleep permanently**, acting like a rock, and a sleeping one **cannot be put into an egg** | `lobber` *(closest existing: arcing hopper)* plus `rocky` semantics for its asleep state | contact in canon does not kill; treat as non-lethal blocker that becomes permanent |
| `Medusa` | statue; if Lolo enters its **line of sight** it petrifies him — instant death **unless an enemy, rock or block breaks the sight line** | `medusa` *(new, sight lethality)* | lethal along an unobstructed lane; the counter-move is a push, not a dodge |
| `Don Medusa` | as `Medusa` but **moves** left/right or up/down along a lane | `don_medusa` *(new, moving sight)* | same, plus a patrol lane (§7 `patrol` motion) |
| `Moby` | **Adventures of Lolo 3 only**, underwater levels; sucks Lolo toward it via line of sight; **not fatal by itself**, but can park him in the path of a real threat | `moby` *(new, pull hazard)* | not `DEAD`; it relocates the hero — a soft-fail, and the canonical reason give-up exists |

Canonical mechanics these enemies depend on, and how each is represented here:

1. **Dormancy is a room state, not a clock.** Several canon enemies stay still until every collectible
   is collected. In this game the collectible is the key (§6), so the authored parameter is
   `armed_after_key=true|false` on that enemy line — deterministic, solver-visible (§14.5), and it
   belongs to kind + parameters, so §7.2 is intact.
2. **Line-of-sight lethality is new.** `medusa`, `don_medusa`, `moby` need a sight test along the
   hero's row/column against crate, wall and body occupancy. This is a new danger model beside contact
   and it must ship with a tutorial room (§17) before any world uses it.
3. **Non-lethal enemies are first-class.** `snakey`, `rocky`, `leeper` (asleep), `moby` never produce
   `DEAD`. They resolve as `BLOCKED`/`IDLE` states, which is why §5.2's bump vocabulary already covers
   them.
4. **The magic shot targets enemies, not crates.** In canon, a shot turns an **enemy into an egg** —
   pushable, usable as a temporary bridge over water (one egg on water at a time; it sinks; if the hero
   rides it under, he dies), hatched a few seconds later; a second shot sends the egg off-screen and
   the monster **returns to its start point** unless that point is covered by a crate or another
   monster — and if it is covered, a **warp hole** list decides where it reappears (up to 8 holes,
   lowest free number wins; if the reappearance box is covered mid-process the monster is removed
   permanently). Our §8 `shot` destroys a crate instead. That is a **documented divergence**, not an
   omission: see §23 item 11.
5. **Other canon hazards that are terrain rules, not enemies**: grass/flower beds that
   **monsters will not enter** but the hero may cross (our `flower` terrain, §13 glyph `f` — new),
   sand that halves the hero's speed but never a monster's (visual only here; §4.1 keeps one step per
   tick), one-way arrows the hero cannot walk with but monsters ignore, and the **crumbling bridge**,
   an *Adventures of Lolo 3* exclusive that may be crossed twice — first crossing cracks it, second
   removes it, only a full crossing counts, and monsters never damage it.

Representability note (§24): with the rows above plus `patrol`/`bee`/`spider`/`lobber`/`chompah`, every
enemy class that appears in the Lolo 1/2/3 compilations has a Shroom! kind id. What is still missing
for full representability is the **egg-ification of enemies by a shot** and **warp holes**, which
change what "solved" means in a minority of canon rooms; both are listed in §23 item 11 as the
M5 work needed before the port tool can claim 100 % coverage.

### 7.4 Canon enemy motion and timing (replication spec)

The canon sources describe **what** each enemy does; for *Adventures of Lolo 3* the frame timings are
now **measured from the NES** rather than inferred: every entity — movement, block pushing, projectiles
— is locked to the 8-pixel half-tile grid of an 11 × 11 room (a 21 × 21 subgrid, exactly §3.1) at
**60 fps**. The table below therefore gives **canon px/frame** and the Shroom! tick stride that
implements it. Unmeasured values are marked `*`, and where our spec deliberately departs from canon it
is marked **divergence**. These remain **Shroom! constants, not observations**: an implementation must
use them so that a room, a proof (§14.7) and a record (§16.4) agree. Change one and `solver:` bumps,
which re-proves and orphans records (§7.2, final bullet).

All motion is measured in **sub-tiles per tick** on the fine grid (§3.1), with the tick defined by
`LOGIC_STEP = 70` ms (§14.2) — 1 second ≈ 14.3 ticks. Canon px/frame converts as
`ticks_per_subtile = 8 / px_per_frame × 60 / 1000 / 70`, giving a 5 % drift on every body speed while
keeping the ladder's **1 : 2 : 4 ratios exact** — which is what `twitch:` (§10.1) and stored `min_ticks`
depend on:

| Canon speed | NES timing | Stride at 70 ms | Tier name |
|---|---|---|---|
| 2 px/frame (7.5 tiles/s) | 4 frames / sub-tile (67 ms) | **1** sub-tile per tick | `roll` |
| 1 px/frame (3.75 tiles/s) — Lolo free, Leeper, Skull-chase, Alma-walk, Rocky-charge, Moby pull | 8 frames / sub-tile (133 ms) | **1 per 2** ticks (140 ms) | `walk` |
| 0.5 px/frame (1.875 tiles/s) — pushing, Rocky-wander, Don Medusa patrol | 16 frames / sub-tile (267 ms) | **1 per 4** ticks (280 ms) | `push` |
| 4 px/frame (15 tiles/s) — Magic Shot | 2 frames / sub-tile (33 ms) | **2** sub-tiles per tick (35 ms / sub-tile) | `shot` |

Read over a 4-tick window the ladder is **1 : 2 : 4 : 8** sub-tiles for `push : walk : roll : shot`, so
every canon ratio is exact and the absolute pace is a uniform 5 % slower than the NES. A stride above 1
sub-tile per tick is legal **only** for `shot`; giving a body that stride is a validator error (§15).

| id | Motion primitive | Cadence (ticks) | Period / phase | Trigger | Lethal when |
|---|---|---|---|---|---|
| `patrol` | 1 sub-tile along an authored segment, reverses at the ends | `period` sub-tiles per tick, `period ∈ {1,2}` | moves on `(tick + phase) mod speed_ticks == 0`, `speed_ticks` authored, default **2** = canon `walk` (Leeper, Alma); **4** = canon `push` rate (Don Medusa, Rocky) | always active | hero footprint overlaps it at tick end |
| `bee` | follows a closed authored loop of sub-tile waypoints | advances 1 waypoint every **7** ticks (default) | waypoint list is authored, `phase` sets start index | always active | as above |
| `spider` | extends down a column, holds, retracts | 1 sub-tile every **6** ticks, hold **20** ticks at full extension | authored `depth` in sub-tiles | always active | only its current footprint |
| `lobber` | arcs between two authored sub-tile positions | every **N** ticks, `N` authored, default **16** | arc is one tick of logic; mid-arc is never occupied | always active | landing footprint only |
| `chompah` | static mouth; emits a 1 × 1 projectile down a lane | shot every `period` ticks (default **28**); projectile advances **2** sub-tiles/tick — canon Gol fireballs are "standard moving projectiles" but the rate is **unmeasured** `*`; lane unsafe for `recharge` ticks (default **14**) after each shot; **one projectile per mouth on screen** (canon: a Gol cannot fire while its own fireball is aloft) | **dormant until the last heart frame is collected, then faces one cardinal direction and fires as the hero passes** — same wake trigger as `skull`, so both share `armed_after_key` | always active | projectile contact, which the hero may **shoot down** with a Magic Shot (canon: fireballs reuse the shot's state machine); expires on a lifetime timer; deflected by crates, walls and enemy bodies |
| `snakey` | wanders an authored wander-loop, never leaving it | 1 sub-tile every **12** ticks | loops forever; never dormant | always active | never lethal — occupies sub-tiles, hero is `BLOCKED` (§5.2) — **divergence**: canon Snakey, Gol and Medusa are all **fixed to a grid tile** (0 tiles/sec), so our wander is an invention and its cadence is unanchored `*` |
| `skull` | steps toward the hero's footprint along the shorter axis | 1 sub-tile every **2** ticks once armed = canon `walk` (3.75 tiles/s) | dormant until the key is collected (`armed_after_key`), canon: stationary until the final Heart | armed by room state, not clock | contact kills; may not enter grass (`f`) unless the hero pushed an egg there |
| `alma` | on axis intersection it tucks and rolls straight at the hero | walk pursuit 1 sub-tile per **2** ticks; **roll = 1 sub-tile per tick** (`roll` tier, 7.5 tiles/s) until an obstacle stops it | canon rolls only when **horizontally** aligned; `armed_after_key` optional | contact kills |
| `rocky` | advances 1 sub-tile every **4** ticks = canon wander (1.875 tiles/s) | canon **charges at `walk` speed** when vertically aligned, pushing the hero; our spec instead freezes on contact — **divergence**, keep the freeze (determinism: a pushing Rocky makes hero position enemy-authored) | always active | never lethal — freezes the hero (`BLOCKED`/`IDLE`) |
| `lobber`+asleep | while asleep it is a static body: no period, no phase, occupies its footprint forever | sleep is **sticky**: contact sets `asleep=true`, cleared only by the room reset (§9) | always active | never lethal; blocks enemies and hero; cannot be egg-ified |
| `medusa` | static; gaze along its row/column in authored facing(s) | checked **every tick** — canon: beams fire **instantaneously** on unbroken orthogonal alignment, no projectile | always active | gaze reaches the hero with no crate/wall/body in between → kill |
| `don_medusa` | `patrol` motion at 1 sub-tile every **4** ticks (`patrol` default above), gaze checked every tick | canon patrol 1.875 tiles/s; gaze direction follows facing | always active | as above |
| `moby` | static body underwater; pulls the hero 1 sub-tile toward itself along an unobstructed line of sight | pulls once every **2** ticks = canon "pulls Lolo at normal walking speed" (1 px/frame) | always active | never lethal — relocates the hero; a `BLOCKED`-adjacent soft-fail |
| `leeper` (canon, not yet implemented) | roams at `walk` speed | **freezes permanently on contact** with the hero — the only canon enemy whose *speed*, not lethality, changes on touch | `*` | contact kills |

Egg mechanics, in the same units (needed by §7.3 item 4 and by the port tool):

```
SHOTS_PER_PICKUP = 2                  # canon: two shots, and always two
EGG_HATCH_TICKS  = 71                 # canon ≈300 frames stationary before cracking = 5 s at LOGIC_STEP
EGG_SINK_TICKS   = 28                 # canon "sinks quickly" ≈ 2 s; only on water, never lava — unmeasured `*`
RETURN_ARM_TICKS = 71                 # second shot (or a sunk egg) → ~5 s respawn timer, then the flashing
										# respawn square at its spawn point
WARP_HOLES_MAX   = 8                  # lowest free numbered hole wins
PUSH_COMMIT_TICKS = 2                # canon: a push locks hero+block into 1 sub-tile (16 frames) before
									  # input is polled again = 267 ms → 2 ticks at LOGIC_STEP
WATER_TRANSITION_TICKS = 2           # canon 16-frame board / disembark ($01–$10, $81–$90)
```

Rules for those numbers, normative and non-negotiable for determinism:

- Motion is evaluated **after** the hero's queued step of the same tick (§4.5 input-lead), and enemies
  move in authored declaration order; that order is part of the room file, so two rooms with the same
  entities in a different order are different rooms (§14.7 hash).
- A body may not begin a motion into an occupied sub-tile; it waits, keeping its phase — it does **not**
  re-sync. A `skull` blocked by a crate keeps its clock, so the room's rhythm stays readable (§10.1).
- Dormancy freezes motion **and** phase: an armed enemy starts its clock at tick 0 of its first armed
  tick, never at room load, otherwise the proof in §14.7 would depend on how long the player spent
  collecting the key — which Pillar 1 forbids (no clock on checking a room).
- Grass (`f`) is impassable to enemies by themselves, but an egg dropped there by the hero hatches and
  the enemy walks off; `sand` (`s`) slows only the hero's *appearance*, never logic (§4.1: one sub-tile
  per step whatever the surface).

Canon rules the measured data adds, and each one costs the solver something:

- **Push commitment.** Starting a push locks hero + block into one whole sub-tile for `PUSH_COMMIT_TICKS`
  ticks **before input is polled again** — a turn or stop mid-push is ignored. This is the one place a
  player input can be legitimately dropped, so the solver (§14.5) must model it as an atomic 2-tick
  action, not as two independent steps, and the InputEcho (§23) shows the ignored key.
- **Egg in water is exclusive.** Only **one** egg may be in water at a time until it sinks; a second egg
  aimed at occupied water is a `BLOCKED` soft-fail, not a stack. Water transitions are `WATER_TRANSITION_TICKS`
  ticks long in both directions.
- **Nothing moves before the hero's first move** (canon frozen flag). All enemies, including their phase,
  are held until the hero steps — already required by the clock-start rule (a room's `tick` stays 0 during
  the name wipe, §23), and now confirmed as canon rather than a convenience.
- **Magic Shot: one on screen, no cooldown.** There is no timed cooldown; the next shot is legal on the
  exact tick the previous one resolves (§8.4 shot divergence, `SHOTS_PER_PICKUP = 2`). So "shot spam" is
  bounded by the **single-instance** rule, not by a recharge window — do not add one.
- **Shot hitbox spans two half-tiles.** A shot is 8 px long, so at our `shot` stride (2 sub-tiles/tick) it
  occupies two consecutive sub-tiles in one tick; the conversion to an egg requires **both** halves to
  resolve on the **same** enemy. A shot straddling two bodies hits nothing. The projectile advance must
  therefore be evaluated as a swept pair, not as two independent single-sub-tile contacts.

**Still unmeasured** (`*` above — Shroom! picks stand in for these until someone reads them off the
emulator; each is a `solver:` bump risk, not a canon claim):

- Gol/`chompah` fireball **rate** — canon says only "standard moving projectiles"; ours is 2 sub-tiles/tick.
- Egg **sink rate** in water (`EGG_SINK_TICKS = 28`) — the paste gives the 16-frame board/disembark
  transition, not how long a sunk egg takes to disappear.
- `snakey` wander cadence, since canon Snakey is **stationary** — our 12-tick loop has no canon anchor.
- The **alignment threshold** that switches Alma to rolling (and back), and Rocky to charging: canon names
  the condition, not the hysteresis. Needed by §14.5, which must know when the switch is evaluated.

---

## 8. Power-ups [M3]

Power-ups are tile-sized bodies resting on the fine grid, collected when the hero's footprint
overlaps them, and consumed by a single deliberate "use" press. All are authored, never random,
and all are **room-scoped**: inventory resets with the room on death, exactly as in Lolo.

This is the canonical Lolo set, renamed to the Shroom! theme where it reads better. Everything
the hero can do beyond walking and pushing comes from this table, so it is load-bearing for the
solver (§14.5), the validator (§15) and the replay format (§16).

| id | Glyph | Effect | Duration | Design use |
|---|---|---|---|---|
| `temp_key` (`T`) | **Temp. Key** | passage through **one crate**: the hero walks through it, the crate is untouched | 1 use; **consumed on use, lost on death** | the classic Lolo shortcut: punches a hole through a blocking crate without solving the push |
| `shot` (`S`) | **Shot** | fires along the hero's facing lane and **destroys the first crate** it hits, permanently for this room | 1 use | removes a crate that cannot usefully be repositioned; the strongest dial in the game |
| `bridge` (`B`) | **Bridge** | places a **walkable bridge body** (a 2 × 2 sub-tile footprint, §3.1) over the first water sub-tiles directly ahead of the hero's facing, then the hero can cross it | 1 use; the bridge stays for the rest of the room | turns a water row into a route; the drop must be *aimed* once |
| `hammer` (`H`) | **Hammer** | nudges an **adjacent** crate one free sub-tile, ignoring the contact rule (§5.1) | 1 use, 1 sub-tile | the "I'm one sub-tile short" mercy: parks a crate so a contact push can be set up |
| `summon` (`M`) | **Summon** | spawns a helper that walks to the **key**, picks it up, and carries it back to the hero | 1 use | fetches a key from a ledge the hero can never stand on |
| `skunk_bomb` (`K`) | **Skunk Bomb** | freezes all enemies (and projectiles) for N authored ticks | 1 use, timed `N` | lets the hero cross a hostile lane on a schedule instead of a dodge |
| `pogo` (`P`) | **Pogo** | the hero **hops over exactly one crate** in the facing direction and lands beyond it | 1 use | crosses a crate without pushing it — leaves it exactly where it was |
| `skate` (`sk`) | **Skates** *(our addition)* | each step continues 2 extra sub-tiles, stopping on the first crate, wall or water | 1 use, until blocked | comedic speed, safe by design, makes a long straight run cheap |
| `teleport_pair` (`tp`) | **Teleport pads** *(ours)* | stepping on one pad exits the other | 1 use, then both inert | for very long packs; keep visually distinct |
| `spare_key` (`sp`) | **Spare Key** *(ours)* | opens the door from anywhere | 1 use | pure-cheat pressure valve; place it off the intended route |
| `arrow_turn` (`ar`) | **Arrow Turn** *(canon, M5)* | rotates one authored `>` arrow 90° clockwise | 1 use; a wrong stance spends it as a plain `shot` instead (§8.4) | canon-faithful rooms only; the port tool emits it for every canon Arrow Turn |
| `sledge` (`sd`) | **Sledge** *(canon Hammer, M5)* | **destroys one** immovable body (`boulder`/`statue`), never a crate | 1 use | this, not `hammer`, is what the port tool maps a canon Hammer onto (§8.4 divergence 1) |
| `egg_shot` (`eg`) | **Egg Shot** *(canon shot, M5)* | converts the first **enemy** in the lane into an egg: pushable for `EGG_HATCH_TICKS`, one at a time on water, a second shot sends it off and re-arms it at its start or a warp hole | `SHOTS_PER_PICKUP = 2`, timings per §7.4 | canon-faithful rooms only; distinct from `shot`, which destroys a crate (§8.4 divergence 2) |

Rules that apply to every power-up:

- **Identical everywhere (§7.2, Pillar 7).** The effect in this table is the effect in tutorial rooms,
  in every world, and in community packs; no power-up is weaker or stronger depending on where it is
  used. Difficulty comes from placement and from the other kinds present in the room.
- **Collect ≠ use.** Collection never changes movement semantics. `U` cycles the inventory,
  `1`/`2`/`3` select a slot, and the effect fires only on the use press.
- Inventory is **3 slots max**; a 4th pickup is refused with a soft pip, so authors may rely on
  the capacity when they place power-ups.
- **`shot` is the only destructive mechanic.** The validator flags a room where a crate can be
  destroyed with no route to the key afterwards as a warning, not an error — the player is never
  *forced* to use a power-up (§15).
- Death discards the inventory and re-arms everything: the room is a pure reset (§9).
- Every use is recorded in the input stream as a tick-indexed event (§16) and branched on by the
  solver, so replay and validation reproduce it exactly.

### 8.4 Canonical power-ups (researched)

Same source discipline as §7.3: the power-up design below is quoted from the
[Wikipedia Eggerland article](https://en.wikipedia.org/wiki/Eggerland) §*Powers* and §*Basics*, with the
[Adventures of Lolo](https://en.wikipedia.org/wiki/Adventures_of_Lolo) and
[Adventures of Lolo 3](https://en.wikipedia.org/wiki/Adventures_of_Lolo_3) articles for the NES-specific
behaviour. StrategyWiki and the Eggerland wiki were unreachable at research time (Cloudflare challenge),
so Wikipedia is the citable baseline.

**Acquisition, as canon defines it.** Powers are not pickups the player sees on the floor: they are
carried by ordinary Heart Framers, pre-defined in the level's data, and the count varies per level with a
**maximum of three powers per level**. A heart that carries a power is **indistinguishable in art** from a
plain one; instead, **if the next heart the player collects will grant a power, every heart in the room
flashes** as the only warning. Canon grants magic shots the same way (a Shot Framer, worth exactly
`SHOTS_PER_PICKUP = 2` shots, §7.4).

**The use gesture, as canon defines it.** To spend a power the hero **faces the obstacle the power applies
to and presses the magic-shot button**. For the arrow turn, stance matters: the hero must be standing in
the right place, or the press fires a plain magic shot instead — an accidental shot is a real cost, and
this is the one power whose use is itself a small puzzle.

| Canon power | Canon behaviour (verbatim rule) | Shroom! id | Normative params |
|---|---|---|---|
| **Hammer** | lets Lolo **break one rock** — the immovable obstacle kind, not a pushable block | `hammer` *(our effect differs; see divergence 1)* | 1 use; target must be an authored `boulder`/`statue` (§13) |
| **Bridge** | usable over **water or lava**; a bridge **placed on lava burns away a few seconds after use**, while a bridge authored over lava at level start never burns | `bridge` | `bridge_burn_ticks = 43` on `v` only, `0` (never burns) on `~`; placement consumes the use whether or not the hero then crosses |
| **Arrow Turn** (a.k.a. One-Way Pass) | **rotates a one-way arrow clockwise**; usable from any facing, but the wrong stance fires a normal shot instead | `arrow_turn` *(new kind id, §7.2 requires a new id for new behaviour)* | rotate = 90° clockwise, 1 use, arrow glyph set in §13 (`>`); requires the hero to be in an adjacent sub-tile facing the arrow |
| **Magic shot** | **two shots, and always two**, granted by a Shot Framer; the shot hits **enemies**, not blocks | `shot` *(ours hits crates — divergence 2)* | `SHOTS_PER_PICKUP = 2`; a shot at an empty lane is consumed and wasted |

Canon rules that the power-ups depend on, restated here so the pair can be implemented together:

1. **Rocks and trees block differently.** Trees stop the hero but not a ranged attack; rocks stop
   both. In Shroom! terms: a `boulder` is solid to movement and to shots, and an arrow never blocks
   shots at all. A bridge, then, is only needed where there is no rock to stand on.
2. **Bridges are consumed at placement, not at crossing**, and only one bridge exists per use — the
   §7.1 rule "it creates exactly one crossing" is the same rule from the other side.
3. **A bridge that burns is timed state**, not terrain: after `bridge_burn_ticks` the sub-tiles revert
   to `~`/`v`. It is authored-then-simulated, so the solver must branch on the placement tick (§14.5),
   and the room reset restores it (§9).
4. **The flash is a display-only signal** tied to "the next collectible grants a power". Logic reads it
   as a boolean in room state; the player sees it. Nothing about the room's solvability changes, so
   §7.2 is intact — this is presence/placement, not behaviour.

Documented divergences from canon, deliberate and listed so an implementer does not "fix" them:

1. Our `hammer` **nudges a crate one sub-tile against the contact rule**; canon's hammer **destroys a
   rock**. Both are kept: `hammer` stays as specified in the §8 table, and the canon behaviour is a
   separate kind `sledge` (destroys one `boulder`/`statue`, 1 use) to be implemented with `hammer` at
   M5, so the port tool can map canon hammer → `sledge` rather than onto the wrong verb.
2. Our `shot` destroys the first **crate** in the lane; canon's shot turns the first **enemy** into an
   egg (§7.4). Keep both: `shot` as documented, `egg_shot` as the canon-faithful kind at M5 (§23 item 11).
3. Canon hides which heart carries which power; our §8 power-ups are visible bodies. That is a
   presentation difference we keep for readability, with `hidden_power=true` as the authoring flag for
   canon-faithful rooms: the body is invisible until collected, and §12.1's editor still shows it.
4. Our additions without a canon counterpart — `temp_key`, `summon`, `skunk_bomb`, `pogo`, `skate`,
   `teleport_pair`, `spare_key` — are marked *ours* in the §8 table and are never emitted by the port
   tool (§23 item 3), so imported rooms cannot accidentally gain a power the original did not have.

`temp_key` deserves its own note because it is the one power that mimics a canon verb the others do not:
canon has no "walk through a crate", but the same rooms are solvable there with a shot, and Pillar 3
wants a push to stay the answer, so `temp_key` is placed only where it is **not** the shortest solution
(§15 flags a room where it is as a warning).

---

## 9. Failure, retry, and progression

**The reset contract (Pillar 2).** Two ways in, one outcome: `DEAD` after the death SFX + `0.45 s`
animation, or a deliberate **give-up**: the dismiss key (`Esc`, or Start on the gamepad — the same
key that dismisses dialog with a single press, §18) **held for 1 s** while in a room. It works from
anywhere in the room, including from a soft-locked state, and it is always available: no input is
required from the hero, and holding a direction at the same time does not block it. Either route
rebuilds the room from the room file and nothing else:

- hero back at `hero n,x dir=` with the authored facing, state `IDLE` (§4.2);
- every crate, key, door and power-up back at its authored sub-tile top-left, crates back to their
  authored `kind`;
- enemies and projectiles back at authored `phase`/`period`, so the rhythm is identical on attempt 2;
- `i` painted by `frost` this attempt erased, since ice is simulation state, not terrain data (§13);
- power-up inventory cleared, including one-use tools already spent (§8);
- attempt counter +1, shown as the "Uh-oh" counter.

**Nothing outside the room resets.** Pack, world and room index, personal bests, saved records and
board standings survive (§16.4 / §19); a give-up is never a penalty beyond the attempt, which is why
soft-locks are affordable to the player. No partial rewind exists: state between the start and now is
discarded whole, which keeps §16.2's determinism trivial — the reset is a fresh `Logic` instance
seeded by the same file, not a mutation of the old one.

- After 3 failed attempts on the same room, offer (do not force) a **skip**: the game reveals the
  push sequence for the next 5 seconds. Optional and configurable via a settings toggle. A skip is
  recorded as an `x` event (§16), so a skipped run replays as skipped.
- `ROOM_COMPLETE`: minimal tally card (room id, moves, time), then load next room. Progress is written
  at the room boundary only — there is no mid-room save to be wrong about.
- Persistence: `user_data://packs/<pack>/state.json` for "last completed room"; packs never mutate
  their own file (their `proof:` blocks are the author's, and are read-only at runtime, §14.7).
- Global progression is per pack, not per game; the player may pick any pack at any time.

---

## 10. Difficulty ramp (world structure)

Each world = 10 rooms; a starter pack = 4 worlds (40 rooms).

| World | Introduces | Adds | Removes |
|---|---|---|---|
| 1 Meadow | push rule, key, door | 1 crate per room, straight-line only | enemies, power-ups |
| 2 Cellar | 2 crates, ice blocks, corners | mandatory push to reach key | — |
| 3 Garden | `patrol`, `bee`, `spider` | one power-up per room | power-ups: `temp_key` |
| 4 Marsh | `water_row`, `lobber`, `chompah` | `bridge`, `summon`, `skunk_bomb` | everything at once, larger rooms |
| 5 Attic (bonus) | mixed, largest palette sizes | `shot`, `hammer`, `pogo`, `teleport_pair`, `spare_key` | — |

Puzzle design rules for authored rooms:

1. Every room must be **proven solvable by its author** (§14.7), verified by the validator in two
   passes (see §14.5). Pass 1 is a hazard-ignoring BFS over hero sub-tile position + crate sub-tile
   positions + inventory mask; pass 2 adds **enemy phase** (`tick mod L`) and is time-aware.
   Pass 2 is bounded at 400 k *states* — a memory bound, not a deadline: **no rule in this game puts a
   clock on checking a room** (Pillar 1), so the author may re-run the solver, raise the cap, or wait.
   What is gated is publication: while pass 2 has not produced a proof the room cannot be exported or
   shared (§12.3), and only pass-1 unreachability is an import error — never waved through as a warning
   outside an `experimental:` pack.
2. Every room has **exactly one intended mechanic**; extra solutions are allowed, but the
   intended one must require ≥ N **moves** — one move being **one direction press** (a held direction
   counts as one move, at any distance), with N rising by world number (8, 12, 18, 24, 32). The solver
   reports `min_moves` and `min_ticks` separately; every timing rule below is in ticks.
3. A room may not leave the hero **inside an enemy's fire lane** with no escape within 8 ticks, where
   escape means reaching a sub-tile outside that lane's threat footprint without entering any other
   enemy's threat footprint.
4. **[corrected]** Twitch play is a legitimate, required mechanic in worlds 3+. A room may only
   be beatable by *timing* — dodge the shot, then move during the enemy's recharge — when the
   room's stated mechanic is that enemy. See §10.1.
5. Every push in the intended solution must be legal under the contact rule as re-derived in
   sub-tile units (§5.1: `d == PUSH_CONTACT`); the validator proves it, which is how the rule is authored-in
   rather than tacked on.

### 10.1 Twitch play (the Lolo timing dimension)

Every enemy is a **rhythm**: an active window and a recharge.

```
fire window   : the ticks during which the enemy's threat footprints are live
recharge      : R ticks after the shot during which the lane is safe
```

The intended dodge is: the hero is **not** in the lane when the shot fires, and enters the lane
during the recharge. This is not a fairness bug to remove; it is the mechanic of worlds 3–5, and
removing it would flatten the game.

Difficulty dials, authored per enemy:

| Dial | Effect |
|---|---|
| `R` (recharge ticks) | smaller = more twitch. `R ≥ 9` = planning-only; `R ≤ 8` = twitch; `R ≤ 4` = cruel |
| Shot speed (sub-tiles/tick) | faster = less room to react |
| Number of simultaneous lanes | 2 lanes with offset phases = rhythm reading |
| Lane length | longer lane = more committed the moment you enter |

Every dial is an **authored parameter, never a behaviour fork (§7.2, Pillar 7)**: a `shooter` with
`R = 5` fires with the same logic as one with `R = 12`, in a tutorial room as in a community pack.

Validator consequence (§15): a room whose shortest solution requires a `R ≤ 8` dodge is
**labelled `twitch`** and must not appear before world 3. In world 1 that label is a **warning** (§15
row 10), so the author sees it and can raise `R` — the room still loads, because the validator is a
tool, not a gate on someone else's pack.

Authored difficulty ladder for a `patrol`/shooter: world 3 `R=8`, world 4 `R=6`, world 5 `R=5` — all
inside the `R ≤ 8` twitch band, and none of them `R ≤ 4` (cruel).

---

## 11. Art direction

- Source: Kenney **Cute Fantasy** (CC0). Tile atlas at 16 px per tile, 1 px grid alignment;
  no anti-aliasing; `texture/default.png` filter = Nearest, mipmaps off.
- Palette discipline: pull a 24-colour master palette from the pack and reuse it across all five
  worlds; world identity comes from wall/floor tile swap + a 2-colour accent tint, not new art.
- Player: mushroom character, 16×16, idle / 4-way walk cycle (4 frames each) / bump / death
  (3 frames) / key-collect pop. Facing flips on turn only.
- Readability over cuteness: crates must be distinguishable from floor walls at ×4 zoom in under
  a half second; enemies must telegraph the lane for 2 ticks before its danger footprint activates.
- Rendering: statics are 16 px stamps at integer tile coordinates; entities are 16 px sprites at
  sub-tile coordinates (`subtile * 8 px * K`), so every body is one apparent tile at every position.
- Camera: none. Fixed frame. Optional 2 px screen shake on death only.
- No UI chrome inside the playfield except the door frame and the HUD strip.

### 11.1 Dual-grid tile system (asset strategy — evaluated)

The simulation needs one grid (§3.1), but the **art** splits cleanly into two resolutions, and
that split is what collapses the tile budget:

| Layer | Resolution | Contents | Collides? |
|---|---|---|---|
| Terrain (coarse) | **16 px tile grid** | floor, wall, water, lily | yes, as sub-tile occupancy |
| Props (optional) | 16 px tile grid, sub-tile placement allowed | decorative, never collidable | no |
| Entities (fine) | **8 px sub-tile grid** | hero, crates, key, door, enemies, power-ups | yes, footprint overlap |

**Why this minimises assets.** Anything that can sit on a half-tile is, by construction, an
*object* — and an object is one sprite, not a tileset. Terrain therefore never has to be drawn at
a half offset, so it stays a closed, classic tileset:

- **Adopted (dual grid):** terrain never offsets → no quadrant composites, no seam fixes. Budget ≈
  **1 floor tile per world theme** (seam-safe, low-contrast), **1–3 wall tiles** (Lolo-style rooms
  use scattered self-contained blocks, not maze corridors, so autotiling is unnecessary), **1 water
  tile + 2 shore variants** if shorelines are visible, plus ~15–20 entity sprites and ~60 animation
  frames. Distinct tiles: **~10–20 total**.
- **Rejected (single fine grid):** terrain must render at sub-tile offsets → every terrain type needs
  4 quadrant pieces plus half-offset seam composites; **4–8× the tile count**, hand-authored, and
  the quadrant pieces cannot come from Kenney art unmodified.

Rules the split imposes, and how to honour them:

1. **Terrain is always tile-aligned.** An obstacle you want off-grid becomes an immovable *body*
   (`statue`, `boulder`), not terrain — that is what keeps the tileset closed.
2. **Free space must be ≥ 2 sub-tiles wide.** A body can never half-overlap a wall or water sub-tile, so a
   1-tile-wide corridor is passable only when aligned (§4.1). The editor validator rejects authored
   rooms whose intended solution needs a narrower gap (§15).
3. **Frame thickness ≥ 1 tile** plus a floor-tile background fill, so a body parked at the extreme
   sub-tile position still draws inside the frame without a new tile.
4. **Floor tile must be seam-safe and low-contrast**, because a half-offset crate straddles four
   floor tiles; the crate's own outline, not the floor's, must carry readability.
5. **Never mix resolutions in one layer.** Terrain in one `TileMapLayer` at 16 px stamps, entities as
   `Sprite2D` at sub-tile coordinates. The prop layer may place 16 px stamps at sub-tile offsets precisely
   because it never collides.

Net: the dual grid keeps the *rules* at sub-tile resolution and the *tileset* at tile resolution, so
asset count scales with the number of terrain kinds rather than terrain × offset.

### 11.2 Audio direction

Chiptune-ish, 1–2 voice polyphony. Events: step (very quiet, optional toggle), bump, push
accept, push refuse, key pickup, unlock, death (descending 3-note), power-up use, room jingle.
Volume levels: SFX −2 dB, no music inside the playfield, music only on title/pack-complete.

### 11.3 Tileset themes (normative list)

A theme is a registered bundle: coarse terrain tiles (§11.1 layer 1), a prop set (layer 2), the
body sprites for that world, and a palette. A room names exactly one theme (`theme:` in §13).
Themes are the difficulty-adjacent dial that costs the solver nothing, so they are cheap to
author and cheap to accept from players.

| Theme | Terrain | Readability rule | Natural hazards |
|---|---|---|---|
| `grass` (default) | lawn floor, hedge walls | hedge vs crate silhouette differs strongly | none — world 1 |
| `brick` | brick floor, brick wall, cellar arch door | seams low-contrast; wall top edge always drawn | falling masonry (`lobber`) |
| `sand` | packed sand, wooden fence | footprints as props only, never as floor detail | `spider`, drifting `patrol` |
| `ice` | ice sheet, snowbank walls | the `i` slippery floor flag (§13 glyph table) is painted like any terrain; the §5.3 `ice` **crate** is a separate pushable body | slide physics, `frost` |
| `lava` | basalt floor, cooled-obsidian walls | lava is terrain with an animated glow; the walkable strip must stay legible | `lava_row` = **instant death**, no bridge cell, so `bridge` power-up is the only crossing |
| `mossy_stone` | moss flagstones, dry-stone wall | prop mushrooms must not read as crates | none |
| `cellar_wood` | plank floor, beam walls | plank seams run *with* the grid, never across a body | `chompah` along beams |
| `marsh` | mud + reed pools, tussock lilies | reeds are props; open water is `~` | `water_row`, `lobber` |
| `cloud` | cloud floor, sky void edge | the void edge is a wall, always 1 tile thick | wind gusts push nothing; `bee` only |

Rules:

- Every theme ships the same **entity silhouettes**; only terrain/props vary, so a player can
  transfer a solved pattern between themes. Themes are art only: switching `theme:` cannot change
  any behaviour of any kind (§7.2, Pillar 7) and cannot change a room's proof outcome.
- Theme is per **room**, not per pack, so a pack can modulate mood mid-set; `theme: grass` is the
  fallback when the field is absent.
- `lava_row` and `water_row` are the same code path with a lethal flag. Because §5.2 treats liquid as
  a body, a crate can never be pushed *into* either — the push is `BLOCKED` — so the validator needs
  no lava-specific rule: it flags the hazard only as a **route** warning when the hero's only path
  across needs the `bridge` power-up and none is collectable (§15 warning set).
- Add themes by dropping a bundle into `user_data://themes/`; the theme picker in the editor (§12.1)
  reads that directory, and the override rules live in §19.3, so players can supply their own art
  without touching code.

---

## 12. Level editor [M3]

The editor is a mode of the game, not a separate tool, so authors can test while editing.

### 12.1 Editor UI

- **Two palette rows**, mirroring the two-resolution split (§11.1):
  - *Terrain row* — floor, wall, water, lily, erase. The cursor paints whole **tiles** (§11.1 layer
	1); terrain can never be half-placed, and the UI refuses to.
  - *Body row* — `hero`, `crate` (with the §5.3 kinds), `key`, `door`, `boulder`, each enemy, each
	power-up. Picking a body then dragging it snaps to **sub-tiles** (8 px); a "snap to tile" toggle
	serves authors who prefer whole tiles. Lanes and crate starts are authored this way, so the
	editor *teaches* the fine grid by touch.
- For enemies, a second row edits **spawn + direction + phase**: click-drag sets direction, a
  number key sets `phase` 0–15, and for shooters `period` / `recharge` are typed in (§10.1 dials).
- **Playtest in place**: press `Space` to run the room from its current state; press `Space` again
  to return to editing. This is the single most important editor affordance.
- Validation panel: lists the §15 results live — size not in the palette or `K < 2`, out-of-range
  sub-tile coordinates, a missing `hero`/`key`/`door`, an enemy lane crossing a wall, unsolvable rooms,
  and the `twitch` label when a solution needs a short recharge (§10.1).
- Room **size is chosen from the §3.3 palette** with size buttons; the playfield re-centres and
  `K` recomputes immediately, so the author sees the zoom the room will get on their own monitor.
- **Replay your own attempt**: every playtest run is recorded, and `R` replays it as a ghost
  (§16). Free, on by default.

### 12.2 Authoring flow

`New room → paint → playtest → iterate → commit (Ctrl+S) → next room`.
Rooms are appended to the author's pack in order; the pack has a name, author name, and version.

### 12.3 Sharing

- Packs are **plain-text files** so they can be pasted into a forum post or gist.
- Export: copy to clipboard and/or write `<pack>.shroom.txt` under `user_data://packs/`. A
  legacy `<name>.lolo.txt` is accepted on import as the same format. **Export is proof-gated (Pillar
  1):** the export path refuses any room whose `proof:` is missing or whose `hash:` does not match
  (§14.7), and names the rooms that still need checking — the author may take as long as they want,
  but an unsolved room never leaves the editor.
- Import: paste into the in-game import box, or drop the file into `user_data://packs/incoming/`.
- **Two install paths.** Player-created rooms and level sets install as a **folder** —
  `user_data://packs/<pack>/` holding the manifest plus loose room files — so a pasted room is
  listable and playable **in the same session**, with no restart. Official level sets ship as **`.pck`**
  archives **installed with the application**, not fetched separately: a `.pck` mounts at startup only
  (there is no GDScript mount call in 4.8), so the pack is beside the executable and the next launch has it.
  **There is no in-game updater** — no download, no staging area, no re-exec, no network stack. The pack index
  simply marks packs it did not see on the previous launch as "new this launch".
- No accounts, no server in v1. A "pack index" screen lists installed packs with author, room
  count, and validation status.

---

## 13. Room file format (normative)

Text grid plus entity lines, human-editable on purpose: a room should survive a copy/paste into
a forum post.

Two resolutions in one file, by design (§11.1):

- The **grid block holds terrain only** — `H` rows of `W` characters. Terrain never sits off-grid
  (§11.1 rule 1), so tile coordinates suffice.
- **Anything that can reach a half-tile position is an entity line**, addressed in **sub-tile
  coordinates** `(nx, ny)` with `nx ∈ 0 .. 2W-2`, `ny ∈ 0 .. 2H-2` — the largest top-left that
  keeps a 2 × 2 footprint inside the field. The pair names the **top-left
  sub-tile of the body's 2 × 2 footprint**; the rest is implied.

```
# pack: marsh_04
# author: Theo
# version: 0.5.0         # minimum APPLICATION version that can load this file (§13.1)
# dlc: marsh_expansion   # optional; names required expansions — absent means none
# rooms: 40
@ room 007
name: Berry Cellar
size: 13x13            # tiles; must be in the §3.3 palette
theme: marsh           # tileset theme, §11.3 — a world-4 room, so enemies + one power-up are legal
grid:
.............   # row 1: 13 chars, terrain glyphs only
~~...........   # row 2: water along the left edge
....i........   # row 3: one `i` ice patch (slippery floor; see the `i` note below and §5.3)
# rows 4–13 elided for brevity; a real file has exactly H rows of W chars
# entities: sub-tile coords, then parameters
hero    6,20 dir=N
crate   14,12
crate   4,16 kind=barrel
key     10,8
door    24,12 dir=W    # opening needs exact alignment (§6)
bee     20,6 dir=E phase=4 loop=3x1
patrol  16,20 a=16,20 b=22,20 speed=2
chompah 10,2 dir=S period=14 recharge=7   # pipe mouth on floor, fires down the lane
temp_key 4,22
proof:
  hash:   sha256:1f0d…c4a9      # over every line above, §14.7 — the room as authored
  solver: 0.4.2                # engine + solver version that produced this proof
  min_moves: 34
  min_ticks: 288
  twitch: false
  solution: rec/meadow_01_007.proof.stream   # a recorded shortest run (§16.1 format)
```

**`version:` + `dlc:` are load gates, not metadata.** Every room file and every manifest carries
`version:`, naming the **minimum application version** that can interpret it — so a room authored on a
build that adds an enemy kind the installed game does not have is **refused at load** rather than parsed
and run with the unknown entity silently dropped or misbehaved. Comparison is **plain semantic versioning**
(`MAJOR.MINOR.PATCH`, numeric component-wise); no pre-release or build-metadata suffixes are compared,
which is why a dev build is treated as its plain triple and never as something newer than it states.

`dlc:` is **optional** and lists the **required expansions** (empty/absent = none needed). It is the
same kind of gate: if a room references content that only an expansion registers, the base game must
refuse it rather than load a half-populated entity set.

- Both gates are checked **per pack, before any room loads**: the **entire pack is refused**, never
  partially loaded, so a pack cannot appear playable and then fail on room 12.
- The refusal **states what is missing** — required `version:` vs running version, and each missing
  `dlc:` name — in human text with its `Dxxxx` code (§15 / the clipboard payload in §23).
- Absent `version:` is an **error**, because a file that cannot state its requirement is assumed to need
  the newest one. Absent `dlc:` is **not** an error — it simply means no expansion is required.
- Distinct from `proof: solver:`, which pins the *solver* that produced a proof (§14.7): a pack can pass
  both load gates and still carry a stale proof.

The `proof:` block is the author's claim that this exact room is beatable, and it is only valid while
`hash:` matches the room above it — see §14.7. A room without a `proof:` block is legal to *edit* and
illegal to *ship* (§15).

Note the coordinates: `size: 13x13` means sub-tile indices run `0 .. 25`, and a footprint's top-left is
therefore legal only up to `2W-2 = 24`. `door 24,12` sits at that maximum (footprint ends on 25,
flush with the right frame); `chompah 10,2` and `temp_key 4,22` are one tile inside the frame wall,
as §11.1 rule 3 requires. Any top-left above 24, or any footprint that runs past 25, is an
out-of-range error (§15).

Terrain glyph table:

```
.  floor    #  wall    ~  water    l  lily    i  ice (slippery floor)    v  lava (instant death)
f  flower bed    s  sand    >  one-way arrow (points one way)    c  crumbling bridge
```

**Canon-faithful terrain flags** (added by the §7.3 / §8.4 research; unimplemented until M5/M6 — §23
item 11):

- `f` **flower bed**: the hero crosses it freely; enemies will not enter it on their own. An egg
  pushed onto `f` by the hero hatches there and the enemy then walks off (§7.4, grass rule).
- `s` **sand**: appearance only — the sprite takes two render frames per sub-tile step, logic is
  unchanged (§4.1: one sub-tile per step whatever the surface). Monsters are never slowed, per canon.
- `>` **one-way arrow**: the hero may enter it from any side except the side it points to; it never
  blocks a monster, a magic shot, or a projectile. `arrow_turn` (§8.4) rotates it 90° clockwise, 1 use.
- `c` **crumbling bridge**, the *Adventures of Lolo 3* exclusive: may be **fully** crossed twice —
  first crossing cracks it, second removes it, and the sub-tile reverts to what was underneath (`~`
  or `v`). A partial crossing counts for nothing; monsters never damage it. Authored state is
  `c0|c1|c2` (crossings remaining), so the solver branches on it exactly (§14.5).

`i` and `v` are **terrain flags**, not bodies. `i` is slippery floor: a body whose whole 2 × 2
footprint comes to rest on `i` sub-tiles keeps moving in its current direction until any part of that
footprint is on a non-ice sub-tile — that is where it stops, possibly straddling the patch edge (the
same rest rule the `ice` crate follows, §5.3). Ice comes from two sources only: authored `i` terrain,
and the §7 `frost` enemy painting `i` under the hero's path. The hero does **not** slide — hero
motion stays one sub-tile per step (§4.1) — and whether the hero may push from `i` is open (§23 item 9).
`v` is lethal to the hero and impassable to crates, so it behaves like `~` for pushing (§5.2 liquid
rule) and like a wall for routing. This keeps the slippery/lava semantics out of the entity list.

Entity kinds are the *only* way to place a body, and the only place half-offsets can appear:
`hero`, `crate` (`kind=crate|barrel|ice|spiked`), `key`, `door`, `boulder`/`statue` (immovable
obstacles), every enemy from §7, every power-up from §8. One shared table in code feeds the
editor palette, the parser and the validator.

No `seed` field: the simulation has no RNG, so these lines fully describe the initial state —
which is what makes replay (§16) and the solver (§14.5) exact.

Optional per-room field: `dialog:` — up to 4 lines of text (§18.3), shown on first entry (§17 rule,
§18.2). It is presentation only: the solver and the recorder ignore it.

Machine-readable companion: rooms are also serialised to JSON at runtime for the solver; the text
format is the interchange format and the source of truth.

---

## 14. Technical architecture (Godot 4.8)

### 14.1 Scene layout

```
Main (Node)
  GameMode          # title | play | editor | pack_index
  RoomHost
    Logic (Node)     # terrain array, entity sub-tile footprints, step()  <-- deterministic, no rendering
    View  (Node)     # sprites, tick-to-tick interpolation; reads Logic state as history
    Sim (Node)       # fixed-step clock: LOGIC_STEP = 70 (ms); drives Logic + View bookkeeping
  Hud
  PackStore (Resource) # loads/parses .shroom.txt (accepts legacy .lolo.txt)
```

### 14.2 Fixed-step rule

- Simulation advances in discrete `LOGIC_STEP` ticks; rendering interpolates between the last two
  logic states at sub-tick resolution — this is how the half-tile glide falls out of the architecture
  instead of being a tween bolted onto sprites.
- `Sim` counts **integer milliseconds**, `LOGIC_STEP = 70` (§16.2 rule 3); the accumulator is an
  `int` remainder, never a float `delta`, so tick counts are identical across refresh rates.
- No `delta`-dependent gameplay math anywhere; `delta` is read by `View` only.
- Presentation is capped at 60 fps for the sprite layer; a faster display changes nothing about
  feel numbers, and a recorded run (§16) still replays tick-for-tick.

### 14.3 Data

- Terrain grid: `PackedInt32Array` of `W * H` **tiles** (§11.1 coarse layer).
- Occupancy: separate `PackedInt32Array` of `2W * 2H` **sub-tiles**, rewritten each tick from the
  body list. Every collision test is a sub-tile footprint test (§4.1/§5.1), never a tile test.
- Hero: `Vector2i subtile` (top-left of its 2 × 2 footprint), `Dir dir`, `bool has_key`,
  `Array inventory`, `State state` (`WALKING|PUSHING|BLOCKED|DEAD|IDLE`).
- Crate / body: `Vector2i subtile`, `Kind kind`, `Dir pushed_by`. No `push_history` in logic — there is
  no undo to serve (§5.4 / §9); the input stream (§16) exists for replay and proof, not for rewinding.
- Enemy: `Vector2i subtile`, `Pattern pattern`, `int tick`, `int phase`, `int period`, `int recharge`.
- Room identity: `room_id`, `size`, `theme`; all integer state, so a room's full state fits in
  ~40 bytes and can be hashed for desync detection (§16).
- Save/load: `user_data://packs/...`; imported packs are read-only, authored packs are written
  by the editor.

### 14.4 Editor implementation note

A custom sub-tile-based editor over the same `RoomHost` (not `TileMapEditor`), so playtest-in-place
can share the simulation clock. `TileMap` may be used purely for rendering the static layer.

### 14.5 Solver (validator)

Two passes, because they answer different questions and cost very different amounts.

**Pass 1 — reachability.** Hazard-ignoring BFS over `(hero_subtile, crate_subtiles sorted,
inventory_mask)`: enemies and projectiles are treated as absent, and crates on `i` are expanded only to
their rest positions (§5.3). If the key or the door is unreachable here, no timing can save the room —
**import error** (§15).

**Pass 2 — playability.** Pass 1's states plus `tick mod L`, where `L = lcm(enemy periods)`. Move
generation follows §4.1/§4.2 (walk, bump, state machine) and §5.1 (contact push, one crate at a time),
plus each power-up branch from §8, with power-up use as an **optional** branch — a room is solvable if
it is beatable without the tool, with it, or both. This pass answers "can a human beat it, and how
long does that take", producing `min_moves`, `min_ticks`, and the `twitch` label (a shortest solution
requiring a `recharge ≤ 8` dodge, §10.1). It is the same game as the player's, so "the validator
solved it" means "this room can be beaten", not "a similar room can".

Budget, stated so it can be checked: the pass-2 space is roughly
`hero_positions × crate_rest_combinations × inventory_mask × L`, and a 19 × 19 room already has
38 × 38 = 1444 hero positions — two crates alone exceed the 400 k cap before `L` (≤ 240) is applied.
Pass 2 is therefore **bounded, not authoritative**: on overrun no proof can be produced, and by §14.7 an
unprovable room cannot ship as a normal room — the author simplifies it, or the search improves (bidirectional
or IDA*, a per-world `L` ceiling, all before raising the 400 k cap), or it ships only in an `experimental:`
pack. The coop deferral (§20) uses this same budget argument.

### 14.6 Recorder (see §16)

`Sim` samples the input snapshot at every `LOGIC_STEP`; `Recorder` appends one entry per tick.
Replay drives `Logic` from the stored stream with no player input at all, so the recorder is the
only place the outside world touches the simulation.

### 14.7 Solvability proof and room hash

Solvability is **authored, not inferred**: a room is shippable only because its author produced a proof
of it. A proof is a claim about one exact room, and nothing in this engine may extend it.

**`room_hash`** is SHA-256 over the room's own lines — `name`, `size`, `theme`, the whole `grid:` block,
every entity line, and comments — in file order, normalised only by trimming trailing whitespace and
newline style. The `proof:` block itself is excluded (a block cannot contain its own hash). Consequently
**any** edit invalidates the proof: moving one `#` in a comment, renaming the room, changing a `theme:`
that draws no gameplay difference, reordering two entity lines. This is deliberate — a hash cheap enough
to compute on load is worth less than a rule nobody has to remember, and re-solving a room is sub-second.

**The proof** is the solver's own output for that hash: pass 1 clean, pass 2 completed, `min_moves`,
`min_ticks`, the `twitch` label, and the shortest solution stored as a §16.1 stream. Its authority comes
from replay, not from the BFS: on load, the engine replays `solution:` against this room file and requires
it to reach `ROOM_COMPLETE` with no desync and with move/tick counts matching `min_moves`/`min_ticks`.
If the stream completes, the room is beatable — by construction the same `Logic` the player runs (§14.5).

**Invalidation rules:**

- Editor: the moment any line changes, `proof:` is **dropped** (not merely flagged), and the room is
  `unproven` until Ctrl+S re-runs the solver and writes a fresh block.
- Import: `hash:` mismatch → **error** naming the stale proof; `proof:` absent → **error** ("unproven
  room"). Community packs marked `experimental:` in the pack header downgrade both to warnings.
- A proof made by a different solver version is a **mismatch**, not a warning: `solver:` must equal the
  running version, because a solver bug fix changes what "beatable" means.
- Pass-2 budget overrun (§14.5) is now a **blocked authoring step**, not an import verdict: the room
  cannot be proven, therefore cannot ship. Either the room is simplified, the search is improved, or
  the room ships in an `experimental:` pack with `warning: unproven`.
- A proof is not transferable between worlds, themes, or milestones, and not between two packs: it names
  one file's bytes.

This is what turns §15's proof rows into assertions the machine can check rather than promises, and it
is the same content hash §16.4 uses to accept a record: proof and record pin the same bytes, so an edit
to a room silently invalidates both at once.

---

## 15. Validator rules (editor + import)

| Severity | Rule |
|---|---|
| error | `size:` not in the §3.3 palette, or `K < 2` at 1280×720 for that size |
| error | terrain rows not all `W` chars, or count ≠ `H` |
| error | exactly one `hero` and exactly one `door`; at least one `key` reachable to that door (multi-key rooms are legal from M4, §6) |
| error | any entity sub-tile footprint overlaps wall/water/lava, or its top-left exceeds `2W-2, 2H-2` |
| error | free space narrower than 2 sub-tiles anywhere the hero must pass (§11.1 rule 2) |
| error | enemy path crosses wall/water/body; enemy speed not in {1,2} sub-tiles/tick |
| error | `theme:` not a registered tileset (§11.3) |
| error | `version:` exceeds the running version, or is absent — pack needs a newer game build; **whole pack refused**, naming required vs running version (§13.1) |
| error | `dlc:` names an expansion that is not installed — **whole pack refused**, naming each missing DLC (§13.1) |
| error | room unsolvable by pass 1 — key or door unreachable with all hazards removed (§14.5) |
| error | `proof:` block missing from a shipped room (§14.7) |
| error | `proof:` `hash:` does not match the room's own lines — proof is stale (§14.7) |
| error | `proof:` `solver:` version differs from the running solver (§14.7) |
| error | `proof: solution:` stream does not replay to `ROOM_COMPLETE` at the stated move/tick counts (§14.7 / §16.1) |
| warning | room is `unproven` inside an `experimental:` pack — legal, flagged, not shippable normally |
| warning | intended solution shorter than the world minimum (§10 rule 2) |
| warning | shortest solution needs a `recharge ≤ 8` dodge but the room is not in worlds 3+ (§10.1) |
| warning | crate can be pushed into water from a legal push line |
| warning | power-up collectable but never usable; or `shot` used leaves the room unsolvable (§8) |
| info | door reachable with no push — "walk-through", allowed in world 1 and tutorial rooms only |
| info | proof covers the authored starting state only: soft-locked mid-room states are legal and are exited by the room restart, not by a validator rule (§5.4 / §9) |

Errors block import **and** block the editor's `Ctrl+S`; warnings are dismissible per room.

---

## 16. Input recording and deterministic replay [M0]

The engine must be able to record **every input of an attempt** and replay it later, bit-identically,
as proof of a speed-run record. This is a first-class feature, not a debug tool: it powers ghosts,
personal-best tracking, community "watch this run" sharing, and the validator.

### 16.1 What is recorded

- Sampling is **per logic tick**, not per frame. At each `LOGIC_STEP` boundary the engine snapshots
  the input state: four direction bits (`hero_up|hero_down|hero_left|hero_right`), held-vs-tapped
  flag, and power-up use events (`use_temp_key`, `use_shot`, …).
- A stream is therefore a sparse list of `(tick, event)` pairs plus a final tick count; a 30-second
  room at 0.070 s is ≈ 430 ticks, ≈ 1–2 kB compressed. Human-readable form:

```
# run: meadow_01 room 007
# ticks: 412   # 28.8 s at 1x
u 8 h
l 12
d 40 t=push
u 61 use=hammer
w 25
g 88
u 8 h
@ 412 complete
```

- Key names are the §4 direction inputs (`u`, `d`, `l`, `r`), with the §4.2 state names used as
  event tags (`t=push`, `t=bump`), so the file is readable and diffable. `w n` is a **wait**: `n`
  ticks with no input bits set, written by a pause (§19) so that pausing never re-times a stream.
- `g n` is a **give-up** at tick `n` (§9). It restarts the room, so a stream is a sequence of attempts
  separated by `g` lines, and the attempt count §16.4 verifies is just the count of `g` events plus one.
  A replayed stream rebuilds the same room state each time, because the reset is a fresh `Logic` from the
  same file — the restart itself is the only thing a stream needs to record about failure.
- The recording stores **inputs only** — never positions. Replay re-derives all state from the
  room file plus the stream, which is what makes it portable between machines.

### 16.2 Determinism contract

Replay is only sound if the simulation is a pure function of `(room_file, stream, tick)`:

1. No RNG anywhere in `Logic` (§13 removed `seed`; hazards are phase + period, §7).
2. All simulation positions are `Vector2i` **sub-tiles**; rendering derives pixels from them. Floats
   appear only in `View` interpolation, and never feed back into `Logic`.
3. `LOGIC_STEP` is a fixed rational (1/250 of a 60 fps second is not acceptable; use
   **integer 1 ms ticks, step = 70**) so the tick count is exact on any refresh rate.
4. Enemy/projectile patterns are functions of `tick`, evaluated with integer arithmetic.
5. Frame-rate independence: the accumulator advances 0 or 1 ticks per frame; nothing else reads
   wall-clock time. Death animation, `hurt flash`, and dialog timing are `View`-only (§18).

### 16.3 Replay, ghost, and desync detection

- `Sim` exposes `replay(stream)` which feeds the recorded bits as if they were live input.
- During replay the engine compares a **state hash** (CRC over hero sub-tile, crate sub-tiles, inventory
  mask, enemy phases) against the hash stored in the run file every 32 ticks. On mismatch it stops
  and reports `desync at tick N`, which localises the bug to a single logic branch — the usual
  culprit when someone introduces a float or a `rand()` in `Logic`.
- **Ghost mode** draws the recorded hero as a translucent body at the replay tick while the player
  plays live, so a PB can be chased side by side (§12.1 `R` key).

### 16.4 The speed-run record as proof

| Item | Format | Where |
|---|---|---|
| Attempt | stream + per-room state hashes + total ticks | `user_data://records/<pack>/<room>.shroomrun` |
| Personal best | best stream per room, plus best pack time | `user_data://records/pb.json` |
| Shareable run | same file, clipboard-export like packs (§12.3) | paste or drop into `records/incoming/` |

A run is accepted as a **record** only when it verifies: same `pack` id, same `room_hash` (§14.7),
stream replays to `complete` with no desync, and attempt count matches. Verification happens on
the reviewer's machine — that is the whole proof, and it works because of §16.2. A run that does
not replay is labelled `tampered` and is not shown on boards. Because a record pins `room_hash`, an
edit to the author's room orphans every record made against the old bytes: they stay on disk, are
displayed against the room version they were made on, and never count toward a board for the edited
room. Author-side invalidation (§14.7) and record-side invalidation are the same check.

Consequences to respect when implementing: no pausing mid-stream (pause writes a `wait n` event so
tick alignment survives), and the speed setting (§22) must not be baked into ticks — ticks are
canonical, the clock only scales presentation. A skip offered after three failed attempts (§9) is
recorded as an `x` event on that room, so a run that skipped replays as a skip, never as a clean
solve, and boards can show which rooms were skipped.

---

## 17. Tutorial level set [M1–M4]

Twelve rooms teaching ten lessons, before World 1. They are ordinary rooms: authored, validated, and
shareable, but exempt from the difficulty minimum (§10 rule 2) and never re-used later. Lesson 10 is
a linked trio — T-10a/b/c, one power-up each — because a single room cannot teach three tools honestly.

| Room | Teaches | Mechanic in one line | Size | Min moves |
|---|---|---|---|---|
| T-01 `First steps` | walk, bump, walls | four walls, one key, straight line; bumping a wall is shown, not punished | 9×9 | 4 |
| T-02 `The lean` | contact + alignment | one crate in the lane; hero must walk up until it touches the crate squarely, and the crate answers | 9×9 | 7 |
| T-03 `One crate only` | no trains, no pull | crate against a second crate (bump) and a dead-end showing pulls are impossible | 9×9 | 9 |
| T-04 `Half offsets` | half-tile positions are legal | door and key on half-tile offsets so the player must line up at sub-tile resolution | 11×11 | 12 |
| T-05 `Corner blend` | turning ends the push, no hitch | crate pushed to a corner, then pushed again on a new axis | 11×11 | 14 |
| T-06 `Key then door` | goal order, door needs exact alignment | collect on overlap; door opens only at `dx == 0, dy == 0` | 11×11 | 15 |
| T-07 `Dead is cheap` | death resets the room, cost is one attempt | one slow `patrol` with a recharge so the dodge is obvious; death is expected | 11×11 | 16 |
| T-08 `Recharge` | recharge timing, deliberately slow | `chompah` with `period=14 recharge=12`; the lane is crossed inside a generous recharge | 13×13 | 20 |
| T-09 `Water is a wall` | routing around `~`, one `l` lily tile | classic Lolo water row; crossing only via the lily | 13×13 | 22 |
| T-10a/b/c `Mercy tools` | one power-up each, one room per tool | `temp_key` in T-10a, `hammer` in T-10b, `bridge` in T-10c | 13×13 | 18 each |

The `Min moves` column is **direction presses** as defined in §10 rule 2, not ticks: a press held across
a whole room still counts once. The solver reports it as `min_moves`, alongside `min_ticks`.

Rules for tutorials:

- A tutorial room may display **at most one line of dialog** (§18) on first entry; the mechanic must
  still be legible with dialog off, so the room is its own demo.
- Tutorials use `theme: grass` except T-09 (`marsh`) and are the only rooms allowed to be
  walk-through (§15 info row).
- Completing T-01…T-10c unlocks nothing; they are a soft on-ramp, and the pack browser offers them
  as pack `tutorials` so a player can replay them any time.

---

## 18. Dialog system [M1]

Non-branching on-screen messages only — tutorial hints, story beats, and pack author notes. No
choices, no inventory-affecting commands.

### 18.1 Presentation

- Box occupies the bottom 2 of 16 sub-tile rows, full playfield width, so it never covers the hero or
  a crate. It draws on top of the frame, never inside the playfield's walkable area.
- Portrait: a 2-tile sprite of the hero left of the text; the mushroom leans when typing (cheap
  character, no new asset).
- Typewriter reveal at 32 chars/s (scaled by the §22 speed setting), then holds.
- Text is 14 px at `K ≥ 2`; if the string exceeds 2 lines at the current `K`, the box scrolls
  one line at a time rather than shrinking the font.
- Input: **any** key press advances; holding is ignored, so a player mid-dodge never skips a line
  accidentally (dialog is dismissed before the room accepts movement input).

### 18.2 When dialog appears

| Trigger | Duration | Behaviour |
|---|---|---|
| `dialog:` field in a room (§13) | first entry only | shown as a **soft overlay** during the first 4 ticks; movement is allowed immediately |
| World intro card | 1 line + title | room is paused (tick clock held) until dismissed |
| Author note on pack import | 1 line | skippable with the dismiss key |
| Death retry after 3 fails | 1 line | offers the skip hint from §9 |

Dialog **never** pauses the simulation mid-room: a twitch room (§10.1) cannot be made safe by
reading a message. The clock only holds for cards shown before the hero has input.

### 18.3 Authoring

```
dialog: A crate moves when you walk into it squarely and press — touching, not near.
dialog: (author) Room 7 is a water-row lesson; the lily is the only crossing.
```

`dialog:` is a per-room list, max 4 lines. Lines are **string ids** in play, not literals: the
loader looks up `dialog.<pack>.<room>.<n>` in the localization table (§19) and falls back to the
inline text if the id is missing, so a community pack with no translations still plays.

---

## 19. Localization and player-supplied assets [M3]

Design goal: a player should be able to contribute **text, fonts, and art** without touching
code or rebuilding the game.

### 19.1 Text

- Format: JSON files keyed by string id, one file per language, human-editable and diffable:

```
user_data://locales/en/strings.json      # bundled fallback
user_data://locales/fr/strings.json      # user-supplied
user_data://locales/fr_FR/strings.json   # regional override of fr
```

- Lookup chain: `pack override → <lang>_<REGION> → <lang> → en`, warning on miss and the inline
  §18 text as last resort.
- A pack may ship its own strings via an optional `locale:` block in the same file format as §13,
  merged over the global table so community packs can be authored in any language.
- PO (gettext) files are accepted as an import convenience and compiled to JSON on import; JSON
  is the runtime format.
- `lang` is chosen from OS locale at first run, persisted in settings, and switchable at runtime
  without reloading a room (all HUD/dialog text re-renders; no logic is touched).

### 19.2 Fonts and text metrics

- `user_data://locales/<lang>/font.tres`-style manifest: font file, pixel size, and per-language
  line-height. Bundled default is the 14 px bitmap font; CJK and Cyrillic overrides are expected
  to be supplied by the player.
- The dialog box (§18.2) measures against the active font, so an untrimmed localisation cannot
  break layout.
- RTL: accepted as an authored option in `strings.json` (`"dir": "rtl"`); mirroring is text-only,
  the playfield never mirrors.

### 19.3 Art and theme overrides

- Themes (§11.3) are looked up from `user_data://themes/<name>/` first, then bundled assets, so a
  player can restyle a whole pack by dropping in a folder: `terrain.png` (16 px coarse tiles),
  `props.png` (16 px props), `bodies.png` (16 px bodies), and `meta.json` naming them.
- Validation on load: sheet dimensions are multiples of 16, ids resolve, and any missing body
  sprite falls back to a magenta marker **plus a warning line**, so a broken community theme is
  visible rather than silent.
- Sound packs follow the same rule (`user_data://sounds/`).
- Consequence for §16: art and text changes never alter ticks, so a recorded run verifies across
  languages and restyled themes.

---

## 20. Multiplayer and cooperative rooms (evaluated, not adopted)

Considered because coordination puzzles are a natural extension of Sokoban-likes. Verdict: **not
in v1**, with the cheapest useful piece (competitive speed-run comparison) already covered by §16.

What was actually evaluated:

1. **Cooperative rooms, two heroes, one screen.** Both heroes exist on the same fine grid; the
   intended solution requires one hero to stand on a pad (or push) while the other crosses. Real
   cost: the input stream needs two channels and a way to arbitrate simultaneous key presses on
   the same tick (§16.1 defines a single input channel, so a two-channel stream format would have
   to be added); the state space for the validator roughly
   **squares**, so BFS with the §14.5 cap of 400 k states stops being reliable; and death semantics
   get awkward — if hero A dies, does the room reset for both players? Any answer except "yes, both"
   breaks the "reset is a pure restore" rule in §9.
2. **Asymmetric roles (one player pushes, one guides).** Rejected: it removes the core verb from one
   player, and the game's identity is that verb (§2 pillar 3).
3. **Competitive, asynchronous (the adopted piece).** Two players each own an input stream; the
   engine can replay a rival's stream as a ghost on the same room. Zero new logic: it is exactly
   §16.3 ghost mode with a loaded stream. This is where "multiplayer" lands in v1.
4. **Hot-seat / networked.** Rejected for scope; no server, no accounts (§24).

If cooperative rooms are attempted later, the smallest honest version is a **separate room kind**
(`mode: coop`, two `hero` lines, both must be on their pads for the door to open) validated with a
raised state cap, and — since pass 2 will typically overrun at two heroes — such rooms ship only in an
`experimental:` pack as `unproven` (§14.7), never carrying a `proof:` they did not earn. It is compatible with every rule in
this document — the grid, the contact push (§5.1), the twitch timing (§10.1), and replay (§16) —
which is why the decision is "deferred", not "impossible". Flagged as an open question in §23.

---

## 21. Milestones

| Milestone | Scope | Done means |
|---|---|---|
| M0 | Grid, sub-tile-resolution bodies, player movement, half-tile glide, corner blending, walls, **recorder** | §4 acceptance tests pass by eye at `K = 4`, no hitch at corners; a recorded stream replays the same run with no desync (§16.3) |
| M1 | Crates: contact push (§5.1), bump, one-crate rule, **give-up restart** (§9, no undo system); **tutorial rooms T-01…T-06** | Push rule readable with no tutorial text; T-02 teaches contact and alignment by itself |
| M2 | Key, door, room advance, HUD, attempt counter, **ghost replay + personal best**, T-07/T-08, enemies `patrol`/`bee`/`chompah` with recharge windows, `water_row` + T-09 | A player can finish 10 rooms back-to-back and watch their own ghost; a `twitch` room is beatable |
| M3 | Power-ups (§8) including `shot`/`bridge`/`hammer`, T-10a/b/c, editor + share format, author proof block and `room_hash` (§14.7), dialog (§18), localization (§19), validator + time-aware solver | A player can author, prove, validate, playtest and share a room in under 2 minutes; editing any line of that room drops its proof and the editor refuses Ctrl+S until it is re-solved |
| M4 | Remaining hazards/power-ups, worlds 1–5 with the twitch dial ladder, themes (§11.3), skip-after-3-fails, pack browser, record verification | Community pack import works, broken packs refused, an accepted record verifies on a second machine |

---

## 22. Accessibility and settings

- Rebindable d-pad + WASD; single-step "hold to continue" semantics identical on both.
- Speed setting: 0.75× / 1× / 1.5× scales the clock only — ticks and records (§16) stay canonical,
  and no kind behaves differently at a different setting: the setting is a `View` concern, not an input
  to logic (§7.2, Pillar 7).
- Colour-blind pass: crates vs walls distinguished by silhouette, not hue.
- Flash sensitivity: death flash reduced when `reduced_flash` is on.
- Enemy legibility: each enemy's fire window flashes its lane for 2 ticks before firing, so a
  twitch room (§10.1) is readable rather than reflex-only. Setting `telegraph=off` restores the
  harsher version.
- Dialog (§18) honours the speed setting, and any line can be dismissed instantly with the
  dismiss key; screen readers get the same text as plain output (§19 string ids).

---

## 23. Risks / open questions

1. **Cute Fantasy tile fit.** The pack is object-heavy and not a strict 16 px top-down tileset;
   floor/wall tiles may need to be authored. Fallback: hybrid Cute Fantasy objects on a home-made
   16 px floor/wall set. **Verify against the actual pack before M0 art work.**
2. **Push rule discoverability.** The rule is now contact + full alignment (§5.1), so it is legible
   by eye; the residual risk is the half-overlap bump (`|hy - cy| == 1`), which can read as "stuck"
   rather than "mis-aligned". Mitigation: the lean at contact, the refuse thud, and a 3-second silent
   demo on the title screen showing one square approach and one half-offset approach.
3. **Half-tile rendering and crisp pixels.** sub-tile offsets stay integer at `K ≥ 2`; at `K = 1`
   they do not. Decision: refuse `K < 2` (§15), so a room too large for the monitor is an error.
4. **Twitch balance (§10.1).** The recharge windows are the tuning risk: `R` too small reads as
   unfair, too large flattens worlds 3–5 into pure planning. Mitigation: the dial table is
   authored per world, the validator labels the rooms it affects, and records (§16) let a
   speedrunner's stream prove a room is beatable by a human.
5. **Input-lead unfairness.** Player logic is one step ahead of the sprite for up to 70 ms; if
   playtesters report "I died before I got there", switch to render-lead (hazard tests on the
   interpolated position) and re-test §4. Records are unaffected either way, provided the choice is
   frozen before any record is accepted.
6. **Crate trains — settled.** One crate at a time (§5.2); no train, any world.
7. **Cooperative rooms** — deferred, see §20; if pursued it needs a raised solver budget and a
   joint-death rule.
8. **Language.** GDScript assumed. C# would change §14 shapes but not any rule above.
9. **Hero footing on ice — open.** Whether the hero may *initiate a push* while its own footprint is
   on `i` is undecided. Options: (a) no — ice footing cannot engage a push, so a slippery tile reads
   "you can stand, not shove"; (b) yes — one rule, less for the player to learn; (c) no, but a §8
   power-up grants a braced stance on ice. Crate behaviour on `i` is settled (§5.3 / §13); only hero
   footing is open. Decide before M3 and freeze it before any record is accepted (§16.4), because it
   changes recorded streams.
10. **Canon enemy speeds are not published.** The researched tables in §7.3/§7.4 record what the sources
   state and mark the rest as Shroom! constants (§7.4 preamble: only sand half-speed, the "a few seconds"
   hatch and "sinks quickly" durations are quantified in canon). Consequence: our cadences are calibrated,
   not transcribed, so the port tool (§12.3 import format) may reproduce a canon room's **logic** exactly while its
   **timing** differs — which changes difficulty in reflex rooms. Mitigation: the port tool records the
   canon enemy id per line, the timing constants live in one table (§7.4), and any later emulator
   measurement is a `solver:` bump that re-proves affected rooms and orphans their records (§7.2).
11. **Canon-faithful kinds are still unbuilt.** `egg_shot`, `warp_hole`, `sledge`, `arrow_turn`, `skull`,
   `alma`, `medusa`/`don_medusa`, `moby`, `snakey`, `rocky`, plus terrain `f`/`s`/`>`/`c` are specified
   above but not implemented; until they are, "every Lolo 1/2/3 level is representable" (§24) holds as a
   **specification**, not as engine capability. Sequence: M5 lands the shot/egg + warp-hole pair, M6
   lands the sight/dormancy family, and only then may the port tool claim full coverage.

---

## 24. Assumptions to confirm

- Title is **Shroom!**; the hero is a mushroom character reminiscent of Hoplo from *Fantasia*
  (silhouette-only homage, no borrowed art). The name may be shortened for the app icon.
- Playfield size comes from the §3.3 palette, **not** a fixed 15×15; rectangular sizes are legal.
- **Every level from *Adventures of Lolo* 1, 2 and 3 must be representable**: the palette, glyph
  table (§13), enemy set (§7) and power-up set (§8) have to cover them. The 15×15 Lolo playfield
  is inside the palette; any Lolo-specific behaviour missing here is a gap to close, not a
  licence to shrink the palette.
- Kenney *Cute Fantasy* (CC0) ships unmodified or atlas-remixed; home-made terrain tiles (§11.3)
  accompany it under the dual-grid rule (§11.1).
- Single-player, offline, no accounts; asynchronous competition through recorded streams (§20).
