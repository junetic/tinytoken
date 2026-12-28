import Foundation

struct Chat: Identifiable {
    let source: Service
    let key: String
    let title: String
    let directory: String?
    let date: Date
    /// Claude Desktop's own session ID. Set only for chats that open there instead of Terminal.
    var desktopID: String? = nil
    var id: String { source.rawValue + "/" + key }
    var project: String { directory.map { URL(fileURLWithPath:$0).lastPathComponent } ?? "" }
    var subtitle: String { [project,desktopID == nil ? source.contextName : "Claude Code · Desktop"].filter { !$0.isEmpty }.joined(separator:" · ") }
    func matches(_ search:String) -> Bool {
        search.isEmpty || (title+" "+subtitle).localizedStandardContains(search)
    }
    func age(_ now:Date) -> String {
        let seconds = max(0,Int(now.timeIntervalSince(date)))
        if seconds < 60 { return "now" }
        if seconds < 3600 { return "\(seconds/60)m" }
        if seconds < 86400 { return "\(seconds/3600)h" }
        if seconds < 604800 { return "\(seconds/86400)d" }
        return date.formatted(.dateTime.month(.abbreviated).day().year(.twoDigits))
    }
    func group(_ now:Date) -> String {
        let days = Calendar.current.dateComponents([.day],from:Calendar.current.startOfDay(for:date),to:Calendar.current.startOfDay(for:now)).day ?? 0
        return days <= 0 ? "Today" : days == 1 ? "Yesterday" : "Earlier"
    }
    var link: URL? {
        guard UUID(uuidString:key) != nil else { return nil }
        if let desktopID { return URL(string:"claude://code/continue?session="+desktopID) }
        switch source {
        case .grok: return URL(string:"grokbot://app/v1/agent?id="+key)
        case .cursor: return URL(string:"cursor://anysphere.cursor-deeplink/agent?id="+key)
        default: return nil
        }
    }
    func command(_ tool:String) -> String? {
        guard UUID(uuidString:key) != nil,source == .claude || source == .codex,
              let directory,directory.hasPrefix("/"),directory.rangeOfCharacter(from:.controlCharacters) == nil else { return nil }
        func quote(_ s:String) -> String { "'" + s.replacingOccurrences(of:"'",with:"'\\''") + "'" }
        return "cd -- "+quote(directory)+" && "+quote(tool)+(source == .claude ? " --resume " : " resume ")+key
    }
    static func sorted(_ rows:[Chat]) -> [Chat] {
        var seen = Set<String>()
        return rows.sorted { $0.date == $1.date ? $0.id < $1.id : $0.date > $1.date }.filter { seen.insert($0.id).inserted }
    }
    static func sample(_ now:Date) -> [Chat] {
        let data: [(Service,String,String?,Int)] = [
            (.claude,"Fix empty search results","Atlas",8),(.cursor,"Review checkout copy","Store",68),
            (.grok,"Plan a weekend in Kyoto",nil,184),(.codex,"Add keyboard shortcuts","Atlas",1490),
            (.cursor,"Simplify the welcome screen","Store",1720),(.grok,"Ideas for the newsletter",nil,4300)]
        return data.map { Chat(source:$0.0,key:$0.1,title:$0.1,directory:$0.2,date:now.addingTimeInterval(-Double($0.3)*60)) }
    }
}

extension Service {
    var contextName: String {
        switch self {
        case .claude: return "Claude Code · Terminal"
        case .codex: return "Codex CLI · Terminal"
        default: return title
        }
    }
}

