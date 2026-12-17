import Foundation

/// Asks Codex's own local app-server for plan limits. Codex uses its login; tinytoken never reads it.
enum Codex {
    enum Problem: Error, Equatable { case notInstalled, apiKey, signedOut, noLimits, failed }

    /// The CLI if installed, otherwise the copy bundled with the desktop app or the editor extension.
    static var binary: String? {
        if let cli = Tool.find("codex") { return cli }
        let files = FileManager.default
        for root in ["/Applications",NSHomeDirectory()+"/Applications"] {
            for app in ["Codex","ChatGPT"] {
                let path = "\(root)/\(app).app/Contents/Resources/codex"
                if files.isExecutableFile(atPath: path) { return path }
            }
        }
        #if arch(arm64)
        let arch = "macos-aarch64"
        #else
        let arch = "macos-x86_64"
        #endif
        for editor in [".cursor",".vscode"] {
            let root = NSHomeDirectory()+"/\(editor)/extensions"
            let versions = ((try? files.contentsOfDirectory(atPath: root)) ?? []).filter { $0.hasPrefix("openai.chatgpt-") }
                .sorted { $0.compare($1, options: .numeric) == .orderedDescending }
            for version in versions {
                let path = "\(root)/\(version)/bin/\(arch)/codex"
                if files.isExecutableFile(atPath: path) { return path }
            }
        }
        return nil
    }
    static var loginCommand: String {
        guard Tool.find("codex") == nil, let binary else { return "codex login" }
        return "'\(binary)' login"
    }

    static func read() -> Result<[Window],Problem> {
        guard let binary else { return .failure(.notInstalled) }
        let p = Process(), input = Pipe(), output = Pipe()
        Tool.prepare(p, binary, ["app-server"])
        p.standardInput = input
        p.standardOutput = output
        do { try p.run() } catch { return .failure(.failed) }
        defer { if p.isRunning { p.terminate() } }
        DispatchQueue.global().asyncAfter(deadline: .now()+20) { if p.isRunning { p.terminate() } }
        let requests = #"{"id":1,"method":"initialize","params":{"clientInfo":{"name":"tinytoken","title":"tinytoken","version":"0.1"}}}"# + "\n"
            + #"{"method":"initialized"}"# + "\n" + #"{"id":2,"method":"account/rateLimits/read"}"# + "\n"
        // Throws instead of raising SIGPIPE's exception if the server exits early.
        guard (try? input.fileHandleForWriting.write(contentsOf: Data(requests.utf8))) != nil else { return .failure(.failed) }
        var buffer = Data()
        while true {
            let chunk = output.fileHandleForReading.availableData
            if chunk.isEmpty { return .failure(.failed) }
            buffer.append(chunk)
            while let end = buffer.firstIndex(of: 10) {
                let line = Data(buffer[buffer.startIndex..<end])
                buffer = Data(buffer[(end+1)...])
                if let result = parse(line) { return result }
            }
        }
    }
    /// Nil for any message other than the reply to request 2.
    static func parse(_ line: Data) -> Result<[Window],Problem>? {
        guard let json = try? JSONSerialization.jsonObject(with: line) as? [String:Any], json["id"] as? Int == 2 else { return nil }
        if let error = json["error"] as? [String:Any] {
            let message = (error["message"] as? String ?? "").lowercased()
            if message.contains("chatgpt authentication required") { return .failure(.apiKey) }
            return .failure(message.contains("auth") || message.contains("login") ? .signedOut : .failed)
        }
        guard let result = json["result"] as? [String:Any], let main = result["rateLimits"] as? [String:Any] else { return .failure(.noLimits) }
        // Plans can have extra limits for particular models, alongside the main one.
        let mainID = main["limitId"] as? String ?? "codex"
        let extra = (result["rateLimitsByLimitId"] as? [String:Any] ?? [:]).filter { $0.key != mainID }.sorted { $0.key < $1.key }
        let windows = self.windows(main, group: nil) + extra.flatMap { id, value -> [Window] in
            guard let limit = value as? [String:Any] else { return [] }
            return self.windows(limit, group: limit["limitName"] as? String ?? id)
        }
        return windows.isEmpty ? .failure(.noLimits) : .success(windows)
    }
    private static func windows(_ limit: [String:Any], group: String?) -> [Window] {
        ["primary","secondary"].compactMap { key in
            guard let w = limit[key] as? [String:Any], let percent = w["usedPercent"] as? Double else { return nil }
            let reset = (w["resetsAt"] as? Double).map { ISO8601DateFormatter().string(from: Date(timeIntervalSince1970: $0)) }
            return Window(usedPercent: min(max(percent,0),100), windowMinutes: w["windowDurationMins"] as? Int, resetsAt: reset, group: group)
        }
    }
}
