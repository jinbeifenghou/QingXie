import AppKit
import CryptoKit
import Security

typealias TransferProgress=(String,Double?)->Void
final class Transfer:NSObject,URLSessionDownloadDelegate,@unchecked Sendable {
    private let signal=DispatchSemaphore(value:0)
    private let file:URL
    private let report:TransferProgress
    private let size:Int64
    private let start=Date()
    private var last=Date.distantPast
    private var problem:Error?
    private var task:URLSessionDownloadTask?
    private let mutex=NSLock()
    private var cancelled=false
    init(file:URL,size:Int64,report:@escaping TransferProgress){self.file=file;self.report=report;self.size=size}
    func cancel(){mutex.lock();cancelled=true;task?.cancel();mutex.unlock()}
    func download(_ url:URL)throws {
        guard WebSources.url(url.absoluteString) != nil else {throw ManagementError("只允许 HTTPS 下载")}
        let config=URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest=35;config.timeoutIntervalForResource=3600
        config.httpCookieStorage=nil;config.urlCredentialStorage=nil
        let session=URLSession(configuration:config,delegate:self,delegateQueue:nil)
        defer {session.invalidateAndCancel()}
        let t=session.downloadTask(with:url)
        mutex.lock();task=t;let stop=cancelled;mutex.unlock()
        if stop {throw ManagementError("下载已取消")}
        t.resume();signal.wait()
        mutex.lock();let stopped=cancelled;mutex.unlock()
        if stopped {throw ManagementError("已停止下载")}
        if let e=problem {throw e}
        guard fm.fileExists(atPath:file.path) else {throw ManagementError("未收到安装包")}
    }
    func urlSession(_ session:URLSession,task:URLSessionTask,willPerformHTTPRedirection response:HTTPURLResponse,newRequest request:URLRequest,completionHandler:@escaping (URLRequest?)->Void) {
        completionHandler(WebSources.url(request.url?.absoluteString)==nil ? nil:request)
    }
    func urlSession(_ session:URLSession,downloadTask:URLSessionDownloadTask,didWriteData bytesWritten:Int64,totalBytesWritten n:Int64,totalBytesExpectedToWrite expected:Int64){
        guard Date().timeIntervalSince(last)>0.2 else{return}
        last=Date()
        let speed=Double(n)/max(0.1,Date().timeIntervalSince(start)),total=expected>0 ? expected:size
        var text=bytes(n)+(total>0 ? " / "+bytes(total):"")+" · "+bytes(Int64(speed))+"/秒"
        if total>n && speed>0 {text+=" · 剩余约 \(Int(ceil(Double(total-n)/speed))) 秒"}
        report(text,total>0 ? min(1,Double(n)/Double(total)):nil)
    }
    func urlSession(_ session:URLSession,downloadTask:URLSessionDownloadTask,didFinishDownloadingTo location:URL) {
        guard let response=downloadTask.response as? HTTPURLResponse,response.statusCode==200,response.mimeType != "text/html" else {problem=ManagementError("下载地址未返回有效安装包，请打开官网核对");return}
        do{try fm.moveItem(at:location,to:file)}catch{problem=error}
    }
    func urlSession(_ session:URLSession,task:URLSessionTask,didCompleteWithError error:Error?){if let e=error {problem=e};signal.signal()}
}

