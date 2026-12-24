import SwiftUI

// Keys are the original light palette. Static illustration colors stay unchanged.
private let darkColors:[Int:Int] = [
    0x344f6b:0xe0edff, 0x152634:0xf4f8ff, 0x647e96:0xb4c9df, 0x0674df:0x79c2ff,
    0xf0f7fc:0x0a2035, 0xfcfcfc:0x102c45, 0xfafcfe:0x0e2840, 0xc4dfff:0x284a68,
    0x00248d:0x071838, 0x002183:0x0a1e42, 0x154bc3:0x0b2862, 0x0792bb:0x09466c,
    0xe6f0fc:0x193951, 0xe1f0ff:0x163853, 0xc1e0ff:0x16548a, 0xb0d6ff:0x3788cd,
    0xd4e9ff:0x183e60, 0xd6efff:0x165483, 0xeefafd:0x103453, 0xd9ebfd:0x194266,
    0x11856b:0x66e2bc, 0x138144:0x77e6ac, 0x287143:0x97e8ae, 0x955812:0xffc97e,
    0xf4f9f5:0x12393a, 0xe6f3e8:0x22524b, 0xa2b0be:0x354c61, 0xe3ebf2:0xb4c5d6,
    0xd8dadd:0x53697f, 0xb8c4cf:0x53697f, 0xffffff:0x102337, 0x86bfff:0x6391bc
]
func ink(_ hex:Int)->Color {
    func rgb(_ value:Int)->NSColor {
        NSColor(srgbRed:CGFloat(value>>16)/255,green:CGFloat(value>>8&255)/255,blue:CGFloat(value&255)/255,alpha:1)
    }
    let light=rgb(hex)
    guard let darkHex=darkColors[hex] else { return Color(nsColor:light) }
    let dark=rgb(darkHex)
    return Color(nsColor:NSColor(name:nil) { appearance in
        appearance.bestMatch(from:[.darkAqua,.aqua]) == .darkAqua ? dark : light
    })
}
let textBlue=ink(0x344f6b)
let navy=ink(0xf0f7fc),panel=ink(0xfcfcfc),line=ink(0xc4dfff),muted=ink(0x647e96),sky=ink(0x0674df)
let blue=LinearGradient(colors:[ink(0x006cf5),ink(0x13adff),ink(0x006cf5)],startPoint:.leading,endPoint:.trailing)
func icon(_ a:Program,_ size:CGFloat,removed:Bool=false)->some View {
    Image(nsImage:NSWorkspace.shared.icon(forFile:removed ? a.moved?.path ?? a.id : a.id)).resizable().frame(width:size,height:size)
}
extension View {
    func box(_ fill:Color=navy,_ radius:CGFloat=10,_ border:Color=line)->some View {
        background(RoundedRectangle(cornerRadius:radius).fill(fill)).overlay(RoundedRectangle(cornerRadius:radius).stroke(border))
    }
}
struct Action:ButtonStyle {
    let enabled:Bool
    func makeBody(configuration:Configuration)->some View{
        configuration.label.font(.system(size:16,weight:.semibold)).foregroundColor(enabled ? .white:ink(0xe3ebf2)).frame(width:192,height:42)
            .background(enabled ? AnyShapeStyle(blue):AnyShapeStyle(ink(0xa2b0be)),in:RoundedRectangle(cornerRadius:11)).opacity(configuration.isPressed ? 0.7:1)
    }
}
let sections=["应用程序","更新","启动程序","网络访问","扩展"]

