# Shroom! — implementation plan

Companion to `DESIGN.md`. `DESIGN.md` is normative: it says **what** the game is. This file says **how
to build it**, in what order, by whom-sized step, with an acceptance test per step. Nothing here may
contradict `DESIGN.md`; where this file names a rule, it cites the section that owns it. If a detail here
and a detail in `DESIGN.md` disagree, **`DESIGN.md` wins** and this file is the thing that gets fixed.

Every package below traces to a section of `DESIGN.md`. The last table (§F) is the full rule→code map;
work packages reference it rather than restating rules.

---

## A. Ground rules that constrain the build

1. **One logic core, no second implementation.** The solver, the player path and the replay path all
   drive the same `Logic.step()` (§14.5: "the validator solved it" means this room, not a similar one).
   Any package that introduces a parallel physics/collision path is a defect, not a shortcut.
2. **Determinism before graphics.** Every package lands its logic + tests first; the `View` layer is
   allowed to be ugly until WP-14. A package is not done until its run is byte-identical on two machines
   (§16.2).
3. **Integer time everywhere.** `LOGIC_STEP = 70` integer ms (§14.2). No `delta` in logic. The moment a
   package is tempted to multiply by `delta`, that is the bug — go to `View`.
4. **Terminology contract is a naming rule in code** (§3.1 / front matter): `tile` = 16 px visual unit,
   `subtile` = 8 px simulation unit. Identifiers are un-hyphenated (`subtile`, `room_hash`, `speed`),
   prose in comments may hyphenate. Never name a variable `halfTile` or `half-tile`.
5. **No K = 1 fallback.** `K` clamped `[2,6]`; a room that cannot reach `K ≥ 2` at 1280×720 is an import
   error (§15, §23 item 3).
6. **Consistency contract is an architecture rule** (§7.2): one behaviour table per kind id, read by the
   parser, validator, solver, editor palette and logic node. Implementation consequence: the table is a
   single file (§14.1 `KindTable`) — packages do not get to fork behaviour by world, theme or difficulty.
7. **Decisions to freeze before any record is accepted** (§16.4): hero footing on ice (§23 item 9),
   input-lead vs render-lead (§23 item 5), and every timing constant in §7.4. Each is a work-package
   task with an explicit "freeze" step, not an open question that silently hardens.

---

## B. Component map and dependency order

```
WP-0 scaffold ─┬─ WP-1 Sim ─ WP-2 Logic state ─ WP-4 movement ─ WP-5 push ─┬─ WP-6 key/door/advance
			   │                                                            ├─ WP-7 enemies
			   │                                                            └─ WP-8 power-ups
			   ├─ WP-3 parser/formats ─────────────────────────────────────┴─ (needed by all play packages)
			   ├─ WP-9 recorder/replay ────────────────────────────── feeds WP-11 proof, WP-12 validator
			   ├─ WP-10 solver pass 1 (reachability)
			   └─ WP-11 solver pass 2 + proof block ─── requires WP-9 + WP-10 + WP-5..8
			   └─ WP-12 validator ───────────────────── requires WP-11
			   ├─ WP-13 editor ───────────── requires WP-3, WP-12 (proof on save)
			   ├─ WP-14 View/assets ─────── independent of logic, blocked by no package
			   ├─ WP-15 HUD, settings, localisation
			   ├─ WP-16 content pipeline (packs, tutorial rooms, port tool)
			   └─ WP-17 CI harness (exists from WP-1, grows throughout)
```

Milestone mapping (`DESIGN.md` §21): **M0** = WP-0,1,2,3,4,9,17 · **M1** = WP-5,6(part),16(tutorials
T-01…T-06) · **M2** = WP-7,8(part),14,15(part) · **M3** = WP-10,11,12,13, dialog/localisation parts of
WP-15, and proof-block work in WP-3 · **M4** = WP-16 full (worlds 1–5, pack browser, themes), remaining
WP-7/WP-8 kinds, record verification.

| WP | Size | Depends on | Why it cannot move earlier |
|---|---|---|---|
| WP-0 | S | — | project must exist |
| WP-1 | S | WP-0 | the clock is what everything else counts in |
| WP-2 | M | WP-1 | state shape decides every later collision test |
| WP-3 | M | WP-0 | no room can be loaded without it; keep it logic-free |
| WP-4 | M | WP-1,2 | movement is the toy; needs occupancy arrays |
| WP-5 | M | WP-4 | the signature rule rides on movement |
| WP-6 | S | WP-4,5 | goal structure needs pushes to exist to be blocked by |
| WP-7 | L | WP-2,4 | enemies need the same clock and occupancy |
| WP-8 | L | WP-5,7 | power-ups branch on push and hazard state |
| WP-9 | M | WP-1,4 | recording must exist at M0 — proof, ghosts and validator all ride it |
| WP-10 | M | WP-2,4,5 | pass 1 is pure BFS over logic states |
| WP-11 | L | WP-9,10,5,7,8 | pass 2 needs the whole move set |
| WP-12 | M | WP-11 | verdicts are meaningless before a proof exists |
| WP-13 | L | WP-3,12 | editor without validator produces unprovable rooms |
| WP-14 | L | WP-4 | needs stable state to draw; no other dependency |
| WP-15 | M | WP-6,14 | HUD reads game state, settings need the clock |
| WP-16 | L | WP-3,12 | content needs the validator to gate it |
| WP-17 | S | WP-1 | grows continuously; never a final step |

---

## C. Repository layout

```
Shroom/
  project.godot                  # Godot 4.8, GDScript only (§23 item 8)
  src/
	sim/sim.gd                 # fixed-step clock, integer ms (§14.2)
	logic/logic.gd             # state + step(); no rendering, no nodes per body
	logic/occupancy.gd         # 2W*2H PackedInt32Array helpers
	logic/kind_table.gd        # THE behaviour table (§7.2) — ids, glyphs, params, move fn, danger fn
	logic/kinds/…              # one file per kind family: hero.gd crate.gd enemy_*.gd power_*.gd
	io/room_parser.gd          # §13 grammar; pure, no logic types
	io/room_writer.gd          # canonical re-serialisation for editor save
	io/room_hash.gd            # §14.7 SHA-256 over room lines excluding proof:
	io/pack_store.gd           # §14.1 PackStore, user_data://packs/…, imported = read-only
	rec/recorder.gd            # §16.1 stream format, tick-sampled
	rec/replay.gd              # drives Logic from a stream; desync detection (§16.3)
	solver/reach.gd            # pass 1 (§14.5)
	solver/play.gd             # pass 2 with tick mod L, 400 k cap
	solver/proof.gd            # produce + verify proof block (§14.7)
	validate/validator.gd      # §15 table as data: rule id → severity → check fn
	editor/room_editor.gd      # custom subtile editor over RoomHost (§14.4)
	editor/palette.gd          # reads kind_table so palette can never drift from behaviour
	view/view.gd               # interpolation between two logic states; owns delta
	view/zoom.gd               # §3.3 K computation + palette refusal (shared with WP-12, annex H.6)
	view/theme_*.gd            # §11.3 themes; art only, nine registered bundles
	view/hud.gd
	ui/settings.gd             # §22 speed setting, rebinds, reduced_flash, telegraph
	ui/records.gd              # §16.4 personal bests, accepted records, ghost list
	ui/i11n.gd                 # §19.1 string ids, §19.2 metrics, §19.3 art/theme overrides
	ui/dialog.gd               # §18
	main.gd                  # §14.1 GameMode switch: title | play | editor | pack_index
  tests/
	sim/test_clock.gd …        # one test node per package id in its name
	golden/streams/*.shroom.stream
	golden/rooms/*.shroom.txt
  assets/
	kenney_cute_fantasy/…      # CC0 pack, unmodified or atlas-remixed (§11.3)
	tiles/grass/ water/ marsh/ … # home-made 16 px tiles where the pack has none
	sfx/  fonts/
  packs/
	meadow/ world1_*.shroom.txt # shipped pack, every room proven
	tutorials/ T-01…T-10c.txt
  tools/
	port_lolo.gd               # §7.3 canon → Shroom! room import (§13 file, §12.3 format)
	prove_all.gd               # CI: re-prove every shipped room
  docs/
	DECISIONS.md               # dated freeze log; each entry names the `solver:` version it implies (§14.7)
	CHANGELOG-IMPL.md          # one line per package naming the DESIGN section implemented (§I item 4)
```

Rules of the layout: **no `.gd` in `logic/` may `get_node`, draw, or read `delta`**; the only way in is
`Logic.step(input_snapshot)`. `view/` reads Logic as *history* (previous + current state) — that is how
the half-tile glide and corner blending fall out instead of being tweens (§14.2, §4.4).

---

## D. Work packages

Each package: **Files · Tasks · Acceptance · Cited sections · Freeze step.**

### WP-0 — Project scaffold
- `project.godot` with GDScript only (§23 item 8), `display/window/stretch/mode = "viewport"` and
  `display/window/stretch/aspect = "keep"` on disk (already applied: A8 🔝). **Correction to §3.3:**
  `window/scale_mode = "integer"` is **not a setting in Godot 4.8** (`settings_get` → "Setting not found", and
  `Window` exposes no `scale_mode` property) — crispness comes only from an integer `K` on `Camera2D.zoom`.
  Base window 1280×720 (the minimum supported resolution, §3.3), plus `Window.min_size = (672, 736)` set at
  launch (SCREENS **Q20 ✅**), `main.gd` with the four `GameMode` states as stubs.
  Note for **Q21 ⚪** (which pixel space `K` measures): `stretch/mode` stays `"viewport"` for now; if you
  settle on `"disabled"`, this line changes and `fit_k` reads `get_window().size` instead.
- Add a `MODE` enum, no game logic. One smoke test that the app boots headless and exits 0.
- Add a `MODE` enum, no game logic. One smoke test that the app boots headless and exits 0.
- **Acceptance:** `godot --headless --quit` returns 0.
- Cited: §14.1.

### WP-1 — Sim clock
- `sim.gd`: `const LOGIC_STEP := 70`, integer accumulator, `tick: int`, emits `tick_advanced(tick)`
  and `frame_interpol(alpha: float)` (§14.2 "renders between the last two logic states").
- Drive with a **virtual clock** in tests: `Sim.feed(ms: int)` so tests are not wall-time dependent.
- Accept the §22 speed setting as a `View`-only scale factor (0.75/1/1.5×): logic tick cadence must not
  change (§22: setting is a `View` concern, not a logic input).
- **Acceptance:** feeding 70 ms N times advances exactly N ticks at 15 Hz, 30 Hz, 144 Hz and under a
  deliberately jittered feed; tick counts identical; a float `delta` anywhere in `logic/` is a CI failure
  (grep rule in WP-17).
- Cited: §14.2, §22, §16.2 rule 3.

### WP-2 — Logic state and occupancy
- `logic.gd`: terrain `PackedInt32Array` `W*H` tiles; occupancy `PackedInt32Array` `2W*2H` rebuilt per
  tick from the body list; hero struct (`subtile: Vector2i`, `dir`, `has_key`, `inventory`, `state`
  `WALKING|PUSHING|BLOCKED|DEAD|IDLE`); crate struct (`subtile`, `kind`, `pushed_by`); enemy struct
  (`subtile`, `pattern`, `tick`, `phase`, `period`, `recharge`) — §14.3 verbatim.
- `occupancy.gd`: `footprint_free(subtile, 2x2)`, `subtile_of_tile`, `body_top_left_max = (2W-2, 2H-2)`.
- **State snapshot**: `state_hash()` over ≤ ~40 bytes of all-int state (§14.3) for desync detection; a
  stable 16-bit `state_digest` for test goldens.
- `kind_table.gd`: the single table (§7.2) — `id → {glyph, params, spawn(), move(t), danger(t), uses_push}`.
  Register here or nowhere; nothing else may define behaviour.
- **Acceptance:** round-trip test — build a state, hash it, rebuild from the same numbers, hash equal;
  out-of-range footprint top-left rejected (§15 error row 4); a kind registered twice is a hard assert.
- Cited: §14.3, §3.1, §7.2, §15.

### WP-3 — Room file format (parser, writer, hash)
- Grammar from §13: `@ room NNN`, `name:`, `size:`, `theme:`, `grid:` block of `H`×`W` glyphs, entity
  lines `kind x,y params…`, and the `proof:` block. Glyph set = the two §13 tables (`.` `#` `~` `l` `i`
  `v`, plus the unimplemented `f` `s` `>` `c` parsed as **unknown-glyph warnings** until M5/M6).
