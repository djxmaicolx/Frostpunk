import SwiftUI
import ImageIO
import UniformTypeIdentifiers

struct CampaignCover: View {
    @ObservedObject var s:Studio
    @State private var language="es"
    @State private var message=""
    @State private var preview:NSImage?
    static func validate(_ png:Data) throws {
        guard png.count <= 16_777_216, let source=CGImageSourceCreateWithData(png as CFData,nil),
              CGImageSourceGetType(source) as String? == UTType.png.identifier, CGImageSourceGetCount(source)==1,
              let info=CGImageSourceCopyPropertiesAtIndex(source,0,nil) as? [CFString:Any],
              let w=info[kCGImagePropertyPixelWidth] as? Int,let h=info[kCGImagePropertyPixelHeight] as? Int,
              (1...8192).contains(w),(1...8192).contains(h),w*h<=32_000_000 else {
            throw Problem("Elige un PNG estático de hasta 16 MiB, 8192 píxeles por lado y 32 megapíxeles.")
        }
    }
    private func thumbnail(_ data:Data?) -> NSImage? {
        guard let data, let source=CGImageSourceCreateWithData(data as CFData,nil),
              let image=CGImageSourceCreateThumbnailAtIndex(source,0,[
                kCGImageSourceCreateThumbnailFromImageAlways:true,
                kCGImageSourceThumbnailMaxPixelSize:680] as CFDictionary) else {return nil}
        return NSImage(cgImage:image,size:.zero)
    }
    private func choose() {
        let picker=NSOpenPanel()
        picker.allowedContentTypes=[.png]
        picker.canChooseDirectories=false
        guard picker.runModal() == .OK,let url=picker.url else {return}
        do {
            guard let size=try url.resourceValues(forKeys:[.fileSizeKey]).fileSize,size<=16_777_216 else {
                throw Problem("El PNG supera los 16 MiB.")
            }
            let bytes=try Data(contentsOf:url)
            try Self.validate(bytes)
            guard let image=thumbnail(bytes) else {throw Problem("No se pudo leer el PNG.")}
            s.extra.campaign?.coverPNG=bytes
            preview=image
            message=""
        } catch {message=error.localizedDescription}
    }
    private func field(_ key:String,_ name:String,_ max:Int)->some View {
        let k=key+(language=="en" ? "EN":"")
        let value=Binding<String>(get:{s.extra.campaign?.expansionCard?[k] ?? ""},set:{v in
            var card=s.extra.campaign?.expansionCard ?? [:]
            card[k]=v.isEmpty ? nil : v
            s.extra.campaign?.expansionCard=card.isEmpty ? nil : card
        })
        return HStack(alignment:.firstTextBaseline) {
            Text(name).frame(width:110,alignment:.leading)
            TextField(authorText("Usar el original","Keep original"),text:value,axis:.vertical).lineLimit(1...4)
            Text("\(value.wrappedValue.count)/\(max)").monospacedDigit().foregroundStyle(value.wrappedValue.count>max ? amber:dim)
        }
    }
    var body:some View {
        DisclosureGroup(authorText("Portada y textos de Expansiones","Expansion cover and text")) {
            VStack(alignment:.leading,spacing:12) {
                Text(authorText("Los campos vacíos conservan el contenido de What If. El cambio afecta a la ficha del grupo entero.","Blank fields keep the What If content. Changes affect the whole group.")).foregroundStyle(ice)
                HStack(spacing:18) {
                    if let image=preview {
                        Image(nsImage:image).resizable().scaledToFill().frame(width:220,height:110).clipped()
                            .accessibilityLabel(authorText("Recorte de la ilustración","Illustration crop"))
                    }
                    VStack(alignment:.leading,spacing:9) {
                        Button(authorText("Elegir portada PNG…","Choose PNG cover…"),action:choose).buttonStyle(GameButton())
                        Text(authorText("Recorte central a 2:1. Usa 2048 × 1024 px para conservar el encuadre. Requiere ImageMagick al exportar una imagen nueva.","Center crop to 2:1. Use 2048 × 1024 px to keep the framing. Exporting a new image requires ImageMagick."))
                            .foregroundStyle(dim).fixedSize(horizontal:false,vertical:true)
                        if s.extra.campaign?.coverPNG != nil {
                            Button(authorText("Restaurar imagen","Restore image")) {s.extra.campaign?.coverPNG=nil;preview=nil;message=""}
                        }
                    }
                }
                if !message.isEmpty {Text(tr(message)).foregroundStyle(amber)}
                Picker(authorText("Idioma de la ficha","Card language"),selection:$language) {
                    Text("Español").tag("es");Text("English").tag("en")
                }.pickerStyle(.segmented).frame(maxWidth:350)
                field("title",tr("Título"),48)
                field("description",tr("Descripción"),512)
                field("features",authorText("Contenido","Features"),512)
            }.padding(.top,12)
        }.onAppear {preview=thumbnail(s.extra.campaign?.coverPNG)}
    }
}
