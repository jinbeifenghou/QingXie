import AppKit
import Security

let fm = FileManager.default
let home = fm.homeDirectoryForCurrentUser
let library = home.appendingPathComponent("Library")
func bytes(_ n:Int64) -> String { ByteCountFormatter.string(fromByteCount:n,countStyle:.file) }
func short(_ url:URL) -> String { (url.path as NSString).abbreviatingWithTildeInPath }
func plain(_ s:String) -> Bool {
    !s.isEmpty && !s.hasPrefix(".") && !s.contains("/") && !s.contains(":") && !s.contains("\0") && !s.contains("\n")
}
func identity(_ url:URL) -> String? {
    guard let a = try? fm.attributesOfItem(atPath:url.path), a[.type] as? FileAttributeType != .typeSymbolicLink,
          let d = a[.systemNumber], let i = a[.systemFileNumber] else {return nil}
    return "\(d)-\(i)"
}
func inTrash(_ u:URL) -> Bool {
    let p = u.standardizedFileURL.path
    return p.hasPrefix(home.path + "/.Trash/") || (p.hasPrefix("/Volumes/") && p.contains("/.Trashes/\(getuid())/"))
}
struct Program:Identifiable {
    let url:URL, name:String, key:String, version:String, token:String
    let ref:NSURL?
    var id:String { url.path }
    var stem:String {url.deletingPathExtension().lastPathComponent}
    var system:Bool {id.hasPrefix("/System/") || key.hasPrefix("com.apple.") || key == Bundle.main.bundleIdentifier}
    var moved:URL? {ref?.filePathURL}
    init?(_ u:URL) {
        guard let t = identity(u), let info = NSDictionary(contentsOf:u.appendingPathComponent("Contents/Info.plist")),
              let k = info["CFBundleIdentifier"] as? String, plain(k) else {return nil}
        url=u; token=t; key=k
        name=fm.displayName(atPath:u.path).replacingOccurrences(of:".app",with:"")
        version=info["CFBundleShortVersionString"] as? String ?? "—"
        ref=(u as NSURL).fileReferenceURL() as NSURL?
    }
}
func installed() -> [Program] {
    var result=[Program]()
    func visit(_ dir:URL, _ depth:Int) {
        guard let urls=try? fm.contentsOfDirectory(at:dir,includingPropertiesForKeys:[.isDirectoryKey,.isSymbolicLinkKey,.isPackageKey],options:.skipsHiddenFiles) else {return}
        for u in urls {
            guard let v=try? u.resourceValues(forKeys:[.isDirectoryKey,.isSymbolicLinkKey,.isPackageKey]),v.isDirectory==true,v.isSymbolicLink != true else {continue}
            if u.pathExtension.lowercased()=="app" {
                if let a=Program(u) {result.append(a)}
            } else if depth>0 && v.isPackage != true {visit(u,depth-1)}
        }
    }
    for root in [URL(fileURLWithPath:"/Applications"),home.appendingPathComponent("Applications"),URL(fileURLWithPath:"/System/Applications")] {visit(root,3)}
    return result.sorted{$0.name.localizedStandardCompare($1.name) == .orderedAscending}
}
enum Kind:Int,CaseIterable {
    case app, cache, log, state, prefs, support, container, service, shared
    var title:String {["应用程序","缓存","诊断日志","窗口状态","偏好设置","应用数据","沙盒容器","后台服务","共享或同名数据"][rawValue]}
    var icon:String {["app.fill","externaldrive.fill","doc.text.fill","macwindow","slider.horizontal.3","folder.fill","shippingbox.fill","gearshape.fill","person.2.fill"][rawValue]}
    var low:Bool {self == .cache || self == .log}
    var note:String {["移除后将无法打开此应用","通常可重建，首次加载可能变慢或需重新下载","不影响日常使用，清理后无法回查旧日志","可能丢失未恢复的窗口和文稿","将重置个性化设置，可能需要重新登录","可能包含账户、项目、下载和本地数据库","包含应用的私有文件和设置，可能丢失未同步内容","移除不等于停止服务，优先使用厂商卸载程序","可能被其他应用使用，仅供查看"][rawValue]}
}
struct Entry:Identifiable {
    let url:URL, kind:Kind, note:String, token:String
    var id:String {url.path}
    var locked:Bool {kind == .shared || kind == .service}
    func overlaps(_ other:String)->Bool {other.hasPrefix(id+"/") || id.hasPrefix(other+"/")}
}
func groups(_ url:URL)->[String] {
    var code:SecStaticCode?, info:CFDictionary?
    guard SecStaticCodeCreateWithPath(url as CFURL,[],&code)==0,let c=code,
          SecCodeCopySigningInformation(c,SecCSFlags(rawValue:kSecCSSigningInformation),&info)==0,
          let e=(info as? [String:Any])?[kSecCodeInfoEntitlementsDict as String] as? [String:Any] else {return []}
    return e["com.apple.security.application-groups"] as? [String] ?? []
}
func scan(_ a:Program, peers:[Program], root:URL=library, trashed:Bool=false)->[Entry] {
    var entries=[Entry](), seen=Set<String>()
    let k=a.key
    let others=peers.filter{$0.token != a.token}
    let duplicate=others.contains{$0.key==k}
    func add(_ rel:String,_ kind:Kind,_ note:String?=nil, ambiguous:Bool=false) {
        let u=root.appendingPathComponent(rel)
        guard u.standardizedFileURL.path==u.path, u.resolvingSymlinksInPath().path==u.path,
              let t=identity(u),seen.insert(u.path).inserted else {return}
        let untrusted = !k.contains(".") || k.hasPrefix("com.apple.") || k.rangeOfCharacter(from: .controlCharacters) != nil
        let type:Kind = ambiguous || duplicate || untrusted ? .shared : kind
        entries.append(Entry(url:u,kind:type,note:type == .shared ? type.note : note ?? type.note,token:t))
    }
    if !trashed {entries.append(Entry(url:a.url,kind:.app,note:Kind.app.note,token:a.token))}
    guard !a.system else {return entries}
    var detail:String?=nil
    var profiles=[String]()
    switch k {
    case "com.google.Chrome": profiles=["Google/Chrome"]; detail="含书签、历史记录、扩展和本地浏览器资料"
    case "org.mozilla.firefox": profiles=["Firefox"]; detail="含 Firefox 配置、书签与保存的密码"
    case "com.microsoft.edgemac": profiles=["Microsoft Edge"]; detail="含浏览器配置和未同步的收藏夹"
    case "com.microsoft.VSCode": profiles=["Code"]; detail="含编辑器设置、代码片段和未保存的备份"
    case "com.tencent.xinWeChat","com.tencent.WeWork","com.tencent.qq","com.tencent.qq2": detail="可能包含聊天记录、图片和接收的文件，先备份再移除"
    case "com.spotify.client": detail="可能包含离线音乐和账户数据"
    case "com.openai.chat","com.anthropic.claudefordesktop": detail="可能包含会话、登录状态及本地工具配置"
    case "com.tinyspeck.slackmacgap": detail="含工作区登录信息和本地草稿"
    default:break
    }
    let cacheNote=k=="com.google.Chrome" ? "网页资源可重新下载，书签保存在浏览器资料中" : k=="com.microsoft.VSCode" ? "可重建的编辑器缓存，首次启动可能变慢" : k=="com.spotify.client" ? "可能需要重新下载音频，离线使用前请确认" : nil
    if k=="com.microsoft.VSCode" || k=="com.tinyspeck.slackmacgap" || k=="com.anthropic.claudefordesktop" {
        let base = k=="com.microsoft.VSCode" ? "Code" : (k=="com.tinyspeck.slackmacgap" ? "Slack" : "Claude")
        if !profiles.contains(base) {profiles.append(base)}
        for sub in ["Cache","Code Cache","GPUCache","DawnCache","CachedData"] {
            add("Application Support/"+base+"/"+sub,.cache,"可自动重建，首次启动可能变慢。保留设置和本地资料")
        }
        add("Application Support/"+base+"/logs",.log)
    }
    for name in [k]+profiles {
        add("Caches/"+name,.cache,cacheNote)
        add("Application Support/"+name,.support,detail)
        add("Logs/"+name,.log)
    }
    for name in [a.stem,a.name] where plain(name) && name != k && !profiles.contains(name) {
        let risky=others.contains{[$0.stem,$0.name,$0.key].contains(where:{$0.caseInsensitiveCompare(name) == .orderedSame})} || ["apple","microsoft","google","adobe","zoom","steam","docker","shared","common","cloudstorage","mobileSync","com.apple"].contains(where:{$0.lowercased()==name.lowercased()}) || name.count<3
        for (folder,kind) in [("Caches",Kind.cache),("Logs",.log),("Application Support",.support)] {
            add(folder+"/"+name,kind,"仅按名称匹配，请核对归属。"+(kind == .support ? detail ?? kind.note : kind.note),ambiguous:risky)
        }
    }
    for (path,type) in [("Preferences/"+k+".plist",Kind.prefs),("Saved Application State/"+k+".savedState",.state),("HTTPStorages/"+k,.support),("HTTPStorages/"+k+".binarycookies",.support),("Cookies/"+k+".binarycookies",.support),("WebKit/"+k,.support),("Application Scripts/"+k,.support),("LaunchAgents/"+k+".plist",.service)] {add(path,type)}
    let box="Containers/"+k
    add(box,.container,detail)
    for (sub,type) in [("Caches",Kind.cache),("Logs",.log),("Application Support",.support),("Preferences/"+k+".plist",.prefs)] {add(box+"/Data/Library/"+sub,type,type == .support ? detail : nil)}
    for g in groups(trashed ? a.moved ?? a.url : a.url) where plain(g) {add("Group Containers/"+g,.shared)}
    if root==library {
        for path in ["LaunchDaemons/"+k+".plist","LaunchAgents/"+k+".plist","PrivilegedHelperTools/"+k,"Application Support/"+k] {
            let u=URL(fileURLWithPath:"/Library/"+path)
            if let t=identity(u){entries.append(Entry(url:u,kind:.service,note:"所有用户共用，仅供查看。"+Kind.service.note,token:t))}
        }
    }
    return entries.sorted{$0.kind.rawValue<$1.kind.rawValue}
}
func measure(_ url:URL, cancelled:()->Bool)->Int64? {
    let keys:Set<URLResourceKey>=[.isDirectoryKey,.isSymbolicLinkKey,.totalFileAllocatedSizeKey,.fileSizeKey]
    guard let v=try? url.resourceValues(forKeys:keys) else {return nil}
    if v.isDirectory != true {return Int64(v.totalFileAllocatedSize ?? v.fileSize ?? 0)}
    var size:Int64=0, failed=false
    guard let it=fm.enumerator(at:url,includingPropertiesForKeys:Array(keys),options:[],errorHandler:{_,_ in failed=true;return true}) else {return nil}
    for case let file as URL in it {
        if cancelled(){return nil}
        autoreleasepool {
            guard let f=try? file.resourceValues(forKeys:keys) else {failed=true;return}
            if f.isDirectory != true {size += Int64(f.totalFileAllocatedSize ?? f.fileSize ?? 0)}
        }
    }
    return failed ? nil : size
}
