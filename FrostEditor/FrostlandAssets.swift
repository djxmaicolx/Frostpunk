import WebKit
import JavaScriptCore
import Compression

private actor FrostlandLoader {
    static let shared = FrostlandLoader()

    func load(_ name: String, directory: URL, cache: URL) throws -> Data {
        try Task.checkCancellation()
        return try autoreleasepool {
            if name.hasPrefix("data/scenes/") {
                guard let destination = FrostlandDestination.all.first(where: {
                    !$0.city.isEmpty && name == "data/scenes/\($0.id).glb"
                }) else { throw URLError(.unsupportedURL) }
                let script = try file("compose.js", in: directory)
                return try compose(destination.city, script: script, cache: cache)
            }
            if name.hasSuffix(".bin") || name.hasSuffix(".glb") || name == "data/places.json" || name.hasPrefix("vendor/") {
                let packed = try file(name + ".xz", in: directory)
                let limit = name == "data/dreadnought.glb" ? 16 * 1024 * 1024 : 1024 * 1024
                var bytes = Data(count: limit)
                let count = bytes.withUnsafeMutableBytes { (out: UnsafeMutableRawBufferPointer) in
                    packed.withUnsafeBytes { (src: UnsafeRawBufferPointer) -> Int in
                        guard let dst = out.bindMemory(to: UInt8.self).baseAddress,
                              let data = src.bindMemory(to: UInt8.self).baseAddress else { return 0 }
                        return compression_decode_buffer(dst, out.count, data, src.count, nil, COMPRESSION_LZMA)
                    }
                }
                guard count > 0, count < limit else { throw URLError(.cannotDecodeContentData) }
                bytes.count = count
                return bytes
            }
            return try file(name, in: directory)
        }
    }

    private func file(_ path: String, in directory: URL) throws -> Data {
        let url = directory.appendingPathComponent(path)
        guard url.isFileURL, url.resolvingSymlinksInPath().path == url.path else {
            throw URLError(.noPermissionsToReadFile)
        }
        return try Data(contentsOf: url, options: .mappedIfSafe)
    }

    private func indexed(_ data: Data) throws -> (String, [Range<Int>]) {
        var ranges: [Range<Int>] = []
        var small = Data()
        let end = data.count - 1
        let quote = Int32(UInt8(ascii: "\"")), slash = Int32(UInt8(ascii: "\\"))
        let colon = UInt8(ascii: ":")
        try data.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) in
            guard let start = bytes.baseAddress else { throw URLError(.cannotDecodeContentData) }
            var cursor = 12, copied = cursor
            while cursor < end, let hit = memchr(start + cursor, quote, end - cursor) {
                let left = UnsafeRawPointer(hit) - start + 1
                cursor = left
                guard bytes[left-2] == colon, let stop = memchr(start + left, quote, end - left) else { continue }
                let right = UnsafeRawPointer(stop) - start
                guard right - left > 512, memchr(start + left, slash, right - left) == nil else { continue }
                small.append(data[copied..<(left+8)])
                small.append(contentsOf: "@\(ranges.count)".utf8)
                ranges.append(left..<right)
                copied = right
                cursor = right + 1
            }
            small.append(data[copied..<end])
        }
        guard let json = String(data: small, encoding: .utf8) else {throw URLError(.cannotDecodeContentData)}
        return (json, ranges)
    }

    private func compose(_ city: String, script: Data, cache: URL) throws -> Data {
        let error = URLError(.cannotDecodeContentData)
        let url = cache.appendingPathComponent("Campaigns/atlas.js")
        let fd = open(url.path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW_ANY | O_NONBLOCK)
        guard fd >= 0 else { throw URLError(.fileDoesNotExist) }
        defer { close(fd) }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
              (14...256 * 1024 * 1024).contains(info.st_size) else { throw error }
        let length = Int(info.st_size)
        guard let address = mmap(nil, length, PROT_READ, MAP_PRIVATE, fd, 0), address != MAP_FAILED else { throw error }
        let raw = Data(bytesNoCopy: address, count: length, deallocator: .unmap)
        guard raw.starts(with: "const atlas=".utf8), raw.last == 59,
              let code = String(data: script, encoding: .utf8), let js = JSContext() else { throw error }
        let (json, ranges) = try indexed(raw)
        let block: @convention(block) (Int) -> String? = { index in
            guard ranges.indices.contains(index) else { return nil }
            return String(data: raw[ranges[index]], encoding: .ascii)
        }
        js.setObject(block, forKeyedSubscript: "readBlock" as NSString)
        try Task.checkCancellation()
        js.evaluateScript(code)
        guard js.exception == nil, let fn = js.objectForKeyedSubscript("compose"),
              let result = fn.call(withArguments: [json, city]), js.exception == nil, result.isObject,
              let array = JSValueToObject(js.jsGlobalContextRef, result.jsValueRef, nil) else { throw error }
        let count = JSObjectGetTypedArrayByteLength(js.jsGlobalContextRef, array, nil)
        guard (28...40 * 1024 * 1024).contains(count) else { throw error }
        try Task.checkCancellation()
        return try withExtendedLifetime(result) {
            guard let memory = JSObjectGetTypedArrayBytesPtr(js.jsGlobalContextRef, array, nil) else { throw error }
            return Data(bytes: memory, count: count)
        }
    }
}

