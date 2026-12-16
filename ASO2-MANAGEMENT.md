# ASO2 project management

This document is maintained on the production branch `tools/aso2`. The ASO2 project and release source of truth is `trisanghy/trisanghy.github.io`; the website's `main` branch is not an ASO2 deployment branch.

## Channels and branches

| Branch | Purpose | Current state |
| --- | --- | --- |
| `tools/aso2` | Stable macOS app, production Telegram and update logic | 1.0.54; ARM64 package published |
| `tools/aso2-downloads` | Stable macOS DMG, version, source SHA and SHA256 manifest | 1.0.54 ARM64 |
| `tools/aso2-launcher` | Launcher manifest and dynamic, supported capabilities | Launcher 1.3.0 |
| `tools/aso2-windows` | Windows x64 application and update client | 1.0.49-win.1 preview release |
| `experiment/aso2-swift-native` | Separate Swift Native preview | 2.0.3 ARM64 preview; distinct bundle ID and app path; not stable |
| `tools/aso2-native-downloads` | Native preview package channel | Independent from stable |
| `tools/aso2-launcher-downloads` | Retained legacy Launcher distribution checkpoint | Historical/compatibility |
| `checkpoint/aso2-1.0.23` | Recovery checkpoint | Read-only recovery source |
| `migration/aso2-import` | Temporary migration staging and import workflow | Retain until repository audit is complete |

Do not merge the Native preview into stable or let one channel consume the other channel's manifest. Do not delete the OMP compatibility branch while installed older clients still depend on it.

## Install and update

For a clean macOS install, or to repair/update an existing installation from the new source:

```bash
curl -fsSL https://raw.githubusercontent.com/trisanghy/trisanghy.github.io/tools/aso2/install.command | /bin/bash
```

On a running supported installation, use Telegram `/update`. The production updater selects the package for the Mac's architecture, reads the version and checksum from the pinned `tools/aso2-downloads` commit, validates SHA-256, app bundle identifier and code signature, and verifies the launched app receipt before reporting success. It does not reset the existing app data directory (`~/Library/Application Support/ASO2`), Keychain, pairing, or app identifier. It does not bypass macOS privacy controls; macOS may require a user to review a permission after an OS or signing-identity change.

Launcher configuration updates remain separate: use `/launcher`. The app fetches the Launcher manifest from the new repository and validates the supported manifest ABI, commit and configured limits. The manifest is declarative and cannot execute arbitrary shell commands.

Older macOS ASO2 clients still fetch the installer bootstrap from the retained `open-media-player` `tools/aso2` branch. That bootstrap points to this repository's verified distribution channel. Keep that small compatibility endpoint until old clients have had time to migrate; do not remove it as part of ASO2 source cleanup.

## Build and publish

- Stable macOS: push app changes to `tools/aso2`; workflow `.github/workflows/aso2.yml` runs syntax, self-tests, Swift compilation, ARM64 app/DMG creation and package verification. Publishing writes the package, version, source SHA and `SHA256SUMS` to `tools/aso2-downloads`.
- Windows: push Windows source to `tools/aso2-windows`; `.github/workflows/aso2-windows.yml` builds and smoke-tests x64, checks the PE architecture and publishes a versioned prerelease containing the EXE, version and checksum.
- Swift Native: push to `experiment/aso2-swift-native`; its own workflow builds and publishes only to `tools/aso2-native-downloads`.
- Launcher: review the manifest and its schema/limit self-tests on `tools/aso2-launcher`; preserve backward compatibility with installed app validators.

Never put real bot tokens, API keys, signing secrets, or user configuration into commits, artifacts, or tests. CI tests must use fake configuration values.

## Rollback and recovery

Before publication, retain the last verified package and checksum. The macOS installer stages and validates a candidate before stopping the running app, keeps the old bundle as a backup during replacement, and restores/reopens it if the new app cannot pass launch verification. A failed network request, invalid checksum, unsupported architecture, version mismatch, or invalid signature must leave the current app usable. Do not disable signature checks to force an update.

For a release regression, stop publishing from the affected channel, restore the last verified package/version metadata on that channel using a new commit, then validate the distribution branch and updater endpoint. Never force-push or rewrite the historical download branch. For Native, roll back only the Native download channel. For Windows, publish a newer fixed release; the helper keeps a backup of the prior EXE and restores it when the replacement does not stay running.

The migration does not prove that Screen Recording, Accessibility, or other macOS privacy grants survive an update on every Mac. Confirm actual permission state in the app and follow the OS prompt if macOS requests it; do not claim that permissions were preserved unless verified on that device.

## Verified migration baseline

- Stable source commit: `0dce934b6c62f265c925fe3f76033dbcb9ab4698`; macOS 1.0.54 CI: [run 49715967560](https://github.com/trisanghy/trisanghy.github.io/actions/runs/49715967560).
- Stable distribution commit: `6289d536736476ec1e65bf0d77fe5413e27fa74c`; package: [ASO2 1.0.54 ARM64 DMG](https://raw.githubusercontent.com/trisanghy/trisanghy.github.io/6289d536736476ec1e65bf0d77fe5413e27fa74c/downloads/ASO2-1.0.54-arm64.dmg).
- Launcher 1.3.0 source commit: `8e227dde703497e3331d45ad1e9a313c193d0058`.
- Windows 1.0.49-win.1 build and release: [run 49717709898](https://github.com/trisanghy/trisanghy.github.io/actions/runs/49717709898); [release assets](https://github.com/trisanghy/trisanghy.github.io/releases/tag/aso2-windows-v1.0.49-win.1).
- Native preview is an experimental ARM64 channel at [2.0.3 DMG](https://raw.githubusercontent.com/trisanghy/trisanghy.github.io/9fc9177e14d6260f6a20bec4ffab4eca1d62e1f8/native-downloads/ASO2-2.0.3-arm64.dmg). It installs as `ASO2 Native Preview.app` with bundle ID `com.trisanghy.aso2.nativepreview` and uses its own update channel. The preview keeps the shared ASO2 support data, refuses installation/update while the stable app is running, and verifies its own launch; it is not a stable replacement. The stable app remains `com.trisanghy.aso2` at its existing location.

This baseline records what CI and repository metadata verified. It does not claim that a real user's Mac or Windows machine has completed an in-place update.
