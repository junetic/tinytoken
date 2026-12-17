import Foundation

enum Snapshot {
    static func file(_ provider:String) -> URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".tinytoken/\(provider).json")
    }
    static func reduce(_ input:Data) -> Data? {
        guard let json = try? JSONSerialization.jsonObject(with:input) as? [String:Any],
              let limits = json["rate_limits"] as? [String:Any] else { return nil }
        var windows = [[String:Any]]()
        for (key,minutes) in [("five_hour",300),("seven_day",10080)] {
            guard let info = limits[key] as? [String:Any],
                  let percent = info["used_percentage"] as? Double,
                  (0...100).contains(percent),
                  let epoch = info["resets_at"] as? Double else { continue }
            windows.append(["usedPercent":percent,"windowMinutes":minutes,
                            "resetsAt":ISO8601DateFormatter().string(from:Date(timeIntervalSince1970:epoch))])
        }
        return windows.isEmpty ? nil : try? JSONSerialization.data(withJSONObject:windows)
    }
    static func read(_ provider:String) -> (windows:[Window],date:Date)? {
        let file = file(provider)
        guard let date = try? file.resourceValues(forKeys:[.contentModificationDateKey]).contentModificationDate,
              let data = try? Data(contentsOf:file) else { return nil }
        let rows = Report.parse(data)
        return rows.isEmpty ? nil : (rows,date)
    }
}
