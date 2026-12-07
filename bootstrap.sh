#!/usr/bin/env bash
# bootstrap.sh — Termux side of opencode-android
#
# Installs proot-distro + Ubuntu, drops the opencode-android files into the
# container, and runs setup-opencode.sh inside it — in one shot.
#
# One-liner. HEAD follows the repo's default branch, so forks work whether
# they use main, master or anything else:
#   curl -fsSL https://raw.githubusercontent.com/Inigo-Antony/opencode-android/HEAD/bootstrap.sh | bash
#
# Repo override (point it at your fork):
#   OC_ANDROID_REPO=https://github.com/YOUR-USER/opencode-android bootstrap.sh
#
# Security note: the container is mounted WITHOUT your Termux home (no
# --termux-home). That is the point — opencode and every command it runs
# cannot see or touch your main Termux/Android files. docs/SECURITY.md

set -uo pipefail

DISTRO="${OC_ANDROID_DISTRO:-ubuntu}"
REPO_URL="${OC_ANDROID_REPO:-https://github.com/Inigo-Antony/opencode-android}"
# Empty = clone the remote's default branch (works for main, master, ...).
BRANCH="${OC_ANDROID_BRANCH:-}"

# The directory this script lives in. Empty when piped via curl|bash:
# BASH_SOURCE is empty, and "dirname ." would wrongly resolve to the cwd.
SCRIPT_DIR=""
if [ -n "${BASH_SOURCE[0]:-}" ]; then
  SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" 2>/dev/null && pwd)" || SCRIPT_DIR=""
fi

log()  { printf '\033[1;36m==>\033[0m %s\n' "$*"; }
fail() { printf '\033[1;31m[fail]\033[0m %s\n' "$*" >&2; }

# ---------- sanity ----------
if [ -z "${TERMUX_VERSION:-}" ] && [ ! -d "/data/data/com.termux" ]; then
  fail "This script must run in Termux (not inside a proot session, not on regular Linux)."
  exit 1
fi
command -v proot-distro >/dev/null 2>&1 || {
  log "Installing proot-distro + tmux (rework R2: tmux keeps the opencode backend alive)"
  if pkg update -y && pkg install -y proot-distro tmux; then :; else
    fail "pkg install proot-distro tmux failed"
    exit 1
  fi
}

# ---------- oc: Termux-side launcher (rework R2) ----------
# Installed to $PREFIX/bin so `oc` works from any Termux prompt. When piped
# via curl|bash there is no local bin/oc, so fetch it from the repo instead.
log "Installing oc launcher"
mkdir -p "$PREFIX/bin"
oc_tmp="$PREFIX/bin/.oc.new.$$"
if [ -n "$SCRIPT_DIR" ] && [ -f "$SCRIPT_DIR/bin/oc" ]; then
  cp "$SCRIPT_DIR/bin/oc" "$oc_tmp" \
    || { rm -f "$oc_tmp"; fail "could not copy bin/oc"; exit 1; }
else
  # Fetch to a temp file first: a partial transfer must never leave a truncated
  # executable at the install path. OC_SHA256 is an optional integrity pin;
  # without it, at least reject anything that is not valid shell.
  ref="${BRANCH:-HEAD}"
  curl -fsSL --retry 3 "$REPO_URL/raw/$ref/bin/oc" -o "$oc_tmp" \
    || { rm -f "$oc_tmp"; fail "could not fetch bin/oc from $REPO_URL"; exit 1; }
  if [ -n "${OC_SHA256:-}" ]; then
    printf '%s  %s\n' "$OC_SHA256" "$oc_tmp" | sha256sum -c - >/dev/null 2>&1 \
      || { rm -f "$oc_tmp"; fail "bin/oc checksum mismatch (OC_SHA256)"; exit 1; }
  fi
