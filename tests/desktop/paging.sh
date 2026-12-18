#!/usr/bin/env bash
set -euo pipefail

artifact_dir=$(cd "$1" && pwd)
script_dir=$(cd "$(dirname "$0")" && pwd)
test "$(uname -m)" = arm64
sw_vers
if [ "$(stat -f %Su /dev/console)" != "$(id -un)" ]; then
  echo 'Run the Actions runner as the signed-in console user in the graphical test session.'
  exit 1
fi
if pgrep -x CosmicTile >/dev/null; then
  echo 'Quit CosmicTile before running the suite.'
  exit 1
fi
osascript -l JavaScript "$script_dir/paging.js" preflight

work=$(mktemp -d "${RUNNER_TEMP:-${TMPDIR:-/tmp}}/cosmictile-desktop.XXXXXX")
app_pid=
cleanup() {
  if [ -n "$app_pid" ] && kill -0 "$app_pid" 2>/dev/null; then
    kill -TERM "$app_pid"
    wait "$app_pid" || true
  fi
  rm -rf "$work"
}
trap cleanup EXIT

(
  cd "$artifact_dir"
  set -- CosmicTile-v*-macOS-arm64.zip
  test "$#" -eq 1 && test -f "$1"
  shasum -a 256 -c "$1.sha256"
  ditto -x -k "$1" "$work"
)
staged="$work/CosmicTile.app"
codesign --verify --strict "$staged"
app="$HOME/Applications/CosmicTile Desktop QA/CosmicTile.app"
if [ ! -e "$app" ]; then
  mkdir -p "$(dirname "$app")"
  ditto "$staged" "$app"
fi
if ! diff -qr "$staged" "$app" >/dev/null; then
  echo "Stage the exact selected CI bundle at $app and approve Accessibility for that bundle."
  exit 1
fi
codesign --verify --strict "$app"
binary="$app/Contents/MacOS/CosmicTile"
diagnosis=$("$binary" --diagnose)
printf '%s\n' "$diagnosis"
if ! grep -q 'accessibility=true, monitors=2$' <<< "$diagnosis"; then
  echo "Approve Accessibility for $app and use exactly two extended displays."
  exit 1
fi

# Launch the exact diagnosed binary. Argument-domain preferences leave the test account's defaults intact.
"$binary" -updates.automatic NO &
app_pid=$!
osascript -l JavaScript "$script_dir/paging.js" "$work"
