# Shroom! — Screen Layout & Component Sketch

Working sketch for review, not a spec. Every screen is drawn as a wireframe in a 16:9 frame, with a
component table underneath and the open questions you need to weigh in on at the end of each screen.
Names follow project rules: **PascalCase** nodes, **snake_case** files, SCREAMING_SNAKE constants.

Notation: `[ ]` = clickable/focusable control · `(text)` = label · `{data}` = value from a model
· `▓` = playfield · `░` = letterbox margin · `|` = HUD strip.

---

## 0. Global frame rule (applies to every screen)

```
		window (any size)                     room 15×15 at K=3
 ┌────────────────────────────────┐   ┌────────────────────────────────┐
 │                              ░░ │   │░░▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓░░     │
 │ ░░                        ░░░░  │   │  ▓  ▓  ▓  ▓  ▓  ▓  ▓  ▓  ▓    │
 └────────────────────────────────┘   └────────────────────────────────┘
```

```
K = largest integer k with  (W+2)*16*k <= viewport_w
							(H+2)*16*k + HUD_h*k <= viewport_h
K clamped to [2, 6]      # DESIGN L164, L185 — no K=1 mode
if no k in [2,6] fits:   refuse the room at load, show "window too small"
# Q20 ✅: Window.min_size = (672, 736) set at launch — smallest K=2 fit for a 19×19 room + HUD band
```

- Margin is **letterbox, never rescaled** (DESIGN L165). All chrome (HUD, menus) lives in the letterbox
  band or overlays the playfield — see §17 "No UI chrome inside the playfield except the door frame
  and the HUD strip" (DESIGN L771).
- `Hud` scales with `K`, so the HUD cost in design px is `HUD_h * K` (top/bottom band) or `HUD_w * K`
  (left/right column). The band may sit on **any** edge outside the frame — never inside it — and which
  edge is chosen at development time (starting convention: **right column**, per Lolo).

**Review note for you:** DESIGN L167 still names `window/scale_mode = "integer"`, which does not exist
in 4.8 (verified). Crispness comes only from integer `K` on `Camera2D.zoom`. Also, with
`display/window/stretch/mode = "viewport"` the engine rescales a *base* viewport, so "recompute K on
live resize" needs a decision about which pixel space you measure — flagged as **Q21** in the review list.

---

## 1. Navigation graph

```
						┌──────────────┐
						│  Title/Menu  │  ← run/main_scene (exists: src/ui/main_menu.tscn)
						└──┬───┬───┬───┘
			  Play         │    │  Create        Settings      Exit
				┌──────────┘    │  └──────────┐
				│   Play    ····┼····  Creator  ····  Settings  │
				└───────────────┴─────────────┘        │
						│                │             │
		Play ┌─ RoomIntro → Room ─┬ RoomAdvance ↺ / PackComplete
			 │                   ├── Death → Retry / SkipPrompt
			 │                   └── QuitHold(Esc 1s) → Menu
		Creator ┌ Paint → PlaytestInPlace ⇄ Paint → Commit(Ctrl+S) → NextRoom
				├── ValidatePanel (always up)
				├── ExportBar (proof-gated) → folder / clipboard
				└── ImportBox → PackIndex → Play(pack)
		PackIndex → Play(pack) · Creator(editable pack) · Settings
		any room load → FitFail (window too small) → grow window / Esc 1s → Menu
```

One `GameMode` owns the current screen (DESIGN L1010: `title | play | editor | pack_index`). The
already-built menu emits `mode_selected(mode, target_scene)` for `play | editor | settings | quit`,
with **guarded lookups** (`get_node_or_null`) and a status line for unimplemented routes.

---

## 2. Title / Menu (built — v0.0.0-dev)

```
┌──────────────────────────────────────────────────────────┐
│░░░░░░░░░░░░░░ (c) (title logo, animated demo?) ░░░░░░░░░░│
│░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░│
│   [ Play ]   [ Create ]   [ Settings ]   [ Exit ]        │
│░░ (status line: last action / refusal reason) ░░░░░░░░░░░│
│ v0.0.0-dev                                        ░░░░░░░│
└──────────────────────────────────────────────────────────┘
```

| Node | Type | Notes |
|---|---|---|
| `MainMenu` (root Control, full_rect) | Control | anchors full_rect (root Control is 0×0 without this) |
| `MenuBody/OptionList` | VBoxContainer | four buttons, labels are the literal words; `ROUTES` dict maps label→mode |
| `MenuBody/StatusLine` | Label | one line, reused for refusals (`'Play' has no scene assigned yet`) |
| `VersionLine` | Label | bottom-left, reads `[shroom] version` from project settings |

Signals: `mode_selected(mode, target_scene)`, `exit_pressed`. Target scenes are guarded, so a
missing scene degrades to a status line instead of a crash.

**Logo demo — decided ✅ (Q8):** a **mini-playable room**, not a canned loop. It **defaults to a
ghost replay** (the authored square-approach stream), and the moment the player presses an arrow key
control is handed over live. If there is **no input for 5 s after the player takes control**, play the
death animation and **reset the demo** to the ghost replay.

```
 DemoRoom
   ├─ state DEMO_GHOST   ← authored stream replays itself (square, then half-offset)
   ├─ any arrow key      → state DEMO_LIVE   (player drives the hero; ghost stops)
   ├─ DEMO_LIVE + idle   → idle_ticks ≥ IDLE_RESET_TICKS → View death anim → back to DEMO_GHOST
   └─ DEMO_GHOST never idles out; only the player-driven branch resets
```

