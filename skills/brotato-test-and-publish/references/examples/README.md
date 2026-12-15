# Test-and-publish examples

Standalone helpers adapted from the rebuilt game's APIs and the reference mods. These are
examples to copy into a mod's source tree — inspect them before use, or follow the manual
fallbacks in `scripts/README.md` if the user does not want to run repository-provided code.

| File | Adapted from | Purpose |
|---|---|---|
| `references/examples/smoke_test.gd` | vanilla `ItemService` / `ProgressData` lookup + unlock APIs | Content smoke: wait for registration, assert configured item/weapon/character IDs and content-set activity, write `.tools/test-results/smoke_test.json`; does not start a run. |
| `references/examples/playtest.gd` | the 1.2.0.6 start-run flow (`RunData.reset`, character/kit setup, `MenuData.game_scene`) | Gameplay playtest: start a real run with a configured character/kit, play for the `--playtest-seconds`/recipe duration, write `.tools/test-results/playtest.json`; the launcher scans the run logs for errors. |

Both helpers are activated only by their environment variables (`BROTATO_SMOKE_TEST` and
`BROTATO_PLAYTEST`) and the hooks in `references/test-automation.md`. With `launch_test --mod`, the
launcher sets `BROTATO_SMOKE_TEST_MOD` / `BROTATO_PLAYTEST_MOD` so only the target mod's helper
runs, and the playtest helper gets its defaults from the target's
`mods-unpacked/<ModId>/.brotato-playtest.json`. The content smoke proves registration/unlock state
only; use the gameplay playtest for summons, clones, projectiles, animation tracks, item triggers,
and other runtime-only paths.
