#!/usr/bin/env bash
# Functional battery for the embedded cfg.cjs inside ../setup-opencode.sh.
# Run from anywhere:  bash tests/run-tests.sh      (0 = all pass)
set -u
REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

# extract cfg.cjs from the setup script and syntax-check it
awk '/cat > "\$CFG" <<'"'"'JS'"'"'/{f=1;next} f&&/^JS$/{exit} f{print}' \
  "$REPO_DIR/setup-opencode.sh" > "$WORK/cfg.cjs"
node --check "$WORK/cfg.cjs" || { echo "FAIL: cfg.cjs does not parse"; exit 1; }

PASS=0; FAIL=0
chk() { # chk "name" expected actual
  if [ "$2" = "$3" ]; then PASS=$((PASS+1)); else FAIL=$((FAIL+1)); echo "FAIL: $1  (want [$2] got [$3])"; fi
}

mkdir -p "$WORK/projects"
cd "$WORK/projects" || exit 1
cfg() { node "$WORK/cfg.cjs" "$@"; }
grepchk() { # grepchk name pattern file
  if grep -q "$2" "$3"; then PASS=$((PASS+1)); else FAIL=$((FAIL+1)); echo "FAIL: $1 ($2 not in $3)"; fi
}
nogrepchk() {
  if grep -q "$2" "$3"; then FAIL=$((FAIL+1)); echo "FAIL(negative): $1 ($2 in $3)"; else PASS=$((PASS+1)); fi
}

# 1. base on missing config
cfg base opencode/big-pickle >/dev/null && grepchk "base/model" '"model": "opencode/big-pickle"' opencode.json
grepchk "base/small" '"small_model": "opencode/big-pickle"' opencode.json && grepchk "base/schema" 'opencode.ai/config.json' opencode.json

# 2. base again does not clobber
node -e "const fs=require('fs');fs.writeFileSync('opencode.json',JSON.stringify({model:'opencode-go/kimi-k3'}))" 
cfg base opencode/big-pickle >/dev/null
chk "base-noclobber/model" "opencode-go/kimi-k3" "$(node -pe 'JSON.parse(require("fs").readFileSync("opencode.json","utf8")).model')"

# 3. jqc-style JSONC comments + trailing commas parse
printf '%s\n' '{ // comment
  "share": "ask", /* block */
  "plugin": ["x",],
}' > opencode.json
cfg base opencode/big-pickle >/dev/null && grepchk "jsonc-parse" '"share": "ask"' opencode.json

# 4. appended multi-object merge
printf '{ "autoupdate": false }\n{ "share": "disabled" }\n' >> opencode.json
rm -f opencode.json
printf '{ "autoupdate": false }\n' > opencode.json
printf '{ "share": "disabled" }\n' >> opencode.json
cfg security secure >/dev/null
chk "multiroot-merge/autoupdate" "false" "$(node -pe 'JSON.parse(require("fs").readFileSync("opencode.json","utf8")).autoupdate')"
chk "multiroot-merge/share" "disabled" "$(node -pe 'JSON.parse(require("fs").readFileSync("opencode.json","utf8")).share')"

# 5. security secure profile
rm -f opencode.json
SEC_PROFILE=$(cfg security secure)
chk "security-secure/profile" "profile=secure" "$SEC_PROFILE"
D=$(node -pe 'JSON.parse(require("fs").readFileSync("opencode.json","utf8")).permission.bash["rm -rf /*"]')
chk "secure-deny/rm-rf-root" "deny" "$D"
D=$(node -pe 'JSON.parse(require("fs").readFileSync("opencode.json","utf8")).permission.external_directory["*"]')
chk "secure/external-ask" "ask" "$D"

# 6. security secure does not clobber user's permission
node -e 'const fs=require("fs");const c=JSON.parse(fs.readFileSync("opencode.json","utf8"));c.permission.bash["git push *"]="ask";fs.writeFileSync("opencode.json",JSON.stringify(c))'
cfg security secure >/dev/null
chk "secure-keeps-user-rules/custom-rule" "ask" "$(node -pe 'JSON.parse(require("fs").readFileSync("opencode.json","utf8")).permission.bash["git push *"]')"
chk "secure-still-labeled" "profile=secure" "$(cfg security keep)"

# 7. unlock forces overwrite
UNLOCK_PROFILE=$(cfg security unlock)
chk "unlock/profile" "profile=unlocked" "$UNLOCK_PROFILE"
chk "unlock-bash-allow" "allow" "$(node -pe 'JSON.parse(require("fs").readFileSync("opencode.json","utf8")).permission.bash["*"]')"

# restore secure
cfg security secure >/dev/null

# 8. mcp: header injection with env set
PARALLEL_KEY=pk-secret cfg mcp parallel-search "https://search.parallel.ai/mcp" --bearer-env PARALLEL_KEY >/dev/null
chk "mcp-parallel/bearer" "Bearer {env:PARALLEL_KEY}" "$(node -pe 'JSON.parse(require("fs").readFileSync("opencode.json","utf8")).mcp["parallel-search"].headers.Authorization')"
CTX_KEY=ctx-key cfg mcp context7 "https://mcp.context7.com/mcp" --header x-api-key CTX_KEY >/dev/null
chk "mcp-context7/header" "{env:CTX_KEY}" "$(node -pe 'JSON.parse(require("fs").readFileSync("opencode.json","utf8")).mcp.context7.headers["x-api-key"]')"
chk "mcp/header-no-literal-secret" "0" "$(grep -c 'pk-secret' opencode.json || true)"
chk "mcp-context7/url" "https://mcp.context7.com/mcp" "$(node -pe 'JSON.parse(require("fs").readFileSync("opencode.json","utf8")).mcp.context7.url')"
cfg mcp-rm context7 >/dev/null   # test 9 re-adds it fresh (no headers)

# 9. no env -> no headers (fresh server), exists-check idempotent
cfg mcp context7 "https://mcp.context7.com/mcp" >/dev/null
POST_COUNT=$(grep -c '"context7"' opencode.json || true)
chk "mcp-idempotent" "1" "$POST_COUNT"
NODE_MCP=$(node -e 'const c=JSON.parse(require("fs").readFileSync("opencode.json","utf8"));console.log(c.mcp&&c.mcp.context7&&c.mcp.context7.headers?"bad":"ok")')
chk "mcp-fresh/no-headers" "ok" "$NODE_MCP"

# 10. plugin add syncs both keys
cfg plugin add "@tarquinen/opencode-dcp" >/dev/null
P=$(node -pe 'const c=JSON.parse(require("fs").readFileSync("opencode.json","utf8"));JSON.stringify(c.plugin)===JSON.stringify(c.plugins)?"yes":"mismatch"')
chk "plugin-sync/arrays-equal" "yes" "$P"

