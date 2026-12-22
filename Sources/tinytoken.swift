import SwiftUI
import AppKit
import Combine
import Carbon.HIToolbox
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
    /// Set by the `-screenshot` launch argument: demo data without demo controls.
    var screenshot = false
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

@MainActor enum Icon {
    static func image(_ model:Model) -> NSImage? {
        let levels = Service.allCases.filter { model.demo || model.enabled.contains($0) }.map { s in
            model.stale(s, Date()) ? nil : model.rows[s]?.closest?.usedPercent
        }
        return levels.allSatisfy({ $0 == nil }) ? NSImage(systemSymbolName:"chart.bar.fill",accessibilityDescription:"tinytoken") : bars(levels)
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

/// The panel's selected tab, shared so shortcuts and arrow keys can change it while it's open.
@MainActor final class PanelTab: ObservableObject {
    @Published var destination = Destination.usage
}

/// Whether the icon is missing because the menu bar has no room for it.
@MainActor final class IconRoom: ObservableObject {
    @Published var full = false
}

/// The panel in its stand-in window, with a note while the icon doesn't fit.
@MainActor struct WindowPanel: View {
    let panel: Panel
    @ObservedObject var room: IconRoom
    var body: some View {
        VStack(spacing:0) {
            panel
            if room.full {
                Divider()
                Text("The menu bar icon is hidden. If your menu bar is full, quit other menu bar apps to make room.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                    .frame(maxWidth:.infinity,alignment:.leading).padding(.horizontal,16).padding(.vertical,10)
            }
        }.frame(width:Panel.width).fixedSize()
    }
}

@MainActor struct Panel: View {
    static let width: CGFloat = 348
    @ObservedObject var model: Model
    @ObservedObject var shortcuts: Shortcuts
    @ObservedObject var updates: Updates
    @ObservedObject var tab: PanelTab
    private var showContext: Bool {
        get { tab.destination == .context }
        nonmutating set { tab.destination = newValue ? .context : .usage }
    }
    @State private var showKeys = false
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
                        if (model.demo || previewChats) && !model.screenshot {
                            Text("Demo").font(.caption).foregroundStyle(.secondary)
                        } else if !model.loading.isEmpty {
                            ProgressView().controlSize(.small)
                        }
                        Button { if showContext { refreshID += 1 } else { model.refresh() } } label: {
                            Image(systemName:"arrow.clockwise").frame(width:22,height:24)
                        }
                        .buttonStyle(.plain).disabled(!model.screenshot && (model.demo || previewChats || (!showContext && model.enabled.isEmpty)))
                        .help(showContext ? "Refresh chats" : "Refresh connected providers")
                    }
                    HStack(spacing:0) {
                        tab("Usage",context:false)
                        tab("Recent",context:true)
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
                if showKeys {
                    ShortcutSettings(shortcuts:shortcuts,updates:updates)
                    Divider()
                }
                if let version = updates.available {
                    HStack {
                        Text("tinytoken \(version) is available").foregroundStyle(.secondary)
                        Spacer()
                        Button("Update ↗") { NSWorkspace.shared.open(Updates.page) }.help("Open the download page")
                    }.controlSize(.small).padding(.top,12)
                }
                HStack {
                    Toggle("Open at login",isOn:Binding(get:{ model.openAtLogin && !model.screenshot },set:{ model.setOpenAtLogin($0) })).toggleStyle(.checkbox)
                    Spacer()
                    if previewChats {
                        Button("Exit demo") { previewChats = false }
                    } else if !model.screenshot && (model.demo || (!showContext && !model.connected)) {
                        Button(model.demo ? "Exit demo" : "Demo") { expanded = nil; model.toggleDemo() }
                    }
                    Button { showKeys.toggle() } label: {
                        Image(systemName:shortcuts.problems.isEmpty ? "keyboard" : "exclamationmark.triangle")
                    }.help("Shortcuts and updates").accessibilityLabel("Shortcuts and updates")
                    Button("Quit") { NSApp.terminate(nil) }.keyboardShortcut("q")
                }.controlSize(.small).padding(.vertical,12)
                if let note = model.loginNote {
                    Text(note).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                        .frame(maxWidth:.infinity,alignment:.leading).padding(.bottom,12)
                }
            }.padding(.horizontal,16).frame(width:Panel.width).tint(.black)
        }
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
        .help(title+" · "+shortcuts.value(context ? .context : .usage).label)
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
                } else if model.stale(s,now) {
                    Text("Stale").foregroundStyle(.secondary).font(.caption)
                } else if s == Service.allCases.first(where:{ !(model.rows[$0] ?? []).isEmpty && !model.stale($0,now) }) {
                    // A column heading for the countdowns, shown once above the first live ones.
                    Text("Resets in").foregroundStyle(.secondary.opacity(0.75)).font(.caption)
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

/// Own the status button so a shortcut can open its popover on a specific tab.
@MainActor final class MenuController: NSObject, NSApplicationDelegate, NSPopoverDelegate, NSWindowDelegate {
    private let model = Model()
    private let shortcuts = Shortcuts()
    private let updates = Updates()
    private let popover = NSPopover()
    /// Stands in for the popover while the icon is hidden.
    private var window: NSWindow?
    private let room = IconRoom()
    private var iconMoves: AnyCancellable?
    private lazy var item = NSStatusBar.system.statusItem(withLength:NSStatusItem.variableLength)
    private var observer: AnyCancellable?
    private var polling: Task<Void,Never>?
    private var updateChecks: Task<Void,Never>?
    private let tab = PanelTab()
    private var arrows: Any?

    func applicationDidFinishLaunching(_ notification:Notification) {
        item.button?.target = self
        item.button?.action = #selector(toggleMenu)
        popover.behavior = .transient
        popover.animates = false
        popover.delegate = self
        observer = model.objectWillChange.receive(on:DispatchQueue.main).sink { [weak self] _ in self?.updateIcon() }
        updateIcon()
        // `-screenshot usage|recent|menubar [-appearance dark]` shows demo data in a window, for README images.
        if let shot = UserDefaults.standard.string(forKey:"screenshot") {
            if UserDefaults.standard.string(forKey:"appearance") == "dark" { NSApp.appearance = NSAppearance(named:.darkAqua) }
            else { NSApp.appearance = NSAppearance(named:.aqua) }
            model.screenshot = true
            model.toggleDemo()
            if shot == "menubar" { showMenuBarShot(); return }
            tab.destination = shot == "recent" ? .context : .usage
            showShot()
            return
        }
        shortcuts.onPress = { [weak self] destination in self?.press(destination) }
        shortcuts.start()
        arrows = NSEvent.addLocalMonitorForEvents(matching:.keyDown) { [weak self] event in
            self?.arrow(event) == true ? nil : event
        }
        Notifier.shared.start()
        polling = Task { [weak self] in
            while !Task.isCancelled {
                self?.model.refresh()
                try? await Task.sleep(nanoseconds:300_000_000_000)
            }
        }
        updateChecks = Task { [weak self] in
            while !Task.isCancelled {
                // Asks GitHub once a day. Waking hourly keeps that on time after the Mac sleeps, and retries failed checks.
                await self?.updates.check()
                try? await Task.sleep(nanoseconds:3_600_000_000_000)
            }
        }
        // Keep the window's note current as the icon comes and goes.
        let center = NotificationCenter.default
        iconMoves = center.publisher(for:NSWindow.didChangeOcclusionStateNotification)
            .merge(with:center.publisher(for:NSWindow.didMoveNotification))
            .sink { [weak self] note in
                guard let self, self.window != nil, note.object as? NSWindow === self.item.button?.window else { return }
                self.updateRoom()
            }
        welcome()
    }

    /// Opens the panel once for new users, who may not see the icon.
    private func welcome() {
        let settings = UserDefaults.standard
        guard !settings.bool(forKey:"welcomed") else { return }
        settings.set(true,forKey:"welcomed")
        // Anyone already tracking a provider has found the panel.
        guard model.enabled.isEmpty else { return }
        Task {
            // macOS takes a moment to place a new icon. Until then it counts as hidden.
            for _ in 0..<20 where !iconVisible { try? await Task.sleep(nanoseconds:100_000_000) }
            guard !panelShown else { return }
            // Stay open if another app takes focus, until the user closes it. Later opens are transient again.
            popover.behavior = .semitransient
            present(.usage)
        }
    }

    /// Opening the app again is what people try when they can't find the icon.
    func applicationShouldHandleReopen(_ sender:NSApplication,hasVisibleWindows:Bool) -> Bool {
        if shot == nil { present(panelShown ? tab.destination : .usage) }
        return false
    }

    /// macOS hides icons that don't fit in the menu bar, without telling the app or changing `isVisible`.
    private var iconVisible: Bool {
        guard let bar = item.button?.window, bar.occlusionState.contains(.visible), let screen = bar.screen,
              // A new icon counts as visible at the bottom of the screen before it moves to the menu bar.
              bar.frame.minY > screen.frame.midY else { return false }
        guard let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea else { return true }
        // Between these two areas is the notch.
        return bar.frame.maxX <= left.maxX || bar.frame.minX >= right.minX
    }
    /// Icons that don't fit stay level with the menu bar. When the whole bar is hidden, as in full screen, they move above the screen.
    private func updateRoom() {
        guard let bar = item.button?.window else { return }
        let full = !iconVisible && NSScreen.screens.contains { abs($0.frame.maxY-bar.frame.maxY) < 10 }
        if room.full != full { room.full = full }
    }
    private var panelShown: Bool { popover.isShown || window != nil }

    private func updateIcon() {
        item.button?.image = Icon.image(model)
        item.button?.imagePosition = model.demo ? .imageLeading : .imageOnly
        item.button?.title = model.demo ? " D" : ""
    }

    @objc private func toggleMenu() {
        if popover.isShown { popover.performClose(nil); return }
        // The icon was just clicked, so the popover has somewhere to go.
        window?.close()
        present(.usage,clicked:true)
    }

    /// A shortcut closes the panel when it's already showing that tab, and otherwise opens or switches to it.
    /// A window that other apps cover completely comes forward instead. It may be in view without having focus.
    private func press(_ destination:Destination) {
        guard tab.destination == destination else { present(destination); return }
        if popover.isShown { popover.performClose(nil) }
        else if let window, window.occlusionState.contains(.visible) { window.close() }
        else { present(destination) }
    }

    /// Left and right pick the Usage and Context tabs, unless they'd move the cursor in a text field.
    private func arrow(_ event:NSEvent) -> Bool {
        guard let shown = window ?? popover.contentViewController?.view.window, event.window === shown,
              event.modifierFlags.intersection([.command,.option,.control,.shift]).isEmpty else { return false }
        let destination: Destination
        switch Int(event.keyCode) {
        case kVK_LeftArrow: destination = .usage
        case kVK_RightArrow: destination = .context
        default: return false
        }
        if let editor = event.window?.firstResponder as? NSText, !editor.string.isEmpty { return false }
        tab.destination = destination
        return true
    }

    private func present(_ destination:Destination,clicked:Bool = false) {
        tab.destination = destination
        NSApp.activate()
        let shown: NSWindow?
        if let button = item.button, popover.isShown || clicked || (window == nil && iconVisible) {
            if !popover.isShown {
                let controller = NSHostingController(rootView:panel)
                controller.sizingOptions = [.preferredContentSize,.intrinsicContentSize]
                popover.contentViewController = controller
                popover.show(relativeTo:button.bounds,of:button,preferredEdge:.minY)
            }
            shown = popover.contentViewController?.view.window
            shown?.makeKey()
        } else {
            updateRoom()
            if window == nil { window = makeWindow() }
            shown = window
            shown?.orderFrontRegardless()
            shown?.makeKey()
        }
        // Opening shouldn't put the focus ring on the first button. The Context tab focuses its search field itself.
        // AppKit picks the first key view after this run loop turn, so clear it on the next one.
        if destination == .usage { DispatchQueue.main.async { shown?.makeFirstResponder(nil) } }
    }

    private var panel: Panel { Panel(model:model,shortcuts:shortcuts,updates:updates,tab:tab) }

    private func makeWindow() -> NSWindow {
        let hosting = NSHostingView(rootView:WindowPanel(panel:panel,room:room)
            .onGeometryChange(for:CGFloat.self) { $0.size.height } action: { [weak self] height in
                DispatchQueue.main.async { self?.resizeWindow(height) }
            }
            .frame(maxHeight:.infinity,alignment:.top))
        let size = hosting.fittingSize
        // Letting SwiftUI size the window crashes in AppKit's constraint pass when the tab changes.
        hosting.sizingOptions = []
        let window = PanelWindow(contentRect:NSRect(origin:.zero,size:size),styleMask:[.titled,.closable],backing:.buffered,defer:false)
        window.contentView = hosting
        window.title = "tinytoken"
        window.isReleasedWhenClosed = false
        // Open over whatever the user is looking at, including full-screen apps.
        window.collectionBehavior = [.moveToActiveSpace,.fullScreenAuxiliary]
        window.delegate = self
        window.center()
        return window
    }

    /// Fits the window to its content, keeping the top edge in place unless the bottom would leave the screen.
    private func resizeWindow(_ height:CGFloat) {
        guard let window, height > 0 else { return }
        var frame = window.frameRect(forContentRect:NSRect(x:0,y:0,width:Panel.width,height:height))
        frame.origin = NSPoint(x:window.frame.minX,y:window.frame.maxY-frame.height)
        if let area = window.screen?.visibleFrame {
            // If it can't all fit, keep the title bar on screen.
            frame.origin.y = min(max(frame.minY,area.minY),area.maxY-frame.height)
        }
        if frame != window.frame { window.setFrame(frame,display:true) }
    }

    func windowWillClose(_ notification:Notification) {
        guard notification.object as? NSWindow === window else { return }
        window = nil
    }

    /// A standalone window that looks like the popover, since the status item can be hidden behind the notch.
    private var shot: NSWindow?
    private func showShot() {
        let hosting = NSHostingView(rootView:panel)
        let size = hosting.fittingSize
        // A solid background keeps the desktop from showing through.
        let background = NSView(frame:NSRect(origin:.zero,size:size))
        background.wantsLayer = true
        background.layer?.cornerRadius = 12
        background.layer?.masksToBounds = true
        background.layer?.borderWidth = 1
        // Layer colors don't follow the appearance, so resolve them in the one the app uses.
        NSApp.effectiveAppearance.performAsCurrentDrawingAppearance {
            background.layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor
            background.layer?.borderColor = NSColor.separatorColor.cgColor
        }
        hosting.frame = background.bounds
        background.addSubview(hosting)
        let window = ShotWindow(contentRect:background.frame,styleMask:[.borderless],backing:.buffered,defer:false)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.contentView = background
        window.center()
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(nil)
        shot = window
    }

    /// A slice of the menu bar with the icon and generic system items, drawn at twice the real size.
    private func showMenuBarShot() {
        let bars = Icon.image(model)!
        let view = MenuBarShot(icon:bars,scale:2)
        let window = ShotWindow(contentRect:NSRect(origin:.zero,size:view.frame.size),styleMask:[.borderless],backing:.buffered,defer:false)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.contentView = view
        window.center()
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        shot = window
    }

    func popoverDidClose(_ notification:Notification) {
        popover.contentViewController = nil
        popover.behavior = .transient
    }

    func applicationWillTerminate(_ notification:Notification) {
        shortcuts.stop()
        if let arrows { NSEvent.removeMonitor(arrows) }
        polling?.cancel()
        updateChecks?.cancel()
    }
}

/// Draws a menu bar slice for the README: the tinytoken icon, then Wi-Fi, battery, Control Center and the clock.
final class MenuBarShot: NSView {
    private let icon: NSImage
    private let scale: CGFloat
    init(icon:NSImage,scale:CGFloat) {
        self.icon = icon
        self.scale = scale
        super.init(frame:NSRect(x:0,y:0,width:300*scale,height:28*scale))
    }
    required init?(coder:NSCoder) { nil }

    override func draw(_ dirtyRect:NSRect) {
        let dark = effectiveAppearance.bestMatch(from:[.aqua,.darkAqua]) == .darkAqua
        let shape = NSBezierPath(roundedRect:bounds.insetBy(dx:0.5,dy:0.5),xRadius:8*scale,yRadius:8*scale)
        NSColor(white:dark ? 0.13 : 0.96,alpha:1).setFill()
        shape.fill()
        NSColor.separatorColor.setStroke()
        shape.lineWidth = 1
        shape.stroke()
        let mid = bounds.midY
        var x = 16*scale
        // The icon keeps its own colours: labelColor bars, and orange at 80% or more.
        let size = NSSize(width:icon.size.width*scale,height:icon.size.height*scale)
        icon.draw(in:NSRect(x:x,y:mid-size.height/2,width:size.width,height:size.height))
        x += size.width+18*scale
        let symbol = NSImage.SymbolConfiguration(pointSize:13*scale,weight:.regular).applying(.init(hierarchicalColor:.labelColor))
        for name in ["wifi","battery.75percent","switch.2"] {
            guard let image = NSImage(systemSymbolName:name,accessibilityDescription:nil)?.withSymbolConfiguration(symbol) else { continue }
            image.draw(in:NSRect(x:x,y:mid-image.size.height/2,width:image.size.width,height:image.size.height))
            x += image.size.width+16*scale
        }
        let clock = NSAttributedString(string:"Mon Dec 21  9:41 AM",attributes:[.font:NSFont.systemFont(ofSize:13*scale,weight:.medium),.foregroundColor:NSColor.labelColor])
        clock.draw(at:NSPoint(x:x,y:mid-clock.size().height/2))
    }
}

/// Closes on Escape, like the popover.
final class PanelWindow: NSWindow {
    override func cancelOperation(_ sender:Any?) { close() }
}

/// Borderless windows can't become key by default, and an inactive window greys out its controls.
final class ShotWindow: NSWindow {
    override var canBecomeKey: Bool { true }
}

@main @MainActor struct TinyToken: App {
    @NSApplicationDelegateAdaptor(MenuController.self) private var menu
    var body: some Scene { Settings { EmptyView() } }
}
