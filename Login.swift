import Foundation
import Security
import CommonCrypto
import SQLite3

/// Reuses a login the user already has: the desktop app first, then the CLI.
/// Read-only. Tokens stay in memory, go only to the provider's own API, and are never refreshed,
/// because rotating a refresh token could sign the user out of the app that owns it.
enum Login {
    enum Product { case grokBuild, grokBot }
    enum Problem: Error, Equatable {
        case signedOut, needsPermission, denied, expired, noQuota, unreadable, http(Int), offline
    }
    struct Reading {
        let windows: [Window]
        let source: String
    }
    struct Source {
        let name: String
        let token: (_ interactive: Bool) throws -> String
    }

    static func sources(_ product: Product) -> [Source] {
        let cli = Source(name: "CLI login", token: cliToken)
        switch product {
        case .grokBuild: return [Source(name: "desktop login", token: buildToken), cli]
        case .grokBot: return [Source(name: "desktop login", token: botToken), cli]
        }
    }

    /// Returns the first source that yields a quota, or the most useful reason none did.
    static func read(_ product: Product, interactive: Bool) async -> Result<Reading,Problem> {
        await read(sources(product), interactive: interactive) { try await usage(product, token: $0) }
    }
    static func read(_ sources: [Source], interactive: Bool,
                     usage: (String) async throws -> [Window]) async -> Result<Reading,Problem> {
        var problem = Problem.signedOut
        for source in sources {
            do {
                let token = try source.token(interactive)
                if isExpired(token) { throw Problem.expired }
                return .success(Reading(windows: try await usage(token), source: source.name))
            } catch {
                if problem == .signedOut { problem = error as? Problem ?? .offline }
            }
        }
        return .failure(problem)
    }

    // MARK: Desktop and CLI tokens

