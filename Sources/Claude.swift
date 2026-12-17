import Foundation

enum Tool {
    static let dirs = ["/opt/homebrew/bin","/usr/local/bin",NSHomeDirectory()+"/.local/bin",NSHomeDirectory()+"/.claude/local","/usr/bin","/bin"]
    static func find(_ name: String) -> String? {
        dirs.map { $0+"/"+name }.first { FileManager.default.isExecutableFile(atPath: $0) }
    }
    static func prepare(_ p: Process, _ binary: String, _ arguments: [String]) {
        p.executableURL = URL(fileURLWithPath: binary)
        p.currentDirectoryURL = FileManager.default.temporaryDirectory
        var environment = ProcessInfo.processInfo.environment
        environment["PATH"] = dirs.joined(separator: ":")
        environment["CLAUDECODE"] = nil
        p.environment = environment
        p.arguments = arguments
        p.standardInput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
    }
    static func run(_ binary: String, _ arguments: [String]) -> Data? {
        let p = Process(), out = Pipe()
        prepare(p, binary, arguments)
        p.standardOutput = out
        do { try p.run() } catch { return nil }
        DispatchQueue.global().asyncAfter(deadline: .now()+30) {
            if p.isRunning { p.terminate() }
        }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return p.terminationStatus == 0 ? data : nil
    }
}

/// Asks Claude Code for its own /usage report. It runs locally, uses no tokens,
/// and tinytoken never sees the login.
enum ClaudeCLI {
    static var binary: String? { Tool.find("claude") }
    static func read() -> [Window] {
        guard let binary, let data = Tool.run(binary, ["-p","/usage","--output-format","json","--safe-mode","--no-session-persistence"]),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String:Any],
              let text = json["result"] as? String else { return [] }
        return parse(text)
    }
    static func parse(_ text: String, now: Date = Date()) -> [Window] {
        let pattern = try! NSRegularExpression(pattern: #"^Current (session|week)(?: \(([^)]+)\))?: <?([0-9.]+)% used(?:.*resets (.+?) \(([^)]+)\))?"#, options: .anchorsMatchLines)
        return pattern.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { match in
            func group(_ i: Int) -> String? { Range(match.range(at: i), in: text).map { String(text[$0]) } }
            guard let percent = group(3).flatMap(Double.init), (0...100).contains(percent) else { return nil }
            let session = group(1) == "session"
            let reset = group(4).flatMap { date($0, zone: group(5) ?? "", now: now) }
            let model = session || group(2) == "all models" ? nil : group(2)
            return Window(usedPercent: percent, windowMinutes: session ? 300 : 10080,
                          resetsAt: reset.map { ISO8601DateFormatter().string(from: $0) }, name: model)
        }
    }
    /// "Dec 17 at 7:40pm", "Dec 17 at 6pm" or "7:40pm". The year and sometimes the day are implied.
    private static func date(_ text: String, zone: String, now: Date) -> Date? {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: zone) ?? .current
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = calendar
        f.timeZone = calendar.timeZone
        for format in ["MMM d 'at' h:mma","MMM d 'at' ha","h:mma","ha"] {
            f.dateFormat = format
            guard let parsed = f.date(from: text) else { continue }
            var parts = calendar.dateComponents([.month,.day,.hour,.minute], from: parsed)
            if !format.hasPrefix("MMM") { parts.month = nil; parts.day = nil }
            // Start slightly in the past so a reset that is just due doesn't jump ahead a year.
            return calendar.nextDate(after: now.addingTimeInterval(-3600), matching: parts, matchingPolicy: .nextTime)
        }
        return nil
    }
}
