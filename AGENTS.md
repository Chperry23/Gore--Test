# Project instructions

This is a Godot 4.7 GDScript project. Follow the engine style guide and keep the existing
feature layout.

## Boundaries

- Runtime code lives under `systems/procedural_gore/`. Test and capture tooling lives under
  `systems/procedural_gore/tools/`; it is not autoloaded and does not ship as a game feature.
- Do not add synthetic OS input, mouse/keyboard event drivers, OS input-injection calls, or
  automation hooks to runtime code. A harness may call game methods directly in a headless run.
- Do not put test-only scenes, probes or debug runners under `scenes/` or `scripts/`.
- Keep `GoreDummy` a public facade. Collaborators receive their dependencies explicitly; do not
  add autoloads, global mutable state, event buses or generic `manager` layers.
- Preserve exported tuning fields and public method signatures. Existing `.tscn` overrides and the
  weapon/harness callers depend on them.
- Keep domain names such as `GoreGib`, `GoreCutCapBuilder`, region names and bone names. Do not
  rename code just to make it look cleaner.
- Comments state a contract, unit, range or non-obvious reason. Do not put pass history,
  changelog prose or measurements in source files; those belong in `RESEARCH.md`.
- Do not extract a helper used once. Reuse the existing helper before adding a duplicate.
- Do not change tuning or gameplay behavior in a cleanup-only change. Measure the relevant
  headless gates before and after.
- Do not add a dependency or test framework unless the task needs it.

## Verify

Run Godot's parser on every touched script and a headless boot. For gore changes, run the
headless harness gates (`check weapons`, `check standoff`, `look settle`, `look joints`,
`look impulse`) and compare them with the recorded baseline. Do not launch the game window or drive the real mouse/keyboard as
part of verification.
