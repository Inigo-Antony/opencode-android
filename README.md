<p align="center">
  <img src="docs/assets/banner.svg" alt="opencode-android — run OpenCode on your Android phone" width="800">
</p>

<p align="center">
  Run <b>OpenCode</b>, a terminal AI coding agent, on an Android phone.<br>
  Termux + a sandboxed Ubuntu container, so the agent cannot see your Termux
  files or `/sdcard`.
</p>

<p align="center">
  <img alt="Platform: Termux + proot-distro" src="https://img.shields.io/badge/Termux-proot--distro-3DDC84?logo=android&logoColor=white">
  <img alt="Stack: Bash" src="https://img.shields.io/badge/stack-Bash-4EAA25?logo=gnubash&logoColor=white">
  <img alt="Tests: 176 checks" src="https://img.shields.io/badge/tests-176%20checks-brightgreen">
  <img alt="Install: one command" src="https://img.shields.io/badge/install-one--command-blue">
</p>

---

Installs **OpenCode 1.19.6** (v1; v2 is not installed) inside a proot Ubuntu
container, plus the `oc` launcher, Node 20, GSD, graphify, ECC skills/agents,
the context7 and parallel-search MCPs, an env-doctor PATH probe, and
secure-by-default permissions. The generated config keeps the v1/v2-compatible
shape (`plugin` and `plugins` stay equal), but this project deliberately pins
v1 because v2's Android terminal renderer is fragile.

Start free with `opencode/big-pickle` (no key), or connect an OpenCode Go
subscription and re-run setup to switch the defaults to `opencode-go/*`
(plan = `glm-5.3`, build = `glm-5.3-flash`).

## Install (one command)

