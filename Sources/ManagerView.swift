import SwiftUI
import ServiceManagement

final class Manager:ObservableObject {
    @Published var rows=[Int:[Managed]]()
    @Published var loading=Set<Int>()
    @Published var marked=Set<String>()
    @Published var notes=[Int:String]()
    @Published var processing=false
    @Published var status=""
    @Published var progress:Double?
    @Published var transfer:Transfer?
    @Published var ignored=Set(UserDefaults.standard.stringArray(forKey:"ignored.versions") ?? [])
    @Published var saved=[String:URL]()
    @Published var sizes=[String:Int64]()
    @Published var failedSizes=Set<String>()
    private var cancelled=false
    func stop(){cancelled=true;transfer?.cancel()}
    func skip(_ row:Managed){
        if !ignored.insert(row.versionID).inserted {ignored.remove(row.versionID)}
        marked.remove(row.id)
        UserDefaults.standard.set(Array(ignored),forKey:"ignored.versions")
    }
    func probe(_ row:Managed){
        guard let r=row.web,let u=r.link,r.length==0,sizes[row.versionID]==nil else{return}
        DispatchQueue.global(qos:.utility).async {
            let result=try? runTool("/usr/bin/curl",["-q","-fsSIL","--proto","=https","--proto-redir","=https","--max-time","12","--",u.absoluteString])
            let n=result?.components(separatedBy:.newlines).last(where:{$0.lowercased().hasPrefix("content-length:")}).flatMap{Int64($0.dropFirst(15).trimmingCharacters(in:.whitespaces))}
            DispatchQueue.main.async {
                if let value=n,value>0 {self.sizes[row.versionID]=value}
                else {self.failedSizes.insert(row.versionID)}
            }
        }
    }
    @Published var errors=[Int:String]()
    func scan(_ page:Int,_ apps:[Program],force:Bool=false){
        guard !loading.contains(page),force || rows[page]==nil else {return}
        loading.insert(page);errors[page]=nil
        DispatchQueue.global(qos:.userInitiated).async {
            var found=[Managed](),warnings=[String]()
            if page==1 {
                let web=WebJob(apps:apps,force:force)
                for kind in [ItemType.store,.brew] {
                    do {found+=try Upgrade.check(kind,apps:apps)}
                    catch {warnings.append(kind.rawValue+" · "+error.localizedDescription)}
                }
                do {found+=try web.get();if web.limited {warnings.append("软件目录暂不可用，仅显示已识别的更新源。")}} catch {warnings.append("官网 · "+error.localizedDescription)}
            } else if page==2 {
                do {
                    let live=try Startup.items(Startup.loginList()).map{$0.0}
                    found+=live.map{Startup.login($0,true)}
                    for path in UserDefaults.standard.stringArray(forKey:Startup.saved) ?? [] where !live.contains(where:{$0.path==path}) && fm.fileExists(atPath:path){found.append(Startup.login(URL(fileURLWithPath:path),false))}
                } catch {warnings.append(error.localizedDescription)}
                do {found+=try Startup.agents()} catch {warnings.append(error.localizedDescription)}
            } else {found=Plugins.scan(apps)}
            var seen=Set<String>()
            let unique=found.filter{seen.insert($0.id).inserted}.sorted{$0.name.localizedStandardCompare($1.name) == .orderedAscending}
            let warning=warnings.joined(separator:"\n")
            DispatchQueue.main.async {
                self.rows[page]=unique;self.loading.remove(page)
                if !warning.isEmpty {self.errors[page]=warning}
                if page==1 {self.marked=[]}
            }
        }
    }
    func apply(_ page:Int,_ selection:[Managed],_ on:Bool,_ model:Model,downloadOnly:Bool=false) {
        guard !processing,!selection.isEmpty,!loading.contains(page) else{return}
        if page==1 && selection.contains(where:{downloadOnly ? $0.web?.downloadable != true : !$0.update}){return}
        cancelled=false;progress=nil
        processing=true;status=page==1 ? "正在更新所选应用…":"正在应用更改…"
        notes[page]=nil
        if page==1 && !downloadOnly {model.updating=true}
        DispatchQueue.global(qos:.userInitiated).async {
            var problems=[String](),success=0
            if page==1 {
                for kind in [ItemType.store,.brew] {
                    let batch=selection.filter{$0.type==kind}
                    guard !batch.isEmpty else {continue}
                    DispatchQueue.main.async {self.status="正在更新 "+kind.rawValue+" · "+String(batch.count)+" 项"}
                    do {
                        try Upgrade.apply(batch)
                        let remaining=try Upgrade.check(kind,apps:[])
                        for row in batch {
                            if remaining.contains(where:{$0.id==row.id}) {problems.append(row.name+" 仍有可用更新")}
                            else {success+=1}
                        }
                    } catch {problems.append(kind.rawValue+" · "+error.localizedDescription)}
                }
                for row in selection where row.web != nil {
                    if DispatchQueue.main.sync(execute:{self.cancelled}) {break}
                    guard let release=row.web else {continue}
                    DispatchQueue.main.async {self.status="正在下载 "+row.name;self.progress=nil}
                    do {
                        let file=try Package.retrieve(release,install:!downloadOnly,task:{task in
                            DispatchQueue.main.async {self.transfer=task;if self.cancelled {task?.cancel()}}
                        }){caption,fraction in
                            DispatchQueue.main.async {self.status=row.name+" · "+caption;self.progress=fraction}
                        }
                        if let file {DispatchQueue.main.async {self.saved[row.versionID]=file}}
                        success+=1
                    }catch{problems.append(row.name+" · "+error.localizedDescription)}
                }
            } else {
                for row in selection {
                    do {
                        switch row.type {
                        case .login: if let u=row.url {try Startup.setLogin(u,on)}
                        case .agent:try Startup.setAgent(row,on)
                        case .plugin:try Plugins.set(row,on)
                        default:throw ManagementError("请在所属应用内管理")
                        }
                        success+=1
                    } catch {problems.append(row.name+" · "+error.localizedDescription)}
                }
            }
            let report="已"+(downloadOnly ? "下载":page==1 ? "更新":on ? "启用":"停用")+" \(success) / \(selection.count) 项"
            let message=problems.joined(separator:"\n")
            DispatchQueue.main.async {
                self.processing=false;self.progress=nil;self.transfer=nil;self.status="";self.notes[page]=report
                if page==1 {
                    self.marked=[]
                    if !downloadOnly {
                        model.updating=false;model.refresh(reset:true)
                        DispatchQueue.global(qos:.utility).async {
                            let latest=installed()
                            DispatchQueue.main.async {self.scan(page,latest,force:true)}
                        }
                    }
                } else {self.scan(page,model.apps,force:true)}
                if !message.isEmpty {model.report(report,String(message.prefix(950)))}
            }
        }
    }
}