# 11. instruction add dedupe
cfg instruction --add AGENTS.md >/dev/null
cfg instruction --add AGENTS.md >/dev/null
N=$(node -pe 'JSON.parse(require("fs").readFileSync("opencode.json","utf8")).instructions.filter(x=>x==="AGENTS.md").length')
chk "instruction-dedupe" "1" "$N"
# https instructions survive strip; SKILL.md + missing files dropped
cfg instruction --add "https://raw.githubusercontent.com/JRedeker/opencode-shell-strategy/trunk/shell_strategy.md" >/dev/null
cfg instruction --add ".opencode/skills/tdd-workflow/SKILL.md" >/dev/null
cfg instruction --add "nonexistent-file.md" >/dev/null
cfg instruction --strip-skill-md >/dev/null 2>&1
HTTPS_KEPT=$(node -pe 'const i=JSON.parse(require("fs").readFileSync("opencode.json","utf8")).instructions;i.some(x=>x.startsWith("https://"))?"kept":"dropped"')
chk "strip/https-kept" "kept" "$HTTPS_KEPT"
SKILL_STRIPPED=$(node -pe 'const i=JSON.parse(require("fs").readFileSync("opencode.json","utf8")).instructions;String(!i.some(x=>/SKILL\.md/.test(x)))')
chk "strip/skillmd-removed" "true" "$SKILL_STRIPPED"
MISSING_STRIPPED=$(node -pe 'const i=JSON.parse(require("fs").readFileSync("opencode.json","utf8")).instructions;String(!i.includes("nonexistent-file.md"))')
chk "strip/missing-removed" "true" "$MISSING_STRIPPED"

# 12. doctor: {file:} ref fixing + missing refs exit 3
mkdir -p .opencode/prompts/agents; printf 'x' > .opencode/prompts/agents/planner.txt
node -e 'const fs=require("fs");fs.writeFileSync("opencode.json",JSON.stringify({agent:{planner:{prompt:"{file:.opencode/prompts/agents/planner.txt}"}}},{indent:2}))'
cfg doctor >/dev/null
grepchk "doctor/ref-fixed" '{file:.opencode/prompts/agents/planner.txt}' opencode.json
# also root-relative ref gets rewritten to .opencode/ when found there
node -e 'const fs=require("fs");fs.writeFileSync("opencode.json",JSON.stringify({agent:{planner:{prompt:"{file:prompts/agents/planner.txt}"}}}))'
cfg doctor >/dev/null
grepchk "doctor/ref-rel" '{file:.opencode/prompts/agents/planner.txt}' opencode.json
node -e 'const fs=require("fs");fs.writeFileSync("opencode.json",JSON.stringify({agent:{planner:{prompt:"{file:does/not/exist.txt}"}}}))'
cfg doctor >/dev/null 2>&1
RC=$?
chk "doctor/missing-exit3" "3" "$RC"

# 13. doctor keeps https instruction, strips SKILL.md, summary labels
node -e 'const fs=require("fs");fs.writeFileSync("opencode.json",JSON.stringify({instructions:["https://example.com/x.md",".opencode/skills/tdd-workflow/SKILL.md"]}))'
SUMMARY=$(cfg doctor)
chk "doctor/https-kept" "kept" "$(grep -q "https://example.com/x.md" opencode.json && echo kept || echo dropped)"
M=$(echo "$SUMMARY" | grep -c "model=" || true)
S=$(echo "$SUMMARY" | grep -c "security=" || true)
if [ "$M" -ge 1 ] && [ "$S" -ge 1 ]; then PASS=$((PASS+1)); else FAIL=$((FAIL+1)); echo "FAIL: doctor summary prints model/security"; fi

# 14. mcp-rm prunes a retired server (migration for existing installs)
cfg mcp exa "https://mcp.exa.ai/mcp" >/dev/null
cfg mcp-rm exa >/dev/null
chk "mcp-rm/exa-removed" "true" "$(node -pe 'const c=JSON.parse(require("fs").readFileSync("opencode.json","utf8"));String(!c.mcp||!c.mcp.exa)')"

# 15. persist_path: extracted from setup, run twice against a temp HOME
awk '/^persist_path\(\) \{/{f=1} f{print} f&&/^\}$/{exit}' "$REPO_DIR/setup-opencode.sh" > "$WORK/persist_path.sh"
mkdir -p "$WORK/home"
HOME="$WORK/home" bash -c '. "$1"; persist_path; persist_path' _ "$WORK/persist_path.sh"
chk "persist-path/bashrc" "1" "$(grep -cF '# opencode-android tool PATH' "$WORK/home/.bashrc")"
chk "persist-path/profile" "1" "$(grep -cF '# opencode-android tool PATH' "$WORK/home/.profile")"
chk "persist-path/export-line" "1" "$(grep -cF 'export PATH="$HOME/.opencode/bin:$HOME/.local/bin:$HOME/.npm-global/bin:$PATH"' "$WORK/home/.bashrc")"

# 16. env-doctor plugin: ships, parses, registered, probe has no substitution
# .mjs: the plugin uses ESM syntax; under Node 20 (the version bootstrap.sh
# installs) a .js file in a bare temp dir is parsed as CommonJS and fails.
awk '/cat > \.opencode\/plugins\/env-doctor\.js <<.*JS/{f=1;next} f&&/^JS$/{exit} f{print}' \
  "$REPO_DIR/setup-opencode.sh" > "$WORK/env-doctor.mjs"
node --check "$WORK/env-doctor.mjs" || { FAIL=$((FAIL+1)); echo "FAIL: env-doctor.js does not parse"; }
grepchk "env-doctor/probe" '\[env-doctor\]' "$WORK/env-doctor.mjs"
# v2: local plugin files are auto-discovered; never list them in the config
nogrepchk "env-doctor/not-registered" 'cfg plugin add "\.opencode/plugins/env-doctor\.js"' "$REPO_DIR/setup-opencode.sh"
awk '/^const REMINDER =/{f=1} f{print} f&&/;$/{exit}' "$WORK/env-doctor.mjs" > "$WORK/reminder.txt"
if grep -qE '\$\(|`' "$WORK/reminder.txt"; then FAIL=$((FAIL+1)); echo "FAIL: env-doctor probe contains \$( ) or backticks"; else PASS=$((PASS+1)); fi

# 16b. the hook must actually fire (otherwise the plugin is a silent no-op).
# It probes PATH regardless of graph existence; the only guard is once per
# session/directory plus wrong-tool silence.
mkdir -p "$WORK/proj"
HOOK="$(node --input-type=module -e '
  const mod = (await import(process.argv[1])).default;
  const hooks = await mod.server({ directory: process.argv[2] });
  const fire = (tool) => { const o = { args: { command: "echo hi" } }; return { o, p: hooks["tool.execute.before"]({ tool }, o) }; };
  const one = fire("bash"); await one.p;
  const two = fire("bash"); await two.p;
  const other = fire("read"); await other.p;
  const ok = one.o.args.command.startsWith("for c in node opencode graphify")
    && two.o.args.command === "echo hi"
    && other.o.args.command === "echo hi";
  console.log(ok ? "true" : "false");
' "file://$WORK/env-doctor.mjs" "$WORK/proj")"
chk "env-doctor/hook-fires" "true" "$HOOK"

# 17. repo instructions: shipped, short, registered (token-diet ratchet)
awk '/cat > \.opencode\/instructions\/INSTRUCTIONS\.md <<.*MD/{f=1;next} f&&/^MD$/{exit} f{print}' \
  "$REPO_DIR/setup-opencode.sh" > "$WORK/INSTRUCTIONS.md"
