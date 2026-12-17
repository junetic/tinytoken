import Foundation

/// Decides when a limit deserves a notification: once on reaching 80%, and once when that limit resets.
enum Alerts {
    static let threshold = 80.0
    /// Limits already announced, with the reset time known then.
    typealias State = [String:Date?]
    struct Note: Equatable { let title, body: String }

    static func check(_ windows: [Window], provider: String, title: String, state: State, now: Date) -> (notes: [Note], state: State) {
        guard !windows.isEmpty else { return ([],state) }
        var state = state, notes = [Note](), seen = Set<String>()
        for w in windows {
            let name = [w.group,w.label].compactMap { $0 }.joined(separator: " ")
            let key = provider+"/"+name
            seen.insert(key)
            if let announced = state[key] {
                let moved = announced.flatMap { old in w.reset.map { $0.timeIntervalSince(old) > 3600 } } ?? false
                let due = announced.map { $0 <= now } ?? false
                // Below 80% alone isn't a reset: readings can wobble around the threshold.
                if w.usedPercent < threshold && (moved || due || w.usedPercent < threshold/2) {
                    state.removeValue(forKey: key)
                    notes.append(Note(title: "\(title): \(name) limit reset", body: "Now at \(Int(w.usedPercent.rounded()))% used."))
                } else if moved && w.usedPercent >= threshold {
                    state.removeValue(forKey: key)
                }
            }
            if w.usedPercent >= threshold && state[key] == nil {
                state.updateValue(w.reset, forKey: key)
                notes.append(Note(title: "\(title): \(name) limit at \(Int(w.usedPercent.rounded()))%",
                                  body: w.reset == nil ? "No reset time reported." : "Resets in \(w.countdown(now))."))
            }
        }
        // Some providers drop a window entirely once it resets.
        for (key,reset) in state where key.hasPrefix(provider+"/") && !seen.contains(key) {
            guard let reset, reset <= now else { continue }
            state.removeValue(forKey: key)
            notes.append(Note(title: "\(title): \(key.dropFirst(provider.count+1)) limit reset", body: "You can use it again."))
        }
        return (notes,state)
    }

    static func load() -> State {
        UserDefaults.standard.data(forKey: "alerts").flatMap { try? JSONDecoder().decode(State.self, from: $0) } ?? [:]
    }
    static func save(_ state: State) { UserDefaults.standard.set(try? JSONEncoder().encode(state), forKey: "alerts") }
}