let tips=["拖放应用程序以快速卸载","显示检测到 App Store 收据或内置更新源的应用，不检查在线版本。","列出应用包内的登录项和后台组件，实际启用状态请在系统设置中查看。","列出应用签名中声明的网络权限，不代表实时连接。","列出应用包内的插件和系统扩展。"]
struct Panel:View {
    @ObservedObject var m:Model
    @Environment(\.accessibilityReduceMotion) var reduced
    @Namespace private var tabs
    @StateObject private var manager=Manager()
    var fade:Animation? {reduced ? nil:.easeInOut(duration:0.22)}
    var reveal:AnyTransition {reduced ? .identity:.opacity.combined(with:.offset(y:7))}
    @State var page=0
    @State var leftovers=false
    @State var expert=false
    @State var networkList=false
    @State var groupOpen=true
    @State var search=false
    @State var sort=0
    @State var fold=Set<String>()
    @State var collapsed=Set<Int>()
    @State var hover=false
    @State var help=false
    @State var settings=false
    @FocusState var focus:Bool
    var list:[Program] {
        if leftovers {return m.remains.filter{m.query.isEmpty || $0.name.localizedCaseInsensitiveContains(m.query)}}
        let filtered=m.visible.filter{page==0 || m.metadata[$0.token]?.labels(page).isEmpty==false}
        return filtered.sorted{a,b in
            let x=m.metadata[a.token],y=m.metadata[b.token]
            if page==1 && x?.source != y?.source {return (x?.source ?? "") < (y?.source ?? "")}
            if sort<2 && x?.size != y?.size {return sort==0 ? (x?.size ?? -1) > (y?.size ?? -1) : (x?.size ?? .max)<(y?.size ?? .max)}
            if sort==4 && x?.date != y?.date {return (x?.date ?? .distantPast) > (y?.date ?? .distantPast)}
            return sort==3 ? a.name.localizedStandardCompare(b.name) == .orderedDescending : a.name.localizedStandardCompare(b.name) == .orderedAscending
        }
    }
    var body:some View {
        HStack(spacing:0) {
            rail.frame(width:111)
            if [1,2,4].contains(page) && !m.trashed {
                ManagerView(m:m,manager:manager,page:page).id(page)
            } else if page==3 && !networkList && !m.trashed {
                networkIntro
            } else {
            catalog.frame(width:344).animation(fade,value:search)
            Rectangle().fill(line).frame(width:1)
            VStack(spacing:0) {
                ZStack {
                    if let a=m.current {
                        VStack(spacing:0){
                            toolbar
                            ScrollView {
                                VStack(alignment:.leading,spacing:11){
                                    summary(a)
                                    if page>0 {module(a)}
                                    if expert || m.trashed {tree(a).transition(reveal)} else {general(a).transition(reveal)}
                                }.padding(.horizontal,16).padding(.bottom,14)
                            }.id(a.token).transition(reveal)
                        }.transition(reveal)
                    } else {welcome.id(leftovers ? -1:page).transition(.opacity.combined(with:.scale(scale:reduced ? 1:0.975)))}
                }.frame(maxWidth:.infinity,maxHeight:.infinity).clipped()
                .animation(fade,value:m.current?.token)
                .animation(fade,value:expert)
                .animation(nil,value:page)
                .animation(fade,value:leftovers)
                .animation(fade,value:collapsed)
                footer
            }.frame(maxWidth:.infinity,maxHeight:.infinity).background(panel)
            }
        }.font(.system(size:12)).foregroundColor(textBlue).buttonStyle(.plain)
        .frame(minWidth:978,minHeight:608).background(navy).ignoresSafeArea()
        .disabled(m.busy)
        .onChange(of:m.trashed){v in if v {page=0;leftovers=true;expert=true;m.query=""}}
        .onChange(of:expert){v in if !v {m.selected=[]}}
        .onChange(of:m.current?.token){_ in collapsed=[]}
        .onChange(of:m.query){_ in if search {m.open(list.first,removed:leftovers)}}
        .onChange(of:m.filter){_ in if !list.contains(where:{$0.id==m.current?.id}){m.open(nil)}}
        .sheet(isPresented:$m.review){confirmation}
    }
    func navigate(_ n:Int,_ residual:Bool=false) {
        networkList=false;page=n;leftovers=residual;m.open(nil);search=false;m.query="";fold=[];m.filter=0
    }
    var rail:some View {
        VStack(spacing:10){
            WindowLights().frame(width:90,height:40)
            ZStack(alignment:.top) {
                RoundedRectangle(cornerRadius:7).fill(LinearGradient(colors:[ink(0x0d3598),ink(0x2555b2),ink(0x1139a5)],startPoint:.leading,endPoint:.trailing))
                    .overlay(RoundedRectangle(cornerRadius:7).stroke(ink(0x4386f3)))
                    .shadow(color:azure.opacity(0.22),radius:4)
                    .frame(width:90,height:62).offset(y:CGFloat(page)*72)
                    .animation(reduced ? nil:.timingCurve(0.22,0.8,0.24,1,duration:0.28),value:page).allowsHitTesting(false)
                VStack(spacing:10){
            ForEach(0..<5){n in
                let active=n==page
                Button{navigate(n)} label:{
                    VStack(spacing:8){
                        NavGlyph(index:n,active:active)
                        Text(sections[n]).font(.system(size:12,weight:.regular))
                    }.frame(width:90,height:62).foregroundColor(active ? .white:ink(0xc0d9ff))
                    .contentShape(Rectangle())
                }.animation(fade,value:active).modifier(HoverSurface(radius:7))
            }
                }
            }
            Spacer()
            Button{settings.toggle()} label:{VStack(spacing:7){Image(systemName:"gearshape.fill").font(.title2);Text("设置")}.foregroundColor(ink(0xc0d9ff))}
                .popover(isPresented:$settings){Toggle("后台卸载提醒",isOn:$m.watching).toggleStyle(.switch).padding(20)}
            Text("轻卸").font(.system(size:15,weight:.medium)).tracking(3).padding(.vertical,16)
        }.foregroundColor(.white).padding(.horizontal,7)
        .background(LinearGradient(colors:[ink(0x00248d),ink(0x002183),ink(0x154bc3),ink(0x0792bb)],startPoint:.topLeading,endPoint:.bottomTrailing))
        .clipShape(RoundedRectangle(cornerRadius:16)).overlay(RoundedRectangle(cornerRadius:16).stroke(line)).padding(.leading,7).padding(.vertical,7)
    }
    var catalog:some View {
        VStack(spacing:8){
            HStack{
                Text("轻卸 · 应用卸载与清理").font(.system(size:14,weight:.semibold))
                Spacer()
                Button{m.refresh(reset:true)} label:{Label(m.loading ? "扫描中":"重新扫描",systemImage:"arrow.clockwise").font(.system(size:11,weight:.medium)).frame(width:103,height:28).foregroundColor(.white).background(ink(0x05a86e),in:RoundedRectangle(cornerRadius:8))}.disabled(m.loading).focusable(false)
            }.padding(.horizontal,5).padding(.top,16)
            HStack(spacing:9){
                if search {
                    TextField("搜索应用或标识符",text:$m.query).textFieldStyle(.plain).focused($focus).onExitCommand{search=false;m.query=""}.padding(6).box(panel,7)
                } else if page==0 {
                    HStack(spacing:0){
                        ForEach(0..<2){n in
                            Button{navigate(0,n==1)} label:{Text(n==0 ? "应用":"残留").frame(width:54,height:23).foregroundColor(leftovers==(n==1) ? .white:textBlue).contentShape(Rectangle()).background {if leftovers==(n==1) {RoundedRectangle(cornerRadius:6).fill(ink(0x4a8dfd)).matchedGeometryEffect(id:"tab",in:tabs)}}}
                        }
                    }.animation(fade,value:leftovers).padding(1).box(navy,8).shadow(color:.black.opacity(0.12),radius:6,y:2)
                } else {Text(sections[page]+"  ·  "+String(list.count)).fontWeight(.medium)}
                Spacer(minLength:1)
                Button{search.toggle();focus=search;if !search {m.query=""}} label:{Image(systemName:search ? "xmark.circle.fill":"magnifyingglass")}.keyboardShortcut("f")
                Menu {
                    Picker("排序",selection:$sort){
                        Text("大小：从最大到最小").tag(0);Text("大小：从最小到最大").tag(1)
                        Text("名称：A 到 Z").tag(2);Text("名称：Z 到 A").tag(3);Text("日期：从最新到最旧").tag(4)
                    }.pickerStyle(.inline)
                    Divider()
                    Picker("筛选",selection:$m.filter){Text("所有应用程序").tag(0);Text("可卸载").tag(1);Text("受保护").tag(2)}.pickerStyle(.inline)
                } label:{Text((sort<2 ? "大小":sort==4 ? "日期":"名称")+"  ⌄")}.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            }.frame(height:28).padding(.top,2).font(.system(size:11,weight:.medium))
            let groups=grouped
            let suite=microsoft
            ScrollView {
                LazyVStack(spacing:6){
                    ForEach(buckets,id:\.self){b in
                        Button{if !fold.insert(b).inserted {fold.remove(b)}} label:{
                            HStack{Image(systemName:fold.contains(b) ? "chevron.right":"chevron.down").font(.caption).foregroundColor(muted);Text(b).font(.system(size:11,weight:.medium));Spacer()}.padding(.horizontal,9).frame(height:27).box(ink(0xe6f0fc),5).modifier(HoverSurface(radius:5))
                        }
                        if !fold.contains(b) {
                            ForEach(groups[b] ?? [],id:\.token){a in
                                if a.id==suite.first?.id {suiteRow(suite)} else {appRow(a)}
                            }
                        }
                    }
                    if list.isEmpty {Text(m.loading ? "正在扫描应用程序…":leftovers ? "暂无本次运行期间的卸载记录":"未找到匹配的应用").foregroundColor(muted).padding(.top,32)}
                }.padding(1).animation(fade,value:fold)
            }.id("\(page)-\(leftovers)-\(sort)-\(m.query)")
        }.padding(.horizontal,9)
    }
    func bucket(_ a:Program)->String {
        if leftovers {return "已移至废纸篓"}
        if page==1 {return m.metadata[a.token]?.source ?? "其他"}
        if page>1 {return sections[page]}
        if sort>=2 {return "应用程序"}
        guard let n=m.metadata[a.token]?.size else {return "大小未知"}
        return n>=1000000000 ? "大于 1 GB":n>=100000000 ? "100 MB – 1 GB":n>=10000000 ? "10 MB – 100 MB":n>=1000000 ? "1 MB – 10 MB":n>=100000 ? "100 KB – 1 MB":"小于 100 KB"
    }
    var microsoft:[Program] {
        guard page==0 && !leftovers && sort==0 && m.query.isEmpty else {return []}
        let members=list.filter{$0.key.lowercased().hasPrefix("com.microsoft.") && $0.name.hasPrefix("Microsoft")}
        return members.count>1 ? members:[]
    }
    var grouped:[String:[Program]] {
        let suite=microsoft
        let rest=Set(suite.dropFirst().map(\.id))
        let apps=list.filter{!rest.contains($0.id)}
        return Dictionary(grouping:apps,by:bucket)
    }
    func suiteRow(_ suite:[Program])->some View {
        let count=suite.reduce(Int64(0)){$0+(m.metadata[$1.token]?.size ?? 0)}
        return VStack(spacing:0){
            Button{withAnimation(fade){groupOpen.toggle()}} label:{
                HStack(spacing:10){
                    Image(systemName:"square.3.layers.3d").font(.system(size:16)).frame(width:27,height:27).box(panel,6,sky)
                    Image(systemName:groupOpen ? "chevron.down":"chevron.right").font(.caption)
                    VStack(alignment:.leading,spacing:4){Text("Microsoft Group").bold();Text(m.metadata[suite[0].token]?.date?.formatted(.dateTime.year().month().day().locale(Locale(identifier:"zh_CN"))) ?? "").foregroundColor(muted).font(.caption)}
                    Spacer()
                    VStack(alignment:.trailing,spacing:4){Text((suite.contains{m.metadata[$0.token]?.size==nil} ? "≥ ":"")+bytes(count));Text("\(suite.count) 个应用程序").foregroundColor(muted).font(.caption)}
                }.padding(.horizontal,13).frame(height:54).contentShape(Rectangle())
            }
            if groupOpen {
                ForEach(suite,id:\.token){a in
                    Rectangle().fill(line).frame(height:1).padding(.leading,17)
                    appRow(a,nested:true).padding(.leading,28)
                }
            }
        }.box(panel,11)
    }
    var buckets:[String] {let available=grouped;var seen=Set<String>();return list.map(bucket).filter{available[$0] != nil && seen.insert($0).inserted}}
    func appRow(_ a:Program,nested:Bool=false)->some View {
        let info=m.metadata[a.token],active=m.current?.token==a.token
        let checked=active && !m.selected.isEmpty
        return HStack(spacing:6){
            if expert && !a.system {
                Check(on:checked,mixed:checked && !m.trashed && !m.selected.contains(a.id),title:"选择"+a.name){
                    if active {if checked {m.selected=[]} else {m.quick(true)}}
                    else {m.open(a,removed:leftovers,selectAll:true)}
                }.disabled(active && m.scanning)
            }
            Button{if !active {m.open(a,removed:leftovers)}} label:{
            HStack(spacing:9){
                icon(a,nested ? 25:35,removed:leftovers)
                VStack(alignment:.leading,spacing:5){
                    Text(a.url.lastPathComponent).foregroundColor(ink(0x152634)).font(.system(size:12,weight:.medium)).lineLimit(1)
                    Text(page==0 ? (info?.date?.formatted(.dateTime.year().month().day().locale(Locale(identifier:"zh_CN"))) ?? a.version) : page==1 ? a.version : page==2 ? "内置后台组件" : page==4 ? "内置扩展" : info?.network.joined(separator:"、") ?? "").font(.system(size:11)).foregroundColor(muted).lineLimit(1)
                }
                Spacer(minLength:1)
                if a.system {Image(systemName:"lock.fill").foregroundColor(muted).font(.caption).help("受保护的应用")}
                if info==nil && !leftovers {ProgressView().controlSize(.small)}
                else if page==2 || page==4 {Text("\(info?.labels(page).count ?? 0) 项").foregroundColor(sky)}
                else {Text(info?.size.map(bytes) ?? "—").font(.system(size:11)).fixedSize()}
            }.frame(height:nested ? 41:52).contentShape(Rectangle())
            }
        }.padding(.horizontal,9).box(active ? ink(0xc1e0ff):panel,11,active ? ink(0xb0d6ff):nested ? .clear:line)
        .animation(fade,value:active).modifier(HoverSurface(radius:11))
        .contextMenu {
            Button("在访达中显示"){NSWorkspace.shared.activateFileViewerSelecting([leftovers ? a.moved ?? a.url:a.url])}
            Button("复制标识符"){NSPasteboard.general.clearContents();NSPasteboard.general.setString(a.key,forType:.string)}
            Button("查看关联文件"){expert=true;if !active {m.open(a,removed:leftovers)}}
        }
    }
    var networkIntro:some View {
        VStack(spacing:0){
            Text("查看哪些 App 声明了网络访问权限").font(.system(size:25,weight:.bold)).padding(.top,45)
            Spacer()
            HStack(spacing:54){
                VStack(spacing:7){
                    if list.isEmpty {Text("未检测到已声明网络权限的应用").foregroundColor(muted)}
                    ForEach(Array(list.prefix(7).enumerated()),id:\.element.token){i,a in
                        Button{networkList=true;m.open(a)} label:{
                            HStack{icon(a,34);Text(a.name).lineLimit(1);Spacer();Text(m.metadata[a.token]?.network.first ?? "").foregroundColor(sky);Image(systemName:"globe").foregroundColor(azure)}
                                .padding(.horizontal,10).frame(height:49).box(panel,10,i==3 ? sky:line)
                        }.opacity(1-Double(abs(3-i))*0.22)
                    }
                }.frame(maxWidth:325)
                VStack(alignment:.leading,spacing:22){
                    Label("查看允许建立传入连接的应用",systemImage:"arrow.down.left.square.fill")
                    Label("查看允许建立传出连接的应用",systemImage:"arrow.up.right.square.fill")
                    Label("所有分析均在本机完成",systemImage:"checkmark.shield.fill")
                    Text(tips[3]).font(.callout).foregroundColor(ink(0x287143)).padding(14).frame(maxWidth:.infinity,alignment:.leading).box(ink(0xf4f9f5),10,ink(0xe6f3e8))
                    Button{networkList=true} label:{Text("查看网络权限").font(.headline).foregroundColor(.white).frame(maxWidth:.infinity).frame(height:42).background(blue,in:RoundedRectangle(cornerRadius:11))}
                }.font(.system(size:14)).frame(maxWidth:412)
            }.padding(30)
            Spacer()
        }.frame(maxWidth:.infinity,maxHeight:.infinity).background(panel)
    }
    var welcome:some View {
        let key=leftovers ? -1:page
        let title=leftovers ? "残留文件":page==0 ? "卸载应用程序":sections[page]
        let descriptions=["选择应用程序。检查服务文件。\n完全卸载任何应用程序。","查看应用程序的更新来源，\n了解如何获取新版本","在您登录 Mac 时\n自动运行的程序和进程","查看应用程序声明的网络权限","使用浏览器、App 和系统进程添加功能或\n自定义体验的程序。"]
        return GeometryReader{geo in
            ZStack{
                VStack(spacing:5){
                    Text(title).font(.system(size:23,weight:.bold))
                    Text(leftovers ? "删除应用程序后\n残留的不需要的服务文件":descriptions[page]).font(.system(size:14)).lineSpacing(3).multilineTextAlignment(.center).foregroundColor(muted)
                }.frame(maxHeight:.infinity,alignment:.top).padding(.top,30)
                OverviewMotion(page:key).offset(y:22).scaleEffect(hover ? 0.94:1)
                if page==0 && !leftovers {
                    VStack(spacing:6){
                        Canvas {ctx,_ in
                            var p=Path()
                            p.move(to:CGPoint(x:9,y:1))
                            for (x,y) in [(25,1),(23,14),(31,14),(17,26),(3,14),(11,14)] {p.addLine(to:CGPoint(x:x,y:y))}
                            p.closeSubpath();ctx.fill(p,with:.color(azure))
                            var q=Path();q.move(to:CGPoint(x:1,y:21))
                            for (x,y) in [(1,31),(33,31),(33,21)] {q.addLine(to:CGPoint(x:x,y:y))}
                            ctx.stroke(q,with:.color(azure),lineWidth:2)
                        }.frame(width:34,height:34).offset(y:hover ? 5:0)
                        Text(hover ? "松开以检查应用程序":"拖放应用程序以快速卸载").foregroundColor(textBlue)
                    }.frame(maxWidth:.infinity).frame(height:89).background(ink(hover ? 0xd6efff:0xeefafd),in:RoundedRectangle(cornerRadius:11))
                    .overlay(RoundedRectangle(cornerRadius:11).stroke(azure.opacity(0.7),style:StrokeStyle(lineWidth:1,dash:[7,4])))
                    .padding(16).frame(maxHeight:.infinity,alignment:.bottom)
                } else {
                    HStack(spacing:3){Image(systemName:"chevron.left.2").font(.title2).foregroundColor(line);Text(leftovers ? "选择残留文件以检查并移除它们":"选择应用程序以查看详情").foregroundColor(muted)}
                        .padding(.bottom,27).frame(maxHeight:.infinity,alignment:.bottom)
                }
            }.frame(width:geo.size.width,height:geo.size.height).box(ink(0xfafcfe),11)
        }.padding(16).animation(fade,value:hover)
        .dropDestination(for:URL.self){urls,_ in
            guard let u=urls.first,let a=m.apps.first(where:{$0.id==u.path}) else {return false}
            navigate(0);m.open(a);return true
        } isTargeted:{hover=$0}
    }
    var toolbar:some View {
        HStack{
            Button{expert.toggle()} label:{
                HStack(spacing:6){
                    Capsule().fill(expert ? ink(0x297bff):ink(0xd8dadd)).frame(width:38,height:18)
                        .overlay(Capsule().fill(Color.white).frame(width:20,height:14).offset(x:expert ? 7:-7).animation(.easeOut(duration:0.15),value:expert))
                    Text("专家模式").font(.system(size:11,weight:.medium))
                }
            }.disabled(m.trashed).accessibilityValue(expert ? "开":"关")
            Spacer()
            if m.trashed {Button("保留其余数据"){navigate(0)}.foregroundColor(sky)}
            Button{help.toggle()} label:{Image(systemName:"questionmark.circle").font(.system(size:15))}.popover(isPresented:$help){
                Text("开启专家模式可逐项选择。选择整个目录时会包含其所有子项。点击路径可在访达中定位。清空废纸篓前可尝试放回。").frame(width:240).padding(18)
            }
            Button{m.open(nil)} label:{Image(systemName:"xmark.circle").font(.system(size:15))}.help("返回概览")
        }.padding(.horizontal,18).frame(height:54)
    }
    func pair(_ name:String,_ value:String)->some View {
        HStack(alignment:.top){Text(name).foregroundColor(muted);Spacer();Text(value).multilineTextAlignment(.trailing).textSelection(.enabled)}
    }
    func summary(_ a:Program)->some View {
        let compact=expert || m.trashed
        let n=m.metadata[a.token]?.size ?? m.sizes[a.id] ?? -1
        return HStack(spacing:13){
            if !compact {icon(a,142)}
            VStack(alignment:.leading,spacing:8){
                HStack{
                    if compact {icon(a,27,removed:m.trashed)}
                    Text(a.name).font(.system(size:15,weight:.semibold)).lineLimit(1)
                    Spacer()
                    Text(m.trashed ? "已移入废纸篓":n<0 ? "—":bytes(n)).font(.system(size:14,weight:.semibold)).help("应用大小优先使用 Spotlight 索引，文件树显示磁盘实际占用估算")
                }
                Divider()
                pair("应用与关联目录",m.scanning ? "正在扫描…":"\(m.entries.count) 项")
                pair("来源",m.metadata[a.token]?.source ?? "本机应用")
                path(m.trashed ? a.moved ?? a.url:a.url)
            }
        }.padding(compact ? 11:17).box(compact ? navy:ink(0xe1f0ff))
    }
    func module(_ a:Program)->some View {
        VStack(alignment:.leading,spacing:7){
            Text(sections[page]).font(.headline)
            Text(tips[page]).foregroundColor(muted)
            ForEach(m.metadata[a.token]?.labels(page) ?? [],id:\.self){v in Text(v).textSelection(.enabled)}
        }.frame(maxWidth:.infinity,alignment:.leading).padding(12).box()
    }
    func general(_ a:Program)->some View {
        VStack(alignment:.leading,spacing:12) {
            Text("通用").font(.headline)
            pair("版本",a.version)
            pair("标识符",a.key)
            pair("修改日期",m.metadata[a.token]?.date?.formatted() ?? "—")
            if let d=m.metadata[a.token]?.lastUsed {pair("上次打开日期",d.formatted())}
            if let d=m.metadata[a.token]?.created {pair("创建日期",d.formatted())}
            pair("状态",a.system ? "受保护，仅供查看":NSRunningApplication.runningApplications(withBundleIdentifier:a.key).isEmpty ? "未运行":"正在运行")
            Divider()
            HStack{Text("清理建议").font(.headline);Spacer();Button("查看关联文件"){expert=true}.foregroundColor(sky)}
            if a.system {Text("Apple 应用和轻卸自身仅供查看。").foregroundColor(muted)}
            else if m.entries.count<=1 {Text(m.scanning ? "正在查找关联文件…":"未发现可访问的关联文件").foregroundColor(muted)}
            else {
                ForEach(Array(Set(m.entries.filter{$0.kind != .app}.map{$0.note})).sorted(),id:\.self){note in
                    HStack(alignment:.top){Image(systemName:"info.circle").foregroundColor(sky);Text(note).foregroundColor(muted).fixedSize(horizontal:false,vertical:true)}
                }
            }
        }.padding(.vertical,4)
    }
    func path(_ u:URL)->some View {
        Button{NSWorkspace.shared.activateFileViewerSelecting([u])} label:{
            Text(short(u)).lineLimit(1).truncationMode(.middle).foregroundColor(muted).font(.system(size:11))
        }.help(u.path+" · 在访达中显示").contextMenu{Button("复制完整路径"){NSPasteboard.general.clearContents();NSPasteboard.general.setString(u.path,forType:.string)}}
    }
    func tree(_ a:Program)->some View {
        VStack(spacing:7){
            if !a.system {
                HStack{
                    Button("选择低风险项"){m.quick(false)}
                    Spacer()
                    Button(m.trashed ? "选择关联数据":"深度卸载"){m.quick(true)}
                    Button("清除选择"){m.selected=[]}
                }.foregroundColor(sky).padding(.vertical,3)
            }
            if m.scanning {ProgressView().controlSize(.small)}
            if !m.scanning && m.entries.isEmpty {Text("未发现可访问的关联文件").foregroundColor(muted)}
            ForEach(Kind.allCases,id:\.rawValue){k in
                let items=m.entries.filter{$0.kind==k}
                if !items.isEmpty { category(k,items,a) }
            }
        }
    }
    func category(_ k:Kind,_ items:[Entry],_ a:Program)->some View {
        let shut=collapsed.contains(k.rawValue)
        let checked=items.allSatisfy{m.selected.contains($0.id)}
        return VStack(spacing:0){
            HStack{
                if !a.system && !items[0].locked {
                    Check(on:checked,mixed:!checked && items.contains{m.selected.contains($0.id)},title:k.title){
                        for e in items where m.selected.contains(e.id)==checked {m.toggle(e)}
                    }
                }
                Button{if !collapsed.insert(k.rawValue).inserted {collapsed.remove(k.rawValue)}} label:{
                    HStack{Image(systemName:shut ? "chevron.right":"chevron.down").font(.caption);Text(k == .app ? "可执行文件":k.title).fontWeight(.medium);Spacer();Text("\(items.count) 项").foregroundColor(muted)}.contentShape(Rectangle())
                }
            }.padding(.horizontal,10).frame(height:29).background(ink(0xe6f0fc),in:RoundedRectangle(cornerRadius:5))
            if !shut {
                ForEach(items){e in
                    HStack(spacing:9){
                        if a.system || e.locked {Image(systemName:"lock.fill").foregroundColor(muted)}
                        else {Check(on:m.selected.contains(e.id),title:e.url.lastPathComponent){m.toggle(e)}}
                        fileRow(e)
                    }.padding(.leading,24).padding(.trailing,10).padding(.vertical,6).modifier(HoverSurface(radius:5))
                }
            }
        }
    }
    func fileRow(_ e:Entry)->some View {
        HStack(spacing:9){
            Image(nsImage:NSWorkspace.shared.icon(forFile:e.id)).resizable().frame(width:26,height:26)
            VStack(alignment:.leading,spacing:3){
                Text(e.url.lastPathComponent).lineLimit(1).truncationMode(.middle)
                path(e.url)
                if e.kind != .app {
                    let safe=e.kind.low && !e.note.hasPrefix("仅按名称") && m.current?.key != "com.spotify.client"
                    Text((safe ? "低风险 · ":"")+e.note).font(.system(size:10)).foregroundColor(safe ? ink(0x11856b):ink(0x955812)).fixedSize(horizontal:false,vertical:true)
                }
            }
            Spacer(minLength:2)
            VStack(alignment:.trailing,spacing:2){
                Text(m.sizes[e.id].map{$0<0 ? "未知":bytes($0)} ?? "计算中").font(.system(size:11)).fixedSize()
                if e.kind == .app {Text("磁盘占用").font(.system(size:10)).foregroundColor(muted)}
            }
        }
    }
    var allowed:Bool {!m.updating && m.current?.system==false && !m.scanning && !m.busy && (!expert && !m.trashed || !m.selected.isEmpty)}
    var stats:some View {
        HStack(spacing:10){
            let pieces=m.total.split(separator:" ")
            Text(pieces.dropLast().joined(separator:" ")).font(.system(size:24,weight:.semibold)).minimumScaleFactor(0.65).lineLimit(1)
            VStack(alignment:.leading,spacing:1){Text(String(pieces.last ?? "")).bold();Text("已选择").foregroundColor(muted)}.font(.system(size:10))
            Divider().frame(height:30)
            Text("\(m.selected.count)").font(.system(size:24,weight:.semibold))
            VStack(alignment:.leading,spacing:1){Text("项目").bold();Text("已选择").foregroundColor(muted)}.font(.system(size:10))
        }
    }
    var footer:some View {
        HStack{
            if !m.selected.isEmpty && expert {stats}

            Spacer()
            if m.busy {ProgressView().controlSize(.small)}
            Button(m.current==nil && page>0 ? ["卸载","更新","禁用","查看","移除"][page] : expert ? "移除":"卸载"){
                if !expert && !m.trashed {m.quick(true)}
                if !m.chosen.isEmpty {m.review=true}
            }.buttonStyle(Action(enabled:allowed)).disabled(!allowed)
        }.padding(.horizontal,16).frame(height:72).overlay(alignment:.top){Rectangle().fill(line).frame(height:1)}
    }
    var confirmation:some View {
        VStack(spacing:0){
            Text("检查并确认移除所选项目").font(.system(size:16,weight:.semibold)).frame(height:54)
            VStack(spacing:0){
                HStack{Text(m.current?.name ?? "").bold();Spacer();Text(m.total)}.padding(13).background(ink(0xd4e9ff))
                ScrollView{
                    VStack(alignment:.leading,spacing:16){
                        ForEach(m.chosen){e in fileRow(e)}
                    }.padding(16)
                }
            }.box().clipShape(RoundedRectangle(cornerRadius:10)).padding(.horizontal,17)
            Text("请先退出应用并备份重要资料。所选文件将移到废纸篓。").foregroundColor(muted).padding(12)
            Divider()
            HStack{
                Button("取消"){m.review=false}.keyboardShortcut(.cancelAction).frame(width:135,height:40).box(panel,10,sky)
                Spacer();stats;Spacer()
                Button{m.execute()} label:{Label("移到废纸篓",systemImage:"trash")}.buttonStyle(Action(enabled:true))
            }.padding(16)
        }.frame(width:740,height:490).background(panel).foregroundColor(textBlue).buttonStyle(.plain)
    }
}
