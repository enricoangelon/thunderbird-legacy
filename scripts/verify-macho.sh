#!/usr/bin/env bash
# Check that every program file in an app bundle can load on macOS 10.13.
#
#   scripts/verify-macho.sh <path/to/App.app> [max-macos]    default max: 10.13
#
# Fails if any Mach-O file
#   - is not x86_64 (High Sierra Macs are all Intel),
#   - declares a minimum macOS newer than max-macos,
#   - links the Swift runtime from /usr/lib/swift (only on 10.14.4 and later), or
#   - hard-links a framework that does not exist on 10.13 (weak links are fine;
#     the code checks for them at run time).
# Needs macOS (otool, lipo, file).
set -euo pipefail

APP="${1:?usage: $0 <App.app> [max-macos]}"
MAX="${2:-10.13}"
[ -d "$APP" ] || { echo "error: $APP not found" >&2; exit 1; }

# Frameworks first shipped after 10.13.
NEWER_FRAMEWORKS='UniformTypeIdentifiers|UserNotifications|Network|NaturalLanguage|AuthenticationServices|CryptoKit|Combine|SwiftUI|ScreenCaptureKit|ShazamKit|AppTrackingTransparency|DeviceCheck|LinkPresentation|PencilKit|QuickLookThumbnailing|BackgroundTasks|SystemExtensions|DriverKit|AVFAudio|MetricKit|OSLog|UserNotificationsUI|ExtensionFoundation|StoreKit2'

version_gt() { # version_gt A B: A > B
  [ "$1" != "$2" ] && [ "$(printf '%s\n%s\n' "$1" "$2" | sort -V | tail -1)" = "$1" ]
}

fail=0 count=0
while IFS= read -r -d '' f; do
  file -b "$f" | grep -q 'Mach-O' || continue
  count=$((count + 1))
  rel="${f#"$APP"/}"

  archs="$(lipo -archs "$f" 2>/dev/null || echo unknown)"
  case " $archs " in
    *" x86_64 "*) ;;
    *) echo "FAIL $rel: architectures '$archs', no x86_64"; fail=1; continue ;;
  esac

  load="$(otool -arch x86_64 -l "$f")"
  minos="$(printf '%s\n' "$load" | awk '
    /cmd LC_BUILD_VERSION/ {b=1} b && /minos/ {print $2; exit}
    /cmd LC_VERSION_MIN_MACOSX/ {v=1} v && /version/ {print $2; exit}')"
  if [ -z "$minos" ]; then
    echo "FAIL $rel: no minimum macOS recorded"; fail=1
  elif version_gt "$minos" "$MAX"; then
    echo "FAIL $rel: needs macOS $minos"; fail=1
  fi

  strong="$(printf '%s\n' "$load" | awk '/cmd LC_LOAD_DYLIB$/ {d=1; next} /cmd / {d=0} d && /name / {print $2}')"
  if printf '%s\n' "$strong" | grep -q '^/usr/lib/swift/'; then
    echo "FAIL $rel: links the system Swift runtime"; fail=1
  fi
  bad="$(printf '%s\n' "$strong" | grep -E "/($NEWER_FRAMEWORKS)\.framework/" || true)"
  if [ -n "$bad" ]; then
    echo "FAIL $rel: hard-links frameworks missing on $MAX:"; printf '       %s\n' $bad; fail=1
  fi
done < <(find "$APP" -type f -print0)

[ "$count" -gt 0 ] || { echo "error: no Mach-O files found in $APP" >&2; exit 1; }
if [ "$fail" = 0 ]; then
  echo "OK: $count Mach-O files are x86_64 and load on macOS $MAX"
else
  exit 1
fi
