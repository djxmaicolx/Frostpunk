import Foundation

// Read the two optional tables in Readers/tables.py format and discard duplicate or ambiguous
// translations.
enum GameLabels {
    private struct Table {
        var entries=[String:String]()
        var ambiguous=Set<String>()
        mutating func put(_ source:String,_ value:String) {
            if let previous=entries[source],previous != value {ambiguous.insert(source)}
            entries[source]=value
        }
        var unique:[String:String] {
            entries.filter{$0.key != $0.value && !ambiguous.contains($0.key)}
        }
    }
    static var english:[String:String] {tables.common}
    static let tables:(common:[String:String],law:[String:String],event:[String:String]) = {
        let root=EditorRuntime.cache.deletingLastPathComponent().deletingLastPathComponent()
        let dir="Recursos/Steam/localizations/"
        guard let es=read(root,dir+"9/93d6426a.lang"),let en=read(root,dir+"7/781880b4.lang") else {return ([:],[:],[:])}
        let law=Data("Generated/SocietyConfig/Sociotechs/".utf8)
        let event=Data("Generated/DilemmasConfig/Dilemmas/".utf8)
        var common=Table(),laws=Table(),events=Table()
        for (key,s) in es {
            guard s.count>1,let e=en[key],!e.isEmpty else {continue}
            common.put(s,e)
            if key.starts(with:law) {laws.put(s,e)}
            if key.starts(with:event) {events.put(s,e)}
        }
        let unique=common.unique
        return (unique,laws.unique.filter{unique[$0.key]==nil},events.unique.filter{unique[$0.key]==nil})
    }()
    private static func read(_ root:URL,_ path:String)->[Data:String]? {
        guard let url=ResourceIndex.file(root,path),let handle=try? FileHandle(forReadingFrom:url) else {return nil}
        defer {try? handle.close()}
        let limit=16*1024*1024
        guard let data=try? handle.read(upToCount:limit),data.count>=8,data.count<limit else {return nil}
        var i=0,table=[Data:String](),duplicates=Set<Data>()
        func next(_ width:Int)->Int? {
            guard width<=data.count-i else {return nil}
            var n=0
            for b in 0..<width {n |= Int(data[i+b])<<(8*b)}
            i+=width
            return n
        }
        guard next(4)==data.count-4,let count=next(4),count<=100000 else {return nil}
        for _ in 0..<count {
            guard let k=next(2),k<=data.count-i else {return nil}
            // Game keys may contain non-UTF-8 bytes.
            let key=data.subdata(in:i..<i+k)
            i+=k
            guard let n=next(2),2*n<=data.count-i,let value=String(data:data[i..<i+2*n],encoding:.utf16LittleEndian) else {return nil}
            i+=2*n
            if table.updateValue(value.trimmingCharacters(in:.whitespacesAndNewlines),forKey:key) != nil {duplicates.insert(key)}
        }
        guard i==data.count else {return nil}
        for duplicate in duplicates {table.removeValue(forKey:duplicate)}
        return table
    }
}
