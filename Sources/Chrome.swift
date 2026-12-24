import SwiftUI

struct HoverSurface:ViewModifier {
    @State private var over=false
    let radius:CGFloat
    func body(content:Content)->some View {
        content.background(azure.opacity(over ? 0.12:0),in:RoundedRectangle(cornerRadius:radius))
            .onHover{over=$0}.animation(.easeOut(duration:0.11),value:over)
    }
}
struct WindowLights:View {
    @State private var over=false
    var body:some View {
        HStack(spacing:8){
            ForEach(0..<3){i in
                Button{
                    guard let w=NSApp.keyWindow else {return}
                    if i==0 {w.performClose(nil)} else if i==1 {w.miniaturize(nil)} else {w.toggleFullScreen(nil)}
                } label:{
                    Circle().fill(ink([0xff5f57,0xeac039,0x49bf39][i])).frame(width:12,height:12)
                        .overlay(Image(systemName:["xmark","minus","arrow.up.left.and.arrow.down.right"][i]).font(.system(size:8,weight:.heavy)).foregroundColor(.black.opacity(over ? 0.65:0)))
                }.accessibilityLabel(["关闭","最小化","切换全屏"][i])
            }
        }.onHover{over=$0}
    }
}
struct NavGlyph:View {
    let index:Int
    let active:Bool
    var body:some View {
        ZStack{
            if index==0 {
                Canvas {ctx,_ in
                    func bar(_ x:CGFloat,_ y:CGFloat,_ u:CGFloat,_ v:CGFloat,_ color:Color) {
                        var path=Path();path.move(to:CGPoint(x:x,y:y));path.addLine(to:CGPoint(x:u,y:v))
                        ctx.stroke(path,with:.color(color),style:StrokeStyle(lineWidth:3.1,lineCap:.round))
                    }
                    bar(4,19,13,3,ink(0xbbdcfa))
                    bar(2,14,20,14,ink(0xd4e8ff))
                    bar(10,3,19,19,ink(0x6aacf0))
                }
            } else if index==2 {
                Canvas {ctx,_ in
                    var p=Path();p.move(to:CGPoint(x:7,y:10));p.addQuadCurve(to:CGPoint(x:21,y:1),control:CGPoint(x:13,y:1));p.addQuadCurve(to:CGPoint(x:12,y:15),control:CGPoint(x:21,y:9))
                    for (x,y) in [(12,19),(8,22),(8,16),(6,14),(0,14),(3,10)] {p.addLine(to:CGPoint(x:x,y:y))}
                    p.closeSubpath();ctx.fill(p,with:.color(ink(0xa3caff)))
                    ctx.fill(Path(ellipseIn:CGRect(x:13,y:5,width:4,height:4)),with:.color(navy))
                    ctx.fill(Path(ellipseIn:CGRect(x:3,y:16,width:3,height:4)),with:.color(sky))
                }
            } else {
                Image(systemName:["","arrow.triangle.2.circlepath","","globe","puzzlepiece.extension.fill"][index]).font(.system(size:20,weight:.semibold)).symbolRenderingMode(.hierarchical)
            }
        }.frame(width:22,height:22).foregroundColor(active ? .white:ink(0xa3caff)).opacity(active ? 1:0.78)
    }
}
struct Check:View {
    let on:Bool
    var mixed=false
    let title:String
    let action:()->Void
    var body:some View {
        Button(action:action){
            RoundedRectangle(cornerRadius:4).fill(on || mixed ? ink(0x387be9):ink(0xffffff))
                .overlay(RoundedRectangle(cornerRadius:4).stroke(on || mixed ? ink(0x4a8efa):ink(0x86bfff)))
                .overlay(Image(systemName:mixed ? "minus":"checkmark").foregroundColor(.white).font(.system(size:10,weight:.bold)).opacity(on || mixed ? 1:0))
                .frame(width:14,height:14).padding(2).contentShape(Rectangle())
        }.accessibilityLabel(title).accessibilityValue(mixed ? "部分选择":on ? "已选择":"未选择")
    }
}
