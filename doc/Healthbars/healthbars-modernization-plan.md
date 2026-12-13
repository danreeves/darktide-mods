# Healthbars modernization plan

This is the plan for modernizing Healthbars after version 26.10.24. The work is split into small increments, one commit each, on top of [PR #352](https://github.com/danreeves/darktide-mods/pull/352) by Vansinnet, which already removes much of the per-frame cost without changing what the mod draws.

Every increment updates this plan and three companion documents:

- [Performance report](healthbars-performance-report.md): method, cost model, measurements.
- [Compatibility report](healthbars-compatibility-report.md): lifecycle, Darktide 1.14, status data, other mods.
- [Regression tests](healthbars-regression-tests.md): what was tested, where, with which result.

Claims in these documents carry a label: **[source]** read in the game, mod or DMF source; **[runtime]** observed in the running game; **[measured]** a number from a measurement, **[measured, offline]** one from the offline bench or the unit tests rather than the game; **[inferred]** follows from the cited code but was not observed; **[expected]** not yet verified; **[hypothesis]** an unverified explanation.

## Goals

In priority order:

1. **Stability and lifecycle safety.** No crashes or stale state across hot reloads, mission transitions, despawns, destroyed extensions, or enabling and disabling the mod.
2. **Less CPU time and garbage.** Players pay only for the features they turn on. With only healthbars enabled, the cost should approach that of a lightweight healthbar mod.
3. **Darktide 1.14.1 compatibility.**
4. **Correct information.** Health, damage, DPS, DoT and debuff values match the game's own rules.
5. **Nothing lost.** Every feature and setting stays; an unavoidable migration is documented and tested.
6. **The open issues:** #252, #157, #159, #158, #160, #191 and #192.
7. **Maintainability** after future game patches.

### Performance targets

Gabe's benchmark of 2026-11-18 measured Healthbars 26.10.24 at 144 / 577 / 1765 µs of extra CPU time per frame with 8 / 30 / 80 enemies, healthbars only [measured, external]. The targets for a comparable healthbar-only scene:

| Enemies | Target | Stretch |
|---|---|---|
| 8 | ≤ 30 µs | ≤ 15 µs |
| 30 | ≤ 100 µs | ≤ 40 µs |
| 80 | ≤ 250 µs | ≤ 100 µs |

In the locally reproduced 80-enemy scene the cost must drop by at least 75 % against 26.10.24, preferably by 85 %. The [performance report](healthbars-performance-report.md) defines the scene and the metric.

## Starting point

- **26.10.24** draws every tracked enemy's bar as a vanilla world marker with a 39-pass widget, and runs its update function for every live marker in every frame, whether the marker shows anything or not [source]. The cost model is in the performance report.
- **PR #352** (open, not yet run in game) skips empty text passes and fully transparent widgets, rebuilds indicator slots only when they can change, caches settings, and removes per-frame tables. Its author measured 43-59 % less Lua time in an offline bench that runs the mod with the game's real HUD code, with draw calls identical to 26.10.24 [measured, external]. It leaves the world-marker system's own per-marker cost, which is about half of what remains in its heavy scene [measured, external].
- **Darktide 1.14** rebuilt the boss health HUD (up to six bars), added the Sister Novitiate and her Sanctification damage over time (`holy`), and changed buff stack caps [source]. Details are in the compatibility report.

## Design

### Shared core

These parts serve both renderer options below.

1. **Settings.** PR #352's settings cache stays the single cache. It is extended to the boss indicators and to the hot paths in `Healthbars.lua`, and also cleared when settings are reset, when the mod is enabled, and when the game state changes (the Psykhanium flags depend on it).
2. **Status engine** (`HealthbarsStatus.lua`). A data-driven registry replaces the per-indicator poll functions:
   - Each indicator lists its buff templates or keywords explicitly, so Sanctification (`holy`) is never counted as Burn although both carry the `burning` keyword (`scripts/settings/buff/weapon_buff_templates.lua:3135`) [source].
   - Values come from the game's buff templates where they are static, combined by stat type like the game does: since increment 7 the engine reads them from `BuffTemplates` when it loads; increment 6 kept 26.10.24's literals so its output stayed comparable.
   - One pass over an enemy's buffs per poll, with no buff or extension objects kept between polls.
   - Per-enemy state is preallocated, and change detection is allocation-free, so slots are rebuilt only when something changed.
   - Polls are spread over frames instead of running in lockstep.
   - Overhead healthbars and boss bars share the engine.
   - A tool lists damage-taken, rending and DoT buff templates the registry doesn't track, to check after each game patch.
3. **Layout** (`HealthbarsLayout.lua`). Width-aware slot geometry and packing for the overhead grid and the boss rows, which the width setting (#191) needs.
4. **Timer model** (#157, #159). One model per buff instance, using `buff:duration()`:

   | Case | Host | Non-host client |
   |---|---|---|
   | Effects that expire after a fixed time | exact | exact while the stack count is below the point where refreshes stop being sent; hidden at or above it, after the client copy has finished, and after a hot join |
   | DoTs that drain one stack per tick (Bleed, Chordclaw Bleed, Burn, Warpfire, Toxin, Phosphor Burn) | end of the current window, then the first tick after it plus one interval per remaining stack | estimate: remaining window plus one interval per stack |
   | Sanctification (`holy`) | about one second per stack | about one second per stack |
   | Electrocuted, Weapon Malfunction, Melee damage taken, Soften Them Up | exact (longest instance) | presence only |
   | Effects without a duration | hidden | hidden |

   A timer is never shown as 0 while stacks remain; it is hidden when the remaining time is unknown.
5. **Testability.** New modules take their dependencies through an `init` function and don't `require` game scripts at file scope, so the unit tests can load them. Settings migration and package handling move into testable functions. The mod checks the private game fields it relies on and turns off only the affected feature, with one log line, if a patch removed one. For the buff fields the status engine reads, the check runs at its first poll and at the first buff it reads, as there is no buff extension to look at before (increment 6); the other private fields are not checked yet (compatibility report 9.3).
6. **Lifecycle.** One teardown path for unloading and disabling. Boss bar widgets are tracked and hidden on the player's own and the spectator HUD. The resync after a reload walks the health system's units, skips dying ones, and starts from their current damage, so a reload doesn't show fake kills or DPS. Dead code goes, Animation Events callbacks register once, and localized texts are read when used.
7. **Health correctness** (its own commit and changelog line). A kill counts the unit's own max health, read once, instead of the breed's base value; both health extensions already cap the damage total at the unit's health (`scripts/extension_systems/health/health_extension.lua:98-100`, `husk_health_extension.lua:75-79`) [source]. The DPS report spans first damage to death in main time, so it also counts time in which the HUD hides the world markers, and only damage dealt while the marker existed.
8. **#252 package ownership** (adopted from PR #361 by Vansinnet).
   - `Healthbars.mod` keeps declaring the icon packages. `Healthbars.lua` takes one more reference to each, with the reference name `"Healthbars"`, and keeps the load ids in `mod:persistent_table`.
   - A reloaded instance finds the ids and takes no new ones, so DMF's own references can come and go on a reload while every package stays loaded; nothing is released mid-session.
   - Icons are not held back until the packages report loaded: after a reload the packages are already loaded and adopted, and at game start they finish loading long before the first enemy appears [expected].
   - The first reload after updating from 26.10.24 still runs the old release once; a game restart after updating avoids it.
   - Radar and DMF are not changed; a proposal for them goes into the compatibility report.
9. **Hook policy.** Each optional hook is registered once, when its feature is first turned on, and enabled or disabled with the setting. Boss bar hooks are registered at load. The attack-report hook is needed only for a client's damage-number colours: the host reads weakspot and critical hits from the health extension, and a client's info label gains nothing from it. The stagger hooks are needed only for the `Stagger` indicator.

### Renderer decision (gate R)

The first in-game test session measures, in one scene (80 passive enemies 10-20 m ahead, healthbars only):

- 26.10.24;
- PR #352;
- the world-marker system's own cost per Healthbars marker on top of PR #352;
- a variant with every bar forced visible.

The rule, agreed at that session: if the marker-based path can't get 85 % below 26.10.24 (its floor alone is above 15 % of the baseline), or the forced-visible variant misses the target, the renderer becomes Path R; otherwise Path M.

**Decided at checkpoint A (2026-12-11): Path R.** The floor passed: with every marker out of range, #352 costs 6.6 % of 26.10.24, about 2.4 % without Healthbars' own update. The forced-visible scene did not: 2,681 µs on #352 against the 250 µs target for 80 enemies, because a world-marker widget costs about 28 µs per visible bar (performance report, 7.2 and 7.4). R1 was built next, before increment 6 (status below). Checkpoint B measures it against the forced-visible target before anything is removed; if it misses, the work falls back to Path M.

**Path R — a Healthbars HUD element instead of world markers.**

- A single HUD element registered through DMF. It keeps today's game-mode and Psykhanium behaviour and today's vanilla damage-indicator suppression. Like the world markers, it shows no bars while spectating.
- Enemies become candidates when their health extension is created, or when a HUD is created (a scan of the health system, from each enemy's current damage). A candidate becomes a record, which may show a bar, when its health or shield changes, and goes back to being a candidate a second after it has nothing left to show. R3 adds tracked debuffs and stagger as changes.
- Health is read only where something can change: a candidate when an attack report or a death names it, and in a sweep at least every 0.2 s for changes without a report; a record every frame on the host, where a read is a Lua field, and on a client every 0.1 s and in a short window after each report.
- Bars are placed with the world-marker element's own engine calls (reach, behind the camera, frustum, screen position), so they land where the markers do.
- Line of sight uses its own bounded raycast budget, with the vanilla filter and fade speed. A new bar waits for its first result instead of fading in through a wall.
- Drawing goes straight to the renderer with shared per-frame colours and sizes, honouring HUD scale, alpha and render pass. It looks the same as today: an offline check runs the game's own world-marker element next to Path R's draw and finds the same draw calls.
- Built behind a development flag in steps: bars, records and line of sight; numbers, DPS and label; status grid. The last step switches it on and removes the world-marker template.

**Path M — world markers on top of PR #352.**

- Idle markers sleep at element level, so the world-marker system skips their projection, drawing, line-of-sight queue and sort; a woken marker refreshes line of sight at once.
- An always-run tier keeps line-of-sight progress, the shield trigger, bar animation while health changes, and removal of dead units when not drawn.
- Leaving markers unregister their widget names and clear per-unit caches.
- Per-marker layouts with only the passes the enabled features need, with the full layout as the protected fallback.

### R1 status: built behind the development flag, measured in game at checkpoint B

R1 (bars, records and line of sight) is on the branch, up to `3ef23e3`. It ran in the game at checkpoint B (below). With the flag at its default the world markers draw the bars as before: every R1 commit recorded draw calls byte-identical to its parent's in the offline bench. R1 has no changelog entry.

- **The flag.** `mod:persistent_table("dev").renderer`, `"markers"` (the default) or `"r"`. It survives a hot reload and is never saved, so a game restart always comes back to the world markers. `get_mod("Healthbars").dev_set_renderer("r")` (or `"markers"`) switches it for the session, also mid-fight; the in-game harness has a `renderer` condition for it. Nothing in the mod calls it.
- **Files**, in `Healthbars/scripts/mods/Healthbars/`:
  - `HudElementHealthbarsOverhead.lua`: the HUD element, which forwards to the runtime;
  - `HealthbarsRuntime.lua`: registration, attach and detach, intake, the settings snapshot, the development knobs and the counters;
  - `HealthbarsRecords.lua`: candidates and records, health reads, the visibility window, fades, death and removal;
  - `HealthbarsSight.lua`: line of sight;
  - `HealthbarsDraw.lua`: placing and drawing the bars.

  `HealthbarMarker.lua` gives both renderers the bar's look through `template.get_bar_style()`.
- **What R1 draws:** the bar with its ghost, background, end cap and shield line, and the world markers' visibility window, fades, line of sight, post-kill display and removal. Not yet: damage numbers, the DPS report and the info label (R2); DoT and debuff icons, and debuffs or stagger keeping a bar visible (R3).
- **Decisions in R1.** Each can be changed later in a commit of its own.
  - Bars are placed with the world-marker element's engine calls, not projected in Lua.
  - Each record runs the game's own `HudHealthBarLogic`, so the bar animates exactly as a marker's does.
  - Every new bar, also after the player's own hit, stays hidden until its first line-of-sight result, about two frames, instead of fading in through a wall. The player's own melee and ranged hits get the first ray. A result younger than 1 s is reused when a bar comes back; an older one hides the bar until a new result.
  - Today's quirks stay, so the tests can prove parity: after a hit during the fade-out the bar fades out and then pops back to full; a thin ghost sliver can stay on a bar; with post-kill 0 and the DPS report off, a dead bar flashes for two frames.
  - Bars beyond the 30th share the top draw layer, as today. Spectating shows no bars, as today.
  - A candidate killed with nothing for R1 to draw is released at once.
- **Checked offline:** the records against the real marker's update function, bit for bit, over a matrix of post-kill, DPS, show-bar, per-enemy and Psykhanium settings and random fights; the draw against the game's world-marker element over 1,152 frames of render settings (127,582 draw calls, no difference); the bench's fight drawn by both renderers, equal except where the design differs; no Lua allocation per frame, host and client. Offline, R1 takes 82 % less Lua time than the world markers in the heavy fight (performance report, 7.9) [measured, offline].
- **Expected in game:** about 175 µs per frame for 80 forced-visible bars, against the 250 µs target [expected]; the cost model is in section 6 of the performance report.
- **Measured at checkpoint B (2026-12-11):** 310 µs per frame for 80 forced-visible bars (update 147, draw 163), so the R1 gate is missed by 24 %; 11 µs with 80 undamaged enemies; the world markers cost 3,036 µs in the same scene. The model took the game's Lua to run at the offline speed; it runs at about a third of it. Path M cannot reach the target either, so the plan's fallback is the maintainer's decision (performance report 7.10).
- **After the optimizations (2026-12-12):** 232 µs with 80 visible bars (update 89, draw 143), so the R1 gate passes, 7 % under 250 µs; the world markers cost 3,122 µs in the same run. The frustum test on the pixel agreed with the engine's in 969,978 checks (performance report 7.10).
- **Next, checkpoint B:** the R1 gate first (regression test R-03); if it misses, Path M by the rule above, and R1 stays behind the flag until it is removed. Then R-00 to R-15. Open points for B:
  - the engine cost of `Camera.inside_frustum`, the one call of R1 not measured yet (R-00);
  - whether a client's attack report arrives within 0.35 s of the health change it reports [hypothesis] (R-04; the harness needs a counter for it);
  - whether colours and sizes shared by the bars of one frame draw correctly (R-15);
  - one element and one attach after a hot reload (R-10).
- **A lever for B,** if the gate misses: skipping `HudHealthBarLogic:update` for a settled record whose health has not changed gives the same bars and saves about 14 µs per frame at 80 bars. R1 calls it every frame, as its design says; the change needs the maintainer's agreement.

### Increment 6 status: built, checked offline and at checkpoint C

Increment 6 is on the branch in nine commits: eight from `523149b` (the test harness) to `c96fb03` (this section), then `bfe4d7a`, a unit test that the marker file's indicators allocate nothing per frame. Checkpoint C ran it in the game with increment 7 (below).

- **Files**, in `Healthbars/scripts/mods/Healthbars/`:
  - `HealthbarsStatus.lua`, the status engine: the 15 indicators as data (their buff templates or keywords, a combining rule, a text per display mode, font, alignment and colour), the settings resolved once per change, one pass over an enemy's buff list per poll, change detection without strings, and what each indicator shows, from cached texts;
  - `HealthbarsLayout.lua`: the slots' ids, positions and packing, and the writers that put a status into a marker's or a boss bar's slots.

  `HealthbarMarker.lua` lost its own indicator code and went from 2,819 to 1,487 lines.
- **What players see** stays the same: the same indicators with the same values, texts, colours, fonts and places, on the healthbars and on the boss bars [measured, offline: the checks below]. The only intended change is when: each marker now polls at its own phase and exactly every 0.1 s, so enemies spawned together no longer poll in the same frame, and an indicator can appear, change or go up to 0.1 s earlier or later than before. Two smaller timing details belong to the same change: a marker's poll timer starts when it first has an indicator to look for, and stops while it has none [source].
- **The development flag** `mod:persistent_table("dev").status_schedule`: `"legacy"` brings back the old cadence after a reload, for comparisons; never saved. The offline bench sets it with `schedule=legacy`.
- **Field check and audit.** The engine checks the buff fields it reads at its first poll and turns off only the indicators that need a field missing with its getter, with one log line per field. `tests/Healthbars/tools/audit_buffs.lua` lists the game's DoT, damage-taken and rending buff templates the indicators do not track, for review after each patch (regression test UT-17); its first run on 1.14.2 finds every missing source the compatibility report names (section 6).
- **For R3.** Path R reaches the one engine the marker file loaded through `template.get_status()` (the engine and the layout) and `template.get_settings_revision()`; it must not load `HealthbarsStatus.lua` again, which would make a second engine. A status state is a plain table its owner keeps (`Status.reset_state` reuses a pooled one), `Status.step` is the due-poll action, and `Layout.pack_overhead`, `Status.present` and `Status.mark_shown` give a renderer without widgets everything the slot writer writes (a test checks this).
- **Checked offline:**
  - ddf28d8's marker file runs as an oracle next to the new one on one stand-in buff extension, forced to poll in the same frames, and both are compared after every frame (content, styles, visibility and what every pass would draw) over every indicator in every display mode, combinations, settings changes, lifecycle, breeds, Stagger, boss bars and 600 seeded random fights;
  - the draw-call recorder gives byte-identical recordings to ddf28d8's for every commit at the legacy schedule, and for the healthbar-only config at either schedule;
  - planted defects in the oracle, the engine, the layout and the marker file are all caught;
  - polls allocate nothing, and neither do 1,000 frames of 30 markers' and 3 boss bars' indicators through the marker file (polls, slot writes, quiet frames); 30 markers made in one frame poll at most 6 to a frame at 60 fps [measured, offline].
- **Cost, offline:** a poll of an enemy with 12 buffs went from about 24 to 5 µs and from 5.3 KB to nothing allocated; the heavy fight with indicators takes 5-9 % less Lua time per frame than `ddf28d8` (median), most of the frame being the world markers' own work; the staggered schedule polls 17 % more often at 60 fps (performance report 7.11) [measured, offline].
- **Checkpoint C, first session** (2026-12-12, `306816e`, the Psykhanium as host; numbers in performance report 7.12):
  - every increment 6 host status row of the session passed, except the time of Chordclaw Bleed while its last stacks drain and of Phosphor Burn before its removal at the next tick, which waits for increment 14 (ST-CCB-H, ST-PHB-H, now D1); ST-ELC-H lacks a Psyker's own channel; Sanctification is increment 13's (ST-SAN-H); the increment 7 rows are below. Markers of enemies without indicators hold no icon, so no placeholder is drawn (ST-NIC-H) [runtime];
  - each feature alone costs nothing measurable while idle (PF-07, partial) [measured];
  - with 12 effects on each of 30 enemies, the staggered schedule removes the legacy schedule's 0.1 s spikes (the world-marker update's P99 971 → 536 µs) for 6.7 % more polls per frame and 4.3 % more per second, with no measurable allocation and no getter fallback; drawing the 360 indicators, not polling them, is most of the cost (PF-10, partial) [measured];
  - the boss indicators' state goes with each boss target when its encounter ends (MEM-06, partial: no kills) [runtime]; their per-frame cost, about 180 µs with 6 bosses for packing, writing and drawing them together, of which increment 8 makes the writes change-driven (PF-17) [measured];
  - not run: the slot dump against ddf28d8 (that build would have to be deployed; the offline oracle covers it), Recolor Boss Health Bars on and off (the session ran in the minimal load order, without Recolor, so CMP-05 and CMP-06 stay open for the second session), and PF-13 (D2).

### Increment 7 status: built, checked offline and at checkpoint C

Increment 7 is on the branch in ten commits: `d31c2f4` (the test fixtures' stat values and new templates), `fbc4c45` (dead sources and the keyword fallback removed), `607420e` (values from `BuffTemplates`), then one commit per behaviour change, `277d1ce` (Enfeeble), `9982ad5` (Remote Detonation), `d29b521` (the Mortis next hit), `50ea4dd` (the Icon of Purity) and `9a42b35` (the Hive Scum stacks), the commit with this section, the audit review and the documents, and a review fix: a source with `max_stat_stacks` but no `max_stacks`, which a poll cannot read, or a Melee damage taken source that stacks, which its rule counts once, now turns off with a log line instead of counting wrongly (neither happens on 1.14.2). Checkpoint C ran it in the game.

- **What players see:** the changelog lines below. `Increased damage taken` counts each Enfeeble effect, Remote Detonation's shock, the Icon of Purity against monsters and captains and the Mortis next-hit debuff. Brittleness also counts the Hive Scum passives' stacks, which no talent tree of 1.14.2 places, so players cannot get them yet (no changelog line). Nothing else changes: every other value, text, colour and place is as before [measured, offline: the checks below].
- **Values from `BuffTemplates`:** `HealthbarMarker.lua` hands the game's `BuffTemplates` to the status engine, which reads each source's value, stack cap and duration once when it loads, combined per stat type as `Buff._calculate_stat_buffs` does. A source whose template or stat a patch removes, or whose stacks the indicator could not count, turns off alone, with one log line; on 1.14.2 every value equals 26.10.24's literal and the log is clean [measured, offline: `tests/Healthbars/tools/status_values.lua` against the 1.14.2 scripts, regression test UT-30]. The registry holds template names only.
- **The Icon of Purity:** the engine calls the template's own switch function at each poll that finds the buff, so on the host it shows × 1.30 within 10 m exactly as the game counts it; a client's copy of the buff has no `source_unit`, so clients show × 1.15, as their own stats do (compatibility report §6) [source]. Without the buff's template data or context fields a patch would make it count × 1.15 everywhere, with one log line.
- **Dead code removed:** the two stat names listed as Skullcrusher and Thunderstrike sources, the Electrocuted single-keyword fallback (a patch without the game's keyword group now turns Electrocuted off with one log line), the strongest rule's unused default and the once-per-group multiplier.
- **Audit:** the 114 candidates on 1.14.2 are reviewed; 5 are tracked now, and the other 109 are in `tests/Healthbars/fixtures/audit_review.lua` with their class, so a patch with a new candidate fails UT-17 until it is reviewed. What stays open is in the compatibility report's §6.1.
- **Checked offline:**
  - ddf28d8's marker file still runs as the oracle, now with five intended corrections applied to its text in memory (Enfeeble per template, the shock, the next hit, the Icon of Purity with literals 1.15 and 1.30, the Hive Scum stacks); everything else must stay equal, and a test shows each correction is needed (without it its scenarios fail);
  - new scenarios for each source, the Icon of Purity's tiers through context events on a boss bar with raw fields and through getters, 600 seeded fights; planted defects in the engine and the oracle for each source are caught;
  - values worked out by hand (regression test UT-10), the signature's percent guard over all 3,386,879 reachable Increased damage taken values (up to 8,451 %), and no allocation per poll with the new paths (the Icon of Purity near, the shock, two Enfeeble templates);
  - the draw-call recordings stay byte-identical at both schedules for every commit, and Path R's draw parity has 0 differences.
- **Cost, offline:** the heavy fight with indicators within the runs' spread of `92f9cc5` (three interleaved runs: 394-401 µs against 397-406 µs mean per frame), and a poll of an enemy with 12 buffs still about 6 µs with nothing allocated [measured, offline]. The Icon of Purity adds one call into the game's function per poll, only for enemies that carry it; on the host that call does the 10 m distance test (two `Unit.world_position` calls), on a client it returns × 1.15 at once [source].
- **Checkpoint C, first session** (2026-12-12, host): ST-ENF-H, ST-RDT-H, ST-NXH-H, ST-HSB-H and ST-REG-H passed; the 40 sources the game's templates give equal the fixture [runtime]. ST-IOP-H is partial: with scripted sources the Icon of Purity shows × 1.30 within 10 m of its source and × 1.15 beyond, and a real icon planted 3.8 m from a Plague Ogryn gave × 1.30 while the Sister stood more than 10 m away, so the distance is measured from the icon, not from the Sister [runtime]; the real icon beyond 10 m is still to be checked. The client rows run at D2.
- **Open:** the README's indicator table (the Skullcrusher and Thunderstrike fallbacks, the source lists) is rewritten in increment 19.

### Increment 8 status: change-driven writes and bars 3-6 built, checked offline and in the game; the top bars' adaptive layout built (8e), checked offline, not run in game

Increment 8 is on the branch in twelve commits before the one with this section: `6098147` (tests on the game's own boss health element), `b35f689` (boss bars in the offline bench, and the in-game harness's boss operations), `14b12ac` (the update hook returns at once while the boss HUD is inactive), `a01ea4e` (the indicators written only when they change), `f416cd6` (bars 3-6), and the fixes of two reviews: `8847e4a`, `ec9a72e`, `af97c31` and `7c0f72c` (test gaps, the harness's A/B, the bench's boss scene run by the tests, a comment, two tests the garbage collector could fail), then `3fc4893`, `d439ed4` and `c02174c` (the on-demand widget's geometry pinned by a test, the order of its checks, a flaky allocation test). After `d439ed4` the mod's code changed in `017dbe2` (a comment), which checkpoint C's second session ran in the game (below), in `a84dd64` (hidden widgets parked, below), and in 8e on top of it: the third part of the increment, the top bars' indicators clear of the 1.14 boss name, in the adaptive layout the maintainer chose after that session's screenshots (below). Parking and 8e have not run in the game.

- **What players see:** the three changelog lines below. Bars 3-6, which Darktide 1.14 shows from the third boss on, show their boss's DoT and debuff indicators in one row of up to 8 directly above the bar, DoTs first, as the lower rows of Recolor Boss Health Bars already did. On the top bars the two rows stay while they end left of the boss's name, which 1.14 put between them; otherwise the same indicators move into one row above the name, DoTs first, from the bar's left end: all of them over the single bar, up to 10 over each of two (8e, below; compatibility report §5.2). Everything else is drawn as before, apart from when a change shows, by up to 0.1 s, on a boss that moved up from bar 3; the recordings with bosses differ from `a84dd64`'s only in the top bars' indicator positions [measured, offline: the recordings below].
- **The write rule** (`a01ea4e`). Before, every shown boss bar's 16 slots were emptied and its indicators written again in every frame. Now `Layout.apply_boss` writes a widget only when it does not hold its state's last write with the current settings and row mode [source]:
  - each write gets a stamp, kept on the state and, in a table with weak keys, per widget, so a boss that moved to another bar (a re-sort, an end and a promotion, another mod's removal, 1 ↔ 2 bars) or came back after it changed elsewhere is written again;
  - the settings key is the status engine's count of settings resolutions, read after the refresh and the poll, so a new settings revision, the Psykhanium's full-debug flag and the field check's own resolution all write again;
  - a hide and a new widget leave the widget marked unwritten; a write marks it unwritten first and records itself last, so a write that throws leaves the bar drawing nothing, and the next frame writes it again;
  - the status state has the stamp from its creation, and the writer shows or hides the widget itself.

  A bar in a frame without a change makes 6 Lua calls and about 25 table reads, writes only its poll timer and nothing into the widget; its poll every 0.1 s is as before (performance report 3.8) [source].
- **Bars 3-6** (`f416cd6`). Vanilla makes the widget groups of bars 3-6 on demand, with only a health and a toughness widget. The update hook gives each of them an indicator widget of Healthbars' own (`healthbars_indicators_dynamic_<k>`), once for the life of the boss element and only while the indicators are shown, built from one definition per load: the on-demand bar's width, centred on its node, and a mark in the widget's content. It sits on the bar's node at the bar's offset, copied, and follows the bar when vanilla lays the bars out again (a `hook_safe` on `event_boss_hud_update_dynamic_bar_anchors`, for marked widgets only). Groups that carry a widget already, Recolor's copies of the static bars, are left alone. Without the game's on-demand bar width or node nothing is made and nothing is logged. With the setting turned off the widgets stay, hidden and parked out of their groups (below), until the HUD is rebuilt (compatibility report §5.1) [source].
- **Parking hidden widgets** (after checkpoint C's second session). A boss bar's indicator widget that shows nothing is taken out of its bar's widget group, so vanilla's draw, which walks every widget of a drawn bar's group, no longer reaches it; it goes back into the group when its write shows something. The update hook places each bar's widget after its write, writing the group only when that changes; a new on-demand widget starts parked; the teardown hides and parks every widget. Parked widgets live in a persistent table with weak keys (the groups), so a disabled mod leaves them parked, the next load after a reload finds them, and a group goes with its element. Only the update hook and the teardown park, so a boss element made while Healthbars is disabled keeps its built-in widgets in its groups, walked as before, until the mod is enabled again [source]. The in-game harness's `boss_dump` lists them as `parked`. Checked offline: every drawn bar's widget is in its group exactly while it shows something, after every frame of every boss test; a new test covers a boss without an effect, the anchor event, the setting, disable and enable, and a reload while parked; parked widgets go with their element after a HUD rebuild; variants without parking, with strong keys, with the anchor hook or the creation not parking, each fail a boss test; the draw-call recordings stay byte-identical; the boss element's draw falls by 5-11 µs in the bench (performance report 7.13) [measured, offline]. In the game, about 17 µs per hidden widget, up to about 100 µs at six bosses with the setting off (7.14) [expected]; the next session measures it.
- **The update hook stays** (`14b12ac`). Healthbars keeps its `hook_safe` on `HudElementBossHealth.update`: no other driver writes after vanilla's update, another mod's removals and the creation of on-demand groups and before the draw, with DMF's protection and lifecycle. It now returns at once while the element is inactive (no boss), and only an active element replaces the one the teardown reaches [source]. The alternatives were rejected [source, inferred]:
  - a logic pass in the indicator widget: the widget knows no target, an error in a draw is not caught, widgets made before a reload keep the old load's function, and DMF cannot disable it;
  - `mod.update` with hooks on the encounters' start and end: DMF runs it at the start of the frame, before the boss extensions and the HUD, so after another mod removes a target the old indicators show for a frame, and groups made later in the frame wait a frame. It is the fallback;
  - registering the hook at the first boss: from then on the same cost as now, for the rest of the session;
  - an `update` of the boss element's own: UIThrottle treats an element whose instance has its own `update` as overridden and leaves it unthrottled, and it wraps elements as the HUD adds them, so depending on the order this would either switch UIThrottle off for the boss element or drop UIThrottle's wrapper (compatibility report §8.5).

  What remains is DMF's wrapper around the hooked update: a table and, without another mod's normal hook on the method, a closure per call, about five GC objects per frame per boss element, with or without a boss and with the setting off [inferred]. NumericUI, Recolor and BossHealthFix hook the same method, so any of them brings the same wrapper [source: compatibility report §8.3, §8.4, §8.7]. Checkpoint C measures it (`boss_kb` with no boss, PF-17); if it is more than noise, the fallback replaces the hook. A proposal for DMF is in the compatibility report (§3.6).
- **Checked offline:**
  - `tests/Healthbars/test_boss.lua` runs the indicators on the game's own boss health element with its definitions and settings, with stand-ins only for managers, units and extensions: after every frame each bar the element draws shows its own boss, and its widget holds what a fresh write of that boss's state gives. It covers starts, re-sorts, ends with a promotion, an eviction, BossHealthFix's removals, 2 → 1 → 2 bars, 12 Recolor-like bars, the setting, the Psykhanium flags, disable and enable, a reload, a HUD rebuild and the spectator HUD; each trigger of the write rule writes each affected bar once, and quiet frames write nothing; a write that throws; bars 3-6 (made once, where a definition for the on-demand width puts them, following their bars, reused after a reload, none without the width or the node); no allocation in the update handler over 1,000 frames after a warm-up; and the offline bench's boss scene as a script. It needs the game source [measured, offline].
  - ddf28d8's marker file still runs as the oracle, now also with boss targets on units of their own that trade the bars (a new scenario group, H, with bars 3-6's widgets), with no new oracle correction (increment 7's five stay applied), over every scenario and 600 seeded fights. Planted defects in the write rule are caught: a moved target, a poll's change, the settings key, the row mode, a hide, the stamp, and the key read too early or constant [measured, offline].
  - `luajit -bl`: no table, closure or string built in the update hook, in `update_vanilla_boss_indicator` or in `Layout.apply_boss`'s early path; a test checks it [measured, offline].
  - The draw-call recordings (heavy fight, 600 frames, four configs) of every commit up to `7c0f72c` are byte-identical to their parent's, from `b35f689` on also with six bosses (`boss=6`), and Path R's draw parity has 0 differences throughout. From `f416cd6` on, the recordings without bosses stay byte-identical. With six bosses they add bars 3-6's indicators, and without those lines 19 of the 1,200 recorded frames (600 warm-up and 600 measured) still differ (28 in `full_alt`), all on bars 1-2: a boss that moves up from bar 3 brings the state it polled there, so its polls keep their 0.1 s phase where before a new state polled at once, and a change shows up to 0.1 s earlier or later. A scratch variant that polls again at that move gives byte-identical recordings [measured, offline]. Recordings with six bosses compare against `f416cd6`'s from now on.
  - The in-game harness's boss operations (`boss_dump`, `boss_names`, `boss_grudge`, `boss_force_writes`, the update and the draw timed apart, `boss_kb`, `boss_writes`) are tested offline only against `test_bench.lua`'s fakes; checkpoint C's second session used them in the game (performance report 7.14). 8e adds `name_width` to `boss_dump`'s bars and `min_x`, where the drawn name starts in its box, to `boss_names`, also tested only against the fakes.
  - **8e, the top bars' adaptive layout** [measured, offline]: `run.lua` 336 passed, 0 failed (319 before), and `check_globals.lua` ok.
    - `test_layout.lua`: the rule at its edges (both bars' left ends, k from 1 to 8, the edge keeps the rows and half a unit less moves them, the caps 10 and 16); every one of the 2^15 sets of indicators against an oracle that works from the slots' rectangles alone, with two caps and four name positions; the writer without widgets and its model with the row keys (the model remembers each widget's last layout through hides, and holds the capacity of 10 as a literal); a new test that each row key writes once and that every write puts all 16 slots where its layout has them, bit for bit back to the definition's two rows; no allocation in the packers and writers with every row key and the cap.
    - `test_boss.lua` (14 new tests), on the game's own boss element with names of given widths: after every frame no placed indicator meets the name's box, and the indicators are above the name only when the two rows would reach it; narrow and wide names; the layout following the bar (2 → 1 → 2 bars); one measurement per target, text and font size (re-sorts, BossHealthFix's removals, bar 3 and back, the setting, a reload, a HUD rebuild) with the update's renderer; a font size change; no renderer; failed measurements (a throw with one warning per load, NaN, nil, a negative width, 640 and 700 px); the name elsewhere (its y, its node, the health widget alone moved down, the indicator widget alone moved right, an offset that is not a number); no measurement while the name is not at −48 or not on the widget's node; a group moved as a whole by non-integer amounts (no write, no measurement); a changed name text; the spectator element; Recolor-like groups; an update interval as UIThrottle's; the quiet-frames test and the allocation test with names and the renderer (0 bytes over 1,000 frames, one measurement per target that reached a top bar, none in the measured window).
    - `test_load.lua`: `boss_name_left`, `Layout.boss_name_mode` and `place_boss_slots` have no `TNEW`, `TDUP`, `FNEW` or `CAT` in their bytecode.
    - Planted defects, 22, each caught by the suite: the margin 0; `<` for `<=`; the count of all placements for the longer row's; no cap; positions set only for placed slots, or only above the name; the early return comparing only `== true`; the cache without the font size, or bypassed; the key on single-row bars; the row at −61; the widgets' x offsets ignored; no wrap check, or one at `<= 640`; the failed-measurement record set only after the measurement; the name-y or node check removed, or run after the measurement; the y check without the health widget's own offset; the offsets added in the design's original order; the cap from `SLOTS`; the NaN guard removed.
    - The draw-call recordings (heavy fight, 600 frames, `bars`, `debuffs`, `full` and `full_alt`) against `a84dd64`'s: without bosses byte-identical. With `boss=6`, whose top bars are always the two double bars (bars 3-6 are unchanged; the bench's Plague Ogryn name is 495 px wide with its stand-in font metrics), 930 of the 1,200 frames differ in every config, frames 1-270 are identical, and a script checks that each changed line is exactly the predicted move into the row above the name (1,693 moves of a bar's indicators per config), that every other draw is the same and that the draw calls per frame are unchanged. With `boss=1` (the single bar) 450 frames differ, frames 1-360 are identical, and a bar moves exactly when its longer row holds 3 or more icons.
- **Cost, offline** (performance report 7.13) [measured, offline]: with six bosses in the bench's heavy fight, the write rule takes about 4.5 µs per frame off the boss element's update (Healthbars' share from about 8 to about 4 µs) and its writes from 1.41 to 0.02 per frame. Bars 3-6 add about 3-3.5 µs of update and 42-51 µs of draw per frame; two fifths to half of that draw is a fixed part per on-demand widget, whose passes vanilla's draw walks even while it is hidden, and the rest about 3-4.6 µs per shown indicator.
- **Expected in game** (performance report 7.13) [expected]: at six bosses with 12 effects each, about 680 µs for the boss element against 516 µs at `306816e`, plus the on-demand widgets' fixed part. The indicators on bars 3-6 are the feature's cost, paid with the setting on and three or more bosses. With one or two bosses the element gets slightly cheaper. Measured (performance report 7.14): 745 µs at six bosses, 397 with the setting off, 828 with every shown widget written in every frame; 155 µs with one boss and 281 with two, against 184 and 330 [measured].
- **The top bars' layout (8e).** On the top bars Healthbars' two rows sit 61 and 32 px above the centre of the bar's node (the drawn bar is 13 px above that centre), and since 1.14 the boss name is centred 48 px above it, between them; the lower row also covers the left of a captain's Toughness bar, as it did before 1.14 (compatibility report §5.2) [inferred]. The increment's design put the top bars' indicators into one row above the name, from the bar's left end, up to 16 over the single bar and 10 over each of two. Since then [source, inferred]:
  - Mission objectives with a progress bar open one at the top centre: at 1080p and HUD scale 100 %, its bar at about y 6-18 and its text at about 29-51, x about 560-1360 (`scripts/ui/hud/elements/objective_progress_bar/hud_element_objective_progress_bar_definitions.lua:9-60`; `scripts/extension_systems/mission_objective/utilities/mission_objective_base.lua:170`). A row above the name (about y 11.5-36.5, as 8e built it) would cover its bar and its text; today's upper row (about 27-53) meets only the text, on the right top bar with two bosses (FT-13), not on the single bar (FT-12), and vanilla's own name meets it too.
  - In Expeditions the compass sits at about y 15-70, x 505-1415 (`scripts/ui/hud/elements/player_compass/hud_element_player_compass_definitions.lua:7-41`; `scripts/ui/hud/hud_elements_player.lua:129-142`).
  - The name's glyph top is inferred (about y 42), not measured: no boss screenshot was kept from checkpoint A, and `boss_names` gives the name's width and line height, not where its glyphs start vertically. A name that wraps grows up and down alike, as it is centred vertically in its node's box.

  The options: one row above the name, as designed; the two rows kept while they end left of the name, measured once per boss, and the row above the name otherwise; two rows below the bar for one boss and the row above the name for two or more; or today's rows with the overlaps documented. Checkpoint C's second session took the screenshots (FT-12 to FT-14, regression tests) [runtime]: with one boss the name sits between the rows, clear of both, and an objective's progress bar stays about 12 px above the upper row while its title overlaps vanilla's name; with two bosses the names (137 px for a Plague Ogryn) clear both bars' rows, but an objective's centred title overlaps the right bar's upper row; a captain's Toughness bar, drawn above its health bar, is covered at its left end by the lower row, as since before 1.14. Drawn boss names run up to about 340 px (captains up to about 270), and on the two top bars a row of k icons meets a name wider than about 313 − 58k px, 255 with one icon and 197 with two, from the icons' edges [inferred]; an earlier 288 − 58k took FT-13's icon centres for their edges and is withdrawn. **Decided (2026-12-13): the adaptive option.** The maintainer chose to keep the two rows while they end left of the name, measured once per boss, and to put the indicators into one row above the name otherwise; today's look stays wherever it works, and a moved row can still meet an open objective progress bar.

  **Built in 8e**, checked offline (above), not run in the game [source]:
  - **The rule** (`Healthbars/scripts/mods/Healthbars/HealthbarsLayout.lua`, `Layout.boss_name_mode`, `Layout.boss_row_slots`, `Layout.apply_boss`). On a top bar, a widget in the two-row mode (offset y 0), every write packs the two rows as before and keeps them while the longer row's last icon ends at least 4 px (the icons' own gap) left of the boss name's left edge. Otherwise the same indicators, in the same order (DoTs first, then debuffs), go into a single row, one row stride above the name's centre (y −77 against the name's −48 in the widget's frame), from the bar's left end, as many as the bar holds: 16 over the single bar, so all 14 there can be, and 10 over each of two, where the last debuffs are left out. Every write sets all 16 slots' positions, so a widget's layout follows from its last write alone. There is no hysteresis: a bar whose longer row crosses the edge switches at that write and back when it drops.
  - **The row key.** The write rule's row mode becomes a row key: `true` (another mod moved the bar into a lower row: one row near it), `false` (the two rows, no name known) or the name's left edge in the widget's frame. A new key writes once; a steady frame computes the same key and writes nothing.
  - **The measurement** (`Healthbars/scripts/mods/Healthbars/HealthbarMarker.lua`, `boss_name_left`, `measure_boss_name`). The update hook passes the update's renderer and the group's health widget on (`Healthbars/scripts/mods/Healthbars/Healthbars.lua:1526-1570`). The name's left edge comes from the health widget's offset and its name style's offset, relative to the indicator widget's offset, and from the drawn name's width: the target's `localized_display_name`, leading glyph included, measured with `UIRenderer.styled_text_size` in the name's own style, once per name text and font size, and kept on vanilla's target table.
  - **The bounds.** For a name centred over its bar, two rows of k icons per row stay while the name is at most 640 − 58k px wide on the single bar and 305 − 58k on a double bar (648 − 58k and 313 − 58k without the 4 px margin): 582 and 247 px with one icon per row, 524 and 189 with two [inferred]. With the measured widths, one boss keeps the two rows nearly always (a 340 px name up to 5 icons per row); on a double bar a name up to 131 px (a Daemonhost, 126) keeps them up to 3 icons per row, up to 189 (a Plague Ogryn, 137; a Beast of Nurgle, 159) up to 2, up to 247 (`renegade_captain`, 227; Daemonhost Gormaggoth, 234) up to 1, and a wider one (Rodin Karnak, 297; a named Pack Master, 340) never [inferred].
  - **The two rows stay** without a usable name: no name or name style; the health widget on another node (vanilla's anchor event on a Recolor group); the name not at y −48 in the indicator widget's frame (a patch, or another mod that moves only one of the two widgets), checked before any measurement; before the first update with a renderer; a measurement that fails (no `styled_text_size`, a throw, which logs one warning per load, or a width that is not a number of 0 or more), recorded as −1 and not tried again for that text and size; a name at least 640 px wide, its box's width, which wraps into two lines (none of 1.14.2's is expected to: the longest estimate is about 600 px, from character counts, not measured); a widget without the capacity field. The two widgets' offsets are subtracted first, so a group that another mod moves as a whole keeps its key exactly.
  - **Recolor Boss Health Bars.** Its top-line copies (offset y 0) follow the rule too: their names sit at y −48 in their own widgets' frame and meet their rows as vanilla's double bars do. Its lower lines keep the one row near their own bar. The maintainer excluded only the lower-line copies, so this reading is for the maintainer to confirm or veto at review (compatibility report §8.3).
  - **What remains** [inferred]: a row above the name meets an open objective progress bar (its bar and title) and, in Expeditions, the compass; a left bar's name wider than about 357 px reaches the right bar's kept two rows, for example a weakened Pack Master (estimated at about 435 px) beside a Plague Ogryn with two effects per row, and so does Recolor's group 4 name over group 2's rows; a DoT number shown without its icon (**DOT numbers only**) is centred in its 25 px box, so at the largest number size a three-digit number reaches about 7 px past the box, beyond the margin; while the two rows stay, the lower row still covers the left of a captain's Toughness bar. The README lists the first two, the switch between the layouts and the left-out debuffs among its known issues.
  - **Cost** (performance report 3.8, 7.13): a top bar's steady frame adds one Lua call and about 18 table reads, with no engine call and no allocation; each name is measured once per boss; a write sets every slot's position; the draw is unchanged. Offline, at six bosses, the boss element's update rises by about 1 µs (26.7 → 27.7 µs, median of three runs), more than the 0.5 µs expected, most of it the name rule's call path on the two top bars; its draw stays within the runs' spread [measured, offline].
- **Checkpoint C, second session** (2026-12-13, `017dbe2`, minimal load order, the Psykhanium as host; regression tests) [runtime, measured]:
  - Passed: FT-11, FT-13, FT-15 (a Twin's eviction through a priority stand-in), PF-17, MEM-06 with kills, ST-WPF-H, ST-DMT-H and ST-MDT-H, on a Plague Ogryn's healthbar, a built-in and an on-demand bar.
  - Partial: LC-06 (six HUD rebuilds, the last three mid-fight, with six bosses; "within an update" not measured), FT-12 (DoTs moving down without debuffs, and the Expedition compass, not seen), FT-14 (1 and 2 grudge marks and a Toughness bar on bars 3-6 not captured), ISS-252-3 (six reloads with three bosses, no crash, widgets reused; the indicators hidden during the reload not seen), and ST-ENF-H and ST-NIC-H (their boss-bar parts passed; the Crusher's and the range's healthbars not run on this build).
  - Not run: CMP-05, CMP-06, CMP-09, CMP-10 and CMP-13 (other mods in the load order, a restart each) and LC-13 (a private mission).
  - Found: a hidden indicator widget still costs about 17 µs of draw per frame on a drawn bar, as vanilla's draw walks all its passes (performance report 7.14); with the setting off that is up to about 100 µs at six bosses [measured], and about 34 µs already before increment 8 [inferred from measured numbers]. Built after the session: parking (below).
  - Measured: the hooked boss update allocates 0.16 KB per frame, with or without a boss, the setting on or off [measured]; that is DMF's dispatch around the hook, as Healthbars' handler allocates nothing [inferred, performance report 7.14]. Whether that is more than noise, and the hook makes way for the fallback, is the maintainer's call.
  - Corrected: ISS-252-2, ISS-252-4, ISS-252-6 and MEM-04 expected no `DMF/Healthbars` package reference, but the adopted #252 fix keeps DMF's (shared core item 8); the game holds one of each per icon package, unchanged over six reloads [runtime].

## Increments

One commit each; nothing is pushed until the work is reviewed. "Checked at" names the in-game test session that verifies the increment.

| # | Increment | Content | Checked at | Status |
|---|---|---|---|---|
| 0 | Baseline documents | This plan, the three companion documents, the unit-test runner and checks | — | Done |
| 1 | Bench tooling | In-game measurement harness; offline bench and draw-call recorder adopted from PR #360 (`scripts/bench/healthbars/`) | A | Done; in-game harness not yet run |
| 2 | #252 package ownership | PR #361 (shared core item 8), with tests | B | Done, not yet tested in game |
| 3 | Lifecycle | Shared core item 6 | B | Done, not yet tested in game |
| 4 | Health and DPS correctness | Shared core item 7 (behaviour change) | B | Done, not yet tested in game |
| 5 | Settings and hook policy | Shared core items 1 and 9 | B | Done, not yet tested in game |
| 6 | Status engine and layout | Shared core items 2, 3 and 5, wired into the current renderer with identical draw output at the legacy poll schedule; the poll schedule is staggered (up to 0.1 s earlier or later), the one intended timing change | C | Done; checkpoint C's increment 6 host status rows passed, the DoT times aside (increment 14); ST-ELC-H, PF-07, PF-10 and MEM-06 partial; client rows at D1 and D2 |
| 7 | 1.14 status corrections | Values from `BuffTemplates`; Enfeeble per template; Remote Detonation, Icon of Purity, Mortis next-hit and Hive Scum sources; dead fallbacks removed (behaviour change) | C | Done; checkpoint C's host rows passed, the real Icon of Purity beyond 10 m aside; client rows at D2 |
| 8 | Boss bars | Change-driven indicator updates, bars 3-6, rows clear of the 1.14 boss name | C | Change-driven writes and bars 3-6 built, checked offline and at checkpoint C's second session (boss rows passed; LC-06, FT-12, FT-14, ISS-252-3, ST-ENF-H and ST-NIC-H partial; the CMP rows and LC-13 not run); a hidden widget's draw cost found and fixed after the session (parking, `a84dd64`, not run in game); the top bars' adaptive layout (8e, increment 8 status) built and checked offline, not run in game |
| 9-12 | Renderer | Path R (decided at checkpoint A): R1 bars, records and line of sight, behind a development flag; R2 numbers, DPS report and info label; R3 status grid, after increment 6; R4 switches it on and removes the world-marker template | B, C | R1 done behind the flag, measured in game at checkpoint B (performance report 7.10); R2-R4 planned |
| 13 | Sanctification | `holy` indicator: toggle (on by default), display mode (stacks, time, icon only), own icon and colour, after Phosphor Burn, per-enemy DoT gating, boss bars, 12 languages | D1 | Planned |
| 14 | Timers (#157, #159) | Timer model; "Time" display where the game data supports it | D1 | Planned |
| 15 | Width scale (#191) | Healthbar width 50-150 %, default 100 %; boss bars unchanged | D2 | Planned |
| 16 | Readability (#158) | Optional icon dimming behind centred percent text; default keeps today's look | D2 | Planned |
| 17 | Expiry cue (#160) | Off by default, with a threshold; only for reliable timers | D2 | Planned |
| 18 | Obstruction fade (#192) | Line-of-sight test first; a bounded, off-by-default fade, or a written deferral | D2 | Planned |
| 19 | Reports and README | Final numbers and results, feature documentation, compatibility notes | — | Planned |
| 20 | Release preparation | `info.json` version and changelog heading; merging to `main` publishes the release | — | Planned |

Behaviour changes get their own commits and changelog lines. Every commit runs the unit tests, the globals check and, where it applies, the offline recorder.

## Testing

- **Unit tests** in [`tests/Healthbars/`](../../tests/Healthbars/README.md) run outside the game with LuaJIT: loading, settings preservation, package adoption, lifecycle, health and DPS, the benchmark harness, Path R's records, line of sight, draw, element and allocations, and the status engine, layout and buff audit of increment 6 against the marker file before it; as the modules arrive, also timers and migrations. Tests that run game files (`HudHealthBarLogic`, the world-marker element) need a copy of the game's Lua source and are skipped without one.
- **Offline bench and draw-call recorder** from PR #360 by Vansinnet (`scripts/bench/healthbars/`). The mod runs with the game's real HUD code and counted stand-ins for engine calls in seeded fights. A commit meant to change nothing visible must produce the same recorded draw calls as its parent. Since increment 8 it also runs the game's boss health element with up to 12 bosses (`boss=N`) and records its draw calls; it has no stagger and does not model DMF's dispatch, so those still need the game. Since R1 it also runs Path R's element (`renderer=r`): `compare.lua` compares the two renderers' recordings frame by frame, and `parity.lua` checks Path R's draw against the game's world-marker element over a grid of render settings.
- **In-game test sessions.** A dev build is driven through [LuaExec](https://www.nexusmods.com/warhammer40kdarktide/mods/1016)'s `dt-cli`. Host scenarios run in the Psykhanium, client scenarios in private Mission Board missions.

  | Session | After | Covers |
  |---|---|---|
  | A | increment 1 | baseline measurements, PR #352 in game, gate R, boss bars with several bosses, #252 reproduction |
  | B | increments 2-5 and the renderer steps | #252 fix, lifecycle, reloads; Path R: the R1 gate first, then the R rows of the regression tests |
  | C | increments 6-8 | status correctness, boss bars |
  | D1 | increments 13-14 | timers on host and client |
  | D2 | increments 15-18 | full regression matrix and final measurements |

- **Hot reloads** run only with a minimal load order (DMF, Healthbars, LuaExec), in the hub or the Psykhanium, and never in an online mission. A reload can crash in another mod's own package release while the HUD still uses one of its materials; this happened once with Radar during this work [runtime].

## Changelog entries for the release

Collected per increment; the release-preparation commit writes them into `Healthbars/CHANGELOG.md`, with credits.

- Fixed a crash when reloading mods while Healthbars icons are on screen. After updating, restart the game once before reloading mods. (increment 2, PR #361, #252)
- Fixed duplicate healthbars after reloading mods. (increment 3)
- Fixed a huge damage number, and an inflated DPS report, on enemies whose healthbar came back after respawning, spectating or a HUD rebuild. (increment 3)
- Fixed Psykhanium enemies having no healthbar at all after Healthbars was switched off. (increment 3)
- Fixed the `Stagger` estimates with Animation Events: they were missing or registered twice, depending on the mod order. (increment 3)
- Fixed the kill number and the DPS report of enemies with more health than their breed's base value, for example in Havoc. (increment 4)
- Fixed the DPS report reading too high when the healthbar was off screen, or while the tactical overlay or a menu was open during the fight. (increment 4)
- Fixed a huge damage number on enemies that spawn already damaged, such as the Karnak twins in their final fight. (increment 4)
- Improved performance when damage numbers or the `Stagger` indicator are off. (increment 5)
- Improved performance in online missions: each healthbar reads its enemy's health once per frame instead of four times. (increment 4 follow-up)
- Improved performance of the DoT and debuff indicators, especially with many enemies. (increment 6)
- Fixed `Increased damage taken` counting Enfeeble only once when an enemy had two or three of its effects: two now show +21 %, as in the game. (increment 7)
- `Increased damage taken` now includes the shock of the Arbitrator's Remote Detonation (×1.1). (increment 7)
- `Increased damage taken` now includes the Mortis Trials debuff from a Zealot's stun grenade: the next hit an enemy takes deals +250 % damage. (increment 7)
- `Increased damage taken` now includes the Sister Novitiate's Icon of Purity against monsters and captains with Fear The God-Emperor (×1.15; ×1.30 when the enemy is within 10 m of the planted icon, shown only when you host, as in the Psykhanium). (increment 7)
- Improved performance of the DoT and debuff indicators on boss health bars. (increment 8)
- Boss health bars 3 to 6, which Darktide 1.14 added, now show their boss's DoT and debuff indicators too, in one row above the bar. (increment 8)
- On the top boss health bars, the DoT and debuff indicators now move into one row above the boss's name when their two rows would cover it; Darktide 1.14 put the name between them. (increment 8)

## Conventions for new settings

- Setting ids follow the existing style.
- Defaults keep today's behaviour.
- All 12 languages, using the game's official terms where they exist.
- Dropdowns use the existing `dropdown_option` helper.
- No settings schema bump unless an existing setting changes meaning.
- `mod.update` runs only while deferred work is queued.

## Not doing

- Indicators for taunt, shield blessings, mace hit mass and double tagging.
- A void-shield line.
- Damage-type-specific modifiers in Increased total damage taken.
- Changes to Radar or DMF. Proposals only, in the compatibility report.
- Copying code from other healthbar mods.
- Changes to PR #352's own diff. Findings go to its author.