Implementation notes to keep it consistent with the rest of the project:

- **Count the 5 s in ticks, not wall-clock.** `IDLE_RESET_TICKS = 5000 / LOGIC_STEP_MS` = `71` at
  70 ms — an `int` tick counter, matching A10 (no delta-time in logic). The death animation itself
  stays View-only (`0.35 s`-style, DESIGN L195) and does not pause anything.
- The demo is a real `RoomHost{Logic,View,Sim}` under the menu, so `MainMenu` gains a `DemoRoom`
  child and the menu screen must fit it: at `K=2` a 9×9 demo is 176 px, which is the smallest palette
  size — the demo should be authored 9×9 and placed beside the logo, not behind the buttons.
- The ghost playback is a **§16 stream authored into the demo room file**, so it is authored and
  visible in text, and per **F6** it needs no `hash:`/proof — the demo is a pre-release room.
- Reuse `PlayMode`'s input handling rather than a second input path: the arrows bind to the same
  actions, so rebinding in Settings affects the title demo too.
- Reset must also **re-seed the stream position** (start of the ghost stream), not just respawn the
  hero — otherwise the second pass replays from mid-stream.

---

## 3. Play screen (the room)

```
┌──────────────────────────────────────────────────────────┐
│ 02 │ room 07 of 25 · meadow          attempts: 1/3  │ ← HUD, drawn in the margin — top band shown here only as an illustration
│░░░░░░░░░░░░░░░░▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓░░░░░░░░░░░░░░░░░░░░░░│
│░░░░░░▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░│
│    ▓ = wall/floor/water tile · bodies drawn on the fine grid ·
│    ░ letterbox
│░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░│
│  ⌃⌃  ⌃  ← input echo (touch/d-pad/keys)   [ R ghost ]  │ ← same HUD group — one band on whichever edge the layout picks, never over ▓
└──────────────────────────────────────────────────────────┘
```

Per Q1 both HUD rows live in the **margin**: above, **below**, or beside the framed room — never over
it. Below is confirmed acceptable, so all four edges are legal placement. Which edge wins for a given
room is **deliberately left open until development**, so the layout keeps the options instead of
hard-coding a top strip.

**Starting convention: right-side column.** You confirmed the HUD payload is small, and Lolo put all of
it along the right side — nothing in InfoRow / GhostRow / InputEcho / ToolRow needs a wide readout, so a
narrow vertical column is the cheapest thing to reserve from the frame. Top/bottom bands stay as the
alternatives: a top/bottom band is cheaper for **wide-short** rooms (19×9 — width is the binding axis, so
spend the HUD on height), a left/right column for **tall** rooms (9×17 — the reverse).

Composition (matches DESIGN L1009-1016 `RoomHost{Logic,View,Sim}` + `Hud`):

```
Room ── RoomHost ─┬─ Logic (no rendering, deterministic)   → SimState {tick:int, entities}
                  ├─ View  (sprites; reads Logic as history) → interpolates tick→tick
                  └─ Sim   (integer-ms clock, LOGIC_STEP=70)
      Hud ─┬─ InfoRow      {pack_name, room_index/room_count, attempts, size_button_label}
            ├─ GhostRow    {ghost: off | yours | best}
            ├─ InputEcho   (last N events, so the player sees what the sim got)
            ├─ ToolRow     (equip badges: key / shot charges / temp_key …)
            └─ ToastLine   (hurt flash reason, "door locked", refusal reasons)
```

Room-global clock per A10: `SimState.tick` drives every entity; entities keep their own
`last_shot_tick`-style stamps — so the HUD can show `{tick}` if you want it (dev only).

| Component | Node (proposed) | Data source | Behaviour |
|---|---|---|---|
| Info row | `Hud/InfoRow/RoomLabel`, `…/AttemptLabel` | `PackStore` + `PlayMode` | scales with `K`; one line, no wrap |
| Attempts + skip | `Hud/AttemptPrompt` | after 3rd fail (DESIGN L1393 skip-after-3-fails) | offers Skip vs Retry; dismiss key closes it |
| Room name card | `RoomIntro/TitleCard` | optional `name:` in the `.shroom.txt` | **before the clock starts**: tick stays 0 while the card is up (your C decision) — a UI beat, not a sim tick |
| Dialog box | `RoomIntro/DialogBox` | `dialog:` ≤4 lines, string ids via §19 table | soft overlay over first 4 ticks; movement allowed immediately; single-press dismiss key |
| Hurt/flash | `View/HurtFlash` | `0.35 s`, View-only (DESIGN L195) | never pauses the simulation |
| Quit | `PlayMode/QuitHold` | Esc **held 1 s** (DESIGN L657) | to Menu; progress saved |

**Q1 decided ✅ — HUD never overlays the play area.** All HUD info lives in a band **above or below**
the framed room, or a column **beside** it (left or right), in what was previously letterbox margin. That
changes the fit formula: the HUD is now reserved *outside* the frame, so both budgets must clear.

```
# four legal arrangements — HUD always outside the frame
K_above = largest k with  (W+2)*16*k <= viewport_w
                      and (H+2)*16*k + HUD_H_PX*k <= viewport_h
K_below = same budget as K_above        # below confirmed acceptable
K_right = largest k with  (W+2)*16*k + HUD_W_PX*k <= viewport_w
                      and (H+2)*16*k <= viewport_h
K_left  = same budget as K_right
K = clamp(max(K_above, K_below, K_right, K_left), 2, 6)
```

