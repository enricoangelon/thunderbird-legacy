#!/usr/bin/env bash
# Move upstream.env to the newest Thunderbird release on the TB_ESR line.
#
#   scripts/update-upstream.sh
#
# Finds the newest THUNDERBIRD_<TB_ESR>_*esr_RELEASE tag, reads the Gecko
# revision that tag pins (.gecko_rev.yml), maps it to the GitHub Gecko commit,
# and looks for the Momiji tag for that Gecko release. Only upstream.env changes;
# regenerate patches with scripts/import-momiji.sh when momiji_changed=true.
#
# Prints key=value lines (also appended to $GITHUB_OUTPUT when set):
#   changed=true|false  version=<x.y.zesr>  momiji_changed=true|false
source "$(dirname "$0")/lib.sh"
load_env

out() {
  echo "$1"
  if [ -n "${GITHUB_OUTPUT:-}" ]; then echo "$1" >>"$GITHUB_OUTPUT"; fi
}

# newest_tag <url> <glob>: prints "<tag> <commit>" of the highest version, peeling annotated tags
newest_tag() {
  git ls-remote --tags "$1" "$2" |
    awk '{ref=$2; sub("refs/tags/","",ref); peeled=sub(/\^\{\}$/,"",ref); if (peeled || !(ref in c)) c[ref]=$1} END {for (r in c) print r, c[r]}' |
    awk '{v=$1; gsub(/[^0-9]+/,".",v); print v "\t" $0}' | sort -t "$(printf '\t')" -k1,1V | tail -1 | cut -f2
}

read -r new_tag new_commit < <(newest_tag "$COMM_URL" "refs/tags/THUNDERBIRD_${TB_ESR}_*esr_RELEASE*") ||
  die "no THUNDERBIRD_${TB_ESR}_*esr_RELEASE tag found"

if [ "$new_tag" = "$COMM_TAG" ] && [ "$new_commit" = "$COMM_COMMIT" ]; then
  log "already at the newest release, $COMM_TAG"
  out changed=false
  out "version=$(tb_version)"
  out momiji_changed=false
  exit 0
fi
log "new Thunderbird release: $new_tag ($new_commit)"

gecko_yml="$(curl -fsSL "https://raw.githubusercontent.com/thunderbird/thunderbird-desktop/$new_commit/.gecko_rev.yml")" ||
  die "could not read .gecko_rev.yml of $new_tag"
hg_rev="$(printf '%s\n' "$gecko_yml" | sed -n 's/^GECKO_HEAD_REV: *\([0-9a-f]\{40\}\).*/\1/p')"
[ -n "$hg_rev" ] || die "$new_tag does not pin GECKO_HEAD_REV"

gecko_commit="$(curl -fsSL "https://lando.moz.tools/api/hg2git/firefox/$hg_rev" |
  python3 -c 'import json,sys; print(json.load(sys.stdin)["git_hash"])')" ||
  die "could not map Gecko hg revision $hg_rev to git"
log "Gecko: hg $hg_rev = git $gecko_commit"

# The Firefox release tag on that commit names the Momiji tag to use.
ff_tag="$(git ls-remote --tags "$GECKO_URL" "refs/tags/FIREFOX_${TB_ESR}_*esr_*" |
  awk -v c="$gecko_commit" '$1==c {t=$2; sub("refs/tags/","",t); sub(/\^\{\}$/,"",t); print t}' | head -1)"
momiji_tag="" momiji_commit=""
if [ -n "$ff_tag" ]; then
  v="${ff_tag#FIREFOX_}"
  v="${v%_BUILD*}"
  v="${v%_RELEASE}"
  momiji_tag="v${v//_/.}-mj"
  momiji_commit="$(git ls-remote --tags "$MOMIJI_URL" "refs/tags/$momiji_tag" "refs/tags/$momiji_tag^{}" |
    awk '{print $1}' | tail -1)"
fi

momiji_changed=false
if [ -n "$momiji_commit" ]; then
  if [ "$momiji_commit" != "$MOMIJI_COMMIT" ]; then
    momiji_changed=true
    log "Momiji $momiji_tag found; regenerate the Momiji patches"
  fi
else
  warn "no Momiji tag for ${ff_tag:-Gecko $gecko_commit} yet; keeping the patches from $MOMIJI_TAG"
  momiji_tag="$MOMIJI_TAG" momiji_commit="$MOMIJI_COMMIT"
fi

python3 - "$ROOT/upstream.env" <<EOF
import re, sys
path = sys.argv[1]
text = open(path).read()
for key, value in {
    "COMM_TAG": "$new_tag", "COMM_COMMIT": "$new_commit",
    "GECKO_HG_REV": "$hg_rev", "GECKO_COMMIT": "$gecko_commit",
    "MOMIJI_TAG": "$momiji_tag", "MOMIJI_COMMIT": "$momiji_commit",
}.items():
    text, n = re.subn(rf"^{key}=.*$", f"{key}={value}", text, flags=re.M)
    assert n == 1, key
open(path, "w").write(text)
EOF

out changed=true
out "version=$(tb_version "$new_tag")"
out "momiji_changed=$momiji_changed"
