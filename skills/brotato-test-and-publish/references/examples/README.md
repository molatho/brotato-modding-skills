# Test-and-publish examples

Standalone helpers adapted from the rebuilt game's APIs and the reference mods. These are
examples to copy into a mod's source tree — inspect them before use, or follow the manual
fallbacks in `scripts/README.md` if the user does not want to run repository-provided code.

| File | Adapted from | Purpose |
|---|---|---|
| `references/examples/smoke_test.gd` | vanilla `ItemService` / `ProgressData` lookup + unlock APIs | Content smoke: wait for registration, assert configured item/weapon/character IDs and content-set activity, write `.tools/test-results/smoke_test.json`; does not start a run. |
| `references/examples/playtest.gd` | the 1.2.0.6 start-run flow (`RunData.reset`, character/kit setup, `MenuData.game_scene`) | Gameplay playtest: start a real run with a configured character/kit, play for the `--playtest-seconds`/recipe duration, write `.tools/test-results/playtest.json` (including the starting inventory after automatic grants); the launcher scans the run logs for errors. |
| `references/examples/progress_test.gd` | `ChallengeService.complete_challenge`, `ProgressData.*_unlocked`, `RunData.add_starting_items_and_weapons` | Progress test: complete configured win challenges (with platform reporting disabled), verify reward unlocks and cascaded challenge rewards, report the run-start inventory, and compare optional expected item/weapon counts. Writes `.tools/test-results/progress.json`. |

All helpers are activated only by their environment variables (`BROTATO_SMOKE_TEST`,
`BROTATO_PLAYTEST`, `BROTATO_PROGRESS_TEST`) and the hooks in `references/test-automation.md`. With
`launch_test --mod`, the launcher sets the corresponding `*_MOD` target variable so only the target
mod's helper runs, and the playtest/progress helpers get their defaults from the target's
`mods-unpacked/<ModId>/.brotato-playtest.json`. The content smoke proves registration/unlock state
only; use the gameplay playtest for summons, clones, projectiles, animation tracks, item triggers,
and other runtime-only paths. Use the progress helper for challenge rewards and starting kits.
`--fresh-profile` resets the isolated profile for a deterministic challenge-chain test.
