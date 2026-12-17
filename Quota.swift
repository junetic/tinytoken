import Foundation

struct Window: Decodable {
    let usedPercent: Double
    let windowMinutes: Int?
    let resetsAt: String?
    var name: String? = nil
    /// Heading for limits that cover only some models.
    var group: String? = nil

    var label: String {
        if let name { return name }
        switch windowMinutes {
        case 300: return "Session"
        case 1440: return "Daily"
        case 10080: return "Weekly"
        case let n? where (40320...44640).contains(n): return "Monthly"
        case let n? where n > 0: return n % 60 == 0 ? "\(n / 60)h" : "\(n)m"
        default: return "Plan"
        }
    }

    var reset: Date? {
        guard let value = resetsAt else { return nil }
        let parser = ISO8601DateFormatter()
        if let date = parser.date(from: value) { return date }
        parser.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return parser.date(from: value)
    }

    func countdown(_ now: Date) -> String {
        guard let reset else { return "—" }
        let m = Int(ceil(reset.timeIntervalSince(now) / 60))
        if m <= 0 { return "Due" }
        if m >= 1440 { return "\(m/1440)d \((m/60)%24)h" }
        return m >= 60 ? "\(m/60)h \(m%60)m" : "\(m)m"
    }
}
/// Saved readings: however many windows the provider reported.
enum Report {
    static func parse(_ data: Data) -> [Window] {
        ((try? JSONDecoder().decode([Window].self, from: data)) ?? []).filter { (0...100).contains($0.usedPercent) }
    }
}
extension Array where Element == Window {
    /// The limit nearest to running out, which is what the menu bar icon shows.
    var closest: Window? { self.max { $0.usedPercent < $1.usedPercent } }
}