struct ManagerView:View {
    @ObservedObject var m:Model
    @ObservedObject var manager:Manager
    let page:Int
    @State private var query=""
    @State var focus:String?
    @State private var closed=Set<String>()
    @State private var confirm=false
    @State var scope=0
    @State private var downloads=false
    @State private var batch=[Managed]()
    var rows:[Managed] {manager.rows[page] ?? []}
    var available:[Managed] {rows.filter{row in
        if page==1 {
            let skip=manager.ignored.contains(row.versionID)
            if scope==0 && (skip || !row.update){return false}
            if scope==1 && (skip || row.web==nil){return false}
            if scope==2 && !skip {return false}
        }
        return query.isEmpty || [row.name,row.group,row.detail,row.key,row.web?.source ?? ""].contains(where:{$0.localizedCaseInsensitiveContains(query)})
    }}
    func request(_ list:[Managed],_ only:Bool){
        if !only && !list.isEmpty && list.allSatisfy({$0.web?.installable==true}) {
            manager.apply(1,list,true,m)
            return
        }
        batch=list;downloads=only;confirm=true
    }
    var selected:[Managed]{rows.filter{manager.marked.contains($0.id)}}
    var item:Managed? {available.first{$0.id==focus}}
    var loading:Bool {manager.loading.contains(page)}
    var locked:Bool {loading || manager.processing}
    var groups:[String]{
        let priorities=["Mac App Store","Homebrew","官网更新","需手动安装","其他可下载版本","仅官网入口","登录时打开","后台启动代理","小组件","Safari 浏览器扩展","访达扩展","快速查看","共享扩展","通知扩展","音频插件","系统扩展"]
        return Set(available.map(\.group)).sorted{a,b in
            let i=priorities.firstIndex(of:a) ?? 99,j=priorities.firstIndex(of:b) ?? 99
            return i==j ? a<b:i<j
        }
    }
    var body:some View {
        HStack(spacing:0){
            sidebar.frame(width:344)
            Rectangle().fill(line).frame(width:1)
            VStack(spacing:0){
                if let row=item {detail(row)} else {intro}
                if let error=manager.errors[page] {Text(error).foregroundColor(.red).lineLimit(3).help(error).padding(.horizontal,16).padding(.bottom,6)}
                footer
            }.frame(maxWidth:.infinity,maxHeight:.infinity).background(panel)
        }.onAppear{if !m.apps.isEmpty || page==2 {manager.scan(page,m.apps,force:page != 1 && !manager.processing)}}
        .onChange(of:m.apps.map(\.token)){_ in if page==4 || (page==1 && !manager.processing && !m.apps.isEmpty && rows.isEmpty) {manager.scan(page,m.apps,force:true)}}
        .onChange(of:scope){_ in manager.marked=[];focus=nil}
        .onChange(of:focus){_ in if let r=item {manager.probe(r)}}
        .sheet(isPresented:$confirm){
            VStack(alignment:.leading,spacing:14){
                Text((downloads ? "下载安装包":"更新所选项目")+" · "+String(batch.count)).font(.title2.bold())
                ScrollView{
                    VStack(alignment:.leading,spacing:10){
                        ForEach(batch){r in
                            HStack{Text(r.name).bold();Spacer();Text(r.detail)}
                            Text(r.web?.link?.host ?? r.group).foregroundColor(muted)
                            Divider()
                        }
                    }
                }.frame(height:210)
                Text(downloads ? "文件将保存到 ~/Downloads/轻卸，不会替换现有应用。":"请先保存工作并退出应用。官网版本通过校验后替换，旧版本移至废纸篓。跨大版本可能需要新授权。").fixedSize(horizontal:false,vertical:true)
                HStack{Spacer();Button("取消"){confirm=false}.keyboardShortcut(.cancelAction)
                    Button(downloads ? "开始下载":"确认更新"){confirm=false;manager.apply(1,batch,true,m,downloadOnly:downloads)}.buttonStyle(.borderedProminent)
                }
            }.padding(22).frame(width:540).foregroundColor(textBlue).background(panel)
        }
    }
    var sidebar:some View {
        VStack(spacing:9){
            HStack{
                Text("轻卸 · "+sections[page]).font(.system(size:14,weight:.semibold))
                Spacer()
                Button{manager.scan(page,m.apps,force:true)} label:{
                    Label(loading ? "检查中":page==1 ? "检查更新":"重新扫描",systemImage:"arrow.clockwise").foregroundColor(.white).frame(width:103,height:28).background(ink(0x05a86e),in:RoundedRectangle(cornerRadius:8))
                }.disabled(locked)
            }.padding(.horizontal,5).padding(.top,16)
            HStack{
                Image(systemName:"magnifyingglass")
                TextField("搜索"+sections[page],text:$query).textFieldStyle(.plain)
                if !query.isEmpty {Button{query=""}label:{Image(systemName:"xmark.circle.fill")}}
                Text("\(available.count) 项").foregroundColor(muted)
            }.padding(.horizontal,6).frame(height:27)
            if page==1 {
                Picker("筛选",selection:$scope){Text("可更新").tag(0);Text("官网软件").tag(1);Text("已忽略").tag(2)}.pickerStyle(.segmented).labelsHidden()
            }
            if loading {ProgressView().progressViewStyle(.linear)}
            ScrollView{
                LazyVStack(spacing:6){
                    ForEach(groups,id:\.self){group in
                        let members=available.filter{$0.group==group}
                        HStack{
                            if page==1 && scope != 2 && members.contains(where:{$0.update}) {selectGroup(members)}
                            Button{withAnimation(.easeInOut(duration:0.18)){if !closed.insert(group).inserted {closed.remove(group)}}}label:{
                                HStack{Image(systemName:closed.contains(group) ? "chevron.right":"chevron.down");Text(group);Spacer();Text(String(members.count))}.contentShape(Rectangle())
                            }
                        }.font(.system(size:11,weight:.medium)).padding(.horizontal,10).frame(height:28).box(ink(0xe6f0fc),6)
                        if !closed.contains(group) {ForEach(members){row in cell(row)}}
                    }
                    if available.isEmpty && !loading {
                        Text(scope==2 ? "暂无忽略的版本":!query.isEmpty ? "没有匹配的项目":manager.errors[page] != nil ? "未获取到项目":page==1 ? "已检查的渠道没有可用更新":"未发现相关项目").foregroundColor(muted).padding(.top,24)
                    }
                }.padding(1)
            }
        }.padding(.horizontal,9)
    }
    func selectGroup(_ members:[Managed])->some View {
        let ids=Set(members.filter{$0.update}.map(\.id)),all=ids.isSubset(of:manager.marked)
        return Check(on:all,mixed:!all && !manager.marked.isDisjoint(with:ids),title:"全选当前分组"){
            if all {manager.marked.subtract(ids)} else {manager.marked.formUnion(ids)}
        }.disabled(locked || ids.isEmpty)
    }
    func cell(_ row:Managed)->some View {
        HStack(spacing:8){
            if page==1 && scope != 2 && row.update {Check(on:manager.marked.contains(row.id),title:row.name){if !manager.marked.insert(row.id).inserted {manager.marked.remove(row.id)}}.disabled(locked)}
            Button{focus=row.id} label:{
                HStack(spacing:8){
                    artwork(row,33)
                    VStack(alignment:.leading,spacing:4){
                        Text(row.name).lineLimit(1).fontWeight(.medium).foregroundColor(ink(0x152634))
                        Text(row.detail).font(.caption).lineLimit(1).truncationMode(.middle).foregroundColor(row.update ? ink(0x138144):muted)
                    }
                    Spacer(minLength:0)
                }.contentShape(Rectangle())
            }
            if let on=row.enabled {
                Button{manager.apply(page,[row],!on,m)} label:{
                    Capsule().fill(on ? ink(0xff790c):ink(0xb8c4cf)).frame(width:34,height:16)
                        .overlay(Capsule().fill(.white).frame(width:17,height:13).offset(x:on ? 7:-7))
                        .animation(.easeInOut(duration:0.15),value:on)
                }.disabled(locked).accessibilityLabel(row.name).accessibilityValue(on ? "开启":"关闭")
                .help((page==4 ? "插件使用偏好 · ":"")+(on ? "点击停用":"点击启用"))
            } else if page==4 {Image(systemName:"chevron.right").foregroundColor(muted)}
        }.padding(.horizontal,10).frame(height:52).box(focus==row.id ? ink(0xc1e0ff):panel,11).modifier(HoverSurface(radius:11))
    }
    @ViewBuilder func artwork(_ row:Managed,_ size:CGFloat)->some View {
        if let url=row.owner ?? row.url {
            Image(nsImage:NSWorkspace.shared.icon(forFile:url.path)).resizable().frame(width:size,height:size)
        } else {
            Image(systemName:row.type == .store ? "app.badge":"shippingbox.fill").resizable().scaledToFit().foregroundColor(azure).frame(width:size,height:size)
        }
    }
    var intro:some View {
        VStack(spacing:9){
            Text(sections[page]).font(.system(size:23,weight:.bold))
            Text(page==1 ? "选择要更新的应用程序，安装当前系统兼容的版本。":page==2 ? "管理登录时打开的应用和后台启动代理。":"按类型查看插件、小组件和所属应用。").font(.system(size:13)).foregroundColor(muted)
            Spacer()
            OverviewMotion(page:page)
            Spacer()
            if page==1 {
                if scope != 2 {HStack{selectGroup(available);Text(scope==1 ? "选择全部可静默更新的应用":"选择全部可见更新")}}
                Text(scope==2 ? "选择一个项目即可恢复该版本的更新提醒。":"官网软件可一键下载、校验并静默安装。请先退出目标应用。需手动安装的版本可在详情中下载。").font(.caption).foregroundColor(muted).multilineTextAlignment(.center)
            } else {
                Text(page==2 ? "开关在下次登录时生效，不会结束当前进程。":"开关控制插件使用偏好。无开关的扩展由系统或所属应用管理。").foregroundColor(muted).multilineTextAlignment(.center)
            }
        }.padding(28).frame(maxWidth:.infinity,maxHeight:.infinity).box(ink(0xfafcfe),11).padding(16)
    }
    func detail(_ row:Managed)->some View {
        ScrollView{
            VStack(alignment:.leading,spacing:18){
                HStack{Text(row.group).font(.headline);Spacer();Button{focus=nil}label:{Image(systemName:"xmark.circle").font(.title3)}}
                HStack(spacing:14){artwork(row,75);VStack(alignment:.leading,spacing:8){Text(row.name).font(.title3.bold());Text(row.detail).foregroundColor(muted)};Spacer()}.padding(17).box(ink(0xe1f0ff))
                if let url=row.url {
                    Text("位置").bold()
                    Text(url.path).textSelection(.enabled).foregroundColor(muted)
                    Button("在访达中显示"){NSWorkspace.shared.activateFileViewerSelecting([url])}.foregroundColor(sky)
                }
                if page==1 {
                    if let r=row.web {webInfo(row,r)}
                    else {Text(row.type == .store ? "通过已登录的 App Store 账户更新。系统可能会要求管理员授权。":"通过 Homebrew 升级已安装的 Cask。部分安装包需要在终端中授权。")}
                    if row.update {Button(manager.ignored.contains(row.versionID) ? "恢复此版本提醒":"忽略此版本"){manager.skip(row);focus=nil}.foregroundColor(sky).disabled(locked)}
                } else if page==2 {
                    Text(row.type == .agent ? "控制当前用户的后台代理在登录时是否允许启动。代理也可能由定时器或应用按需触发。":"关闭后从登录项移除，轻卸保留原路径以便重新开启。")
                } else {
                    Text("插件偏好").bold()
                    Text(row.enabled==nil ? "由系统或所属软件管理。应用包中的插件会随主程序一起更新。":"开启表示未被明确忽略。更改偏好后可能需要重新打开所属应用。小组件是否显示还取决于桌面设置。")
                    if let url=row.url,let key=Bundle(url:url)?.bundleIdentifier {Text(key).textSelection(.enabled).foregroundColor(muted)}
                    if let owner=row.owner {Button("打开所属应用"){NSWorkspace.shared.open(owner)}.foregroundColor(sky)}
                    if row.group=="小组件" {Button("打开桌面与程序坞设置"){NSWorkspace.shared.open(URL(string:"x-apple.systempreferences:com.apple.Desktop-Settings.extension")!)}.foregroundColor(sky)}
                }
            }.frame(maxWidth:.infinity,alignment:.leading).padding(20)
        }
    }
    func webInfo(_ row:Managed,_ r:WebRelease)->some View {
        VStack(alignment:.leading,spacing:12){
            Text(r.source).bold()
            if let u=r.site {Link((r.source=="本机来源线索" ? "访问来源站点 · ":"访问官网 · ")+(u.host ?? ""),destination:u).foregroundColor(sky)}
            if let u=r.origin {Link("原始下载记录 · "+(u.host ?? ""),destination:u).foregroundColor(sky)}
            if let u=r.notes {Link("查看更新说明",destination:u).foregroundColor(sky)}
            if let u=r.link {
                Text(u.absoluteString).font(.caption).foregroundColor(muted).textSelection(.enabled).lineLimit(3).truncationMode(.middle)
                let size=manager.sizes[row.versionID] ?? r.length
                Text("本机 "+WebSources.cpu+"   ·   "+(size>0 ? bytes(size):manager.failedSizes.contains(row.versionID) ? "大小待下载时确认":"正在读取大小…"))
                Text((r.hash==nil ? "":"SHA-256 · ")+"开发者签名 · 系统安全检查").foregroundColor(muted)
                if r.installable {Text("请先退出应用。更新后旧版移至废纸篓。").foregroundColor(muted)}
                else {Text("此版本不支持静默更新，可单独下载安装包。").foregroundColor(muted)}
                HStack {
                    Button("仅下载"){request([row],true)}.buttonStyle(.bordered)
                    if r.installable {Button("静默更新此应用"){request([row],false)}.buttonStyle(.borderedProminent)}
                    if let file=manager.saved[row.versionID]{Button("显示文件"){NSWorkspace.shared.activateFileViewerSelecting([file])}.foregroundColor(sky)}
                }.disabled(locked)
            }
            if let path=UserDefaults.standard.string(forKey:"backup."+r.app.id),fm.fileExists(atPath:path) {
                Button("显示上一版备份"){NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath:path)])}.foregroundColor(sky)
            }
        }
    }
    var footer:some View {
        HStack{
            if manager.processing {
                VStack(alignment:.leading,spacing:6){Text(manager.status).lineLimit(2)
                    if let fraction=manager.progress {ProgressView(value:fraction)} else {ProgressView().progressViewStyle(.linear)}
                }
                if manager.transfer != nil {Button("停止下载"){manager.stop()}.foregroundColor(sky)}
            }
            else if page==1 && !selected.isEmpty {Text("已选择 \(selected.count) 项").font(.headline)}
            else if let note=manager.notes[page] {Text(note)}
            Spacer()
            if page==1 {
                if !manager.processing {
                    Button{try? fm.createDirectory(at:Package.downloads,withIntermediateDirectories:true);NSWorkspace.shared.open(Package.downloads)}label:{Image(systemName:"folder").foregroundColor(sky)}.help("打开下载目录")
                    if scope != 2 {
                        let silent=scope==1 || (!selected.isEmpty && selected.allSatisfy{$0.web?.installable==true})
                        Button(silent ? "一键静默更新":"更新"){request(selected,false)}
                            .buttonStyle(Action(enabled:!selected.isEmpty && !locked)).disabled(selected.isEmpty || locked)
                            .help(silent ? "自动下载、校验并替换已退出的应用，旧版移至废纸篓":"查看所选更新")
                    }
                }
            } else {
                if page==2 {Button("＋ 添加登录项"){
                    let picker=NSOpenPanel();picker.directoryURL=URL(fileURLWithPath:"/Applications");picker.allowedContentTypes=[.applicationBundle]
                    if picker.runModal() == .OK,let url=picker.url {manager.apply(2,[Startup.login(url,false)],true,m)}
                }.foregroundColor(sky).disabled(locked)}
                Button("登录项与扩展设置"){SMAppService.openSystemSettingsLoginItems()}.buttonStyle(Action(enabled:true))
            }
        }.padding(.horizontal,16).frame(height:72).overlay(alignment:.top){Rectangle().fill(line).frame(height:1)}
    }
}
