---
title: opencode-android rework
tags: [opencode-android, rework, termux, proot, agent-task]
status: executed
executed: 2026-12-07
created: 2026-12-02
device: Lenovo Idea Tab Pro (TB373FU), Termux + proot-distro Ubuntu
---

# Rework: stable, persistent OpenCode on the tablet

> [!abstract] Goal
> Maximum coding ability at low cost, survives crashes, one obvious way to start it.
> Deliver through this repo with the smallest set of changes that achieves it.

## Diagnosis (why we are doing this)

1. OpenCode was upgraded to v2. v2's TUI uses a native renderer (OpenTUI) that is fragile on Android, with a reported crash on repaint after a background command.
2. `termux-wake-lock` stops CPU sleep. It does **not** stop the Android 12+ phantom process killer (the `signal 9` deaths). [[docs/ANDROID-TIPS]] and the README caveat currently imply it does.
3. The agent run lives inside the TUI process, so any client crash loses the run.

## Operating rules for the agent

> [!warning] Read before touching anything
> - State assumptions before building. If a simpler approach exists, say so.
> - Minimum code. No speculative features, no unrequested configurability.
> - Surgical changes: match existing style, do not refactor what is not broken, mention unrelated dead code instead of deleting it.
> - Every changed line must trace to a task below.
> - After **each** task run `bash tests/run-tests.sh`. It must stay green (160 checks; the README badge is the source of truth).
> - Never write keys or passwords into `opencode.json`. Secrets live in `.env` / `auth.json` only.
> - Do not add install instructions to docs beyond what already exists.
> - Commit per task, message `rework: Rn <short title>`.
> - If an assumption below is false, stop and report. Do not improvise.

## Assumptions (unverified, check in R0)

- [[setup-opencode.sh]] installs `opencode-ai` at `latest` with no pin.
- context7 and parallel-search MCPs are configured as local stdio (`npx`) processes.
- Ubuntu under proot shares Termux's network namespace, so `127.0.0.1` is reachable across proot sessions and from Chrome on the tablet.

## Tasks

### R0 Recon (read only)
Read [[setup-opencode.sh]], [[bootstrap.sh]], [[docs/ANDROID-TIPS]], [[README]], [[templates/security-profile.json]].
Write findings to `.planning/rework-recon.md`: current install line, MCP config form, where config is written, how per-project setup is triggered.
**verify:** file exists and each assumption above is marked true or false. Stop here if any is false.

### R1 Pin OpenCode
- Add `OPENCODE_PIN` (one constant, top of `setup-opencode.sh`) and `OPENCODE_VERSION` env override (default: the pin; `latest` allowed).
- Choose the pin: `npm view opencode-ai versions --json`, newest **1.x** release at least 14 days old. Record the choice and date in a comment.
- Keep autoupdate disabled (already in config); do not duplicate.
- Script must print the installed version at the end.

**verify:** after setup, `opencode --version` equals the pin; re-running setup changes nothing (idempotent); `OPENCODE_VERSION=latest` still works.

### R2 Launcher `oc` (Termux side)
Add `bin/oc`, installed to `$PREFIX/bin` by [[bootstrap.sh]] (plus `tmux` in its package list).

| Command | Behavior |
|---|---|
| `oc` | wake lock, ensure backend is running, attach TUI to it (`oc <container-path>` attaches in that project) |
| `oc web` | ensure backend is running, print `http://127.0.0.1:4096` plus the basic-auth username/password for Chrome |
| `oc status` | backend up or down, version, tmux session name |
| `oc stop` | stop backend, release wake lock |
| `oc backup` | see R6 |

Backend = `opencode web --hostname 127.0.0.1 --port 4096` inside proot, in a tmux session named `oc`. Reuse it if the port is already listening. Suppress any browser auto-open attempt (for example `BROWSER=true`) if it hangs or errors with no opener.
Client = `opencode attach http://127.0.0.1:4096` (v1 syntax). Password via `OPENCODE_SERVER_PASSWORD`, generated once and stored **inside the container** in `~/.oc-server.env`, mode 600; it never crosses the Termux boundary. Pass `--dir <container-path>` when a project directory is given, or the TUI starts in the container user's home.
Keep it lean. No flags beyond the table.

**verify:** (a) `bash -n bin/oc` passes, `shellcheck` clean if installed; (b) `oc status` is correct before and after start; (c) *manual on device:* kill the TUI mid-run, run `oc` again, the run is still progressing; (d) *manual on device:* `oc <container-path>` opens the TUI in that project, not the container home.

### R3 Global config, conditional
Goal: no per-project ritual (login, cd, `git init`, run setup).
Only implement if the existing config editor can already target a path. Then make setup write the global config (`~/.config/opencode/`) once, and make the per-project step optional.
If it cannot be done without restructuring, **do not implement**: write the proposal to `.planning/rework-global-config.md` and stop.

**verify:** fresh empty folder, `oc` works with no git init and no setup run; `DOCTOR_ONLY=1` still repairs config; tests green.

### R4 Trim child processes, conditional
For each local `npx` MCP, look up the vendor's own docs for a remote (HTTP) endpoint. Switch to `type: remote` only where the vendor documents one. Never guess a URL. Leave ECC skills at the default 11.

**verify:** `opencode mcp list` shows the servers connected; idle `ps | wc -l` inside proot is lower than the R0 baseline (record both numbers in `.planning/`).

