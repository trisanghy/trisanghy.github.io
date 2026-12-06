#!/usr/bin/env python3
"""Run portable Swift policy tests against the actual source definitions."""
from pathlib import Path
import tempfile, subprocess
src=(Path(__file__).resolve().parents[1]/'Sources/Main.swift').read_text()
assert 'return send(19) { _ in completion() }' in src
assert 'Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString")' in src
assert 'Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion")' in src
assert 'https://github.com/trisanghy' in src and 'https://trisanghy.github.io/' in src
assert 'aboutSettings' in src
assert '@AppStorage("speakerImageSize.v1")' in src
assert 'speakerSizeSettings' in src
assert 'let canvas = speakerCanvas' in src
assert 'preferHAL: isMac && actual.bluetooth' in src
assert 'OutputControl.isDefaultEndpoint(id, uid: uid)' in src
assert 'if let check = draftRouteGuard, !check()' in src
assert 'self.powerOffPauseToken == token' in src
assert 'self.sendPowerOff()' in src
# Layout-only regression checks: preserve all original action routes.
for required in ['speakerPanel.frame(width: 347, height: speakerPanelHeight)', 'infoPanel.frame(width: 347, height: rightPanelHeight)', 'quickPanel.frame(width: 347, height: rightPanelHeight)', 'model.connectClassic()', 'model.readLinkedBattery()', 'speakerVolume.step(up)', 'model.togglePower()', 'window.styleMask.insert(.fullSizeContentView)', 'Bundle.main.url(forResource: "AppIcon", withExtension: "icns")']:
    assert required in src, required
for required in ['SMAppService.mainApp.register()', 'SMAppService.mainApp.unregister()', 'SMAppService.mainApp.status', 'MenuBarExtra("UE Boom Control"', 'StartupWindowPolicy.shared.apply()', 'NSApp.hide(nil)', 'openWindow(id: "main")', '@AppStorage(startHiddenKey) private var startHidden = false', 'private let defaultSpeakerFinish = "tropical"']:
    assert required in src, required
assert 'SpeakerHotspotLayout.rect(image: art.size, canvas: canvas, up: true)' in src
assert 'SpeakerHotspotLayout.rect(image: art.size, canvas: canvas, up: false)' in src
assert 'volumeHotspot(true, size: plus.size).position(x: plus.midX, y: plus.midY)' in src
assert 'volumeHotspot(false, size: minus.size).position(x: minus.midX, y: minus.midY)' in src
assert 'schedule(after: 0.35, step: step, canRepeat: canRepeat)' in src
assert 'self.schedule(after: 0.18, step: step, canRepeat: canRepeat)' in src
assert 'NSEvent.pressedMouseButtons & 1' in src
assert '.onEnded { _ in hold.stop() }' in src
assert '.onDisappear { hold.stop() }' in src
for required in ['queuedPower', 'cancelPassiveReadIfSafe()', 'self.stage = 2', 'retaining last confirmed level', 'draftDeadline', 'connectionClock', '.disabled(!controller.canVolume)']:
    assert required in src, required
