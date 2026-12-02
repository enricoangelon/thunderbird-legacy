#!/usr/bin/env bash
# Apply the patch series to a tree made by fetch-source.sh.
#
#   scripts/apply-patches.sh [SRC]     default SRC: ./src
#
# Always starts from the pinned upstream commits (tracked changes are reset,
# files a previous run added are removed, build output is left alone), so it
# is safe to run again. Each repository gets one commit holding the series.
# Exits non-zero and names the patch if anything fails to apply.
source "$(dirname "$0")/lib.sh"
load_env

SRC="$(realpath -m "${1:-$ROOT/src}")"
[ -d "$SRC/.git" ] && [ -d "$SRC/comm/.git" ] || die "no source in $SRC; run scripts/fetch-source.sh first"

apply_series() {
  local repo="$1" pinned="$2" series="$3"
  git -C "$repo" reset -q --hard "$pinned"
  git -C "$repo" clean -q -fd
  local p n=0
  while IFS= read -r p; do
    [ -n "$p" ] || continue
    if ! git -C "$repo" apply --index --whitespace=nowarn "$p"; then
      die "patches/$series/$(basename "$p") does not apply to $(basename "$repo") at $pinned"
    fi
    log "applied patches/$series/$(basename "$p")"
    n=$((n + 1))
  done < <(patches_in "$series")
  if [ "$n" -gt 0 ]; then
    git -C "$repo" -c user.name=thunderbird-legacy -c user.email=noreply@localhost \
      commit -q --no-verify -m "thunderbird-legacy: $series patch series ($n patches)"
  fi
}

# Thunderbird's build ("vendored-rust-check" in comm/mail/Makefile.in) stops if
# Gecko's Cargo files no longer match the sha512 sums in comm/rust/checksums.json.
# Our Gecko patches change Cargo.lock on purpose, so refresh every sum that
# matched the unpatched upstream file. A sum that was already stale upstream is
# left alone, so the check still catches real problems. This is done here, not
# in a patch, because checksums.json is one line and any patch to it would
# conflict with every upstream update.
refresh_rust_checksums() {
  python3 - "$SRC" "$GECKO_COMMIT" <<'EOF'
import hashlib, json, subprocess, sys
src, pinned = sys.argv[1], sys.argv[2]
files = {
    "mc_workspace_toml": "Cargo.toml",
    "mc_gkrust_toml": "toolkit/library/rust/shared/Cargo.toml",
    "mc_hack_toml": "build/workspace-hack/Cargo.toml",
    "mc_cargo_lock": "Cargo.lock",
}
path = f"{src}/comm/rust/checksums.json"
sums = json.load(open(path))
changed = []
for key, name in files.items():
    upstream = subprocess.run(["git", "-C", src, "show", f"{pinned}:{name}"],
                              capture_output=True, check=True).stdout
    patched = open(f"{src}/{name}", "rb").read()
    if upstream == patched or sums.get(key) != hashlib.sha512(upstream).hexdigest():
        continue
    sums[key] = hashlib.sha512(patched).hexdigest()
    changed.append(key)
if changed:
    with open(path, "w", newline="\n") as fp:
        json.dump(sums, fp)
    print("==> refreshed comm/rust/checksums.json:", ", ".join(changed), file=sys.stderr)
EOF
  if ! git -C "$SRC/comm" diff --quiet -- rust/checksums.json; then
    git -C "$SRC/comm" -c user.name=thunderbird-legacy -c user.email=noreply@localhost \
      commit -q --no-verify -m "thunderbird-legacy: refresh rust/checksums.json for patched Gecko" -- rust/checksums.json
  fi
}

# Cargo refuses vendored crates whose files no longer match their
# .cargo-checksum.json. Recompute the entries of every vendored file the patches
# changed (Momiji's Gecko patch carries its own; Thunderbird's copies need ours).
refresh_cargo_checksums() {
  local repo="$1" pinned="$2"
  git -C "$repo" diff --name-only "$pinned" HEAD -- third_party/rust | grep -v '/\.cargo-checksum\.json$' |
    python3 -c '
import hashlib, json, os, sys
repo = sys.argv[1]
by_crate = {}
for line in sys.stdin:
    parts = line.strip().split("/", 3)
    if len(parts) == 4:
        by_crate.setdefault("/".join(parts[:3]), []).append(parts[3])
for crate, files in sorted(by_crate.items()):
    path = os.path.join(repo, crate, ".cargo-checksum.json")
    if not os.path.exists(path):
        continue
    data = json.load(open(path))
    for name in files:
        full = os.path.join(repo, crate, name)
        if os.path.exists(full):
            data["files"][name] = hashlib.sha256(open(full, "rb").read()).hexdigest()
        else:
            data["files"].pop(name, None)
    with open(path, "w", newline="\n") as fp:
        json.dump(data, fp, separators=(",", ":"))
    print(f"==> refreshed {crate}/.cargo-checksum.json", file=sys.stderr)
' "$repo"
  if ! git -C "$repo" diff --quiet; then
    git -C "$repo" -c user.name=thunderbird-legacy -c user.email=noreply@localhost \
      commit -q --no-verify -am "thunderbird-legacy: refresh .cargo-checksum.json of patched crates"
  fi
}

hide_comm_from_gecko "$SRC"
apply_series "$SRC" "$GECKO_COMMIT" gecko
apply_series "$SRC/comm" "$COMM_COMMIT" comm
refresh_cargo_checksums "$SRC/comm" "$COMM_COMMIT"
refresh_rust_checksums
log "all patches applied in $SRC"