struct History {
    var home = FileManager.default.homeDirectoryForCurrentUser
    typealias JSON = [String:Any]
    private func object(_ url:URL) -> JSON? {
        guard let data = try? Data(contentsOf:url) else { return nil }
        return try? JSONSerialization.jsonObject(with:data) as? JSON
    }
    private func children(_ path:String) throws -> [URL] {
        try FileManager.default.contentsOfDirectory(at:home.appendingPathComponent(path),includingPropertiesForKeys:nil,options:.skipsHiddenFiles)
    }
    func read(_ source:Service) throws -> [Chat] {
        switch source {
        case .cursor:
            // Project membership omits newer host-native chats. Migration also resets file mtimes.
            let folders = try children(".grok/agent-host-daemon/sessions")
            var result = [Chat]()
            for folder in folders {
                try Task.checkCancellation()
                let id = folder.lastPathComponent
                guard UUID(uuidString:id) != nil,let row = object(folder.appendingPathComponent("meta.json")),
                      row["sessionId"] as? String == id,row["isArchived"] as? Bool == false,
                      let ms = row["updatedAtMs"] as? Double,ms > 0,ms < 32503680000000 else { continue }
                let path = (row["workspacePaths"] as? [String])?.first
                result.append(Chat(source:source,key:id,title:label(row["title"],"Grok Build chat"),directory:path,date:Date(timeIntervalSince1970:ms/1000)))
            }
            return result
        case .grok:
            let files = try children("Library/Application Support/Grok Bot/sand-client-persistence").filter {
                $0.pathExtension == "blob" && decodedKey($0).hasSuffix(".roster.last-roster")
            }
            guard files.count == 1,let value = object(files[0])?["value"] as? JSON,
                  let rows = value["rows"] as? [JSON] else { throw CocoaError(.fileReadCorruptFile) }
            return rows.compactMap { row in
                guard let id = row["id"] as? String,UUID(uuidString:id) != nil,
                      row["isHiddenFromSidebar"] as? Bool == false,row["isRemovedFromSidebar"] as? Bool == false,
                      let ms = row["lastActivityAt"] as? Double,ms > 0,ms < 32503680000000 else { return nil }
                return Chat(source:source,key:id,title:label(row["name"],"Grok Bot chat"),directory:nil,date:Date(timeIntervalSince1970:ms/1000))
            }
        case .codex,.claude:
            let root = home.appendingPathComponent(source == .claude ? ".claude/projects" : ".codex/sessions")
            guard FileManager.default.isReadableFile(atPath:root.path),
                  let files = FileManager.default.enumerator(at:root,includingPropertiesForKeys:[.contentModificationDateKey],options:.skipsHiddenFiles) else { throw CocoaError(.fileReadNoSuchFile) }
            var result = [Chat]()
            var names = [String:String]()
            if source == .codex,let index = try? FileHandle(forReadingFrom:home.appendingPathComponent(".codex/session_index.jsonl")) {
                defer { try? index.close() }
                if let end = try? index.seekToEnd() {
                    try? index.seek(toOffset:end > 2097152 ? end-2097152 : 0)
                    if let data = try? index.read(upToCount:2097152) {
                        for line in data.split(separator:10) {
                            if let row = try? JSONSerialization.jsonObject(with:Data(line)) as? JSON,
                               let id = row["id"] as? String,let title = row["thread_name"] as? String {
                                names[id] = title
                            }
                        }
                    }
                }
            }
            for case let file as URL in files {
                try Task.checkCancellation()
                if file.lastPathComponent == "subagents" { files.skipDescendants(); continue }
                if file.pathExtension == "jsonl",let chat = cli(file,source,names) { result.append(chat) }
            }
            if source == .claude {
                // A chat that began in the CLI keeps opening in Terminal, even if Desktop also tracks it.
                let known = Set(result.map(\.key))
                result += try desktop().filter { !known.contains($0.key) }
            }
            return result
        }
    }
    /// Claude Desktop keeps a record per Claude Code session, grouped by account and organization.
    private func desktop() throws -> [Chat] {
        let root = home.appendingPathComponent("Library/Application Support/Claude/claude-code-sessions")
        guard let files = FileManager.default.enumerator(at:root,includingPropertiesForKeys:nil,options:.skipsHiddenFiles) else { return [] }
        var result = [Chat]()
        for case let file as URL in files {
            try Task.checkCancellation()
            let id = file.deletingPathExtension().lastPathComponent
            guard file.pathExtension == "json",id.hasPrefix("local_"),UUID(uuidString:String(id.dropFirst(6))) != nil,
                  let row = object(file),row["sessionId"] as? String == id,row["isArchived"] as? Bool != true,
                  let key = row["cliSessionId"] as? String,UUID(uuidString:key) != nil,
                  let ms = row["lastActivityAt"] as? Double,ms > 0,ms < 32503680000000 else { continue }
            result.append(Chat(source:.claude,key:key,title:label(row["title"],"Claude Code chat"),directory:row["cwd"] as? String,
                               date:Date(timeIntervalSince1970:ms/1000),desktopID:id))
        }
        return result
    }
    private func label(_ raw:Any?,_ fallback:String) -> String {
        guard let s = (raw as? String)?.trimmingCharacters(in:.whitespacesAndNewlines),!s.isEmpty else { return fallback }
        return String(s.prefix(200))
    }
    private func cli(_ file:URL,_ source:Service,_ names:[String:String]) -> Chat? {
        guard let handle = try? FileHandle(forReadingFrom:file) else { return nil }
        defer { try? handle.close() }
        guard let head = try? handle.read(upToCount:262144),
              let date = try? file.resourceValues(forKeys:[.contentModificationDateKey]).contentModificationDate else { return nil }
        var key:String?, folder:String?, name:String?
        for line in head.split(separator:10) {
            guard let row = try? JSONSerialization.jsonObject(with:Data(line)) as? JSON else { continue }
            if source == .codex {
                guard row["type"] as? String == "session_meta",let meta = row["payload"] as? JSON,
                      meta["originator"] as? String == "codex-tui" else { return nil }
                key = meta["id"] as? String
                folder = meta["cwd"] as? String
                name = meta["title"] as? String
                break
            }
            if let custom = row["customTitle"] as? String { name = custom }
            if key == nil,row["entrypoint"] as? String == "cli",row["isSidechain"] as? Bool != true,
               row["sessionId"] as? String == file.deletingPathExtension().lastPathComponent,let cwd = row["cwd"] as? String {
                key = row["sessionId"] as? String
                folder = cwd
                if name == nil { name = row["slug"] as? String }
            }
        }
        guard let key,UUID(uuidString:key) != nil,let folder,folder.hasPrefix("/") else { return nil }
        let fallback = URL(fileURLWithPath:folder).lastPathComponent+" · "+date.formatted(date:.abbreviated,time:.shortened)
        return Chat(source:source,key:key,title:label(names[key] ?? name,fallback),directory:folder,date:date)
    }
    private func decodedKey(_ file:URL) -> String {
        let alphabet = Array("abcdefghijklmnopqrstuvwxyz234567".utf8)
        var bytes = [UInt8](), bits = 0, acc:UInt16 = 0
        for ch in file.deletingPathExtension().lastPathComponent.utf8 {
            guard let i = alphabet.firstIndex(of:ch) else {return ""}
            acc = (acc << 5) | UInt16(i)
            bits += 5
            if bits >= 8 {
                bits -= 8
                bytes.append(UInt8(truncatingIfNeeded:acc >> bits))
            }
        }
        return String(decoding:bytes,as:UTF8.self)
    }
}

/// Terminal runs executable .command documents without Apple Events or a modal in the popover.
struct ResumeFile {
    let url: URL

    init(command:String) throws {
        let fm = FileManager.default
        let folder = fm.temporaryDirectory.appendingPathComponent("tinytoken-"+UUID().uuidString,isDirectory:true)
        try fm.createDirectory(at:folder,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
        url = folder.appendingPathComponent("Resume.command")
        let script = #"""
        #!/bin/bash
        /bin/rm -f -- "$0"
        /bin/rmdir "$(/usr/bin/dirname "$0")"
        \#(command)
        """#
        do {
            try Data(script.utf8).write(to:url,options:.withoutOverwriting)
            try fm.setAttributes([.posixPermissions:0o700],ofItemAtPath:url.path)
        } catch {
            remove()
            throw error
        }
    }

    func remove() {
        try? FileManager.default.removeItem(at:url)
        try? FileManager.default.removeItem(at:url.deletingLastPathComponent())
    }
}
