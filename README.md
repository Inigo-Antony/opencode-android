<p align="center">
  <img src="docs/assets/banner.svg" alt="opencode-android — run OpenCode on your Android phone" width="800">
</p>

<p align="center">
  Run <b>OpenCode</b> (terminal AI coding agent) on your Android phone in one command —<br>
  Termux + proot-distro Ubuntu, with your main files locked away in a sandbox.
</p>

<p align="center">
  <img alt="Platform: Termux + proot-distro" src="https://img.shields.io/badge/Termux-proot--distro-3DDC84?logo=android&logoColor=white">
  <img alt="Stack: Bash" src="https://img.shields.io/badge/stack-Bash-4EAA25?logo=gnubash&logoColor=white">
  <img alt="Tests: 160 checks" src="https://img.shields.io/badge/tests-160%20checks-brightgreen">
  <img alt="Install: one-liner" src="https://img.shields.io/badge/install-one--liner-blue">
</p>

---

Works with an OpenCode Go subscription (auto-detected) or free Big Pickle, no
key needed, and targets **OpenCode 1 and 2 (dual-runtime)**: the generated
config keeps both `plugin` and `plugins`, uses the v1-shaped MCP entries, and
ships dual-export plugins. Ships: opencode, GSD, graphify, ECC, MCPs (context7,
parallel-search), per-agent models (plan = `glm-5.3`, build = `glm-5.3-flash`),
dcp context pruning, ensemble parallel agent teams (pinned), obsidian-skills
(global), an env-doctor PATH probe, lean per-turn repo
instructions, anti-hang shell rules, secure-by-default config, and a
"Project notes" placeholder in AGENTS.md for your own project facts.

## Install

