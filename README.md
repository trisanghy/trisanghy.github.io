# UE Boom Control for macOS

**English** · [Tiếng Việt](README.vi.md)

A native SwiftUI utility for controlling a paired Ultimate Ears BOOM 3 from a Mac. No iPhone or Android companion is required after pairing and BLE setup. This project is maintained on the `ue-boom-control` branch of [trisanghy.github.io](https://github.com/trisanghy/trisanghy.github.io). The website's `main` branch is not modified by this project.

[CI builds](https://github.com/trisanghy/trisanghy.github.io/actions) · [Branch DMG files](https://github.com/trisanghy/trisanghy.github.io/tree/ue-boom-control/ue-boom-control/releases/latest) · [Source](ue-boom-control/Sources/Main.swift) · [Bluetooth protocol and engineering notes](ue-boom-control/docs/PROTOCOL.en.md)

<!-- UE_BUILD_BEGIN -->
**Latest successful branch build: 0.4.45** · [CI](https://github.com/trisanghy/trisanghy.github.io/actions/runs/49735700587) · Source `4b0ca52062e7`

*UI capture intentionally omitted in fast CI. / CI nhanh không chụp ảnh giao diện.*
<!-- UE_BUILD_END -->

[Download ARM64 DMG](https://github.com/trisanghy/trisanghy.github.io/raw/refs/heads/ue-boom-control/ue-boom-control/releases/latest/UE-Boom-Control-arm64.dmg) · [SHA-256](ue-boom-control/releases/latest/SHA256SUMS.txt) · [Build provenance](ue-boom-control/releases/latest/BUILD.md)

These links become available after a successful CI build. No repository-wide GitHub Release is created.

## 0.4.42 — Optional Dock icon

Enable Hide Dock icon to run with macOS accessory activation policy, independently of the menu bar icon. Launch at login and Start hidden can be enabled together. Finder or Spotlight can reopen the existing hidden main window; the installed app remains searchable. The Dock preference is off by default and persists. A manually pinned Dock shortcut is not removed.

## 0.4.41 — Compact settings and optional menu bar icon

Bluetooth and Diagnostics & permissions are grouped under Advanced settings, collapsed by default and reset when Settings closes. The Show menu bar icon switch persists across launches and does not hide the Dock icon or stop the app.

## 0.4.40 — Space bar playback shortcut

Press Space to toggle play/pause once per press while the app is active. Holding Space does not repeatedly toggle playback. Text entry, Settings and schedules keep their normal keyboard behavior.

## 0.4.39 — Lightweight source builds and bundled thumbnail catalog

The build reuses 20 checked-in transparent PNG thumbnails (256 px), generated from approved originals only when the catalog is missing or its revision changes. CI publishes the catalog alongside the verified DMG. Full-resolution artwork remains external. The latest-source local build uses a shallow partial clone and sparse checkout of build inputs; the first catalog bootstrap may require full artwork once. The obsolete Mac-volume keyboard assertion has been corrected.

```bash
/bin/bash -c 'set -e; f=$(mktemp); trap "rm -f \"$f\"" EXIT; curl -fsSL --retry 3 https://raw.githubusercontent.com/trisanghy/trisanghy.github.io/ue-boom-control/ue-boom-control/scripts/build-latest-local.sh -o "$f"; /bin/bash "$f"'
```

## 0.4.38 — Speaker volume keyboard shortcuts

Up and Down arrow keys now adjust the connected speaker's direct hardware volume one step at a time, instead of Mac system volume. Holding a key repeats the adjustment. Shortcuts are local to the active app and are disabled while editing text, settings or schedules. Left and Right retain their existing media actions.

## 0.4.37 — Adjustable speaker image size

Settings includes five persistent image sizes (100%, 125%, 135%, 150%, 170%). The original 100% is the default. Artwork preserves its aspect ratio and volume touch targets follow the fitted image. Sizes above 125% increase the window height to keep the name, battery and controls separate.

## 0.4.36 — About and installed version

Settings displays the running application's bundle version and build number, with clickable developer GitHub and website links in About.

## 0.4.35 — Separate scheduled playback actions

Schedules now offer Play and Pause independently, in addition to the existing Play / pause toggle. Explicit commands do not reverse the requested playback state. Existing schedules remain compatible; playback actions require the selected connected speaker to be the default output and a compatible media helper.

## 0.4.34 — Bluetooth volume on an already connected speaker

Mac volume prefers CoreAudio HAL on Bluetooth outputs, with Standard Additions as fallback. When the selected UE speaker is also the verified current default output, an explicit Mac volume change additionally queues the matching firmware level through the existing direct RFCOMM read/write path. Pending synchronization is discarded if the output or speaker changes. This intentionally links the two levels for that matching route only; other outputs retain independent system volume. No forced disconnect or speaker restart. Physical speaker verification requires device testing.

## 0.4.33 — Pause on speaker power-off

Power-off requests pause the current macOS media session using an explicit pause command before disconnecting the selected connected speaker. This never toggles paused media back on. An unavailable or slow media helper does not prevent powering off; the wait is capped at 1.5 seconds. Playback control depends on a compatible media session and helper.

## 0.4.32 — Startup preferences

Quick actions includes **Launch at login** (macOS Login Items via ServiceManagement) and **Start hidden**. Both are off by default; a menu bar item reopens the main window and provides Quit. Login Items approval may be required in System Settings. English and Tropical are the defaults for new preferences; previously saved language, speaker appearance and schedules are retained. Source changes do not imply a verified DMG is already published.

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

## Lightweight update (compatible command)

```bash
/bin/bash -c 'set -e; f=$(mktemp); trap "rm -f \"$f\"" EXIT; curl -fsSL --retry 3 https://raw.githubusercontent.com/trisanghy/trisanghy.github.io/ue-boom-control/ue-boom-control/scripts/build-install.sh -o "$f"; /bin/bash "$f"'
```

This compatibility command now downloads the latest verified CI DMG instead of the whole repository. Both DMG and installed app payload must be at most 15,000,000 bytes. The full-resolution artwork remains external; only bundled thumbnails ship with the app. Preferences and schedules are preserved. The installed source revision is printed; a newer source commit may still be building. For development, run `bash ue-boom-control/scripts/build.sh` in a local checkout.

## Real product images and power feedback — 0.4.30

The picker contains exactly 20 approved illustrative PNG editions, with bundled transparent thumbnails. The app reads the selected original from local storage on startup and downloads it only when missing or invalid. Switching finishes cancels the previous request and saves the new original before removing older originals. Failed downloads retain the previous file; the selected bundled thumbnail remains available. No runtime thumbnail generation. User-imported photos are separate. The four Love, Sunset Red, Berry Pink and Ultraviolet Purple backgrounds have 25% lower chroma than the original palette.

| Finish | Image source |
|---|---|
| night | [Product image](https://images.thdstatic.com/productImages/12cb3c03-a9e2-44e8-b69f-1170eaf50020/svn/black-logitech-portable-audio-video-984-001348-64_1000.jpg) |
| lagoon | [Product image](https://assets.mydeal.com.au/49555/ultimate-ears-boom-3-lagoon-blue-984-001554-portable-bluetooth-speaker-battery-life-15-hour-15339586_00.jpg?v=Bg9ZTFcXqLoVTRV) |
| sunset | [Product image](https://www.therange.co.uk/media/3/4/1746546977_11_5408.jpg) |
| ultraviolet | [Product image](https://www.bigw.com.au/medias/sys_master/images/images/hdd/h0d/133236405370910.jpg) |
| forest | [Product image](https://cdn11.bigcommerce.com/s-q8jsr/images/stencil/2000x2000/products/1152/7300/Boom_3_Green_1__23261.1542635906.jpg?c=2) |
| peach | [Product image](https://tm-prd-cdn.themarket.co.nz/resizer/view?b=productimages&h=1080&key=85491783f865cf66325c5dde39db9011&w=1080) |
| cloud | [Product image](https://images.kabum.com.br/produtos/fotos/magalu/473985/xlarge/CAIXA-DE-SOM-BLUETOOTH-U_1763581908.jpg) |
| storm | [Product image](https://www.bigw.com.au/medias/sys_master/images/images/hc3/hd3/135053156253726.jpg) |
| jungle-grey | [Product image](https://cdn.cs.1worldsync.com/61/a2/61a2e093-80ed-458a-a2bb-d081247805a7.jpg) |
| moon | [Product image](https://cdn.mos.cms.futurecdn.net/Fu3zozA27yiF3HTYxeT4En-1000-80.jpg) |
| dusk | [Product image](https://cdn.officestationery.co.uk/products/EXR8LO984001624-454317-500/ue-boom-3-wireless-speaker-dusk.jpg) |
| unicorn | [Product image](https://homeandliving.net.au/cdn/shop/products/ultimate-ears-boom-3-portable-bluetooth-speaker-46388032897325.jpg?v=1708748200) |
| raincloud | [Product image](https://i5.walmartimages.com/asr/63fa9903-5372-4419-bcd3-36bc60a84463.ad3dd92f441168fdcebfae65a1b76213.jpeg?odnBg=FFFFFF&odnHeight=612&odnWidth=612) |

## Build compatibility — 0.4.29

Fixed local build failures with macOS 27.2 standalone Command Line Tools (Swift 6.4.2): appearance state now uses ObservableObject, Published and StateObject rather than the unavailable SwiftUI State macro plugin. Existing preferences, finishes, photos and volume retry behavior remain unchanged. The macOS 15 CI build alone does not validate the newer SDK.

## Speaker finishes and confirmed volume — 0.4.28

Settings offers 20 named BOOM 3 finishes: Night Black, Lagoon Blue, Sunset Red, Ultraviolet Purple, Forest Green, Seashell Peach, Denim, Cloud, Storm, Jungle Grey, Moon, Dusk, Unicorn, Raincloud, Jungle Bell, NY Kitty, Frozen Kingdom, Marble Marvel, Blue Dreams, Berry Fun. The native textured speaker illustrations are resolution independent; they are approximate color references, not official product photography or exact myBOOM fabric replicas. Import a real photo (up to 25 MB) for any custom finish. Choice and local photo are saved per selected speaker; custom photos never leave the Mac. With custom photos, separate visible +/- controls avoid misaligned hotspots. Other UE models retain the generic artwork; protocol compatibility is unchanged.

A volume write now retries the same absolute target up to three times when a valid readback differs. Missing ACK triggers readback before retry; no response after a repeated read stops the transaction without falsely reporting success. Rapid +/- clicks can be coalesced during a read. No unbounded replay or repeated relative increments.

Color sources: [Logitech launch announcement](https://news.logitech.com/press-releases/news-details/2018/Introducing-Ultimate-Ears-BOOM-3-and-MEGABOOM-3-Packed-With-New-Features/default.aspx), [myBOOM Studio](https://news.logitech.com/press-releases/news-details/2019/Personalize-Your-Ultimate-Ears-Speaker-with-myBOOM-Studio/default.aspx), [review variants](https://www.rtings.com/speaker/reviews/ultimate-ears/boom-3), [Apple/Best Buy exclusives](https://www.imore.com/what-colors-does-ultimate-ears-boom-3-come). No third-party product images are bundled by this change.

## Reliability update — 0.4.27

Background reads no longer change the power-button label or disable volume sliders. A drag remains interactive while an earlier transaction finishes; the latest requested value is committed serially. Failed reads preserve the last confirmed value and report stale data in diagnostics. Power requests take priority over passive RFCOMM reads; active writes are not interrupted. Connection refresh runs every second, confirmed speaker-volume polling targets three seconds, and reconnect attempts begin sooner. Power is never assumed off merely because the Mac disconnects. Physical timing still depends on speaker firmware and radio conditions.

## Layout update — 0.4.26

A larger interactive speaker card, compact clickable battery at top left, centered name and original power button. Device information and paired speakers now share one card; the Classic status retains its manual-connect action when disconnected. The title bar uses the existing navy background, and the header uses the bundled app icon. Original colors, controls, media and Bluetooth logic remain intact. The gallery and CI download show the latest successfully published build, not necessarily the newest source commit.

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
2. **Power and battery:** use the power button or click the speaker image outside the +/− hotspots. Classic connection and power requests are shown separately; a disconnect does not prove physical power-off. Read linked BLE battery, refresh approximately every ten minutes, or request the speaker's spoken battery announcement.
3. **Direct speaker volume:** the left slider reads the actual BOOM volume through RFCOMM `8E/8F`, sets via `8D`, requires ACK and readback, uses a practical 0–31 scale, and supports mute/restore. Click + or − directly on the speaker image to increase or decrease by one hardware step without toggling power. The exact lower endpoint varies by firmware and is not exhaustively validated. Volume bounds are clamped; no blind repeat on failure.
4. **Mac system volume:** the right slider reflects the current output in Control Center (not necessarily the internal Mac speaker), using Standard Additions/CoreAudio. If BOOM is the active Bluetooth output, AVRCP may synchronize both sliders. No duplicate write just because the other slider updates.
5. **Media controls:** previous, play/pause and next via [media-control](https://github.com/ungive/media-control), not app-specific AppleScript or simulated media keys. Displays track/artist, elapsed and duration, actual play state when reported and seek when supported. Does not launch Apple Music. Metadata polls about every two seconds; elapsed time is extrapolated while playing.
6. **Power sounds:** send enable/disable through RFCOMM, with a test sound two seconds after enable in the same session. No verified sound-state readback; the displayed request is not a guaranteed speaker setting.
7. **Schedules:** one-time or selected weekdays, daily or Mon–Fri; power on/off, play/pause, speaker or Mac volume up/down/set, mute/unmute. Jobs persist across launches. Keep the app open and Mac awake; stale occurrences older than five minutes are skipped. Scheduled media toggle requires the selected speaker as the active Bluetooth output.
8. **Settings and diagnostics:** paired device selection, BLE scan/verification/unlink, connection troubleshooting, cancel current operation, copy diagnostic log, media helper status. The language selector is in Settings. English is default; Vietnamese is selectable and preference persists. Some legacy/raw diagnostic strings may remain Vietnamese or contain OS-provided text.

Audio-source takeover, firmware update and EQ control are not implemented. They need additional protocol evidence. The app does not require Accessibility for the media helper; Bluetooth permission is required. No cloud account. Logs may contain local Bluetooth identifiers: review before sharing.

## Screenshots

CI captures the **actual built SwiftUI views**, in an isolated capture mode with explicitly labeled sample data. These are not design mockups and do not establish hardware connectivity. CI publishes the gallery only after every image is generated and validated. A verified DMG can be published independently of a screenshot failure. [Screenshot build provenance](ue-boom-control/screenshots/BUILD.md). If the first run has not succeeded, image links may not yet resolve.

**Interactive speaker image:** Click the body of the speaker image (outside the +/− symbols) to turn the speaker on or off, just like the Power button. Click **+** directly on the image to increase volume by one hardware step, or **−** to decrease it by one step. These two hotspots use direct RFCOMM volume commands with ACK and readback; they do not toggle power. No need to use the volume slider.

<!-- UE_GALLERY_BEGIN -->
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
| ![appearance English](ue-boom-control/screenshots/appearance-en.png) | ![appearance Vietnamese](ue-boom-control/screenshots/appearance-vi.png) |
<!-- UE_GALLERY_END -->

## Build and CI

Build locally from the branch (Apple Command Line Tools/SDK required):

```bash
git clone --branch ue-boom-control --single-branch https://github.com/trisanghy/trisanghy.github.io.git ue-boom-source && cd ue-boom-source/ue-boom-control && bash scripts/build.sh
```

Build outputs are in `ue-boom-control/dist/`; the DMG is created and verified with `hdiutil` and accompanied by SHA256SUMS.txt. `python3 scripts/test-policies.py` exercises portable Swift logic; CI then typechecks and builds using the macOS SDK, captures the actual UI, commits the verified DMG and checksum independently, and adds the complete gallery only when capture succeeds, with provenance and updated bilingual README on this branch only. The exact source commit and CI run are recorded. No GitHub Release, tag or modification to main is created; no force-push.

## Complete reverse-engineered Bluetooth protocol and implementation

**Original BOOM 3 findings by [trisanghy](https://github.com/trisanghy).** The full wire reference is published here, not just in a separate document. [Standalone English notes](ue-boom-control/docs/PROTOCOL.en.md) · [Vietnamese notes](ue-boom-control/docs/PROTOCOL.vi.md).

### Button-by-button implementation map

| UI control | Transport / implementation | Wire command or action |
|---|---|---|
| Power button / speaker image / explicit power-on | Verified BLE peripheral; power evidence and Classic connection callbacks | GATT power UUID; paired host MAC + `01` |
| Power off / explicit off | BLE preferred; connected Classic fallback | host MAC + `02`; fallback `02 01 B6` |
| Battery percentage / refresh | BLE Battery Service characteristic | Read `2A19` (one byte); not the spoken battery command |
| Speak battery level | RFCOMM | `02 01 6B` |
| Speaker image + / − | RFCOMM read-modify-write | `8E → 8F → 8D → ACK → 8E/8F`; one hardware step, clamp to 0–31 |
| Left volume slider | RFCOMM absolute volume | Convert percent to step, then the same confirmed transaction |
| Left mute / unmute | RFCOMM absolute volume | Set step 0 / restore last confirmed nonzero step for that speaker |
| Right volume slider | Standard Additions + CoreAudio | `set volume output volume N`, read current default endpoint; never force output routing |
| Right mute / unmute | Standard Additions / CoreAudio | `set volume with output muted` / `set volume without output muted`; check readback |
| Previous / play-pause / next | Bundled media-control helper (local macOS player, not a speaker opcode) | `previous-track`, `toggle-play-pause`, `next-track` |
| Track title, artist, progress, play state | media-control JSON | `get --micros --no-artwork`; display reported fields, extrapolate only while playing |
| Seek timeline | media-control | `seek SECONDS`; check track identity, duration and supported state |
| Enable power sounds | RFCOMM, same session | `03 01 65 01`, wait 2 s, `04 01 6C 60 C0`; sent state only |
| Disable power sounds | RFCOMM | `03 01 65 00`; sent state only |
| Select paired speaker / Connect / Auto-connect | macOS IOBluetooth and CoreAudio identity matching | Classic baseband connection; SDP and RFCOMM are opened for commands only |
| Get from Mac / edit paired host MAC | Local Bluetooth controller discovery and validation | Host address is input for BLE power, not a command sent on its own |
| BLE picker / Show all / Verify BLE / Unlink | CoreBluetooth scan, characteristic validation, saved Classic-to-BLE mapping | Scan all advertising peripherals; hints include `61FE`, `FE9F`, `180F`; verify the write-capable power characteristic; unlink removes local mapping |
| Schedules: power, speaker volume and mute | Local timer, then the matching BLE/RFCOMM action above | No separate timer opcode; the app must be running |
| Schedules: Mac volume and mute, play/pause | Local timer, then current default-output or helper command | Media toggle requires selected speaker as active output |
| Schedule add/edit/delete/enable, recurrence, quick duration | Local persistence | No Bluetooth packet until a job is due |
| Settings, language, copy diagnostics, cancel, check media helper, open Bluetooth settings | Local UI / macOS API | No speaker command solely for these actions |

### Wire format, services and evidence

The application payload is independent of RFCOMM framing. In the observed frames, byte 0 is the number of subsequent bytes (not including itself). For ordinary requests, byte 1 is a command group and byte 2 the operation, followed by parameters. This pattern is empirical, not a complete Logitech protocol specification. The six-byte ACK pattern is `05 00 00 GG OO SS`, where `GG` and `OO` identify the group and operation and `SS` is the observed status; the tested volume success frame is `05 00 00 01 8D 00`. A zero status is not independent proof of physical execution. Read responses use their own operation IDs (e.g. `8F` for `8E`). `LL` means variable length; values in angle brackets are data placeholders, not literal bytes.

Bluetooth Classic uses SDP SPP `1101` (standard full UUID `00001101-0000-1000-8000-00805F9B34FB`); channel 1 was observed on the test speaker. BLE is a separate CoreBluetooth path, using battery service `180F` / characteristic `2A19` and the vendor power characteristic below. Advertising UUIDs are discovery hints, not proof of identity. AVRCP Absolute Volume is the standard synchronization layer while BOOM is the active audio output; no raw AVRCP write is implemented here. A2DP transports audio, not the proprietary settings commands.

The most important original contribution is the physically verified BOOM 3 absolute-volume set/read pair `8D/8E/8F`. The remaining entries explicitly distinguish observed HCI frames, implemented older commands, and unknown messages. Do not replay unexplained write opcodes. Audio-source takeover, EQ and firmware updates are not implemented.


### 1. Evidence and scope

- Hardware: one UE BOOM 3, paired with Android and macOS. No claim of compatibility with all UE models or firmware revisions.
- Android HCI snoop capture: 8,984 HCI records; 78 observed `05 00 00 01 8D 00` response frames. Direct RFCOMM volume control was subsequently tested successfully on the physical speaker from macOS using Swift/IOBluetooth.
- The speaker and current macOS Bluetooth output volume also synchronize in practice (consistent with AVRCP Absolute Volume). They are not independent gain controls when BOOM 3 is the active output.
- The table distinguishes hardware-tested volume commands, capture-observed commands, and other commands implemented in the app. A successful Bluetooth write alone does not prove that a command took effect.

### 2. Bluetooth Classic SPP / RFCOMM command reference

All bytes below are hex application payloads, excluding the outer RFCOMM/L2CAP/HCI framing. SPP UUID: `0x1101`. RFCOMM channel 1 worked on my unit; discover the service/channel through SDP rather than hard-coding it.

| Operation | TX | Expected/observed RX | Evidence |
|---|---|---|---|
| Set absolute volume | `03 01 8D VV` | `05 00 00 01 8D 00` | Android capture + macOS physical speaker test |
| Read volume | `02 01 8E` | `03 01 8F VV` | Android capture + macOS direct-volume demo |
| Enable power sounds | `03 01 65 01` | `05 00 00 01 65 00` | Android capture; implemented in app |
| Disable power sounds | `03 01 65 00` | `05 00 00 01 65 00` | Android capture; implemented in app |
| Play test sound | `04 01 6C 60 C0` | `05 00 00 01 6C 00` | Android capture; implemented in app |
| Battery voice announcement | `02 01 6B` | `05 00 00 01 6B 00` | Android capture; implemented in app |
| Power off | `02 01 B6` | `05 00 00 01 B6 00` observed | Android capture; Classic fallback in app; disconnect may occur |
| Read device name | `02 01 6D` | `LL 01 6E <name bytes>` | Android capture; variable-length response, not exposed as this RFCOMM query in app |
| Version-related query | `02 00 03` | `05 00 04 01 04 26` on captured unit | Android capture; exact version field interpretation unverified |
| Periodic status query | `02 01 75` | `0E 01 76 <12 data bytes>` | Android capture; individual status fields not decoded |

#### Volume scale and examples

`VV` is an integer volume step. Captured set values include `02` through `1F` (2–31). The app uses a practical 0–31 scale (32 possible levels), with 0 as the mute target and 31 as the upper limit. Exact physical endpoints across firmware versions should still be verified separately; observing 31 is not proof of a universal maximum.

| Target | TX |
|---|---|
| Step 7 | `03 01 8D 07` |
| Step 8 | `03 01 8D 08` |
| Step 16 (~52% on 0–31 UI scale) | `03 01 8D 10` |
| Step 25 | `03 01 8D 19` |
| Upper observed step 31 | `03 01 8D 1F` |

Readback example: `02 01 8E` -> `03 01 8F 11` (17). Percent conversion in the app: `round(100 * VV / 31)`; convert a requested percent with `round(31 * clamp(percent, 0, 100) / 100)`. A one-step up/down operation uses the current readback, not a cached UI percentage. Mute stores a previously confirmed nonzero step per device; unmute restores it, or asks the user to select a level if none is known.

The older command `04 01 BB 01 01` repeatedly returned `05 00 00 01 BB 08` and did not increase volume on this BOOM 3. The meaning of `08` is not established. Do not treat this response as a volume value or success.

### 3. BLE GATT power and battery (implemented in the app)

These are separate from the newly verified Classic volume commands. The app uses the following existing GATT protocol; the Android capture/volume replay does not independently validate all BLE behaviors.

| Operation | Characteristic UUID | Value / operation |
|---|---|---|
| Power on | `C6D6DC0D-07F5-47EF-9B59-630622B01FD3` | Six bytes of the paired host Bluetooth controller MAC in normal order, then `01` |
| Power off | `C6D6DC0D-07F5-47EF-9B59-630622B01FD3` | Same six host bytes, then `02` |
| Battery percentage | `2A19` | Read characteristic; first byte 0–100, reject out-of-range values |

Example power-on payload with a fictitious host address: `AA BB CC DD EE FF 01`. Use the paired **host** address, not the speaker address. Match the BLE peripheral to the selected Classic speaker, verify the power characteristic supports writes, prefer writes with response, and do not infer that the speaker is on merely from a successful write. Classic power-off is used as a fallback when the verified BLE link is unavailable and the speaker is connected. Battery polls are spaced about 10 minutes apart and deferred while other operations are in progress.

### 4. Reliable transaction pattern used by UE Boom Control 0.4.24

The direct-volume demo worked on the physical BOOM 3. The app builds on that demo with serialized transactions and confirmation rather than assuming `writeSync` success is a device acknowledgement.

1. Select an already paired Classic speaker. Establish the Classic connection first, if needed, then wait for the connection callback (up to 20 seconds).
2. Prefer cached SDP records for LWACP/SPP; query SDP only if necessary (15-second deadline). Discover the RFCOMM channel, and open it asynchronously with a receive delegate (15-second deadline).
3. After the successful channel-open callback, send the read request. Keep one transaction in flight per speaker; the app shares a busy gate across RFCOMM volume, sound, power and BLE operations.
4. RFCOMM is a byte stream, so buffer incoming data. For the observed LWACP messages the leading byte counts the bytes following it. Extract complete messages (`length + 1` total bytes) and handle split/coalesced frames. Check the operation ID and response shape rather than assuming any RX is an ACK.
5. For a volume write, read first; validate the step, clamp the target to 0–31; skip an unnecessary write at the boundary. Send the set command; require the matching `8D` ACK with status `00`. After 500 ms, request a fresh `8E` readback on the same channel. A readback must equal the requested step to confirm success.
6. Use a 4-second reply deadline for each volume stage. On timeout, nonzero status, invalid data or channel closure, stop without claiming success. Close only the command RFCOMM channel, cancel deadlines and clear the delegate; do not tear down the A2DP audio connection. Keep the callback object alive briefly to handle outstanding IOBluetooth events.
7. Refresh direct speaker volume roughly every 5–6 seconds when idle (12-second backoff after a failed operation, subject to the app's periodic timer). Defer polling while a slider is dragged, a write is queued, or another Bluetooth operation is active. Discard results if the selected speaker changes.
8. For power-sound enable, the current app sends the test-sound packet after 2 seconds on the same channel. The Android capture shows both corresponding ACKs, but the app's generic ClassicCommandSession currently logs raw RX and labels this action as sent, not verified state. It does not yet decode a sound-state readback. Do not use the last sent value as a confirmed setting.

Illustrative pseudocode (not a complete transport implementation):

```text
with_serialized_rfcomm_session(paired_speaker):
    send(02 01 8E)
    old = await_matching_frame(03 01 8F VV, timeout=4s).VV
    validate(0 <= old <= 31)
    target = clamp(requested_step, 0, 31)
    if target == old: return confirmed(old)
    send(03 01 8D target)
    await_matching_frame(05 00 00 01 8D 00, timeout=4s)
    wait(500ms)
    send(02 01 8E)
    actual = await_matching_frame(03 01 8F VV, timeout=4s).VV
    return confirmed(actual) only if actual == target
```

### 5. macOS system volume and media controls: separate from Bluetooth protocol

On macOS, the app's left slider uses the BOOM 3 RFCOMM volume read/set sequence; the right slider represents the **current macOS system output**, not a permanently selected built-in speaker. Read/write the default endpoint through Standard Additions, verifying the CoreAudio device ID/UID before and after a write; the system slider polls once per second. The following commands were tested successfully in Terminal:

```sh
osascript -e 'output volume of (get volume settings)'
osascript -e 'set volume output volume 50'
```

The app also reads `output muted of (get volume settings)`. Bluetooth absolute volume can synchronize both sliders, so don't send a second write merely because the other slider has changed.

For global media control, the app uses the separate open-source [ungive/media-control](https://github.com/ungive/media-control) helper (0.9.1 in this build). It does not use the speaker's RFCOMM protocol for playback control or Now Playing metadata. The helper commands tested/used are:

```sh
media-control toggle-play-pause
media-control next-track
media-control previous-track
media-control get --micros --no-artwork
media-control seek 60
```

The last two are the app's metadata/seek integration; support for metadata and seeking depends on the current player. Poll metadata about every 2 seconds, extrapolate elapsed time only while playing, and recheck track identity before seeking. The user confirmed the media-control approach works on their Mac; individual seek and all supported OS combinations have not been exhaustively hardware-tested. Avoid launching Apple Music via application-specific AppleScript or assuming a private MediaRemote call reporting SENT implies playback changed.

### 6. Other observed messages — not yet decoded

For future research, these additional query/response pairs were observed on the same RFCOMM stream. Their meanings are not established and they are **not** claimed as stable control commands:

| TX | RX example (or response prefix) |
|---|---|
| `02 00 06` | `0A 00 07 <data>` |
| `02 01 BE` | `04 01 BF 01 13` |
| `02 04 14` | `04 04 15 00 00` |
| `02 01 7C` | `0F 01 7D <data>` |
| `02 01 85` | `05 01 86 02 00 00` |
| `02 01 77` | `03 01 78 04` (other values observed) |
| `02 01 60` | `03 01 61 00` |
| `02 01 93` | `03 01 94 00` |
| `02 04 44` | `03 04 45 00` |
| `02 01 88` | `08 01 89 <data>` |
| `02 01 9B` | `03 01 9C FF` |
| `02 01 63` | `03 01 64 00` |
| `03 01 7E XX` (01/07/0A observed) | `LL 01 7F <data>` |
| `02 01 B7` | `03 01 B8 00` or `03 01 B8 01` |
| `02 01 96` | `04 01 97 00 0F` |
| `02 04 2A` | `03 04 2B 01` |

Additional write opcodes with zero-status ACKs observed: `01:62`, `01:79`, `01:8A`, `01:95`, `01:B9`, `04:26`. Their functions and argument meanings are not verified; I am deliberately not recommending replaying them as controls. EQ, sound-state readback and audio-source takeover/"take over playback" are not yet established from this capture. The `63/64` query pair is not yet proven to be sound-state readback.

No device addresses, personal names, device serials, or raw captures are included here. These notes describe the current implementation, not a guarantee that all features in 0.4.24 have been tested on every Mac or firmware.


## Acknowledgments

Protocol investigation and UE Boom Control implementation by [trisanghy](https://github.com/trisanghy). Thanks to [countableSet/ue-boom-re](https://github.com/countableSet/ue-boom-re), [skilo-sh/Reversing-UE-Boom](https://github.com/skilo-sh/Reversing-UE-Boom), and [ungive/media-control](https://github.com/ungive/media-control). media-control is distributed under BSD-3-Clause; its upstream notices are retained in the packaged helper. This is an independent unofficial utility, not affiliated with Logitech or Ultimate Ears. Source is published for inspection; no new license for the application's own source is asserted without the author's approval.
