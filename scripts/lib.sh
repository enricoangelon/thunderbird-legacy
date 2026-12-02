# Shared helpers. Source this file; do not run it.
# shellcheck shell=bash

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
GECKO_URL="${GECKO_URL:-https://github.com/mozilla-firefox/firefox.git}"
COMM_URL="${COMM_URL:-https://github.com/thunderbird/thunderbird-desktop.git}"
MOMIJI_URL="${MOMIJI_URL:-https://github.com/aobaharuki2005/firefox.git}"

log() { printf '==> %s\n' "$*" >&2; }
warn() { printf 'warning: %s\n' "$*" >&2; }
die() { printf 'error: %s\n' "$*" >&2; exit 1; }

load_env() {
  # shellcheck source=/dev/null
  source "$ROOT/upstream.env"
}

# Version string of the pinned Thunderbird, e.g. 153.8.0esr
tb_version() {
  local t="${1:-$COMM_TAG}"
  t="${t#THUNDERBIRD_}"
  t="${t%_RELEASE}"
  echo "${t//_/.}"
}

# fetch_commit <dir> <url> <commit> [extra git-fetch args...]
# Make <dir> a shallow git checkout of exactly <commit>.
fetch_commit() {
  local dir="$1" url="$2" commit="$3"
  shift 3
  if [ ! -d "$dir/.git" ]; then
    mkdir -p "$dir"
    git -C "$dir" init -q
    git -C "$dir" remote add origin "$url"
  fi
  if [ "$(git -C "$dir" rev-parse -q --verify HEAD 2>/dev/null || true)" != "$commit" ]; then
    log "fetching $commit from $url"
    git -C "$dir" fetch -q --depth 1 "$@" origin "$commit"
    git -C "$dir" -c advice.detachedHead=false checkout -q -f "$commit"
  fi
  [ "$(git -C "$dir" rev-parse HEAD)" = "$commit" ] || die "$dir is not at $commit"
}

# The comm checkout is a separate git repository inside the gecko checkout.
# Keep gecko's git from ever seeing it as untracked content.
hide_comm_from_gecko() {
  local src="$1"
  grep -qxF '/comm/' "$src/.git/info/exclude" 2>/dev/null ||
    echo '/comm/' >>"$src/.git/info/exclude"
}

patches_in() {
  local dir="$ROOT/patches/$1"
  [ -d "$dir" ] || return 0
  find "$dir" -maxdepth 1 -name '*.patch' | LC_ALL=C sort
}
