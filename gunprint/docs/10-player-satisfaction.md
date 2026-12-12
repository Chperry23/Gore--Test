# 10 — Player-satisfaction pass

Last updated: 2026-12-01

This pass turns research on action-game satisfaction into changes the player can
feel. The short version: **medium, readable feedback beats maximal feedback**,
and the strongest long-term hook is not a bigger explosion — it is a legible
cause-and-effect loop that gives the player something new to get curious about.

## What the research says

| Source | Finding | Design consequence |
|---|---|---|
| Kao, Ballou, Gerling, Breitsohl & Deterding, *How does Juicy Game Feedback Motivate?* (CHI 2024, n=1,699) | Curiosity was the strongest predictor of enjoyment and the only predictor of free-choice playtime; success-dependent feedback raised competence, while raw amplification could reduce agency. | Make outcomes readable and dependent on what the player did. Prefer a clean hit number and a guaranteed first discovery over screen-filling noise. |
| Juiciness study in an action RPG (2020, n=3,018) | None and extreme juiciness both reduced play time, experience and performance; medium and high were best. | Keep the existing hit flash, tracer, gibs and muzzle light; add restrained layers (small damage numbers, short vignette) and make them optional. Do not add a second full-screen effect for every shot. |
| Swink’s game-feel framework, summarised in *Good Game Feel* (DiGRA 2018) | Predictable results, novelty, feedback for mastery, a low skill floor with a high ceiling, meaningful context and impact all contribute to good feel. | Deterministic recoil, a handling stat that changes turn speed, and a one-time bench explanation. |
| Self-determination theory work on games (e.g. *The motivational pull of video game feedback, rules, and social interaction*, 2017) | Competence, autonomy and relatedness predict enjoyment; flexible rules and readable feedback support competence. | Name the gun, choose the filament and build, tune bob/invert Y, and see exactly why a build is valid or invalid. |

The practical rule used here is **medium juice, high legibility**: the player
should always be able to answer "what did I just do, and why did it work?"

## What changed

### Mastery and competence

- **B-12 — deterministic recoil.** Recoil now follows a per-caliber pattern
  (`9mm`, `.45`, `12ga`) instead of a random yaw. The same gun walks the same
  way, so pulling down is learnable. The pattern resets after a short pause.
- **C-15 — handling is real.** `handling` now scales look speed and the
  viewmodel bob, and it slightly reduces recoil. A heavy, low-handling build
  feels heavier without feeling like input lag.
- **B-11 — bob slider.** The title settings expose `View bob` from 0 to 2; zero
  is a valid accessibility choice.

### Readable feedback

- **I-12 — optional damage numbers.** World-space numbers appear at the impact
  point, with a separate kill treatment. They are **off by default** so the
  default experience stays restrained.
- **H-15 — printer presence.** The printer now has a quiet 3D room hum
  (`printer_hum.wav`, project-authored synthesis), so the bench is audible
  before it is visible.
- **I-08 — vignette.** A toggleable scene-space grade adds a slight vignette.
  It is on by default and can be switched off; there is no chromatic
  aberration. The film-grain layer was removed after playtesting: its animated
  per-pixel noise read as a broken static filter over every frame and obscured
  the in-world lighting described in `docs/12-visual-quality.md`.

### Curiosity and ownership

- **C-24 — first corpse guarantee.** The first ordinary kill of a run drops a
  new blueprint if one exists. This is a discovery beat, not a power spike.
- **C-19 — gun naming.** The bench has a `GUN NAME` field and an `Auto-name`
  button that derives a readable name from the barrel, caliber and fire control;
  the name is printed into the active build and shown on the HUD.
- **C-20 — saved presets.** Three meta-persistent slots. Click a slot to load,
  right-click to save the current working build; the slot shows the build name.
- **E-18 — first-bench explanation.** The first time the bench opens, one
  short line explains placing, validity and printing. It does not repeat.

### Autonomy and comfort

- **Invert mouse Y** is now exposed in Settings.
- **Pause → Settings** reuses the authored settings panel, so bob, damage
  numbers, vignette and invert-Y can be changed mid-run; Back returns to
  the pause screen, never to a title screen that could start a second run.
- The settings panel keeps the existing sensitivity, FOV, shake, volume and
  gore controls.