assert '.disabled(!controller.canVolume || controller.busy)' not in src
assert 'model.working && !model.batteryReading ? L("Đang xử lý…"' not in src
# Diagnostic logging is opt-in, and no log is appended while disabled.
assert '@Published var diagnosticsEnabled = false' in src
assert 'guard diagnosticsEnabled else { return }' in src
assert 'logs.removeAll(keepingCapacity: false)' in src
assert 'isOn: $model.diagnosticsEnabled' in src
assert 'guard diagnosticsEnabled, !logs.isEmpty else { return }' in src
# Prioritize verified relative command; stale readback must not replay a step.
assert 'send([0x04, 0x01, 0xBB, 0x00, direction])' in src
assert 'let direction: UInt8 = target > value ? 0 : 1' in src
assert 'relativeAttempts < 62' in src
assert 'relativeStalls < 2' in src
assert 'writeOpcode == 0xBB ? 0.015 : 0.20' in src
assert 'requestReadback(delay: relativeStalls == 1 ? 0.15 : 0.35)' in src
assert 'relativeExpected = direction == 0 ? value + 1 : value - 1' in src
assert 'func retarget(_ target: UInt8) -> Bool' in src
assert 'let limit = (refreshService || needsClassicHandshake) ? 1.2 : 0.65' in src
assert 'Fast path: cached LWACP RFCOMM; skip redundant Classic connection.' in src
assert 'if state.phase == .finished { _ = opened.setDelegate(nil); _ = opened.close() }' in src
assert 'draftDue = lastInput.addingTimeInterval(0.045)' in src
assert 'stage == 1 ? writeOpcode : 0x8E' in src
assert 'value == requested' in src
# Physical volume never substitutes HAL readback for actual firmware volume.
assert 'Physical speaker volume is always read and verified through LWACP.' in src
assert 'audioVolumePreferredTarget' not in src
# Settings must not flicker due to background volume or battery transactions.
assert 'if wakeSent { wakeSent = false }' in src
assert 'speakerVolume.refresh(allowPassiveRead: !model.advanced)' in src
assert 'if !model.advanced { model.pollBatteryIfDue() }' in src
assert src.count('Timer.publish(every: 1, tolerance: 0.1, on: .main, in: .common)') == 2
assert 'Timer.publish(every: 2, tolerance: 0.2, on: .main, in: .common)' in src
assert '@StateObject private var pollClocks = PollClockState()' in src
poll_state = src.split('private final class PollClockState:',1)[1].split('struct ContentView:',1)[0]
assert '@Published' not in poll_state
for name in ['lastConnectionPoll','lastVolumePoll','lastMediaPoll']:
    assert f'var {name} = Date.distantPast' in poll_state
    assert f'pollClocks.{name} = now' in src

# Off or disconnected uses neutral chrome and accent; the main speaker retains its color at reduced brightness.
assert 'grayscaleAppearance ? 0x505050 : ThemeBackgroundPalette.softened(selectedFinish.fabric, finishID: selectedFinish.id)' in src
assert 'grayscaleAppearance ? 0x303030 : ThemeBackgroundPalette.softened(selectedFinish.cap, finishID: selectedFinish.id)' in src
assert '.saturation(backgroundSaturation).blur(radius: 42)' in src
assert 'grayscaleAppearance ? 0 : 1' in src  # header artwork remains neutral
assert '.colorMultiply(Color(white: grayscaleAppearance ? 0.45 : 1.0))' in src
assert '.brightness(connected ? 0 : -0.025)' not in src
# Approved Borderless Lab V6 appearance, without its separate preferences or storage.
assert src.count('RoundedRectangle(cornerRadius: 12, style: .continuous)') == 3
assert src.count('.strokeBorder(') == 1  # retain volume-boundary feedback
assert '.background(Color(nsColor: chromeColor))' not in src
assert 'location: min(1, 44 / max(proxy.size.height, 1))' in src
assert 'location: min(1, 140 / max(proxy.size.height, 1))' in src
assert 'tintNativeTitlebar(window)' in src and 'coverTitlebarSeam(parent)' in src
assert 'window.titlebarSeparatorStyle = .none' in src
assert 'UE Boom Control Borderless Lab' not in src
assert '.onChange(of: grayscaleAppearance) { _ in refreshDockIcon() }' in src
assert 'queuedPower == false || powerOffPauseToken != nil || classicPowerOff' in src
assert 'if powerOffPauseToken != nil { return L(' in src

