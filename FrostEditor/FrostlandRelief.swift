import Foundation
import Darwin
import zlib

enum FrostlandRelief {
    private static let originals:[String:(texture:String,heights:String)] = [
        "05b656ce":("bed4daf05de17573ae6178c2a1a280fa9b9ae6e63ff668f2e32e117323e2fe99",
                    "c448f90d81a7e04a7d9a6a29ffbe42250f12c9fcd68c4d188bf300b1b85e6785"),
        "1af87e4f":("bcdc34fa34c7b9ba9864a5518b72f4f66ccc06d95b7cf73525ac9286f679e969",
                    "0f2631281011f52ea71ffe5e992e22f61154a324047fae3f448af08ef99559fc"),
        "3a0d8790":("2830f94dbe556a868a62a42fcf6e63e07a8d0975c2a2ac3f6ad020689b3bcc53",
                    "9a202530324c7392c4c67353a72d1e740f5e77108cc88cf845fe3d2e68197e00"),
        "6edcee74":("5263964336994dfbb13dd5360d4d3aae295590c3f25b7a66cc02c0d7449f6545",
                    "6926c07f048c93ec3dcc52d4c7e5cd5d0cec643e3ccf387e0b5546847a1ba4ed"),
        "76afed80":("2bff2df12a282705419669c92dd4b8f60a6f1673e72656df43df0ffd2def96ab",
                    "e6c6dd41b959c7c26e3fcb341e6a1532a252593f7fedc89c15c054506edba957"),
        "95945aef":("a34c4fef4b3851d8820f4d47293b46c88bbd4d8fa23cb969287cb3f0c402c19e",
                    "115fd67f5ec244843eb74e19bddbcf8387889ada2fab33fdc3c6314ca48163db"),
        "a4dace5e":("cd6d374c721a492eef9688fb379fecdf4cd80c9555b932e7601159510a3b2549",
                    "a4bbe49ba19438734035d51f160516eba1730904ceeb797715bb95e06053fcfd"),
        "fbe97feb":("38b55c366f5d28cdd82a173ceea344193322fde0f921754b2573b7abbd328e85",
                    "df556a8a4bc2d95c5b950c2c41ad1612042ff02e2809f5a0586a3845781a03bf"),
        "fc1a4c1f":("1e71411bb0fe5ce7f73e70561e5ae6a8ade2ca4a9c73f41104afdee45a6d8650",
                    "3ff42afa84ff6ae02bd3c0b8f8fffa58dab86299749df8fbaeef4135d0d108d4")
    ]

    private static let transforms:[String:[Double]] = [
        "54321472":[-17940.1759033, -28114.7366333, 44066.5185547, 13472.5109863, -13472.5109863, 44066.5185547, -38.44524, 2970],
        "13c36b98":[-17940.1759033, -28114.7366333, 44066.5185547, 13472.5109863, -13472.5109863, 44066.5185547, -38.44524, 2970],
        "06a7bdeb":[-5203.891243, -32918.0184326, 37279.4921875, 27085.1513672, -27085.1513672, 37279.4921875, 0, 4500],
        "814a3248":[-17623.4818115, -29671.1307373, 44898.9746094, 10365.7385254, -10365.7385254, 44898.9746094, 0.0004883, 4500],
        "f3b88360":[33346.7562256, -14987.1800537, -13255.4089355, 44132.2412109, -44132.2412109, -13255.4089355, -38.4442329, 2639.9974823],
        "0d8ed6c5":[-16757.1668701, 24793.7799072, -9270.8679199, -34620.0219727, 34620.0219727, -9270.8679199, -431.8815002, 1329.996376],
        "5c086a66":[-11629.0751953, -26345.2338867, 44066.5136719, 13472.5097656, -13472.5097656, 44066.5136719, -38.4457245, 2969.9996853],
        "ad2e7259":[14413.643856, -20674.1925049, 5827.699585, 34859.6484375, -34578.5229492, 5780.7000732, -772.3890381, 3067.3695374],
        "17f844ff":[33346.7491455, -14987.1765137, -13255.4064941, 44132.2314453, -44132.2314453, -13255.4064941, -38.4442253, 2639.9968529],
        "28f0e4a8":[-17623.4818115, -29671.1307373, 44898.9746094, 10365.7385254, -10365.7385254, 44898.9746094, 0.0004883, 4500],
        "582e287e":[-5203.891243, -32918.0184326, 37279.4921875, 27085.1513672, -27085.1513672, 37279.4921875, 0, 4500],
        "d6a6e392":[-10092.7429504, -30836.5141296, 43077.1948242, 12761.6288452, -12761.6288452, 43077.1948242, -131.7430878, 1187.9957199],
        "e4fef29c":[2597.2068481, -36226.0112305, 30530.3857422, 34514.3579102, -34514.3579102, 30530.3857422, -378.6510925, 1439.9914551],
        "fb7bd11e":[23650.5790787, 19425.5321274, -48186.2805176, 7198.1154327, -7198.1154327, -48186.2805176, 76.2737427, 2641.1367416]
    ]

