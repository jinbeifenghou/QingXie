import AppKit
let root=fm.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
defer{try? fm.removeItem(at:root)}
let old=root.appendingPathComponent("Sample.app"),new=root.appendingPathComponent("replacement")
try fm.createDirectory(at:old.appendingPathComponent("Contents"),withIntermediateDirectories:true)
try fm.createDirectory(at:new,withIntermediateDirectories:true)
let identifier="org.example.Sample"
try PropertyListSerialization.data(fromPropertyList:["CFBundleIdentifier":identifier,"CFBundleShortVersionString":"1.1"],format:.xml,options:0).write(to:old.appendingPathComponent("Contents/Info.plist"))
let a=Program(old)!
let original=a.token,other=identity(new)!
do {
 try Package.exchange(old,new){
    precondition(identity(old)==other)
    throw ManagementError("模拟替换失败")
 }
 fatalError("failed rollback")
} catch {precondition(identity(old)==original && identity(new)==other)}
try Package.exchange(old,new){precondition(identity(old)==other && identity(new)==original)}
try Package.exchange(old,new){}
let feed="""
<rss xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle"><channel>
<item><sparkle:shortVersionString>1.9</sparkle:shortVersionString><enclosure url="https://example.org/Sample.dmg" length="900"/></item>
<item><sparkle:shortVersionString>2.1</sparkle:shortVersionString><sparkle:minimumSystemVersion>900</sparkle:minimumSystemVersion><enclosure url="https://example.org/Sample.dmg"/></item>
<item><enclosure sparkle:shortVersionString="1.10" url="https://example.org/Sample-1.10.zip" length="1000"/></item>
<item><enclosure sparkle:shortVersionString="4.0" url="http://example.org/bad.zip"/></item>
</channel></rss>
"""
let site=URL(string:"https://example.org/")!
let r=WebSources.sparkle(Data(feed.utf8),base:site,app:a,site:site)!
precondition(r.version=="1.10" && r.length==1000 && r.newer && r.installable)
precondition(WebSources.url("http://example.org")==nil && WebSources.url("https://127.0.0.1/")==nil)
precondition(WebSources.compare("2.0","2.0.0") == .orderedSame)
precondition(WebSources.compare("1.9.5","1.10.0") == .orderedAscending)
let page=WebSources.page(Data("<a href='/Sample-2.2.dmg'>test</a>".utf8),site:site,app:a)!
precondition(page.manual && !page.installable && page.downloadable)
try Package.preflight(r)
for (version,ext) in [("1.1","zip"),("1.0","dmg"),("2.0","pkg")] {
 let release=WebRelease(app:a,site:site,version:version,link:site.appendingPathComponent("Sample."+ext),source:"fixture")
 precondition(release.downloadable && !release.row.update)
}
precondition(r.row.update && !page.row.update)
try Package.exchange(old,new){}
do {try Package.preflight(r);fatalError("accepted changed target")} catch {}
try Package.exchange(old,new){}
let path=root.appendingPathComponent("test.zip")
try Data("bad".utf8).write(to:path)
var test=r;test.hash=String(repeating:"0",count:64)
do {try Package.checkFile(path,test);fatalError("accepted invalid hash")}catch{}
do {try Upgrade.apply([r.row],run:{_,_ in fatalError("wrong channel")});fatalError()}catch{}
print("PASS · feed, version, HTTPS, website, hash mismatch, update routing, atomic swap and rollback")
