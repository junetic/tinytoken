import SwiftUI
import Carbon.HIToolbox

enum Destination: Int, CaseIterable {
    case usage = 1, context
    var title: String { self == .usage ? "Usage" : "Recent" }
    var preference: String { "shortcut."+title }
    var standard: Combination { Combination(letter:"T",modifiers:self == .usage ? .commandOption : .commandOptionShift) }
}

struct Combination: Equatable, Codable {
    enum Modifiers: String, CaseIterable, Codable {
        case commandOption = "⌘⌥", commandOptionShift = "⌘⌥⇧", controlOption = "⌃⌥", controlOptionShift = "⌃⌥⇧", controlCommand = "⌃⌘", controlCommandShift = "⌃⌘⇧"
        var mask: UInt32 {
            switch self {
            case .commandOption: return UInt32(cmdKey | optionKey)
            case .commandOptionShift: return UInt32(cmdKey | optionKey | shiftKey)
            case .controlOption: return UInt32(controlKey | optionKey)
            case .controlOptionShift: return UInt32(controlKey | optionKey | shiftKey)
            case .controlCommand: return UInt32(controlKey | cmdKey)
            case .controlCommandShift: return UInt32(controlKey | cmdKey | shiftKey)
            }
        }
    }
    // Physical key codes, using US keyboard labels.
    static let keys = Dictionary(uniqueKeysWithValues:zip("ABCDEFGHIJKLMNOPQRSTUVWXYZ".map(String.init),
        [0,11,8,2,14,3,5,4,34,38,40,37,46,45,31,35,12,15,1,17,32,9,13,7,16,6] as [UInt32]))
    var letter: String
    var modifiers: Modifiers
    var enabled = true
    var label: String { enabled ? modifiers.rawValue+letter : "Off" }
}

private let signature: UInt32 = 0x54494E59
private func handleShortcut(_ handler:EventHandlerCallRef?,_ event:EventRef?,_ data:UnsafeMutableRawPointer?) -> OSStatus {
    var id = EventHotKeyID()
    guard let event,let data,
          GetEventParameter(event,EventParamName(kEventParamDirectObject),EventParamType(typeEventHotKeyID),
                            nil,MemoryLayout<EventHotKeyID>.size,nil,&id) == noErr,
          id.signature == signature,let destination = Destination(rawValue:Int(id.id)) else { return OSStatus(eventNotHandledErr) }
    let manager = Unmanaged<Shortcuts>.fromOpaque(data).takeUnretainedValue()
    DispatchQueue.main.async { manager.onPress?(destination) }
    return noErr
}

@MainActor final class Shortcuts: ObservableObject {
    @Published private(set) var bindings: [Destination:Combination] = [:]
    @Published private(set) var problems = [Destination:String]()
    var onPress: ((Destination)->Void)?
    private var handler: EventHandlerRef?
    private var refs = [Destination:EventHotKeyRef]()
    private let defaults: UserDefaults
    init(defaults:UserDefaults = .standard) {
        self.defaults = defaults
        for d in Destination.allCases {
            bindings[d] = defaults.data(forKey:d.preference).flatMap { try? JSONDecoder().decode(Combination.self,from:$0) } ?? d.standard
        }
    }
    func start() {
        guard handler == nil else { register(); return }
        var type = EventTypeSpec(eventClass:OSType(kEventClassKeyboard),eventKind:UInt32(kEventHotKeyPressed))
        let status = InstallEventHandler(GetApplicationEventTarget(),handleShortcut,1,&type,Unmanaged.passUnretained(self).toOpaque(),&handler)
        if status != noErr { handler = nil }
        register()
    }
    func stop() {
        for ref in refs.values { UnregisterEventHotKey(ref) }
        refs.removeAll()
        if let handler { RemoveEventHandler(handler); self.handler = nil }
    }
    func value(_ d:Destination) -> Combination { bindings[d] ?? d.standard }
    func change(_ d:Destination,_ combo:Combination) {
        bindings[d] = combo
        defaults.set(try? JSONEncoder().encode(combo),forKey:d.preference)
        register(changed:d)
    }
    private func register(changed:Destination? = nil) {
        if let changed,let previous = refs.removeValue(forKey:changed) { UnregisterEventHotKey(previous) }
        problems.removeAll()
        for d in Destination.allCases where refs[d] == nil {
            let combo = value(d)
            guard combo.enabled else { continue }
            guard let code = Combination.keys[combo.letter],handler != nil else {
                problems[d] = "Couldn’t register the shortcut."
                continue
            }
            if refs.keys.contains(where:{ value($0) == combo }) {
                problems[d] = "Already assigned to the other tab."
                continue
            }
            let id = EventHotKeyID(signature:signature,id:UInt32(d.rawValue))
            var ref: EventHotKeyRef?
            let status = RegisterEventHotKey(code,combo.modifiers.mask,id,GetApplicationEventTarget(),0,&ref)
            if status == noErr,let ref {
                refs[d] = ref
            } else {
                problems[d] = status == eventHotKeyExistsErr ? "Already in use. Choose another shortcut." : "Registration failed (\(status))."
            }
        }
    }
}

struct ShortcutSettings: View {
    @ObservedObject var shortcuts: Shortcuts
    @ObservedObject var updates: Updates
    var body: some View {
        VStack(alignment:.leading,spacing:8) {
            Text("Global shortcuts").fontWeight(.medium)
            ForEach(Destination.allCases,id:\.self) { d in
                let combo = Binding(get:{ shortcuts.value(d) },set:{ shortcuts.change(d,$0) })
                HStack {
                    Toggle(d.title,isOn:combo.enabled).toggleStyle(.checkbox)
                    Spacer()
                    Picker("Modifiers for "+d.title,selection:combo.modifiers) {
                        ForEach(Combination.Modifiers.allCases,id:\.self) { Text($0.rawValue) }
                    }.labelsHidden().frame(width:90).disabled(!combo.wrappedValue.enabled)
                    Picker("Key for "+d.title,selection:combo.letter) {
                        ForEach(Combination.keys.keys.sorted(),id:\.self) { Text($0) }
                    }.labelsHidden().frame(width:54).disabled(!combo.wrappedValue.enabled)
                }
                if let problem = shortcuts.problems[d] {
                    Text(d.title+" · "+problem).font(.caption).fixedSize(horizontal:false,vertical:true)
                }
            }
            HStack {
                Text("US key positions").foregroundStyle(.secondary)
                Spacer()
                if !shortcuts.problems.isEmpty { Button("Retry") { shortcuts.start() } }
                Button("Restore defaults") {
                    for d in Destination.allCases { shortcuts.change(d,d.standard) }
                }
            }.font(.caption)
            Divider()
            Toggle("Check for updates daily",isOn:Binding(get:{ updates.enabled },set:{ on in Task { await updates.setEnabled(on) } })).toggleStyle(.checkbox)
        }.controlSize(.small).padding(.vertical,10)
    }
}
