import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
import zlib

extension LibraryCompositions.Texture {
    func original(_ root:URL)throws->CGImage {
        let failure=Problem("Textura · "+row.id)
        guard let url=ResourceIndex.file(root,row.path),row.bytes>=144,row.bytes<=96*1024*1024,
              let size=try url.resourceValues(forKeys:[.fileSizeKey]).fileSize,size>0,size<=96*1024*1024
        else {throw failure}
        let input=try Data(contentsOf:url,options:.mappedIfSafe)
        var raw:Data
        if row.path.hasSuffix(".gz") {
            raw=Data(count:Int(row.bytes))
            var stream=z_stream()
            guard inflateInit2_(&stream,31,ZLIB_VERSION,Int32(MemoryLayout<z_stream>.size))==Z_OK else {throw failure}
            defer {inflateEnd(&stream)}
            let result=raw.withUnsafeMutableBytes {dst in
                input.withUnsafeBytes {src in
                    stream.next_in=UnsafeMutablePointer(mutating:src.bindMemory(to:UInt8.self).baseAddress)
                    stream.next_out=dst.bindMemory(to:UInt8.self).baseAddress
                    stream.avail_in=UInt32(src.count)
                    stream.avail_out=UInt32(dst.count)
                    return inflate(&stream,Z_FINISH)
                }
            }
            guard result==Z_STREAM_END,stream.total_out==row.bytes else {throw failure}
        } else {raw=input}
        guard raw.count==row.bytes,digest(raw)==row.sha else {throw failure}
        let pixels=try raw.withUnsafeBytes { (data:UnsafeRawBufferPointer)->Data in
            func u32(_ i:Int)->Int {Int(data.loadUnaligned(fromByteOffset:i,as:UInt32.self))}
            let format=u32(8),levels=u32(12)
            guard (1...16).contains(levels),u32(0)==width,u32(4)==height,width*height<=33_554_432 else {throw failure}
            let entry=16+(levels-1)*8
            let length=u32(entry+4),start=data.count-length
            guard start>=144,u32(entry)==width+(height<<16) else {throw failure}
            if format==21,length==width*height*4 {return Data(data[start...])}
            guard format==0x35545844,length==((width+3)/4)*((height+3)/4)*16 else {throw failure}
            return try Self.decodeBC3(data,start,width,height)
        }
        guard let provider=CGDataProvider(data:pixels as CFData),
              let image=CGImage(width:width,height:height,bitsPerComponent:8,bitsPerPixel:32,bytesPerRow:width*4,
                space:CGColorSpace(name:CGColorSpace.sRGB)!,
                bitmapInfo:[.byteOrder32Little,CGBitmapInfo(rawValue:CGImageAlphaInfo.first.rawValue)],
                provider:provider,decode:nil,shouldInterpolate:true,intent:.defaultIntent)
        else {throw failure}
        return image
    }

    static func campaignImage(_ bytes:Data)->CGImage? {
        guard bytes.count>=128, bytes.starts(with:Data("DDS ".utf8)),bytes[84..<88]==Data("DXT5".utf8) else {return nil}
        let width=Int(bytes.withUnsafeBytes{$0.loadUnaligned(fromByteOffset:16,as:UInt32.self)})
        let height=Int(bytes.withUnsafeBytes{$0.loadUnaligned(fromByteOffset:12,as:UInt32.self)})
        guard (1...4096).contains(width),(1...4096).contains(height),
              bytes.count>=128+((width+3)/4)*((height+3)/4)*16,
              let pixels=try? bytes.withUnsafeBytes({try decodeBC3($0,128,width,height)}),
              let provider=CGDataProvider(data:pixels as CFData) else {return nil}
        return CGImage(width:width,height:height,bitsPerComponent:8,bitsPerPixel:32,bytesPerRow:width*4,
            space:CGColorSpace(name:CGColorSpace.sRGB)!,
            bitmapInfo:[.byteOrder32Little,CGBitmapInfo(rawValue:CGImageAlphaInfo.first.rawValue)],
            provider:provider,decode:nil,shouldInterpolate:true,intent:.defaultIntent)
    }