`hud_arrangement ∈ {right, above, below, left}` is a **development-time layout choice**, not a spec
decision: take the arrangement that yields the largest `K`, break ties toward `right` (Lolo convention),
and let it be chosen per room / per window as the layout code evolves. Only the invariant is fixed — the
HUD box never intersects the room frame.

`HUD_H_PX = 16 * hud_rows` (above/below band) and `HUD_W_PX = 16 * hud_cols` (side column) are constants
declared before layout, so the validator and the renderer agree. Both are now lower-stakes because the
payload is small: propose `hud_rows = 2` and `hud_cols = 4` (enough for `room 07 of 25 · meadow` in one
column of design px). Since the arrangement is dev-chosen, treat these two as tunable constants rather
than spec values.

**Q2 agreed ✅** — `InputEcho` is **on in dev builds**, **off in normal play**, **always on in Creator**.
It moves into the HUD band per Q1 (never on top of the room), and it is the component that makes a
`twitch` room legible.

**Q3 agreed ✅ — room-advance is a wipe that reveals the room name over the map, then the name fades
out quickly, and that fade ending is the signal that the room clock starts.**

```
 Room N ends ─ CardWipe ─▶ Room N+1 map visible ─ name overlaid on the map
                              │ name fades out (View-only, ~0.3 s)
                              └ fade complete ─▶ SimState.tick starts at 0, input accepted
```

Two consequences to keep straight:

- **This is the one allowed exception to Q1.** HUD *chrome* never covers the play area, but the
  transient title card *does* overlay the map — it is a transition, gone before the clock starts,
  not a persistent readout. Worth saying explicitly in the layout so nobody "fixes" it later.
- The card timing is **View-only**, so it may be driven by `delta` (~0.3 s fade) without breaking A10
  — but the clock must not tick while the card is up, so `RoomIntro` holds the `Sim` in a
  not-yet-started state and the room tick stays 0 exactly as the C decision said.
- The wipe reuses one component (`CardWipe`) across RoomIntro, RoomAdvance and PackComplete, so a
  room with **no** `name:` still gets the wipe, just without text.


---

## 4. Creator (level editor)

```
┌──────────────────────────────────────────────────────────┐
│ [ 9 ] [ 11 ] [ 13 ] [ 15 ] [ 17 ] [ 19 ]  ← size buttons │
│ ▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓   ← paint field, K recomputed on select  │
│ ░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░│
│ Terrain: [floor][wall][water][lily][erase]              │
│ Bodies : [hero][crate][key][door][boulder][patrol][bee]  │
│          [shot][bridge][hammer][pogo][teleport] …       │
│ Params : dir ←drag   phase [0..15]   period ___  recharge│
│ ── Validation ──────────────────────────────────────────  │
│  ✗ size 15×13 not in palette    ✓ hero present           │
│  ✗ lane crosses wall at (11,4) ✓ proof ok (hash match)   │
└──────────────────────────────────────────────────────────┘
```

Three rows exactly as DESIGN L863-871 specifies, plus the parameter row for enemies:

```
Creator
 ├─ SizeButtonBar    → sets room W,H from palette; re-centres field, K recomputes immediately
 ├─ PaintField       → TileMapLayer (terrain) + sub-tile snap handles (8 px) for bodies
 │    ├─ TerrainRow  (paints whole tiles only — UI refuses half-placement)
 │    ├─ BodyRow     (snap toggle: sub-tile ↔ tile)
 │    └─ ParamRow    (dir drag, phase 0–15, typed period/recharge)
 ├─ PlaytestToggle   Space = run room from current state · Space again = back to editing
 ├─ GhostRow         R replays your last playtest run
 ├─ ValidationPanel  live §15 results (19 rows: 12 errors D1123-34, 5 warnings, 2 info)
 └─ CommitBar        Ctrl+S refused while proof is missing/hash mismatch
```

**Sequencing diagram (authoring flow, DESIGN L884):**

```
 New room → Paint ⇄ Playtest(Space) → Validate → Commit(Ctrl+S) → Next room
                                      ↑            └ proof gate moved here ↓
 Proof gate (F6): no proof needed while authoring; proof required at .pck pack export.
 Missing proof = info/warning here, ERROR in PackExport.
```

**Q4 decided ✅ — option (b): collapsible groups.** Palette is grouped **terrain / hazards /
power-ups** (besides the enemy-params row DESIGN already specifies), each group collapsible, with its
**label drawn as text** so screen readers get the grouping (§19). A collapsed group simply frees
horizontal space instead of wrapping, so the row never overflows at `K=2` on 1280×720. Options (a) wrapped
rows and (c) palette wheel are dropped.

Two consequences:

- Collapsing is a **Creator-only UI affordance** — the palette list and any `.shroom.txt` serialization
  are unchanged; a collapsed group hides *buttons*, never *kinds*.
- A group's toggle is sized off **design px**, so its click target still clears the minimum at `K=2`
  (same rule as Q1 — nothing is sized off window px).

**Q5 decided ✅ — human-readable text with the code kept inline, plus a copy control.** Each row renders
as `Enemy cannot reach the exit  (D1129)`. The code is **always visible**, not dev-only — that supersedes
the dev-only-tooltip idea, because the point is that the player can paste the exact line into a report.

**A `Copy` button is added to the list:** one click copies the **entire** contents to the clipboard.

```
ValidationList ─┬─ rows:  <human text>  (Dxxxx)
				└─ Copy button (icon + text label) ─▶ whole list as plain text
```

Consequences to lock down now:

- **The clipboard payload is a defined format, not a screen dump.** One line per finding, code included,
  under a header carrying pack name · author · `guid:`, room index + size, and the game/build version.
  A bug report without room identity is useless, so the header is part of the copy, not optional.
