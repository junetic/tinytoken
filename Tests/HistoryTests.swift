import Foundation

func testHistory() throws {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? fm.removeItem(at:root) }
    func write(_ path:String,_ object:[String:Any]) throws {
        let url = root.appendingPathComponent(path)
        try fm.createDirectory(at:url.deletingLastPathComponent(),withIntermediateDirectories:true)
        try JSONSerialization.data(withJSONObject:object).write(to:url)
    }
    let reader = History(home:root)
    let id = UUID().uuidString, old = UUID().uuidString
    let now = Date(timeIntervalSince1970:1800000000)
    for (key,seconds,archived) in [(id,480,false),(old,6000000,false),(UUID().uuidString,0,true)] {
        try write(".grok/agent-host-daemon/sessions/"+key+"/meta.json",
                  ["sessionId":key,"title":"Résumé","updatedAtMs":(1800000000-seconds)*1000,
                   "isArchived":archived,"workspacePaths":["/tmp/Atlas"]])
    }
    // The newest session has no Cursor project membership. Both files have today's mtime.
    let list = Chat.sorted(try reader.read(.cursor))
    precondition(list.count == 2 && list.first?.key == id && list.last?.key == old)
    precondition(list[0].age(now) == "8m" && list[0].group(now) == "Today")
    precondition(list[1].group(now) == "Earlier" && list[1].age(now) != "now")
    precondition(list[0].matches("resume") && list[0].matches("atlas") && !list[0].matches("other"))
    precondition(list[0].link?.absoluteString == "cursor://anysphere.cursor-deeplink/agent?id="+id)
    let path = ".claude/projects/example/"+id+".jsonl"
    let dir = "/tmp/John's Project"
    try write(path,["sessionId":id,"cwd":dir,"entrypoint":"cli"])
    let cli = try reader.read(.claude)
    precondition(cli.count == 1 && Chat.sorted(list+cli+cli).count == 3)
    precondition(cli[0].command("/bin/claude") == "cd -- '/tmp/John'\\''s Project' && '/bin/claude' --resume "+id)
    try write(path,["sessionId":id,"cwd":dir,"entrypoint":"sdk-cli"])
    let sdk = try reader.read(.claude)
    precondition(sdk.isEmpty)
    for name in ["Codex Desktop","codex-tui","codex_vscode"] {
        try write(".codex/sessions/"+name+".jsonl",["type":"session_meta","payload":["id":id,"cwd":dir,"originator":name]])
    }
    let codex = try reader.read(.codex)
    precondition(codex.count == 1 && codex.first?.command("/bin/codex")?.hasSuffix(" resume "+id) == true)
    let bot = Chat(source:.grok,key:id,title:"Bot",directory:nil,date:now)
    precondition(bot.link?.absoluteString == "grokbot://app/v1/agent?id="+id)
    precondition(Chat.sample(now).allSatisfy { $0.link == nil && $0.command("demo") == nil })
    let project = root.appendingPathComponent("John's $(false) project")
    try fm.createDirectory(at:project,withIntermediateDirectories:true)
    for source in [Service.claude,.codex] {
        let chat = Chat(source:source,key:id,title:"Test",directory:project.path,date:now)
        let tool = root.appendingPathComponent("fake "+source.rawValue)
        let stub = "#!/bin/bash\npwd -P\nprintf '%s\\n' \"$@\"\n"
        try Data(stub.utf8).write(to:tool)
        try fm.setAttributes([.posixPermissions:0o700],ofItemAtPath:tool.path)
        let file = try ResumeFile(command:chat.command(tool.path)!)
        let process = Process(), output = Pipe()
        process.executableURL = file.url
        process.standardOutput = output
        try process.run()
        process.waitUntilExit()
        let lines = String(decoding:output.fileHandleForReading.readDataToEndOfFile(),as:UTF8.self).split(separator:"\n").map(String.init)
        precondition(process.terminationStatus == 0)
        precondition(lines.count == 3 && Array(lines.dropFirst()) == [source == .claude ? "--resume" : "resume",id], "Unexpected test arguments: "+lines.description)
        // macOS can report /var/folders as /private/var/folders through pwd -P.
        let actual = try fm.attributesOfItem(atPath:lines[0])
        let expected = try fm.attributesOfItem(atPath:project.path)
        precondition(actual[.systemFileNumber] as? NSNumber == expected[.systemFileNumber] as? NSNumber)
        precondition(actual[.systemNumber] as? NSNumber == expected[.systemNumber] as? NSNumber)
        precondition(!fm.fileExists(atPath:file.url.deletingLastPathComponent().path))
    }
    print("Terminal resume script tests passed")
    print("History tests passed")
}
