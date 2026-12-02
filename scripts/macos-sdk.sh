#!/usr/bin/env bash
# Print the path of a macOS SDK new enough for this Gecko, downloading the one
# Mozilla pins if Xcode's SDK is older.
#
#   scripts/macos-sdk.sh [SRC]     default SRC: ./src
#
# The minimum comes from build/moz.configure/toolchain.configure; the download
# (Apple's Command Line Tools package, checked by sha512) and the unpacking use
# Mozilla's own taskcluster/kinds/toolchain/macos-sdk.yml and unpack-sdk.py.
# Downloads go to ~/.mozbuild/macos-sdk, which the CI build caches.
source "$(dirname "$0")/lib.sh"

SRC="$(realpath -m "${1:-$ROOT/src}")"
need="$(sed -n '/def mac_sdk_min_version/,/return/ s/.*return "\(.*\)".*/\1/p' "$SRC/build/moz.configure/toolchain.configure")"
[ -n "$need" ] || die "could not read the minimum macOS SDK version from $SRC"

if have_path="$(xcrun --sdk macosx --show-sdk-path 2>/dev/null)"; then
  have="$(xcrun --sdk macosx --show-sdk-version)"
  if [ "$(printf '%s\n%s\n' "$need" "$have" | sort -V | head -1)" = "$need" ]; then
    log "using Xcode's macOS SDK $have (need $need)"
    echo "$have_path"
    exit 0
  fi
  log "Xcode's macOS SDK is $have; this Gecko needs $need"
fi

dest="$HOME/.mozbuild/macos-sdk/MacOSX$need.sdk"
if [ ! -f "$dest/SDKSettings.json" ]; then
  read -r url sha512 prefix < <(python3 - "$SRC/taskcluster/kinds/toolchain/macos-sdk.yml" "$need" <<'EOF'
import re, sys
text, need = open(sys.argv[1]).read(), sys.argv[2]
for block in re.split(r"\n(?=\S)", text):
    if block.startswith(f"macosx64-sdk-{need}:"):
        args = re.findall(r"^\s+- (\S+)$", block.split("arguments:", 1)[1], re.M)[:3]
        print(*args)
        break
EOF
  ) || true
  [ -n "${prefix:-}" ] || die "no macosx64-sdk-$need entry in macos-sdk.yml"
  log "downloading macOS SDK $need from Apple"
  rm -rf "$dest" && mkdir -p "$dest"
  (cd "$SRC" && ./mach python taskcluster/scripts/misc/unpack-sdk.py "$url" "$sha512" "$prefix" "$dest") >&2
  [ -f "$dest/SDKSettings.json" ] || die "the SDK did not unpack into $dest"
fi
echo "$dest"
