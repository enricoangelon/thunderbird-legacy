#!/usr/bin/env bash
# Fetch the pinned upstream sources (no patches applied).
#
#   scripts/fetch-source.sh [SRC]     default SRC: ./src
#
# Result: SRC is Gecko (mozilla-firefox/firefox) at GECKO_COMMIT and SRC/comm
# is Thunderbird (thunderbird/thunderbird-desktop) at COMM_COMMIT. Both are
# shallow git checkouts, so `git diff` in either shows exactly what the patches
# changed. Needs about 7 GB of disk.
source "$(dirname "$0")/lib.sh"
load_env

SRC="$(realpath -m "${1:-$ROOT/src}")"

fetch_commit "$SRC" "$GECKO_URL" "$GECKO_COMMIT"
hide_comm_from_gecko "$SRC"
fetch_commit "$SRC/comm" "$COMM_URL" "$COMM_COMMIT"

log "sources ready in $SRC (Thunderbird $(tb_version), Gecko $GECKO_COMMIT)"