- Written via `Display.system_copy(text)` (Godot 4). On web export a clipboard write can be blocked —
  surface a `StatusLine` refusal there instead of failing silently.
- **Icon + text label, never icon alone** — matches §19's accessibility rule and gives a keyboard route.
- Clipboard text is `K`-independent, but the button itself still needs the minimum tap target at `K=2`.

---

## 5. Pack index / browser

```
┌──────────────────────────────────────────────────────────┐
│ Packs  (installed)                                    [Play] [Create] │
│ ▌ meadow        by Alice   25 rooms   ✓ proven 25/25   [Play]        │
│ ▌ attic bonus   by you     7 rooms    ⓘ 2 rooms unproven [Play]     │
│ ▌ broken pack   by Bob     3 rooms    ✗ refused: hash mismatch      │
│ ▌ sci-fi set    by Nina    9 rooms    ✗ refused: needs v0.7.0 +   │
│                                   "Marsh Tales" DLC            │
│ (paste here, or drop into user_data://packs/<pack>/ — folder install │
│  official sets ship as .pck beside the app)                   │
└──────────────────────────────────────────────────────────┘
```

| Column | Source | Note |
|---|---|---|
| name | manifest `name:` = the **level-set** name | room-file `name:` is per-room, never shown here |
| author | `author:` field (your C decision, manifest **and** room file) | |
| id | `guid:` — use `ResourceUID.id_to_text(ResourceUID.create_id())` | the pack's rooms are addressed **by id**, filename as fallback |
| rooms | manifest room count + ordered list | presentation order comes from the manifest |
| version | manifest `version:` = **minimum app version**, plain semantic `MAJOR.MINOR.PATCH` | a pack needing a newer build is refused **whole**, never partially loaded; shown as "needs v0.7.0" |
| dlc | optional manifest `dlc:` — required expansions | an uninstalled DLC refuses the whole pack; refusal names each missing one |
| status | validator summary | ✗ rows must name the offending room *id*, not just index |

**Copy on PackIndex ✅ (confirmed)** — a pack row's status cell carries the same `ClipboardCopy` button,
so an import failure is pasteable straight off the browser screen. Because a pack row has no room
index/size, the payload header is **pack name · author · `guid:` · running build version · manifest
`version:` · manifest `dlc:`** and the body is one line per failing room, each naming the room **id**
(not just index) with its `Dxxxx` code — which matches the ✗-row rule above, so the list and the clipboard
text never disagree. The hash-mismatch row is the case where a report matters most, so expected-vs-found
`hash:` values go in the payload too.

**A load-gate refusal is a different payload shape.** `version:` / `dlc:` failures happen **before any
room loads**, so there are no per-room lines — the copy is just the header plus one line naming required
vs running version and each missing DLC. Worth stating so the copy code doesn't emit an empty body.

**Q6 decided ✅ — two install paths, and the `.pck` constraint stops being a problem.**

- **Player-created rooms / level sets install as a folder**: manifest + loose room files
  (`user_data://packs/<pack>/`). Read directly, so a freshly pasted room is listable and playable
  **in the same session** — the paste workflow keeps working with no restart.
- **Official sets ship as `.pck`** and are **installed with the application** (Q19), never fetched mid-session.
  Since `.pck` mounts happen at startup only (4.8 has no GDScript mount call), the archive sits beside the
  executable and the next launch has it — no re-exec, no staging trick, and no in-game download at all.
- Options (b) re-exec and a separate "incoming" staging area are **dropped**; the folder path makes
  (a)+(c) unnecessary to choose between, because loose files are now the *normal* player format rather
  than a fallback.

Consequences: `PackStore` needs **two loaders behind one interface** (loose-dir scan + mounted archive)
and `PackIndex` lists both kinds, with the archive packs carrying a "new this launch" hint when they were
not present on the previous launch. Recorded in DESIGN §12.3.

---

## 6. Settings screen

```
┌──────────────────────────────────────────────────────────┐
│ Size        [XS] [S] [M] [L] [XL] [XXL]  → bias on K     │
│ Speed       [slow] [normal] [fast]        → feel dials    │
│ Input       d-pad ●  keys ●  arrows ●  touch ○ (offer)    │
│ Audio       master ▮▮▮▮▮  music ▮▮▮  sfx ▮▮▮  (muted ○)   │
│ Accessibility dialog ○  flash ○(shake off)  text scale ──  │
│ (restart required: ◯)   (applied live: ✓)                 │
└──────────────────────────────────────────────────────────┘
```

| Group | Live or restart | Why |
|---|---|---|
| Size buttons | **live** — they bias `K`, which recomputes per room; never a second scale (E decision) | |
| Speed / `twitch` dials | live for View; logic reads the parsed parameters, not wall-clock (A10) | |
| Rebinding | live, `InputMap` (d-pad + WASD scope named in PLAN L337-338; arrows/`U`/`1 2 3` still un-named — E row) | |
| Dialog / flash / shake | live; §14 L1328 says HUD/dialog text re-renders without touching logic | |
| Language | live for View, string ids §19 | |

