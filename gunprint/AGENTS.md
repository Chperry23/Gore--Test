# Gunprint working agreement

These defaults apply unless the user explicitly asks for a broader pass.

## Verification budget

Use the smallest check that covers the files you touched. Do not run the full
five-gate set after every edit.

| Change | Default check |
|---|---|
| Player, movement, gameplay loop | `./tools/run_gates.sh fast movement`; add playthrough only when run flow changed |
| `data/` or `resource_defs/` | `./tools/run_gates.sh fast data` |
| Scenes, UI, layout | `./tools/run_gates.sh fast scenes` |
| Docs only | `./tools/run_gates.sh fast docs` |
| Final handoff or release | `./tools/run_gates.sh full` once |

The smoke suite supports only ordered prefixes because later suites depend on
the earlier run:

```bash
./tools/run_gates.sh smoke --through=movement_tech
```

`--list` prints the available suite names. Do not add or use arbitrary
`--only` selection.

Do not run the full suite, relaunch the pinned window, or update test-count
provenance after every edit. Save those costs for handoff.

## Audit policy

- Do not spawn `freebuff-auditor` automatically.
- Use one audit only when the user explicitly asks for it or before a release
  milestone. An audit should receive the changed files and acceptance criteria,
  not a demand to reread the whole repository and conversation.
- Three-pass “ultra” auditing is reserved for release work or an explicit user
  request. Do not infer it from an ordinary coding task.

## Docs and counts

- `docs/05-play-guide.md` is the source of truth for current gate counts.
- Update counts only when the full gate's count actually changes.
- Run the doc verifier only when documentation changed.
- Keep the historical 346 figures in `docs/12-visual-quality.md` labeled as
  retained campaign data; do not rewrite history.

## Pinned build

Leave the running Gunprint window alone while editing. Relaunch the pinned
windowed build only at handoff, and verify the launch log and responding window
once.

## Context and file reads

- Prefer `code_search` plus `read_files` windows over rereading large files.
- `tools/smoke_test.gd` is deliberately large; use its suite prefixes instead of
  running everything for a local change.
- Existing documented probes (`audio_probe`, `live_game_probe`,
  `render_probe`, `room_scale_probe`) are project tools, not scratch files.

## Visual passes

At most two visual passes per item. A capture must follow a change: if two
captures are identical, the change did not take — fix the cause, do not capture
again. If the build changed but the second capture looks the same to the eye,
accept it and move on. Do not spend a third pass on subjective polish, and do
not add a post-process shader to fix sampling stair-steps when the real cause
is render scale or MSAA.