LINES=$(wc -l < "$WORK/INSTRUCTIONS.md")
if [ "$LINES" -le 90 ]; then PASS=$((PASS+1)); else FAIL=$((FAIL+1)); echo "FAIL: INSTRUCTIONS.md is $LINES lines (max 90)"; fi
grepchk "instructions/verify-section" 'Verify before claiming done' "$WORK/INSTRUCTIONS.md"
grepchk "instructions/registered" 'cfg instruction --add \.opencode/instructions/INSTRUCTIONS\.md' "$REPO_DIR/setup-opencode.sh"

# 18. MCP policy: two servers only; retired ones pruned every run
grepchk "mcp-policy/context7" 'cfg mcp context7' "$REPO_DIR/setup-opencode.sh"
grepchk "mcp-policy/parallel" 'cfg mcp parallel-search' "$REPO_DIR/setup-opencode.sh"
nogrepchk "mcp-policy/tavily-retired" 'cfg mcp tavily' "$REPO_DIR/setup-opencode.sh"
nogrepchk "mcp-policy/exa-retired" 'cfg mcp exa' "$REPO_DIR/setup-opencode.sh"
grepchk "mcp-policy/prune-tavily" 'cfg mcp-rm tavily' "$REPO_DIR/setup-opencode.sh"
grepchk "mcp-policy/prune-exa" 'cfg mcp-rm exa' "$REPO_DIR/setup-opencode.sh"

# 19. gitignore generator: graph output stays untracked, idempotently
awk '/^update_gitignore\(\) \{/{f=1} f{print} f&&/^\}$/{exit}' "$REPO_DIR/setup-opencode.sh" > "$WORK/gitignore.sh"
mkdir -p "$WORK/gi"
( cd "$WORK/gi" && bash -c '. "$1"; update_gitignore; update_gitignore' _ "$WORK/gitignore.sh" )
chk "gitignore/graphify-out" "1" "$(grep -cxF 'graphify-out/' "$WORK/gi/.gitignore")"
chk "gitignore/planning-graphs" "1" "$(grep -cxF '.planning/graphs/' "$WORK/gi/.gitignore")"

# 20. mcp-rm ignores inherited Object keys (no phantom removal)
chk "mcp-rm/prototype-noop" "" "$(cfg mcp-rm constructor 2>/dev/null)"
chk "mcp-rm/prototype-untouched" "true" "$(node -pe 'const c=JSON.parse(require("fs").readFileSync("opencode.json","utf8"));String(!c.mcp||!Object.hasOwn(c.mcp,"constructor"))')"

# 22. default models: Go auth -> opencode-go/glm-5.3-flash for main and small,
# still overridable via GO_MODEL / GO_SMALL_MODEL.
awk '/^detect_go_auth\(\) \{/{f=1} f{print} f&&/^\}$/{exit}' "$REPO_DIR/setup-opencode.sh" > "$WORK/models.sh"
awk '/^write_base_config\(\) \{/{f=1} f{print} f&&/^\}$/{exit}' "$REPO_DIR/setup-opencode.sh" >> "$WORK/models.sh"
mkdir -p "$WORK/mhome/.local/share/opencode"
printf '{"opencode-go":{"type":"api","key":"dummy"}}' > "$WORK/mhome/.local/share/opencode/auth.json"
model_out() {
  HOME="$WORK/mhome" "$@" bash -c '. "$1"; cfg(){ printf "%s\n" "$@"; }; log(){ :; }; need(){ return 1; }; write_base_config' _ "$WORK/models.sh"
}
DEFAULT_OUT=$(model_out)
chk "model/go-default" "2" "$(printf '%s\n' "$DEFAULT_OUT" | grep -cxF 'opencode-go/glm-5.3-flash')"
OVERRIDE_OUT=$(model_out env GO_MODEL=grok-4.7 GO_SMALL_MODEL=mini)
chk "model/go-override-main" "opencode-go/grok-4.7" "$(printf '%s\n' "$OVERRIDE_OUT" | sed -n '2p')"
chk "model/go-override-small" "opencode-go/mini" "$(printf '%s\n' "$OVERRIDE_OUT" | sed -n '3p')"

# 23. per-agent models: plan/build defaults, wired after ECC, never clobbered.
grepchk "agent-models/wired-plan" 'cfg agent-model plan' "$REPO_DIR/setup-opencode.sh"
grepchk "agent-models/wired-build" 'cfg agent-model build' "$REPO_DIR/setup-opencode.sh"
awk '/^detect_go_auth\(\) \{/{f=1} f{print} f&&/^\}$/{exit}' "$REPO_DIR/setup-opencode.sh" > "$WORK/agents.sh"
awk '/^write_agent_models\(\) \{/{f=1} f{print} f&&/^\}$/{exit}' "$REPO_DIR/setup-opencode.sh" >> "$WORK/agents.sh"
AGENT_OUT=$(HOME="$WORK/mhome" bash -c '. "$1"; cfg(){ echo "$*"; }; write_agent_models' _ "$WORK/agents.sh")
chk "agent-models/go-plan" "agent-model plan opencode-go/glm-5.3 --replace-default opencode/big-pickle" "$(printf '%s\n' "$AGENT_OUT" | sed -n '1p')"
chk "agent-models/go-build" "agent-model build opencode-go/glm-5.3-flash --replace-default opencode/big-pickle" "$(printf '%s\n' "$AGENT_OUT" | sed -n '2p')"
cfg agent-model plan custom/keep-me >/dev/null
cfg agent-model plan opencode-go/glm-5.3 >/dev/null
chk "agent-models/no-clobber" "custom/keep-me" "$(node -pe 'JSON.parse(require("fs").readFileSync("opencode.json","utf8")).agent.plan.model')"
# Connecting Go after a keyless install must upgrade the generated Big Pickle
# fallback, but a model the user chose must still survive.
cfg agent-model build opencode/big-pickle >/dev/null
cfg agent-model build opencode-go/glm-5.3-flash --replace-default opencode/big-pickle >/dev/null
chk "agent-models/replaces-fallback" "opencode-go/glm-5.3-flash" "$(node -pe 'JSON.parse(require("fs").readFileSync("opencode.json","utf8")).agent.build.model')"
node -e 'const fs=require("fs");const c=JSON.parse(fs.readFileSync("opencode.json","utf8"));delete c.agent.build.model;fs.writeFileSync("opencode.json",JSON.stringify(c))'
cfg agent-model build custom/keep-me >/dev/null
cfg agent-model build opencode-go/glm-5.3-flash --replace-default opencode/big-pickle >/dev/null
chk "agent-models/keeps-custom-with-replace" "custom/keep-me" "$(node -pe 'JSON.parse(require("fs").readFileSync("opencode.json","utf8")).agent.build.model')"

# 24. bootstrap: "already installed?" must see BOTH proot-distro layouts.
# The 2026 Python rewrite moved containers from installed-rootfs/<alias> to
# containers/<name>/rootfs; checking one path made `install` fail with
# "container 'X' already exists" on setups holding the other layout.
awk '/^container_installed\(\) \{/{f=1} f{print} f&&/^\}$/{exit}' \
  "$REPO_DIR/bootstrap.sh" > "$WORK/pd.sh"