    private static var support: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
    }

    /// Grok Build (Cursor.app) keeps its token in VS Code's global state database.
    private static func buildToken(_ interactive: Bool) throws -> String {
        let file = support.appendingPathComponent("Cursor/User/globalStorage/state.vscdb")
        guard FileManager.default.fileExists(atPath: file.path) else { throw Problem.signedOut }
        let stored = try databaseValue(file, key: "cursorAuth/accessToken")
        let prefix = "cursor-safe-storage:v1:"
        guard stored.hasPrefix(prefix) else { return stored }
        return try unseal(String(stored.dropFirst(prefix.count)), app: "Cursor", interactive)
    }

    /// Grok Bot keeps one encrypted token per saved account and names the active one.
    private static func botToken(_ interactive: Bool) throws -> String {
        guard let data = try? Data(contentsOf: support.appendingPathComponent("Grok Bot/sand-secrets.json")) else { throw Problem.signedOut }
        guard let sealed = activeBotSecret(data) else { throw Problem.signedOut }
        return try unseal(sealed, app: "Grok Bot", interactive)
    }
    static func activeBotSecret(_ data: Data) -> String? {
        guard let file = try? JSONSerialization.jsonObject(with: data) as? [String:Any],
              let saved = file["cursor-accounts"] as? String,
              let record = try? JSONSerialization.jsonObject(with: Data(saved.utf8)) as? [String:Any],
              let active = record["active"] as? String,
              let accounts = record["accounts"] as? [String:[String:String]] else { return nil }
        return accounts[active]?["cursor-access-token"]
    }

    /// cursor-agent uses the Keychain, or ~/.cursor/auth.json when configured for file storage.
    private static func cliToken(_ interactive: Bool) throws -> String {
        do {
            return try keychain(service: "cursor-access-token", account: "cursor-user", interactive)
        } catch Problem.signedOut {
            let file = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".cursor/auth.json")
            guard let data = try? Data(contentsOf: file),
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String:Any],
                  let token = json["accessToken"] as? String, !token.isEmpty else { throw Problem.signedOut }
            return token
        }
    }

    private static func databaseValue(_ file: URL, key: String) throws -> String {
        var db: OpaquePointer?, query: OpaquePointer?
        defer { sqlite3_finalize(query); sqlite3_close(db) }
        guard sqlite3_open_v2(file.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else { throw Problem.unreadable }
        sqlite3_busy_timeout(db, 2000)
        guard sqlite3_prepare_v2(db, "SELECT value FROM ItemTable WHERE key = ?", -1, &query, nil) == SQLITE_OK else { throw Problem.unreadable }
        let copy = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        sqlite3_bind_text(query, 1, key, -1, copy)
        switch sqlite3_step(query) {
        case SQLITE_ROW:
            guard let text = sqlite3_column_text(query, 0) else { throw Problem.signedOut }
            let value = String(cString: text)
            if value.isEmpty { throw Problem.signedOut }
            return value
        case SQLITE_DONE: throw Problem.signedOut
        default: throw Problem.unreadable
        }
    }

    // MARK: Keychain

    private static let lock = NSLock()
    private static var appKeys = [String:String]()

    private static func unseal(_ sealed: String, app: String, _ interactive: Bool) throws -> String {
        lock.lock()
        let cached = appKeys[app]
        lock.unlock()
        let password = try cached ?? keychain(service: app + " Safe Storage", account: app + " Key", interactive)
        guard let token = decrypt(sealed, password: password) else { throw Problem.unreadable }
        lock.lock()
        appKeys[app] = password
        lock.unlock()
        return token
    }

    /// macOS asks the user before handing over another app's item. Background refreshes
    /// must not raise that dialog, so they fail with needsPermission instead.
    private static func keychain(service: String, account: String, _ interactive: Bool) throws -> String {
        lock.lock()
        defer { lock.unlock() }
        SecKeychainSetUserInteractionAllowed(interactive)
        defer { SecKeychainSetUserInteractionAllowed(true) }
        let query: [CFString:Any] = [kSecClass:kSecClassGenericPassword,kSecAttrService:service,
                                     kSecAttrAccount:account,kSecReturnData:true,kSecMatchLimit:kSecMatchLimitOne]
        var item: CFTypeRef?
        switch SecItemCopyMatching(query as CFDictionary, &item) {
        case errSecSuccess:
            guard let data = item as? Data, !data.isEmpty else { throw Problem.signedOut }
            return String(decoding: data, as: UTF8.self)
        case errSecItemNotFound: throw Problem.signedOut
        case errSecUserCanceled: throw Problem.denied
        case errSecInteractionNotAllowed: throw Problem.needsPermission
        case errSecAuthFailed: throw interactive ? Problem.denied : Problem.needsPermission
        default: throw Problem.unreadable
        }
    }

    /// Electron safeStorage on macOS: "v10" + AES-128-CBC, key from PBKDF2-SHA1.
    static func decrypt(_ base64: String, password: String) -> String? {
        guard let data = Data(base64Encoded: base64), data.count > 3, data.prefix(3) == Data("v10".utf8) else { return nil }
        let body = [UInt8](data.dropFirst(3)), salt = [UInt8]("saltysalt".utf8)
        var key = [UInt8](repeating: 0, count: kCCKeySizeAES128)
        guard CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), password, password.utf8.count, salt, salt.count,
                                   CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA1), 1003, &key, key.count) == kCCSuccess else { return nil }
        let iv = [UInt8](repeating: 0x20, count: kCCBlockSizeAES128)
        var out = [UInt8](repeating: 0, count: body.count + kCCBlockSizeAES128), size = 0
        guard CCCrypt(CCOperation(kCCDecrypt), CCAlgorithm(kCCAlgorithmAES), CCOptions(kCCOptionPKCS7Padding),
                      key, key.count, iv, body, body.count, &out, out.count, &size) == kCCSuccess else { return nil }
        return String(bytes: out.prefix(size), encoding: .utf8)
    }

    static func isExpired(_ token: String, now: Date = Date()) -> Bool {
        let parts = token.split(separator: ".")
        guard parts.count == 3 else { return false }
        var body = parts[1].replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while body.count % 4 != 0 { body += "=" }
        guard let data = Data(base64Encoded: body),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String:Any],
              let exp = json["exp"] as? Double else { return false }
        return exp <= now.timeIntervalSince1970
    }

    // MARK: Usage

    private static func usage(_ product: Product, token: String) async throws -> [Window] {
        let windows: [Window]
        switch product {
        case .grokBuild:
            // Plan info only refines the period and reset, so usage still shows if it fails.
            async let plan = try? call("GetPlanInfo", token: token)
            windows = buildWindows(try await call("GetCurrentPeriodUsage", token: token), plan: await plan)
        case .grokBot:
            windows = botWindows(try await call("GetSandUsageStatus", token: token))
        }
        if windows.isEmpty { throw Problem.noQuota }
        return windows
    }
    private static func call(_ method: String, token: String) async throws -> Data {
        var request = URLRequest(url: URL(string: "https://api2.cursor.sh/aiserver.v1.DashboardService/" + method)!, timeoutInterval: 20)
        request.httpMethod = "POST"
        request.httpBody = Data("{}".utf8)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("1", forHTTPHeaderField: "Connect-Protocol-Version")
        request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        let session = URLSession(configuration: .ephemeral)
        defer { session.finishTasksAndInvalidate() }
        guard let (data, response) = try? await session.data(for: request) else { throw Problem.offline }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status == 401 { throw Problem.expired }
        guard status == 200 else { throw Problem.http(status) }
        return data
    }

    /// Same rule as Grok Build's own usage view: a separate percentage for third-party
    /// models means two pools, otherwise there is one.
    static func buildWindows(_ data: Data, plan info: Data? = nil) -> [Window] {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String:Any],
              let usage = json["planUsage"] as? [String:Any] else { return [] }
        let root = info.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String:Any] }
        let plan = root?["planInfo"] as? [String:Any]
        func date(_ value: Any?) -> Date? { number(value).flatMap { $0 > 0 ? Date(timeIntervalSince1970: $0 / 1000) : nil } }
        let end = date(plan?["includedUsageResetsAt"]) ?? date(json["billingCycleEnd"])
        let weekly = plan?["includedUsagePeriod"] as? String == "INCLUDED_USAGE_PERIOD_WEEKLY"
        let start = weekly ? end?.addingTimeInterval(-7*86400) : date(json["billingCycleStart"])
        let firstParty = number(usage["autoPercentUsed"])
        if let other = number(usage["apiPercentUsed"]) {
            return [window(firstParty ?? 0, from: start, to: end, name: "First-party"), window(other, from: start, to: end, name: "Other models")]
        }
        var percent = firstParty ?? number(usage["totalPercentUsed"])
        if percent == nil, let limit = number(usage["limit"]), limit > 0 {
            percent = (number(usage["includedSpend"]) ?? 0) / limit * 100
        }
        return percent.map { [window($0, from: start, to: end)] } ?? []
    }

    static func botWindows(_ data: Data) -> [Window] {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String:Any],
              json["usesPooledEnterpriseAllowance"] as? Bool != true,
              let percent = number(json["usagePercent"]) else { return [] }
        let date = { (key: String) in
            Window(usedPercent: 0, windowMinutes: nil, resetsAt: json[key] as? String).reset
        }
        return [window(percent, from: date("currentPeriodStart"), to: date("nextResetTimestampUtc"))]
    }

    /// Protobuf JSON writes 64-bit integers as strings.
    private static func number(_ value: Any?) -> Double? {
        let n = (value as? NSNumber)?.doubleValue ?? (value as? String).flatMap(Double.init)
        return n.flatMap { $0.isFinite ? $0 : nil }
    }
    private static func window(_ percent: Double, from start: Date?, to end: Date?, name: String? = nil) -> Window {
        var minutes: Int?
        if let start, let end, end > start {
            let n = Int((end.timeIntervalSince(start) / 60).rounded())
            minutes = abs(n - 10080) <= 60 ? 10080 : n
        }
        return Window(usedPercent: min(max(percent, 0), 100), windowMinutes: minutes,
                      resetsAt: end.map { ISO8601DateFormatter().string(from: $0) }, name: name)
    }
}
