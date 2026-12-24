import AppKit
let store=Upgrade.store(" 12345  Two Words  (1.1 -> 1.2)\n999 Other (1 -> 2)",apps:[])
let casks=try Upgrade.brew(#"{"casks":[{"name":"example-a","installed_versions":["1"],"current_version":"2"},{"name":"example-b","installed_versions":["1"],"current_version":"3","pinned":true}]}"#)
precondition(store.count==2 && store[0].detail=="1.1 → 1.2" && casks.count==1)
var commands=[[String]]()
let record:Command={path,args in commands.append([path]+args);return ""}
if executable("mas") != nil {
    try Upgrade.apply([store[0]],run:record)
    precondition(commands.last!.last!.contains("update 12345\"") && !commands.last!.last!.contains("999"))
}
if executable("brew") != nil {
    try Upgrade.apply(casks,run:record)
    precondition(commands.last!.last=="example-a")
}
for input in [[],[store[0],casks[0]],[Managed(type:.store,key:"1;bad",name:"",group:"",detail:"")]] {
    do {try Upgrade.apply(input,run:record);fatalError("invalid batch accepted")}catch{}
}
precondition(!Upgrade.valid("--all") && !Upgrade.valid("../x"))
precondition(Plugins.classify("com.apple.widgetkit-extension","appex")=="小组件")
precondition(Plugins.classify("com.apple.Safari.web-extension","appex")=="Safari 浏览器扩展")
let apps=installed()
let ext=Plugins.scan(apps)
let agents=try Startup.agents()
let login=try Startup.items(Startup.loginList())
if let row=agents.first {
    var state=true
    let mock:Command={_,args in
        if args.first=="print-disabled" {return "\""+row.key+"\" => "+(state ? "enabled":"disabled")}
        if args.first=="disable" || args.first=="enable" {
            precondition(args.last==Startup.domain+"/"+row.key)
            state=args.first=="enable"
        }
        return ""
    }
    try Startup.setAgent(row,false,run:mock);precondition(!state)
    try Startup.setAgent(row,true,run:mock);precondition(state)
}
print("PASS",login.count,agents.count,ext.count,ext.filter{$0.group=="小组件"}.count)
