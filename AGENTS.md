# Brotato Modding Skills — repository instructions

## Script rule

Every script added to this repository must ship as a set of equivalents so it runs in whatever
environment the agent has:

1. **Python** — `<name>.py`, the canonical implementation.
2. **PowerShell** — `<name>.ps1`, using only built-in PowerShell. Must work on Windows
   PowerShell 5.1 and PowerShell 7.
3. **Bash** — `<name>.sh`, using bash plus default tools (`grep`, `sed`, `tr`). A JSON parser
   (`python3`, `python`, `node`, `jq`) may be used opportunistically but must not be required.

Rules for the set:

- Same positional arguments, same checks, same output meaning, same exit codes
  (0 = success, 1 = validation failure, 2 = usage/IO error) across all variants.
- No external dependencies: no `npm`/`pip` installs, no `jq` requirement, no third-party binaries.
- If a variant can use an optional parser when present, it must degrade gracefully when it is not.
- Each `SKILL.md` that uses a script must tell the agent to pick the first variant that works in
  its environment, e.g. Python 3 → PowerShell (`powershell -ExecutionPolicy Bypass -File` or
  `pwsh -File`) → Bash (`bash`). Never hard-code one interpreter.
- Bash scripts are checked out with LF: `.gitattributes` holds `*.sh text eol=lf`.
- Test every variant. Use the reference mods under `.input/mods/*/mods-unpacked/*/` and at least
  one deliberately invalid manifest (must fail). Manifest validators must pass all reference mods;
  the stricter mod-level validator may report real version drift in old reference mods (for
  example a `res://` path that moved in a newer game build) and those are findings, not test
  failures.
- Every `scripts/` directory must contain a `README.md` with step-by-step manual fallbacks for users
  or environments that will not execute repository-provided scripts. The fallback must cover every
  script in that directory and not require the scripts.

## Repository layout

- `skills/<skill-name>/SKILL.md` — required entry point, discovered by `npx skills`.
- `skills/<skill-name>/references/` — detail read on demand.
- `skills/<skill-name>/references/examples/` — standalone, semantically equivalent example
  scripts/resources adapted from the reference mods or from vanilla. Any example file cited in
  a `SKILL.md` or reference must exist inside that same skill: if the original lives in an
  external mod or in the game, add a local equivalent here (a GD script, `.tres`, scene, …)
  and cite the local path. Never cite a path that exists only in `.input/` or in a subscribed
  mod. Say in the example's header what it was adapted from.
- **Path convention:** every file citation is relative to the skill root, even from inside
  `references/`: write `references/item-schema.md`, `references/examples/foo.gd`,
  `scripts/validate_manifest.py`. Never write bare sibling names (`item-schema.md`),
  `examples/...`, `../...`, or another skill's path.
- `skills/<skill-name>/scripts/` — the multi-language scripts described above.
- Skills are installed individually, so nothing may be shared across skill folders: a reference
  or script lives inside the skill that uses it.

## Source material

`.input/` holds the research the skills are built from (decompiled game, reference mods, the
long-form guide). It is gitignored and must not be referenced from `skills/` — copy what a skill
needs into that skill's `references/` or `scripts/`.

## Style

- Skill names are lowercase with hyphens and carry the `brotato-` prefix.
- Frontmatter `description` says what the skill does **and** when to trigger it.
- Prefer concrete paths, identifiers, and code snippets over prose; mark anything unverified.
- Keep Godot 3.6 idioms: `export(int) var`, `.method()` for super, `yield`, `PoolStringArray`.
