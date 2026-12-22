import Foundation
import Combine

/// A release version such as 0.10.2. Anything but numbers and dots is rejected.
struct Version: Comparable {
    let parts: [Int]
    init?(_ text:String) {
        let fields = (text.hasPrefix("v") ? String(text.dropFirst()) : text).split(separator:".",omittingEmptySubsequences:false)
        let numbers = fields.compactMap { $0.allSatisfy { ("0"..."9").contains($0) } ? Int($0) : nil }
        guard numbers.count == fields.count else { return nil }
        // 1.0 and 1.0.0 are the same version.
        parts = Array(numbers.reversed().drop { $0 == 0 }.reversed())
        label = numbers.map(String.init).joined(separator:".")
    }
    let label: String
    static func == (a:Version,b:Version) -> Bool { a.parts == b.parts }
    static func < (a:Version,b:Version) -> Bool { a.parts.lexicographicallyPrecedes(b.parts) }
}

/// Looks for a newer release on GitHub once a day. It only tells the user, and never downloads or installs anything.
@MainActor final class Updates: ObservableObject {
    nonisolated static let page = URL(string:"https://github.com/junetic/tinytoken/releases/latest")!
    nonisolated private static let api = URL(string:"https://api.github.com/repos/junetic/tinytoken/releases/latest")!
    nonisolated static let preference = "checkForUpdates"

    /// The newer version, if there is one.
    @Published private(set) var available: String?
    @Published private(set) var enabled: Bool
    private let current: Version?
    private let defaults: UserDefaults
    private let fetch: () async -> Data?
    private var checked: Date?

    init(current:String? = Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String,
         defaults:UserDefaults = .standard,fetch:@escaping () async -> Data? = Updates.download) {
        self.current = current.flatMap { Version($0) }
        self.defaults = defaults
        self.fetch = fetch
        enabled = defaults.object(forKey:Self.preference) as? Bool ?? true
    }

    func setEnabled(_ on:Bool) async {
        enabled = on
        defaults.set(on,forKey:Self.preference)
        checked = nil
        if on { await check() } else { available = nil }
    }

    /// Does nothing if the last answer is under a day old. A failed check doesn't count, since the Mac may be offline at login.
    func check(now:Date = Date()) async {
        guard enabled, let current, checked.map({ now.timeIntervalSince($0) >= 86_400 }) ?? true else { return }
        // Keep the last answer if this one fails. The setting may have been turned off meanwhile.
        guard let data = await fetch(), let latest = Self.parse(data), enabled else { return }
        checked = now
        available = latest > current ? latest.label : nil
    }

    nonisolated static func parse(_ data:Data) -> Version? {
        struct Release: Decodable { let tag_name: String }
        return (try? JSONDecoder().decode(Release.self,from:data)).flatMap { Version($0.tag_name) }
    }

    nonisolated private static func download() async -> Data? {
        let session = URLSession(configuration:.ephemeral)
        defer { session.finishTasksAndInvalidate() }
        guard let (data,response) = try? await session.data(for:URLRequest(url:api,timeoutInterval:20)),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return data
    }
}
