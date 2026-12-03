# Build and try the latest source on Apple Silicon
This independent Mac developer launcher builds the branch HEAD, including commits not yet packaged by CI, and never substitutes an old preview.

```bash
/bin/bash -c 'set -e; p=$(mktemp); trap "rm -f \"$p\"" EXIT; curl -fsSL "https://raw.githubusercontent.com/trisanghy/trisanghy.github.io/experiment/open-media-player-demo/media-player-demo/build-latest-mac.sh?ts=$(date +%s)" -o "$p"; /bin/bash "$p"'
```

Requires a native Apple Silicon Terminal, network access, a compatible macOS SDK, Swift and Clang. The launcher attempts Apple's Software Update CLT package only when tools are missing and noninteractive administrator authorization is already available. It never asks for a password, accepts an Xcode license on behalf of the user, changes Gatekeeper, or installs unrelated packages. If macOS requires manual authorization, install Apple's CLT once using `xcode-select --install` and rerun. CLT stays installed. Source, downloaded framework, build objects, and temporary app are removed on quit (Command-Q) or normal script failure. App preferences are not removed. No DMG, no Homebrew, no Stable publishing. Local builds can fail if branch HEAD does not compile. Windows source remains unchanged: this launcher is intentionally macOS-only.
