Thanks for documenting the UE BOOM Bluetooth protocol. I would like to contribute additional BOOM 3 findings and the transaction approach used in my macOS utility, UE Boom Control 0.4.24.

## 1. Evidence and scope

- Hardware: one UE BOOM 3, paired with Android and macOS. No claim of compatibility with all UE models or firmware revisions.
- Android HCI snoop capture: 8,984 HCI records; 78 observed `05 00 00 01 8D 00` response frames. Direct RFCOMM volume control was subsequently tested successfully on the physical speaker from macOS using Swift/IOBluetooth.
- The speaker and current macOS Bluetooth output volume also synchronize in practice (consistent with AVRCP Absolute Volume). They are not independent gain controls when BOOM 3 is the active output.
- The table distinguishes hardware-tested volume commands, capture-observed commands, and other commands implemented in the app. A successful Bluetooth write alone does not prove that a command took effect.

## 2. Bluetooth Classic SPP / RFCOMM command reference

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

### Volume scale and examples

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

## 3. BLE GATT power and battery (implemented in the app)

These are separate from the newly verified Classic volume commands. The app uses the following existing GATT protocol; the Android capture/volume replay does not independently validate all BLE behaviors.

| Operation | Characteristic UUID | Value / operation |
|---|---|---|
| Power on | `C6D6DC0D-07F5-47EF-9B59-630622B01FD3` | Six bytes of the paired host Bluetooth controller MAC in normal order, then `01` |
| Power off | `C6D6DC0D-07F5-47EF-9B59-630622B01FD3` | Same six host bytes, then `02` |
| Battery percentage | `2A19` | Read characteristic; first byte 0–100, reject out-of-range values |

Example power-on payload with a fictitious host address: `AA BB CC DD EE FF 01`. Use the paired **host** address, not the speaker address. Match the BLE peripheral to the selected Classic speaker, verify the power characteristic supports writes, prefer writes with response, and do not infer that the speaker is on merely from a successful write. Classic power-off is used as a fallback when the verified BLE link is unavailable and the speaker is connected. Battery polls are spaced about 10 minutes apart and deferred while other operations are in progress.

## 4. Reliable transaction pattern used by UE Boom Control 0.4.24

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

## 5. macOS system volume and media controls: separate from Bluetooth protocol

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

## 6. Other observed messages — not yet decoded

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

Thanks again for the original reverse-engineering work. I hope the verified volume commands and implementation details help other developers.

**Contribution by [trisanghy](https://github.com/trisanghy).**
