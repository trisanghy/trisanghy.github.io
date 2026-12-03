import SwiftUI
import AppKit
import AVKit
import AVFoundation
import UniformTypeIdentifiers

struct MediaEntry: Identifiable, Equatable {
    let id = UUID()
    let url: URL
    var name: String { url.lastPathComponent.isEmpty ? (url.host ?? "Media") : url.lastPathComponent }
}

final class PlayerState: ObservableObject {
    let player = AVPlayer()
    @Published var items: [MediaEntry] = []
    @Published var history: [MediaEntry] = []
    @Published var current: MediaEntry?
    @Published var playing = false
    @Published var elapsed: Double = 0
    @Published var duration: Double = 0
    @Published var volume: Double = 0.8 { didSet { player.volume = Float(volume) } }
    @Published var speed: Float = 1 { didSet { if playing { player.rate = speed } } }
    @Published var status = "Ready to play"
    private var observer: Any?
    private var endObserver: NSObjectProtocol?
    init() {
        player.volume = 0.8
        observer = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.25, preferredTimescale: 600), queue: .main) { [weak self] time in
            guard let self else { return }
            self.elapsed = max(0, time.seconds.isFinite ? time.seconds : 0)
            let length = self.player.currentItem?.duration.seconds ?? 0
            self.duration = length.isFinite && length > 0 ? length : 0
            self.playing = self.player.rate != 0
            if let item = self.player.currentItem, item.status == .failed {
                self.status = item.error?.localizedDescription ?? "Unable to play this media"
            } else if self.player.timeControlStatus == .playing { self.status = "Playing" }
        }
        endObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: nil, queue: .main) { [weak self] note in
            guard let self, let ended = note.object as? AVPlayerItem, ended === self.player.currentItem else { return }
            self.playing = false
            self.next()
        }
    }
    deinit {
        if let observer { player.removeTimeObserver(observer) }
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
    }
    func openFiles() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [.movie, .audio, .mpeg4Movie, .quickTimeMovie]
        if panel.runModal() == .OK { add(panel.urls) }
    }
    func add(_ urls: [URL]) {
        let added = urls.map { MediaEntry(url: $0) }
        items.append(contentsOf: added)
        if let first = added.first { load(first) }
    }
    func addURL(_ text: String) {
        guard let url = URL(string: text.trimmingCharacters(in: .whitespacesAndNewlines)),
              ["http","https"].contains(url.scheme?.lowercased() ?? ""), url.host != nil,
              url.user == nil, url.password == nil else { status = "Enter a valid HTTP or HTTPS URL"; return }
        add([url])
    }
    func load(_ item: MediaEntry) {
        current = item
        history.removeAll { $0.id == item.id }; history.insert(item, at: 0)
        elapsed = 0; duration = 0; status = "Opening media…"
        player.replaceCurrentItem(with: AVPlayerItem(url: item.url))
        player.playImmediately(atRate: speed); playing = true
    }
    func toggle() {
        guard current != nil else { openFiles(); return }
        if player.rate != 0 { player.pause(); playing = false; status = "Paused" }
        else { player.playImmediately(atRate: speed); playing = true }
    }
    func seek(_ seconds: Double) {
        guard duration > 0, seconds.isFinite else { return }
        player.seek(to: CMTime(seconds: min(duration,max(0,seconds)), preferredTimescale: 600))
    }
    func next() { if let current, let i = items.firstIndex(of: current), i+1 < items.count { load(items[i+1]) } }
    func previous() { if let current, let i = items.firstIndex(of: current), i>0 { load(items[i-1]) } }
    func stop() { player.pause(); player.replaceCurrentItem(with: nil); current = nil; playing = false; elapsed = 0; duration = 0; status = "Ready to play" }
}

struct NativeVideo: NSViewRepresentable {
    let player: AVPlayer
    func makeNSView(context: Context) -> AVPlayerView {
        let view = AVPlayerView()
        view.controlsStyle = .none
        view.player = player
        view.videoGravity = .resizeAspect
        return view
    }
    func updateNSView(_ view: AVPlayerView, context: Context) { view.player = player }
}

