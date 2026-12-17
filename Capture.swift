import Foundation
/// Status line helper: tinytoken-status claude. Reads Claude Code's JSON on stdin, keeps only quota fields.
@main struct Capture {
    static func main() throws {
        let provider = CommandLine.arguments.dropFirst().first ?? ""
        guard provider == "claude" else {
            FileHandle.standardError.write(Data("usage: tinytoken-status claude\n".utf8))
            exit(64)
        }
        let input = FileHandle.standardInput.readDataToEndOfFile()
        guard let safe = Snapshot.reduce(input) else { return }
        let file = Snapshot.file(provider)
        try FileManager.default.createDirectory(at:file.deletingLastPathComponent(),withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
        try safe.write(to:file,options:.atomic)
        print(Report.parse(safe).map { "\($0.label) \(Int($0.usedPercent))%" }.joined(separator:" · "))
    }
}
