import AppKit
import WebKit

@main @MainActor struct CheckWindowsUI {
    static func main() throws {
        _ = NSApplication.shared
        let web = WKWebView(frame: NSRect(x: 0, y: 0, width: 1400, height: 850))
        web.load(URLRequest(url: URL(string: CommandLine.arguments[1])!))
        func js(_ code: String) -> String {
            var value: String?
            web.evaluateJavaScript(code) { result, error in
                value = error?.localizedDescription ?? String(describing: result ?? "")
            }
            let limit = Date().addingTimeInterval(8)
            while value == nil && Date() < limit { RunLoop.current.run(until:Date().addingTimeInterval(0.05)) }
            return value ?? "tiempo agotado"
        }
        func wait(_ test: String) {
            let limit = Date().addingTimeInterval(15)
            while Date() < limit {
                if js("String(Boolean(\(test)))") == "true" { return }
                RunLoop.current.run(until: Date().addingTimeInterval(0.1))
            }
            print(js("document.body.innerText.slice(-900)"))
            print(js("document.querySelector('iframe')?.contentDocument.body.innerText.slice(0,700)"))
            exit(1)
        }
        wait("document.querySelectorAll('#sections button').length===7")
        for i in [1,2,3,4,5,6] {
            let result = js("document.querySelectorAll('#sections button')[\(i)].click(); document.querySelector('#sections .active').textContent")
            print(result)
            if i == 3 { wait("document.querySelector('canvas') && document.querySelector('select').length===14") }
            if i == 5 {
                let frame = "document.querySelector('iframe').contentDocument"
                wait(frame + ".querySelector('.node') && " + frame + ".querySelector('article').children.length")
                for (j,key) in ["tech","event","dilemma","law"].enumerated() {
                    _ = js("document.querySelectorAll('#workspace button')[\((j+1)%4)].click()")
                    let selector = j == 0 || j == 3 ? ".node" : ".story"
                    wait(frame + ".body.dataset.mode==='\(key)' && " + frame + ".querySelector('\(selector)') && !" + frame + ".querySelector('#hint').textContent.includes('No se pudo')")
                    print("OK ·",key)
                }
            }
        }
        _ = js("document.querySelector('#stage button').click()")
        wait("document.querySelectorAll('#tabs button').length>=8")
        _ = js("document.querySelector('#tabs button.primary').click()")
        wait("document.querySelector('#status').textContent.includes('Compilación correcta')")
        _ = js("document.querySelector('#check').click()")
        wait("document.querySelector('#status').textContent.includes('Composición verificada')")
        print("WebKit · navegación, grafo, BehaviorLab y validación OK")
    }
}