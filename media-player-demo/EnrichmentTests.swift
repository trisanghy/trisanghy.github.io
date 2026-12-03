import Foundation
@main struct EnrichmentTests {
 static func main() {
    let lines=EnrichmentTools.lrc("[offset:500]\n[00:01.50][00:03.00]Test\n[00:02.00]Second")
    precondition(lines.count==3 && lines[0].seconds==2 && lines[2].seconds==3.5)
    precondition(EnrichmentTools.activeLine(lines,1)==nil)
    precondition(EnrichmentTools.activeLine(lines,2.5)==1)
    precondition(EnrichmentTools.activeLine(lines,8)==2)
    let title=EnrichmentTools.titleYear(URL(fileURLWithPath:"/tmp/Example.Movie.2022.1080p.mkv"))
    precondition(title.0=="Example Movie" && title.1=="2022")
    print("Enrichment: 5 regression checks passed")
 }
}
