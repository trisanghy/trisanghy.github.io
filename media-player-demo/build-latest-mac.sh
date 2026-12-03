#!/bin/bash
# Build current experimental source, run from a temporary bundle, clean on exit.
set -euo pipefail
export LC_ALL=C
export GIT_TERMINAL_PROMPT=0
unset CI MEDIA_SMOKE_FILE MEDIA_SMOKE_REPORT
[[ "$(uname -s)" == Darwin && "$(uname -m)" == arm64 ]] || { echo "Requires Apple Silicon macOS (native Terminal, not Rosetta)." >&2; exit 1; }
work="$(mktemp -d "${TMPDIR:-/tmp}/omp-source.XXXXXXXX")"
marker=/tmp/.com.apple.dt.CommandLineTools.installondemand.in-progress
own_marker=0
cleanup() {
  if [[ "$own_marker" == 1 ]]; then rm -f "$marker"; fi
  rm -rf "$work"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
tools_ready() {
  local developer
  developer="$(/usr/bin/xcode-select -p 2>/dev/null)" || return 1
  [[ -d "$developer" ]] || return 1
  /usr/bin/xcrun --find swiftc >/dev/null 2>&1 &&
    /usr/bin/xcrun --find clang >/dev/null 2>&1 &&
    /usr/bin/xcrun --sdk macosx --show-sdk-path >/dev/null 2>&1 &&
    /usr/bin/xcrun --find git >/dev/null 2>&1
}
if ! tools_ready; then
  echo "Checking Apple Command Line Tools; installing only if needed."
  if [[ ! -e "$marker" ]]; then
    if (set -o noclobber; : > "$marker") 2>/dev/null; then own_marker=1; fi
  fi
  /usr/sbin/softwareupdate --list > "$work/updates.txt" 2>&1 || true
  label="$(awk '/^[[:space:]]*\* Label: Command Line Tools for Xcode/{sub(/^[[:space:]]*\* Label: /,""); print}' "$work/updates.txt" | tail -n 1)"
  if [[ -z "$label" ]]; then
    echo "Apple did not offer a Command Line Tools package. Install once with xcode-select --install, then rerun." >&2
    exit 1
  fi
  if [[ "$(id -u)" == 0 ]]; then
    /usr/sbin/softwareupdate --install "$label" </dev/null
  else
    if ! /usr/bin/sudo -n true 2>/dev/null; then
      echo "Apple requires administrator authorization for the developer tools. Run xcode-select --install once, then rerun. No password is requested by this script." >&2
      exit 1
    fi
    /usr/bin/sudo -n /usr/sbin/softwareupdate --install "$label" </dev/null
  fi
  if [[ "$own_marker" == 1 ]]; then rm -f "$marker";own_marker=0;fi
fi
tools_ready || { echo "Usable Swift/Clang/macOS SDK not found after installation." >&2;exit 1; }
echo "Fetching latest experimental source (not a release)..."
repo=https://github.com/trisanghy/trisanghy.github.io.git
branch=experiment/open-media-player-demo
/usr/bin/git -c protocol.version=2 clone --depth 1 --filter=blob:none --sparse --single-branch --no-tags --branch "$branch" "$repo" "$work/source"
/usr/bin/git -C "$work/source" sparse-checkout set --no-cone '/media-player-demo/**' '!/media-player-demo/previews/**' '!/media-player-demo/previews-local/**' '!/media-player-demo/dist/**'
sha="$(/usr/bin/git -C "$work/source" rev-parse HEAD)"
[[ "$sha" =~ ^[0-9a-f]{40}$ ]]
cd "$work/source/media-player-demo"
test -f build.sh
echo "Building source $sha"
# The shared build script downloads VLCKit, compiles Swift/Obj-C, signs the bundle.
# No DMG, Homebrew, full Xcode or GitHub Actions result is needed.
GITHUB_SHA="$sha" OMP_SKIP_DMG=1 /bin/bash ./build.sh
app="$PWD/dist/Open Media Player.app"
test -x "$app/Contents/MacOS/OpenMediaPlayer"
test "$(/usr/libexec/PlistBuddy -c 'Print OMPSourceSHA' "$app/Contents/Info.plist")" = "$sha"
/usr/bin/codesign --verify --deep --strict "$app"
version="$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$app/Contents/Info.plist")"
echo "Launching local source build $version ($sha). Quit with Command-Q to clean all temporary build files."
/usr/bin/open -n -W "$app"
echo "Application exited; removing temporary source and app."
