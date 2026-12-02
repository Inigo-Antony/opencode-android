# R0 recon — rework findings (2026-12-02, agent session inside the proot Ubuntu container)

## Current state

- Installed OpenCode: **v2.4.3** (`opencode --version`), installed via the curl
  installer, binary on PATH (`~/.opencode/bin` first in PATH).
- Install line (`setup-opencode.sh:482`):
  `curl -fsSL https://opencode.ai/install | bash || npm install -g opencode-ai || return 1`
- `install_opencode` (L476–485) **early-returns** when `opencode` is already on
  PATH (L477–480): an installed version is never touched — no upgrade, no
  downgrade, no version check. Any pin logic must act on the already-installed
  case, not only on fresh installs.
- Tests: README badge/layout line currently **131 checks**
  (REWORK.md's "66 at time of writing" is stale; the suite self-reconciles via
  `EXPECTED = PASS + 2`, so the badge must be bumped whenever checks are added).

## MCP config form

- Generator (`install_mcp`, L717–728) and generated `opencode.json` agree:
  both MCPs are **remote HTTP**, written by `cfg mcp` as
  `{type:'remote', url, enabled:true}`:
  - context7 → `https://mcp.context7.com/mcp`
  - parallel-search → `https://search.parallel.ai/mcp`
- **No local stdio / `npx` MCP servers exist** in the generator or the
  generated config. (GSD is an `npx` install step, not an MCP server.)

## Where config is written

- Per project: `<project root>/opencode.json` — `cfg.cjs` hardcodes
  `F = 'opencode.json'` (cwd-relative); `save()` writes only that file.
- Global: setup writes **no** `~/.config/opencode/opencode.json`. The global
  `~/.config/opencode/` dir is used only for obsidian-skills (and graphify's
  skill). `load(file)` has an optional file param, but every subcommand targets
  the cwd-relative file; the doctor resolves `{file:}` refs against
  cwd / `.opencode/`.
- Go auth source: `~/.local/share/opencode/auth.json` (`detect_go_auth`).

## Per-project setup trigger

- `bootstrap.sh` copies the repo into `/root/opencode-android` inside the
  container and runs `setup-opencode.sh` once (first project).
- Every further project: `cd <repo> && bash /root/opencode-android/setup-opencode.sh`
  (refuses to run outside a git repo). `DOCTOR_ONLY=1` re-run repairs config.

## Assumption verdicts

- **A1 — installs `opencode-ai` at `latest`, no pin: TRUE.** No
  `OPENCODE_PIN`/`OPENCODE_VERSION` anywhere; curl installer defaults to
  latest; npm fallback is unpinned.
- **A2 — context7 and parallel-search are local stdio (`npx`) processes: FALSE.**
  Both are already `type: remote` HTTP endpoints, keyless. R4's premise
  (local `npx` MCPs to trim) does not exist.
- **A3 — proot shares Termux's network namespace (127.0.0.1 reachable across
  proot sessions and from Chrome): TRUE by design.** proot does not create
  network namespaces and `bootstrap.sh` adds no netns isolation; the container
  shares the Android kernel network stack. The on-device Chrome check remains
  Inigo's manual confirmation.

## ps baseline (for R4)

- `ps -eo pid,ppid,comm | tail -n +2 | wc -l` = **26** (2026-12-02, inside proot).
- Condition: NOT idle — measured with a build agent session active (opencode
  backend + pty, ollama, sshd, runsv services running). Comparison value only.

## Extra findings for later tasks

- **bootstrap.sh L118–121 carries the same false wake-lock-vs-phantom-killer
  claim** as README L115–117 and docs/ANDROID-TIPS.md §1 (L10). R7's
  "grep shows no remaining claim" must cover `bootstrap.sh` too, not just the
  two files the task names.
- README L41–49 ("Use it (per project)") is the manual proot step block R7
  replaces with `oc`. Step 4's "re-run setup after /connect" note must stay
  consistent with whatever `oc` flow replaces it.
- `templates/security-profile.json` mirrors `SECURE_PERMISSION` (deep-equal
  test); do not touch it in this rework.
- Model defaults today: `GO_PLAN_MODEL=glm-5.3`, `GO_BUILD_MODEL=glm-5.3-flash`,
  `GO_SMALL_MODEL=glm-5.3-flash`; `OPENCODE_MODEL` always overrides; keyless
  fallback `opencode/big-pickle`. **No fallback-model chain exists in config**
  (single `model` + `small_model` only) — REWORK's "Plan fallback glm-5.2" has
  no config field today; R5 must reconcile its "fallbacks" wording with what
  the v1 config actually supports before writing anything.
