import AppKit
let all=installed()
print("inventory",all.count,"user",all.filter{!$0.system}.count)
for a in all where ["com.google.Chrome","com.microsoft.VSCode","com.openai.chat"].contains(a.key) {print(a.key,scan(a,peers:all).map{$0.kind.title})}
let uuid=UUID().uuidString
let temp=fm.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(uuid)
let key="local.test."+uuid
let appURL=temp.appendingPathComponent(uuid+".app")
func directory(_ u:URL) throws {try fm.createDirectory(at:u,withIntermediateDirectories:true)}
try directory(appURL.appendingPathComponent("Contents"))
defer {try? fm.removeItem(at:temp)}
try PropertyListSerialization.data(fromPropertyList:["CFBundleIdentifier":key],format:.xml,options:0).write(to:appURL.appendingPathComponent("Contents/Info.plist"))
let a=Program(appURL)!
for path in ["Caches/"+key,"Containers/"+key+"/Data/Library/Caches","Application Support/"+key,"Caches/"+key+".extra"] {try directory(temp.appendingPathComponent(path))}
try directory(temp.appendingPathComponent("Logs"))
try fm.createSymbolicLink(at:temp.appendingPathComponent("Logs/"+key),withDestinationURL:temp)
let found=scan(a,peers:[],root:temp)
print("fixture",found.map{$0.kind.title})
precondition(found.count==5)
let m=Model()
m.current=a;m.entries=found;m.quick(false)
precondition(m.chosen.count==2)
m.quick(true)
precondition(m.chosen.count==4 && m.chosen.contains{$0.kind == .container})
precondition(validate(a,[found[0]],trashed:false,peers:[]))
let moved=temp.appendingPathComponent("new.app")
try fm.moveItem(at:appURL,to:moved)
precondition(!wasTrashed(a) && !validate(a,[found[0]],trashed:false,peers:[]))
try fm.moveItem(at:moved,to:appURL)
var trash:NSURL?
try fm.trashItem(at:appURL,resultingItemURL:&trash)
defer {if let u=trash as URL?,identity(u)==a.token {try? fm.removeItem(at:u)}}
print("trash detection",wasTrashed(a),"file ref",a.moved != nil)
if !wasTrashed(a){exit(2)}
print("PASS")