### R5 Models (see section below)
Set defaults and fallbacks. Confirm every model id against the live endpoint before writing it:
`curl -s https://opencode.ai/inference/go/v1/models`
Do not write an id that the endpoint does not list.

**verify:** `GO_PLAN_MODEL`, `GO_BUILD_MODEL`, `GO_MODEL`, `GO_SMALL_MODEL` resolve to listed ids; setup with no Go key still falls back to Big Pickle as today.

### R6 Backup guard
`oc backup` runs `proot-distro backup` to a dated file under the Termux home (keep newest 2) and writes a timestamp to `~/.oc-last-backup` **inside the container** after success. Setup (which runs inside the container and cannot see the Termux home) refuses to change the installed OpenCode version unless that stamp is under 24 h old, overridable with `FORCE=1`. Reason: v2 migrates the session database.

**verify:** with no recent backup, a version change aborts with a clear message; `FORCE=1` proceeds; a backup restores into a spare name.

### R7 Docs correction
- [[docs/ANDROID-TIPS]] and the README `signal 9` caveat: wake lock is not the fix. State the real fix below.
- Document `oc` in the README in place of the manual proot steps (replace, do not append a second path).

Text for the tips file:
```
Phantom process killer (Android 12+), do once:
- Android 14+: Developer options, "Disable child process restrictions" (if present), or:
  adb shell settings put global settings_enable_monitor_phantom_procs false
- Android 12 to 13:
  adb shell "/system/bin/device_config set_sync_disabled_for_tests persistent"
  adb shell "/system/bin/device_config put activity_manager max_phantom_processes 2147483647"
Also set Termux battery usage to Unrestricted.
```

**verify:** grep shows no remaining claim that wake lock prevents `signal 9`.

### R8 Tests
Add checks to [[tests/run-tests.sh]] for: pin present and overridable, `bash -n bin/oc`, the backup guard abort path, no secret written to `opencode.json`. Update the test-count badge if the count changes.

**verify:** all checks pass, including the originals.

## Deviations (as executed)

- **R2 password location:** the password lives in the container
  (`~/.oc-server.env`, mode 600), not in a Termux-side
  `~/.config/opencode-android/server.env`. It never needs to cross the boundary.
- **R2 project dir:** `oc [container-path]` passes `--dir` to
  `opencode attach`; without it the TUI would start in the container home and a
  project's own config would not apply.
- **R6 guard:** setup runs inside the container and cannot see the Termux
  archive directory, so `oc backup` also writes `~/.oc-last-backup` inside the
  container and the guard reads that. `OPENCODE_BACKUP_DIR` remains only as an
  override/test seam.
- **R8 test count:** the suite is 160 checks (the README badge and layout line
  match), not 66.

## Models

> [!note] How these were chosen
> By Go allowance math and model class, from OpenCode's own Go pricing tables. I have not seen current coding benchmarks for these models, so treat quality as unproven until you try them. The doc snapshots disagree between versions, so confirm limits at the models endpoint above.

| Role | Model id | Why | Go plan allowance (monthly limit, est. requests/month) |
|---|---|---|---|
| **Plan** | `opencode-go/glm-5.3` | Reasoning model, 1M context, already your default. Use for planning only. | $15, about 1,080 |
| Plan fallback | `opencode-go/glm-5.2` | Same token price, four times the allowance. Switch when the 5-hour or weekly cap bites. | $60, about 4,300 |
| **Build** | `opencode-go/glm-5.3-flash` | Cheap ($0.15 in, $0.50 out per 1M tokens), huge allowance, fast. | $60, about 31,580 |
| Build, hard tasks | `opencode-go/kimi-k2.7-code` | Code-tuned, mid price ($0.95 in, $4.00 out). Escalate when flash loops or fumbles. | $60, about 6,750 |
| Build, cheap alternative | `opencode-go/minimax-m3` | Low price ($0.30 in, $1.20 out), healthy allowance. Worth an A/B against flash. | $60 |
| `small_model` | `opencode-go/glm-5.3-flash` | Titles and summaries, no reason to pay more. | as above |

Caps work as 5-hour = 20%, weekly = 50%, monthly = 100% of each model's monthly limit. GLM-5.3 therefore allows only about $3 per 5 hours on the Go plan, which is why it is plan-only.
Verify ids `kimi-k2.7-code` and `minimax-m3` in R5. They follow the documented naming pattern but were not seen verbatim in the list.

## Manual steps for Inigo (agent must not attempt)

- [ ] Apply the phantom killer fix on the tablet (text in R7) and set Termux battery to Unrestricted.
- [ ] `/connect` the Go key, run `/models`, confirm the pinned 1.x lists the Go models.
- [ ] Run the kill-the-TUI test from R2 on the device.
- [ ] Run a 30 minute real task with `glm-5.3-flash` building, and note any loops.

## Acceptance

- [ ] Fresh Termux to working agent with one documented path, `oc` as the daily entry point.
- [ ] A TUI crash does not lose the run.
- [ ] Version is pinned, upgrades are deliberate and backed up.
- [ ] Original 66 checks plus new checks green (now 160).
- [ ] No secrets in `opencode.json`.

## Out of scope

Native (non-proot) third-party builds, the remote VPS mode (keep as a documented option only), changes to GSD, graphify or ECC content.