    private static func decodeBC3(_ data:UnsafeRawBufferPointer,_ start:Int,_ width:Int,_ height:Int)throws->Data {
        typealias Pixel=SIMD4<UInt8>
        func rgb(_ value:UInt16)->Pixel {
            let r=UInt8(value>>11),g=UInt8(value>>5 & 63),b=UInt8(value & 31)
            return Pixel(b<<3|b>>2,g<<2|g>>4,r<<3|r>>2,0)
        }
        var result=Data(count:width*height*4)
        try result.withUnsafeMutableBytes { bytes in
            let dst=bytes.bindMemory(to:Pixel.self)
            var cursor=start,alpha=[UInt8](repeating:0,count:8),palette=[Pixel](repeating:.zero,count:4)
            for y in stride(from:0,to:height,by:4) {
                try Task.checkCancellation()
                for x in stride(from:0,to:width,by:4) {
                    let a=Int(data[cursor]),b=Int(data[cursor+1])
                    alpha[0]=UInt8(a);alpha[1]=UInt8(b)
                    let steps=a>b ? 7:5
                    for i in 1..<steps {alpha[i+1]=UInt8(((steps-i)*a+i*b)/steps)}
                    if steps==5 {alpha[6]=0;alpha[7]=255}
                    var bits=data.loadUnaligned(fromByteOffset:cursor,as:UInt64.self)>>16
                    palette[0]=rgb(data.loadUnaligned(fromByteOffset:cursor+8,as:UInt16.self))
                    palette[1]=rgb(data.loadUnaligned(fromByteOffset:cursor+10,as:UInt16.self))
                    let c=SIMD4<UInt16>(truncatingIfNeeded:palette[0]),d=SIMD4<UInt16>(truncatingIfNeeded:palette[1])
                    palette[2]=Pixel(truncatingIfNeeded:(c &* 2 &+ d)/3)
                    palette[3]=Pixel(truncatingIfNeeded:(d &* 2 &+ c)/3)
                    var colors=data.loadUnaligned(fromByteOffset:cursor+12,as:UInt32.self)
                    cursor+=16
                    for j in 0..<4 {
                        for i in 0..<4 {
                            var pixel=palette[Int(colors&3)]
                            pixel.w=alpha[Int(bits&7)]
                            if x+i<width,y+j<height {dst[(y+j)*width+x+i]=pixel}
                            colors >>= 2;bits >>= 3
                        }
                    }
                }
            }
        }
        return result
    }
}

struct ArtworkEdit {
    var visible=true
    var opacity=1.0,scale=1.0,x=0.0,y=0.0
    var frame=0
    var replacement:CGImage?
    var png:Data?
}

struct ArtworkCanvas {
    let scene:LibraryScene
    let textures:[String:LibraryCompositions.Texture]
    let images:[String:CGImage]
    var edits:[ArtworkEdit]

    init(_ scene:LibraryScene,_ art:LibraryCompositions,_ root:URL,preview:Bool=false)throws {
        self.scene=scene
        textures=art.textures
        var pictures=[String:CGImage]()
        for plane in scene.layers where pictures[plane.id]==nil {
            try Task.checkCancellation()
            guard let texture=textures[plane.id] else {throw Problem(plane.id)}
            if preview {
                guard let path=texture.row.image,let picture=ResourceIndex.artwork(root,path,640) else {throw Problem(plane.id)}
                pictures[plane.id]=picture
            } else {
                pictures[plane.id]=try texture.original(root)
            }
        }
        images=pictures
        edits=scene.layers.map{ArtworkEdit(opacity:$0.opacity ?? 1)}
    }

