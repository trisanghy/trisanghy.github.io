# BOOM Cast LAB — two independent transports
- LAN: HTTP PCM16 stereo, sender and receiver use the Mac's LAN relay. The public page links to it using top-level navigation (no mixed-content fetch).
- WebRTC: browser sender/receiver, manually copy SDP offer and answer; ICE/STUN, optional user-supplied TURN. No TURN service is bundled. SDP exchange is a **test** step, not production six-digit Internet pairing.
- Android LAB opens the receiver page only after checking that the selected speaker has an audio link. Browser audio routing is ultimately controlled by the OS. Keep the receiver page open; screen-lock/background behavior is not guaranteed. Test with a low volume and the built-in short tone first.
- Mac browser can send an audio file, the short test tone, or an explicitly shared tab/screen with audio if supported. This is not native macOS system audio capture.
## LAN
Clone this repository on Mac; run `python3 tools/ue-cast-lan.py` from its root. It listens on 0.0.0.0:8767 only for this explicit local test; restrict the Mac firewall to your trusted LAN, never forward the port to the Internet. It uses HTTP (not encrypted); do not use untrusted Wi-Fi.
Open http://localhost:8767 on Mac. Select Sender, pair using the printed six-digit code. On the phone open https://trisanghy.github.io/ue/cast.html?mode=lan&role=receiver and enter the Mac's private IP and port 8767, then pair as Receiver. Each role uses the code once; browser remembers its token until relay restart. The code expires after 5 minutes and is limited to 5 wrong tries per role. Start the receiver, then choose a file or test tone on Mac. Stop both and terminate the relay when done.
## WebRTC
Open https://trisanghy.github.io/ue/cast.html?mode=rtc&role=sender on Mac, receiver URL on phone. Create offer, copy to receiver; receiver creates answer, copy back to sender and apply. Wait for ICE connected, then play tone/file on Mac. If direct ICE fails, supply trusted TURN credentials on both sides and optionally select relay-only. Do not publish SDP or TURN credentials. The log includes candidate types, RTT and RTP metrics, not SDP or credentials.
## Verification
`python3 tools/test_ue_cast_lan.py` and `node --check ue/cast.js` are automated checks. Real sound, Internet ICE, and Bluetooth latency must be verified on devices.