1. Install [Termux from F-Droid](https://f-droid.org/en/packages/com.termux/).
   The Play Store build is outdated and will fail.
2. Open Termux and run:

   ```bash
   curl -fsSL https://raw.githubusercontent.com/Inigo-Antony/opencode-android/HEAD/bootstrap.sh -o "$PREFIX/tmp/bootstrap.sh" && bash "$PREFIX/tmp/bootstrap.sh"
   ```

   Takes roughly 15–30 minutes and 1–2 GB on Wi-Fi. It installs proot-distro
   and tmux, creates Ubuntu, installs Node 20 and OpenCode, and configures the
   default project at **`/root/code/app`** (inside the container). Keep Termux
   in the foreground while it runs.

## First run

```bash
oc                 # start the sandboxed backend and attach the TUI in /root/code/app
oc web             # same backend, but print the browser URL + login
oc status          # backend / tmux session / opencode version
oc stop            # stop the backend and release the wake lock
oc backup          # archive the container (required before a version change)
```

`oc` runs `opencode web` on `127.0.0.1:4096` in a detached tmux session in
Termux (the tmux session keeps a container-side `opencode web` alive), then
attaches the TUI. A crashed TUI does not kill the agent run. Every container
command uses `proot-distro login --isolated`, so Termux home and `/sdcard` are
not mounted. Commands run as the container's `root` account; only change
`OC_ANDROID_USER` if you configured that account yourself.

For `oc web`, the browser UI has a project picker: choose **`/root/code/app`**
if it does not open there automatically.

**Projects live inside the container**, not in Termux home or `/sdcard` (that
is the sandbox). To make your own:

```bash
# inside the container
proot-distro login --isolated ubuntu -- bash -lc '
  mkdir -p /root/code/myapp && cd /root/code/myapp && git init -q
  bash /root/opencode-android/setup-opencode.sh
'

# from Termux
oc /root/code/myapp
```

Setup is per project. Without a configured project, OpenCode has no model,
MCPs, skills or secure permission profile. `oc` uses `/root/code/app` when it
finds a generated `opencode.json` there; otherwise it opens the container home.

### Models

- **Free:** `opencode/big-pickle` is configured by default; no key needed.
- **OpenCode Go:** inside OpenCode run `/connect` → OpenCode Go → paste the key
  from [opencode.ai/console](https://opencode.ai/console). Then re-run setup in
  your project to upgrade the config:

  ```bash
  proot-distro login --isolated ubuntu -- bash -lc 'cd /root/code/app && bash /root/opencode-android/setup-opencode.sh'
  ```

  Tune with `GO_MODEL`, `GO_SMALL_MODEL`, `GO_PLAN_MODEL`, `GO_BUILD_MODEL`.
  Other providers work through `/connect`, but you select their models
  yourself; only OpenCode Go is auto-detected.

## Verify

```bash
oc status          # backend: up, then a version such as 1.19.6
```

Inside OpenCode, `/models` should list a model, and startup should show the
`context7` and `parallel-search` MCPs. `graphify` is installed as a skill/plugin;
use it from the agent, or run `graphify update .` inside the container. `Tab`
switches the Plan and Build agents.

The setup summary must contain no `FAILED` line. If one appears, re-run setup
(or `DOCTOR_ONLY=1 bash setup-opencode.sh` for config repairs only).

## Install manually (alternative)

Use this if the one-command install fails.

```bash
# Termux
pkg update -y && pkg install -y proot-distro tmux
proot-distro install ubuntu
proot-distro login --isolated ubuntu

# Ubuntu (inside the container)
apt update && apt install -y curl git ca-certificates python3-pip pipx
curl -fsSL https://deb.nodesource.com/setup_20.x | bash - && apt install -y nodejs
git clone --depth 1 https://github.com/Inigo-Antony/opencode-android /root/opencode-android
mkdir -p /root/code/app && cd /root/code/app && git init -q
bash /root/opencode-android/setup-opencode.sh
exit

# Termux again: install the launcher, then start
curl -fsSL https://raw.githubusercontent.com/Inigo-Antony/opencode-android/HEAD/bin/oc -o "$PREFIX/bin/oc"
chmod 755 "$PREFIX/bin/oc"
oc
```

## What you get

- **Sandbox:** Ubuntu under proot-distro with `--isolated`, so Termux home and
  `/sdcard` are not bound into the container.
- **OpenCode 1.19.6**, pinned; the installer refuses 2.x and guards version
  changes behind a fresh `oc backup` (`FORCE=1` overrides).
- **`oc`:** one command for the TUI, web UI, status, stop, and container
  backups; wake lock is taken for both TUI and web.
- **Project config:** GSD, graphify, ECC core skills + 8 core subagents, the
  context7/parallel-search MCPs, dcp context pruning, and secure permissions.
- **Optional extras:** ECC's full skill set, obsidian-skills (installed
  globally), and the ensemble plugin for parallel agent teams (pinned, heavy).

## Tuning

| Variable | Meaning |
| --- | --- |
| `UNLOCK=1` | Allow-everything profile, no approval prompts |
| `SECURITY_PROFILE=secure\|keep` | `keep` leaves your permission settings untouched |
| `OPENCODE_MODEL` / `OPENCODE_SMALL_MODEL` | Set base/small on a fresh config or replace the Big Pickle default; existing custom models are kept |
| `OPENCODE_PLAN_MODEL` / `OPENCODE_BUILD_MODEL` | Force the Plan/Build agent models |
| `GO_MODEL` / `GO_SMALL_MODEL` | Main/small models when Go auth is detected |
| `GO_PLAN_MODEL` / `GO_BUILD_MODEL` | Per-agent defaults when Go is detected |
| `ECC_SKILLS=core\|all\|none` | 11 core skills (default), all upstream skills, or none |
| `ECC_AGENTS=` | Extra ECC subagents; `all` loads everything |
| `ENABLE_ENSEMBLE=0` | Disable parallel agent teams (each teammate is a full agent: heavy on RAM and tokens) |
| `ENABLE_CONTEXT7=0`, `ENABLE_PARALLEL=0`, `ENABLE_DCP=0`, `ENABLE_SHELL_STRATEGY=0` | Disable one component |
| `SKIP_GSD=1`, `SKIP_GRAPHIFY=1`, `SKIP_ECC=1`, `SKIP_MCP=1`, `SKIP_EXTRAS=1`, `SKIP_OPENCODE=1`, `SKIP_OBSIDIAN_SKILLS=1` | Skip a component |
| `OPENCODE_VERSION=latest` | Newest 1.x; never installs 2.x |
| `FORCE=1` | Allow an OpenCode version change without a fresh backup |
| `OC_ANDROID_USER` / `OC_ANDROID_DISTRO` / `OC_ANDROID_PORT` / `OC_ANDROID_PROJECT` | Launcher overrides; put them in `~/.config/opencode-android/oc.env` (device-local) |

`opencode.json` is generated per project. Re-running setup is safe and repairs
it without overwriting your model or permission choices, **except** when the
OpenCode pin changes: then run `oc backup` in Termux first, or use `FORCE=1`.
The first-seen config is kept as `opencode.json.orig`; each run also keeps the
newest `opencode.json.bak.*`.

## Caveats

- **DNS inside proot** is the most common silent failure. If installs cannot
  reach GitHub: `echo 'nameserver 8.8.8.8' > /etc/resolv.conf`, then retry.
- **Do not run Termux's Node inside the container.** Setup refuses Node whose
  platform is `android`.
- **Android signal 9** is the phantom process killer, not a missing wake lock.
  Apply the one-time adb fix and set Termux battery to Unrestricted
  (`docs/ANDROID-TIPS.md` §1).
- **RAM is the limit.** Skip browser E2E/Docker stacks in proot; use cloud CI
  (`docs/VIBE-PROJECTS.md`).
- **Security boundary:** never add `--termux-home` binds, and do not use a
  plain `proot-distro login` for daily work: without `--isolated` it mounts
  Termux home and `/sdcard`. `oc` and bootstrap always pass `--isolated`. The
  permission profile is defence in depth; threat model in `docs/SECURITY.md`.
- **OpenCode v2** is not installed. Plugins live in `.opencode/plugins/` and
  are auto-discovered by both v1 and v2, so they are never listed in
  `opencode.json`.
- **Ensemble** teammates use git worktrees under
  `~/.local/share/opencode/worktree/`; the plugin is pinned at `0.18.0`.
  Disable it on small devices with `ENABLE_ENSEMBLE=0`.
- **`oc web` 401 after entering the printed password:** something else already
  owns port 4096 (often an older `opencode web`). Run `oc stop`, kill leftover
  `opencode web` processes inside the container, or set
  `OC_ANDROID_PORT=4097` in `~/.config/opencode-android/oc.env`.

## Tests

From a checkout, e.g. inside the container at `/root/opencode-android`:

```bash
bash tests/run-tests.sh                 # config editor + scripts; expect FAIL=0
cd /root/code/app
bash /root/opencode-android/tests/verify-sandbox.sh project   # config hygiene
bash /root/opencode-android/tests/verify-sandbox.sh bench     # time + peak memory
```

The sandbox canary test must run in Termux, from a Termux-side clone:

```bash
pkg install -y git
git clone --depth 1 https://github.com/Inigo-Antony/opencode-android ~/opencode-android
bash ~/opencode-android/tests/verify-sandbox.sh termux
```

Behavioral checks that need a human are in `tests/MANUAL-TESTS.md`.

## Repo layout

```
bootstrap.sh                     Termux side: proot-distro, Ubuntu, oc, first-run setup
setup-opencode.sh                Container side: installs + configures each project
bin/oc                           Termux launcher: TUI, web, status, stop, backup
AGENTS.md                        Per-turn agent rules; keep your project notes here
templates/security-profile.json  Auditable copy of the default permission set
tests/run-tests.sh               Automated test battery (176 checks)
tests/verify-sandbox.sh          Acceptance tests: sandbox leak, config hygiene, bench
tests/MANUAL-TESTS.md            Behavioral tests, done by hand in a throwaway project
docs/SECURITY.md                 Threat model, layers, limits
docs/ANDROID-TIPS.md             Phantom killer, RAM, background jobs, wake lock
docs/VIBE-PROJECTS.md            Where pre-commit/gitleaks/Playwright/Docker belong
docs/MAINTAINING.md              Script invariants, design history, verification
```

## License

[MIT](LICENSE) © Inigo Antony