struct PlayerView: View {
    @ObservedObject var state: PlayerState
    @State private var sidebar = true
    @State private var recent = false
    @State private var showURL = false
    @State private var url = ""
    private let accent = Color(red: 0.72, green: 0.55, blue: 0.98)
    private let panel = Color(red: 0.105, green: 0.11, blue: 0.15)
    private let dark = Color(red: 0.065, green: 0.067, blue: 0.09)
    func time(_ value: Double) -> String {
        let seconds = Int(max(0,min(value.isFinite ? value : 0, 999999)))
        return String(format:"%02d:%02d",seconds/60,seconds%60)
    }
    func icon(_ name: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: name).font(.system(size: 17, weight: .medium)).frame(width: 32,height: 32) }
            .buttonStyle(.plain).help(label).accessibilityLabel(label)
    }
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                ZStack { RoundedRectangle(cornerRadius: 12).fill(LinearGradient(colors:[.cyan,accent],startPoint:.topLeading,endPoint:.bottomTrailing)); Image(systemName:"play.fill").font(.title3).foregroundStyle(.white) }.frame(width: 38,height: 38)
                VStack(alignment:.leading,spacing:3) { Text("Open Media Player").font(.system(size:17,weight:.semibold)); Text("MACOS PREVIEW  ·  0.1").font(.system(size:9,weight:.semibold)).tracking(1.8).foregroundStyle(.secondary) }
                Spacer()
                Button { state.openFiles() } label: { Label("Open media",systemImage:"plus").padding(.horizontal,5) }.controlSize(.large)
                icon("sidebar.left","Toggle library"){ sidebar.toggle() }
            }.padding(16).background(panel)
            Divider()
            HStack(spacing: 0) {
                if sidebar {
                    VStack(alignment:.leading,spacing:10) {
                        Text("LIBRARY").font(.system(size:10,weight:.semibold)).tracking(1.6).foregroundStyle(.secondary).padding(.top,14)
                        Button { recent=false } label: { Label("Now playing",systemImage:"play.rectangle").frame(maxWidth:.infinity,alignment:.leading).padding(10).background(recent ? Color.clear : accent.opacity(0.17),in:RoundedRectangle(cornerRadius:8)) }.buttonStyle(.plain)
                        Button { recent=true } label: { Label("Recently played",systemImage:"clock").frame(maxWidth:.infinity,alignment:.leading).padding(10).background(recent ? accent.opacity(0.17) : Color.clear,in:RoundedRectangle(cornerRadius:8)) }.buttonStyle(.plain)
                        Button { state.openFiles() } label: { Label("Open files",systemImage:"folder").padding(10) }.buttonStyle(.plain)
                        Button { showURL=true } label: { Label("Open URL",systemImage:"globe").padding(10) }.buttonStyle(.plain)
                        Text(recent ? "HISTORY" : "PLAYLIST").font(.system(size:10,weight:.semibold)).tracking(1.6).foregroundStyle(.secondary).padding(.top,14)
                        ScrollView { VStack(alignment:.leading,spacing:5) {
                            ForEach(recent ? state.history : state.items) { item in
                                Button { state.load(item) } label: { HStack { Image(systemName:"film"); Text(item.name).lineLimit(1); Spacer() }.font(.system(size:12)).padding(9).background(state.current == item ? accent.opacity(0.18):Color.clear,in:RoundedRectangle(cornerRadius:7)) }.buttonStyle(.plain).help(item.name)
                            }
                            if (recent ? state.history : state.items).isEmpty { Text("No media yet").font(.caption).foregroundStyle(.secondary).padding(8) }
                        }}
                        Spacer(minLength:0)
                        Text("\(state.items.count) items").font(.caption).foregroundStyle(.secondary)
                    }.padding(15).frame(width:220).background(panel)
                    Divider()
                }
                VStack(spacing:0) {
                    ZStack {
                        dark
                        if state.current != nil { NativeVideo(player:state.player) }
                        else {
                            RadialGradient(colors:[accent.opacity(0.12),dark],center:.center,startRadius:20,endRadius:330)
                            VStack(spacing:16) {
                                ZStack { RoundedRectangle(cornerRadius:24).fill(accent.opacity(0.15)); Image(systemName:"play.fill").font(.system(size:31)).foregroundStyle(accent) }.frame(width:80,height:80)
                                Text("Ready to play.").font(.system(size:30,weight:.semibold))
                                Text("Your media, without the clutter.").foregroundStyle(.secondary)
                                HStack(spacing:10) {
                                    Button("Open media"){state.openFiles()}.buttonStyle(.borderedProminent).tint(accent)
                                    Button("Open URL"){showURL=true}.buttonStyle(.bordered)
                                }.controlSize(.large)
                            }
                        }
                    }.frame(minHeight:320).onDrop(of:[UTType.fileURL],isTargeted:nil) { providers in
                        for provider in providers { _ = provider.loadObject(ofClass: URL.self) { value,_ in if let value { DispatchQueue.main.async { state.add([value]) } } } }
                        return !providers.isEmpty
                    }
                    VStack(spacing:12) {
                        HStack { Text(time(state.elapsed)).monospacedDigit(); Slider(value:Binding(get:{min(state.elapsed,max(1,state.duration))},set:{state.seek($0)}),in:0...max(1,state.duration)).tint(accent).disabled(state.duration<=0); Text(time(state.duration)).monospacedDigit() }.font(.caption).foregroundStyle(.secondary)
                        HStack(spacing:12) {
                            icon("backward.end.fill","Previous",action:state.previous)
                            Button(action:state.toggle){ Image(systemName:state.playing ? "pause.fill":"play.fill").font(.system(size:21,weight:.semibold)).foregroundStyle(.black).frame(width:48,height:48).background(accent,in:Circle()) }.buttonStyle(.plain).help("Play / Pause")
                            icon("forward.end.fill","Next",action:state.next)
                            icon("stop.fill","Stop",action:state.stop)
                            Spacer()
                            Picker("Speed",selection:$state.speed){ForEach([Float(0.5),0.75,1,1.25,1.5,2],id:\.self){Text(String(format:"%g×",$0)).tag($0)}}.labelsHidden().frame(width:72)
                            icon(state.volume==0 ? "speaker.slash":"speaker.wave.2","Mute"){state.volume=state.volume==0 ? 0.8:0}
                            Slider(value:$state.volume,in:0...1).frame(width:85).tint(accent)
                            icon("arrow.up.left.and.arrow.down.right","Fullscreen"){NSApp.keyWindow?.toggleFullScreen(nil)}
                        }
                    }.padding(16).background(panel)
                }
            }
            Divider()
            HStack(spacing:8){Circle().fill(Color.green.opacity(0.8)).frame(width:6,height:6); Text(state.status).lineLimit(1); Spacer(); Text(state.current?.name ?? "AVFoundation · native preview").lineLimit(1) }.font(.caption).foregroundStyle(.secondary).padding(.horizontal,15).padding(.vertical,9).background(panel)
        }
        .background(dark).preferredColorScheme(.dark).frame(minWidth:820,minHeight:540)
        .sheet(isPresented:$showURL) { VStack(alignment:.leading,spacing:14) { Text("Open network stream").font(.headline); TextField("https://…",text:$url).textFieldStyle(.roundedBorder); HStack{Spacer();Button("Cancel"){showURL=false};Button("Play"){state.addURL(url);showURL=false}.buttonStyle(.borderedProminent)} }.padding(24).frame(width:440) }
    }
}
@main struct OpenMediaPlayerApp: App {
    @StateObject private var player = PlayerState()
    var body: some Scene {
        WindowGroup("Open Media Player · Preview") { PlayerView(state:player) }
            .defaultSize(width:1060,height:680)
            .commands { CommandGroup(after:.newItem) { Button("Open Media…"){player.openFiles()}.keyboardShortcut("o"); Button("Play / Pause"){player.toggle()}.keyboardShortcut(.space,modifiers:[]) } }
    }
}