- Coordinates: entity top-left in **subtile** units, `0 .. 2W-2` / `0 .. 2H-2` (§13 note). Parser keeps
  the original line text so a comment can be reproduced on save.
- `room_hash.gd`: SHA-256 over room's own lines in file order including comments, trailing whitespace
  trimmed, newline normalised, `proof:` excluded (§14.7).
- `room_writer.gd`: byte-stable re-serialisation; `parse(write(parse(x))) == parse(x)` in hash terms.
- Legacy `.lolo.txt` accepted by `pack_store` (§14.1).
- **Acceptance:** 12 golden files — including one with a comment-only edit whose hash differs, one at the
  `door 24,12` boundary, one with an out-of-range entity (error), one missing `proof:` (legal to edit,
  illegal to ship).
- Freeze: glyph table additions land here first as *parsed but flagged*.
- Cited: §13, §14.7, §14.1.

### WP-4 — Movement, glide, corner blending
- `hero.gd` step rules: orthogonal only, one subtile per step, legal iff 2×2 footprint free (§4.1);
  state machine transitions (§4.2); input buffering/chaining (§4.3); corner blending with zero pause
  (§4.4); input-lead model (§4.5) — decide lead vs render-lead here and **freeze** it (§23 item 5) so
  records are stable (§16.4).
- Feel numbers land as constants from §3.4 (0.070 s step, 0.140 s per tile, 0.35 s flash, 0.45 s death).
- **Acceptance (§4 tests, by eye at `K = 4` and in tests):** a held key chains without dead frames; an
  up→right corner at full speed produces no 1-tick pause (test asserts the tick sequence of positions);
  all four parity classes reachable (§4.1 last bullet).
- Cited: §4.1–4.5, §3.4.

### WP-5 — The push rule
- Contact rule measured in subtiles (§5.1): full-alignment push, half-overlap bump; one crate at a time
  (§5.2); crate variants and the ice rest rule (§5.3); liquid rule (`~`, `v` block crates, §5.2).
- **No undo path** is written here — deliberately absent (§5.4 / §9); WP-5's "give-up restart" is
  implemented in WP-6 as a **fresh `Logic` from the same file**, which is the whole reset contract.
- **Acceptance:** T-02-equivalent room solvable by the test player; bump produces `BLOCKED` + no crate
  motion; a crate on `i` glides to its rest position and stops where any part leaves ice (§5.3);
  a push line into water is `BLOCKED`, and the validator warns rather than errors (hand-off to WP-12).
- Cited: §5.1–5.4, §13 `i` note.

### WP-6 — Key, door, room advance, HUD basics, attempt counter
- Key collection, door exact-alignment requirement (§6), advance/next-room signal `ROOM_COMPLETE`,
  attempt counter as the "Uh-oh" counter, and the **give-up gesture**: dismiss key held 1 s, available
  from a soft-locked state, holding a direction does not block it (§9).
- Reset contract implemented as construction, not mutation: new `Logic` instance from the same file,
  enemies back at authored `phase`, `i` painted by `frost` erased, inventory cleared (§9 bullets).
- **Acceptance:** 10 rooms back-to-back in a test harness; a give-up mid-room yields byte-identical
  post-reset state to a fresh load (§9 "pure reset"), and nothing outside the room resets (§9).
- Cited: §6, §9, §16.1 `g n` interplay.

### WP-7 — Enemies and hazards
- Implement in kind-id order from §7: `patrol`, `bee`, `spider`, `lobber`, `chompah` (+1×1 projectile),
  `frost`, `water_row`. Motion primitives + cadence exactly as the §7.4 table (8/7/6+20/16/28+2+14
  defaults, `phase` formula `(tick + phase) mod speed_ticks == 0`).
- Contact rules (§7 rules list): per-tick footprint intersection, straddle counts, no place-swap,
  enemies never enter crate/door/wall/water subtiles, declaration order is part of the room (§7.4 ordering
  rule), **one room-global clock drives every body's per-tick action handling (A10 ✅)** — a blocked body
  simply does not act; nothing "keeps" or "freezes" a phase. Anything with a delay compares its own stamp
  (`last_shot_tick`, `armed_at_tick`) against the room tick, and an armed enemy takes the room tick at first
  arming as its stamp, not a private clock. Logic never runs on delta time; animations may.
- The projectile is a 1×1 hazard token the hero cannot bump (not a pushable body), but it takes part in the
  **same per-tick footprint pass** as every other participant — **no parallel collision path (A4 ✅)**.
  "Its own collision path" in §7's intro means its own *movement* rule, not its own pass.
- `lava_row` is **not** a separate kind: same code path as `water_row` with a lethal flag (§11.3 rule 3),
  so one row in `kind_table` with a `lethal` parameter; a crate can never be pushed into either liquid
  (§5.2), and WP-12 flags the "only crossing needs `bridge` and none is collectable" case as a **route
  warning**, not an error (§11.3 tail, §15 warning set).
- Deferred canon kinds from §7.3 (`snakey`, `skull`, `alma`, `rocky`, `medusa`, `don_medusa`, `moby`)
  land at M5/M6 (§23 item 11); register them in `kind_table` as `status = future` so the parser accepts
  them and the validator errors on use until implemented.
- **Acceptance:** a `twitch` room with `recharge ≤ 8` is beatable by the test player (M2 done-means);
  two runs at different display fps produce identical enemy positions; the 2-tick telegraph window (§22)
  is a `View` effect that does not alter firing ticks.
- Cited: §7 intro/rules, §7.1, §7.2, §7.3, §7.4, §10.1, §22.

### WP-8 — Power-ups
- §8 table + §8.4 canon research: collect ≠ use; 3-slot inventory, 4th pickup refused; `U` cycles,
  `1`/`2`/`3` select, use press fires the effect; all room-scoped and cleared on death (§8 rules, §9).
- Effects: `temp_key`, `shot` (destroys first crate in lane, permanent for the room), `bridge` (one
  crossing, `bridge_burn_ticks = 43` on lava only, never on water — §8.4), `hammer` (one subtile nudge
  ignoring §5.1), `summon`, `skunk_bomb` (N authored ticks), `pogo`, `skate`, `teleport_pair`, `spare_key`
  (§8 rows). Canon-only kinds `arrow_turn`, `sledge`, `egg_shot` registered as `status = future`.
- **Acceptance:** each effect has one golden room where it is the *only* solution, plus one where the
  room is solvable **without** it (§14.5 "use is an optional branch"); using `shot` on a room that
  strands the key produces the §15 warning, not an error.
- Cited: §8, §8.4, §9, §14.5.

### WP-9 — Recorder and replay
- Tick-sampled input snapshot: four direction bits, held-vs-tapped flag, `use_*` events (§16.1). Stream
  text format exactly as the §16.1 example, including `w n` waits, `g n` give-ups, `t=push` / `t=bump`
  tags and `@ N complete`.
- `replay.gd`: drives `Logic` with no player input (§14.6); compares `state_digest` each tick; first
  mismatch → **desync report** with tick, expected/actual digest, and the offending event (§16.3).
- Streams store **inputs only**, never positions — the whole point is that the simulation is re-run
  (§16.1 last bullet).
- Ghost: replay into `View` as a translucent body driven by the stream's state history, not a recorded
  path.
- **Acceptance:** a 30-second room round-trips to ≈430 entries and replays to `ROOM_COMPLETE`; a one-tick
  perturbation is caught and localised; compressed size 1–2 kB (§16.1).
- Cited: §16.1–16.3, §14.6.

### WP-10 — Solver pass 1 (reachability)
- Hazard-ignoring BFS over `(hero_subtile, sorted crate_subtiles, inventory_mask)`; crates on `i`
  expanded only to rest positions (§14.5). Used by the validator as an error verdict (§15 row 9) and
  as the cheap pre-filter before pass 2.
- **Acceptance:** rooms with a walled-off key or door are rejected in <50 ms; false-positive test rooms
  (unreachable only because of hazards) must pass pass 1 and fail pass 2 later.
- Cited: §14.5, §15.

### WP-11 — Solver pass 2 + proof block
- Pass-2 space: pass-1 states plus `tick mod L`, `L = lcm(enemy periods) ≤ 240`; move generation reuses
  the player's move set plus optional power-up branches (§14.5). **Budget: 400 k states**, restated as a
  memory bound, not a deadline (Pillar 1).
- Outputs `min_moves` (direction presses, §10 rule 2), `min_ticks`, `twitch` label (shortest solution
  needing a `recharge ≤ 8` dodge, §10.1), and the shortest solution as a §16.1 stream.
- `proof.gd`: writes the `proof:` block (§13 example: `hash:`, `solver:`, `min_moves:`, `min_ticks:`,
  `twitch:`, `solution:`) and **verifies by replay**, not by trusting the BFS (§14.7).
- Improvements if the budget is hit (in this order, per §14.5): bidirectional search, IDA*, a per-world
  `L` ceiling — only raise 400 k as a last resort.
- **Acceptance:** a room whose proof stream replays to `ROOM_COMPLETE` with matching counts; edit any
  comment → hash mismatch → proof dropped; `solver:` version bump invalidates every proof (§7.2 versioning).
- Cited: §14.5, §14.7, §10.1, §16.4, §12.3.

### WP-12 — Validator
- Encode the §15 table as **data**: `id → {severity, predicate, message}`, message naming the rule and
  section. Errors block import **and** the editor's Ctrl+S; warnings dismissible per room (§15 tail).
- `experimental:` pack header downgrades the proof rows to warnings (§14.7).
- **Acceptance:** one golden room per §15 table row — **12 error rows, 5 warning rows, 2 info rows,
  19 assertions in total** — each naming the rule id and the section in its message; the
  "info: proof covers authored start only" row must not produce any mid-room state check (§5.4/§9).
- Cited: §15, §14.7, §10, §10.1, §8.

### WP-13 — Editor and share format
- Custom subtile editor over `RoomHost`, **not** `TileMapEditor` (§14.4); two palette rows mirroring the
  two resolutions (§12.1): terrain paints whole tiles, bodies snap to subtiles with a "snap to tile"
  toggle; enemy second row edits spawn+direction+`phase` 0–15 and typed `period`/`recharge` (§12.1).
- Playtest in place on the same clock (`Space`) (§12.1); authoring flow (§12.2): edit → Ctrl+S runs
  pass 1 + pass 2 → writes `proof:`; any line edit **drops** `proof:` (§14.7 invalidation rule 1).
- Export refuses rooms with missing/stale `proof:` and names them (§12.3, Pillar 1).
- Share format: the file in §13 is the share unit; copy/paste-survivable (§13 intro).
- **Acceptance (§21 M3 done-means):** author → prove → validate → playtest → share a room in under
  2 minutes, measured in a scripted session; edit one line and Ctrl+S is refused until re-solved.
- Cited: §12.1–12.3, §14.4, §14.7.

### WP-14 — View, dual-grid art, themes
- Terrain in one `TileMapLayer` at 16 px stamps; entities as sprites at 8 px subtile positions; props
  (path stamps) at subtile offsets, never collidable (§11.1 rules 1 and 5). Budget ~10–20 distinct
  tiles (§11.1).
- Interpolation: `View` keeps the last two logic states and lerps at `alpha` from `Sim` — this is where
  the half-tile glide lives; corners blend by drawing the interpolated path, never by pausing (§4.4).
- Neighbour-driven shore selection at draw time (the `shore_n`/`shore_s` rule proven in
  `sample-tiles-grass.html`), `l`/`r` mirror, no quadrant composites.
- Themes (§11.3) are **bundles** — coarse terrain tiles + prop set + body sprites for that world +
  palette — keyed by `theme:` id and art-only: switching a theme may not change any behaviour, so add
  the CI test that re-proves one room under two themes and diffs the solution (§7.2, §11.3 rule 1).
  Player-supplied themes load from `user_data://themes/` with §19.3 overrides; the editor's theme picker
  reads that directory (§11.3 last rule). The readability column of the §11.3 table is the art checklist
  per theme (hedge-vs-crate silhouette, plank seams running with the grid, mushrooms not reading as
  crates, void edge one tile thick).
- Ice/sand visuals: `s` = two render frames per subtile step with logic unchanged (§13, §7.4); ice
  never makes the hero slide (§4.1). `i` painted by `frost` is ordinary ice (§13 note).