    static func transform(_ city:String) -> [Double]? { transforms[city] }

    static func read(_ grid:String, folder:URL) throws -> String {
        guard let expected=originals[grid], folder.isFileURL, folder.lastPathComponent=="Editor" else {
            throw Problem("Relieve de Tierrahelada desconocido.")
        }
        try Task.checkCancellation()
        let raw:Data
        do {
            let path="../Steam/textures-s3/\(grid.prefix(1))/\(grid).texture.gz"
            raw=try texture(file(folder,path),expected.texture,complete:true)
        } catch {
            try Task.checkCancellation()
            raw=try texture(original(grid),expected.texture,complete:false)
        }
        let side=512
        var output=[UInt32](repeating:0,count:side*side)
        try raw.withUnsafeBytes { bytes in
            let heights=bytes.bindMemory(to:Float16.self)
            for z in 0..<side {
                try Task.checkCancellation()
                for x in 0..<side {
                    let start=72 + z*8*4096 + x*8
                    var sum=0.0
                    for j in 0..<8 {
                        let row=start+j*4096
                        for i in 0..<8 { sum+=Double(heights[row+i]) }
                    }
                    output[z*side+x]=Float(sum/64).bitPattern.littleEndian
                }
            }
        }
        let result=output.withUnsafeBytes {Data($0)}
        guard digest(result)==expected.heights else {throw invalid}
        return result.base64EncodedString()
    }

    private static let textureSize=144 + 4096*4096*2
    private static let invalid=Problem("El relieve de Tierrahelada no coincide con el original.")

    private static func original(_ grid:String) throws -> Data {
        let root=EditorRuntime.app.appendingPathComponent("Contents/Resources")
        let index=try file(root,"textures-s3.idx",limit:120332)
        guard index.count==120332,
              digest(index)=="95c51889f3791c514b03158e158fb72aad6b6ad1d07c98014da7cd17c23fac86",
              let id=UInt32(grid,radix:16) else {throw invalid}
        return try index.withUnsafeBytes { bytes in
            for i in stride(from:11,to:bytes.count,by:29) {
                guard bytes.loadUnaligned(fromByteOffset:i,as:UInt32.self)==id else {continue}
                let stored=bytes.loadUnaligned(fromByteOffset:i+4,as:UInt64.self)
                let size=bytes.loadUnaligned(fromByteOffset:i+12,as:UInt64.self)
                let offset=bytes.loadUnaligned(fromByteOffset:i+20,as:UInt64.self)
                guard size==textureSize,bytes[i+28]==1 else {throw invalid}
                return try file(root,"textures-s3.dat",offset:offset,length:Int(stored))
            }
            throw invalid
        }
    }

    private static func file(_ root:URL,_ path:String,limit:Int=34*1024*1024,
                             offset:UInt64=0,length:Int?=nil) throws -> Data {
        let missing=Problem("No se pudo leer el relieve de Tierrahelada.")
        let flags=O_RDONLY | O_CLOEXEC | O_NOFOLLOW_ANY
        let dir=open(root.path,flags | O_DIRECTORY)
        guard dir>=0 else {throw missing}
        defer {close(dir)}
        let file=openat(dir,path,flags | O_NONBLOCK)
        guard file>=0 else {throw missing}
        defer {close(file)}
        var info=stat()
        guard fstat(file,&info)==0, (info.st_mode & S_IFMT)==S_IFREG else {throw invalid}
        let count=length ?? Int(info.st_size)
        guard (18...limit).contains(count),Int64(offset)+Int64(count)<=info.st_size else {throw invalid}
        let handle=FileHandle(fileDescriptor:file,closeOnDealloc:false)
        try handle.seek(toOffset:offset)
        guard let data=try handle.read(upToCount:length==nil ? count+1 : count),data.count==count else {throw invalid}
        return data
    }

    private static func texture(_ packed:Data,_ expected:String,complete:Bool) throws -> Data {
        try Task.checkCancellation()
        var raw=Data(count:textureSize+1)
        var stream=z_stream()
        guard inflateInit2_(&stream,31,ZLIB_VERSION,Int32(MemoryLayout<z_stream>.size))==Z_OK else {throw invalid}
        defer {inflateEnd(&stream)}
        let status=raw.withUnsafeMutableBytes { dst in
            packed.withUnsafeBytes { src in
                stream.next_in=UnsafeMutablePointer(mutating:src.bindMemory(to:UInt8.self).baseAddress!)
                stream.avail_in=UInt32(src.count)
                stream.next_out=dst.bindMemory(to:UInt8.self).baseAddress!
                stream.avail_out=UInt32(dst.count)
                return inflate(&stream,Z_FINISH)
            }
        }
        guard status==(complete ? Z_STREAM_END : Z_BUF_ERROR),
              stream.avail_in==0,stream.total_out==textureSize else {throw invalid}
        raw.removeLast()
        guard digest(raw)==expected else {throw invalid}
        return raw
    }
}