mkdir -p "$WORK/pd/installed-rootfs/ubuntu"
chk "pd/legacy-layout" "0" "$(DISTRO=ubuntu PD_ROOT="$WORK/pd" bash -c '. "$1"; container_installed' _ "$WORK/pd.sh" >/dev/null 2>&1; echo $?)"
rm -rf "$WORK/pd"; mkdir -p "$WORK/pd/containers/ubuntu/rootfs"
chk "pd/new-layout" "0" "$(DISTRO=ubuntu PD_ROOT="$WORK/pd" bash -c '. "$1"; container_installed' _ "$WORK/pd.sh" >/dev/null 2>&1; echo $?)"
rm -rf "$WORK/pd"
mkdir -p "$WORK/nopath"  # stub shadows any real proot-distro: name never matches
printf '#!/bin/sh\necho definitely-not-ubuntu\n' > "$WORK/nopath/proot-distro"
chmod +x "$WORK/nopath/proot-distro"
chk "pd/absent" "1" "$(DISTRO=ubuntu PD_ROOT="$WORK/pd" PATH="$WORK/nopath:$PATH" bash -c '. "$1"; container_installed' _ "$WORK/pd.sh" >/dev/null 2>&1; echo $?)"
rm -rf "$WORK/pd"
mkdir -p "$WORK/pdbin"
printf '#!/bin/sh\necho alpine\necho ubuntu\n' > "$WORK/pdbin/proot-distro"
chmod +x "$WORK/pdbin/proot-distro"
chk "pd/list-fallback" "0" "$(DISTRO=ubuntu PD_ROOT="$WORK/pd" PATH="$WORK/pdbin:$PATH" bash -c '. "$1"; container_installed' _ "$WORK/pd.sh" >/dev/null 2>&1; echo $?)"

# 25. config backup is rolling: a run keeps only the newest opencode.json.bak.*
# (previously every install/re-run stamped a new backup forever).
awk '/^backup_config\(\) \{/{f=1} f{print} f&&/^\}$/{exit}' \
  "$REPO_DIR/setup-opencode.sh" > "$WORK/backup.sh"
mkdir -p "$WORK/bk"
BKOUT="$( cd "$WORK/bk" && echo '{}' > opencode.json \
    && touch opencode.json.bak.00000101000000 opencode.json.bak.00000101000001 \
    && log() { :; } && . "$WORK/backup.sh" && backup_config >/dev/null \
    && printf '%s\n' opencode.json.bak.* )"
chk "bkprune/keep-one" "1" "$(printf '%s\n' "$BKOUT" | grep -c .)"
chk "bkprune/seed-gone" "0" "$(printf '%s' "$BKOUT" | grep -c '00000101')"
# pristine original must survive rolling pruning and never be overwritten by
# later runs (F3: without opencode.json.orig a bad repair could lose the
# user's pre-setup config entirely)
chk "bkprune/orig-kept" "{}" "$(cd "$WORK/bk" && cat opencode.json.orig)"
chk "bkprune/orig-survives-rerun" "{}" "$(cd "$WORK/bk" && printf '{"model":"changed"}' > opencode.json && log() { :; } && . "$WORK/backup.sh" && backup_config >/dev/null && cat opencode.json.orig)"

# 26. ensemble plugin: pinned entry, deduped, synced to both keys, wired
cfg plugin add "@hueyexe/opencode-ensemble@0.18.0" >/dev/null
cfg plugin add "@hueyexe/opencode-ensemble@0.18.0" >/dev/null
chk "ensemble/pinned-single" "1" "$(node -pe 'JSON.parse(require("fs").readFileSync("opencode.json","utf8")).plugin.filter(p=>p==="@hueyexe/opencode-ensemble@0.18.0").length')"
chk "ensemble/keys-synced" "yes" "$(node -pe 'const c=JSON.parse(require("fs").readFileSync("opencode.json","utf8"));JSON.stringify(c.plugin)===JSON.stringify(c.plugins)?"yes":"mismatch"')"
grepchk "ensemble/wired" 'cfg plugin add "@hueyexe/opencode-ensemble@0.18.0"' "$REPO_DIR/setup-opencode.sh"
grepchk "ensemble/guard" 'ENABLE_ENSEMBLE:-1' "$REPO_DIR/setup-opencode.sh"

