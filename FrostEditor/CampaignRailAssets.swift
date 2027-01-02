import Foundation
import Darwin
import zlib

extension CampaignRailEdits {
    private struct Field {
        let offset:Int, initial:UInt32, value:UInt32
        init(_ at:Int,_ base:Int,_ target:Int, float:Bool = false) {
            offset = at
            initial = float ? Float(base).bitPattern : UInt32(base)
            value = float ? Float(target).bitPattern : UInt32(target)
        }
        func write(in data:inout Data) throws {
            var word = value.littleEndian
            guard offset + 4 <= data.count, data.withUnsafeBytes({ bytes in
                bytes.loadUnaligned(fromByteOffset:offset,as:UInt32.self).littleEndian == initial
            }) else { throw CampaignRailEdits.invalid }
            withUnsafeBytes(of:&word) { data.replaceSubrange(offset..<offset+4,with:$0) }
        }
    }

    func applyAssets(_ files:inout [String:Data]) throws {
        func update(_ name:String,_ hash:String,_ fields:[Field]) throws {
            guard fields.contains(where:{ $0.initial != $0.value }) else { return }
            let key = "Campaigns/Assets/\(name).bin"
            guard var bytes = files[key], digest(bytes) == hash else { throw Self.invalid }
            for field in fields { try field.write(in:&bytes) }
            files[key] = bytes
        }
        try update("site113railwaystation","938c7a2f933346791b271e4cca0a904579724dbf44b1bbc126c1ec490e8edcdc",[
            Field(1165,48,buildHours,float:true),Field(1599,45,wood),Field(1619,20,steel),
            Field(1639,4,cores),Field(2507,3,seats),Field(3007,5,engineers)])
        try update("site113losttransport","1c62e66732a544762961c3f221aec1fbe64f13c97c84ceab3f8643955b5fbb9a",[Field(108,4,cores)])
        try update("site113tradeconvoy","a1084b99579681ecb43ea47990044426cc548a8192770f1cc5f773bc3ecf0f5b",
                   [Field(90,12500,125*convoySpeed,float:true)])

        let scouts = [Field(108,40,scoutWood),Field(472,12000,60*scoutSpeed,float:true),
                      Field(480,24000,120*scoutSpeed,float:true)]
        try update("site113scouts","2e5a5182f94ecba7bba8f84f70876efd4fe7633d697749829c3a2565452b16a5",scouts)
        try update("site113scouts_162","37a1476e998657f744ac0f34a29af8c76be43d30bd888c391f77fd9ed4df63d0",scouts)
        let teams = [Field(108,40,outpostWood),Field(128,20,outpostSteel),
                     Field(492,6000,60*outpostSpeed,float:true),Field(500,12000,120*outpostSpeed,float:true)]
        try update("site113outpostteam","58add463ffa775f250678164357505bff8b7c5b52003b38440a8f3d27a32392b",teams)
        try update("site113outpostteam_162","441a6d2fcfb94580c5c14372828d5b68d21a7e2842dd6e158cc03f4da5aabc72",teams)
        let base = Self()
        if Stop.allCases.contains(where:{ self[keyPath:$0.path] != base[keyPath:$0.path] }) {
            try updateOrders(&files)
        }
    }

    private static func abilities() throws -> Data {
        let url = EditorRuntime.app.appendingPathComponent("Contents/Resources/common.dat")
        let problem = Problem("No se pudo verificar la tabla de comercio de Frostpunk. Comprueba la instalación de Steam.")
        let fd = open(url.path,O_RDONLY | O_CLOEXEC | O_NOFOLLOW_ANY | O_NONBLOCK)
        guard fd >= 0 else { throw problem }
        defer { close(fd) }
        var info = stat()
        guard fstat(fd,&info) == 0, (info.st_mode & S_IFMT) == S_IFREG else { throw problem }
        let file = FileHandle(fileDescriptor:fd,closeOnDealloc:false)
        try file.seek(toOffset:614159351)
        guard let packed = try file.read(upToCount:13183), packed.count == 13183,
              digest(packed) == "ee2ef10bce5108f7134dc0f043ed99654f1dfb0df7c4aab0da6af6879b0ed1c3" else { throw problem }
        var bytes = Data(count:78879), stream = z_stream()
        guard inflateInit2_(&stream,31,ZLIB_VERSION,Int32(MemoryLayout<z_stream>.size)) == Z_OK else { throw problem }
        defer { inflateEnd(&stream) }
        let status = bytes.withUnsafeMutableBytes { dst in
            packed.withUnsafeBytes { src in
                stream.next_in = UnsafeMutablePointer(mutating:src.bindMemory(to:UInt8.self).baseAddress!)
                stream.avail_in = UInt32(src.count)
                stream.next_out = dst.bindMemory(to:UInt8.self).baseAddress!
                stream.avail_out = UInt32(dst.count)
                return inflate(&stream,Z_FINISH)
            }
        }
        guard status == Z_BUF_ERROR, stream.avail_in == 0, stream.total_out == 78878 else { throw problem }
        bytes.removeLast()
        guard digest(bytes) == "9613f72e2b6a818c80d0ea32babcb7ca07a4e506359e1a360ebeb92f233e5cc4" else { throw problem }
        return bytes
    }

    private func updateOrders(_ files:inout [String:Data]) throws {
        let key = "Config/common_178fb6fb.frostconfig.json", base = Self(), invalid = Self.invalid
        guard let bytes = files[key],
              digest(bytes) == "bb7b67cc8ef618ccde1c324f57926103170ae3fd435e8ee3865917ce0c9a6330",
              var config = try JSONSerialization.jsonObject(with:bytes) as? Row,
              var targets = config["targets"] as? [String:Row],
              let original = targets["1.6.1"], let edits = original["edits"] as? [[Any]],
              let str = edits[1][2] as? String else { throw invalid }
        var tail = Data()
        var i = str.startIndex
        while i < str.endIndex {
            guard let next = str.index(i,offsetBy:2,limitedBy:str.endIndex),
                  let byte = UInt8(str[i..<next],radix:16) else { throw invalid }
            tail.append(byte)
            i = next
        }
        var raw = try Self.abilities()
        raw.replaceSubrange(0..<4,with:[0x50,0,0,0] as [UInt8])
        guard digest(raw + tail) == original["afterSha256"] as? String else { throw invalid }
        for (stop,cost,cooldown) in [(Stop.station,271,512),(.store,891,1128),(.terminal,1511,1754)] {
            let from = base[keyPath:stop.path], to = self[keyPath:stop.path]
            try Field(cost,from.first,to.first).write(in:&tail)
            try Field(cost+20,from.second,to.second).write(in:&tail)
            try Field(cooldown,from.hours,to.hours,float:true).write(in:&tail)
        }
        let encoded = tail.map { String(format:"%02x",$0) }.joined(), after = digest(raw + tail)
        for profile in ["1.6.1","1.6.2"] {
            guard var target = targets[profile], NSDictionary(dictionary:target).isEqual(to:original),
                  var operations = target["edits"] as? [[Any]] else { throw invalid }
            operations[1][2] = encoded
            target["edits"] = operations
            target["afterSha256"] = after
            targets[profile] = target
        }
        config["targets"] = targets
        files[key] = try JSONSerialization.data(withJSONObject:config,options:[.sortedKeys,.withoutEscapingSlashes])
    }
}