fi
bash -n "$oc_tmp" || { rm -f "$oc_tmp"; fail "downloaded bin/oc is not valid shell"; exit 1; }
mv -f "$oc_tmp" "$PREFIX/bin/oc"
chmod 755 "$PREFIX/bin/oc"

# ---------- distro ----------
# proot-distro's 2026 Python rewrite moved containers from
# installed-rootfs/<alias> to containers/<name>/rootfs (and migrates old
# ones on first login). Checking one path misses the other layout, whose
# `install` then dies with "container 'X' already exists" — ask both,
# then proot-distro itself as a last resort.
PD_ROOT="$PREFIX/var/lib/proot-distro"
container_installed() {
  [ -d "$PD_ROOT/containers/$DISTRO/rootfs" ] && return 0
  [ -d "$PD_ROOT/installed-rootfs/$DISTRO" ] && return 0
  proot-distro list --quiet 2>/dev/null | grep -qx "$DISTRO" && return 0
  return 1
}

if container_installed; then
  log "proot distro '$DISTRO' already installed"
else
  log "Installing proot distro: $DISTRO (downloads ~200-400 MB)"
  proot-distro install "$DISTRO" || { fail "proot-distro install $DISTRO failed"; exit 1; }
fi

# Locate the container rootfs on disk — layout depends on proot-distro
# version (containers/<name>/rootfs since the 2026 rewrite).
ROOTFS=""
for _rf in "$PD_ROOT/containers/$DISTRO/rootfs" "$PD_ROOT/installed-rootfs/$DISTRO"; do
  if [ -d "$_rf" ]; then ROOTFS="$_rf"; break; fi
done

# Move the repo files into the container if they are next to this script
# and the rootfs is locatable, otherwise clone inside the container
# (needs the repo public — see README).
if [ -n "$SCRIPT_DIR" ] && [ -f "$SCRIPT_DIR/setup-opencode.sh" ]; then
  if [ -n "$ROOTFS" ]; then
    log "Copying opencode-android files into the container"
    rm -rf "$ROOTFS/root/opencode-android"
    mkdir -p "$ROOTFS/root/opencode-android"
    cp -R "$SCRIPT_DIR/." "$ROOTFS/root/opencode-android/"
  else
    log "Container rootfs not found on disk (proot-distro layout unknown);"
    log "the container will clone $REPO_URL instead"
  fi
else
  log "No local repo next to the script; the container will clone $REPO_URL"
fi

# ---------- first login: deps + setup ----------
log "Setting up inside $DISTRO (this installs curl, git, Node and opencode — several minutes)"
proot-distro login "$DISTRO" -- /bin/bash -lc "set -e
  apt-get update -y || apt update -y
  apt-get install -y curl git ca-certificates python3-pip pipx || apt-get install -y curl git ca-certificates
  curl -fsSL https://deb.nodesource.com/setup_20.x | bash - >/dev/null
  apt-get install -y nodejs
  if [ -d /root/opencode-android ]; then
    cd /root/opencode-android && bash setup-opencode.sh
  else
    if [ -n "$BRANCH" ]; then
      git clone --depth 1 -b "$BRANCH" "$REPO_URL" /root/opencode-android
    else
      git clone --depth 1 "$REPO_URL" /root/opencode-android
    fi
    cd /root/opencode-android && bash setup-opencode.sh
  fi
"

echo
log "Done. To use:"
echo "  oc                                # wake-lock + backend + TUI (from Termux)"
echo "  oc status | oc stop               # check or stop the backend"
echo
echo "One-project-per-repo?  cd to the repo inside proot and re-run:  bash /root/opencode-android/setup-opencode.sh"
echo
echo "Phone tips:"
echo "  - signal 9 (Android phantom process killer) is NOT fixed by wake lock;"
echo "    apply the one-time adb fix + battery Unrestricted in docs/ANDROID-TIPS.md §1"
echo "  - keep Termux in the foreground during heavy tasks; RAM is the real limit"
echo "  - full notes: docs/ANDROID-TIPS.md in the repo"