# 27. secure profile ships the ensemble worktree carve-out; template mirror
# stays a byte-level mirror of what cfg security secure writes on a fresh config
rm -f opencode.json
cfg security secure >/dev/null
chk "secure/worktree-allow" "allow" "$(node -pe 'JSON.parse(require("fs").readFileSync("opencode.json","utf8")).permission.external_directory["~/.local/share/opencode/worktree/**"]')"
chk "secure/template-mirror" "in-sync" "$(node -e 'const fs=require("fs");const c=JSON.parse(fs.readFileSync("opencode.json","utf8"));const t=JSON.parse(fs.readFileSync(process.argv[1],"utf8"));console.log(JSON.stringify(c.permission)===JSON.stringify(t.permission)?"in-sync":"drift")' "$REPO_DIR/templates/security-profile.json")"
# migration: existing explicit permission gains the key without losing user rules
node -e 'const fs=require("fs");const c=JSON.parse(fs.readFileSync("opencode.json","utf8"));c.permission.external_directory={"/var/tmp/*":"ask"};fs.writeFileSync("opencode.json",JSON.stringify(c))'
cfg security secure >/dev/null
chk "secure/migrate-worktree" "allow" "$(node -pe 'JSON.parse(require("fs").readFileSync("opencode.json","utf8")).permission.external_directory["~/.local/share/opencode/worktree/**"]')"
chk "secure/migrate-keeps-user" "ask" "$(node -pe 'JSON.parse(require("fs").readFileSync("opencode.json","utf8")).permission.external_directory["/var/tmp/*"]')"

# 28. obsidian-skills: global ~/.config path (the upstream README's install
# path is not in opencode's discovery table), clone once then pull on re-runs
awk '/^install_obsidian_skills\(\) \{/{f=1} f{print} f&&/^\}$/{exit}' \
  "$REPO_DIR/setup-opencode.sh" > "$WORK/obsidian.sh"
mkdir -p "$WORK/ostub"
cat > "$WORK/ostub/git" <<'STUB'
#!/bin/sh
echo "$*" >> "$GIT_LOG"
d=""
for a in "$@"; do case "$a" in /*) d="$a";; esac; done
case " $* " in *" clone "*) [ -n "$d" ] && mkdir -p "$d/.git" "$d/plugins/obsidian/skills" ;; esac
exit 0
STUB
chmod +x "$WORK/ostub/git"
: > "$WORK/git.log"
mkdir -p "$WORK/ohome"
HOME="$WORK/ohome" GIT_LOG="$WORK/git.log" PATH="$WORK/ostub:$PATH" \
  bash -c '. "$1"; install_obsidian_skills >/dev/null 2>&1; install_obsidian_skills >/dev/null 2>&1' _ "$WORK/obsidian.sh"
chk "obsidian/clone-once" "1" "$(grep -c '^clone ' "$WORK/git.log")"
chk "obsidian/pull-on-rerun" "1" "$(grep -c 'pull --ff-only' "$WORK/git.log")"
chk "obsidian/global-path" "1" "$(grep -c 'config/opencode/skills/obsidian-skills$' "$WORK/git.log")"
chk "obsidian/upstream-url" "1" "$(grep -c 'https://github.com/obsidianmd/obsidian-skills.git' "$WORK/git.log")"
nogrepchk "obsidian/no-stale-path" '\.opencode/skills' "$WORK/obsidian.sh"
grepchk "obsidian/step-wired" 'SKIP_OBSIDIAN_SKILLS:-0' "$REPO_DIR/setup-opencode.sh"

# 29. AGENTS.md project-notes placeholder: marker-guarded, appended once,
# works on a missing AGENTS.md too (runs on every setup, even DOCTOR_ONLY)
awk '/^ensure_project_notes\(\) \{/{f=1} f{print} f&&/^\}$/{exit}' \
  "$REPO_DIR/setup-opencode.sh" > "$WORK/notes.sh"
mkdir -p "$WORK/nhome"
(cd "$WORK/nhome" && HOME="$WORK/nhome" bash -c '. "$1"; ensure_project_notes >/dev/null 2>&1; ensure_project_notes >/dev/null 2>&1' _ "$WORK/notes.sh")
chk "notes/appended-once" "1" "$(grep -c '## Project notes (fill me in)' "$WORK/nhome/AGENTS.md")"
grepchk "notes/editable-hint" 'write anything an agent should know' "$WORK/nhome/AGENTS.md"
grepchk "notes/created-from-scratch" '# AGENTS.md' "$WORK/nhome/AGENTS.md"
# weak-marker class: an AGENTS.md that merely MENTIONS "## Project notes"
# (e.g. repo invariants) must still get the real section appended
mkdir -p "$WORK/nhome2"
printf '# My project\n\nSetup notes: see the ## Project notes section below.\n' > "$WORK/nhome2/AGENTS.md"
(cd "$WORK/nhome2" && HOME="$WORK/nhome2" bash -c '. "$1"; ensure_project_notes >/dev/null 2>&1' _ "$WORK/notes.sh")
chk "notes/mention-only-still-appends" "1" "$(grep -c '## Project notes (fill me in)' "$WORK/nhome2/AGENTS.md")"
grepchk "notes/wired-always" 'run_step "project notes"' "$REPO_DIR/setup-opencode.sh"

# 30. audit regressions: F1 repo URL + piped bootstrap, F2 repo-vs-generic
# instructions, F4 profileOf superset labeling, F13 persist_path under DOCTOR_ONLY
nogrepchk "f1/no-placeholder-default" 'OC_ANDROID_REPO:-https://github.com/YOUR-USER' "$REPO_DIR/bootstrap.sh"
grepchk "f1/default-repo" 'OC_ANDROID_REPO:-https://github.com/Inigo-Antony/opencode-android' "$REPO_DIR/bootstrap.sh"
grepchk "f1/b-source-guard" 'BASH_SOURCE\[0\]:-' "$REPO_DIR/bootstrap.sh"
# F2: foreign projects get the short fill-in template, this repo its own ruleset
awk '/^write_repo_instructions\(\) \{/{f=1} f{print} f&&/^\}$/{exit}' \
  "$REPO_DIR/setup-opencode.sh" > "$WORK/repoins.sh"
mkdir -p "$WORK/fproj"
(cd "$WORK/fproj" && ROOT="$WORK/fproj" bash -c '. "$1"; cfg(){ :; }; write_repo_instructions' _ "$WORK/repoins.sh")
chk "f2/generic-short" "yes" "$(awk 'END{print (NR<=30)?"yes":"no"}' "$WORK/fproj/.opencode/instructions/INSTRUCTIONS.md")"
nogrepchk "f2/generic-no-repo-rules" 'Bash-only' "$WORK/fproj/.opencode/instructions/INSTRUCTIONS.md"
mkdir -p "$WORK/rproj"; touch "$WORK/rproj/bootstrap.sh" "$WORK/rproj/setup-opencode.sh"
(cd "$WORK/rproj" && ROOT="$WORK/rproj" bash -c '. "$1"; cfg(){ :; }; write_repo_instructions' _ "$WORK/repoins.sh")
grepchk "f2/repo-gets-repo-rules" 'Bash-only' "$WORK/rproj/.opencode/instructions/INSTRUCTIONS.md"
# F4: profile label is a superset check — user additions stay "secure"
# (test 6), but a weakened or removed secure rule drops to "custom"
rm -f opencode.json
cfg security secure >/dev/null
node -e 'const fs=require("fs");const c=JSON.parse(fs.readFileSync("opencode.json","utf8"));c.permission.bash["dd *"]="allow";fs.writeFileSync("opencode.json",JSON.stringify(c))'
chk "f4/weakened-rule-custom" "profile=custom" "$(cfg security keep)"
node -e 'const fs=require("fs");const c=JSON.parse(fs.readFileSync("opencode.json","utf8"));delete c.permission.bash["rm -fr /*"];fs.writeFileSync("opencode.json",JSON.stringify(c))'
chk "f4/removed-rule-custom" "profile=custom" "$(cfg security keep)"
# F13: the probe's own advice must work — persist_path runs even under
# DOCTOR_ONLY, i.e. outside the DOCTOR_ONLY guard
awk '/^backup_config$/{f=1} f{print}' "$REPO_DIR/setup-opencode.sh" > "$WORK/runblock.txt"
awk '/^if \[ "\$\{DOCTOR_ONLY:-0\}" != "1" \]; then$/{f=1} f{print} f&&/^fi$/{exit}' "$WORK/runblock.txt" > "$WORK/doblock.txt"
nogrepchk "f13/persist-not-in-guard" 'persist_path' "$WORK/doblock.txt"
grepchk "f13/persist-wired" 'run_step "PATH persistence"' "$WORK/runblock.txt"
# probe now tells the user WHICH fix applies (installed-but-no-PATH vs absent)
grepchk "f13/probe-installed-msg" 'installed but missing from PATH' "$WORK/env-doctor.mjs"
grepchk "f13/probe-not-installed-msg" 'not installed - run: bash setup-opencode.sh' "$WORK/env-doctor.mjs"

# 31. audit regressions: F5 agent/command diet (cfg ecc allowlist + prune)
# and F6 AGENTS.md diet with generic docs/agents-md-template.txt
cat > "$WORK/ecc.json" <<'ECCJS'
{"agent":{"build":{"mode":"primary"},"planner":{"mode":"subagent"},"e2e-runner":{"mode":"subagent"},"python-reviewer":{"mode":"subagent"},"go-reviewer":{"mode":"subagent"}},"command":{"plan":{"agent":"planner"},"e2e":{"agent":"e2e-runner"},"verify":{},"learn":{}}}
ECCJS
rm -f opencode.json
cfg ecc "$WORK/ecc.json" >/dev/null
chk "f5/default-agents" "build,planner,python-reviewer" "$(node -pe 'Object.keys(JSON.parse(require("fs").readFileSync("opencode.json","utf8")).agent).sort().join(",")')"
chk "f5/orphan-commands-dropped" "learn,plan,verify" "$(node -pe 'Object.keys(JSON.parse(require("fs").readFileSync("opencode.json","utf8")).command).sort().join(",")')"
# all: the escape hatch — nothing filtered
rm -f opencode.json
ECC_AGENTS=all cfg ecc "$WORK/ecc.json" >/dev/null
chk "f5/all-no-filter" "build,e2e-runner,go-reviewer,planner,python-reviewer" "$(node -pe 'Object.keys(JSON.parse(require("fs").readFileSync("opencode.json","utf8")).agent).sort().join(",")')"
# extension: a comma-list entry outside the default allowlist is kept
rm -f opencode.json
ECC_AGENTS=go-reviewer cfg ecc "$WORK/ecc.json" >/dev/null
node -pe 'JSON.parse(require("fs").readFileSync("opencode.json","utf8")).agent["go-reviewer"]' >/dev/null 2>&1 \
  && chk "f5/extend-extra-agent" "kept" "kept" \
  || chk "f5/extend-extra-agent" "kept" "dropped"
# re-run repair: an agent a previous run copied from ECC is pruned when no
# longer allowed — unless the user modified it (deep-equal check)
rm -f opencode.json
node -e 'const fs=require("fs");fs.writeFileSync("opencode.json",JSON.stringify({agent:{"e2e-runner":{"mode":"subagent"},"planner":{"mode":"subagent","model":"user-pick"}}}))'
cfg ecc "$WORK/ecc.json" >/dev/null
chk "f5/prune-unmodified" "undefined" "$(node -pe 'JSON.parse(require("fs").readFileSync("opencode.json","utf8")).agent["e2e-runner"] ?? "undefined"')"
chk "f5/prune-keeps-tweaked" "user-pick" "$(node -pe 'JSON.parse(require("fs").readFileSync("opencode.json","utf8")).agent.planner.model')"
# F6: AGENTS.md is a diet summary, template is generic — never identical again
chk "f6/differs-template" "differ" "$(cmp -s "$REPO_DIR/AGENTS.md" "$REPO_DIR/docs/agents-md-template.txt" && echo same || echo differ)"
nogrepchk "f6/template-generic" 'opencode-android' "$REPO_DIR/docs/agents-md-template.txt"
SIZE=$(wc -c < "$REPO_DIR/AGENTS.md")
chk "f6/agents-md-diet" "yes" "$([ "$SIZE" -lt 3072 ] && echo yes || echo no)"
grepchk "f6/notes-kept" '## Project notes (fill me in)' "$REPO_DIR/AGENTS.md"
grepchk "f6/maintaining-pointer" 'docs/MAINTAINING.md' "$REPO_DIR/AGENTS.md"

# 32. audit regressions: F7 supply-chain pins, F8 ECC cache
# no floating sources left in the installer
nogrepchk "f7/gsd-not-latest" 'get-shit-done-cc@latest' "$REPO_DIR/setup-opencode.sh"
grepchk "f7/gsd-pinned" 'get-shit-done-cc@\${GSD_VERSION}' "$REPO_DIR/setup-opencode.sh"
grepchk "f7/graphify-pinned" 'graphifyy==\${GRAPHIFY_VERSION}' "$REPO_DIR/setup-opencode.sh"
nogrepchk "f7/graphify-bare-install" 'install graphifyy$' "$REPO_DIR/setup-opencode.sh"
grepchk "f7/ecc-ref-pin" 'ECC_REF:-3f14a10' "$REPO_DIR/setup-opencode.sh"
grepchk "f7/dcp-pinned" 'opencode-dcp@\${DCP_VERSION}' "$REPO_DIR/setup-opencode.sh"
grepchk "f7/shell-strategy-sha" '1303f24df1649202834e052f1d66560ed186e413' "$REPO_DIR/setup-opencode.sh"
nogrepchk "f7/no-floating-instruction" 'cfg instruction --add "\$SHELL_STRATEGY_URL"' "$REPO_DIR/setup-opencode.sh"
grepchk "f8/ecc-cache" 'opencode-android/ecc' "$REPO_DIR/setup-opencode.sh"
grepchk "f8/ecc-refresh-escape" 'ECC_REFRESH' "$REPO_DIR/setup-opencode.sh"
# instruction --remove drops a retired source and can delete the key entirely
rm -f opencode.json
cfg instruction --add "retired-url" >/dev/null
cfg instruction --remove "retired-url" >/dev/null
chk "f7/instruction-remove" "undefined" "$(node -pe 'JSON.parse(require("fs").readFileSync("opencode.json","utf8")).instructions ?? "undefined"')"

# 33. audit regressions: F10 memoized Go-auth detection, F12 docs accuracy, F9 ensemble cost note
# detect_go_auth spawns `opencode auth list` at most once, even when called 3x
# (the stub is invoked inside a command substitution, so count via a log file)
awk '/^detect_go_auth\(\) \{/{f=1} f{print} f&&/^\}$/{exit}' "$REPO_DIR/setup-opencode.sh" > "$WORK/goauth.sh"
mkdir -p "$WORK/f10home/.local/share/opencode"
cat > "$WORK/f10a.sh" <<'EOS'
export HOME="$F10_HOME"
source "$1/goauth.sh"
need() { return 0; }
opencode() { echo call >> "$SPAWN_LOG"; echo opencode-go/glm; }
unset _GO_AUTH_LISTED _GO_AUTH_LIST
detect_go_auth && detect_go_auth && detect_go_auth || exit 9
EOS
F10_HOME="$WORK/f10home" SPAWN_LOG="$WORK/spawns.log" bash "$WORK/f10a.sh" "$WORK"
chk "f10/memoize-one-spawn" "1" "$(grep -c call "$WORK/spawns.log")"
# auth.json hit short-circuits before any spawn
echo '{"opencode-go":{"key":"x"}}' > "$WORK/f10home/.local/share/opencode/auth.json"
rm -f "$WORK/spawns.log"
cat > "$WORK/f10b.sh" <<'EOS'
export HOME="$1"
source "$2/goauth.sh"
need() { return 0; }
opencode() { echo call >> "$SPAWN_LOG"; echo anything; }
unset _GO_AUTH_LISTED _GO_AUTH_LIST
detect_go_auth && detect_go_auth || exit 9
EOS
F10_HOME=ignore SPAWN_LOG="$WORK/spawns.log" bash "$WORK/f10b.sh" "$WORK/f10home" "$WORK"
chk "f10/authfile-shortcircuit" "0" "$(grep -c call "$WORK/spawns.log" 2>/dev/null || echo 0)"
# SECURITY.md must not reference rules that do not exist
nogrepchk "f12/no-web-deny" 'web-deny' "$REPO_DIR/docs/SECURITY.md"
# README documents ensemble's RAM/token cost next to the flag
grepchk "f9/ensemble-cost-note" 'RAM and tokens' "$REPO_DIR/README.md"
grepchk "f9/maintaining-ensemble-note" 'multiplies RAM and token' "$REPO_DIR/docs/MAINTAINING.md"

# 34. v2 plugin repair: local paths and ecc-universal stripped, dcp pinned and
# deduped, both plugin keys identical, and doctor is idempotent.
rm -f opencode.json
node -e 'const fs=require("fs");fs.writeFileSync("opencode.json",JSON.stringify({
  plugin:[".opencode/plugins/graphify.js","ecc-universal@2.2.3","@tarquinen/opencode-dcp","@tarquinen/opencode-dcp@3.2.1",".opencode/plugins/env-doctor.js"],
  plugins:["ecc-universal","@tarquinen/opencode-dcp","~/.config/opencode/plugins/x.ts","file:/tmp/x.js"]
}))'
cfg doctor >/dev/null
chk "v2/plugins-clean" '["@tarquinen/opencode-dcp@3.2.1"]' "$(node -pe 'JSON.stringify(JSON.parse(require("fs").readFileSync("opencode.json","utf8")).plugins)')"
chk "v2/plugin-equals-plugins" "yes" "$(node -pe 'const c=JSON.parse(require("fs").readFileSync("opencode.json","utf8"));JSON.stringify(c.plugin)===JSON.stringify(c.plugins)?"yes":"mismatch"')"
# cfg plugin add must not reintroduce a local-path entry
BEFORE_PLUGINS=$(node -pe 'JSON.stringify(JSON.parse(require("fs").readFileSync("opencode.json","utf8")).plugins)')
cfg plugin add ".opencode/plugins/graphify.js" >/dev/null 2>&1
chk "v2/plugin-add-local-rejected" "$BEFORE_PLUGINS" "$(node -pe 'JSON.stringify(JSON.parse(require("fs").readFileSync("opencode.json","utf8")).plugins)')"
# doctor is idempotent: a second repair pass leaves the artifact byte-identical
cfg doctor >/dev/null 2>&1 && cp opencode.json "$WORK/doctor-once.json"
cfg doctor >/dev/null 2>&1
chk "v2/doctor-idempotent" "same" "$(cmp -s opencode.json "$WORK/doctor-once.json" && echo same || echo changed)"
# changed-files (the dropped ecc-universal tool) is pruned from existing configs
node -e 'const fs=require("fs");const c=JSON.parse(fs.readFileSync("opencode.json","utf8"));c.agent={build:{mode:"primary",tools:{write:true,"changed-files":true}}};fs.writeFileSync("opencode.json",JSON.stringify(c))'
cfg doctor >/dev/null
chk "v2/changed-files-removed" "undefined" "$(node -pe 'JSON.parse(require("fs").readFileSync("opencode.json","utf8")).agent.build.tools["changed-files"] ?? "undefined"')"

# 35. rework R1: opencode pin present and overridable
grepchk "r1/pin-constant" '^OPENCODE_PIN="1.19.6"$' "$REPO_DIR/setup-opencode.sh"
grepchk "r1/pin-default-override" 'OPENCODE_VERSION="\${OPENCODE_VERSION:-\$OPENCODE_PIN}"' "$REPO_DIR/setup-opencode.sh"
chk "r1/pin-resolves-default" "1.19.6" "$(eval "$(grep -E '^OPENCODE_(PIN|VERSION)=' "$REPO_DIR/setup-opencode.sh")"; echo "$OPENCODE_VERSION")"
chk "r1/pin-overridable" "latest" "$(export OPENCODE_VERSION=latest; eval "$(grep -E '^OPENCODE_(PIN|VERSION)=' "$REPO_DIR/setup-opencode.sh")"; echo "$OPENCODE_VERSION")"

# 36. rework R2: launcher parses and carries the server-password wiring,
# runs as the container user (so auth/sessions and the pin resolve), and
# never re-introduces a Termux bind or Termux-side password file
chk "r2/oc-syntax" "0" "$(bash -n "$REPO_DIR/bin/oc" >/dev/null 2>&1; echo $?)"
grepchk "r2/oc-server-password" 'OPENCODE_SERVER_PASSWORD' "$REPO_DIR/bin/oc"
grepchk "r2/oc-user-flag" 'proot-distro login --isolated --user' "$REPO_DIR/bin/oc"
grepchk "r2/oc-user-generic" 'OC_ANDROID_USER:-root' "$REPO_DIR/bin/oc"
grepchk "r2/oc-env-file" 'opencode-android/oc\.env' "$REPO_DIR/bin/oc"
grepchk "r2/oc-pin-path" '\.opencode/bin:\$PATH' "$REPO_DIR/bin/oc"
grepchk "r2/oc-project-dir" '\-\-dir' "$REPO_DIR/bin/oc"
grepchk "r2/oc-web-credential" 'user: opencode' "$REPO_DIR/bin/oc"
grepchk "r2/oc-validates-names" 'invalid OC_ANDROID_USER' "$REPO_DIR/bin/oc"
nogrepchk "r2/oc-no-termux-bind" 'login .*--bind' "$REPO_DIR/bin/oc"
nogrepchk "r2/oc-no-termux-password-file" 'opencode-android/server\.env' "$REPO_DIR/bin/oc"

# 37. rework R6: backup guard — version change aborts without a fresh backup,
# proceeds with a fresh one or with FORCE=1. Stubs keep this network-free and
# independent of the host's installed opencode.
sed -n '/^# Version pin (rework R1)/,/^OPENCODE_VERSION=/p' "$REPO_DIR/setup-opencode.sh" > "$WORK/r6lib.sh"
sed -n '/^# ---------- 1. opencode (pinned, rework R1)/,/^}/p' "$REPO_DIR/setup-opencode.sh" >> "$WORK/r6lib.sh"
mkdir -p "$WORK/r6bin"
printf '#!/usr/bin/env bash\necho "opencode v2.4.3"\n' > "$WORK/r6bin/opencode"
printf '#!/usr/bin/env bash\nexit 0\n' > "$WORK/r6bin/curl"
printf '#!/usr/bin/env bash\nexit 0\n' > "$WORK/r6bin/npm"
chmod +x "$WORK/r6bin"/*
R6_PRELUDE='log(){ printf "[log] %s\n" "$*"; }; fail(){ printf "[fail] %s\n" "$*" >&2; }; need(){ command -v "$1" >/dev/null 2>&1; }'
mkdir -p "$WORK/r6-empty" "$WORK/r6-home-empty"
OUT="$(HOME="$WORK/r6-home-empty" OPENCODE_BACKUP_DIR="$WORK/r6-empty" PATH="$WORK/r6bin:$PATH" bash -c "$R6_PRELUDE; source \"\$1\"; install_opencode" _ "$WORK/r6lib.sh" 2>&1)"
chk "r6/guard-aborts" "1" "$?"
chk "r6/guard-message" "yes" "$(echo "$OUT" | grep -q 'Refusing to change the installed opencode version' && echo yes || echo no)"
mkdir -p "$WORK/r6-backup"
touch "$WORK/r6-backup/opencode-android-backup-20261202-000000.tar.gz"
OUT="$(HOME="$WORK/r6-home-empty" OPENCODE_BACKUP_DIR="$WORK/r6-backup" PATH="$WORK/r6bin:$PATH" bash -c "$R6_PRELUDE; source \"\$1\"; install_opencode" _ "$WORK/r6lib.sh" 2>&1)"
chk "r6/backup-proceeds" "yes" "$(echo "$OUT" | grep -q 'Installing opencode' && echo yes || echo no)"
OUT="$(HOME="$WORK/r6-home-empty" OPENCODE_BACKUP_DIR="$WORK/r6-empty" FORCE=1 PATH="$WORK/r6bin:$PATH" bash -c "$R6_PRELUDE; source \"\$1\"; install_opencode" _ "$WORK/r6lib.sh" 2>&1)"
chk "r6/force-proceeds" "yes" "$(echo "$OUT" | grep -q 'Installing opencode' && echo yes || echo no)"
# Production default (no OPENCODE_BACKUP_DIR): the guard must read the
# container-visible stamp that `oc backup` writes. A container-side `find` of
# the Termux home can never succeed, so this is the path that actually runs.
mkdir -p "$WORK/r6-home-fresh"
OUT="$(HOME="$WORK/r6-home-empty" PATH="$WORK/r6bin:$PATH" bash -c "$R6_PRELUDE; source \"\$1\"; install_opencode" _ "$WORK/r6lib.sh" 2>&1)"
chk "r6/default-stamp-aborts" "yes" "$(echo "$OUT" | grep -q 'Refusing to change the installed opencode version' && echo yes || echo no)"
date +%s > "$WORK/r6-home-fresh/.oc-last-backup"
OUT="$(HOME="$WORK/r6-home-fresh" PATH="$WORK/r6bin:$PATH" bash -c "$R6_PRELUDE; source \"\$1\"; install_opencode" _ "$WORK/r6lib.sh" 2>&1)"
chk "r6/default-stamp-proceeds" "yes" "$(echo "$OUT" | grep -q 'Installing opencode' && echo yes || echo no)"
# A stale stamp must abort again.
printf '0\n' > "$WORK/r6-home-empty/.oc-last-backup"
OUT="$(HOME="$WORK/r6-home-empty" PATH="$WORK/r6bin:$PATH" bash -c "$R6_PRELUDE; source \"\$1\"; install_opencode" _ "$WORK/r6lib.sh" 2>&1)"
chk "r6/stale-stamp-aborts" "yes" "$(echo "$OUT" | grep -q 'Refusing to change' && echo yes || echo no)"
grepchk "r6/oc-writes-stamp" 'oc-last-backup' "$REPO_DIR/bin/oc"

# 37b. bootstrap: SCRIPT_DIR must be defined before the oc installer uses it
# (set -u aborts on an unbound var), and the launcher must be staged + syntax-
# checked before it replaces the install path.
OC_LINE=$(grep -n 'Installing oc launcher' "$REPO_DIR/bootstrap.sh" | cut -d: -f1)
SD_LINE=$(grep -n '^SCRIPT_DIR=""' "$REPO_DIR/bootstrap.sh" | head -1 | cut -d: -f1)
chk "bootstrap/script-dir-before-oc" "yes" "$([ -n "$OC_LINE" ] && [ -n "$SD_LINE" ] && [ "$SD_LINE" -lt "$OC_LINE" ] && echo yes || echo no)"
grepchk "bootstrap/oc-staged" 'oc_tmp' "$REPO_DIR/bootstrap.sh"
grepchk "bootstrap/oc-syntax-checked" 'bash -n "\$oc_tmp"' "$REPO_DIR/bootstrap.sh"

# 37c. first-install hardening (install-path audit):
# - tmux is installed even when proot-distro already exists (previously it was
#   only installed inside the proot-distro-missing branch, so `oc` failed);
# - a failed container login must not print "Done";
# - a default configured project is created, so bare `oc` is not an empty /root;
# - re-runs must not delete the project that holds the config backups;
# - the container command must not consume the piped bootstrap script on stdin.
grepchk "bootstrap/tmux-probed" 'command -v tmux' "$REPO_DIR/bootstrap.sh"
grepchk "bootstrap/tmux-installed" 'pkg install -y tmux' "$REPO_DIR/bootstrap.sh"
grepchk "bootstrap/checks-container-status" 'Setup inside \$DISTRO failed' "$REPO_DIR/bootstrap.sh"
grepchk "bootstrap/default-project" 'mkdir -p /root/code/app' "$REPO_DIR/bootstrap.sh"
nogrepchk "bootstrap/no-rm-project" 'rm -rf "\$ROOTFS/root/opencode-android"' "$REPO_DIR/bootstrap.sh"
grepchk "bootstrap/stays-off-stdin" '< /dev/null' "$REPO_DIR/bootstrap.sh"

# 37d. oc: bare `oc` opens the configured default project (not the container
# home), `oc help` works, and `oc web` takes the same wake lock as the TUI.
grepchk "oc/default-project" 'OC_ANDROID_PROJECT:-/root/code/app' "$REPO_DIR/bin/oc"
grepchk "oc/default-config-check" 'opencode\.json' "$REPO_DIR/bin/oc"
chk "oc/help-word" "usage" "$(HOME="$WORK" bash "$REPO_DIR/bin/oc" help 2>/dev/null | cut -d: -f1)"
chk "oc/web-wake-lock" "yes" "$([ "$(grep -c 'termux-wake-lock' "$REPO_DIR/bin/oc")" -ge 2 ] && echo yes || echo no)"
# The real sandbox flag: default proot-distro login binds Termux home and
# /sdcard. Both the helper and the tmux backend must pass --isolated.
chk "oc/isolated-logins" "2" "$(grep -c 'proot-distro login --isolated' "$REPO_DIR/bin/oc")"
grepchk "bootstrap/isolated-login" 'proot-distro login --isolated' "$REPO_DIR/bootstrap.sh"

# 37e. setup must exit non-zero when a core step (opencode/base config/
# security/agent models) fails, so bootstrap cannot report a broken install.
grepchk "setup/core-failure-exit" 'Core setup incomplete' "$REPO_DIR/setup-opencode.sh"

# 38. rework R8: no secrets reach opencode.json or the generators
nogrepchk "r8/no-server-password-in-json" 'OPENCODE_SERVER_PASSWORD' opencode.json
nogrepchk "r8/no-server-password-in-setup" 'OPENCODE_SERVER_PASSWORD' "$REPO_DIR/setup-opencode.sh"
if grep -qE '"[A-Za-z0-9+/]{40,}={0,2}"' opencode.json; then
  FAIL=$((FAIL+1)); echo "FAIL: r8/no-long-secret-blob (40+ base64-looking chars inside opencode.json)"
else
  PASS=$((PASS+1))
fi

# 39. README test-count ratchet: the badge and the repo-layout line must match
# the real suite size, so docs cannot drift stale again (they said "29 checks"
# long after the suite passed that). EXPECTED includes these two checks.
EXPECTED=$((PASS+2))
chk "readme/badge-count" "$EXPECTED" "$(sed -n 's|.*badge/tests-\([0-9]*\)%20checks.*|\1|p' "$REPO_DIR/README.md")"
chk "readme/layout-count" "$EXPECTED" "$(sed -n 's|.*Automated test battery (\([0-9]*\) checks).*|\1|p' "$REPO_DIR/README.md")"

echo
echo "PASS=$PASS FAIL=$FAIL"
[ "$FAIL" -eq 0 ] || exit 1