**Q7 decided ✅ — size and speed are one accessibility group, and `size` is probably vestigial.** `K`
already derives from the viewport (`K = max(1, fit_k + size_bias)`, E decision), so the size buttons are
**not** a difficulty or framing lever — they only bias a value the game computed for you. Same category
as speed: both serve a player who needs bigger or slower, nothing else. That answers the K<2 question by
making the original framing wrong: there is no "a big room + XS" *choice* to protect, because XS is only
ever requested by someone who needs XS — so **clamp at `K=2` with a one-line toast** (`"XS can't fit this
room — using the smallest readable size"`) rather than disabling the button per room, which would silently
withdraw an accessibility control. **Deferred, not settled:** retire `size` outright once there is real
gameplay to look at (post-M2), and re-open this if the toast ever fires in practice. Flagged in
OPEN-QUESTIONS.md as **Q7-review** with the note to decide from screenshots, not from the model.

---

## 7. Pack complete / fail states

```
 PackComplete                       FailPrompt (after the 3rd fail)
┌────────────────────────┐   ┌────────────────────────────────────────┐
│ (pack name) complete    │   │ [ Retry ] [ Skip ] [ Quit ]          │
│ {best} {your ghost}     │   │  room 07 · 3 attempts · meadow_01   │
│ [ back to PackIndex ]   │   │  Esc 1s → Menu (progress saved)     │
└────────────────────────┘   └────────────────────────────────────────┘

 SkipPrompt (the 5 s reveal, optional per settings toggle)
┌──────────────────────────────────────────────────────────┐
│░░▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓░░  ← room frozen at the authored start  │
│   → → ↖ ▮▮ push sequence overlaid on the map, 5 s      │
│ ⓘ recorded as an `x` event — this run replays as skipped │
│ [ watch ] [ skip the reveal ]                       │
└──────────────────────────────────────────────────────────┘
```

| Node | Type | Behaviour |
|---|---|---|
| `Hud/AttemptPrompt` | Panel + ButtonStack | opens **after the 3rd** failed attempt only; offers, never forces (DESIGN L727) |
| `SkipPrompt/RevealLayer` | Control over frozen room | reveals the push sequence for `SKIP_REVEAL_MS = 5000`; View-only, tick stays 0 |
| `SkipPrompt/RecordNote` | Label | the run writes an `x` event (§16) so a skipped solve replays as a skip, never as a clean solve |

Deaths 1 and 2 are **not screens** — the reset contract (DESIGN L706-719) rebuilds the room and the HUD
attempt counter ticks up; a give-up (`Esc` held 1 s) lands in the same place as `DEAD`.

**Q11 ⚪ your call — does `FailPrompt` ever appear before the 3rd fail, and what does `Retry` do that the
automatic reset does not?** Recommend: it appears **only** at 3, and `[ Retry ]` is just a deliberate
re-start of the same room (identical to the auto-reset), so it is a *confirmation*, not a second code path.

**Q12 ⚪ your call — the skip reveal overlays the map, which Q1 reserved for transitions.** Recommend it
join that small sanctioned list: it is **transient** (5 s), the room is frozen with tick 0, and the arrows
are the answer the player asked for. The alternative — pushing it into the HUD band — would need a wide
readout, which Q1 says the payload should not.

---

## 8. Room transitions (RoomIntro · RoomAdvance · RoomComplete tally)

```
   RoomIntro (clock not started)                     RoomAdvance (mid-wipe)
┌──────────────────────────────────┐  ┌──────────────────────────────────┐
│ 02 │ room 07 of 25 · meadow  │    │▓▓▓▓▓▓▓▓▓▓▓▓▓▓░░░░░░░░  CardWipe L→R │
│░░▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓░░  (name card)  │  │        (room 08 name over map)      │
│░░▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓░░  (dialog box) │  │▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓░░░░░░░░░░░░░░░│
│░░▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓░░              │  │▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓░░░░░░░░│
└──────────────────────────────────┘  └──────────────────────────────────┘
	 SimState.tick == 0                    Sim not yet started, input refused
```

| Node | Type | Behaviour |
|---|---|---|
| `RoomIntro/TitleCard` | Label over `CardWipe` | tick stays 0 while up (C decision); room with no `name:` still gets the wipe |
| `RoomIntro/DialogBox` | Panel + Label(×≤4) | `dialog:` string ids (§19); soft overlay for the first 4 ticks; movement allowed immediately; single-press dismiss key (§9 L707) |
| `RoomAdvance/CardWipe` | Node + Tween | View-only (~0.3 s); fade complete = clock starts (Q3) |
| `RoomComplete/TallyCard` | Panel over frozen room | minimal tally: room id · moves · time · attempts (DESIGN L730); writes progress at the room boundary (L731) |

Both overlays sit **on the map**, which is sanctioned by Q3 — transition and dialog only, gone before or
alongside the clock, never a persistent readout. Tally time is `ticks × LOGIC_STEP_MS ÷ 1000`, **never**
scaled by the speed setting (DESIGN L1304-1305: ticks are canonical, the clock only scales presentation).

**Q13 ⚪ your call — how long the tally card holds, and is it a scene or an overlay.** Recommend
`TALLY_HOLD_MS = 900` View-only, dismiss key skips it, and the card is an **overlay inside `PlayMode`**
rather than a scene swap — a separate screen would sit exactly where the save boundary is, and an overlay
cannot be mistaken for one.

---

## 9. Playtest-in-place (Creator's playing state)

```
┌──────────────────────────────────────────────────────────┐
│ [9][11][13][15][17][19]  ← greyed: disabled, not clickable    │
│ ▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓  ← same PaintField, now live: hero + enemies run
│ ░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░│
│ ⓘ UNSAVED ROOM — playtest runs the in-memory edit, nothing is written
│ InputEcho ▮▮▮▮▮ (always on, Q2)   ValidationPanel dimmed, Copy still live
│ [ Space → playtest ] [ Space → back to editing ] [ R ghost ] │
└──────────────────────────────────────────────────────────┘
```

