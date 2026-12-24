import SwiftUI

func wasTrashed(_ a:Program)->Bool {
    if let u=a.moved, inTrash(u), identity(u)==a.token {return true}
    let dir=home.appendingPathComponent(".Trash")
    return identity(dir.appendingPathComponent(a.url.lastPathComponent))==a.token
}
func validate(_ a:Program, _ items:[Entry], trashed:Bool, peers:[Program]) -> Bool {
    guard !a.system, !items.isEmpty, trashed ? (wasTrashed(a) && !fm.fileExists(atPath:a.id)) : Program(a.url)?.token==a.token && Program(a.url)?.key==a.key else {return false}
    let fresh=scan(a,peers:peers,trashed:trashed)
    return items.allSatisfy { item in
        !item.locked && !items.contains{item.overlaps($0.id)} &&
        fresh.contains{$0.id==item.id && $0.kind==item.kind && $0.token==item.token}
    }
}
final class Model:ObservableObject {
    @Published var apps=[Program]()
    @Published var remains=[Program]()
    @Published var metadata=[String:AppInfo]()
    @Published var current:Program?
    @Published var entries=[Entry]()
    @Published var selected=Set<String>()
    @Published var sizes=[String:Int64]()
    @Published var filter=0
    @Published var query=""
    @Published var loading=false
    @Published var scanning=false
    @Published var busy=false
    @Published var updating=false
    @Published var review=false
    @Published var trashed=false
    @Published var watching = !UserDefaults.standard.bool(forKey:"off") {
        didSet { UserDefaults.standard.set(!watching,forKey:"off"); if !watching {pending=[]} }
    }
    var pending=[Program]()
    var front:()->Void={}
    private var task:BlockOperation?
    private var revision=UUID()
    private var polling=false
    private var tick=0
    private var prompting=false
    var visible:[Program] {
        apps.filter{(filter==0 || (filter==1 ? !$0.system : $0.system)) && (query.isEmpty || $0.name.localizedCaseInsensitiveContains(query) || $0.key.localizedCaseInsensitiveContains(query))}
    }
    var chosen:[Entry] {entries.filter{selected.contains($0.id)}}
    var total:String {
        let n=chosen.compactMap{sizes[$0.id]}.filter{$0>=0}
        return (n.count<selected.count ? "≥ " : "") + bytes(n.reduce(0,+))
    }
    func refresh(reset:Bool=false) {
        guard !updating && !loading && !busy else {return}
        loading=true
        DispatchQueue.global(qos:.utility).async {
            let found=installed()
            DispatchQueue.main.async {
                self.loading=false
                guard !self.updating && !self.busy && !self.review else {return}
                if self.watching {
                    for old in self.apps where !old.system && !found.contains(where:{$0.id==old.id}) && wasTrashed(old) {self.enqueue(old)}
                }
                self.apps=found
                self.index(found,reset:reset)
                if self.trashed && !reset, let a=self.current,wasTrashed(a),!found.contains(where:{$0.id==a.id}) {return}
                let match=found.first{$0.id==self.current?.id}
                if reset || match?.token != self.current?.token || self.current==nil {
                    self.open(match)
                }
            }
        }
    }
    func syncFilter() {
        guard !trashed && !busy && !review else {return}
        if !visible.contains(where:{$0.id==current?.id}) {open(visible.first)}
    }
    func open(_ app:Program?,removed:Bool=false,selectAll:Bool=false) {
        revision=UUID()
        task?.cancel()
        current=app;trashed=removed;selected=[];sizes=[:];entries=[];scanning=false
        guard let a=app else {return}
        scanning=true
        let rev=UUID(), list=apps
        revision=rev
        let op=BlockOperation()
        op.addExecutionBlock { [weak op] in
            let items=scan(a,peers:list,trashed:removed)
            DispatchQueue.main.async {
                guard self.revision==rev else {return}
                self.entries=items;self.scanning=false
                if selectAll && !a.system {self.quick(true)}
            }
            for e in items.reversed() {
                if op?.isCancelled != false {return}
                let n=measure(e.url){op?.isCancelled != false} ?? -1
                DispatchQueue.main.async {if self.revision==rev {self.sizes[e.id]=n}}
            }
        }
        task=op
        DispatchQueue.global(qos:.utility).async {op.start()}
    }
    func toggle(_ item:Entry) {
        if selected.remove(item.id)==nil {
            selected=selected.filter{!item.overlaps($0)}
            selected.insert(item.id)
        }
    }
    func quick(_ deep:Bool) {
        selected=[]
        for e in entries.sorted(by:{$0.id.count > $1.id.count}) where !e.locked && !e.note.hasPrefix("仅按名称") {
            if deep || (e.kind.low && current?.key != "com.spotify.client") {toggle(e)}
        }
    }
    func enqueue(_ a:Program) {
        if !remains.contains(where:{$0.token==a.token}) {remains.append(a)}
        if !pending.contains(where:{$0.token==a.token}) {pending.append(a)}
    }
    func poll() {
        guard !updating && watching && !busy && !review && !prompting && !polling && !loading else {return}
        if !pending.isEmpty && !trashed {
            let a=pending.removeFirst()
            guard wasTrashed(a),!fm.fileExists(atPath:a.id) else {return}
            prompting=true
            let alert=NSAlert()
            alert.messageText="要深度卸载「\(a.name)」吗？"
            alert.informativeText="应用已移到废纸篓。你可以逐项查看并选择要清理的数据，或保留全部数据。"
            if let u=a.moved {alert.icon=NSWorkspace.shared.icon(forFile:u.path)}
            alert.addButton(withTitle:"查看并选择数据")
            alert.addButton(withTitle:"保留数据").keyEquivalent="\u{1b}"
            NSApp.activate(ignoringOtherApps:true)
            if alert.runModal() == .alertFirstButtonReturn {
                front();open(a,removed:true)
            }
            prompting=false
            return
        }
        tick+=1
        if tick%20==0 {refresh();return}
        let list=apps.filter{!$0.system}
        polling=true
        DispatchQueue.global(qos:.utility).async {
            let missing=list.filter{!fm.fileExists(atPath:$0.id)}
            let trash=missing.filter(wasTrashed)
            DispatchQueue.main.async {
                self.polling=false
                guard !self.updating && !self.busy && self.watching && !self.review else {return}
                for a in trash where self.apps.contains(where:{$0.token==a.token}) {self.enqueue(a)}
                if !missing.isEmpty {self.refresh()}
            }
        }
    }
    func report(_ title:String,_ message:String) {
        let alert=NSAlert();alert.messageText=title;alert.informativeText=message
        alert.addButton(withTitle:"好");alert.runModal()
    }
    func execute() {
        guard !updating,let a=current,!busy else {return}
        let items=chosen,removed=trashed
        review=false;busy=true;task?.cancel()
        DispatchQueue.global(qos:.userInitiated).async {
            let ok=validate(a,items,trashed:removed,peers:installed())
            DispatchQueue.main.async {
                guard ok,NSRunningApplication.runningApplications(withBundleIdentifier:a.key).isEmpty else {
                    self.busy=false
                    self.report("未移动任何文件",ok ? "请先退出「\(a.name)」，再重试。":"应用或数据位置已变化，请刷新后重新选择。")
                    self.refresh(reset:true);return
                }
                var done=0, errors=[String]()
                for e in items {
                    do {
                        guard identity(e.url)==e.token, e.url.resolvingSymlinksInPath().path==e.id else {throw CocoaError(.fileReadUnknown)}
                        try fm.trashItem(at:e.url,resultingItemURL:nil)
                        done+=1
                    } catch {
                        errors.append(short(e.url)+"  "+error.localizedDescription)
                        if e.kind == .app {break}
                    }
                }
                if items.contains(where:{$0.kind == .app}) && done>0 {
                    self.apps.removeAll{$0.token==a.token};self.pending.removeAll{$0.token==a.token}
                }
                self.selected=[];self.busy=false
                self.report("已移到废纸篓 \(done) / \(items.count) 项",errors.isEmpty ? "清空废纸篓后才会释放空间。":errors.joined(separator:"\n"))
                self.refresh(reset:true)
            }
        }
    }
}
