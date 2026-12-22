import Foundation

@MainActor func testUpdates() async {
    precondition(Version("0.10.0")! > Version("0.9.0")!)
    precondition(Version("1.0")! == Version("v1.0.0")! && Version("0.2.1")! > Version("0.2")!)
    precondition(Version("v0.3.0")!.label == "0.3.0")
    for bad in ["","v","1..2","1.","0.3.0-beta","-1.0","latest"] { precondition(Version(bad) == nil) }
    precondition(Updates.parse(Data("{}".utf8)) == nil && Updates.parse(Data("oops".utf8)) == nil)

    let name = "UpdateTests."+UUID().uuidString
    let defaults = UserDefaults(suiteName:name)!
    defer { defaults.removePersistentDomain(forName:name) }
    var tag: String? = "v0.3.0"
    var calls = 0
    let updates = Updates(current:"0.2.1",defaults:defaults) {
        calls += 1
        return tag.map { Data(#"{"tag_name":"\#($0)"}"#.utf8) }
    }
    let start = Date()
    await updates.check(now:start)
    precondition(updates.available == "0.3.0" && calls == 1)
    await updates.check(now:start.addingTimeInterval(86_000))
    precondition(calls == 1)
    // A failed check keeps the last answer, and the next one tries again.
    tag = nil
    await updates.check(now:start.addingTimeInterval(86_400))
    await updates.check(now:start.addingTimeInterval(86_700))
    precondition(updates.available == "0.3.0" && calls == 3)
    tag = "v0.4.0"
    await updates.check(now:start.addingTimeInterval(90_000))
    await updates.check(now:start.addingTimeInterval(93_600))
    precondition(updates.available == "0.4.0" && calls == 4)
    // The same or an older release isn't an update.
    for old in ["v0.2.1","v0.2.0"] {
        tag = old
        await updates.setEnabled(true)
        precondition(updates.available == nil)
    }
    tag = "v0.3.0"
    await updates.setEnabled(true)
    await updates.setEnabled(false)
    let before = calls
    await updates.check(now:start.addingTimeInterval(900_000))
    precondition(updates.available == nil && calls == before)
    precondition(!Updates(current:"0.2.1",defaults:defaults) { nil }.enabled)
    print("Update tests passed")
}