@MainActor final class FrostlandAssets: NSObject, WKURLSchemeHandler {
    static let index = URL(string: "frostland://atlas/index.html")!
    private static let paths: Set<String> = {
        var paths: Set<String> = [
            "index.html", "style.css", "compass.svg", "atlas.js", "icons.js", "world.js",
            "models.js", "detail.js", "local-scenes.js", "scenes.js", "motion.js", "terrain.js",
            "vendor/three.module.min.js", "vendor/three.core.min.js",
            "data/places.json", "data/height.bin", "data/ridges.bin", "data/dreadnought.glb",
            "data/before.webp", "data/frozen.webp", "data/terrain.webp"
        ]
        for item in FrostlandDestination.all where !item.city.isEmpty {
            paths.insert("data/scenes/\(item.id).glb")
        }
        for column in "abcd" {
            for row in 1...3 { paths.insert("data/crags/\(column)\(row).bin") }
        }
        return paths
    }()
    private static let types = [
        "js": "text/javascript", "css": "text/css", "html": "text/html",
        "svg": "image/svg+xml", "webp": "image/webp", "json": "application/json"
    ]
    private let directory: URL
    private let cache: URL
    private var pending: [ObjectIdentifier: Task<Void, Never>] = [:]

    private init(directory: URL, cache: URL) {
        self.directory = directory.deletingLastPathComponent().standardizedFileURL.resolvingSymlinksInPath()
            .appendingPathComponent(directory.lastPathComponent, isDirectory: true)
        self.cache = cache.standardizedFileURL
    }

    static func install(in config: WKWebViewConfiguration, directory: URL, cache: URL) {
        config.setURLSchemeHandler(FrostlandAssets(directory: directory, cache: cache), forURLScheme: "frostland")
    }

    func webView(_ view: WKWebView, start task: WKURLSchemeTask) {
        guard task.request.httpMethod == "GET", let url = task.request.url,
              let name = Self.resource(url) else {
            task.didFailWithError(URLError(.unsupportedURL))
            return
        }
        let key = ObjectIdentifier(task)
        pending[key] = Task { [weak self, directory, cache] in
            do {
                let bytes = try await FrostlandLoader.shared.load(name, directory: directory, cache: cache)
                guard !Task.isCancelled, self?.pending[key] != nil else { return }
                #if FROST_ATLAS_CHECK
                if name.hasPrefix("data/scenes/"), CommandLine.arguments.contains("--compare-sources") {
                    try bytes.write(to: EditorRuntime.temporary.appendingPathComponent(url.lastPathComponent))
                }
                #endif
                let type = Self.types[url.pathExtension] ?? "application/octet-stream"
                let headers = ["Content-Type": type, "Content-Length": String(bytes.count),
                               "X-Content-Type-Options": "nosniff", "Cache-Control": "no-store"]
                guard let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1",
                                                     headerFields: headers) else { throw URLError(.badServerResponse) }
                self?.pending[key] = nil
                task.didReceive(response)
                task.didReceive(bytes)
                task.didFinish()
            } catch {
                guard !Task.isCancelled, self?.pending.removeValue(forKey: key) != nil else { return }
                task.didFailWithError(error)
            }
        }
    }

    static func resource(_ url: URL) -> String? {
        let name = String(url.path.dropFirst())
        guard paths.contains(name), url.absoluteString == "frostland://atlas/" + name else { return nil }
        return name
    }

    func webView(_ view: WKWebView, stop task: WKURLSchemeTask) {
        pending.removeValue(forKey: ObjectIdentifier(task))?.cancel()
    }
}
