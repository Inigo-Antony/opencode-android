# R3 proposal — Global config (conditional, NOT implemented)

## Verdict

**Do not implement without restructuring.** The existing config editor
(`cfg.cjs`, embedded in `setup-opencode.sh`) cannot target a path: every
read and write goes through the hardcoded, cwd-relative `const F =
'opencode.json'` (cfg.cjs header, setup-opencode.sh ~L161). Making setup
write a global config to `~/.config/opencode/` once would therefore require
restructuring cfg.cjs itself, so per R3's rule this stops here and records
the proposal instead.

## Why it can't be done with the current editor

- `const F = 'opencode.json'` — every subcommand (`base`, `ecc`, `mcp`,
  `mcp-rm`, `agent-model`, `security`, `instruction`, `plugin`, `doctor`)
  reads/writes this one cwd-relative path. No `-f <path>` or env override
  exists.
- `doctor` resolves `{file:x}` references against cwd (`fs.existsSync(base)`
  / `.opencode/<base>`), so even if the file were elsewhere the referenced
  assets are still project-relative.
- Supporting assets are per-project by design: `.opencode/plugins/`
  (env-doctor), ECC's `.opencode/opencode.json` merge, the `instructions`
  array, and the repo `.gitignore` entries. A global config would strand
  most of these.
- The one-line-per-project model choice (`agent-model` via `??=`) and the
  "one-project-per-repo" flow documented in bootstrap/README are deliberate
  design, not accidents.

## What restructuring would look like (for a future cycle)

1. Thread a config path through cfg.cjs (`F` from `process.argv` flag or
   `OPENCODE_CONFIG_PATH` env; default remains `./opencode.json` for
   back-compat) — touches every subcommand + all of its tests.
2. Split "global" (model, small_model, MCP, security profile) from
   "per-project" (instructions, {file:} refs, plugins, .gitignore) and give
   doctor a global pass that never fails on missing project assets.
3. Make `oc` the no-ritual entry point: if a directory has no project
   config, `oc` still attaches to the pinned backend using the global
   config — R2 already removes the login/cd/ritual for the common case.
4. Keep per-project setup as the optional power path (ECC, custom models).

Estimated scope: cfg.cjs restructure + test-suite changes well beyond the
"minimum code" bar of REWORK, for a benefit R2's `oc` already delivers in
practice (no login, no manual proot, backend persists across TUIs).

## Recommendation

Defer. Keep per-project config; `oc` (R2) already removes the per-project
ritual. Revisit only if Inigo finds himself repeatedly re-running
`DOCTOR_ONLY=1 bash setup-opencode.sh` in fresh folders.

— recorded 2026-12-02 during REWORK execution (R3 conditional outcome)