- Kenney *Cute Fantasy* (CC0) unmodified or atlas-remixed; home-made 16 px tiles where the pack has
  none (§23 item 1, §11.3). Verify the fit early: **do this package's tile survey before M0 art work**.
- Cited: §11.1, §11.2 (audio cues: refuse thud, lean at contact — §23 item 2 mitigation), §11.3, §23
  item 1.

### WP-15 — HUD, settings, dialog, localisation
- HUD from §6/§9 (attempt counter, inventory slots, "Uh-oh"); §22 settings: rebindable d-pad + WASD
  with identical single-step semantics, speed setting (View only), `reduced_flash`, `telegraph=off`,
  colour-blind silhouettes.
- §18 dialog: ≤1 line on tutorial room entry, dismiss key with a single press, authored text with
  string ids (§19.1), font metrics (§19.2), theme/art overrides (§19.3).
- **Acceptance:** with all settings at non-defaults, a golden stream still replays identical (§7.2,
  §22); dialog off leaves the mechanic legible (§17 rule 1).
- Cited: §6, §9, §18, §19, §22.

### WP-16 — Content pipeline
- Packs on disk: `meadow` worlds 1–5 with the §10 ramp and the §10.1 dial ladder, `tutorials` T-01…T-10c
  (§17 table incl. min-moves column), `theme:` assignments drawn from the **nine registered themes**
  (§11.3): `grass` `brick` `sand` `ice` `lava` `mossy_stone` `cellar_wood` `marsh` `cloud`; `theme:` is
  per room, `grass` is the fallback when the field is absent.
- `prove_all.gd`: every shipped room re-proved in CI; a shipped room without a fresh proof fails the
  build (§14.7, §15, Pillar 1 publication gate in §12.3).
- `port_lolo.gd`: canon room → §13 file using §7.3/§7.4 ids; records the canon enemy id per
  line so timing calibration differences stay auditable (§23 item 10). Not a coverage claim until the
  M5/M6 canon kinds land (§23 item 11).
- Pack browser + import (§15 gating, imported packs read-only, §14.3 save/load note); §20 asynchronous
  competition via streams only.
- Cited: §10, §10.1, §11.3, §17, §14.7, §15, §12.3, §23 items 10/11.

### WP-17 — Test and CI harness (starts at WP-1)
- Headless Godot test runner, one test file per WP id; **static checks** as tests: no `delta` in
  `logic/`, no float in `Sim`, no `kind ==` switch outside `kinds/`, no `K < 2` path, terminology
  grep for `halfTile|half_tile|stand-off` (§11.1 / §3.1 naming rule).
- Golden streams + `state_digest` traces; determinism test = same stream replayed twice and on the CI
  machine vs local (M4 done-means: "an accepted record verifies on a second machine", §16.4).
- `tools/prove_all.gd` in CI (WP-16), plus the theme-invariance test (WP-14) and the reset-purity test
  (WP-6).
- Cited: §16.2–16.4, §14.7, §7.2.

---

## E. Definition of done per milestone (from §21, restated as checks)

| Milestone | Gate test that must be green |
|---|---|
| M0 | `test_clock`, `test_movement`, `test_corner_blend`, `test_recorder_roundtrip`; §4 tests by eye at `K = 4`, no corner hitch; no desync on replay |
| M1 | push-rule goldens; give-up purity test; T-01…T-06 proven and solvable without dialog |
| M2 | 10-room chain + ghost + personal best; `twitch` room beatable; `patrol`/`bee`/`chompah`/`water_row` goldens |
| M3 | scripted author session under 2 minutes edit→prove→validate→playtest→share; stale-proof refuses Ctrl+S; validator 19/19 rows asserted (12 error, 5 warning, 2 info) |
| M4 | `prove_all` green for worlds 1–5; broken community packs refused; record verifies on second machine; themes re-prove identically |

---

## F. Traceability map (DESIGN rule → implementing code)

| DESIGN section | Rule / constant | Where implemented | Package |
|---|---|---|---|
| §3.1, §13 | tile vs subtile, top-left of 2×2 footprint, `0 .. 2W-2` | `occupancy.gd`, `room_parser.gd` | WP-2, WP-3 |
| §3.3 | room size palette, `K ∈ [2,6]` | `validator.gd`, `view/zoom.gd` | WP-12, WP-14 |
| §3.4 | 0.070 s step, 0.140 s per tile, flash/death | `sim.gd` constants | WP-1 |
| §4.1–4.5 | motion, state machine, chaining, corners, input-lead | `kinds/hero.gd` | WP-4 |
| §5.1–5.4 | contact push, one crate, ice rest, no undo | `logic.gd` push + `kinds/crate.gd` | WP-5 |
| §6, §9 | key/door alignment, give-up, pure reset | `kinds/hero.gd`, `room_host.gd` | WP-6 |
| §7, §7.1, §7.2, §7.4 | kinds, water rows, behaviour table, cadences | `kind_table.gd`, `kinds/enemy_*.gd` | WP-7 |
| §7.3, §23 items 10/11 | canon ids, calibrated timing, future status | `kind_table.gd` (`status=future`), `port_lolo.gd` | WP-7, WP-16 |
| §8, §8.4 | power-up effects, 3 slots, use gesture, canon divergences | `kinds/power_*.gd` | WP-8 |
| §10, §10.1 | world ramp, twitch dials | content in packs, validated by `validator.gd` | WP-16, WP-12 |
| §11.1–11.3 | dual grid, budgets, art-only themes | `view/*`, `assets/tiles/*` | WP-14 |
| §12.1–12.3 | editor UI, authoring flow, publication gate | `editor/*`, `main.gd` | WP-13 |
| §13 | file format | `io/room_*` | WP-3 |
| §14.1–14.7 | scene layout, fixed step, data shapes, solver, recorder, proof | `sim.gd`, `logic/*`, `solver/*`, `rec/*` | WP-1, WP-2, WP-10, WP-11, WP-9 |
| §15 | 19 validator rows (12 error + 5 warning + 2 info, hand-counted DESIGN D1123-D1141; **A3 ✅** — the
  old "14" was stale) | `validate/validator.gd` (rules as data) | WP-12 |
| §16.1–16.4 | stream format, determinism, ghosts, record proof | `rec/*`, `ui/records.gd` | WP-9, WP-15 |
| §17 | tutorial set | `packs/tutorials/*` | WP-16 |
| §18, §19 | dialog, localisation | `ui/dialog.gd`, `ui/i11n.gd` | WP-15 |
| §20 | coop deferred | no code; unknown `mode:` keys rejected in WP-3, `coop` reserved for the two-channel stream §20 would need | WP-3 |
| §22 | settings | `ui/settings.gd` | WP-15 |
| §23 items 5, 9 | input-lead, hero footing on ice | freeze tests in WP-4, WP-5 | WP-4, WP-5 |

---

## G. Open items that block specific packages (carried from §23)

| Item | Blocks | Needed decision | Package that must settle it |
|---|---|---|---|
| §23 item 9 hero footing on ice | WP-5, WP-11, §16.4 records | (a) no push from `i` / (b) allowed / (c) power-up braced stance | WP-5 freeze step; must be **before** any record is accepted |
| §23 item 5 input-lead | WP-4, WP-9, WP-14 | keep logic-lead, or move hazard tests to the interpolated position | WP-4 |
| §23 item 1 Cute Fantasy tile fit | WP-14 | survey the pack; author home-made 16 px floor/wall where needed | WP-14 tile survey, scheduled **early** |
| §23 item 10 canon timings | WP-7, WP-16 | accept calibrated constants; emulator measurement would be a `solver:` bump | WP-7 (no action now, only documentation) |
| §23 item 11 canon kinds unbuilt | WP-16 port tool coverage | sequence: M5 shot/egg + warp holes, M6 sight/dormancy family | WP-11/WP-16 (M5), WP-7 (M6) |
| §23 item 4 twitch balance | WP-16 dial ladder | tune `R` per world; validator labels affected rooms | WP-12 + WP-16 |
| §14.5 proof budget overrun | WP-11 | simplify the room / improve the search / `experimental:` pack | WP-11 |
| Solver version string | every proof and record | one constant `SOLVER_VERSION` in `solver/proof.gd`, bumped on any behaviour-table change (§7.2) | WP-11 |

---

## H. Detail annexes (what a package actually writes down)

### H.1 `src/sim/consts.gd` — one numeric source of truth

Every constant cited by `DESIGN.md` exists here once; `grep -n` for a literal number in `logic/` is a
CI failure. Names match `DESIGN.md` identifiers (un-hyphenated).

```gdscript
const LOGIC_STEP := 70              # ms, integer (§14.2, §16.2 rule 3)
const K_MIN := 2
const K_MAX := 6                    # §3.3 / §23 item 3, no K = 1 fallback
const TILE := 16
const SUBTILE := 8
const BODY := 2                   # sub-tiles per body side (§3.1)
const PASS2_STATE_CAP := 400_000  # §14.5 budget; memory bound, not a deadline (Pillar 1)
const TELEGRAPH_TICKS := 2        # §22 lane pre-flash, View only
const SPEED_PRESETS := [0.75, 1.0, 1.5]   # §22, clock scale only
```

Kind cadences are **not** in `consts.gd` — they live in `kind_table.gd` rows (§7.2 table = single source),
so WP-7 adds rows rather than constants:

| kind | `speed_ticks` / period default | source row |
|---|---|---|
| `patrol` | 2 (the §7.4 "8" is NES **frames**: 8 × 16.6 ms ≈ 133 ms = 2 Logic ticks at 70 ms) | §7.4 |
| `bee` | 7 | §7.4 |
| `spider` | 6 + hold 20 | §7.4 |
| `lobber` | N = 16 | §7.4 |
| `chompah` | fire 28, projectile 2/tick, recharge 14 | §7.4 |
| `frost`, `water_row` | per §7.1 / §7.4 row | §7.1, §7.4 |
| future (`snakey` 12, `skull` 10, `alma` roll 2 / resume 10, `rocky` 10, `medusa` 1, `don_medusa` 9, `moby` 12) | §7.4 | §7.4 |

Power-up constants (§7.4 / §8.4, registered with `status = future` until M5): `SHOTS_PER_PICKUP = 2`,
`EGG_HATCH_TICKS = 71`, `EGG_SINK_TICKS = 28` *(unmeasured, marked `*` in DESIGN §7.4)*, `RETURN_ARM_TICKS = 71`, `WARP_HOLES_MAX = 8`, `PUSH_COMMIT_TICKS = 2`, `WATER_TRANSITION_TICKS = 2` — the 71s come from measured Lolo 3 timings (≈300 NES frames ≈ 5 s), see DESIGN §7.4;
`bridge_burn_ticks = 43` on `v`, `0` on `~`.

### H.2 State encoding (needed identically by WP-2 digest, WP-10 pass 1, WP-11 pass 2)

- `hero_pos = y * 2W + x` over subtile top-lefts → ≤ 38 × 38 = 1444 in a 19 × 19 room (§14.5).
- Crate positions: **sorted** `Int32` list packed as `pos + 1444 * index`; a crate-free room is `0`.
- `inventory_mask`: one bit per collected key/power-up id (≤ 16 bits; §8 3-slot inventory + §6 keys).
- `pass1_key = hash(hero_pos, crates…, inventory_mask)`; `pass2_key = pass1_key + tick mod L`,
  `L = lcm(enemy periods)`, cap `L ≤ 240` (§14.5). Assert `L` is computed from authored `period`
  values only — never from a theme, world or difficulty tier (§7.2 banned keys).
- `state_digest()` = FNV-1a over the same packed ints, then a 16-bit fold: cheap enough to compare per
  tick in tests; `state_hash()` = SHA-256 of the same bytes, used for desync reports (§14.3, §16.3).
- Full-state budget: hero + ≤4 crates + enemies in ~40 bytes (§14.3) — assert `serialized_size() <= 64`
  in a WP-2 test so the claim stays true as kinds are added.

### H.3 Stream grammar to pin in WP-9 (parser + writer in one file, byte-exact)

```
line        := comment | event
comment     := '#' text
event       := key tick [ '=' tag ] [ 'h' ]
key         := 'u' | 'd' | 'l' | 'r' | 'w' | 'g' | '@'
tag         := 't=push' | 't=bump' | 'use=<power_id>'
@line       := '@' tick 'complete'
```
Writer rules that must be tested for byte-stability: events in ascending tick order, `w n` for any
run of idle ticks ≥ 1 (§16.1 pause rule), `g n` allowed between attempts, exactly one `@` line, held
presses emit one entry with `h` rather than repeats. `parse(write(parse(x))) == parse(x)` and
`write(parse(write(x))) == write(x)`.

