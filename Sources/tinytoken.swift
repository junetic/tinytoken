import SwiftUI
import AppKit
import ServiceManagement
import UserNotifications

/// Shows banners even while the menu is open.
final class Notifier: NSObject, UNUserNotificationCenterDelegate {
    static let shared = Notifier()
    func start() {
        guard Bundle.main.bundleIdentifier != nil else { return }
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        center.requestAuthorization(options:[.alert,.sound]) { _,_ in }
    }
    func send(_ note:Alerts.Note) {
        guard Bundle.main.bundleIdentifier != nil else { return }
        let content = UNMutableNotificationContent()
        content.title = note.title
        content.body = note.body
        content.sound = .default
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier:UUID().uuidString,content:content,trigger:nil))
    }
    func userNotificationCenter(_ center:UNUserNotificationCenter,willPresent notification:UNNotification) async -> UNNotificationPresentationOptions { [.banner,.sound] }
}

@MainActor final class Model: ObservableObject {
    @Published var rows: [Service:[Window]] = [:]
    @Published var loading = Set<Service>()
    @Published var failed = Set<Service>()
    @Published var updated: [Service:Date] = [:]
    @Published var problem: [Service:String] = [:]
    @Published var demo = false
    @Published var enabled = Set(Service.allCases.filter { UserDefaults.standard.bool(forKey:$0.rawValue) })
    @Published var openAtLogin = SMAppService.mainApp.status == .enabled
    @Published var loginNote: String?
    private var generation = 0

    init() {
        // The app was called Meter. Carry over tracked providers and sent alerts once.
        let settings = UserDefaults.standard
        guard !settings.bool(forKey:"migrated") else { return }
        settings.set(true,forKey:"migrated")
        guard let old = settings.persistentDomain(forName:"local.meter.quota") else { return }
        for key in Service.allCases.map(\.rawValue)+["alerts"] where settings.object(forKey:key) == nil {
            if let value = old[key] { settings.set(value,forKey:key) }
        }
        enabled = Set(Service.allCases.filter { settings.bool(forKey:$0.rawValue) })
    }

    /// At least one tracked provider has a reading, or is still being checked.
    var connected: Bool { enabled.contains { !failed.contains($0) || rows[$0] != nil } }
    func toggleDemo() {
        generation += 1
        demo.toggle()
        rows.removeAll()
        failed.removeAll()
        updated.removeAll()
        problem.removeAll()
        loading.removeAll()
        if demo {
            for s in Service.allCases { rows[s] = s.sample }
        } else { refresh() }
    }
    func disconnect(_ s:Service) {
        enabled.remove(s)
        UserDefaults.standard.removeObject(forKey:s.rawValue)
        rows[s] = nil
        failed.remove(s)
        updated[s] = nil
        problem[s] = nil
        Alerts.save(Alerts.load().filter { !$0.key.hasPrefix(s.rawValue+"/") })
    }
    func setOpenAtLogin(_ on:Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            loginNote = nil
        } catch { loginNote = "Couldn't change Open at login: \(error.localizedDescription)" }
        syncOpenAtLogin()
    }
    /// The setting can also be changed in System Settings.
    func syncOpenAtLogin() {
        let status = SMAppService.mainApp.status
        openAtLogin = status == .enabled
        if status == .requiresApproval { loginNote = "Allow tinytoken in System Settings → General → Login Items." }
        else if status == .enabled { loginNote = nil }
    }
    private func notify(_ s:Service,_ windows:[Window]) {
        let result = Alerts.check(windows,provider:s.rawValue,title:s.title,state:Alerts.load(),now:Date())
        Alerts.save(result.state)
        for note in result.notes { Notifier.shared.send(note) }
    }
    func refresh() { for s in enabled { fetch(s) } }
    /// Picks up a sign-in finished elsewhere, such as in Terminal.
    func retryFailed() { for s in enabled where failed.contains(s) { fetch(s) } }
    /// interactive: the user clicked, so macOS may show a Keychain dialog.
    func fetch(_ s:Service,interactive:Bool = false) {
        guard !demo, !loading.contains(s) else { return }
        enabled.insert(s)
        UserDefaults.standard.set(true,forKey:s.rawValue)
        loading.insert(s)
        let token = generation
        Task {
            let result = await Task.detached(priority:.utility) { await s.read(interactive:interactive) }.value
            guard token == generation else { return }
            loading.remove(s)
            guard enabled.contains(s) else { return }
            if result.windows.isEmpty { failed.insert(s); problem[s] = result.problem }
            else {
                problem[s] = nil
                rows[s] = result.windows
                updated[s] = result.date
                notify(s,result.windows)
                failed.remove(s)
            }
        }
    }
    func stale(_ s:Service,_ now:Date) -> Bool {
        failed.contains(s) || (updated[s].map { now.timeIntervalSince($0) > 600 } ?? false)
        || (rows[s] ?? []).contains { ($0.reset ?? .distantFuture) <= now }
    }
}