assert 'self.volumeNeedsHandshake.insert(target)' in src
assert 'volumeNeedsHandshake.remove(classicSelected)' in src
assert '"· " + controller.endpointName' in src
# Launch-time control recovery and media input regressions.
assert 'let needsHandshake = self.volumeNeedsHandshake.contains(target)' in src
assert 'initial == nil, !retriedOpen' in src
assert 'send([0x03, 0x01, 0x90, legacy])' in src
assert 'initial == nil, !retriedOpen' in src
assert 'seekInFlight = true; metadataEpoch += 1; mediaPending += 1' in src
assert 'self.seekRevision == revision && !self.seekNeedsCommit' in src
assert 'DragGesture(minimumDistance: 0, coordinateSpace: .local)' in src
assert 'NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp])' in src
assert 'localMediaKeys.start(media: media, volume: speakerVolume, model: model)' in src
assert 'volume.step(key == 126)' in src
assert 'if key == 49 {' in src
assert 'if !event.isARepeat { _ = media.send(16) }' in src
assert 'guard model.confirmedConnected, !model.grayscaleAppearance, volume.canVolume else { return nil }' in src
assert 'localMediaKeys.start(media: media, volume: macVolume, model: model)' not in src
assert 'media.send(key == 123 ? 18 : 17)' in src
assert 'volume.changeVolume(volume.volume + (key == 126 ? 0.05 : -0.05))' not in src
# Named finish catalog and bounded absolute write/readback policy.
for required in ['static let all: [SpeakerFinish]', 'ApprovedSpeakerArt.ids.map { resolve($0) }', 'speakerFinishes.v1', 'speakerPhotos.v1', 'writeAttempts < 3', 'writeRequested()', 'handleResponseTimeout()', 'readRetries < 1', 'send([0x03, 0x01, 0x8D, target])']:
    assert required in src, required
assert src.count('group: "studio")') == 6
# Standalone macOS 27 SDK uses a State macro plugin not shipped in some CLT installs.
assert '@State ' not in src
assert 'class SpeakerAppearanceState: ObservableObject' in src
assert '@StateObject private var appearanceState = SpeakerAppearanceState()' in src
assert 'appearanceState.speakerFinishes[appearanceKey] = finish.id' in src
assert 'FinishArtwork' not in src
assert 'class SpeakerAppearanceState: ObservableObject' in src
assert '@Published var expanded = false' in src
assert '@Published var advancedExpanded = false' in src
assert 'appearanceState.advancedExpanded.toggle()' in src
assert 'appearanceState.advancedExpanded = false' in src
assert 'MenuBarExtra("UE Boom Control", systemImage: "speaker.wave.2", isInserted: $showMenuBarIcon)' in src
assert src.count('@AppStorage(menuBarIconKey) private var showMenuBarIcon = true') == 2
assert '@AppStorage(hideDockIconKey) private var hideDockIcon = false' in src
assert '(hidden && permitted) ? .accessory : .regular' in src
assert 'guard CBManager.authorization == .allowedAlways else { return }' in src
assert 'model.startBluetooth()' in src
assert 'model.requestBluetoothPermission()' in src
assert 'classicDiscoveryQueue.async' in src
assert 'Privacy_Bluetooth' in src
assert 'NSApp.setActivationPolicy(policy)' in src
assert 'applicationShouldHandleReopen' in src
assert 'window.makeKeyAndOrderFront(nil)' in src
assert 'window.orderOut(nil)' in src
assert '@NSApplicationDelegateAdaptor(UEBoomApplicationDelegate.self)' in src
assert '.onChange(of: hideDockIcon)' in src
assert 'var powerTransition: String?' in src
assert 'ProductPhotoCatalog.sources' not in src
# Asset regression: all 20 actual PNGs must be present, and the picker must never bulk-fetch originals.
import struct
import json
art = Path(__file__).resolve().parents[1]/'assets/approved/v1/full'
ids = json.loads((art/'manifest.json').read_text())['ids']
assert len(ids) == len(set(ids)) == 20
# The UI and packaged Retina previews must use the exact same 20 originals.
assert 'static var ordered: [SpeakerFinish] { ApprovedSpeakerArt.ids.map { resolve($0) } }' in src
approved = src.split('private enum ApprovedSpeakerArt {', 1)[1].split('private struct ProductPhotoPreview', 1)[0]
# Asset revisions may change independently when the 20 approved PNGs are updated.
import re
assert re.search(r'static let revision = "[0-9a-f]{40}"', approved), "Missing immutable image revision"
assert '2_000_000' not in approved
assert json.loads(approved.split('static let ids = ', 1)[1].splitlines()[0]) == ids
build = (Path(__file__).resolve().parent/'build.sh').read_text()
assert 'prepare-thumbnails.sh' in build
assert 'assets/approved/v1/thumbnails' in build
assert 'cp "$art/$id.png" "$thumbs/$id.png"' in build
thumbs = art.parent/'thumbnails'
assert (thumbs/'REVISION').read_text().strip() == re.search(r'static let revision = "([0-9a-f]{40})"', approved).group(1)
assert set(p.stem for p in thumbs.glob('*.png')) == set(ids)
for id in ids:
    data = (thumbs/(id+'.png')).read_bytes()
    assert data[:8] == b'\x89PNG\r\n\x1a\n'
    w,h = struct.unpack('>II',data[16:24])
    assert min(w,h) > 0 and max(w,h) <= 256 and data[25] in (4,6), (id,w,h)
