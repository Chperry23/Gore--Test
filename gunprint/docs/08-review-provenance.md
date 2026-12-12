# 08 — Review provenance and remaining gaps

This file records who reviewed the build, which external assets are actually
shipped, and what is still unfinished. It is deliberately narrower than the
design documents: it states the review trail and the honest gaps, not the
aspirations.

Last updated: 2026-12-01

## Review trail

### Independent reviewer AI

**Freebuff Auditor** (`freebuff-auditor`) — one close-out pass on 2026-12-01,
then three questionnaire/gun/anti-aliasing audit passes on the same day. The
auditor reads the repository and runs the project's checks; it does not edit
files. Its findings are applied by the implementation agent and each applied fix
is re-run through the relevant gate. The final pass confirmed the gun facing,
anti-aliasing and refreshed evidence, and named the remaining gap-list and
documentation omissions that are now corrected in `docs/02`, `docs/04` and
`docs/09`.

### Implementation agent

**Buffy** (Codebuff / Freebuff coding agent) implemented the close-out: authored
viewmodel arms, printer extraction, provenance updates, screenshot refresh and
the test runs. In the questionnaire pass Buffy corrected the gun's +90-degree
facing against the pack's real +X muzzle, moved the support hand onto the
handguard, enabled 4x MSAA + 2x 2D MSAA + FXAA (the later visual pass removed
FXAA and made TAA opt-in), removed the inert Mirror
button, wrote `docs/09-questionnaire-gap-audit.md` and regenerated every still.
Buffy is the implementer, not an independent reviewer.

### Earlier critique passes

Three earlier critique passes were supplied in the mission brief as review text.
Their reviewer model names were not included in that brief, so this project does
not claim a model name for them. They are recorded here as **three unattributed
external critique passes** rather than being retroactively assigned to the
auditor. No human reviewer has signed off on the build.

### Questionnaire and render pass

The user's 2026-12-01 follow-up asked for an honest review of
`docs/01-questionnaire.md`, a gun that faces the right way, and anti-aliasing.
The gap list is `docs/09-questionnaire-gap-audit.md`. The gun is now assembled from the modular pack's separate parts plus a
small set of grid-native custom pieces, so the held gun and the bench preview
share the printed `BuildDef`; the old whole-gun silhouette chooser is gone.
The approved art pass imported 21 separate CC0 Quaternius modular GLBs into
`assets/guns/modular/`, wrapped 17 grid parts in `scenes/parts/`, and added the
shared `GunAssembler`. The grid-native receiver, grip, stock, fire-control,
drum, shell tube, ring sight and compensator fill the gaps where pack bodies
could not fit one cell. The bench and standalone editor preview now show the
assembled part meshes; the 12ga proof frame is `screenshots/05c_bench_12ga.png`
and the editor frame is `screenshots/editor_workbench.png`. These were inspected
in rendered windowed runs, not by a human reviewer. Anti-aliasing is 4x MSAA
and 2x 2D MSAA; screen-space AA was later turned off so the image stays sharp.
A follow-up satisfaction pass
added deterministic recoil, handling-driven look/bob, optional damage numbers,
a first-kill blueprint guarantee, gun naming, printer hum and a one-time bench
tip; the research trail is `docs/10-player-satisfaction.md`. The editor-facing
map is `docs/11-editor-guide.md`. The unchanged acceptance gap is the renderer
RID warning at process exit, recorded below.

## Shipped external assets

The legal manifest is `THIRD-PARTY.md`; this is the reviewer-facing summary.

| Asset | Author | Licence | Where |
|-------|--------|---------|-------|
| Godot Engine 4.7.2 | Juan Linietsky, Ariel Manzur and contributors | MIT | `tools/godot/` (not shipped in a build) |
| Updated Modular Dungeon (May 2019) | Quaternius | CC0 1.0 | `assets/dungeon/kit/` |
| Modular Sci-Fi Guns Pack | Quaternius | CC0 1.0 | `assets/guns/modular/` (21 separate parts; seven old assembled guns in ignored `reference/guns/`) |
| Easy Enemies Pack | Quaternius | CC0 1.0 | `assets/enemies/` |
| Animated Fire | BenHickling | CC0 1.0 | `assets/vfx/fire_1.png` |
| Muzzle Flash particle sheet | leftshoe18 | CC0 1.0 | `assets/vfx/` |
| Menu, dungeon and boss music | Juhani Junkala | CC0 1.0 | `assets/audio/music/` |
| `boss_roar`, `breath`, `door`, `enemy_die`, `enemy_hit`, `enemy_shot`, `floor_transition`, `gib`, `hit_flesh`, `hit_stone`, `hurt`, `lose`, `windup` | rubberduck | CC0 1.0 | `assets/audio/sfx/` |
| Firearm, UI, pickup and reward samples | Kenney / OpenGameArt CC0 packs | CC0 1.0 | `assets/audio/sfx/` |
| Barlow Condensed | Jeremy Tribby | SIL OFL 1.1 | `assets/ui/` |
| Chakra Petch | Cadson Demak | SIL OFL 1.1 | `assets/ui/` |
| IBM Plex Mono | IBM | SIL OFL 1.1 | `assets/ui/` |
| Lucide icons | Lucide contributors | ISC | `assets/icons/` |

