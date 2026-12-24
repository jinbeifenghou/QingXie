import AppKit
func draw(_ size:Int,_ file:String) {
    let rep=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:size,pixelsHigh:size,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current=NSGraphicsContext(bitmapImageRep:rep)
    let scale=CGFloat(size)/1024
    NSGraphicsContext.current!.cgContext.scaleBy(x:scale,y:scale)
    let ctx=NSGraphicsContext.current!.cgContext
    ctx.translateBy(x:0,y:1024)
    ctx.scaleBy(x:1,y:-1)
    func color(_ h:Int,_ alpha:CGFloat=1)->NSColor {
        NSColor(srgbRed:CGFloat(h>>16)/255,green:CGFloat(h>>8&255)/255,blue:CGFloat(h&255)/255,alpha:alpha)
    }
    func gradient(_ path:NSBezierPath,_ colors:[Int],_ angle:CGFloat=90) {
        NSGradient(colors:colors.map{color($0)})!.draw(in:path,angle:angle)
    }
    func shadow(_ radius:CGFloat,_ offset:CGFloat,_ alpha:CGFloat) {
        ctx.setShadow(offset:CGSize(width:0,height:-offset*scale),blur:radius*scale,color:color(0x001555,alpha).cgColor)
    }
    let box=NSBezierPath(roundedRect:NSRect(x:100,y:102,width:824,height:824),xRadius:193,yRadius:193)
    ctx.saveGState()
    shadow(22,14,0.27)
    color(0x163edb).setFill();box.fill()
    ctx.restoreGState()
    box.addClip()
    gradient(box,[0x398dff,0x123eaa,0x071a69],83)
    color(0x98eaff,0.65).setStroke();box.lineWidth=12;box.stroke()
    func card(_ x:CGFloat,_ y:CGFloat,_ angle:CGFloat,_ colors:[Int]) {
        ctx.saveGState()
        ctx.translateBy(x:x,y:y)
        ctx.rotate(by:angle * .pi/180)
        let p=NSBezierPath(roundedRect:NSRect(x:-205,y:0,width:410,height:430),xRadius:84,yRadius:84)
        shadow(25,4,0.5)
        color(colors[0]).setFill();p.fill()
        ctx.setShadow(offset:.zero,blur:0,color:nil)
        gradient(p,colors,70)
        color(0xffffff,0.4).setStroke();p.lineWidth=4;p.stroke()
        ctx.restoreGState()
    }
    card(355,158,-9,[0x7dfff7,0x00c4fa,0x0095ef])
    card(670,181,8,[0xff859e,0xff3978,0xe70e67])
    card(512,216,-1,[0xffeb88,0xffb427,0xff8723])
    let face=NSBezierPath(rect:NSRect(x:98,y:291,width:828,height:640))
    ctx.saveGState()
    shadow(22,-8,0.33)
    color(0x2057f7).setFill();face.fill()
    ctx.restoreGState()
    gradient(face,[0x56c6ff,0x2489ff,0x225bfc,0x143bd5],68)
    color(0xb5edff,0.85).setFill()
    NSBezierPath(rect:NSRect(x:100,y:291,width:824,height:7)).fill()
    color(0xb4edff,0.34).setStroke();box.lineWidth=10;box.stroke()
    // One folded ribbon repeated around the center of the front pocket.
    ctx.translateBy(x:512,y:607)
    if size<=32 {ctx.scaleBy(x:1.06,y:1.06)}
    ctx.translateBy(x:-512,y:-607)
    let arrow=NSBezierPath()
    arrow.move(to:NSPoint(x:379,y:454))
    arrow.line(to:NSPoint(x:414,y:393))
    arrow.curve(to:NSPoint(x:460,y:366),controlPoint1:NSPoint(x:425,y:374),controlPoint2:NSPoint(x:440,y:366))
    arrow.line(to:NSPoint(x:564,y:366))
    arrow.curve(to:NSPoint(x:610,y:393),controlPoint1:NSPoint(x:586,y:366),controlPoint2:NSPoint(x:599,y:374))
    for (x,y) in [(651,464),(700,436),(645,570),(501,551),(553,521),(512,450),(478,510)] {
        arrow.line(to:NSPoint(x:x,y:y))
    }
    arrow.close()
    arrow.lineJoinStyle = .round;arrow.lineWidth=10
    for _ in 0..<3 {
        ctx.saveGState()
        shadow(10,7,0.32)
        color(0xe6f5ff,0.90).setStroke();arrow.stroke()
        ctx.setShadow(offset:.zero,blur:0,color:nil)
        // Frosted ice-blue surface, with a pale rim and a denser folded edge.
        NSGradient(colors:[color(0xe6f5ff,0.98),color(0xd4ebff,0.93),color(0xb1ddff,0.89)])!.draw(in:arrow,angle:72)
        if size>32 {
            let fold=NSBezierPath()
            fold.move(to:NSPoint(x:460,y:366))
            fold.curve(to:NSPoint(x:512,y:450),controlPoint1:NSPoint(x:480,y:368),controlPoint2:NSPoint(x:494,y:416))
            fold.line(to:NSPoint(x:478,y:510));fold.line(to:NSPoint(x:379,y:454))
            fold.line(to:NSPoint(x:414,y:393));fold.curve(to:NSPoint(x:460,y:366),controlPoint1:NSPoint(x:425,y:374),controlPoint2:NSPoint(x:440,y:366));fold.close()
            arrow.addClip()
            gradient(fold,[0x8ccbfd,0x9acef9,0xb9dcfa],130)
            color(0xf2fcff,0.42).setStroke();fold.lineWidth=4;fold.stroke()
            NSGradient(colors:[color(0xffffff,0.32),color(0xffffff,0)])!.draw(in:arrow,relativeCenterPosition:NSPoint(x:-0.33,y:-0.7))
            if size>=256 {
                // Fixed seed keeps the fine grain identical across builds.
                var seed:UInt32=142
                func sample()->CGFloat {
                    seed=seed &* 1664525 &+ 1013904223
                    return CGFloat(seed>>8)/16777216
                }
                for _ in 0..<10000 {
                    (sample()>0.5 ? color(0xffffff,0.13):color(0x246eaa,0.07)).setFill()
                    ctx.fill(CGRect(x:378+sample()*324,y:365+sample()*206,width:1.8,height:1.8))
                }
            }
        }
        ctx.restoreGState()
        ctx.translateBy(x:512,y:607);ctx.rotate(by:2 * .pi/3);ctx.translateBy(x:-512,y:-607)
    }
    NSGraphicsContext.restoreGraphicsState()
    try! rep.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:".build/App.iconset/"+file+".png"))
}
for n in [16,32,128,256,512] {draw(n,"icon_\(n)x\(n)");draw(n*2,"icon_\(n)x\(n)@2x")}