### H.4 Test inventory (test file names are fixed now, so packages can name their own gate)

| Package | Gate test | Asserts |
|---|---|---|
| WP-0 | `test_boot` | headless exit 0 |
| WP-1 | `test_clock` | jittered ms feeds → exact tick counts at 15/30/144 Hz |
| WP-2 | `test_state_roundtrip`, `test_footprint_range`, `test_kind_table_unique` | digest stability, `0..2W-2` clamp, one row per kind |
| WP-3 | `test_parser_goldens`, `test_room_hash_sensitivity`, `test_writer_stable` | 12 goldens, comment-only edit changes hash, byte-stable writer |
| WP-4 | `test_motion_legal_only`, `test_corner_blend`, `test_chaining` | tick-position sequences; zero pause at corners; all four parity classes reachable |
| WP-5 | `test_push_contact`, `test_bump_half_overlap`, `test_ice_rest`, `test_water_blocks_crate` | §5.1–5.3 |
| WP-6 | `test_reset_purity`, `test_giveup_gesture`, `test_door_alignment` | post-give-up state == fresh load |
| WP-7 | `test_enemy_phase_determinism`, `test_declaration_order`, `test_recharge_dodge_room`, `test_projectile_not_pushable` | §7.4 rules |
| WP-8 | `test_power_<id>_only_solution` ×11, `test_optional_branch` ×11 | each effect solvable alone; room still solvable without it |
| WP-9 | `test_stream_roundtrip`, `test_desync_localised`, `test_stream_size` | ≈430 entries / 1–2 kB; one-tick perturbation caught |
| WP-10 | `test_reach_rejects`, `test_reach_allows_timing_only` | §14.5 pass 1 |
| WP-11 | `test_proof_replays`, `test_stale_proof_dropped`, `test_solver_version_bump_invalidates` | §14.7 |
| WP-12 | `test_validator_rows` | 19/19 (§15) |
| WP-13 | `test_author_session_under_2min`, `test_ctrl_s_refused_unproven` | §21 M3 done-means |
| WP-14 | `test_theme_invariance`, `test_tile_budget` | same solution under two themes; ≤20 distinct tiles |
| WP-15 | `test_settings_do_not_change_stream` | §22 / §7.2 |
| WP-16 | `test_prove_all` | every shipped room has a fresh proof |

### H.5 Asset manifest for WP-14 (do the survey, then fill the table)

Columns: `theme id` (§11.3) · `tile glyph` (§13) · `16 px tile id` · `8 px entity sprite id` ·
`source: kenney | home-made` · `subtile offsets drawn`. One row per glyph per theme; the survey step
(§23 item 1) fills `source` for real Kenney files before any drawing work starts. Props (path stamps,
§11.1 rule 5) are a separate sheet and must never appear in `occupancy`.

### H.6 Zoom and palette (shared by WP-12 validator, WP-14 view, WP-16 content)

Implemented once, in `src/view/zoom.gd`, called at room load; the validator calls the same function so
a room that fails the palette check cannot reach the view.

```gdscript
const PALETTE_TILES := [9, 11, 13, 15, 17, 19]   # §3.3; both dimensions, rectangles legal (19x13 etc.)
func compute_K(w: int, h: int, vp_w: int, vp_h: int, hud_h: int) -> int:
    # largest integer K with (w+2)*16*K <= vp_w  and  (h+2)*16*K + hud_h*K <= vp_h   (§3.3 formula)
    # clamp to [K_MIN, K_MAX]; return 0 when the clamped value cannot be reached → load refusal
```

- A `0` return is the §15 error / §3.3 "window too small" path: refuse the load, name the smallest
  resolution that would reach `K ≥ 2`, never crop, never fall back to `K = 1` (§23 item 3).
- Recompute per room — a 9×9 room must not borrow a 19×19 zoom (§3.3 tail).
- Letterbox the leftover margin; never rescale it.
- CI guard: assert `compute_K` returns ≥ 2 for all six palette sizes at 1280×720, 1366×768 and
  1920×1080 (the §3.3 table has 15×15 → K 2, 2, 3 and 19×19 → 2, 2, 3 — assert those exact pairs).
- **Two open items this code depends on (do not invent values):**
  - `hud_h` has no px value anywhere in DESIGN (OPEN-QUESTIONS §B "HUD height" row) — the validator's rule 1
	and this call cannot be written until you supply the band height and its contents.
  - **Q21 ⚪ — the reference frame**: are `vp_w`/`vp_h` raw `get_window().size` (live) or post-stretch
	`get_viewport().rect.size`? SCREENS §0/Q21 recommends live window size with `stretch/mode = "disabled"`;
	import-time validation uses the same rule **plus** the launch-time `Window.min_size = (672, 736)` guard
	(Q20 ✅), which is what makes "an import that passes can always be displayed" true. The 1280×720 assertion
	above is a *palette* check, not the player's live viewport.

### H.7 The §15 table as data (WP-12 writes exactly these 19 rule ids)

`validate/validator.gd` holds `RULES: Array = [{id, severity, check, msg}]`; the CI test asserts
`RULES.size() == 19` and that each id has at least one golden room. ids in table order:

| # | id | severity |
|---|---|---|
| 1 | `size_or_zoom` | error — palette miss or `K < 2` at 1280×720 |
| 2 | `grid_shape` | error — row width ≠ `W` or row count ≠ `H` |
| 3 | `heroes_doors` | error — exactly one `hero`, exactly one `door`, ≥1 `key` reachable to it |
| 4 | `footprint_range` | error — footprint over wall/water/lava, or top-left > `2W-2, 2H-2` |
| 5 | `corridor_width` | error — free space < 2 subtiles on a route the hero needs (§11.1 rule 2) |
| 6 | `enemy_path` | error — lane crosses wall/water/body, or `speed ∉ {1,2}` |
| 7 | `theme_registered` | error — `theme:` not one of the nine §11.3 ids |
| 8 | `pass1_unsolvable` | error — key/door unreachable with hazards removed (§14.5) |
| 9 | `proof_missing` | error on shipped rooms (§14.7) |
| 10 | `proof_hash_stale` | error — `hash:` ≠ own lines (§14.7) |
| 11 | `proof_solver_mismatch` | error — `solver:` ≠ running version (§14.7) |
| 12 | `proof_stream_replay` | error — stream must reach `ROOM_COMPLETE` at stated counts (§16.1) |
| 13 | `experimental_unproven` | warning — legal in an `experimental:` pack |
| 14 | `below_world_minimum` | warning — intended solution shorter than the world minimum (§10 rule 2) |
| 15 | `short_recharge_out_of_worlds` | warning — `recharge ≤ 8` dodge outside worlds 3+ (§10.1) |
| 16 | `crate_into_water` | warning — a legal push line ends in water |
| 17 | `power_useless_or_stranding` | warning — collectable but never usable; or `shot` leaves it unsolvable (§8) |
| 18 | `walkthrough` | info — door reachable with no push (world 1 + tutorials only) |
| 19 | `proof_covers_start_only` | info — soft-locked states are legal, exited by room restart (§5.4/§9) |

Rules 13–19 are **non-blocking** (§15 tail: warnings dismissible per room, errors block import and
`Ctrl+S`). Rule 19 emits no state checks at all — it is a statement about scope, and a test asserts the
validator never inspects mid-room states.

### H.8 Asset budget WP-14 must hit (§11.1, restated as an acceptance count)

Per theme: **1** seam-safe low-contrast floor tile, **1–3** wall tiles (scattered self-contained blocks,
so no autotiling), **1** water tile + **2** shore variants where shorelines are visible → **~10–20
distinct tiles total** across the set, plus **~15–20** entity sprites and **~60** animation frames
(§11.1 adopted branch). The rejected single-fine-grid path (4–8× the tiles, quadrant composites) must
stay rejected: a CI assertion `distinct_tile_count() <= 24` over all registered themes catches drift.

The four §11.1 rules become code obligations, not notes:
1. anything off-grid is an immovable **body** (`statue`, `boulder` — §12.1 body row carries them), never
   terrain, which is what keeps the tileset closed;
2. corridors < 2 subtiles are validator errors (rule 5 of §15, `corridor_width`);
3. frame thickness ≥ 1 tile + floor background fill, so a body at the extreme subtile position still
   draws inside the frame with no extra tile — assert in a WP-14 test that `door 2W-2, y` draws in-bounds;
4. floor tile seam-safe because a half-offset crate straddles four floor tiles: the crate's outline, not
   the floor, carries readability (the `sample-tiles-grass.html` page is the visual proof; keep it as
   the reference for `test_floor_seam_safety`);
5. terrain in one `TileMapLayer` at 16 px, entities `Sprite2D` at subtiles, prop layer may place 16 px
   stamps at subtile offsets because it never collides.

### H.9 Sequencing rules that are not obvious from §B

- WP-3's parser is written **before** WP-4's first movement test, because every movement test loads a
  golden room file rather than constructing state by hand — hand-built state is only for unit tests of
  `occupancy.gd`.
- WP-9 (recorder) lands **before** WP-7 (enemies): the recorder is timing-agnostic, and landing it early
  means enemy work is verified by streams from day one (§21 M0 lists the recorder; §16.3 desync is the
  cheapest enemy regression net).
- WP-10 (pass 1) lands right after WP-6 — it needs no enemies, and the §15 `pass1_unsolvable` verdict is
  the first thing a content pipeline needs.
- WP-11 (pass 2 + proof) waits for WP-7 **and** WP-8: pass 2 must enumerate the same moves as the player,
  so an unimplemented kind means an incomplete move set and therefore an unsound proof.
- Do not start WP-13 (editor) before WP-12: an editor without the validator produces unprovable rooms
  that only fail at export (§14.7 rule 1).

---

### H.10 How the harness is actually run (WP-17 entry points)

```
godot --headless -c -c tests/            # full test set, exit non-zero on any failure
godot --headless --path tools/ -s prove_all.gd          # re-prove every shipped room (WP-16 gate)
godot --headless -s tests/rec/test_stream_roundtrip.gd  # one gate, for fast iteration
godot --headless -s tools/determinism.gd <stream>       # two-machine check: prints state_digest trace (§16.4)
```

Static greps wired as CI failures (the §7.2 one-code-path rule): no `delta` in `src/logic/`, no float
literals in `src/sim/`, no `kind ==` / `match kind` outside `src/logic/kinds/`, no `K = 1` path, and no
`halfTile` / `half_tile` identifiers anywhere (terminology contract, §3.1).

Runtime data layout (separate from the repo, §14.3): `user_data://packs/` for authored packs written by
the editor, `user_data://packs/incoming/` for the import box, `user_data://packs/<imported>/` treated
read-only, and `user_data://themes/` for player-supplied bundles (§11.3 last rule).

Two notes on this block, from the current answers and the 4.8 audit:
- **`user_data://` is a design-doc placeholder, not a Godot scheme** (OPEN-QUESTIONS §B: resolver undecided).
  Since **Q19 ✅** official sets are `.pck` bundles **installed with the application** — there is no updater,
  no download staging for them — so the only runtime-authored content here is *player folders* (`[ Save to
  Folder ]`, Q18 ✅ default) and packs the player has imported. The rename decision (`user://shroom/packs/…`
  or a real resolver) only has to cover those.
- A pack on disk is a **`.pck` bundle + `.shroom.manifest`** (C ✅: one `.shroom.txt` = one room), and a
  freshly imported pack may not be mountable in the same session — GDScript has no `DirAccess`-style mount
  call (OPEN-QUESTIONS §C ⚪ `.pck` runtime mount row). Pick the staged-and-reload path (a) or accept loose
  `.shroom.txt` files directly (b) **before** WP-14/WP-16 are coded.

---

## I. Session plan (how the work gets done)

1. **Sweep first.** Before writing engine code, re-run the `DESIGN.md` integrity sweep (sections 1–24,
   encoding, cross-refs) so the plan tracks the current normative text.
2. **Two tracks in parallel**, because they never touch the same files: **Track A** logic spine
   (WP-1 → 2 → 3 → 4 → 5 → 6 → 9) and **Track B** view/assets (WP-14 tile survey, art budget).
   WP-7/8 join Track A after WP-6; WP-10/11/12/13 after WP-9.