### Project-authored, no external licence

- **Grid-native gun parts** — the custom wrappers under `scenes/parts/`
  (receiver, grip, stock, fire-control, drum, shell tube, long handguard, ring
  sight and compensator) are authored from Godot primitives for this project.
  The four pack barrels and two pack magazines remain CC0 Quaternius meshes.
- **Viewmodel arms** — `scenes/entities/viewmodel_arms.tscn` and
  `game/player/viewmodel_arms.gd`. Low-poly gloved/armored forearms built in
  Godot primitives for this project: capsule sleeves, box fingers and thumbs,
  cylinder bracers/cuffs, box hand plates and orange accent bands. They are
  posed onto the grip and foregrip anchors supplied by `GunAssembler`; the
  left arm has an authored `AnimationPlayer` reload clip. The forearms were
  slimmed after the grid guns proved thinner than the old whole-gun meshes.
- **Printer** — `scenes/props/printer.tscn` and `game/dungeon/printer.gd`. The
  cabinet, bed, gantry, head, nozzle and spool are authored from Godot
  primitives; the table uses the CC0 Quaternius dungeon kit mesh. The quiet
  `assets/audio/ambience/printer_hum.wav` loop is project-authored synthesis
  (55/110/180 Hz plus filtered noise), not a downloaded sample.
- **Dungeon surfaces** — seven CC0 Poly Haven 1K PBR materials under
  `assets/dungeon/pbr/`, applied triplanar by
  `game/dungeon/dungeon_materials.gd` because the dungeon kit OBJs ship without
  UVs. Provenance and authors are listed in `THIRD-PARTY.md`.
- **Post process** — `assets/shaders/post_fx.gdshader` is project-authored:
  a toggleable vignette on the HUD canvas. The original film-grain layer was
  removed after playtesting because it read as static over every frame.

### Explicitly not used

- **WRAD ARMS** and other downloaded first-person arm packs. The WRAD rig was a
  T-pose and could not be made into a believable grip with the compact pistol
  silhouette without re-rigging; it is not in `assets/` and not shipped.
- **GPLv3 addons**, **CC-BY-NC samples**, **FMOD** and **Wwise**, for the reasons
  in `THIRD-PARTY.md`.

## Provenance gaps that remain

### Audio artists

Fourteen shipped audio files still have no preserved artist tag. They are all
CC0, so the licence is clear, but the attribution record is incomplete:

- `music/victory.wav` — OpenGameArt CC0 contributor not recorded.
- `ambience/dungeon_ambient.ogg` — OpenGameArt CC0 contributor not recorded.
- `sfx/overheat.ogg`, `sfx/reload.ogg` — CC0 contributor not recorded.
- `sfx/gun_light.wav`, `gun_medium.wav`, `gun_heavy.wav`, `gun_unknown.wav` —
  the source "Gunshots" pack's per-file artist was not recorded.
- `sfx/dry_fire.wav`, `ui_click.wav`, `pickup.wav`, `purchase.wav`,
  `print_done.wav`, `print_fail.wav` — Kenney/OpenGameArt CC0 packs whose
  per-file tags were not preserved.

Closing this gap means revisiting the original download pages and adding the
missing names to `THIRD-PARTY.md`; it is not a licence problem.

### Architecture debt

- `game/dungeon/room.gd` is now a coordinator over `room_shell.gd`,
  `room_dressing.gd` and `room_content.gd` (with shared enums in
  `room_types.gd` and assets in `dungeon_kit.gd`). The printer is an authored
  scene. Walls, doors, floor and ceiling are still constructed in code, but they
  are isolated to the shell;
  torches and prop scattering are in dressing; the shop pedestal, chest, stairs
  and population are in content. The next natural extraction is splitting the
  shell's doorway/gate math from its floor-and-wall batching.
- `room.tscn` remains a root with generated contents by design; there is still no
  hand-placed room to drag around in the editor.
- The editor workbench GUI (tool buttons, grid drawing) has not been opened by a
  human in a running editor; the headless validator and smoke test prove the
  data and mappings, not the inspector experience.
- Balance has not been playtested by a human. The automated pass proves the six
  floors connect and the win/loss paths work; it does not prove the sixth floor
  is fair or fun.
- Godot 4.7.2 still prints renderer RID warnings at process exit in some
  windowed/headless harness runs after freeing dynamically loaded kit meshes.
  The screenshots themselves contain no leaked flash or RID artefacts; the
  warning is a shutdown-order diagnostic, not a visible runtime leak. It remains
  a tooling cleanup item, not a gameplay defect.