assert 'hasAlpha: yes' in build
assert build.split('for id in ', 1)[1].split('; do', 1)[0].split() == ids

for id in ids:
    data = (art/(id+'.png')).read_bytes()
    assert data[:8] == b'\x89PNG\r\n\x1a\n'
    w,h = struct.unpack('>II',data[16:24])
    assert w >= 100 and h >= 250 and data[25] == 6, (id,w,h)
assert 'ApprovedSpeakerArt.thumbnail(finish.id)' in src
assert 'ApprovedSpeakerArt.fullURL(id)' in src
# Full artwork is reused from disk, and bundled thumbnails are never generated at runtime.
loader = src.split('private final class SpeakerAppearanceState:', 1)[1].split('// Local-only media shortcuts.', 1)[0]
assert 'configuration.urlCache = nil' in loader
assert 'configuration.requestCachePolicy = .reloadIgnoringLocalCacheData' in loader
assert 'download?.cancel()' in loader
assert 'self.requestGeneration == generation, self.selectedProductID == id' in loader
assert 'self.productPhotos = [id: result]' in loader
assert 'productPhotos.removeAll()' in loader
assert 'ApprovedSpeakerArt.purgeLegacyCache()' in loader
assert 'Data(contentsOf: file)' in loader
assert 'try data.write(to: file, options: .atomic)' in loader
assert 'if !retry { return }' in loader
assert loader.index('Data(contentsOf: file)') < loader.index('if !retry { return }') < loader.index('session.dataTask')
assert loader.index('try data.write(to: file, options: .atomic)') < loader.rindex('try ApprovedSpeakerArt.pruneSelectedArtwork(keeping: file)')
assert 'UE Boom Control/Selected Artwork' in approved
assert 'old.lastPathComponent != full.lastPathComponent' in approved
assert 'for name in ["Approved PNG", "Product Photos v1"]' in approved
assert 'generatedThumbnail' not in src and 'selectedThumbnails' not in src
assert 'appearanceState.loadProduct(finish.id)' in src
assert 'ProductPhotoPreview(image: ApprovedSpeakerArt.thumbnail(finish.id))' in src
assert '.onChange(of: isBoom3)' in src
assert 'refreshVolumeEndpoints(); refreshSpeakerPhoto()' in src

assert 'loadCatalog(' not in src
assert 'Approved Thumbnails' in src
def section(start,end):
    return src[src.index(start):src.index(end,src.index(start))]
