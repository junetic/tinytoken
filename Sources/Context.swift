import SwiftUI

struct ContextPane: View {
    let now: Date
    let demo: Bool
    let refresh: Int
    var tryDemo: () -> Void
    @AppStorage("contextSources") private var saved = ""
    @State private var editing = false
    @State private var choices = Set<Service>()
    @State private var rows = [Chat]()
    @State private var failures = [String]()
    @State private var loading = false
    @State private var search = ""
    @State private var limit = 50
    @State private var selected: String?
    @State private var hovered: String?
    @State private var issue: String?
    @FocusState private var focused: Bool
    private var enabled: Set<Service> { Set(saved.split(separator:",").compactMap { Service(rawValue:String($0)) }) }
    private var setup: Bool { !demo && (editing || enabled.isEmpty) }
    private var matches: [Chat] {
        let query = search.trimmingCharacters(in:.whitespacesAndNewlines)
        return rows.filter { $0.matches(query) }
    }
    var body: some View {
        VStack(alignment:.leading,spacing:10) {
            if setup { settings } else { history }
        }
        .padding(.vertical,12)
        .task(id:"\(saved)-\(refresh)-\(demo)-\(setup)") {
            guard !setup else { rows = []; return }
            issue = nil
            failures = []
            if demo { rows = Chat.sample(now); loading = false; return }
            let sources = enabled
            loading = true
            let work = Task.detached(priority:.userInitiated) {
                var found = [Chat](), errors = [String]()
                for source in Service.allCases where sources.contains(source) {
                    if Task.isCancelled { break }
                    do { found += try History().read(source) }
                    catch { errors.append(source.contextName) }
                }
                return (Chat.sorted(found),errors)
            }
            let result = await withTaskCancellationHandler(operation:{ await work.value },onCancel:{ work.cancel() })
            guard !Task.isCancelled else { return }
            rows = result.0
            failures = result.1
            loading = false
        }
    }
    private var settings: some View {
        VStack(alignment:.leading,spacing:12) {
            Text(editing ? "Recent sources" : "Pick up where you left off").font(.headline)
            Text("Choose which apps to read recent chats from. Titles and project names stay on this Mac.").foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            ForEach(Service.allCases) { s in
                Toggle(isOn:Binding(get:{ choices.contains(s) },set:{ on in
                    if on { choices.insert(s) } else { choices.remove(s) }
                })) {
                    HStack {
                        if let logo = s.logo { Image(nsImage:logo).frame(width:20) }
                        Text(s == .claude ? "Claude Code · Terminal and Desktop" : s.contextName)
                        if s == .codex { Text("Beta").font(.caption).foregroundStyle(.secondary) }
                    }
                }.toggleStyle(.checkbox)
            }
            HStack {
                if editing { Button("Cancel") { editing = false } }
                else { Button("Try demo",action:tryDemo) }
                Spacer()
                Button(editing ? "Save" : "Show recent chats") {
                    rows = []; search = ""; selected = nil
                    saved = choices.map(\.rawValue).sorted().joined(separator:",")
                    editing = false
                }.buttonStyle(.borderedProminent).disabled(!editing && choices.isEmpty)
            }
        }.frame(maxWidth:.infinity,alignment:.leading)
    }
    @ViewBuilder private var history: some View {
        let all = matches
        let visible = Array(all.prefix(limit))
        HStack {
            HStack(spacing:5) {
                Image(systemName:"magnifyingglass").foregroundStyle(.secondary)
                TextField("Search chats or projects",text:$search).textFieldStyle(.plain).focused($focused)
                    .onAppear { DispatchQueue.main.async { focused = true } }
                    .onSubmit { if let row = visible.first(where:{ $0.id == selected }) ?? visible.first { open(row) } }
                    .onKeyPress(.downArrow) { move(1,visible); return .handled }
                    .onKeyPress(.upArrow) { move(-1,visible); return .handled }
                    .onKeyPress(.escape) {
                        guard !search.isEmpty else { return .ignored }
                        search = ""; return .handled
                    }
                if !search.isEmpty { Button { search = "" } label: { Image(systemName:"xmark.circle.fill") }.buttonStyle(.plain) }
            }.padding(7).background(.primary.opacity(0.06),in:RoundedRectangle(cornerRadius:7))
            if loading { ProgressView().controlSize(.small) }
            Button { choices = enabled; editing = true } label: { Image(systemName:"gearshape") }
                .buttonStyle(.plain).disabled(demo).help("Recent sources")
        }.background(Button("Find") { focused = true }.keyboardShortcut("f").hidden())
        if let issue { Text(issue).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true) }
        if !failures.isEmpty { Text("Couldn’t read "+failures.joined(separator:", ")+". Open the app or check Recent sources.").font(.caption).fixedSize(horizontal:false,vertical:true) }
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment:.leading,spacing:0) {
                    if visible.isEmpty {
                        Text(loading ? "Loading chats…" : rows.isEmpty ? "No recent chats yet" : "No matches")
                            .foregroundStyle(.secondary).frame(maxWidth:.infinity).padding(.top,60)
                    }
                    ForEach(Array(visible.enumerated()),id:\.element.id) { index,chat in
                        if index == 0 || chat.group(now) != visible[index-1].group(now) {
                            Text(chat.group(now)).font(.caption.weight(.semibold)).foregroundStyle(.secondary).padding(.vertical,6)
                        }
                        row(chat).id(chat.id)
                    }
                    if visible.count < all.count { Button("Show more") { limit += 50 }.padding(6) }
                }
            }.frame(height:286)
            .onChange(of:selected) { _,id in if let id { proxy.scrollTo(id) } }
            .onChange(of:search) { _,_ in selected = nil; limit = 50; issue = nil; if let first = matches.first { proxy.scrollTo(first.id,anchor:.top) } }
        }
    }
    private func move(_ delta:Int,_ list:[Chat]) {
        guard !list.isEmpty else { return }
        let i = list.firstIndex { $0.id == selected } ?? (delta > 0 ? -1 : list.count)
        selected = list[min(list.count-1,max(0,i+delta))].id
    }
    private func row(_ chat:Chat) -> some View {
        Button { open(chat) } label: {
            HStack(spacing:8) {
                if let logo = chat.source.logo { Image(nsImage:logo).frame(width:20) }
                VStack(alignment:.leading,spacing:3) {
                    Text(chat.title).fontWeight(.medium)
                    Text(chat.subtitle).font(.caption).foregroundStyle(.secondary)
                }.lineLimit(1)
                Spacer(minLength:2)
                Text(chat.age(now)).font(.caption).monospacedDigit().foregroundStyle(.secondary).fixedSize()
            }.padding(.vertical,7).padding(.horizontal,5).contentShape(Rectangle())
                .background(Color.primary.opacity(selected == chat.id || hovered == chat.id ? 0.08 : 0),in:RoundedRectangle(cornerRadius:6))
        }.buttonStyle(.plain)
        .onHover { on in hovered = on ? chat.id : nil }
        .help([chat.title,chat.directory,chat.date.formatted(date:.complete,time:.standard)].compactMap{$0}.joined(separator:"\n"))
        .accessibilityLabel(chat.title+", "+chat.subtitle+", "+chat.date.formatted())
        .contextMenu {
            if !demo {
                Button("Copy session ID") { copy(chat.key) }
                if let binary = Tool.find(chat.source.rawValue),let command = chat.command(binary) {
                    Button("Copy resume command") { copy(command) }
                }
            }
        }
    }
    private func copy(_ value:String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(value,forType:.string)
    }
    private func open(_ chat:Chat) {
        guard !demo else { issue = "Demo chats are examples only."; return }
        issue = nil
        if let url = chat.link {
            let name = chat.desktopID == nil ? chat.source.title : "Claude Desktop"
            guard let app = chat.desktopID == nil ? chat.source.desktop : Service.app(["Claude"]) else { issue = "Install \(name) to open this chat."; return }
            NSWorkspace.shared.open([url],withApplicationAt:app,configuration:.init()) { _,error in
                if error != nil { DispatchQueue.main.async { issue = "Couldn’t open \(name). Try again or copy the session ID." } }
            }
            return
        }
        guard let tool = Tool.find(chat.source.rawValue),let command = chat.command(tool) else { issue = "Couldn’t find a compatible command-line tool."; return }
        var dir: ObjCBool = false
        guard FileManager.default.fileExists(atPath:chat.directory ?? "",isDirectory:&dir),dir.boolValue else { issue = "The original project folder is missing."; return }
        do {
            let file = try ResumeFile(command:command)
            let terminal = URL(fileURLWithPath:"/System/Applications/Utilities/Terminal.app")
            NSWorkspace.shared.open([file.url],withApplicationAt:terminal,configuration:.init()) { _,error in
                guard let error else { return }
                file.remove()
                DispatchQueue.main.async {
                    issue = "Terminal couldn’t open the chat. " + error.localizedDescription + " Right-click to copy the resume command."
                }
            }
        } catch {
            issue = "Couldn’t prepare the resume command. " + error.localizedDescription
        }
    }
}