- Same `RoomHost{Logic,View,Sim}` triad, seeded from the **editor's in-memory room**, not from disk — which
  is the whole point: author, test, and see the same bytes.
- Death here does **not** bump the pack attempt counter and does **not** write `state.json` (DESIGN L731-733:
  progress is written at the room boundary; a playtest has no boundary).
- `R` ghosts your last playtest run; playtest streams go through the §16 recorder with a `playtest:` marker
  so they never enter `pb.json` or boards.
- **Q14 ✅ editing is exclusive to the edit mode.** During a playtest the entire palette — size bar,
  `TerrainRow`, `BodyRow`, `ParamRow`, collapse toggles — is set `disabled`, so it keeps its layout space
  (meaning `K` can never jump mid-run) and there is nothing to click. No refusal toast is needed: the mode
  gate owns the exclusivity, so "a click during a playtest" is not a case that exists. `Space` is the only
  control that crosses the boundary in either direction.

---

## 10. Import box (the paste path)

```
┌──────────────────────────────────────────────────────────┐
│ Import room / pack                       [ Ctrl+V ] [ Load file… ] │
│ ┌ paste target (multiline TextEdit — keyboard route) ────┐│
│ │ world1_007.shroom.txt                                ││
│ │ ▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓  (scrollable read-only preview)      ││
│ └────────────────────────────────────────────────────────┘│
│ [ Import ] [ Cancel ] [ Copy diagnostics ]                  │
│ ✓ 6 rooms ok · ✗ 1 refused: D1129 unreachable exit (room 04) │
│ ⓘ 1 room missing `proof:` — playable, not proven           │
└──────────────────────────────────────────────────────────┘
```

| Element | Node | Note |
|---|---|---|
| paste target | `ImportBox/PasteField` (multiline `TextEdit`) | not a button — the box is the clipboard consumer, so the keyboard route always exists |
| result rows | `ImportBox/ValidationList` | **the same component** as Creator's panel: inline `Dxxxx` (Q5), same `ClipboardCopy` |
| success | writes loose folder → `PackIndex` | new row flagged "new this session", playable with no restart (Q6) |

- Two entry routes = the two install paths: paste here, or drop a folder into the incoming directory and press
  `[ Rescan ]`. Legacy `*.lolo.txt` is accepted as the same format (DESIGN L946).
- **Missing** `proof:` / `hash:` → **warning**, still playable (F6: the proof gate lives at export, not at load).
- **Mismatched** `hash:` → refusal showing expected-vs-found, plus `[ Adopt ]`, which re-hashes and labels the
  pack `modified`. Orphaning existing records is the correct outcome — records pin `room_hash` (DESIGN L1298-1301).

**Q15 ✅ partial import allowed.** Import the good rooms, refuse the bad ones **by id** (the ✗ row names
the room), and show the mixed result rather than rolling the pack back. Export is supposed to make this
impossible — an unsolved room never leaves the editor (Q18/F6) — so a partial import is the graceful failure
path for third-party and legacy content, not the normal path.

**Q16 ✅ accepted** — clipboard read on web export can be blocked, the same constraint as Q5's copy button,
so `[ Load file… ]` (file dialog) plus typed text into `ImportBox/PasteField` is the always-available route.
Never a silent empty paste target: if the clipboard is unavailable, say so on the `StatusLine`.

---

## 11. Pack export (proof gate)

```
┌──────────────────────────────────────────────────────────┐
│ Export "attic bonus" · 7 rooms · author Theo      [ Export ] │
│ ── Proof gate (F6) ───────────────────────────────────       │
│  ✓ rooms 01–05 proven (hash ok)                               │
│  ⓘ room 06 no proof      ⓘ room 07 no proof                   │
│  → REFUSED: rooms 06, 07 need a proof before export (Pillar 1)
│ [ Write folder ] [ Clipboard ] [ Write .pck ⚪ unverified ] │
│ ── manifest preview (confirmed once, then read-only) ──       │
│  name: attic bonus  author: Theo  version: 0.6.0  dlc: —     │
│  guid: uid://bq3k… (minted once)   rooms: 7                    │
└──────────────────────────────────────────────────────────┘
```

- The refusal names every room still needing a check (DESIGN L944-945) — "the author may take as long as
  they want, but an unsolved room never leaves the editor".
- Three outputs: **loose folder** (manifest + room files under the pack directory — the default, live in-session
  per Q6), **clipboard** (plain text, pasteable into a forum post — the §12.3 pillar, one press), **`.pck`**
  (the official-set format, still unverified as something the game can write).
- **Q18 ✅ both allowed, default is save-to-folder.** First press exports the folder and the `StatusLine`
  reports the path; a second `[ Clipboard ]` press copies the same bytes. The folder is default because it
  produces something you can immediately play from this session, which the clipboard cannot promise.
- `guid:` is minted once with `ResourceUID.create_id()` and never re-minted on re-export; `version:` is the
  **minimum app version** (Q6b), `dlc:` optional.
- Reached from Creator (next to `CommitBar`), not from PackIndex — you export what you are editing.