code='import Foundation\n#if canImport(CoreGraphics)\nimport CoreGraphics\n#endif\nprivate let vietnamese = false\nprivate func L(_ vi: String, _ en: String) -> String { en }\n'
code+=section('struct ClassicTransaction {','final class ClassicCommandSession:')
code+=section('enum DirectVolumeRequest {','final class DirectVolumeSession:')
code+=section('private enum MediaCommandPolicy {','final class SystemMediaController:')
code+=section('enum TimerAction:','private let violet =')
code+=section('private enum ThemeBackgroundPalette {','private struct SpeakerFinish: Identifiable {')
code+='''
for i in -100...200 {
    let step = DirectVolumeRequest.level(i)
    assert(step <= 31)
    assert(DirectVolumeRequest.percent(step) >= 0 && DirectVolumeRequest.percent(step) <= 100)
}
for i in UInt8(0)...UInt8(31) {
    assert(DirectVolumeRequest.level(DirectVolumeRequest.percent(i)) == i)
    assert(DirectVolumeRequest.step(1).desired(from: i) == min(31, i+1))
    assert(DirectVolumeRequest.step(-1).desired(from: i) == (i == 0 ? 0 : i-1))
    assert(DirectVolumeRequest.mute.desired(from: i) == 0)
}
assert(DirectVolumeRequest.unmute(17).desired(from: 0) == 17)
assert(DirectVolumeRequest.unmute(nil).desired(from: 0) == nil)
assert(PowerPolicy.grayscaleAppearance(connected: false, evidence: .unknown, turningOff: false))
assert(PowerPolicy.grayscaleAppearance(connected: false, evidence: .onRequested, turningOff: false))
assert(PowerPolicy.grayscaleAppearance(connected: true, evidence: .offRequested, turningOff: false))
assert(PowerPolicy.grayscaleAppearance(connected: true, evidence: .unknown, turningOff: true))
assert(!PowerPolicy.grayscaleAppearance(connected: true, evidence: .unknown, turningOff: false))
for id in ["love", "sunset", "berry-pink", "ultraviolet"] {
    assert(ThemeBackgroundPalette.saturation(for: id) == 0.75)
    assert(ThemeBackgroundPalette.softened(0x808080, finishID: id) == 0x808080)
    let adjusted = ThemeBackgroundPalette.softened(0xb62e3f, finishID: id)
    let spread = Int((adjusted >> 16) & 255) - Int((adjusted >> 8) & 255)
    assert(abs(Double(spread) - 0.75 * Double(0xb6 - 0x2e)) <= 1)
}
for id in ["night", "lagoon", "forest", "peach", "camo"] {
    assert(ThemeBackgroundPalette.softened(0xb62e3f, finishID: id) == 0xb62e3f)
}


assert(SoundCommandPlan.setting(true) == [3,1,0x65,1])
assert(SoundCommandPlan.followUp(false) == nil)
assert(SoundCommandPlan.followUp(true) == [4,1,0x6c,0x60,0xc0])
var t = ClassicTransaction()
assert(t.move(from: .idle, to: .connecting)); assert(!t.move(from: .idle, to: .opening)); assert(t.finish()); assert(!t.finish())
assert(MediaCommandPolicy.command(16) == "toggle-play-pause")
assert(MediaCommandPolicy.command(17) == "next-track")
assert(MediaCommandPolicy.command(18) == "previous-track")
assert(MediaCommandPolicy.command(19) == "pause")
assert(MediaCommandPolicy.command(20) == "play")
assert(TimerAction.play.mediaCommandCode == 20 && TimerAction.pause.mediaCommandCode == 19)
assert(TimerAction.playPause.mediaCommandCode == 16)
assert(TimerAction.play.isPlayback && TimerAction.pause.isPlayback)
assert(!TimerAction.play.isVolume && !TimerAction.pause.isVolume)
assert(!TimerAction.play.isPower && !TimerAction.pause.hasAmount)
assert(TimerAction.play.rawValue == "Phát" && TimerAction.pause.rawValue == "Tạm dừng")
assert(TimerAction.playPause.rawValue == "Phát / tạm dừng")
assert(TimerAction.play.displayName == "Play" && TimerAction.pause.displayName == "Pause")
assert(TimerAction.on.rawValue == "Bật loa" && TimerAction.on.displayName == "Power on")
assert(TimerAction.macUp.isMacVolume && !TimerAction.volumeUp.isMacVolume)
assert(SchedulePolicy.desiredVolume(.macUp, current: 0.95, amount: 10) == 1)
let json = Data("{\\"title\\":\\"Test\\",\\"durationMicros\\":200000000,\\"elapsedTimeNowMicros\\":50000000,\\"playing\\":true,\\"playbackRate\\":1}".utf8)
let track = try NowPlayingSnapshot.decode(json, wall: 0, uptime: 10)!
assert(track.position(at: 15) == 55)
assert(NowPlayingSnapshot.clock(65) == "1:05")
print("Policy tests passed: RFCOMM state, volume, sound, legacy schedule, media and timeline.")
'''
# Execute the real volume queue controller with a deterministic fake Bluetooth transport.
code += """
protocol ObservableObject {}
@propertyWrapper struct Published<Value> {
    var wrappedValue: Value
    init(wrappedValue: Value) { self.wrappedValue = wrappedValue }
}
let captureMode = false
final class Controller {
    var classicSelected = "speaker"
    var confirmedConnected = true
    var ready = true
    var directVolumeReady = true
    var powerTransition: String? = nil
    struct Speaker { let name = "Test" }
    var activeClassic: Speaker? = Speaker()
    var requests: [DirectVolumeRequest] = []
    var allowRetarget = false
    var retargets: [UInt8] = []
    func retargetDirectVolume(_ level: UInt8) -> Bool {
        guard allowRetarget, callback != nil else { return false }
        retargets.append(level); return true
    }
    var callback: ((Bool, String, UInt8?, UInt8?) -> Void)?
    func runDirectVolume(_ request: DirectVolumeRequest, completion: @escaping (Bool, String, UInt8?, UInt8?) -> Void) -> Bool {
        guard directVolumeReady else { return false }
        requests.append(request); directVolumeReady = false; callback = completion
        return true
    }
    func complete(_ level: UInt8) {
        let cb = callback; callback = nil; directVolumeReady = true
        cb?(true, "test", level, level)
    }
}
"""
code += section('protocol VolumeBarControl:', 'final class EndpointVolumeController:')
code += section('final class DirectSpeakerVolumeController:', 'private enum MediaCommandPolicy')
code += """
let fake = Controller()
let control = DirectSpeakerVolumeController()
control.configure(fake)
control.refresh(allowPassiveRead: false)
assert(fake.requests.isEmpty)
control.refresh()
assert(fake.requests.count == 1)
fake.complete(9)
control.editing(true)
control.changeVolume(0.95)
RunLoop.main.run(until: Date().addingTimeInterval(0.5))
assert(fake.requests.count == 2)
if case .set(let amount) = fake.requests[1] { assert(DirectVolumeRequest.level(amount) == 29) } else { fatalError("missing user write without end-edit callback") }
control.changeVolume(0.50)
fake.complete(29)
assert(control.volume == 16.0 / 31.0)
control.editing(false)
assert(fake.requests.count == 3)
if case .set(let amount) = fake.requests[2] { assert(DirectVolumeRequest.level(amount) == 16) } else { fatalError("queued write lost") }
fake.complete(16)
control.step(true); control.step(true)
RunLoop.main.run(until: Date().addingTimeInterval(0.5))
assert(fake.requests.count == 4)
if case .set(let amount) = fake.requests[3] { assert(DirectVolumeRequest.level(amount) == 18) } else { fatalError("rapid clicks lost") }
fake.complete(18)
control.toggleMute()
RunLoop.main.run(until: Date().addingTimeInterval(0.5))
assert(fake.requests.count == 5)
fake.complete(0)
control.toggleMute()
RunLoop.main.run(until: Date().addingTimeInterval(0.5))
assert(fake.requests.count == 6)
if case .set(let amount) = fake.requests[5] { assert(DirectVolumeRequest.level(amount) == 18) } else { fatalError("unmute target lost") }
fake.complete(18)
fake.allowRetarget = true
control.changeVolume(0.9)
RunLoop.main.run(until: Date().addingTimeInterval(0.4))
assert(fake.requests.count == 7)
control.changeVolume(0.2)
RunLoop.main.run(until: Date().addingTimeInterval(0.4))
assert(fake.retargets == [6])
assert(fake.requests.count == 7)
fake.complete(6)
assert(abs(control.volume - 6.0/31.0) < 0.001)
var routeValid = true
control.syncFromMac(0.40, routeGuard: { routeValid })
routeValid = false
RunLoop.main.run(until: Date().addingTimeInterval(0.4))
assert(fake.requests.count == 7, "stale Mac output must never write to speaker")
routeValid = true
control.syncFromMac(0.40, routeGuard: { routeValid })
RunLoop.main.run(until: Date().addingTimeInterval(0.4))
assert(fake.requests.count == 8)
if case .set(let amount) = fake.requests[7] { assert(DirectVolumeRequest.level(amount) == 12) } else { fatalError("missing matched Mac-to-speaker write") }
fake.complete(12)
assert(abs(control.volume - 12.0/31.0) < 0.001)
print("Volume queue regression passed: missing drag-end, concurrent draft, rapid steps, mute restoration, live retarget and guarded Mac volume synchronization.")
"""
code += section('private enum SpeakerImageSizing {', 'private final class VolumeHoldRepeater:')
code += """
let imageSize = CGSize(width: 888, height: 1776)
let canvasSize = CGSize(width: 180, height: 248.4)
let plusHit = SpeakerHotspotLayout.rect(image: imageSize, canvas: canvasSize, up: true)
let minusHit = SpeakerHotspotLayout.rect(image: imageSize, canvas: canvasSize, up: false)
assert(abs(plusHit.midX - 90) < 0.01 && abs(minusHit.midX - 90) < 0.01)
assert(abs(plusHit.midY - 58.374) < 0.01)
assert(abs(minusHit.midY - 108.054) < 0.01)
assert(plusHit.maxY < minusHit.minY)
assert(!plusHit.intersects(minusHit))
let wideHit = SpeakerHotspotLayout.rect(image: CGSize(width: 1000, height: 1000), canvas: canvasSize, up: false)
assert(abs(wideHit.midY - (34.2 + 180 * 0.435)) < 0.01)
assert(SpeakerImageSizing.options == [100, 125, 135, 150, 170])
assert(SpeakerImageSizing.normalized(999) == 100)
for percent in SpeakerImageSizing.options {
    let canvas = SpeakerImageSizing.canvas(percent)
    let scale = CGFloat(percent) / 100
    assert(abs(canvas.height - 248.4 * scale) < 0.001)
    assert(canvas.width <= 347 - 28)
    let plus = SpeakerHotspotLayout.rect(image: imageSize, canvas: canvas, up: true)
    let minus = SpeakerHotspotLayout.rect(image: imageSize, canvas: canvas, up: false)
    assert(abs(plus.midY - plusHit.midY * scale) < 0.001)
    assert(abs(minus.midY - minusHit.midY * scale) < 0.001)
    assert(!plus.intersects(minus))
    assert(SpeakerImageSizing.panelHeight(percent) - canvas.height >= 165)
}
print("Fitted PNG volume hotspots and all five artwork sizes passed.")
"""
with tempfile.TemporaryDirectory() as tmp:
    f=Path(tmp)/'Policies.swift'; f.write_text(code)
    subprocess.run(['swiftc',str(f),'-o',str(Path(tmp)/'tests')],check=True)
    subprocess.run([str(Path(tmp)/'tests')],check=True)
