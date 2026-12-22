import Foundation

struct PreparedInstallation: Decodable {
    let folder, app: String
    let cached: Bool
    let depots: [String]
}

enum Startup {
    // Una lectura puede partir una línea (incluso un carácter UTF-8) o traer varias.
    struct Output {
        private(set) var log = Data()
        private var pending = Data()

        mutating func append(_ chunk: Data, progress: (String) -> Void) {
            log.append(chunk)
            if log.count > 32768 { log.removeFirst(log.count - 32768) }
            pending.append(chunk)
            while let end = pending.firstIndex(of: 10) {
                let line = String(decoding:pending[..<end],as:UTF8.self)
                pending.removeFirst(pending.distance(from:pending.startIndex,to:end) + 1)
                if ["Preparando", "Comprobando", "Leyendo", "Metal ", "Esperando"].contains(where:line.hasPrefix) {
                    progress(line.replacingOccurrences(of:"Frostland",with:SectionID.land.rawValue))
                }
            }
            if pending.count > 32768 { pending.removeFirst(pending.count - 32768) }
        }
    }

    static func prepare(_ progress: @escaping (String) -> Void) throws -> PreparedInstallation {
        let task = Process(), pipe = Pipe()
        let defaults = UserDefaults.standard
        // El preparador calcula la caché desde el paquete que se ha abierto.
        guard let script = Bundle.main.url(forResource:"prepare",withExtension:"py") else {
            throw Problem("Falta prepare.py en el paquete de FrostEditor.")
        }
        var args = ["-I", "-B", "-u", script.path]
        for (key,option) in [("SteamApp","--app"),("References","--references")] {
            if let path = defaults.string(forKey:key) { args += [option,path] }
        }
        if defaults.bool(forKey:"Refresh") { args.append("--refresh") }
        task.executableURL = URL(fileURLWithPath:"/usr/bin/python3")
        task.arguments = args
        task.environment = EditorRuntime.environment
        task.standardOutput = pipe
        task.standardError = pipe
        task.standardInput = FileHandle.nullDevice
        try task.run()
        var stream = Output()
        // En macOS read(upToCount:) puede esperar a llenar el búfer o al cierre.
        while true {
            let chunk = pipe.fileHandleForReading.availableData
            if chunk.isEmpty { break }
            stream.append(chunk,progress:progress)
        }
        task.waitUntilExit()
        let output = String(decoding:stream.log,as:UTF8.self).trimmingCharacters(in:.whitespacesAndNewlines)
        guard task.terminationStatus==0, let last = output.split(separator:"\n").last,
              let info = try? JSONDecoder().decode(PreparedInstallation.self,from:Data(last.utf8)) else {
            throw Problem(output.isEmpty ? "Instala las herramientas de línea de comandos de Apple con Python 3.9 o posterior." : String(output.suffix(1200)))
        }
        return info
    }
}

