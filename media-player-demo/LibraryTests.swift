import Foundation
@main struct LibraryTests {
 static func main() throws {
    let root=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true)
    defer{try? FileManager.default.removeItem(at:root)}
    for name in ["a.mkv","b.mp3","c.jpg","channels.m3u","ignore.txt"]{try Data().write(to:root.appendingPathComponent(name))}
    let scanned=LibraryTools.scan([root,root])
    precondition(scanned.count==4)
    precondition(Set(scanned.map{$0.kind.rawValue})==Set(["video","music","photos","playlists"]))
    let text="#EXTM3U\n#EXTINF:-1 group-title=\"News\",VTV 1\nhttps://example.com/live\n#EXTINF:-1,Duplicate\nhttps://example.com/live\n#EXTINF:0,Local\na.mkv"
    let items=LibraryTools.parse(text,base:root.appendingPathComponent("channels.m3u"))
    precondition(items.count==2 && items[0].name=="VTV 1" && items[0].group=="News")
    precondition(items[1].url.isFileURL)
    let remote=LibraryTools.parse("#EXTM3U\nfile:///etc/passwd\nhttps://example.com/live\nrelative.ts",base:URL(string:"https://example.com/list.m3u")!)
    precondition(remote.count==2 && remote.allSatisfy{!$0.url.isFileURL})
    precondition(LibraryTools.isHLS("#EXTM3U\n#EXT-X-TARGETDURATION:6"))
    precondition(!LibraryTools.isHLS(text))
    precondition(LibraryTools.scan([root],limit:1).count==1)
    precondition(LibraryTools.matches("Điện ảnh Việt Nam","dien anh viet"))
    precondition(LibraryTools.resumable(15,60) && !LibraryTools.resumable(58,60))
    let music=MediaEntry(url:root.appendingPathComponent("b.mp3"))
    let music2=MediaEntry(url:root.appendingPathComponent("another.mp3"))
    precondition(LibraryTools.nextEntry([music,music2],current:music,repeatMode:.off,automatic:true)==music2)
    precondition(LibraryTools.nextEntry([music,music2],current:music2,repeatMode:.off,automatic:true)==nil)
    precondition(LibraryTools.nextEntry([music,music2],current:music2,repeatMode:.all,automatic:true)==music)
    precondition(LibraryTools.nextEntry([music,music2],current:music,repeatMode:.one,automatic:true)==music)
    precondition(LibraryTools.nextEntry([music,music2],current:music,repeatMode:.one,automatic:false)==music2)
    precondition(LibraryTools.nextEntry(scanned,current:music,repeatMode:.off,automatic:true)==nil)
    precondition(LibraryTools.nearEnd(59.6,60) && !LibraryTools.nearEnd(30,60) && !LibraryTools.nearEnd(0,0))
    let mixed=scanned+[music2,music2]
    precondition(LibraryTools.shuffleCandidates(mixed,current:music).map{$0.id} == [music2.id])
    precondition(LibraryTools.shuffleCandidates(scanned,current:music).isEmpty)
    let blocked=root.appendingPathComponent("excluded",isDirectory:true)
    let nested=blocked.appendingPathComponent("deep",isDirectory:true)
    let sibling=root.appendingPathComponent("excluded-other",isDirectory:true)
    for dir in [nested,sibling]{try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true);try Data().write(to:dir.appendingPathComponent("song.mp3"))}
    precondition(LibraryTools.scan([root]).count==6)
    let filtered=LibraryTools.scan([root,nested],excluding:[blocked.standardizedFileURL.path])
    precondition(filtered.count==5 && !filtered.contains{$0.url.path.hasPrefix(blocked.path+"/")})
    precondition(filtered.contains{$0.url.path.hasPrefix(sibling.path+"/")})
    precondition(LibraryTools.scan([root],excluding:[root.standardizedFileURL.path]).isEmpty)
    for ext in ["flac","alac","wav","aiff","ape","wv","tta","tak","aifc","caf","w64","dsf","dff","thd","oga"] {
        precondition(MediaKind.classify(root.appendingPathComponent("lossless."+ext)) == .music)
    }
    let hls=root.appendingPathComponent("live.m3u8")
    let list=root.appendingPathComponent("channels.m3u8")
    let manifest="#EXTM3U\n#EXT-X-TARGETDURATION:6\n#EXTINF:6,\nsegment.ts"
    try Data(manifest.utf8).write(to:hls)
    try Data("#EXTM3U\n#EXTINF:-1,Channel\nhttps://example.com/live.m3u8".utf8).write(to:list)
    let classified=LibraryTools.scan([root])
    precondition(classified.first{$0.url==hls}?.kind == .streams)
    precondition(classified.first{$0.url==list}?.kind == .playlists)
    precondition(LibraryTools.parse(manifest,base:hls).isEmpty)
    let source=OMPStreamSource(url:list,entries:items)
    let decodedSource=try JSONDecoder().decode(OMPStreamSource.self,from:JSONEncoder().encode(source))
    precondition(decodedSource.id==source.id && decodedSource.entries==items)
    print("Library: IPTV source persistence regression passed")
    print("Library: HLS/playlist classification regression checks passed")
    print("Library: recursive exclusion regression checks passed")
 }
}