**Q17 ⚪ STILL OPEN — can the game write a `.pck` at all?** Nothing we checked offers an archive-write API in
4.8 (`DirAccess` has 42 methods, none of them open an archive). You are not sure yet, so this stays open and
nothing in v1 depends on it: `[ Write .pck ]` renders disabled with a `StatusLine` ("not available in this
build") until the question is settled. Do **not** code a fallback for it — folder and clipboard are enough.
To verify when you do pick it up: check `DirAccess` for a pack-write mode and whether the export pipeline
(`--export-pack`) can be invoked from inside the running game.

---

## 12. Installed content (no updater screen in v1)

**Q19 ✅ official packs are *installed*, not separate downloads.** There is no in-game updater: official sets
ship with the application build (`.pck` beside the executable, mounted at startup — the only mount route 4.8
offers), so the game never downloads, never stages, and never re-execs. **No updater screen is sketched, and
none is planned** — the whole feature is a packaging concern outside the game.

What the player does see is one line on the pack index (§5):

```
┌──────────────────────────────────────────────────────────┐
│ meadow_01            Theo      25 rooms ✓   ⓘ new this launch    │
│ sci-fi_02            —         18 rooms ✓                      │
│ ⓘ requires Shroom! ≥ 0.7.0 — refused, see the ✗ row     │
└──────────────────────────────────────────────────────────┘
```

- The **"new this launch"** hint is the only signal that an update happened: after an install, the index marks
  packs it did not see on the previous launch. Nothing more, because per Q6 the pack becomes visible only at
  the next launch.
- Load-gate refusals still use the header-only clipboard shape from Q6b (required version + each missing DLC),
  listed on the `✗` row, not on a dedicated screen.
- Consequence to respect: the **updater question is out of scope for M0–M4**. If a v2 adds one, it inherits
  Q6's rule (write the archive, mount at next launch) and Q17's still-open answer about writing a `.pck`.

---

## 13. Window-too-small refusal (a state, not a menu)

```
┌──────────────────────────────────────────────────────────┐
│░░░░░░░░░░░░░░░░░░░░░░░ (room NOT rendered: never cropped,   │
│░░░░░░░░░░░░░░░░░░░░░░░  never scrolled, never half-shown)   │
│  Window too small for room 19×9 at the smallest readable size   │
│  needs ≥ 672×240 for K=2 · window is 640×360 · width binds │
│ [ grow the window ] [ clear the size bias ] [ Esc 1s → Menu ] │
└──────────────────────────────────────────────────────────┘
```

- The **hard** case of the Q7 clamp: if no `k ∈ [2,6]` fits, refuse the load and name the smallest `K=2`
  resolution (DESIGN L182-185, PLAN L532's `fit_k` returning 0). The **soft** case — `fit_k + bias < 2` —
  stays a `ToastLine` with `K` clamped to 2. Clamp succeeded → toast; nothing fits → this state.
- **Self-healing**: `K` recomputes on live resize (E decision), so growing the window retries the load with
  no dialog and no restart.
- 672 = `(19+2)×16×2`; 240 = `(9+2)×16×2 + hud_rows(2)×16×2` — the numbers come from the same constants the
  layout uses, so the message can never disagree with the fit code.
- **Floor mechanism verified in 4.8**: `Window.min_size` is a real `Vector2i` property (default `(0,0)`), and
  there is **no** `display/window/size/min_width` project setting (`settings_get` → "Setting not found"), so
  the floor is set at runtime on the root window. With **Q20 ✅**, `min_size = (672, 736)` (19×19 at `K=2` +
  band) is applied **at launch**, so this state is a guard for an out-of-palette authored room only.

**Q20 ✅ set the floor.** `Window.min_size = (672, 736)` is applied at launch — the smallest `K=2` fit for a
palette-legal 19×19 room plus the HUD band. Consequences: the too-small refusal becomes a **guard for
out-of-palette authored rooms only**, the player is never stuck in a state where every option is "grow the
window", and the `[ grow the window ]` button stays in the wireframe for that remaining case. The cost is a
minimum window size on small screens, which the `K=2` floor already implied.

---

## 14. Shared component inventory (what to build once)

```
 ButtonStack (VBoxContainer)   ─ MenuBody, FailPrompt, PackComplete, ImportBox, ExportBar
 StatusLine  (Label, 1 line)   ─ every screen; carries refusal reasons verbatim
 VersionLine (Label)          ─ menu only for now; consider PlayMode dev overlay
 CardWipe    (Node + Tween)   ─ RoomIntro ↔ RoomAdvance ↔ PackComplete
 TallyCard   (Panel overlay)  ─ RoomComplete only; transient, Q1's sanctioned overlay list (Q13 open)
 ValidationList (GridContainer)─ Creator panel + ImportBox result rows + PackIndex status column
 ClipboardCopy (Button: icon+label)─ ValidationList copy-all ─ Creator panel + PackIndex ✗ rows + Import diagnostics
 ToastLine   (Label)          ─ in-room refusals ("door locked", "shot empty")
 InputEcho   (HBoxContainer)  ─ last N events; dev/Creator default on
 ModeGate    (bool + setter)  ─ edit ⇄ playtest; disables the whole palette in one call (Q14)
 FitFailNotice (Panel)        ─ window-too-small; unreachable once min_size is set (Q20), kept as a guard
```

Theming: one `Theme` `.tres` on the root Control cascades (theme_manage). Keep `font_size` per
`K`-bucket so text scales with the room instead of the window (Q1 above).

---

## 15. Consolidated review list

| # | Ask | Where it bites |
|---|---|---|
| Q1 | ✅ HUD sits **above, below or beside** the room, never over it — `K` reserves HUD px outside the frame | which edge wins is **left open to development** (4 arrangements legal); starting convention = right column (Lolo); `hud_rows`/`hud_cols` are tunable constants |
| Q2 | ✅ `InputEcho` on in dev, off in play, always on in Creator | lives in the HUD band per Q1 |
| Q3 | ✅ wipe reveals the room name **over the map**, name fades out (~0.3 s, View-only) and the fade ending signals the clock starts | the only sanctioned overlay of the play area |
| Q4 | ✅ Option **(b)** — collapsible palette groups (terrain / hazards / power-ups), text labels | Creator usability on 1280×720 at `K=2`; (a) and (c) dropped |
| Q5 | ✅ Human text **with the code inline** — `Enemy cannot reach the exit (D1129)` — plus a **Copy** button (whole list → clipboard), reused on PackIndex ✗ rows | bug reports vs readability |
| Q6 | ✅ Two install paths — **player content = folder** (manifest + room files, live in-session); **official sets = `.pck` shipped with the app** (Q19: installed, not downloaded) | `PackStore` needs two loaders behind one interface; no re-exec, no staging area, no network stack |
| Q6b | ✅ Load gates checked **per pack before any room loads** — plain semantic `version:` + optional `dlc:`; **whole pack refused**, naming required version and each missing DLC | no partially playable pack; refusal has its own (header-only) clipboard shape |
| Q7 | ✅ Size + speed = **one accessibility group**; `size` kept but flagged as likely vestigial — **clamp at `K=2` + toast**, never a per-room disable | re-open at Q7-review (post-M2, from screenshots); toast firing in practice is the signal to keep `size` |
| Q8 | ✅ Title-screen crate demo — mini-playable room, ghost by default, arrows take control, 5 s idle → death anim → reset | see §2 above: 9×9 at K=2, `IDLE_RESET_TICKS = 71`, no proof needed (F6) |
| Q11 | ⚪ open — does `FailPrompt` appear before the 3rd fail, and what is `Retry` beyond the auto-reset? | recommend: only at 3; `Retry` = a deliberate re-start of the same room, same code path as the auto-reset (§7) |
| Q12 | ⚪ open — the skip reveal overlays the map, which Q1 reserved for transitions | recommend it joins the sanctioned transient-overlay list: 5 s, room frozen at tick 0, arrows are the answer; the HUD band would need a wide readout (§7) |
| Q13 | ⚪ open — how long the `RoomComplete` tally card holds, and whether it is a scene or an overlay | recommend `TALLY_HOLD_MS = 900*` as an **overlay** (`RoomComplete/TallyCard`), since a scene sits exactly where the save boundary is (§8) |
| Q14 | ✅ **palettes are disabled during playtesting** — the whole palette (size bar, terrain/body/param rows, collapse toggles) is `disabled`, and level editing is **exclusive to the edit mode** | no refusal toast is needed: the mode gate owns exclusivity; `disabled` keeps layout space so `K` cannot jump mid-run; `Space` is the only control that crosses (§9) |
| Q15 | ✅ **partial import allowed** — good rooms import, bad ones are refused **by id**, mixed result shown, no rollback | export is supposed to make this impossible (Q18/F6), so this is the graceful-failure path for third-party and legacy content (§10) |
| Q16 | ✅ **file dialog + typed text** as the import fallback — `[ Load file… ]` plus `ImportBox/PasteField`; the clipboard route is never the only one | clipboard read can be blocked on web export, same constraint as Q5's copy button; if the clipboard is unavailable, say so on the `StatusLine` (§10) |
| Q17 | ⚪ **STILL OPEN** (you are not sure — keep it open) — can the game write a `.pck` at all? | `[ Write .pck ]` renders **disabled** with "not available in this build"; nothing in v1 depends on it, and do not code a fallback — folder + clipboard are enough (§11) |
| Q18 | ✅ **both outputs allowed, default = save-to-folder** — first press writes the loose folder and reports the path; a second press copies the same bytes to clipboard | the folder is default because it yields something playable in this session, which the clipboard cannot promise (§11) |
| Q19 | ✅ **official packs are installed with the app, not separate downloads** — so there is **no updater screen**, no download/apply rows, no network stack | `.pck` beside the executable mounts at startup (the only 4.8 route); the only signal is a "new this launch" row on the pack index (§12) |
| Q20 | ✅ **set the floor** — `Window.min_size = (672, 736)` at launch | the too-small refusal becomes a guard for out-of-palette authored rooms only; no option is a dead end; `[ grow the window ]` stays for that case (§13) |
| Q21 | ⚪ open — which pixel space `K` measures. With `display/window/stretch/mode = "viewport"` the engine rescales a *base* viewport, so "recompute `K` on live resize" must say whether it reads the raw window size or the post-stretch viewport | decides whether `fit_k` reads `get_window().size` or `get_viewport().rect.size`; it also fixes the K-reference-frame item in OPEN-QUESTIONS §B (fixed 1280×720 vs live viewport). Recommend **raw window size + `stretch/mode = "disabled"`**: one pixel space, no rescale to reason about, and `K` stays the only scaling mechanism (4.8 has no integer `scale_mode`) |

Numbering note: **Q9 and Q10 were retired** during the audit and are intentionally absent — numbers are never
renumbered, so your references (Q14…Q21) stay valid across revisions.

Decided already, baked into the sketches: **E** `K = floor(largest fitting integer)` recomputed on
resize, size buttons bias `K`; **Q20** `Window.min_size = (672, 736)` at launch, so the too-small refusal
is a guard for out-of-palette rooms only; **F6** proof gate lives at `.pck` export, not at load; **C** one
`.shroom.txt` = one room, manifest inside a `.pck`, `author:` + `guid:` on both, no `#` header keys,
`hash:` over the room definition only; **A10** one room-global clock + per-entity stamps, no delta-time
in logic.