@MainActor struct Icon: View {
    @ObservedObject var model: Model
    var body: some View {
        // Tracked providers keep their place even without a current reading, so bars never shift.
        let levels = Service.allCases.filter { model.demo || model.enabled.contains($0) }.map { s in
            model.stale(s, Date()) ? nil : model.rows[s]?.closest?.usedPercent
        }
        HStack(spacing: 2) {
            if levels.allSatisfy({ $0 == nil }) { Image(systemName:"chart.bar.fill") }
            else { Image(nsImage:Self.bars(levels)) }
            if model.demo { Text("D").font(.caption2) }
        }
    }
    /// Menu bar labels render only images and text. SwiftUI shapes come out blank, hiding the whole item.
    static func bars(_ levels:[Double?]) -> NSImage {
        let image = NSImage(size:NSSize(width:CGFloat(levels.count*5-2),height:14),flipped:false) { _ in
            for (i,v) in levels.enumerated() {
                let slot = NSRect(x:CGFloat(i*5),y:0,width:3,height:14)
                NSGraphicsContext.saveGraphicsState()
                NSBezierPath(roundedRect:slot,xRadius:1.5,yRadius:1.5).addClip()
                NSColor.labelColor.withAlphaComponent(v == nil ? 0.15 : 0.25).setFill()
                slot.fill(using:.sourceOver)
                let v = v ?? 0
                (v >= 80 ? NSColor.systemOrange : NSColor.labelColor).setFill()
                NSRect(x:slot.minX,y:0,width:3,height:14*v/100).fill(using:.sourceOver)
                NSGraphicsContext.restoreGraphicsState()
            }
            return true
        }
        // Template images follow the menu bar's colour but would lose the amber warning.
        image.isTemplate = !levels.contains { ($0 ?? 0) >= 80 }
        image.accessibilityDescription = "tinytoken: AI usage"
        return image
    }
}

@MainActor struct Panel: View {
    @ObservedObject var model: Model
    @State private var showContext = false
    @State private var previewChats = false
    @State private var refreshID = 0
    @State private var expanded: Service?
    var body: some View {
        TimelineView(.periodic(from:.now,by:30)) { context in
            VStack(spacing:0) {
                ZStack {
                    HStack(alignment:.center,spacing:8) {
                        Text("tinytoken").fontWeight(.semibold)
                        Spacer()
                        if model.demo || previewChats {
                            Text("Demo").font(.caption).foregroundStyle(.secondary)
                        } else if !model.loading.isEmpty {
                            ProgressView().controlSize(.small)
                        }
                        Button { if showContext { refreshID += 1 } else { model.refresh() } } label: {
                            Image(systemName:"arrow.clockwise").frame(width:22,height:24)
                        }
                        .buttonStyle(.plain).disabled(model.demo || previewChats || (!showContext && model.enabled.isEmpty))
                        .help(showContext ? "Refresh chats" : "Refresh connected providers")
                    }
                    HStack(spacing:0) {
                        tab("Usage",context:false)
                        tab("Context",context:true)
                    }
                    .padding(2)
                    .background(.primary.opacity(0.09),in:RoundedRectangle(cornerRadius:8))
                }.padding(.vertical,10)
                if showContext {
                    Divider()
                    ContextPane(now:context.date, demo:model.demo || previewChats, refresh:refreshID) { previewChats = true }
                        .id(model.demo || previewChats)
                } else {
                    ForEach(Service.allCases) { s in
                        Divider()
                        provider(s,context.date).padding(.vertical,11)
                    }
                }
                Divider()
                HStack {
                    Toggle("Open at login",isOn:Binding(get:{ model.openAtLogin },set:{ model.setOpenAtLogin($0) })).toggleStyle(.checkbox)
                    Spacer()
                    if previewChats {
                        Button("Exit demo") { previewChats = false }
                    } else if model.demo || (!showContext && !model.connected) {
                        Button(model.demo ? "Exit demo" : "Demo") { expanded = nil; model.toggleDemo() }
                    }
                    Button("Quit") { NSApp.terminate(nil) }.keyboardShortcut("q")
                }.controlSize(.small).padding(.vertical,12)
                if let note = model.loginNote {
                    Text(note).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                        .frame(maxWidth:.infinity,alignment:.leading).padding(.bottom,12)
                }
            }.padding(.horizontal,16).frame(width:348).tint(.black)
        }.onDisappear { showContext = false; previewChats = false; expanded = nil }
        .onChange(of:showContext) { _,on in if !on { previewChats = false } }
        .onReceive(NotificationCenter.default.publisher(for:NSWindow.didBecomeKeyNotification)) { _ in model.retryFailed(); model.syncOpenAtLogin() }
    }

