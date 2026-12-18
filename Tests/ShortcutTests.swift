import Foundation
import Carbon.HIToolbox

@MainActor func testShortcuts() {
    let name = "ShortcutTests."+UUID().uuidString
    let defaults = UserDefaults(suiteName:name)!
    defer { defaults.removePersistentDomain(forName:name) }
    let settings = Shortcuts(defaults:defaults)
    precondition(settings.value(.usage).label == "⌘⌥T")
    precondition(settings.value(.context).label == "⌘⌥⇧T")
    precondition(Combination.keys["T"] == UInt32(kVK_ANSI_T))
    precondition(Combination.keys.count == 26 && Set(Combination.keys.values).count == 26)
    precondition(Destination.usage.standard.modifiers.mask == UInt32(cmdKey | optionKey))
    precondition(Destination.context.standard.modifiers.mask == UInt32(cmdKey | optionKey | shiftKey))
    var usage = settings.value(.usage)
    usage.enabled = false
    settings.change(.usage,usage)
    precondition(settings.value(.context) == Destination.context.standard)
    let custom = Combination(letter:"C",modifiers:.controlOption)
    settings.change(.context,custom)
    let restored = Shortcuts(defaults:defaults)
    precondition(restored.value(.usage) == usage && restored.value(.context) == custom)
    print("Shortcut preference tests passed")
}
