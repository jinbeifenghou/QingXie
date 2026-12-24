import AppKit
import CoreServices
import Security

struct AppInfo {
    var size:Int64?
    var date:Date?,lastUsed:Date?,created:Date?
    var source:String?
    var services=[String]()
    var network=[String]()
    var plugins=[String]()
    init(_ a:Program) {
        let base=a.url.appendingPathComponent("Contents")
        if let item=MDItemCreateWithURL(nil,a.url as CFURL) {
            lastUsed=MDItemCopyAttribute(item,kMDItemLastUsedDate) as? Date
            created=MDItemCopyAttribute(item,kMDItemFSCreationDate) as? Date
            size=(MDItemCopyAttribute(item,kMDItemFSSize) as? NSNumber)?.int64Value
        }
        date=(try? a.url.resourceValues(forKeys:[.contentModificationDateKey]))?.contentModificationDate
        if fm.fileExists(atPath:base.appendingPathComponent("_MASReceipt/receipt").path) {source="App Store"}
        else if let plist=NSDictionary(contentsOf:base.appendingPathComponent("Info.plist")),plist["SUFeedURL"] != nil {source="应用内更新"}
        for path in ["Library/LoginItems","Library/LaunchServices","Library/LaunchAgents","Library/LaunchDaemons","PlugIns","Library/SystemExtensions"] {
            let names=(try? fm.contentsOfDirectory(atPath:base.appendingPathComponent(path).path))?.filter{!$0.hasPrefix(".")} ?? []
            if path=="PlugIns" || path=="Library/SystemExtensions" {plugins+=names} else {services+=names}
        }
        var code:SecStaticCode?, info:CFDictionary?
        if SecStaticCodeCreateWithPath(a.url as CFURL,[],&code)==0,let c=code,
           SecCodeCopySigningInformation(c,SecCSFlags(rawValue:kSecCSSigningInformation),&info)==0,
           let e=(info as? [String:Any])?[kSecCodeInfoEntitlementsDict as String] as? [String:Any] {
            if e["com.apple.security.network.client"] as? Bool == true {network.append("传出连接")}
            if e["com.apple.security.network.server"] as? Bool == true {network.append("传入连接")}
        }
    }
    func labels(_ page:Int)->[String] {
        switch page {
        case 1:return source.map{[$0]} ?? []
        case 2:return services
        case 3:return network
        case 4:return plugins
        default:return []
        }
    }
}
extension Model {
    func index(_ list:[Program],reset:Bool) {
        let old=metadata
        let missing=list.filter{reset || old[$0.token]==nil}
        guard !missing.isEmpty else {return}
        DispatchQueue.global(qos:.utility).async {
            var result=[String:AppInfo]()
            for a in missing {autoreleasepool{result[a.token]=AppInfo(a)}}
            DispatchQueue.main.async {self.metadata.merge(result){_,new in new}}
        }
    }
}
