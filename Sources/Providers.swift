import AppKit

enum Service: String, CaseIterable, Identifiable {
    case codex, claude, grok, cursor
    var id: String { rawValue }
    var title: String {
        switch self {
        case .codex: return "OpenAI · Codex"
        case .claude: return "Claude"
        case .grok: return "Grok Bot"
        case .cursor: return "Grok Build"
        }
    }
    var logo: NSImage? {
        switch self {
        case .codex: return Logo.openAI
        case .claude: return Logo.claude
        case .grok: return Logo.grokBot
        case .cursor: return Logo.grokBuild
        }
    }
    var desktop: URL? {
        let apps: [String]
        switch self {
        case .codex: apps = ["Codex","ChatGPT"]
        case .grok: apps = ["Grok Bot"]
        case .cursor: apps = ["Grok Build","Cursor"]
        default: apps = []
        }
        return Self.app(apps)
    }
    static func app(_ apps:[String]) -> URL? {
        for name in apps {
            for root in ["/Applications",NSHomeDirectory()+"/Applications"] {
                let path = root + "/" + name + ".app"
                if FileManager.default.fileExists(atPath: path) { return URL(fileURLWithPath: path) }
            }
        }
        return nil
    }
    var command: String {
        switch self {
        case .claude: return "claude auth login"
        case .codex: return Codex.loginCommand
        case .grok, .cursor: return "cursor-agent login"
        }
    }
    /// Providers whose existing desktop or CLI login tinytoken reads itself.
    var login: Login.Product? {
        switch self {
        case .grok: return .grokBot
        case .cursor: return .grokBuild
        default: return nil
        }
    }
    func explain(_ problem: Login.Problem) -> String {
        let app = desktop?.deletingPathExtension().lastPathComponent ?? title
        switch problem {
        case .signedOut: return "No desktop or CLI login found. Sign in to \(app), then try again."
        case .needsPermission: return "tinytoken needs Keychain permission to read this login. Press Retry."
        case .denied: return "Keychain access was declined. Press Retry to be asked again."
        case .expired: return "The saved login has expired. Open \(app) to renew it, then try again."
        case .noQuota: return "Signed in, but this plan reports no individual quota."
        case .unreadable: return "Found a login for \(app), but couldn't read it."
        case .http(let code): return "Signed in, but the usage request failed (HTTP \(code))."
        case .offline: return "Couldn't reach the usage service. Check your connection."
        }
    }
    var sample: [Window] {
        func window(_ used:Double,_ minutes:Int,resetsIn:Double,name:String? = nil) -> Window {
            Window(usedPercent:used,windowMinutes:minutes,resetsAt:ISO8601DateFormatter().string(from:Date().addingTimeInterval(resetsIn*60)),name:name)
        }
        switch self {
        case .codex: return [window(36,300,resetsIn:134),window(61,10080,resetsIn:4800)]
        case .claude: return [window(24,300,resetsIn:196),window(87,10080,resetsIn:1580)]
        case .grok: return [window(35,10080,resetsIn:8080)]
        case .cursor: return [window(30,43200,resetsIn:21300,name:"First-party"),window(44,43200,resetsIn:21300,name:"Other models")]
        }
    }
}

struct Outcome {
    var windows: [Window] = []
    var problem: String?
    var date = Date()
}
extension Service {
    func read(interactive:Bool) async -> Outcome {
        switch self {
        case .grok, .cursor:
            switch await Login.read(self == .grok ? .grokBot : .grokBuild,interactive:interactive) {
            case .success(let reading): return Outcome(windows:reading.windows)
            case .failure(let problem): return Outcome(problem:explain(problem))
            }
        case .claude:
            let rows = ClaudeCLI.read()
            if !rows.isEmpty { return Outcome(windows:rows) }
            if let snapshot = Snapshot.read("claude") { return Outcome(windows:snapshot.windows,date:snapshot.date) }
            return Outcome(problem:ClaudeCLI.binary == nil ? "Claude Code isn't installed. tinytoken reads Claude usage through it."
                : "Claude Code returned no plan usage. Run claude auth login in Terminal, then reopen this menu.")
        case .codex:
            switch Codex.read() {
            case .success(let rows): return Outcome(windows:rows)
            case .failure(.notInstalled): return Outcome(problem:"Codex isn't installed. tinytoken reads OpenAI usage through it.")
            case .failure(.apiKey): return Outcome(problem:"No ChatGPT login in Codex. API keys have no plan limits, so sign in to Codex with ChatGPT.")
            case .failure(.signedOut): return Outcome(problem:"Codex is signed out or its login expired. Sign in with ChatGPT.")
            case .failure(.noLimits): return Outcome(problem:"Signed in, but Codex reports no plan limits.")
            case .failure(.failed): return Outcome(problem:"Codex didn't answer. Try again, or update Codex.")
            }
        }
    }
}