enum Package {
    static let downloads=home.appendingPathComponent("Downloads/轻卸")
    static func digest(_ file:URL)throws->String {
        let f=try FileHandle(forReadingFrom:file);defer{try? f.close()}
        var hasher=SHA256()
        while let d=try f.read(upToCount:1_048_576),!d.isEmpty {hasher.update(data:d)}
        return hasher.finalize().map{String(format:"%02x",$0)}.joined()
    }
    static func checkFile(_ file:URL,_ r:WebRelease)throws {
        if let expected=r.hash {
            guard try digest(file)==expected.lowercased() else {throw ManagementError("SHA-256 校验失败，已丢弃下载")}
        } else if r.length>0 {
            guard (try fm.attributesOfItem(atPath:file.path)[.size] as? NSNumber)?.int64Value==r.length else {throw ManagementError("下载大小与发布信息不一致")}
        }
    }
    static func signature(_ app:URL)throws->(SecStaticCode,String){
        var code:SecStaticCode?,info:CFDictionary?
        guard SecStaticCodeCreateWithPath(app as CFURL,[],&code)==0,let c=code,
              SecCodeCopySigningInformation(c,SecCSFlags(rawValue:kSecCSSigningInformation),&info)==0,
              let team=(info as? [String:Any])?[kSecCodeInfoTeamIdentifier as String] as? String,!team.isEmpty else {throw ManagementError("未找到可验证的开发者签名")}
        return (c,team)
    }
    static func validate(_ url:URL,_ r:WebRelease)throws {
        guard let candidate=Program(url),candidate.key==r.app.key,WebSources.compare(candidate.version,r.version) == .orderedSame else {throw ManagementError("安装包的标识或版本与发布信息不符")}
        let (old,team)=try signature(r.app.url), (fresh,newTeam)=try signature(url)
        var requirement:SecRequirement?
        guard team==newTeam,SecCodeCopyDesignatedRequirement(old,[],&requirement)==0,let req=requirement,
              SecStaticCodeCheckValidity(fresh,SecCSFlags(rawValue:kSecCSCheckAllArchitectures | kSecCSStrictValidate | kSecCSCheckNestedCode),req)==0 else {throw ManagementError("签名无效或开发者身份不匹配")}
        guard let plist=NSDictionary(contentsOf:url.appendingPathComponent("Contents/Info.plist")),
              let binary=plist["CFBundleExecutable"] as? String,plain(binary) else {throw ManagementError("缺少可执行文件")}
        let minimum=(plist["LSMinimumSystemVersionByArchitecture"] as? [String:String])?[WebSources.cpu] ?? plist["LSMinimumSystemVersion"] as? String ?? "0"
        guard WebSources.compare(minimum,WebSources.os) != .orderedDescending else {throw ManagementError("需要 macOS "+minimum)}
        let bin=url.appendingPathComponent("Contents/MacOS/"+binary)
        let arch=try runTool("/usr/bin/file",["-b",bin.path])
        guard arch.contains(WebSources.cpu) else {throw ManagementError("此安装包与本机处理器不匹配")}
        _=try runTool("/usr/sbin/spctl",["--assess","--type","execute",url.path])
    }
    static func withApplication(_ file:URL,_ r:WebRelease,_ body:(URL)throws->Void)throws {
        let base=fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at:base,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
        let mounted=file.pathExtension=="dmg"
        defer {
            if mounted {
                _=try? runTool("/usr/bin/hdiutil",["detach",base.path])
                _=rmdir(base.path)
            } else {try? fm.removeItem(at:base)}
        }
        if mounted {
            _=try runTool("/usr/bin/hdiutil",["attach","-readonly","-nobrowse","-noautoopen","-mountpoint",base.path,file.path])
        } else {
            _=try runTool("/usr/bin/ditto",["-x","-k",file.path,base.path])
        }
        let files=try fm.contentsOfDirectory(at:base,includingPropertiesForKeys:nil,options:.skipsHiddenFiles)
        guard let app=files.first(where:{$0.pathExtension=="app" && Program($0)?.key==r.app.key}) else {throw ManagementError("没有找到与原软件匹配的应用程序")}
        try validate(app,r)
        try body(app)
    }
    static func exchange(_ a:URL,_ b:URL,check:()throws->Void)throws {
        guard renamex_np(a.path,b.path,UInt32(RENAME_SWAP))==0 else {throw ManagementError("系统拒绝替换，原应用未改动")}
        do {try check()} catch {
            guard renamex_np(a.path,b.path,UInt32(RENAME_SWAP))==0 else {throw ManagementError("自动回退失败，旧版保存在 "+b.path)}
            throw error
        }
    }
    static func replace(_ source:URL,_ r:WebRelease)throws->URL {
        let a=r.app
        guard !a.system,r.installable,!a.id.hasPrefix("/System/"),a.url.resolvingSymlinksInPath().path==a.id,
              NSRunningApplication.runningApplications(withBundleIdentifier:a.key).isEmpty else {throw ManagementError("请先退出应用，或使用厂商安装器")}
        let backupDir=a.url.deletingLastPathComponent().appendingPathComponent(".QingXie-"+UUID().uuidString)
        try fm.createDirectory(at:backupDir,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
        let backup=backupDir.appendingPathComponent(a.url.lastPathComponent)
        defer {if identity(backup) != a.token {try? fm.removeItem(at:backupDir)}}
        _=try runTool("/usr/bin/ditto",[source.path,backup.path])
        try validate(backup,r)
        guard identity(a.url)==a.token,Program(a.url)?.version==a.version,NSRunningApplication.runningApplications(withBundleIdentifier:a.key).isEmpty else {throw ManagementError("应用已启动或被改动，未替换")}
        let token=identity(backup)
        try exchange(a.url,backup){
            guard identity(a.url)==token,let installed=Program(a.url),installed.key==a.key,WebSources.compare(installed.version,r.version) == .orderedSame,identity(backup)==a.token else {throw ManagementError("替换后复查失败，已回退")}
        }
        var trash:NSURL?
        do {try fm.trashItem(at:backup,resultingItemURL:&trash);return trash as URL? ?? backup}
        catch {return backup}
    }
    static func preflight(_ r:WebRelease)throws {
        let a=r.app
        guard r.installable, a.url.resolvingSymlinksInPath().path==a.id,
              let current=Program(a.url),current.token==a.token,current.key==a.key,current.version==a.version
        else {throw ManagementError("安装位置或版本已变化，请重新检查更新")}
        guard NSRunningApplication.runningApplications(withBundleIdentifier:a.key).isEmpty else {
            throw ManagementError("应用仍在运行，请退出后重试")
        }
        guard fm.isWritableFile(atPath:a.url.deletingLastPathComponent().path) else {
            throw ManagementError("没有安装目录写入权限，请使用厂商安装器")
        }
    }
    // A silent update leaves only the installed app and its previous version.
    // A manual download returns the saved file for Reveal in Finder.
    static func retrieve(_ r:WebRelease,install:Bool,directory:URL=downloads,task:(Transfer?)->Void,report:@escaping TransferProgress)throws->URL? {
        guard let link=r.link,r.downloadable,(!install || r.installable) else {throw ManagementError("无匹配的可用安装包")}
        if install {try preflight(r)}
        let directory=install ? fm.temporaryDirectory:directory
        let ext=WebSources.format(link) ? link.pathExtension.lowercased():"zip"
        try fm.createDirectory(at:directory,withIntermediateDirectories:true)
        let temp=directory.appendingPathComponent(".download-"+UUID().uuidString)
        try fm.createDirectory(at:temp,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
        defer {try? fm.removeItem(at:temp)}
        let file=temp.appendingPathComponent("package."+ext)
        let transport=Transfer(file:file,size:r.length,report:report)
        task(transport)
        do {try transport.download(link)}catch{task(nil);throw error}
        task(nil)
        report("正在校验安装包与开发者签名…",nil)
        try checkFile(file,r)
        let quarantine:[String:Any]=[kLSQuarantineAgentNameKey as String:"轻卸",kLSQuarantineTimeStampKey as String:Date(),kLSQuarantineTypeKey as String:kLSQuarantineTypeWebDownload,kLSQuarantineDataURLKey as String:link]
        try (file as NSURL).setResourceValue(quarantine,forKey:.quarantinePropertiesKey)
        var saved=directory.appendingPathComponent(r.app.stem+"-"+r.version+"."+ext)
        if fm.fileExists(atPath:saved.path){saved=directory.appendingPathComponent(r.app.stem+"-"+r.version+"-"+String(UUID().uuidString.prefix(6))+"."+ext)}
        if ext=="pkg" {
            let team=try signature(r.app.url).1
            let proof=try runTool("/usr/sbin/pkgutil",["--check-signature",file.path])
            guard proof.contains("("+team+")") else{throw ManagementError("安装器签名与原应用开发者不一致")}
            _=try runTool("/usr/sbin/spctl",["--assess","--type","install",file.path])
            try fm.moveItem(at:file,to:saved)
        } else {
            try withApplication(file,r){app in
                if !install {
                    try fm.moveItem(at:file,to:saved)
                } else {
                    report("正在替换并复查应用…",nil)
                    let previous=try replace(app,r)
                    UserDefaults.standard.set(previous.path,forKey:"backup."+r.app.id)
                }
            }
        }
        return install ? nil:saved
    }
}