1. Install [Termux from F-Droid](https://f-droid.org/en/packages/com.termux/)
   (not Play Store).
2. In Termux:
   ```bash
   curl -fsSL https://raw.githubusercontent.com/Inigo-Antony/opencode-android/HEAD/bootstrap.sh | bash
   ```

   ~1–2 GB storage, ~15 min on Wi-Fi. Installs proot-distro + Ubuntu, the
   sandbox (no Termux-home access), Node 20, opencode and the full stack.

3. Use it (from Termux):

   ```bash
   oc                # wake lock + start backend if needed + attach the TUI
   oc /root/code/app # same, attached in a project dir (container path)
   oc web            # backend up + print URL and basic-auth credentials
   oc status         # backend / tmux session / opencode version
   oc stop           # stop the backend, release the wake lock
   ```

   The backend (`opencode web` on 127.0.0.1:4096) runs detached in a tmux
   session inside the container, so a crashed TUI never loses an agent run.
   `oc` runs container commands as `root` by default; if your container uses
   a different account, set `OC_ANDROID_USER=<name>` (or put it in
   `~/.config/opencode-android/oc.env` in Termux — a device-local file kept
   outside this repo). Pass a **container path** to `oc` to open the TUI in a
   project (`oc /root/code/app`), so that project's `opencode.json`,
   instructions and permissions apply; without it the TUI opens in the
   container user's home. Per-project setup stays as before: run
   `bash /root/opencode-android/setup-opencode.sh` from inside that project
   (needs a git repo).

4. Model (one-time inside opencode):
   - OpenCode Go: `/connect` → OpenCode Go → paste key from
     [opencode.ai/console](https://opencode.ai/console), then re-run the setup
     script once; the config upgrades to `opencode-go/<model>` and sets
     per-agent defaults (plan = `glm-5.3` for reasoning, build =
     `glm-5.3-flash` for fast coding). Tune with `GO_MODEL` /
     `GO_SMALL_MODEL` / `GO_PLAN_MODEL` / `GO_BUILD_MODEL`.
   - No subscription: Big Pickle is already set, free, no key.

Manual fallback if the one-liner fails:

```bash
# Termux
pkg update -y && pkg install proot-distro
proot-distro install ubuntu && proot-distro login ubuntu
# Ubuntu (inside)
apt update && apt install -y curl git python3-pip pipx
curl -fsSL https://deb.nodesource.com/setup_20.x | bash - && apt install -y nodejs
git clone https://github.com/Inigo-Antony/opencode-android /root/opencode-android
bash /root/opencode-android/setup-opencode.sh   # from your project dir
```

## Verify

After `opencode` launches: `/models` (Go or big-pickle), `/gsd-help`,
`/graphify .`, MCP servers listed at startup (context7, parallel-search),
`@code-reviewer` for ECC subagents.

| Test | What it does |
| --- | --- |
| `bash tests/run-tests.sh` | Functional battery for the embedded config editor (exit 0 = pass) |
| `bash tests/verify-sandbox.sh termux` | In **Termux only**: plants canaries, checks the container can't reach Termux home / `/sdcard` |
| `bash tests/verify-sandbox.sh project` | In the container, project dir: config hygiene, secrets, plugin pinning |
| `bash tests/verify-sandbox.sh bench` | Wall time + peak memory of one opencode run |
| `tests/MANUAL-TESTS.md` | Behavioral tests the scripts can't cover (agent prompt-injection, canary, permission prompts) |

Re-running `setup-opencode.sh` is always safe and repairs `opencode.json`;
`DOCTOR_ONLY=1 bash setup-opencode.sh` only repairs/validates. Your config is
never lost: the first-seen state is kept forever as `opencode.json.orig`, and
each run additionally stamps a rolling backup into `opencode.json.bak.*`
(newest kept). Config broke after manual edits? Run the doctor.

## Tuning

| Variable | Meaning |
| --- | --- |
| `UNLOCK=1` | Allow-everything profile, no approval prompts |
| `SECURITY_PROFILE=secure\|keep` | `keep` leaves your permission settings untouched |
| `OPENCODE_MODEL` / `OPENCODE_SMALL_MODEL` | Force models, e.g. `opencode-go/grok-4.7` |
| `GO_MODEL` / `GO_SMALL_MODEL` | Main/small models when a Go subscription is detected (both default to `glm-5.3-flash`) |
| `GO_PLAN_MODEL` / `GO_BUILD_MODEL` | Per-agent defaults when Go is detected (`glm-5.3` / `glm-5.3-flash`) |
| `ECC_SKILLS=all\|none` | ECC skills: all 300+, or none (default: 11 core) |
| `ECC_AGENTS=` | Comma-list of extra ECC subagents to load (default: 8-core allowlist; `all` = no filtering) |
| `ENABLE_ENSEMBLE=0` | No `@hueyexe/opencode-ensemble` plugin (parallel agent teams) — on by default, but each teammate is a full agent context in its own worktree: heavy on RAM and tokens; disable on small devices |
| `ENABLE_CONTEXT7=0` etc. | Disable context7 / parallel / dcp / shell-strategy |
| `SKIP_GSD=1`, `SKIP_GRAPHIFY=1`, `SKIP_ECC=1`, `SKIP_MCP=1`, `SKIP_EXTRAS=1`, `SKIP_OPENCODE=1`, `SKIP_OBSIDIAN_SKILLS=1` | Skip a component |
| `.env` | Optional env for MCPs/services; git-ignored, loaded by setup. Keys never land in `opencode.json` |

## Caveats

- **DNS inside proot**: clones/installs failing silently →
  `echo 'nameserver 8.8.8.8' > /etc/resolv.conf`
- **`Node reports platform=android`**: you're on Termux Node; run everything
  inside the proot distro (the setup refuses Termux Node by design).
- **Session killed with `signal 9`**: Android 12+ phantom process killer —
  wake lock is **not** the fix. Apply the phantom-killer adb settings and set
  Termux battery to Unrestricted (one-time steps in `docs/ANDROID-TIPS.md` §1);
  `oc` takes a wake lock anyway to keep the CPU awake.
- **RAM is the limit** on small phones: no browser E2E / Docker stacks in proot
  (run those in cloud/CI, see `docs/VIBE-PROJECTS.md`).
- **Security**: the proot container is the real boundary (no `--termux-home`
  binds); the config adds `share: disabled`, no auto-update, denies
  world-breaking commands, and asks before touching paths outside the project.
  Keys stay in `.env`/auth.json — never in `opencode.json`. Threat model:
  `docs/SECURITY.md`.
- `graphify` must be installed with `graphify install --platform opencode`,
  never bare (it targets Claude by default).
- **OpenCode v2**: plugin files in `.opencode/plugins/` are auto-discovered by
  both v1 and v2, so they are never listed in `opencode.json` (v2 would treat
  the path as an npm spec and fail). `ecc-universal` is not installed — it
  imports the v1 SDK and has no v2 build. Repairs strip leftover local-path and
  `ecc-universal` entries and normalize the dcp pin on every run; `plugin` and
  `plugins` stay identical for v1/v2 portability.
- **Ensemble (parallel teams)**: teammates work in git worktrees under
  `~/.local/share/opencode/worktree/` — pre-allowed in the secure profile so
  their file operations don't prompt. The plugin needs a sqlite-capable runtime
  (Bun or Node ≥ 24 for `node:sqlite`); the native opencode binary ships Bun,
  so default installs are fine. The version is pinned (`0.18.0`) because
  unpinned npm plugins are cached once and never auto-update (opencode #6774).
- **obsidian-skills** (`obsidianmd/obsidian-skills`) installs globally to
  `~/.config/opencode/skills/` — the path opencode actually discovers (the
  upstream README's install path is not in opencode's discovery table). The
  FULL repo is cloned: SKILL.md files sit at
  `obsidian-skills/plugins/obsidian/skills/<name>/`. Re-runs `git pull
  --ff-only` the clone and logs the HEAD SHA so the running revision stays
  auditable. Unlike the ensemble plugin, the clone tracks upstream `main` —
  skills run with agent privileges, so pin a commit manually if upstream
  drift concerns you.

## Repo layout

```
bootstrap.sh                 Termux side: proot-distro + Ubuntu + first-run setup
setup-opencode.sh            Container side: installs + configures everything, idempotent
templates/security-profile.json   Auditable copy of the default permission set
tests/run-tests.sh           Automated test battery (160 checks)
tests/verify-sandbox.sh      Acceptance tests: sandbox leak, config hygiene, bench
tests/MANUAL-TESTS.md        Behavioral tests, done by hand in a throwaway project
docs/SECURITY.md             Threat model, layers, limits
docs/ANDROID-TIPS.md         Phantom killer, RAM, background jobs, wakelock
docs/VIBE-PROJECTS.md        Where pre-commit/gitleaks/Playwright/Docker actually belong
```

## License

[MIT](LICENSE) © Inigo Antony
