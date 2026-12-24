import AppKit
import Security

struct WebRelease {
    let app:Program
    let site:URL?
    let version:String
    let link:URL?
    let source:String
    var hash:String?=nil
    var length:Int64=0
    var manual=false
    var notes:URL?=nil
    var origin:URL?=nil
    var newer:Bool {WebSources.compare(version,app.version) == .orderedDescending}
    var downloadable:Bool {link != nil && plain(version)}
    var installable:Bool {!app.system && downloadable && newer && !manual && link?.pathExtension.lowercased() != "pkg"}
    var row:Managed {
        let group=installable ? "官网更新":newer && downloadable ? "需手动安装":downloadable ? "其他可下载版本":"仅官网入口"
        let description=version.isEmpty ? app.version+" · 手动检查":newer ? app.version+" → "+version:app.version+" · 官网 "+version
        return Managed(type:.web,key:app.id,name:app.name,group:group,detail:description,url:app.url,web:self)
    }
}

enum WebSources {
    static let cpu:String = {
        var arm:Int32=0,sz=MemoryLayout<Int32>.size
        sysctlbyname("hw.optional.arm64",&arm,&sz,nil,0)
        return arm==1 ? "arm64":"x86_64"
    }()
    static let system=ProcessInfo.processInfo.operatingSystemVersion
    static var os:String {"\(system.majorVersion).\(system.minorVersion).\(system.patchVersion)"}
    static func url(_ string:String?)->URL? {
        guard let s=string,let u=URL(string:s),u.scheme?.lowercased()=="https",let h=u.host?.lowercased(),h.contains("."),h.last?.isLetter==true,!h.hasSuffix(".local"),!h.hasSuffix(".localhost"),!h.hasSuffix(".internal"),u.user==nil,u.password==nil,u.port==nil || u.port==443 else{return nil}
        return u
    }
    static func compare(_ a:String,_ b:String)->ComparisonResult? {
        func parsed(_ raw:String)->[Int]? {
            let n=raw.components(separatedBy:CharacterSet(charactersIn:"+ ,(")).first ?? ""
            guard !n.isEmpty,n.range(of:"^[0-9]+([._-][0-9]+)*$",options:.regularExpression) != nil else {return nil}
            return n.components(separatedBy:CharacterSet(charactersIn:"._-")).compactMap(Int.init)
        }
        guard let x=parsed(a),let y=parsed(b) else{return nil}
        for i in 0..<max(x.count,y.count) {
            let l=i<x.count ? x[i]:0,r=i<y.count ? y[i]:0
            if l != r {return l>r ? .orderedDescending:.orderedAscending}
        }
        return .orderedSame
    }
    static func compatible(_ u:URL)->Bool {
        let s=u.lastPathComponent.lowercased()
        let reject=cpu=="arm64" ? ["x86_64","x64","amd64","intel"]:["arm64","aarch64","apple-silicon"]
        return !(reject+[".delta","windows","linux","-win32","-win64","beta","nightly","alpha","preview","-rc"]).contains(where:s.contains)
    }
    static func format(_ u:URL)->Bool {["dmg","zip","pkg"].contains(u.pathExtension.lowercased())}
    static func fetch(_ u:URL,bulk:Bool=false)throws->Data {
        guard url(u.absoluteString) != nil else {throw ManagementError("来源地址无效")}
        let data=try runTool("/usr/bin/curl",["-q","--fail","--silent","--show-error","--location","--proto","=https","--proto-redir","=https","--max-redirs","5","--compressed","--connect-timeout","5","--max-time",bulk ? "50":"9","--max-filesize",bulk ? "44000000":"4000000","--user-agent","QingYu-Mac/"+(Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "dev"),"--",u.absoluteString])
        return Data(data.utf8)
    }
    static let cache=library.appendingPathComponent("Caches/local.qingxie.Uninstaller/versions-v1.json")
    static func catalog(force:Bool)throws->Data {
        if !force,let d=(try? cache.resourceValues(forKeys:[.contentModificationDateKey]))?.contentModificationDate,Date().timeIntervalSince(d)<21600,let data=try? Data(contentsOf:cache),data.first==91 {return data}
        let data=try fetch(URL(string:"https://formulae.brew.sh/api/cask.json")!,bulk:true)
        guard data.first==91 else {throw ManagementError("软件目录不可用")}
        try? fm.createDirectory(at:cache.deletingLastPathComponent(),withIntermediateDirectories:true)
        try? data.write(to:cache,options:.atomic)
        return data
    }
    static func casks(_ data:Data,apps:[Program])->[String:WebRelease] {
        guard let records=(try? JSONSerialization.jsonObject(with:data)) as? [[String:Any]] else{return [:]}
        let names=Dictionary(grouping:apps,by:{$0.url.lastPathComponent.lowercased()})
        var result=[String:WebRelease]()
        let osName=[13:"ventura",14:"sonoma",15:"sequoia",26:"tahoe",27:"golden_gate"][system.majorVersion] ?? "golden_gate"
        for var c in records {
            guard let token=c["token"] as? String,!token.contains("@"),c["disabled"] as? Bool != true else {continue}
            if let values=c["variations"] as? [String:[String:Any]],let match=values[(cpu=="arm64" ? "arm64_":"")+osName] {c.merge(match){_,new in new}}
            guard let artifacts=c["artifacts"] as? [[String:Any]],let homepage=url(c["homepage"] as? String) else {continue}
            for obj in artifacts {
                guard let leaf=(obj["target"] as? NSString)?.lastPathComponent,leaf.hasSuffix(".app"),let candidates=names[leaf.lowercased()] else {continue}
                for a in candidates {
                    guard a.key.contains("."),a.key != "com.github.Electron",String(describing:artifacts).lowercased().contains(a.key.lowercased()) else {continue}
                    let minOS=((c["depends_on"] as? [String:Any])?["macos"] as? [String:[String]])?[">="]?.first ?? "0"
                    let v=(c["version"] as? String)?.components(separatedBy:",").first ?? ""
                    let hash=c["sha256"] as? String
                    let manual=artifacts.contains{$0["preflight_steps"] != nil || $0["postflight_steps"] != nil || $0["pkg"] != nil || $0["installer"] != nil}
                    var link=url(c["url"] as? String)
                    if let u=link,(!compatible(u) || (!format(u) && token != "visual-studio-code") || compare(minOS,os) == .orderedDescending || compare(v,v)==nil || !plain(v)) {link=nil}
                    result[a.id]=WebRelease(app:a,site:homepage,version:link==nil ? "":v,link:link,source:"Homebrew Cask · "+token,hash:hash?.count==64 ? hash:nil,manual:manual)
                }
            }
        }
        return result
    }
    static func origin(_ a:Program)->URL? {
        guard let md=MDItemCreateWithURL(nil,a.url as CFURL),let list=MDItemCopyAttribute(md,kMDItemWhereFroms) as? [String] else{return nil}
        return list.reversed().compactMap{url($0)}.first
    }
    static func root(_ u:URL?)->URL? {
        guard let host=u?.host,!["github.com","github.io","amazonaws.com","githubusercontent.com"].contains(where:host.hasSuffix) else{return nil}
        return url("https://"+host+"/")
    }
    static func sparkle(_ data:Data,base:URL,app:Program,site:URL?)->WebRelease? {
        guard !String(decoding:data,as:UTF8.self).localizedCaseInsensitiveContains("<!DOCTYPE"),let doc=try? XMLDocument(data:data,options:.nodeLoadExternalEntitiesNever),let items=try? doc.nodes(forXPath:"//item") else{return nil}
        var best:WebRelease?
        for case let item as XMLElement in items {
            func field(_ key:String)->String? {(item.children ?? []).first{$0.localName==key}?.stringValue?.trimmingCharacters(in:.whitespacesAndNewlines)}
            guard field("channel")==nil || field("channel")=="stable",compare(field("minimumSystemVersion") ?? "0",os) != .orderedDescending,compare(field("maximumSystemVersion") ?? "999",os) != .orderedAscending else {continue}
            for el in item.elements(forName:"enclosure") {
                func attr(_ key:String)->String? {el.attributes?.first{$0.localName==key}?.stringValue}
                guard let raw=attr("url"),let link=url(URL(string:raw,relativeTo:base)?.absoluteString),format(link),compatible(link),attr("deltaFrom")==nil,let version=field("shortVersionString") ?? attr("shortVersionString") ?? field("version") ?? attr("version"),plain(version),compare(version,version) != nil else {continue}
                if let old=best,compare(version,old.version) != .orderedDescending {continue}
                best=WebRelease(app:app,site:site ?? root(base),version:version,link:link,source:"应用内置 Sparkle 源",length:Int64(attr("length") ?? "") ?? 0,notes:url(field("releaseNotesLink")))
            }
        }
        return best
    }
    static func github(_ release:WebRelease)->WebRelease? {
        guard let u=[release.link,release.site].compactMap({$0}).first(where:{$0.host=="github.com" && $0.pathComponents.count>=3}) else{return nil}
        let repo=u.pathComponents[1]+"/"+u.pathComponents[2]
        guard let api=url("https://api.github.com/repos/"+repo+"/releases/latest"),let data=try? fetch(api),let j=(try? JSONSerialization.jsonObject(with:data)) as? [String:Any],let assets=j["assets"] as? [[String:Any]],let tag=j["tag_name"] as? String else{return nil}
        let version=String(tag.drop(while:{!$0.isNumber}))
        guard plain(version),compare(version,version) != nil else{return nil}
        for obj in assets {
            guard let link=url(obj["browser_download_url"] as? String),format(link),compatible(link),link.pathExtension.lowercased() != "zip" || ["mac","darwin","osx"].contains(where:link.lastPathComponent.lowercased().contains) else {continue}
            let digest=obj["digest"] as? String
            return WebRelease(app:release.app,site:release.site,version:version,link:link,source:"GitHub Releases · "+repo,hash:digest?.hasPrefix("sha256:")==true ? String(digest!.dropFirst(7)):nil,length:obj["size"] as? Int64 ?? 0,manual:release.manual,notes:url(j["html_url"] as? String))
        }
        return nil
    }
    static func page(_ data:Data,site:URL,app:Program)->WebRelease? {
        let text=String(decoding:data,as:UTF8.self) as NSString
        let links=try! NSRegularExpression(pattern:#"(?i)href\s*=\s*["']([^"']+\.(?:zip|dmg|pkg)(?:\?[^"']*)?)["']"#)
        var best:WebRelease?
        for match in links.matches(in:text as String,range:NSRange(location:0,length:text.length)){
            let path=text.substring(with:match.range(at:1))
            guard let link=url(URL(string:path,relativeTo:site)?.absoluteString),link.host==site.host,compatible(link),let r=link.lastPathComponent.range(of:#"[0-9]+(?:\.[0-9]+){1,3}"#,options:.regularExpression) else{continue}
            let v=String(link.lastPathComponent[r])
            if let old=best,compare(v,old.version) != .orderedDescending {continue}
            best=WebRelease(app:app,site:site,version:v,link:link,source:"官网页面 · 需核对",manual:true)
        }
        return best
    }
    static func discover(_ apps:[Program],force:Bool,unavailable:()->Void={})throws->[Managed] {
        let targets=apps.filter{!$0.system && !$0.id.contains("/Caskroom/") && !fm.fileExists(atPath:$0.id+"/Contents/_MASReceipt/receipt")}
        let managed=Set(["/opt/homebrew/Caskroom","/usr/local/Caskroom"].flatMap{(try? fm.contentsOfDirectory(atPath:$0)) ?? []})
        let data=try? catalog(force:force)
        let index=data.map{casks($0,apps:targets)} ?? [:]
        if data==nil {unavailable()}
        let queue=OperationQueue();queue.maxConcurrentOperationCount=6
        let lock=NSLock()
        var rows=[Managed]()
        for a in targets {
            if let source=index[a.id]?.source,managed.contains(String(source.dropFirst("Homebrew Cask · ".count))){continue}
            queue.addOperation {
                let info=NSDictionary(contentsOf:a.url.appendingPathComponent("Contents/Info.plist"))
                let origin=origin(a)
                let feed=url(info?["SUFeedURL"] as? String)
                let signed=(try? Package.signature(a.url)) != nil
                let site=index[a.id]?.site ?? url(info?["CFBundleURL"] as? String) ?? root(feed) ?? root(origin)
                var best=index[a.id] ?? WebRelease(app:a,site:site,version:"",link:nil,source:"本机来源线索")
                func consider(_ other:WebRelease?) {
                    guard let r=other else{return}
                    if best.link==nil || compare(r.version,best.version) == .orderedDescending {var next=r;next.manual=next.manual || best.manual;best=next}
                    else if compare(r.version,best.version) == .orderedSame {
                        best.notes=r.notes ?? best.notes
                        if best.link==r.link {best.length=r.length}
                    }
                }
                if signed,let f=feed,let d=try? fetch(f) {consider(sparkle(d,base:f,app:a,site:site))}
                if index[a.id] != nil || signed {consider(github(best))}
                if best.link==nil,let s=site,index[a.id] != nil,let d=try? fetch(s) {consider(page(d,site:s,app:a))}
                if best.site != nil || best.link != nil {
                    best.origin=origin
                    if !signed {best.manual=true}
                    lock.lock();rows.append(best.row);lock.unlock()
                }
            }
        }
        queue.waitUntilAllOperationsAreFinished()
        if data==nil && rows.isEmpty {throw ManagementError("无法获取官网版本目录，请检查网络")}
        return rows
    }
}

extension Managed {
    var versionID:String {id+"|"+(web?.version ?? detail.components(separatedBy:" → ").last ?? detail)}
}
final class WebJob {
    private let ready=DispatchGroup()
    private(set) var limited=false
    private var result:Result<[Managed],Error>?
    init(apps:[Program],force:Bool) {
        ready.enter()
        DispatchQueue.global(qos:.utility).async {
            self.result=Result {try WebSources.discover(apps,force:force){self.limited=true}}
            self.ready.leave()
        }
    }
    func get()throws->[Managed] {ready.wait();return try result!.get()}
}