3. **Never start WP-11 without WP-9 passing round-trip**, or the proof has nothing to replay.
4. Each package ends with: tests green, a golden added to `tests/golden/`, one line added to
   `CHANGELOG-IMPL.md` naming the DESIGN section implemented. No package ends "mostly done".
5. Freeze items in G get a dated entry in `DECISIONS.md` the moment they are settled, with the
   `solver:` version they imply (§7.2 versioning, §16.4 record acceptance).

---

## J. Subtask checklists and freeze steps (one block per package)

`- [ ]` items are ordered commits. `Freeze:` names the decision that must be locked in `DECISIONS.md`
with the `solver:` version it implies (§7.2 versioning), because it changes recorded streams (§16.4)
or proofs (§14.7).

**WP-0 scaffold** ✅ (done — headless run green, see M0 log below)
- [x] `project.godot`: GDScript, `display/window/stretch/mode = "viewport"` + `aspect = "keep"`,
	  base 1280×720 — **no "integer scale mode" setting exists in 4.8** (A8 🔝); crispness comes from the
	  integer `Camera2D.zoom` `K` (H.6), and launch also sets `Window.min_size = (672, 736)` (Q20 ✅) via
	  `ShroomMain._apply_window_floor()` in `src/main.gd` (no `display/window/size/min_*` setting exists)
- [x] `src/main.gd` (`class_name ShroomMain`, root `Main` in new `src/main.tscn`, now the main scene):
	  `enum MODE { TITLE, PLAY, EDITOR, SETTINGS, QUIT }` + `MODE_OF` string→MODE table + `mode_changed`
	  signal. ⚠ §14.1 lists `title | play | editor | pack_index`: the pre-development **placeholder**
	  menu that used to sit in this slot is gone, but the spec menu is here — `src/ui/main_menu.gd`
	  (`class_name MainMenu`) + `src/ui/main_menu.tscn`, instanced as `Menu` in `src/main.tscn`. The
	  four literal buttons (Play/Create/Settings/Exit, SCREENS.md §2) route through `ROUTES` into
	  `set_mode(String) -> bool`, `exit_pressed` into `enter_quit_mode()`, and an unassigned target is
	  refused on the status line instead of changing scene; **`pack_index` settled at WP-5: it is a menu
	  route, not a `MODE`** — a GameMode selects a runtime subsystem set, and the pack index queries
	  `PackStore` then returns to the menu, so it gains no state of its own; `MODE_OF` keeps accepting the
	  label and routes it to a scene with the current MODE unchanged. Wiring the screen itself is
	  WP-13/WP-16 work, nothing was coded for it here. Deleting the `Menu` instance is
	  what produced a grey window (nothing drawable in the main scene), so `tests/ui/test_menu.gd` pins
	  it. Vocabulary helpers stay: `MODE_OF`, `set_mode()`, `enter_quit_mode()`.
- [x] `tests/sim/test_boot.gd` — 4 tests (`extends McpTestSuite`, suite name `boot`) + runner `tools/run_tests.gd`
	  / `tools/run_tests.tscn`; CI line is
	  `Godot_v4.8 --headless --path <project> --quit res://tools/run_tests.tscn` (exit 0 = green)
- [x] `tests/ui/test_menu.gd` — 5 tests (suite `menu`): the `Menu` instance exists in `src/main.tscn`, every
	  route word maps into `MODE_OF`, an unknown label and an unassigned target both land on the status
	  line, an assigned target emits `mode_selected` untouched. `tools/run_tests.gd` now builds one
	  `McpTestRunner` per suite — a shared runner recounted the first suite in every later report, which
	  is why the printed total used to read 402; the honest total was **12 suites / 84 tests** at WP-4, then
now **13 suites / 89 tests** with the WP-5 `push` suite, and **16 suites / 99 tests** with the three
	   WP-6 suites (`door_alignment`, `giveup_gesture`, `reset_purity`).
