import SwiftUI

private struct PreviewTime:EnvironmentKey {static let defaultValue:Double?=nil}
extension EnvironmentValues {
    var previewTime:Double? {
        get {self[PreviewTime.self]}
        set {self[PreviewTime.self]=newValue}
    }
}
let azure=ink(0x439ff9), mist=ink(0xd9ebfd)
private func progress(_ t:Double,_ start:Double,_ length:Double)->Double {
    let u=min(1,max(0,(t-start)/length))
    return u*u*(3-2*u)
}
struct OverviewMotion:View {
    let page:Int
    @Environment(\.accessibilityReduceMotion) var reduced
    @Environment(\.previewTime) var preview
    @State private var started=Date()
    @State private var visible=true
    var body:some View {
        TimelineView(.animation(minimumInterval:1/30,paused:reduced || !visible || preview != nil)){context in
            let t=preview ?? (reduced ? 3:max(0,context.date.timeIntervalSince(started)))
            let intro=page==1 ? progress(t,0.015,0.38):1
            let show=page==1 ? progress(t,0.24,0.22):1
            ZStack{
                RoundedRectangle(cornerRadius:46,style:.continuous).fill(mist).frame(width:175,height:175).scaleEffect(intro)
                ZStack{
                    if page == 2 {Rocket(t:t)}
                    else if page == 4 {ExtensionsArt(t:t)}
                    else if page == 1 {RefreshArt(t:t)}
                    else if page == -1 {Image(systemName:"folder.badge.minus").font(.system(size:92)).foregroundColor(azure).offset(y:4*sin(t*3))}
                    else {ArchiveArt()}
                    if page==0 || page==1 || page == -1 {
                        ForEach(0..<4){i in
                            let p=t*2.75+Double(i)*1.8
                            let d=[10.0,19,16,11][i]
                            Circle().fill(i%2==0 ? azure:ink(0xb0cff2)).frame(width:d,height:d)
                                .offset(x:[-99.0,-96,101,99][i]+3*cos(p),y:[-30.0,23,-29,17][i]+5*sin(p))
                        }
                    }
                }.scaleEffect(show).opacity(show)
            }.frame(width:344,height:270)
        }.onAppear{started=Date()}
        .onReceive(NotificationCenter.default.publisher(for:NSWindow.didChangeOcclusionStateNotification)){n in
            if let w=n.object as? NSWindow,w.title=="轻驭" {visible=w.occlusionState.contains(.visible)}
        }
    }
}
private struct ArchiveArt:View {
    var body:some View {
        ZStack{
            Path {p in
                p.move(to:.init(x:1,y:63));p.addLine(to:.init(x:30,y:9))
                p.addQuadCurve(to:.init(x:35,y:7),control:.init(x:31,y:7))
                p.addLine(to:.init(x:109,y:7));p.addQuadCurve(to:.init(x:114,y:10),control:.init(x:113,y:7))
                p.addLine(to:.init(x:143,y:63));p.addLine(to:.init(x:143,y:111));p.addLine(to:.init(x:1,y:111));p.closeSubpath()
            }.fill(LinearGradient(colors:[ink(0x99add0),ink(0x7385ad)],startPoint:.top,endPoint:.bottom))
            ForEach(0..<4){i in
                RoundedRectangle(cornerRadius:4).fill(LinearGradient(colors:[ink(0xf5f7ff),ink(0xdce5f4)],startPoint:.top,endPoint:.bottom))
                    .frame(width:[52.0,77,92,110][i],height:42).shadow(color:ink(0x637caa).opacity(0.28),radius:1,y:-1)
                    .offset(y:[-38.0,-25,-10,6][i])
            }
            let pocket=Path {p in
                p.move(to:.init(x:1,y:63));p.addLine(to:.init(x:36,y:63))
                p.addCurve(to:.init(x:57,y:83),control1:.init(x:52,y:63),control2:.init(x:40,y:83))
                p.addLine(to:.init(x:87,y:83))
                p.addCurve(to:.init(x:108,y:63),control1:.init(x:104,y:83),control2:.init(x:92,y:63))
                p.addLine(to:.init(x:143,y:63));p.addLine(to:.init(x:143,y:126))
                p.addQuadCurve(to:.init(x:128,y:141),control:.init(x:143,y:141))
                p.addLine(to:.init(x:16,y:141));p.addQuadCurve(to:.init(x:1,y:126),control:.init(x:1,y:141));p.closeSubpath()
            }
            pocket.fill(LinearGradient(colors:[.white,ink(0xe5ebf2)],startPoint:.top,endPoint:.bottom))
            pocket.stroke(ink(0x9bafcf),lineWidth:0.85)
            NavGlyph(index:0,active:true).scaleEffect(1.6).colorMultiply(ink(0x36a0ff)).offset(y:41)
        }.frame(width:144,height:144).offset(y:4)
    }
}
private struct RefreshArt:View {
    let t:Double
    var body:some View {
        let u=t.truncatingRemainder(dividingBy:3.5)
        let angle=720*progress(u,0.68,1.58)
        return ZStack{
            ForEach(0..<2){i in
                Path{p in
                    p.addArc(center:CGPoint(x:60,y:60),radius:45,startAngle:.degrees(18),endAngle:.degrees(164),clockwise:false)
                }.stroke(i==0 ? azure:ink(0xb5ddff),style:StrokeStyle(lineWidth:22,lineCap:.round))
                .overlay(Path{p in p.move(to:.init(x:15,y:47));p.addLine(to:.init(x:-4,y:77));p.addLine(to:.init(x:34,y:77));p.closeSubpath()}.fill(i==0 ? azure:ink(0xb5ddff)))
                .rotationEffect(.degrees(Double(i)*180))
            }
        }.frame(width:120,height:120).rotationEffect(.degrees(angle))
    }
}
private struct Rocket:View {
    let t:Double
    var body:some View {
        let phase=sin(t*3)
        return ZStack {
            ForEach(0..<6){i in
                Image(systemName:"sparkle").foregroundColor(azure).font(.system(size:Double(6+i)))
                    .offset(x:[-75.0,-49,-24,16,65,43][i],y:[-42.0,-65,-90,-61,-25,44][i])
            }
            ForEach(0..<2){i in
                Image(systemName:"cloud.fill").resizable().frame(width:i==0 ? 75:134,height:i==0 ? 48:82)
                    .foregroundStyle(LinearGradient(colors:[.white,ink(0xe6ecf4)],startPoint:.top,endPoint:.bottom))
                    .shadow(color:ink(0x7c9cb1).opacity(0.32),radius:10,y:9)
                    .offset(x:i==0 ? -107+6*phase:111-5*phase,y:i==0 ? -86:59)
            }
            ZStack{
                RoundedRectangle(cornerRadius:12).fill(azure).frame(width:132,height:55).offset(y:28)
                Capsule().fill(ink(0xb6dafa)).frame(width:48,height:17).offset(y:59)
                Path{p in
                    p.move(to:.init(x:78,y:9))
                    p.addCurve(to:.init(x:110,y:118),control1:.init(x:115,y:40),control2:.init(x:126,y:77))
                    p.addQuadCurve(to:.init(x:46,y:118),control:.init(x:78,y:131))
                    p.addCurve(to:.init(x:78,y:9),control1:.init(x:30,y:77),control2:.init(x:41,y:40))
                }.fill(LinearGradient(colors:[.white,ink(0xeaf0f7)],startPoint:.top,endPoint:.bottom))
                Circle().fill(azure).frame(width:32,height:32).offset(y:-9)
                Capsule().fill(azure).frame(width:19,height:24+7*phase).offset(y:91)
            }.frame(width:156,height:136).rotationEffect(.degrees(45)).shadow(color:ink(0x52728e).opacity(0.25),radius:11,y:12)
            .offset(x:6*phase,y:-6*phase)
        }
    }
}
private struct ExtensionsArt:View {
    let t:Double
    var body:some View {
        ZStack{
            ForEach(0..<11){i in
                let a=Double(i)*2*Double.pi/11+t*0.12
                Image(systemName:i%3==0 ? "circle.fill":"point.3.connected.trianglepath.dotted").font(.system(size:i%3==0 ? 6:14))
                    .foregroundColor(azure.opacity(i%2==0 ? 1:0.45)).rotationEffect(.radians(t+a)).offset(x:105*cos(a),y:97*sin(a))
            }
            VStack(spacing:0){
                HStack(spacing:3){ForEach(0..<3){_ in Circle().fill(.white).frame(width:4,height:4)};Spacer()}.padding(6).background(ink(0x91a6c6))
                VStack(alignment:.leading,spacing:8){
                    ForEach(0..<5){i in
                        HStack{Capsule().fill(i==0 ? textBlue:azure).frame(width:i==0 ? 62:23,height:3);if i>0 {Capsule().fill(line).frame(width:47,height:3)};Spacer()}
                    }
                }.padding(11).background(.white)
            }.frame(width:116).clipShape(RoundedRectangle(cornerRadius:6))
            Image(systemName:"puzzlepiece.extension.fill").font(.system(size:32)).foregroundColor(.white).frame(width:64,height:64).background(azure,in:Circle()).shadow(color:sky.opacity(0.35),radius:8,y:6).offset(x:45,y:31)
        }
    }
}
