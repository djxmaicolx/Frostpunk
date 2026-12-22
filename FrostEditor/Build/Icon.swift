import AppKit
let out=URL(fileURLWithPath:CommandLine.arguments[1])
let art = NSImage(contentsOfFile:"Build/Editor.png")!
for pixels in [16,32,128,256,512] {
    for scale in [1,2] {
        let n=pixels*scale
        let image=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:n,pixelsHigh:n,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
        NSGraphicsContext.saveGraphicsState()
        let ctx=NSGraphicsContext(bitmapImageRep:image)!
        NSGraphicsContext.current=ctx
        ctx.cgContext.scaleBy(x:CGFloat(n)/1024,y:CGFloat(n)/1024)
        ctx.imageInterpolation = .high
        art.draw(in:NSRect(x:72,y:72,width:880,height:880))
        NSGraphicsContext.restoreGraphicsState()
        let name="icon_\(pixels)x\(pixels)"+(scale==1 ? "":"@2x")+".png"
        try image.representation(using:.png,properties:[:])!.write(to:out.appendingPathComponent(name))
    }
}