    func piece(_ i:Int)->CGImage? {
        let l=scene.layers[i],e=edits[i]
        if let replacement=e.replacement {return replacement}
        guard let source=images[l.id],let texture=textures[l.id],l.frames.indices.contains(e.frame) else {return nil}
        let r=l.frames[e.frame]
        func span(_ start:Int,_ length:Int,_ native:Int,_ size:Int)->(Int,Int) {
            if size==native {return (start,length)}
            let first=(start*size+native-1)/native,last=(start+length)*size/native
            if size<native && last-first>32 {
                let left=first+(first>0 ? 1:0),right=last-(last<size ? 1:0)
                return (left,right-left)
            }
            if last>first {return (first,last-first)}
            return (min(size-1,(2*start+length)*size/(2*native)),1)
        }
        let (x,w)=span(r[0],r[2],texture.width,source.width)
        let (y,h)=span(r[1],r[3],texture.height,source.height)
        return source.cropping(to:CGRect(x:x,y:y,width:w,height:h))
    }

    private func placement(_ i:Int,_ width:CGFloat,_ height:CGFloat)->CGAffineTransform {
        let plane=scene.layers[i],edit=edits[i],box=plane.box
        let cx=(box[0]+box[2]/2+edit.x)*width,cy=(box[1]+box[3]/2+edit.y)*height
        let scaleX=width*box[2]*edit.scale*plane.orientation[0]
        let scaleY=height*box[3]*edit.scale*plane.orientation[1]
        return CGAffineTransform(translationX:cx,y:cy)
            .rotated(by:plane.orientation[2])
            .scaledBy(x:scaleX,y:scaleY).translatedBy(x:-0.5,y:-0.5)
    }

    func render(width:Int=2048)->CGImage? {
        let height=width/2
        guard let ctx=CGContext(data:nil,width:width,height:height,bitsPerComponent:8,bytesPerRow:width*4,
              space:CGColorSpace(name:CGColorSpace.sRGB)!,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)
        else {return nil}
        ctx.interpolationQuality = .high
        ctx.translateBy(x:0,y:CGFloat(height))
        ctx.scaleBy(x:1,y:-1)
        for i in scene.order where edits[i].visible {
            if Task.isCancelled {return nil}
            guard let image=piece(i) else {continue}
            ctx.saveGState()
            ctx.concatenate(placement(i,CGFloat(width),CGFloat(height)))
            ctx.translateBy(x:0,y:1)
            ctx.scaleBy(x:1,y:-1)
            if scene.layers[i].multiply==true {ctx.setBlendMode(.multiply)}
            ctx.setAlpha(edits[i].opacity)
            ctx.draw(image,in:CGRect(x:0,y:0,width:1,height:1))
            ctx.restoreGState()
        }
        return ctx.makeImage()
    }

    func hit(_ point:CGPoint)->Int? {
        guard let ctx=CGContext(data:nil,width:1,height:1,bitsPerComponent:8,bytesPerRow:4,
                                space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue) else {return nil}
        let box=CGRect(x:0,y:0,width:1,height:1)
        for i in scene.order.reversed() where edits[i].visible && edits[i].opacity>0 {
            let unit=point.applying(placement(i,2048,1024).inverted())
            guard box.contains(unit),let image=piece(i) else {continue}
            let sample=CGRect(x:floor(unit.x*CGFloat(image.width)),y:floor(unit.y*CGFloat(image.height)),width:1,height:1)
            guard let pixel=image.cropping(to:sample) else {continue}
            ctx.clear(box)
            ctx.draw(pixel,in:box)
            if let data=ctx.data,Double(data.load(fromByteOffset:3,as:UInt8.self))*edits[i].opacity>35 {return i}
        }
        return nil
    }
    static func png(_ image:CGImage)throws->Data {
        let target=NSMutableData()
        guard let sink=CGImageDestinationCreateWithData(target,UTType.png.identifier as CFString,1,nil) else {throw Problem("PNG")}
        CGImageDestinationAddImage(sink,image,nil)
        guard CGImageDestinationFinalize(sink) else {throw Problem("PNG")}
        return target as Data
    }
}