- The bench remains a full-screen, mouse-driven editor with a live ghost
  preview, red invalid cells and a readable stat sheet.

### Meaningful choice and a reason to start one more run

- **C-03 — the bed grows with the handguard.** A long handguard now opens a
  20×8 bed instead of being only a stat part. The wider bed fits a muzzle and
  optic that did not fit before, so the choice is visible on the grid and
  felt in the next fight.
- **C-05 — mirroring is the default.** Every mirrorable placement is flagged
  as reflected across the centreline, with a checkbox opt-out and per-part
  `mirrorable = false` for asymmetric pieces. The grid keeps the footprint in
  its cells and draws an `L`/`R` depth-side badge, while the assembler applies
  the real Z reflection to the part. The viewmodel is now assembled from those
  same part wrappers, so the mirrored part is visible in the hand and the
  bench preview.
- **J-09 — falloff makes range a real axis.** Barrel resources carry a
  start/end curve, so the long 9 mm is not simply "more damage". The bench
  prints the curve and the projectile uses the actual travelled distance;
  the player can see why a close-range shotgun and a long barrel are
  different answers.
- **J-13 — armour plus penetration.** Armoured enemies make the high-penetration
  barrel a solution rather than a stat upgrade. The workbench shows the
  penetration number, enemy resources carry the armour, and the projectile
  subtracts the unpenetrated remainder with a visible damage result.
- **J-11 — burn and stagger.** Impacts can apply a burn DoT and a stagger
  interrupt. A Label3D status readout above the enemy makes the effect
  readable in the fight; burn ticks and the interrupted attack are feedback,
  not hidden maths.
- **F-04 — rooms now have authored shapes.** Nine room templates (three per
  zone) choose footprint, prop family, prop count and torch lighting
  deterministically. A room can read as a hall, yard or vault before the
  player sees the enemies in it.
- **G-12 — each zone boss asks a different question.** Stone's fan rewards
  sidestepping, Crypt's radial ring rewards positioning, and Forge's slam
  rewards spacing. Specials are the only attack path (no inherited aimed
  shot), the radial ring keeps a real gap, and distinct models/animations and
  per-boss pattern values make the third floor's boss a new read.
- **E-15 — ascension gives the win a next step.** A win increments a
  meta-persistent ascension level. Six authored tiers are followed by an
  endless overflow (8% health and 5% damage per extra win), so repeated wins
  keep escalating. The end card names the active modifier and `NEW RUN`
  carries the multiplier forward.

## What was deliberately not added

- No combo multiplier or score pop-up. The research does not support adding
  more simultaneous feedback; it supports making the existing feedback legible.
- No damage numbers by default, no screen-filling crit text, no extra camera
  shake on every hit.
- No dynamic music layer in this pass. The current three beds are a separate
  content task (H-08), not a juice dial.

## Sources

- Kao, Ballou, Gerling, Breitsohl & Deterding, *How does Juicy Game Feedback
  Motivate? An Empirical Investigation of Juicy Game Feedback Effects* (CHI
  2024): https://dl.acm.org/doi/full/10.1145/3613904.3642656
- *Juiciness in games: an empirical study* (2020, n=3,018):
  https://www.sciencedirect.com/science/article/pii/S1875952118300879
- *Good Game Feel: An Empirically Grounded Framework for Juicy Design* (DiGRA
  2018): https://dl.digra.org/index.php/dl/article/download/936/936
- Self-determination theory and game feedback, rules and social interaction
  (2017), as summarised in the competence/autonomy discussion above.

## Verification

- `tools/smoke_test.gd` now proves damage numbers can be enabled through a real
  projectile impact, the first corpse guarantee produces a part drop, auto-name
  derives a readable name, and a build preset round-trips through JSON. It also
  places a handguard and a mirrored part through the real bench UI, fires a
  real weapon projectile, checks falloff and armour, applies burn/stagger,
  enters all three boss rooms, and starts the next run from the ascension end
  card.
- `tools/validate_scenes.gd` loads the new damage-number scene.
- The visual pass captures the new settings panel, bench name field and the
  vignette grade. The visual-quality pass replaced the grain with real
  materials and lighting; see `docs/12-visual-quality.md`.
- AA cost remains unmeasured (K-04); the research pass did not add a frame-time
  claim. See `docs/09-questionnaire-gap-audit.md` for the remaining backlog.
