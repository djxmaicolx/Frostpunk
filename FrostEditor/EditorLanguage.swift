import SwiftUI
import WebKit
import Observation

// Localize the presentation layer and preserve compiler input.
@Observable final class EditorLanguage {
    static let shared=EditorLanguage()
    private init() {}
    private static func initialEnglish() -> Bool {
        if let saved=UserDefaults.standard.object(forKey:"EditorEnglish") as? Bool {return saved}
        return Locale.preferredLanguages.first?.lowercased().hasPrefix("es") == false
    }
    var english=EditorLanguage.initialEnglish() {
        didSet {
            UserDefaults.standard.set(english,forKey:"EditorEnglish")
            NotificationCenter.default.post(name:Self.changed,object:nil)
        }
    }
    static let changed=Notification.Name("FrostEditorLanguageChanged")
    private static let tables:[[String:String]] = {
        guard let data=try? Data(contentsOf:EditorRuntime.code.appendingPathComponent("UIEnglish.plist")),
              let tables=try? PropertyListDecoder().decode([[String:String]].self,from:data),
              tables.count==2 else {return [[:],[:]]}
        return tables
    }()
    static var catalog:[String:String] {tables[1]}
    private static let dictionary=tables[0].merging(catalog){first,_ in first}
    private static let folded=Dictionary(dictionary.map{($0.key.lowercased(),$0.value)},uniquingKeysWith:{a,_ in a})
    static func translate(_ source:String)->String {
        if let translated=dictionary[source] {return translated}
        if source.isEmpty || source.count>2000 {return source}
        let clean=source.trimmingCharacters(in:.whitespacesAndNewlines)
        if clean.isEmpty {return source}
        if clean != source {
            let translated=translate(clean)
            return source.replacingOccurrences(of:clean,with:translated)
        }
        if let hit=folded[clean.lowercased()] {
            return clean.uppercased()==clean ? hit.uppercased():hit
        }
        if EditorRuntime.cache.path != "/",let game=GameLabels.english[clean] {return game}
        for joiner in ["\n"," · ","  /  ","   "," → ",": "] where clean.contains(joiner) {
            return clean.components(separatedBy:joiner).map(translate).joined(separator:joiner)
        }
        // Keep the numbers, IDs and names embedded in counters.
        let parts=clean.components(separatedBy:" ")
        guard parts.count>1,parts.count<=55 else {return source}
        var output=[String](),i=0
        while i<parts.count {
            if let first=parts[i].first,first.isLetter {
                var hit=false
                for j in stride(from:min(i+10,parts.count),through:i+1,by:-1) {
                    let sub=parts[i..<j].joined(separator:" ")
                    if let word=dictionary[sub] {
                        output.append(word);i=j;hit=true;break
                    }
                }
                if hit {continue}
            }
            output.append(parts[i]);i+=1
        }
        return output.joined(separator:" ")
    }
    // Preserve the model and form values of existing web panels.
    static func localizePanel(_ config:WKWebViewConfiguration,game:Bool=false) {
        guard shared.english else {return}
        let ui=game ? dictionary.merging(GameLabels.english){a,_ in a}:dictionary
        let routing=game ? ["law":GameLabels.tables.law,"event":GameLabels.tables.event]:[:]
        guard let bytes=try? JSONSerialization.data(withJSONObject:[ui,routing] as [Any]),
              let table=String(data:bytes,encoding:.utf8) else {return}
        let script="""
        (() => {
          const [words,routing] = \(table);
          const lookup = key => {
            const panel=typeof mode==='string' && Object.hasOwn(routing,mode)?routing[mode]:null;
            if(panel && Object.hasOwn(panel,key))return panel[key];
            return Object.hasOwn(words,key)?words[key]:key;
          };
          const part = key => {
            const exact=lookup(key);
            if(exact!==key)return exact;
            if (key===key.toUpperCase() && key.length>1) {
              const single=key[0]+key.slice(1).toLowerCase();
              if(Object.hasOwn(words,single))return words[single].toUpperCase();
            }
            return key.replace(/^Vídeo /u,'Video ').replace(/^Editar «(.+)»/u,(_,label)=>'Edit “'+lookup(label)+'”')
              .replace(/^([0-9–-]+) de ([0-9]+)$/u,'$1 of $2')
              .replace(/(\\d+) (condiciones|condición|efecto|efectos|días|horas)/gu,(_,n,w)=>n+' '+lookup(w));
          };
          const replace = s => {
            const key=s.trim();
            if(!key)return s;
            const exact=lookup(key);
            const label=exact!==key?exact:key.split(/(\\s+·\\s+)/u).map(part).join('');
            return s.replace(key,()=>label);
          };
          const shown=new WeakMap();
          const walk = n => {
            if (n.nodeType===3) {
              if (!n.parentElement || n.parentElement.closest('textarea,script,style,pre,code,[contenteditable=true]')) return;
              if(shown.get(n)===n.data)return;
              const translated=replace(n.data);
              if (translated!==n.data) {
                const parent=n.parentElement;
                if(parent.tagName==='OPTION'&&!parent.hasAttribute('value'))parent.value=parent.textContent;
                shown.set(n,translated);
                n.data=translated;
              }
            } else if(n.nodeType===1) {
              for(const attr of ['title','placeholder','aria-label']){
                const original=n.getAttribute(attr);
                if(original && replace(original)!==original && replace(replace(original))===replace(original))n.setAttribute(attr,replace(original));
              }
              for(const c of n.childNodes)walk(c);
            }
          };
          const ready=()=>{
            document.documentElement.lang='en';
            walk(document.body);
          new MutationObserver(list=>{
            for (const change of list){
              if(change.type==='childList') for(const node of change.addedNodes) walk(node);
              else walk(change.target);
            }
          }).observe(document.body,{subtree:true,childList:true,characterData:true,attributes:true,attributeFilter:['title','aria-label','placeholder']});
          };
          if(document.readyState==='loading')document.addEventListener('DOMContentLoaded',ready,{once:true});
          else ready();
        })();
        """
        config.userContentController.addUserScript(WKUserScript(source:script,injectionTime:.atDocumentStart,forMainFrameOnly:true))
    }
}
func tr(_ source:String)->String {
    EditorLanguage.shared.english ? EditorLanguage.translate(source):source
}
struct EditorLanguageSwitch:View {
    var body:some View {
        let en=EditorLanguage.shared.english
        Button { EditorLanguage.shared.english.toggle() } label:{
            VStack(spacing:5) {
                Image(systemName:"globe").font(.system(size:18))
                Text(en ? "EN":"ES").font(.system(size:11,weight:.bold))
            }.frame(width:31,height:48).contentShape(Rectangle())
        }.buttonStyle(.plain).foregroundStyle(ice).help(en ? "Cambiar a español":"Switch to English")
    }
}