- [x] Acceptance: `Godot_v4.8 --headless --path D:/Godot/shroom --quit` → exit 0, no script errors.
- ⚠ Editor-side `test_run` still reports `sim/test_boot.gd` "cannot instantiate" (stale GDScript cache in the
	  open editor, plugin issue #882); the same file loads and runs clean in a fresh headless process, so
	  treat the headless runner as authoritative until the editor is restarted.
- Freeze: none (shape only).

**WP-1 Sim clock** (clock + tests done; the two `View` items wait on the View node)
- [x] `src/sim/sim.gd` (`class_name Sim`): `const LOGIC_STEP := 70`, integer `_accumulator`,
	  `feed(elapsed_ms) -> int` returning steps taken; `remainder_ms()` exposes the leftover for tests.
	  `_process` reads `Time.get_ticks_msec()` (**not** `Engine.get_ticks_msec()` — moved to `Time` in 4.5+)
	  and deliberately ignores `_delta`.
- [x] `tick_advanced(tick)` / `frame_interpol(alpha)` emitted; `last_two_ticks()` hands the View its prev/curr
	  pair. ⚠ `View` still exists only as the §14.1 tree entry — "reads `alpha` only" is verified in the
	  view milestone, which has no WP slot yet (WP-3 is the file format, not the view layer).
- [ ] speed setting plumbed as a `View` scale factor, clock untouched — blocked on the View node (view milestone,
	  no WP slot yet); nothing in `sim.gd` references speed, so the freeze is already structurally enforced.
- [x] `tests/sim/test_clock.gd` (suite `clock`, 9 tests): 15/30/144 Hz jittered budgets summing to the same
	  7000 ms all land on `tick == 100` with identical remainders; `alpha ∈ [0,1)` after every feed;
	  negative/zero feeds never rewind. Headless: `run_tests` → 13 passed, exit 0.
- Freeze: **tick count is canonical at every speed setting** (§22) — locked by
	  `test_clock_tick_count_is_feed_rate_invariant` before any stream is stored.

**WP-2 Logic state** — ✅ on disk, headless `run_tests` → **70 passed, exit 0**
- [x] `src/logic/logic.gd` (`class_name Logic extends Node`) structs exactly per §14.3: inner `Hero`
	  (`subtile`, `dir`, `has_key`, `inventory`, `state`), `Crate` (`subtile`, `kind`, `pushed_by` — no
	  `push_history`), `Enemy` (`subtile`, `pattern`, `tick`, `phase`, `period`, `recharge`), plus
	  `terrain: PackedInt32Array` of `W*H` and `room_id`/`theme_id`. `src/logic/enums.gd` (`SimEnums.DIR`,
	  `SimEnums.HERO_STATE`) is a separate `RefCounted` so the enums, tables and structs cannot form a
	  dependency cycle.
- [x] `src/logic/occupancy.gd` 2×2 footprint tests, `0 .. 2W-2` clamp: `setup()` doubles the field (9×9 →
	  18×18), `max_top_left()` = `(16,16)`, `in_top_left_range()`, `footprint()` returns the four sub-tiles,
	  `clamp_top_left()` for the editor (the parser errors instead). The backing `PackedInt32Array` arrived in WP-4 —
	  it is `Occupancy.cells` (one int per sub-tile, 0 = free), cleared and re-marked by
	  `HeroMotion.sync_occupancy()` every tick rather than patched.
- [x] `src/logic/kind_table.gd` skeleton: id, glyph, params, `status ∈ {live, future}` — 10 terrain glyphs
	  (`f s > c` = future) and 12 entity kinds (`frost shot egg warp` = future) plus the 4 crate sub-kinds,
	  with `terrain_status()`/`entity_status()`/`entity_params()` as the single read surface (§7.2's one table).
- [x] `state_digest()` / `state_hash()` plus the `serialized_size() <= 64` assert: FNV-1a over
      `pack_state()` folded to 16 bits, and `sha256_text()` over the same bytes. The §13 sample room packs to
      **17 bytes** (hero pos/dir/state + count + 2 sorted crate positions + kind mask + inventory mask + enemy
      count and per-enemy pos/phase/period/recharge). ⚠ Enemy `tick` is deliberately **not** packed — it is
      derived from `Sim.tick`, so the digest stays a function of authored state. 4.8 has neither
      `PackedByteArray.to_hex()` nor `String.to_sha256()`; `_hex()` is hand-rolled and the real method is
      `String.sha256_text()`.
- [x] `test_state_roundtrip` (23 tests, suite `state_roundtrip`), `test_footprint_range` (15, suite
      `footprint_range`), `test_kind_table_unique` (19, suite `kind_table_unique`) — all green under
      `tools/run_tests.tscn`; `unpack_state()` re-packs byte-identically, and inventory round-trips as a
      mask only (names are synthetic), so tests compare masks, not strings.
- Freeze: **the `state_digest` algorithm** — pinned by `test_digest_is_stable_and_position_sensitive` and
      `test_crate_order_in_state_does_not_change_digest`; a change orphans every accepted record (§16.4).

**WP-3 File format** — ✅ on disk, headless `run_tests` → **219 passed, exit 0**
- [x] `src/io/room_parser.gd` (`class_name RoomParser extends RefCounted`, no node): header lines
       (`@ room NNN`, `name/size/theme/author/guid/version/dlc/mode/dialog`), the `grid:` block, entity
       lines `kind x,y params…` and the `proof:` block, per §13. There is no separate Room-struct file
       (the L85 layout has none): the parsed room is the inner `class Room` of the parser — `source_lines`
       (every line above `proof:`, trailing-trimmed, in file order), `proof_lines`/`proof` dict,
       `grid_rows`, `entities: Array[Dictionary]` (`kind/x/y/params/line`, params kept as **authored text**),
       `errors`/`warnings` as inner `Problem {line, severity, code, text}`. The writer and validator take
       `RoomParser.Room` as a type annotation — that path compiles on 4.8, so it stays.
- [x] `src/io/room_hash.gd` per §14.7 and `src/io/room_writer.gd` byte-stable: the hash is
	   SHA-256 over the room's own lines **including comments**, `proof:` and everything after it excluded
	   (`hash_line()` returns the exact `sha256:<hex>` text a file writes); the writer replays
	   `source_lines` verbatim and regenerates only the `proof:` block in `PROOF_KEYS` order (unknown proof
	   keys are kept, sorted). Both laws hold: `parse(write(parse(x))) == parse(x)` in hash terms and
	   `write(parse(write(x))) == write(x)` byte for byte. The writer never mints a hash — §14.7 says an edit
	   *drops* the proof, so `tools/prove_all.gd` (WP-9/12) owns `hash:`.
- [x] unknown glyphs `f s > c` parse with a `status=future` **warning** (§23 item 11): codes
	   `glyph.status_future` / `kind.status_future`, deduped per glyph across a whole field. A glyph outside
	   the table is an error (`room.unknown_glyph`), as is an unknown body (`room.unknown_kind`).
- [x] `mode:` is refused: `mode: coop` → `room.mode_reserved` (§20 ships it only as an experimental
	   `unproven` pack, so nothing may load it yet); any other value → `room.unknown_key`. Other codes
	   settled here: `room.grid_row_width`, `room.grid_row_count`, `room.version_absent`,
	   `room.footprint_out_of_range`, `room.unknown_param`, `room.duplicate_param`, `room.entity_no_coords`,
	   `room.bad_dir`, `room.bad_int`, `room.bad_crate_kind`, `room.duplicate_body`, `room.dialog_long`,
	   `room.size_before_grid`, `room.size_form`, `room.room_header`. Missing hero/door and a missing `proof:`
	   are **not** parser errors — the WP-12 validator decides ship-vs-edit (§14.7).
- [x] 12 goldens (`test_parser_goldens`, suite `parser_goldens`, 39 passed) + `test_room_hash_sensitivity`
	   (51) + `test_writer_stable` (59): G1 = the §L.4 canonical room clean, G2 = a comment-only edit that
	   stays semantically identical **but moves the hash**, G3/G4 = the `door 16,6` boundary and the past-the-
	   field error, G5 = no `proof:` (legal to edit), G6 = future glyphs warn, G7 = `x` errors, G8 = unknown
	   kind/param, G9/G10 = `coop`/`duel`, G11 = absent `version:`, G12 = torn grid (width **and** count).
- Freeze: **hash normalisation rules** — exactly two normalisations, newline style → LF and trailing
	   whitespace trimmed; leading indent, blank lines, comment text and entity order are all hashed, pinned
	   by `test_trailing_whitespace_does_not_move_the_hash` / `test_crlf_and_final_newline_style_do_not_move_the_hash`
	   vs `test_comment_only_edit_moves_the_hash` / `test_leading_indent_does_move_the_hash` (§14.7 tail).
	   Two decisions that the freeze now carries: (1) a line is a **grid row**, not a comment, whenever the
	   block still needs rows and the line does not open with `# ` — so a wall row `#########` and a typo'd
       wall row `#x#` are both rows (the old leading-`#` → comment rule silently swallowed them); (2) **`version:`
       is mandatory at parse time** (`room.version_absent`), matching DESIGN L1022 "absent `version:` is an
       error" — the §L.4 sample omitted it and has been amended. ⚠ The `View` node still has no WP slot, so
       nothing here is view-facing.

**WP-4 Movement** — ✅ on disk, headless `run_tests` → **402 passed, exit 0** (three new suites in
        `tests/logic/`: `motion_legal_only` 39, `corner_blend` 22, `chaining` 16 (runner counts per assertion).
- [x] legal-step test: 2×2 free, orthogonal only, one subtile per step (§4.1) — `Occupancy.blocker_at()` +
        `Logic.tile_at()` answer "why" as `HeroMotion.BLOCK.{FRAME,WALL,LIQUID,CRATE,BODY}`; with no push rule
        yet, a crate-footprint step is a `BLOCKED` bump.
- [x] state machine transitions `WALKING|PUSHING|BLOCKED|DEAD|IDLE` (§4.2) — `SimEnums.HERO_STATE` on
        `logic.hero.state`; `PUSHING` is declared but unreachable until WP-5, `DEAD` short-circuits `tick()`.
- [x] held-key chaining with no dead frames; corner blend with zero pause (§4.3, §4.4) — a queued turn is
        consumed *during* the current step: up→right costs 2 ticks, `distance(prev_end, next_start) == 0`, no
        zero-velocity sample, and the arc chord (0.765 subtiles) is the biggest per-step jump.
- [x] feel constants from §3.4 applied; all four parity classes reachable (§4.1) — `STEP_MS 70 == Sim.LOGIC_STEP`
        (one tick == one subtile step), `TILE_MS 140`, `FLASH_MS 350`, `DEATH_MS 450`; a 4-step walk visits
        aligned / half-x / half-y / quarter.
- [x] `test_motion_legal_only`, `test_corner_blend`, `test_chaining` — files match the names above.
- Freeze: **input-lead vs render-lead** (§23 item 5) — **settled: input-lead**. `hero.subtile` moves at step
        start and only the sprite trails (`render_pos(sub_t)`); hazard/enemy tests read logic footprints, so ~0.07
        s the player has "already moved" in the rules while looking mid-step; the death animation anchors to the
        render position. Locked before WP-9 accepts any record.
- ⚠ Chained turns (a new turn queued while still mid-arc) finish the incoming arc, then pivot sharply at the
        lattice point instead of filleting that next corner: continuous and zero-pause, but one hard corner per
        chain. Flagged for the view milestone (no WP slot yet) in case it reads wrong on screen.

**WP-5 Push**
- [x] contact push at full alignment; half-overlap → `BLOCKED` bump (§5.1) — `PUSH_CONTACT := 2`, band
        from the top-lefts: 0 pushes, 1 bumps, 2 never overlaps so the shoulder pass stays legal from §4.1
        with no special case.
- [x] one crate at a time, no trains (§5.2) — a crate's destination is scanned against every other crate
		and enemy footprint directly; all crates share occupancy id 2, so the grid cannot exclude the pushing
		crate itself and the direct scan is load-bearing, not a convenience.
- [x] crate-on-`i` glide to rest; stops where any part leaves `i` (§5.3) — momentum rides in the packed
		`pushed_by` field (DIR while sliding, -1 at rest), so `pack_state()` stays byte-identical to §14.3.
- [x] liquid rule: push into `~`/`v` is `BLOCKED`; water never destroys a crate (§5.2, §7.1) — the terrain
		test is on the crate's 4 destination sub-tiles; kind and body survive the refusal.
- [x] goldens `test_push_contact`, `test_bump_half_overlap`, `test_ice_rest`, `test_water_blocks_crate` —
        one file `tests/logic/test_push.gd`, suite `push`, 5 test functions (+`test_two_crates_do_not_train`).
- Freeze: **hero footing on ice** (§23 item 9) — **settled: option (b), one rule**. An ice footing may
        initiate a push; no footing condition enters the contact test, so the rule stays "touch + align + press"
        for every tile. (a) would add a per-tile exception and (c) would couple this freeze to a §8 power-up
        that does not exist until WP-8; both would change recorded streams (§16.4). Locked before WP-9.

**WP-6 Goal and reset**
- [x] key collect, door exact-alignment open, `ROOM_COMPLETE` signal (§6) — `Logic.add_key`/`add_door`
        hold the authored pair (one each, enforced at parse time by `room.duplicate_body`); the key is taken
        on **any footprint overlap** (`absi(dx) < 2 and absi(dy) < 2`), the door on **exact coincidence only**.
        Blocking the door on overlap was tried and is impossible: the hero advances one sub-tile at a time,
        so every approach target already overlaps the doorway. A graze is ordinary floor and never completes
		the room; the coincident cell is `BLOCK.DOOR` while locked and the room's end once `hero.has_key`.
		`logic.complete_room()` emits `{id, moves_used, time_ms}` once — `room_complete_now` guards it, because
		the hero keeps stepping inside the doorway and a second card would double-advance the pack.
		`time_ms = tick_count * Sim.LOGIC_STEP`; neither key nor door position is packed, so `pack_state()`
		keeps its §14.3 byte layout and every accepted record (16.1) and ghost (16.3) stays valid.
- [x] attempt counter ("Uh-oh"), give-up gesture: dismiss key held 1 s, direction input allowed (§9) —
		`GiveUpGesture` accumulates real elapsed ms (`GIVEUP_MS := 1000`, same authority as Sim) and arms at
		the boundary; a tap can never fire it, and it stays armed until the room runner resets so one hold
		cannot trigger two resets. Direction input does not block it because the two live in different state:
		hero input is HeroMotion's queue, the gesture is its own clock — no shared variable to starve.
        `RoomFactory.attempts` is the counter, and `offer_reveal()` is true at 3 — offered, never forced (§9).
- [x] reset by constructing a fresh `Logic` from the same file — no mutation, no undo store (§5.4) —
        `RoomFactory.build(room)` re-paints terrain from the `grid:` rows and re-places every body, so `reset()`
        returns a byte-identical `pack_state()` to a first load while the old Logic keeps its dirt. The attempt
        counter lives on the factory, not the room: "nothing outside the room resets" is that separation.
- [x] `test_reset_purity` (2), `test_giveup_gesture` (3), `test_door_alignment` (5) — three new suites; the
        door suite also pins that a crate may never be parked in the doorway, which closes the WP-5 deferral
        that sat as a comment atop `_destination_free`.
- Freeze: **reset restores authored `phase` and clears `frost` painting** (§9) — a change breaks replays.
        Verified live: after dirt, `b.enemies[0].phase == 0` with `period == 14` kept, and `b.tile_at(2, 3)
        == "."` where the old Logic still holds the painted `i`, because `i` written by `frost` is simulation
        state, not terrain data (§13). Any reset that instead rolled the old Logic back would fork recorded
        streams (§16.2), so this shape is locked before WP-9.

**WP-7 Enemies**
- [x] `kind_table` rows with §7.4 cadences: **patrol 2 ticks** (the §7.4 "8" is 8 NES frames =
  133 ms, which is 2 Logic ticks at 70 ms — see H.1), bee 7, spider 6 + hold 20, lobber N=16,
  chompah fire 28 / projectile 2 sub-tiles per tick / recharge 14, `frost`, `water_row` with a
  `lethal` flag standing in for `lava_row` (§11.3 rule 3). Verified: `CADENCE` in `kind_table.gd` carries
  all twelve kind cadences and is the only place they appear — no cadence literal anywhere under
  `src/logic`; `RoomFactory._cadence_of` reads an authored `speed`/`n`/`period` override first, then
  `KindTable.cadence(kind).ticks`, so a room can tighten a lane (the dodge suite authors `period=6`)
  without Logic guessing.
- [x] motion evaluated **after** the hero's queued step of the same tick (§4.5, §7.4 ordering) —
  `HeroMotion.tick()` calls `enemy_rule.advance()` after `_step_hero()` and before the doorway
  check. Verified by `test_nothing_moves_before_the_hero_steps` (four idle ticks: `tick_count == 4`
  but the body has not moved, because `hero_ever_moved` gates the whole pass) and by the same-tick
  contact test, where an aligned doorway on the killing tick cannot complete the room.
- [x] authored declaration order respected; a blocked body waits and **keeps phase** (§7.4) —
  `advance()` walks `logic.enemies` in declaration order and `_entry_ok` reads live positions, so the
  earlier body is already moved when the later one is tested. `test_declaration_order_is_observable_behaviour`
  gets different follower traces (`"2,3,4,5,"` vs `"3,4,5,6,"`) from the same room with only the
  declaration order swapped (14.7). `test_a_blocked_body_keeps_its_phase` repaints the blocking wall
  away and the body resumes on the *next global* cadence tick (tick 10, `x == 5`), never one interval
  after the block cleared.
- [x] contact intersection including straddle; no place-swap; enemies never enter crate/door/wall/water —
  `_contact()` is hero-footprint ∩ body footprint after every participant moved; a hazard's swept pair
  (`cell_a`/`cell_b`) reads a straddle as hitting nothing, and the refusal-by-mark makes a place-swap
  unrepresentable rather than tested. `test_bodies_never_enter_liquid_crates_or_the_doorway` stops a
  patrol at `(4,4)` against `~`, `(3,4)` against a crate (crate unmoved) and `(14,4)` against the
  doorway at `(16,4)`.
- [x] projectile as a 1×1 hazard token with its own path; telegraph is a `View`-only 2-tick lane flash —
  `Logic.Hazard` is marked in the same `sync_occupancy()` pass as crates (id 2) and enemies (id 3), with
  `mark_cell` because it is 1×1, so the hero reads it as `BLOCK.BODY` and never `BLOCK.CRATE`
  (`m.push_rule.last_pushed == -1`, `crates.size()` unchanged: A4, one collision path). `lane_unsafe_ticks`
  is a `View` helper that reads `recharge - (tick - last_shot_tick)` and is never called from Logic.
- [x] `status = future` rows for `snakey skull alma rocky medusa don_medusa moby` (§7.3, §23 item 11) —
  the parser warns and the factory places nothing (`test_kind_table_unique` asserts all seven FUTURE
  alongside `shot/egg/warp`); their cadences are already frozen in `CADENCE` for M5/M6.
- [x] `test_enemy_phase_determinism` (4), `test_declaration_order` (3), `test_recharge_dodge_room` (3),
  `test_projectile_not_pushable` (3) — 13 new tests; **20 suites / 112 tests / 0 failures, exit 0**
  headless. Acceptance met: the authored `period=6, recharge=4` twitch room is beatable by the test
  player (waiting north of the lane, crossing at ticks 9–11, then reaching the doorway completes the
  room exactly once), and two rooms with different `moves_used` (9 vs 1) put both patrols at the same
  sub-tile, so display fps and the move counter cannot drift the bodies.
- [x] **Creation contract** (added after that count: the door can only be placed in the north wall, and
   bodies/authored points only on the main grid, so sub-tile accuracy is never needed to *make* a room) —
   `src/logic/placement.gd` (`class_name Placement`) is the only place these rules are written:
   `on_main_grid` (both sub-tile coords even), `must_be_on_main_grid` (the hero alone is exempt, §4.1's
   half-tile spawn), `door_is_in_north_wall` (`y == 0`, even lattice, `dir` = N or absent),
   `pair_is_on_main_grid` (a patrol/lobber `a`/`b`), `loop_is_on_main_grid` (a bee loop, `;`-separated
   waypoints), `amount_is_whole_tiles` (a spider `depth`, counted in sub-tiles).
- [x] `RoomParser.authoring` applies them at parse time, **default false**: the load path must not judge a
   room written before the rule existed, which keeps the WP-3 goldens (`door 16,6 dir=W`) playable and the
   room hash untouched (§14.3). Authoring mode emits four codes only — `room.door_not_north`,
   `room.entity_off_grid`, `room.geometry_off_grid`, `room.depth_not_whole_tiles` — kept distinct from the
   grammar codes so the validator can tell them apart (§15). The fine sub-tile grid of §14.2 for *movement*
   is untouched: this rule is about creation, not play.
- [x] `tests/logic/test_placement_rules.gd` — suite `placement_rules`, 10 tests (the helpers; north-wall door
   clean; half-tile body refused; hero exempt; off-north door refused; off-grid `a`/`b` and loop waypoint
   refused; odd `depth` refused; plus one explicit "an old file still loads" case). **21 suites / 122 tests /
   0 failures, exit 0** headless.
- [ ] **Carried to the next session:** no production code sets `authoring = true` yet — WP-12's validator and
   WP-13's save path are the two callers that must turn it on, so today the gate is reachable from tests only.
- Freeze: **every §7.4 cadence constant** — a later emulator measurement is a `solver:` bump that re-proves
  affected rooms and orphans their records (§23 item 10). Frozen live in `KindTable.CADENCE`; the gate
  arithmetic itself is `(tick_count - armed_at_tick + phase) % max(period, 1) == 0`, with `armed_at_tick`
  stamped from the room clock the first tick the body becomes armed, and `last_shot_tick` stamped the same
  way — no body carries a private clock (A10).

**WP-8 Power-ups**
- [ ] collect ≠ use; 3-slot inventory, 4th pickup refused; `U`/`1`/`2`/`3` + use press (§8)
- [ ] live effects: `temp_key`, `shot`, `bridge` (`bridge_burn_ticks` 43 on `v`, 0 on `~`), `hammer`,
  `summon`, `skunk_bomb`, `pogo`, `skate`, `teleport_pair`, `spare_key`
- [ ] everything room-scoped: uses and inventory cleared on death and on give-up (§8, §9)
- [ ] `status=future` rows: `arrow_turn`, `sledge`, `egg_shot` with `SHOTS_PER_PICKUP = 2` (§8.4, §7.4)
- [ ] per-effect goldens: one room where it is the only solution, one where the room is beatable without it
- Freeze: **shot semantics stay forked** — our `shot` destroys the first crate in lane, the canon-faithful
  `egg_shot` egg-ifies an enemy; neither is auto-upgraded into the other (§8.4 divergences).

**WP-9 Recorder**
- [ ] per-tick input snapshot (4 bits, held flag, `use_*`) — inputs only, never positions (§16.1)
- [ ] stream writer/parser byte-exact against the H.3 grammar, with `w n`, `g n`, `@ N complete`
- [ ] replay drives `Logic` with zero player input, digest compared per tick (§14.6, §16.3)
- [ ] desync report: tick, expected/actual digest, offending event
- [ ] ghost as a `View` layer over replayed state, not a baked path (§16.3)
- [ ] `test_stream_roundtrip`, `test_desync_localised`, `test_stream_size`
- Freeze: **the stream text format and tick sampling** — every proof `solution:` and every record is this
  file (§14.7, §16.4).

**WP-10 Pass 1**
- [ ] hazard-ignoring BFS over `(hero, sorted crates, inventory_mask)`; `i` crates expanded only to
  rest positions (§14.5)
- [ ] verdict wired to validator rule 8 (`pass1_unsolvable`, §15)
- [ ] `test_reach_rejects`, `test_reach_allows_timing_only`
- Freeze: none — reachability verdicts do not enter proofs.

**WP-11 Pass 2 + proof**
- [ ] state key = pass-1 key + `tick mod L`, `L = lcm(periods) ≤ 240`, asserted from authored params
  only (§14.5, §7.2 banned keys)
- [ ] move generation reuses the player's move set plus optional power-up branches
- [ ] `PASS2_STATE_CAP` enforced as a memory bound, never a deadline (Pillar 1)
- [ ] outputs `min_moves` (direction presses, §10 rule 2), `min_ticks`, `twitch` label (§10.1)
- [ ] `proof.gd` writes the `proof:` block and **verifies by replaying** the stored stream (§14.7)
- [ ] `SOLVER_VERSION` constant, bumped on any behaviour-table or timing change
- [ ] `test_proof_replays`, `test_stale_proof_dropped`, `test_solver_version_bump_invalidates`
- Freeze: **`SOLVER_VERSION` plus the cap and `L` ceilings** — a bump invalidates every proof and record
  at once (§14.7, §16.4).

**WP-12 Validator**
- [ ] `RULES` array with the 19 ids from H.7, each with severity, message and section cite
- [ ] errors block import and `Ctrl+S`; warnings dismissible per room (§15 tail)
- [ ] `experimental:` pack header downgrades the proof rows to warnings (§14.7)
- [ ] `test_validator_rows` covering all 19 verdicts; rule 19 emits no mid-room state checks
- Freeze: **severities** — promoting a warning to an error breaks already-imported community packs (§15).

**WP-13 Editor**
- [ ] subtile editor over `RoomHost`, not `TileMapEditor`; `TileMap` for static render only (§14.4)
- [ ] two palette rows (terrain tiles / bodies at subtiles, snap-to-tile toggle); enemy row for spawn +
  direction + `phase` 0–15 + typed `period`/`recharge` (§12.1)
- [ ] `Space` playtest in place on the same clock; `R` replays your own attempt as a ghost (§12.1)
- [ ] live validation panel wired to WP-12; size buttons recompute `K` immediately (§12.1, H.6)
- [ ] any line edit **drops** `proof:`; Ctrl+S re-solves and rewrites the block (§14.7, §12.2)
- [ ] export refuses missing/stale proofs and names the rooms (§12.3, Pillar 1)
- [ ] `test_author_session_under_2min`, `test_ctrl_s_refused_unproven`
- Freeze: **proof-dropping on any edit** — never softened into a flag (§14.7 rule 1).

**WP-14 View and assets**
- [ ] tile survey against the real Kenney *Cute Fantasy* pack filling the H.5 manifest, **first** (§23
  item 1)
- [ ] terrain `TileMapLayer` at 16 px, entities `Sprite2D` at subtiles, prop layer non-collidable (§11.1
  rule 5)
- [ ] neighbour-driven shore selection at draw time — reference `sample-tiles-grass.html`
- [ ] interpolation between two logic states: the glide and corner blend live here (§4.4, §14.2)
- [ ] nine theme bundles loadable from `user_data://themes/`, art-only, §19.3 overrides (§11.3)
- [ ] audio cues: refuse thud, lean at contact, 3-second silent title demo (§11.2, §23 item 2)
- [ ] `test_theme_invariance`, `test_tile_budget` (≤ 24 distinct), `test_floor_seam_safety`
- Freeze: none in logic; enforced instead by WP-15's settings test — no `View` change may alter ticks.

**WP-15 HUD, settings, dialog, localisation**
- [ ] HUD: attempt counter, inventory slots, "Uh-oh" (§6, §9)
- [ ] rebindable d-pad + WASD with identical single-step semantics (§22)
- [ ] speed setting (clock only), `reduced_flash`, `telegraph=off`, colour-blind silhouettes (§22)
- [ ] ≤1 dialog line on tutorial entry, instant dismiss key, string ids (§17 rule 1, §18, §19.1)
- [ ] font metrics and theme/art overrides (§19.2, §19.3)
- [ ] `test_settings_do_not_change_stream`
- Freeze: **dialog dismissal never writes `w n`** (only a pause does, §16.1) — otherwise settings re-time
  streams.

**WP-16 Content pipeline**
- [ ] `meadow` worlds 1–5 authored to the §10 ramp with the §10.1 dial ladder per world
- [ ] `tutorials` pack T-01…T-10c matching the §17 table including its min-moves column
- [ ] nine `theme:` ids assigned per room (§11.3)
- [ ] `prove_all.gd` in CI: every shipped room re-proved with a fresh `hash:` + `solver:` (§14.7)
- [ ] pack browser + import box; imported packs read-only under `user_data://packs/` (§14.3, §12.3)
- [ ] `port_lolo.gd`: canon room → §13 file, recording the canon enemy id per line (§7.3, §7.4)
- [ ] asynchronous competition through streams only (§16, §20)
- Freeze: **the world-by-world dial table** (`R` per world, §10.1) — changing it re-labels `twitch` rooms
  and orphans their records (§23 item 4).

**WP-17 CI harness**
- [ ] headless runner; one test file per package gate named in H.4
- [ ] static greps as tests: no `delta` or float in `logic/`, no literal timing numbers outside
  `kind_table.gd`, no behaviour switch outside `kinds/`, no `K < 2` path, no `halfTile`/`half_tile`
  identifiers (§3.1, §11.1, §7.2)
- [ ] golden streams + digest traces; two-machine determinism check (§16.4, §21 M4)
- [ ] `prove_all.gd`, `test_theme_invariance`, `test_reset_purity` wired into one job
- Freeze: **the static-check list itself** — these greps are how §7.2's "one code path per kind" rule
  survives review.

**Handoff — paused 2026-12-29, end of WP-7 (pick this up next)**
- Green and on disk: WP-0 … WP-7 plus the WP-7 **creation contract** above. Headless gate is
  `& "D:\Godot\Godot 4.8\Godot_v4.8-stable_win64_console.exe" --headless --path D:\Godot\shroom --quit-after 200 res://tools/run_tests.tscn`
  → **21 suites / 122 tests / 0 failures, exit 0**. The binary is under a versioned folder, not
  `D:\Godot\*.exe`; there is no Godot at the root.
- Next package in §B/§D order: **WP-8 Power-ups** (§8: collect ≠ use, 3-slot inventory, live effects),
  then WP-9 recorder — WP-9 must not start before the recorder round-trips, and WP-11 not before WP-9 passes.
- Two loose ends to close while working, not open items in G: (1) `RoomParser.authoring` still has no
  production caller — WP-12/WP-13 set it when they write a room; (2) `docs/DECISIONS.md` and
  `docs/CHANGELOG-IMPL.md`, named in §C, do not exist yet, so every freeze decision so far lives only in the
  J blocks above — create them the first time you settle a freeze.
- ⚠ No version control: `git status` in `D:\Godot\shroom` reports *not a repository* (`.gitignore` and
  `.gitattributes` are present but never initialised). The working tree is the only copy of this work, so
  `git init` + one commit per package is the first thing to do on the way back if you want history to survive.
- ⚠ Known rough edge carried from WP-4: a chained turn pivots hard at the lattice point instead of filleting
  the next corner (see the WP-4 log). Continuous and zero-pause, but decide before WP-14 puts it on screen.

---

## K. Worklog (what has been done to this file)

| Round | Change | Evidence |
|---|---|---|
| 1 | Created PLAN.md: ground rules, dependency map, repo layout, WP-0…WP-17, milestone gates, traceability map, open items, session plan | first draft, 371 lines |
| 2 | Validator counts corrected to 19 rules (12 error / 5 warning / 2 info) in WP-12 and the M3 gate | counted against §15 table: 12 + 5 + 2 = 19 |
| 3 | Added annexes H.1 constants, H.2 state encoding, H.3 stream grammar, H.4 test inventory, H.5 asset manifest | `### H.*` headings present |
| 4 | Added H.6 zoom/palette (with `project.godot` fixed to match §3.3), H.7 the 19 validator rule ids, H.8 asset budget, H.9 sequencing rules | §3.3 and §11.1 re-read and quoted |
| 5 | Fixed stale `§23 item 3` port-tool references → §12.3 / §7.3 (in `DESIGN.md` too); replaced the non-existent "§23 item 12" with §14.5; corrected `§20` coop wording and the theme list to the nine §11.3 ids; added `lava_row` = `water_row` + lethal flag | all 353 `§` refs in PLAN.md resolve against DESIGN.md headings; unresolved = 0 |
| 6 | Added J: per-package commit checklists and freeze steps for all 18 packages | 18 blocks, each ending in `Freeze:` |
| 7 | Layout tree completed with the files the plan names (`view/zoom.gd`, `ui/records.gd`, `ui/i11n.gd`, `docs/DECISIONS.md`, `docs/CHANGELOG-IMPL.md`); added H.10 harness commands, static greps, `user_data://` runtime layout | 828-line PLAN.md; 18 D-blocks + 18 J-blocks; 0 unresolved refs |
| 8 | Added Appendix L: Godot 4.8 scene trees for the character view, one enemy view (with projectile pool + telegraph layer), the room host, and the matching `§13` room text file, with a field→node mapping table | `### L.1–L.4` headings; appendix grid has exactly 9 rows of 9 glyphs; entity top-lefts inside `0 .. 2W-2 = 16` |
| 9 | Recorded the WP-7 creation contract (`src/logic/placement.gd` + `RoomParser.authoring`, 4 new parser codes) and added a Handoff block at the end of J | 21 suites / 122 tests / 0 failures headless; `authoring` has no production caller yet; repo is not a git repository |

---

## Appendix L — Scene trees (Godot 4.8, GDScript only)

These are the `view/` and host trees WP-0/WP-14/WP-16 own. They follow four Godot practices that the
design already forces, so the trees and §14.2/§7.2 stay in agreement:

1. **`Node` for stateless owners, `Node2D` for anything with a transform.** `Sim` and `Logic` are plain
   `Node`s — they hold no transform, so Godot cannot give them one by accident, and `logic/` never calls
   `get_node` (§C rule).
2. **No physics nodes anywhere.** No `PhysicsBody2D`, no `Area2D`, no `CollisionShape2D` in these trees:
   legality lives in `logic/occupancy.gd` (§4.1). Contact reactions are logic events the view plays back.
3. **`.tscn` per kind is one file plus a data resource.** Kind-specific art is a `KindViewResource`
   (`SpriteFrames`, palette row, telegraph settings) so `enemy_view.tscn` never branches on kind — the
   behaviour branch stays in `kind_table.gd` alone (§7.2).
4. **Pooled children, not runtime `instantiate()` in the tick loop.** Bodies are pre-built and toggled
   with `visible`/`reset()`; a 19×19 room has a bounded body count, so allocation in a 70 ms loop is
   avoidable churn.

Clock note: `Sim` reads `Engine.get_ticks_msec()` (an integer millisecond counter) and keeps the step
remainder as an `int` — that is how §14.2's "integer ms, `delta` is read by `View` only" is satisfied
without a float `delta` anywhere in the sim.

### L.1 `assets/scenes/view/hero_view.tscn` — the character

```
HeroView (Node2D)                     # class_name HeroView; group "view"; group "hero"
├─ BodyPivot (Node2D)                 # pivot only: lean/wobble animate this, never HeroView.position
│  ├─ HeroSprite (AnimatedSprite2D)   # frames = assets/frames/hero_grass.tres (SpriteFrames)
│  │    play("idle_n") / play("walk_n"); flip_x for l/r; no per-frame texture swap
│  └─ ShadowBlob (Sprite2D)           # 16 px, z_index -1, offset y = +BODY px; art-only
├─ KeyCarry (Node2D)                   # hidden until hero.has_key
│  └─ KeyIcon (Sprite2D)               # reparented never; position set from HeroView only
├─ PowerStack (Node2D)                 # up to 3 pre-built slots; unused slots visible=false
│  ├─ Slot0 (Sprite2D)
│  ├─ Slot1 (Sprite2D)
│  └─ Slot2 (Sprite2D)
├─ FlashOverlay (Node2D)              # "Uh-oh" / death tell; SpriteMaterial colour modulate, not
│  └─ FlashSprite (Sprite2D)          # shared-texture safe: modulate per node, never on the Texture
└─ AudioCue (AudioStreamPlayer)       # refuse thud / lean; volume_db shared from View, never set per
```

The root's `position` is written **once per frame** by `View`, interpolated between the previous and current
logic state (`hero.subtile` packed ints from §14.3) — the glide and the corner blend are properties of this
assignment, not tweens (§4.4, §14.2). `HeroView` exposes `func render(prev: HeroState, curr: HeroState, alpha:
float) -> void`; it reads nothing else, so `View` owns all node access.
`texture_filter = TEXTURE_FILTER_NEAREST` is set once on `HeroView` and inherited, so no child scales blurrily.

### L.2 `assets/scenes/view/enemy_view.tscn` — one enemy (shown for `chompah`)

```
EnemyView (Node2D)                    # class_name EnemyView; group "view"; one per authored enemy line
├─ kind: KindViewResource              # @export; id="chompah"; frames, telegraph, lane sprite
├─ DirectionPivot (Node2D)            # rotates this node for N/S/E/W; never HeroSprite's transform
│  ├─ BodySprite (AnimatedSprite2D)   # assets/frames/chompah_grass.tres; play("idle"), play("open")
│  └─ TelegraphMouth (Sprite2D)       # 2-tick telegraph; visible=false when telegraph=off (§22)
├─ LaneHint (Node2D)                  # the fire lane, drawn as a 1-subtile-wide TileMapLayer strip
│  └─ LaneLayer (TileMapLayer)        # 16 px tiles from the theme tileset; z_index below bodies
├─ ProjectilePool (Node2D)            # pre-built; MAX_PROJECTILES per §7.4 chompah cadence
│  ├─ Projectile0 (Node2D)            # Sprite2D child; 1 subtile, z_index above bodies, never pushable
│  └─ Projectile1 (Node2D)            # View places these from enemy projectile state each frame
├─ ScareFlash (Sprite2D)              # Pillar 3 scare cue, art-only, no logic effect
└─ AudioCue (AudioStreamPlayer)       # fire chomp; volume_db from View
```

Same tree for the other kinds; only `kind.tres` differs. Consequences worth pinning: `Snakey` and `Skull`
need `DirectionPivot` + a second `SpriteFrames` animation only; `Bee` uses `LaneHint` for its patrol lane
because hover/wander is a lane; `Spider` adds `WebDrop` (`Node2D` + `Sprite2D`) as an *authored-lane* node,
never a runtime drop, so the "drop position is not random" guarantee (§7.1, §7.4) holds by construction
rather than by a seeded RNG. Telegraph visibility is decided by `View` from `tick`, so `WP-7`'s determinism
test never touches a node.

### L.3 `assets/scenes/room.tscn` — the room host

```
RoomHost (Node2D)                     # class_name RoomHost; one per room; re-instantiated on room change
├─ Sim (Node)                         # src/sim/sim.gd; Engine.get_ticks_msec(); emits tick_advanced
│  └─ Logic (Node)                   # src/logic/logic.gd; the ONLY way in is Logic.step(input_snapshot)
│      └─ kind_table: KindTableResource   # src/logic/kind_table.gd as a .tres so data is diffable
├─ View (Node2D)                      # owns delta, alpha, all node writes; texture_filter = NEAREST
│  ├─ TerrainLayer (TileMapLayer)     # 16 px, theme tileset, authored grid from the parser (§11.1 L1)
│  ├─ WaterLayer (TileMapLayer)       # same code path as lava, lethal flag differs (§11.3 rule 3)
│  ├─ PropLayer (TileMapLayer)        # may place at subtile offsets; never collides (§11.1 rule 5)
│  ├─ BodyRoot (Node2D)               # holds pooled views; reparenting is only ever here
│  │  ├─ HeroView (Node2D)            # from L.1
│  │  ├─ CrateRoot (Node2D)           # 32 px slots, pooled by crate_count in the file
│  │  ├─ EnemyRoot (Node2D)           # from L.2, one per authored enemy line
│  │  ├─ DoorViews (Node2D)           # authored doors; 1-subtile strip, art-only
│  │  └─ GhostRoot (Node2D)           # WP-9 replay ghost: a View layer over replayed state (§16.3)
│  ├─ FrameLayer (TileMapLayer)       # the fixed 1-tile wall frame at K (§14.4)
│  └─ Camera2D                       # zoom = (K, K) integer; position_smoothing_enabled = false
│                                       # pixel_snap = true; process_callback = NORMAL
├─ Hud (CanvasLayer)                  # z above camera; src/view/hud.gd
│  ├─ AttemptCounter (Label)          # "Uh-oh" (§6, §9)
│  ├─ InventoryStrip (Node2D)         # three 16 px Icon + Dim slots
│  ├─ PackLabel (Label)              # pack name from the `.pck`'s `.shroom.manifest` (C ✅ — no `# pack:`
│  │                                   # header key in the room file); imported packs stay read-only under
│  │                                   # `user_data://packs/` (§14.3), official sets installed with the app
│  │                                   # (Q19 ✅ — no in-game updater)
│  ├─ DialogLine (Node2D)             # ≤1 line, tutorial entry only (§17 rule 1, §18)
│  └─ ValidationPanel (Node2D)        # WP-12 live rows (§12.1)
└─ EditorLayer (Node2D)               # present only when GameMode == EDITOR (§14.1)
   ├─ PaletteBars (Node2D)            # two rows, snap-to-tile toggle (§12.1)
   ├─ GridGuide (Node2D)              # 16 px / 8 px guides, toggleable
   └─ SizeButtons (Node2D)            # six palette sizes; each recomputes K (H.6)
```

`PackStore` and `RoomIO` are **Resources/`class_name` scripts, not nodes** — file and pack access is not a
scene concern (§C rule, §14.3). `RoomHost.reset_attempt()` re-creates `Logic` from the same parsed room and
leaves every `View` node alone, which is what §5.4's "fresh room" reads like in the tree (§5.4, §9).
When the room changes, `RoomHost.queue_free()`s the whole subtree; pooled children exist only *within* a room.

### L.4 The matching room text file — `packs/meadow/world1_007.shroom.txt`

The room `L.3` draws, written in the §13 grammar. 9×9 is inside the §3.3 palette, so this file and the tree
above describe the same room.

```
author: Theo                     # C ✅: author + guid live on the room file AND the pack manifest
guid: 4k2m7q9x3b5c6d8e0f1a2b3c4d5e6f7a   # minted with ResourceUID.create_id() / id_to_text, stable across edits
@ room 007                       # C ✅ retired: no `# pack:` / `# rooms:` header keys — one file = one room,
								   # pack name and room count/order live in the .pck's `.shroom.manifest`
version: 1.0.0             # WP-3 ✅: load gate, not metadata — numeric compare against the running build,
                                   # checked before any room in the pack loads; **absent is an error** (§13 L1022),
                                   # which is why the parser raises `room.version_absent` and this sample had to
                                   # grow the line (it was missing here before WP-3 pinned the rule)
name: Berry Cellar
size: 9x9                # tiles; inside the §3.3 palette
theme: grass             # §11.3 theme id
grid:
.........               # row 1: 9 chars, terrain glyphs only
.........
..~~.....               # row 3: water at tiles (2,3)-(3,3); no authored `#` frame — the frame is fixed
.........
.........
.........
.........
.........
.........
# entities: sub-tile top-left, then parameters
hero    4,12 dir=N
key     12,2
door    16,6 dir=W                # top-left 16 = 2W-2 for a 9×9 field, flush with the right frame
crate   10,12
crate   8,4 kind=barrel
chompah 10,2 dir=S period=14 recharge=7
proof:
  hash:   sha256:<written by tools/prove_all.gd; not a real value here>
  solver: 1.3.0
  min_moves: <from solver pass 2>
  min_ticks: <from solver pass 2>
  twitch: false
  solution: rec/meadow_world1_007.proof.stream   # a recorded shortest run (§16.1)
```

Field→node map, so the parser's output is traceable to what you see:

| File line | Goes into | Node that draws it |
|---|---|---|
| `size: 9x9` | `Logic` dimensions, `occupancy` array size | `Camera2D.zoom` via `compute_K(9, …)` (H.6); `FrameLayer` |
| `theme: grass` | `theme_id` | `TerrainLayer`/`WaterLayer`/`PropLayer` tileset = `assets/tiles/grass.tres` |
| `grid:` 9 rows | `TileMapLayer` cells + lethal flags | `TerrainLayer`, `WaterLayer` (the `~~` at tiles (2,3)-(3,3)) |
| `hero 4,12` | `hero.subtile = (4,12)` | `HeroView.position` ← `View`, interpolated |
| `crate …`, `crate kind=barrel` | `crates[]`, `kind`, `pushed_by` | `CrateRoot` slots (32 px, outline carries readability) |
| `chompah … period=14 recharge=7` | `enemies[]` `phase=0`, `tick`, authored params | `EnemyView` (its `kind.tres` carries the art) |
| `key`, `door … dir=W` | inventory target, door alignment table | `KeyCarry` (hidden until held), `DoorViews` |
| `proof:` block | `ProofStore` entry keyed by `hash:` | `Hud/ValidationPanel` row for rules 9–12 (§15) |

Two cautions for whoever implements this. First, the `hash:`/`min_moves`/`min_ticks` values above are
**placeholders, not results**: `tools/prove_all.gd` writes them, and until it has run this file must carry
`experimental: true` in the pack header so the validator reports rule 13 as a warning instead of error 9
(§14.7 experimental packs, §15). Second, `chompah 10,2` shares column sub-tile x = 10 with `crate 10,12`, so a
chompah shot lane runs into that crate; if the validator's `enemy_path` row (rule 6) flags lane-vs-body overlap,
move the crate and re-run — that row exists precisely to catch it (§15).
