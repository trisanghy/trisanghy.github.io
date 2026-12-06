# UE Boom Control for macOS

**English** · [Tiếng Việt](README.vi.md)

A native SwiftUI utility for controlling a paired Ultimate Ears BOOM 3 from a Mac. No iPhone or Android companion is required after pairing and BLE setup. This project is maintained on the `ue-boom-control` branch of [trisanghy.github.io](https://github.com/trisanghy/trisanghy.github.io). The website's `main` branch is not modified by this project.

[CI builds](https://github.com/trisanghy/trisanghy.github.io/actions) · [Branch DMG files](https://github.com/trisanghy/trisanghy.github.io/tree/ue-boom-control/ue-boom-control/releases/latest) · [Source](ue-boom-control/Sources/Main.swift) · [Bluetooth protocol and engineering notes](ue-boom-control/docs/PROTOCOL.en.md)

<!-- UE_BUILD_BEGIN -->
**Awaiting the first successful CI build.**
<!-- UE_BUILD_END -->

[Download ARM64 DMG](https://github.com/trisanghy/trisanghy.github.io/raw/refs/heads/ue-boom-control/ue-boom-control/releases/latest/UE-Boom-Control-arm64.dmg) · [SHA-256](ue-boom-control/releases/latest/SHA256SUMS.txt) · [Build provenance](ue-boom-control/releases/latest/BUILD.md)

These links become available after a successful CI build. No repository-wide GitHub Release is created.

## Quick installation — one command

Paste in macOS Terminal. The script resolves the project branch to a single immutable commit, downloads its ARM64 DMG and SHA-256 manifest, verifies the disk image and app signature, installs in `~/Applications`, opens the app and cleans project backups only after a launch check. It preserves app preferences. No Homebrew, Xcode or sudo is needed for installation.

```bash
/bin/bash -c 'set -e; f=$(mktemp); trap "rm -f \"$f\"" EXIT; curl -fsSL --retry 3 https://raw.githubusercontent.com/trisanghy/trisanghy.github.io/ue-boom-control/ue-boom-control/scripts/install.sh -o "$f"; /bin/bash "$f"'
```

If the downloaded ad-hoc signed app is blocked after manual installation, first verify you obtained it from this repository. One-command repair for this app only (not a general Gatekeeper bypass):

```bash
/bin/bash -c 'set -e; f=$(mktemp); trap "rm -f \"$f\"" EXIT; curl -fsSL https://raw.githubusercontent.com/trisanghy/trisanghy.github.io/ue-boom-control/ue-boom-control/scripts/fix-dmg.sh -o "$f"; /bin/bash "$f"'
```

The install and repair scripts remove quarantine metadata **only on the verified app**. The app is ad-hoc signed, not Developer ID signed or notarized; a valid ad-hoc signature is an integrity check, not publisher authentication. Review source before running. Never disable system-wide security settings. If no successful branch DMG exists yet, the installer stops without modifying an existing installation.

## Compatibility

| Component | Support |
|---|---|
| CI DMG | Apple Silicon (M1 and newer), macOS 13+ deployment target |
| Full system media controls | Apple Silicon, macOS 15+; pinned 0.9.1 media-control builds for 15 and 26+ |
| macOS 13–14 | Bluetooth and volume target support; media helper disabled; not hardware tested |
| Intel | Source can be explored locally; no Intel CI DMG or media support promised |
| Speaker | BOOM 3 tested on a real unit; other UE models/firmware may behave differently |

The 0.4.24 predecessor's direct volume and media helper were confirmed on a real BOOM 3 and Mac. New bilingual and packaging changes are preview changes; CI cannot test physical Bluetooth or confirm all OS versions.

## Features and usage

1. Pair your speaker in macOS Bluetooth settings. Open the app, allow Bluetooth access, select the speaker, and open the gear for BLE verification. Enter the Bluetooth address of the previously paired Mac (automatic detection when available). Bluetooth Standby may be needed for remote power-on.
2. **Power and battery:** one power button or click the speaker image. Classic connection and power requests are shown separately; a disconnect does not prove physical power-off. Read linked BLE battery, refresh approximately every ten minutes, or request the speaker's spoken battery announcement.
3. **Direct speaker volume:** the left slider reads the actual BOOM volume through RFCOMM `8E/8F`, sets via `8D`, requires ACK and readback, uses a practical 0–31 scale, and supports mute/restore and +/− on the speaker image. The exact lower endpoint varies by firmware and is not exhaustively validated. Volume bounds are clamped; no blind repeat on failure.
4. **Mac system volume:** the right slider reflects the current output in Control Center (not necessarily the internal Mac speaker), using Standard Additions/CoreAudio. If BOOM is the active Bluetooth output, AVRCP may synchronize both sliders. No duplicate write just because the other slider updates.
5. **Media controls:** previous, play/pause and next via [media-control](https://github.com/ungive/media-control), not app-specific AppleScript or simulated media keys. Displays track/artist, elapsed and duration, actual play state when reported and seek when supported. Does not launch Apple Music. Metadata polls about every two seconds; elapsed time is extrapolated while playing.
6. **Power sounds:** send enable/disable through RFCOMM, with a test sound two seconds after enable in the same session. No verified sound-state readback; the displayed request is not a guaranteed speaker setting.
7. **Schedules:** one-time or selected weekdays, daily or Mon–Fri; power on/off, play/pause, speaker or Mac volume up/down/set, mute/unmute. Jobs persist across launches. Keep the app open and Mac awake; stale occurrences older than five minutes are skipped. Scheduled media toggle requires the selected speaker as the active Bluetooth output.
8. **Settings and diagnostics:** paired device selection, BLE scan/verification/unlink, connection troubleshooting, cancel current operation, copy diagnostic log, media helper status. The language selector is in Settings. English is default; Vietnamese is selectable and preference persists. Some legacy/raw diagnostic strings may remain Vietnamese or contain OS-provided text.

Audio-source takeover, firmware update and EQ control are not implemented. They need additional protocol evidence. The app does not require Accessibility for the media helper; Bluetooth permission is required. No cloud account. Logs may contain local Bluetooth identifiers: review before sharing.

## Screenshots

CI captures the **actual built SwiftUI views**, in an isolated capture mode with explicitly labeled sample data. These are not design mockups and do not establish hardware connectivity. CI publishes the gallery only after every image is generated and validated. [Screenshot build provenance](ue-boom-control/screenshots/BUILD.md). If the first run has not succeeded, image links may not yet resolve.

| English | Vietnamese |
|---|---|
| ![main English](ue-boom-control/screenshots/main-en.png) | ![main Vietnamese](ue-boom-control/screenshots/main-vi.png) |
| ![speaker English](ue-boom-control/screenshots/speaker-en.png) | ![speaker Vietnamese](ue-boom-control/screenshots/speaker-vi.png) |
| ![device English](ue-boom-control/screenshots/device-en.png) | ![device Vietnamese](ue-boom-control/screenshots/device-vi.png) |
| ![paired English](ue-boom-control/screenshots/paired-en.png) | ![paired Vietnamese](ue-boom-control/screenshots/paired-vi.png) |
| ![actions English](ue-boom-control/screenshots/actions-en.png) | ![actions Vietnamese](ue-boom-control/screenshots/actions-vi.png) |
| ![media English](ue-boom-control/screenshots/media-en.png) | ![media Vietnamese](ue-boom-control/screenshots/media-vi.png) |
| ![schedule English](ue-boom-control/screenshots/schedule-en.png) | ![schedule Vietnamese](ue-boom-control/screenshots/schedule-vi.png) |
| ![settings English](ue-boom-control/screenshots/settings-en.png) | ![settings Vietnamese](ue-boom-control/screenshots/settings-vi.png) |

## Build and CI

Build locally from the branch (Apple Command Line Tools/SDK required):

```bash
git clone --branch ue-boom-control --single-branch https://github.com/trisanghy/trisanghy.github.io.git ue-boom-source && cd ue-boom-source/ue-boom-control && bash scripts/build.sh
```

Build outputs are in `ue-boom-control/dist/`; the DMG is created and verified with `hdiutil` and accompanied by SHA256SUMS.txt. `python3 scripts/test-policies.py` exercises portable Swift logic; CI then typechecks and builds using the macOS SDK, captures the actual UI, commits the verified DMG, checksum, screenshots, provenance and updated bilingual README to this branch only. The exact source commit and CI run are recorded. No GitHub Release, tag or modification to main is created; no force-push.

## Protocol and implementation

See [complete protocol contribution](ue-boom-control/docs/PROTOCOL.en.md), including raw hex, observed responses, BLE power/battery, connection establishment, ACK/readback, timeout, packet buffering, media control and unknown opcodes. See [Vietnamese protocol guide](ue-boom-control/docs/PROTOCOL.vi.md). The code does not embed a real speaker MAC or a raw Bluetooth capture.

## Acknowledgments

Protocol investigation and UE Boom Control implementation by [trisanghy](https://github.com/trisanghy). Thanks to [countableSet/ue-boom-re](https://github.com/countableSet/ue-boom-re), [skilo-sh/Reversing-UE-Boom](https://github.com/skilo-sh/Reversing-UE-Boom), and [ungive/media-control](https://github.com/ungive/media-control). media-control is distributed under BSD-3-Clause; its upstream notices are retained in the packaged helper. This is an independent unofficial utility, not affiliated with Logitech or Ultimate Ears. Source is published for inspection; no new license for the application's own source is asserted without the author's approval.
