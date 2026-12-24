import SwiftUI
final class Delegate:NSObject,NSApplicationDelegate,NSWindowDelegate {
    let model=Model()
    var window:NSWindow!
    var status:NSStatusItem!
    func applicationDidFinishLaunching(_ notification:Notification) {
        window=NSWindow(contentRect:NSRect(x:0,y:0,width:1008,height:622),styleMask:[.titled,.closable,.miniaturizable,.resizable,.fullSizeContentView],backing:.buffered,defer:false)
        window.title="轻驭";window.isReleasedWhenClosed=false;window.delegate=self
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent=true
        for button in [NSWindow.ButtonType.closeButton,.miniaturizeButton,.zoomButton] {window.standardWindowButton(button)?.isHidden=true}
        window.isMovableByWindowBackground=true
        window.contentView=NSHostingView(rootView:Panel(m:model))
        window.setContentSize(NSSize(width:1008,height:622));window.center()
        window.setFrameAutosaveName("ThreeColumn21")
        let menu=NSMenu(),app=NSMenu()
        app.addItem(withTitle:"显示轻驭",action:#selector(show),keyEquivalent:"0").target=self
        app.addItem(withTitle:"关闭窗口",action:#selector(NSWindow.performClose(_:)),keyEquivalent:"w")
        app.addItem(withTitle:"退出轻驭",action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q")
        menu.addItem(withTitle:"",action:nil,keyEquivalent:"").submenu=app
        let edit=NSMenu(title:"编辑")
        for (t,s,k) in [("剪切","cut:","x"),("复制","copy:","c"),("粘贴","paste:","v"),("全选","selectAll:","a")] {edit.addItem(withTitle:t,action:Selector(s),keyEquivalent:k)}
        menu.addItem(withTitle:"",action:nil,keyEquivalent:"").submenu=edit;NSApp.mainMenu=menu
        status=NSStatusBar.system.statusItem(withLength:NSStatusItem.squareLength)
        status.button?.image=NSImage(systemSymbolName:"trash.circle",accessibilityDescription:"轻驭")
        status.menu=app.copy() as? NSMenu
        model.front={ [weak self] in self?.show()}
        show();model.refresh()
        Timer.scheduledTimer(withTimeInterval:2,repeats:true){ [weak self] _ in self?.model.poll() }
    }
    @objc func show(){NSApp.setActivationPolicy(.regular);window.makeKeyAndOrderFront(nil);window.makeFirstResponder(nil);NSApp.activate(ignoringOtherApps:true)}
    func windowWillClose(_ notification:Notification){NSApp.setActivationPolicy(.accessory)}
    func applicationShouldHandleReopen(_ sender:NSApplication,hasVisibleWindows flag:Bool)->Bool {show();return true}
    func applicationShouldTerminateAfterLastWindowClosed(_ sender:NSApplication)->Bool {false}
}
let delegate=Delegate()
let app=NSApplication.shared
app.delegate=delegate
app.run()