    private func tab(_ title:String,context:Bool) -> some View {
        let selected = showContext == context
        return Button { showContext = context } label: {
            Text(title).fontWeight(selected ? .medium : .regular)
                .foregroundStyle(selected ? Color.white : Color.primary)
                .frame(width:70,height:24)
                .background(selected ? Color.black : Color.clear,in:RoundedRectangle(cornerRadius:6))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    func bar(_ label:String,value:Double,text:String,trailing:String,alert:Bool) -> some View {
        HStack(spacing:8) {
            Text(label).lineLimit(1).frame(width:80,alignment:.leading).foregroundStyle(.secondary)
            GeometryReader { geo in
                Capsule().fill(.primary.opacity(0.11)).overlay(alignment:.leading) {
                    Capsule().fill(alert ? Color.orange : Color.primary.opacity(0.76))
                        .frame(width:geo.size.width * CGFloat(min(max(value,0),100)/100))
                }
            }.frame(height:5)
            Text(text).frame(width:34,alignment:.trailing)
            Text(trailing).lineLimit(1).frame(width:62,alignment:.trailing).foregroundStyle(.secondary)
        }.font(.system(size:12)).monospacedDigit()
    }

    @ViewBuilder func provider(_ s:Service,_ now:Date) -> some View {
        let windows = model.rows[s] ?? []
        VStack(alignment:.leading,spacing:9) {
            HStack {
                if let logo = s.logo { Image(nsImage:logo).frame(width:20).foregroundStyle(.primary).accessibilityHidden(true) }
                Text(s.title).fontWeight(.semibold)
                Spacer()
                if model.loading.contains(s) { Text("Checking…").font(.caption) }
                else if windows.isEmpty {
                    Button(expanded == s ? "Cancel" : "Log in") {
                        if expanded == s { expanded = nil; return }
                        expanded = s
                        model.fetch(s,interactive:true)
                    }
                        .controlSize(.small).disabled(model.demo)
                } else {
                    Text(model.stale(s,now) ? "Stale" : "Resets in").foregroundStyle(.secondary).font(.caption)
                }
            }
            ForEach(windows.indices,id:\.self) { i in
                let w = windows[i]
                if let group = w.group, i == 0 || windows[i-1].group != group {
                    Text(group).font(.caption).foregroundStyle(.secondary)
                }
                bar(w.label,value:w.usedPercent,text:"\(Int(w.usedPercent.rounded()))%",trailing:w.countdown(now),alert:w.usedPercent >= 80)
            }
            if let date = model.updated[s], model.stale(s,now) {
                Text("Last read \(date.formatted())").font(.caption).foregroundStyle(.secondary)
            }
            if model.failed.contains(s) && (windows.isEmpty || model.problem[s] != nil) {
                Text(model.problem[s] ?? "No quota returned. Check your sign-in or CLI setup.").font(.caption).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            }
            if expanded == s && windows.isEmpty && !model.loading.contains(s) {
                let text = s.command
                Text(s.login != nil ? "Sign in to the desktop app, or run this in Terminal:"
                     : s == .codex ? "Run this in Terminal and choose ChatGPT. It replaces any API key login saved in Codex:"
                     : "Run this in Terminal to sign in:").font(.caption).fixedSize(horizontal:false,vertical:true)
                Text(text).font(.system(.caption,design:.monospaced)).textSelection(.enabled).lineLimit(4).fixedSize(horizontal:false,vertical:true)
                HStack {
                    Button("Copy") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(text,forType:.string)
                    }
                    if let app = s.desktop {
                        Button("Open app ↗") { NSWorkspace.shared.open(app) }
                    }
                    Button("Open Terminal ↗") { NSWorkspace.shared.open(URL(fileURLWithPath:"/System/Applications/Utilities/Terminal.app")) }
                    Button("Check usage") { expanded = nil; model.fetch(s,interactive:true) }
                }.controlSize(.small)
            }
            if model.failed.contains(s) && expanded != s && !model.demo {
                Button("Retry") { model.fetch(s,interactive:true) }.controlSize(.small)
            }
        }
        .contentShape(Rectangle())
        .contextMenu {
            if model.enabled.contains(s) && !model.demo { Button("Stop tracking \(s.title)") { model.disconnect(s) } }
        }
    }
}

@main @MainActor struct TinyToken: App {
    @StateObject private var model = Model()
    var body: some Scene {
        MenuBarExtra {
            Panel(model:model)
        } label: {
            Icon(model:model).task {
                Notifier.shared.start()
                while !Task.isCancelled {
                    model.refresh()
                    do { try await Task.sleep(nanoseconds:300_000_000_000) } catch { return }
                }
            }
        }.menuBarExtraStyle(.window)
    }
}
