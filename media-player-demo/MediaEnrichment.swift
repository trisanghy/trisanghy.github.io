import Foundation

struct TimedLyric: Equatable {
    let seconds: Double
    let text: String
}
enum EnrichmentTools {
    static func lrc(_ text:String)->[TimedLyric] {
        let pattern = try! NSRegularExpression(pattern:#"\[(\d{1,3}):(\d{2}(?:\.\d{1,3})?)\]"#)
        var result:[TimedLyric]=[]
        var offset=0.0
        if let match=text.range(of:#"\[offset:[+-]?\d+\]"#,options:.regularExpression) {
            offset=(Double(text[match].dropFirst(8).dropLast()) ?? 0)/1000
        }
        for line in text.components(separatedBy:.newlines) {
            let ns=line as NSString
            let matches=pattern.matches(in:line,range:NSRange(location:0,length:ns.length))
            guard let last=matches.last else{continue}
            let value=ns.substring(from:last.range.location+last.range.length).trimmingCharacters(in:.whitespaces)
            for m in matches {
                if let minutes=Double(ns.substring(with:m.range(at:1))),let seconds=Double(ns.substring(with:m.range(at:2))),seconds<60 {
                    result.append(TimedLyric(seconds:max(0,minutes*60+seconds+offset),text:value))
                }
            }
        }
        return result.sorted{$0.seconds<$1.seconds}
    }
    static func activeLine(_ lines:[TimedLyric],_ time:Double)->Int? {
        var low=0,high=lines.count
        while low<high{let mid=(low+high)/2;if lines[mid].seconds<=time{low=mid+1}else{high=mid}}
        return low>0 ? low-1:nil
    }
    static func cleanTitle(_ url:URL)->String {
        var s=url.deletingPathExtension().lastPathComponent.replacingOccurrences(of:".",with:" ").replacingOccurrences(of:"_",with:" ")
        s=s.replacingOccurrences(of:#"(?i)\b(480p|720p|1080p|2160p|4k|bluray|brrip|web[- ]?dl|webrip|x264|x265|hevc|h264|h265)\b.*$"#,with:"",options:.regularExpression)
        return s.trimmingCharacters(in:.whitespacesAndNewlines)
    }
    static func titleYear(_ url:URL)->(String,String?) {
        let s=cleanTitle(url)
        guard let r=s.range(of:#"\b(19|20)\d{2}\b"#,options:.regularExpression) else{return(s,nil)}
        let title=s[..<r.lowerBound].trimmingCharacters(in:CharacterSet(charactersIn:" ()[]-"))
        return title.isEmpty ? (s,nil):(title,String(s[r]))
    }
    static func sidecars(_ url:URL,extensions:Set<String>)->[URL] {
        guard url.isFileURL else{return[]}
        let stem=url.deletingPathExtension().lastPathComponent.lowercased()
        let candidates=(try? FileManager.default.contentsOfDirectory(at:url.deletingLastPathComponent(),includingPropertiesForKeys:[.isRegularFileKey],options:[.skipsHiddenFiles])) ?? []
        return candidates.filter {
            let name=$0.deletingPathExtension().lastPathComponent.lowercased()
            return extensions.contains($0.pathExtension.lowercased()) && (name==stem || name.hasPrefix(stem+".") || name.hasPrefix(stem+"-"))
        }.sorted{$0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending}
    }
    static func url(_ base:String,_ pairs:[(String,String)])->URL? {
        var parts=URLComponents(string:base)
        parts?.queryItems=pairs.map{URLQueryItem(name:$0.0,value:$0.1)}
        return parts?.url
    }
    static func request(_ url:URL,headers:[String:String]=[:],body:Data?=nil,limit:Int=4*1024*1024) async throws -> Data {
        guard url.scheme=="https" else{throw URLError(.unsupportedURL)}
        var req=URLRequest(url:url,timeoutInterval:20)
        req.setValue("OpenMediaPlayer/0.4 (https://github.com/trisanghy/trisanghy.github.io)",forHTTPHeaderField:"User-Agent")
        headers.forEach{req.setValue($0.value,forHTTPHeaderField:$0.key)}
        if let body{req.httpMethod="POST";req.httpBody=body}
        let (bytes,response)=try await URLSession.shared.bytes(for:req)
        guard let http=response as? HTTPURLResponse,(200...299).contains(http.statusCode),response.url?.scheme=="https" else{throw URLError(.badServerResponse)}
        var data=Data()
        for try await byte in bytes {
            try Task.checkCancellation()
            guard data.count<limit else{throw CocoaError(.fileReadTooLarge)}
            data.append(byte)
        }
        return data
    }
    static func json(_ url:URL,headers:[String:String]=[:],body:Data?=nil) async throws -> [String:Any] {
        let data=try await request(url,headers:headers,body:body)
        guard let obj=try JSONSerialization.jsonObject(with:data) as? [String:Any] else{throw URLError(.cannotParseResponse)}
        return obj
    }
}
struct SubtitleChoice: Identifiable {
    let id: Int
    let name: String
    let language: String
    let release: String
    let downloads: Int
    let hearingImpaired: Bool
}
