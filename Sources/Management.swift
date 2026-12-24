import AppKit
import CoreServices

struct ManagementError:LocalizedError {
    let errorDescription:String?
    init(_ s:String){errorDescription=s}
}
typealias Command = (String,[String]) throws -> String
func runTool(_ path:String,_ arguments:[String])throws->String {
    let p=Process(),out=Pipe(),err=Pipe()
    p.executableURL=URL(fileURLWithPath:path);p.arguments=arguments
    var env=ProcessInfo.processInfo.environment
    env["PATH"]="/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
    env["NO_COLOR"]="1";env["HOMEBREW_NO_INSTALL_CLEANUP"]="1"
    p.environment=env;p.standardInput=FileHandle.nullDevice;p.standardOutput=out;p.standardError=err
    try p.run()
    let limit=DispatchWorkItem{if p.isRunning {p.terminate()}}
    let installing=arguments.contains("upgrade") || path=="/usr/bin/osascript"
    if !installing {DispatchQueue.global().asyncAfter(deadline:.now()+150,execute:limit)}
    let readError=DispatchSemaphore(value:0)
    let errorData=NSMutableData()
    DispatchQueue.global().async {
        errorData.append(err.fileHandleForReading.readDataToEndOfFile());readError.signal()
    }
    let result=String(decoding:out.fileHandleForReading.readDataToEndOfFile(),as:UTF8.self)
    p.waitUntilExit();limit.cancel();readError.wait()
    if p.terminationStatus != 0 {
        let reason=String(decoding:errorData as Data,as:UTF8.self)
        throw ManagementError(String((reason.isEmpty ? result:reason).suffix(360)).trimmingCharacters(in:.whitespacesAndNewlines).nonempty ?? "命令未完成，请检查授权或网络。")
    }
    return result
}
extension String {var nonempty:String? {isEmpty ? nil:self}}
func executable(_ name:String)->String? {
    ["/opt/homebrew/bin/","/usr/local/bin/"].map{$0+name}.first{fm.isExecutableFile(atPath:$0)}
}
enum ItemType:String {case web="官网",store="Mac App Store",brew="Homebrew",login="登录时打开",agent="后台启动代理",plugin="应用扩展",external="独立插件"}
struct Managed:Identifiable {
    let type:ItemType,key:String,name:String,group:String,detail:String
    var url:URL?=nil
    var enabled:Bool?=nil
    var owner:URL?=nil
    var web:WebRelease?=nil
    var id:String {type.rawValue+":"+key}
    var update:Bool {type == .store || type == .brew || web?.installable==true}
}
enum Upgrade {
    static func store(_ text:String,apps:[Program])->[Managed] {
        let regex=try! NSRegularExpression(pattern:#"^\s*([0-9]+)\s+(.+?)\s+\((.+?)\s*->\s*(.+?)\)\s*$"#)
        return text.components(separatedBy:.newlines).compactMap{line in
            let s=line as NSString
            guard let match=regex.firstMatch(in:line,range:NSRange(location:0,length:s.length)) else{return nil}
            func val(_ i:Int)->String{s.substring(with:match.range(at:i))}
            let url=apps.first{$0.name==val(2) || $0.stem==val(2)}?.url
            return Managed(type:.store,key:val(1),name:val(2),group:"Mac App Store",detail:val(3)+" → "+val(4),url:url)
        }
    }
    static func brew(_ text:String)throws->[Managed] {
        guard let json=try JSONSerialization.jsonObject(with:Data(text.utf8)) as? [String:Any],let rows=json["casks"] as? [[String:Any]] else {throw ManagementError("无法解析 Homebrew 更新清单")}
        return rows.compactMap{row in
            guard let name=row["name"] as? String,let now=(row["installed_versions"] as? [String])?.first,let next=row["current_version"] as? String,now != next,next != "latest",row["pinned"] as? Bool != true,valid(name) else{return nil}
            return Managed(type:.brew,key:name,name:name,group:"Homebrew",detail:now+" → "+next)
        }
    }
    static func valid(_ name:String)->Bool {name.range(of:"^[a-z0-9][a-z0-9+@._-]*$",options:.regularExpression) != nil && !name.contains("\n")}
    static func check(_ kind:ItemType,apps:[Program],run:Command=runTool)throws->[Managed] {
        if kind == .store {
            guard let path=executable("mas") else {throw ManagementError("缺少 mas，请安装 Homebrew 的 mas 工具")}
            let s=try run(path,["outdated"])
            let r=store(s,apps:apps)
            if r.isEmpty && s.contains("->") {throw ManagementError("无法识别 mas 的版本输出")}
            return r
        }
        guard let path=executable("brew") else {throw ManagementError("未安装 Homebrew")}
        return try brew(run(path,["outdated","--cask","--greedy","--json=v2"]))
    }
    static func apply(_ rows:[Managed],run:Command=runTool)throws {
        guard let kind=rows.first?.type,rows.allSatisfy({$0.type==kind && $0.update}) else {throw ManagementError("未选择更新")}
        let ids=rows.map(\.key)
        if kind == .store,let path=executable("mas"),ids.allSatisfy({(UInt64($0) ?? 0)>0 && $0.utf8.allSatisfy{(48...57).contains($0)}}) {
            let cmd=path+" update "+ids.joined(separator:" ")
            _=try run("/usr/bin/osascript",["-e","do shell script \""+cmd+"\" with administrator privileges"])
        } else if kind == .brew,let path=executable("brew"),ids.allSatisfy(valid) {
            _=try run(path,["upgrade","--cask","--greedy"]+ids)
        } else {throw ManagementError("更新来源不可用或标识无效")}
    }
}

enum Startup {
    static var domain:String {"gui/\(getuid())"}
    static let saved="login.disabled.paths"
    static func loginList()throws->LSSharedFileList {
        guard let l=LSSharedFileListCreate(nil,kLSSharedFileListSessionLoginItems.takeUnretainedValue(),nil)?.takeRetainedValue() else {throw ManagementError("不能读取登录项")}
        return l
    }
    static func items(_ l:LSSharedFileList)throws->[(URL,LSSharedFileListItem)] {
        guard let all=LSSharedFileListCopySnapshot(l,nil)?.takeRetainedValue() as? [LSSharedFileListItem] else {throw ManagementError("无法读取登录项快照")}
        return all.compactMap{it in
            guard let u=LSSharedFileListItemCopyResolvedURL(it,3,nil)?.takeRetainedValue() as URL?,u.isFileURL else {return nil}
            return (u,it)
        }
    }
    static func login(_ u:URL,_ on:Bool)->Managed {
        Managed(type:.login,key:u.path,name:u.deletingPathExtension().lastPathComponent,group:"登录时打开",detail:short(u),url:u,enabled:on)
    }
    static func setLogin(_ u:URL,_ on:Bool)throws {
        let l=try loginList(),all=try items(l)
        var savedURLs=Set(UserDefaults.standard.stringArray(forKey:saved) ?? [])
        if on {
            guard fm.fileExists(atPath:u.path) else {throw ManagementError("原文件已不存在")}
            if !all.contains(where:{$0.0.path==u.path}) {
                guard let _=LSSharedFileListInsertItemURL(l,kLSSharedFileListItemLast.takeUnretainedValue(),nil,nil,u as CFURL,nil,nil) else {throw ManagementError("系统拒绝添加登录项")}
            }
        } else {
            for (url,item) in all where url.path==u.path {
                guard LSSharedFileListItemRemove(l,item)==0 else {throw ManagementError("系统拒绝移除登录项")}
            }
        }
        guard try items(l).contains(where:{$0.0.path==u.path})==on else {throw ManagementError("登录状态未改变，请在系统设置中核对")}
        if on {savedURLs.remove(u.path)} else {savedURLs.insert(u.path)}
        UserDefaults.standard.set(Array(savedURLs),forKey:saved)
    }
    static func agents(run:Command=runTool)throws->[Managed] {
        let data=try run("/bin/launchctl",["print-disabled",domain])
        let loaded=try run("/bin/launchctl",["list"])
        let labels=Set(loaded.split(separator:"\n").compactMap{$0.split(separator:"\t").last.map(String.init)})
        var result=[Managed]()
        for dir in [library.appendingPathComponent("LaunchAgents"),URL(fileURLWithPath:"/Library/LaunchAgents")] {
            for u in (try? fm.contentsOfDirectory(at:dir,includingPropertiesForKeys:nil)) ?? [] where u.pathExtension=="plist" && identity(u) != nil {
                guard let d=NSDictionary(contentsOf:u),let label=d["Label"] as? String,!label.hasPrefix("com.apple."),plain(label),!result.contains(where:{$0.key==label}) else {continue}
                let explicit=data.contains("\""+label+"\" => enabled")
                let blocked=data.contains("\""+label+"\" => disabled")
                let on = !blocked && (explicit || labels.contains(label) || d["Disabled"] as? Bool != true)
                let command=(d["Program"] as? String) ?? (d["ProgramArguments"] as? [String])?.first ?? label
                let name=command.contains(".app/") ? (command.components(separatedBy:".app/")[0] as NSString).lastPathComponent : label
                result.append(Managed(type:.agent,key:label,name:name,group:"后台启动代理",detail:label,url:u,enabled:on))
            }
        }
        return result
    }
    static func setAgent(_ row:Managed,_ on:Bool,run:Command=runTool)throws {
        guard row.type == .agent,try agents(run:run).contains(where:{$0.key==row.key && $0.url==row.url}) else{throw ManagementError("启动项已变化，请刷新")}
        _=try run("/bin/launchctl",[on ? "enable":"disable",domain+"/"+row.key])
        guard try agents(run:run).first(where:{$0.key==row.key})?.enabled==on else {throw ManagementError("未能验证启动状态")}
    }
}

enum Plugins {
    static func classify(_ point:String,_ ext:String)->String {
        let p=point.lowercased()
        if p.contains("widget") || p.contains("today") {return "小组件"}
        if p.contains("safari") {return "Safari 浏览器扩展"}
        if p.contains("finder") {return "访达扩展"}
        if p.contains("quicklook") || ext=="qlgenerator" {return "快速查看"}
        if p.contains("share") {return "共享扩展"}
        if p.contains("notification") {return "通知扩展"}
        if ext=="systemextension"{return "系统扩展"}
        if ext=="component" || ext.hasPrefix("vst"){return "音频插件"}
        if ext=="saver"{return "屏幕保护程序"}
        return "其他插件与扩展"
    }
    static func scan(_ apps:[Program],run:Command=runTool)->[Managed] {
        let registered=(try? run("/usr/bin/pluginkit",["-m","-A","-D","-v"])) ?? ""
        var states=[String:String]()
        for line in registered.components(separatedBy:.newlines) {
            let fields=line.components(separatedBy:"\t")
            if fields.count>=4,let path=fields.last {states[path]=String(line.prefix(1))}
        }
        var result=[Managed]()
        func read(_ u:URL,_ app:Program?) {
            let ext=u.pathExtension.lowercased()
            guard !ext.isEmpty,!u.lastPathComponent.hasPrefix("."),identity(u) != nil else{return}
            let info=NSDictionary(contentsOf:u.appendingPathComponent("Contents/Info.plist"))
            let key=info?["CFBundleIdentifier"] as? String ?? ""
            let point=(info?["NSExtension"] as? NSDictionary)?["NSExtensionPointIdentifier"] as? String ?? (info?["EXAppExtensionAttributes"] as? NSDictionary)?["EXExtensionPointIdentifier"] as? String ?? ""
            let title=info?["CFBundleDisplayName"] as? String ?? u.deletingPathExtension().lastPathComponent
            let state=states[u.path]
            let switchable=state != nil && ext=="appex" && !key.isEmpty && !key.hasPrefix("com.apple.") && !point.contains("safari") && !point.contains("networkextension")
            result.append(Managed(type:app==nil ? .external:.plugin,key:u.path,name:title,group:classify(point,ext),detail:app?.name ?? "独立安装",url:u,enabled:switchable ? state != "-":nil,owner:app?.url))
        }
        for a in apps where !a.system {
            for folder in ["Contents/PlugIns","Contents/Extensions","Contents/Library/SystemExtensions","Contents/Library/QuickLook","Contents/Library/Spotlight"] {
                for u in (try? fm.contentsOfDirectory(at:a.url.appendingPathComponent(folder),includingPropertiesForKeys:nil)) ?? [] {read(u,a)}
            }
        }
        for base in [library,URL(fileURLWithPath:"/Library")] {
            for folder in ["Audio/Plug-Ins/Components","Audio/Plug-Ins/VST","Audio/Plug-Ins/VST3","Screen Savers","QuickLook","Internet Plug-Ins","Spotlight","PreferencePanes","Widgets"] {
                for u in (try? fm.contentsOfDirectory(at:base.appendingPathComponent(folder),includingPropertiesForKeys:nil)) ?? [] {read(u,nil)}
            }
        }
        return result
    }
    static func set(_ row:Managed,_ on:Bool,run:Command=runTool)throws {
        guard let u=row.url,row.enabled != nil,u.pathExtension=="appex",let key=NSDictionary(contentsOf:u.appendingPathComponent("Contents/Info.plist"))?["CFBundleIdentifier"] as? String,!key.hasPrefix("com.apple."),plain(key) else {throw ManagementError("扩展不可用")}
        _=try run("/usr/bin/pluginkit",["-e",on ? "use":"ignore","-i",key])
        let status=try run("/usr/bin/pluginkit",["-m","-A","-D","-v","-i",key])
        guard status.components(separatedBy:.newlines).contains(where:{$0.hasSuffix("\t"+u.path) && $0.hasPrefix(on ? "+":"-")}) else {throw ManagementError("系统未确认扩展偏好，请在对应应用中核对")}
    }
}
