import SwiftUI
import UniformTypeIdentifiers

enum AccessMode: String, CaseIterable {
    case read, project, review, full
    var title: String {
        switch self {
        case .read: return tr("Read only", "Только чтение")
        case .project: return tr("Default", "По умолчанию")
        case .review: return tr("Auto review", "Автопроверка")
        case .full: return tr("Full access", "Полный доступ")
        }
    }
    var icon: String {
        switch self {
        case .read: return "eye"
        case .project: return "shield"
        case .review: return "checkmark.shield"
        case .full: return "exclamationmark.triangle"
        }
    }
    var detail: String {
        switch self {
        case .read:
            return tr(
                "Commands can read files but cannot write or access the network.",
                "Чтение файлов без записи и доступа к сети из команд.")
        case .project:
            return tr(
                "Edit project files. Ask before going beyond sandbox limits.",
                "Изменения в проекте. Выход за ограничения подтверждаешь ты.")
        case .review:
            return tr(
                "Edit project files. Codex reviews requests for additional access.",
                "Изменения в проекте. Запросы на расширение прав проверяет Codex.")
        case .full:
            return tr(
                "Commands can access files and the network without asking.",
                "Команды с доступом к файлам и сети без подтверждений.")
        }
    }
    var sandbox: String {
        self == .full ? "danger-full-access" : self == .read ? "read-only" : "workspace-write"
    }
    var approval: String { self == .read || self == .full ? "never" : "on-request" }
    var reviewer: String { self == .review ? "auto_review" : "user" }
    var policy: Obj {
        switch self {
        case .read: return ["type": "readOnly", "networkAccess": false]
        case .full: return ["type": "dangerFullAccess"]
        default:
            return [
                "type": "workspaceWrite", "writableRoots": [String](), "networkAccess": false,
                "excludeTmpdirEnvVar": false, "excludeSlashTmp": false,
            ]
        }
    }
}
struct Draft {
    var text = ""
    var images = [Data]()
    var files = [String]()
    var skill: Obj?
}
@MainActor final class Store: ObservableObject {
    let server = Server()
    @Published var fullText = [String: String]()
    var lastPlan = ""
    @Published var planMode = false
    @Published var skills = [Obj]()
    @Published var plan = [Obj]()
    @Published var steering = false
    @Published var usage = Tokens()
    @Published var showUsage = false
    @Published var quota = Obj()
    @Published var quotaStatus = ""
    @Published var showQuota = false
    @Published var quotaLoading = false
    var quotaDate = Date.distantPast
    @Published var access = AccessMode.project
    var labels = [String: String](), defaults = [String: String]()
    var modelTitle: String { labels[model] ?? (model.isEmpty ? tr("Auto", "Авто") : model) }
    func pickModel(_ id: String) {
        guard !busy, models.contains(id) else { return }
        model = id
        if !effortChoices.contains(effort) { effort = defaults[id] ?? "" }
    }
    func loadModels(_ options: [Obj], _ config: Obj) {
        for o in options where o["hidden"] as? Bool != true {
            let id = o.str("model")
            guard !id.isEmpty, !models.contains(id) else { continue }
            labels[id] = o.str("displayName").isEmpty ? id : o.str("displayName")
            efforts[id] = o.array("supportedReasoningEfforts").map { $0.str("reasoningEffort") }
            defaults[id] = o.str("defaultReasoningEffort")
            models.append(id)
            if o["isDefault"] as? Bool == true { defaultModel = id }
        }
        if models.contains(config.str("model")) { defaultModel = config.str("model") }
        if defaultModel.isEmpty { defaultModel = models.first ?? "" }
        pickModel(defaultModel)
        if effortChoices.contains(config.str("model_reasoning_effort")) {
            effort = config.str("model_reasoning_effort")
        }
    }
    @Published var efforts = [String: [String]]()
    @Published var effort = ""
    @Published var defaultModel = ""
    var effortChoices: [String] { efforts[model.isEmpty ? defaultModel : model] ?? [] }
    @Published var locked = false
    @Published var expanded = Set<String>()
    @Published var showSidebar = true
    @Published var showRest = false
    @Published var recent = false
    var initializedFolders = false
    func reveal(_ c: Chat) {
        let key = c.archived ? "#" : group(c)
        expanded.insert(key)
        scope = key
    }
    func toggle(_ key: String) {
        if expanded.contains(key) { expanded.remove(key) } else { expanded.insert(key) }
    }
    func newIn(_ key: String) {
        let path = key.hasPrefix("/") ? key : base
        scope = path == base ? "-" : key
        expanded.insert(scope)
        search = ""
        newChat(path)
    }
    @Published var chats = [Chat]()
    @Published var folders = [Folder]()
    @Published var messages = [Msg]()
    @Published var scope = "*"
    @Published var search = ""
    @Published var selected = ""
    @Published var cwd = base
    @Published var model = ""
    @Published var models = [String]()
    @Published var loading = false
    @Published var busy = false
    @Published var ready = false
    @Published var notice = ""
    @Published var status = ""
    @Published var turn = ""
    @Published var draft = Draft()
    @Published var find = ""
    @Published var pos = 0
    @Published var showFind = false
    @Published var revision = 0
    var drafts = [String: Draft](), generation = 0, attached = "", lastQuery = 0
    var current: Chat? { chats.first { $0.id == selected } }
    var activeTitle: String { current?.title ?? tr("New chat", "Новый диалог") }
    var draftKey: String { selected.isEmpty ? "new:" + cwd : selected }
    var canSend: Bool {
        ready && !loading && !busy && current?.archived != true
            && (!draft.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !draft.images.isEmpty
                || !draft.files.isEmpty)
    }
    func group(_ c: Chat) -> String {
        folders.filter { c.cwd == $0.id || c.cwd.hasPrefix($0.id + "/") }.max { $0.id.count < $1.id.count }?
            .id ?? "-"
    }
    func matches(_ c: Chat, _ s: String) -> Bool {
        s == "#" ? c.archived : !c.archived && (s == "*" || group(c) == s)
    }
    var visible: [Chat] {
        chats.filter {
            matches($0, scope)
                && (search.isEmpty || $0.title.localizedCaseInsensitiveContains(search)
                    || $0.cwd.localizedCaseInsensitiveContains(search))
        }
    }
    func connect() async {
        server.event = { [weak self] in self?.notify($0, $1) }
        server.ended = { [weak self] in
            self?.ready = false
            self?.busy = false
            self?.notice = tr(
                "Disconnected from Codex. Restart Turnleaf.",
                "Связь с Codex прервана. Перезапустите приложение.")
        }
        do {
            try await server.start()
            ready = true
            await refresh()
            if let first = chats.first, selected.isEmpty, draft.text.isEmpty { open(first) }
            let result = try await server.call("model/list")
            let config = try? await server.call("config/read")
            loadModels(result.array("data"), config?.obj("config") ?? [:])
        } catch { notice = error.localizedDescription }
    }
    func refresh() async {
        lastQuery += 1
        let n = lastQuery
        do {
            let rows = try await server.all()
            guard n == lastQuery else { return }
            chats = rows
            folders = Folder.folders(rows)
            if !initializedFolders {
                expanded = Set(rows.filter { !$0.archived }.map { group($0) })
                initializedFolders = true
            }
        } catch { notice = error.localizedDescription }
    }
    func choose(_ s: String) {
        guard !busy else { return }
        scope = s
        search = ""
        if let first = visible.first { open(first) } else { newChat() }
    }
    func newChat(_ folder: String? = nil) { open(nil, folder ?? (scope.hasPrefix("/") ? scope : base)) }
    func open(_ c: Chat?, _ path: String = base) {
        guard !busy else { return }
        access = .project
        drafts[draftKey] = draft
        generation += 1
        let g = generation
        selected = c?.id ?? ""
        cwd = c?.cwd ?? path
        draft = drafts[draftKey] ?? Draft()
        plan = []
        usage = Tokens()
        showUsage = false
        readUsage()
        locked = false
        if let c { reveal(c) }
        find = ""
        pos = 0
        showFind = false
        notice = ""
        messages = []
        loading = false
        status = ""
        guard let c else { return }
        loading = true
        Task {
            do {
                let page = try await server.history(c.id) { self.generation == g }
                if g == generation {
                    messages = page
                    revision += 1
                }
            } catch { if g == generation { notice = error.localizedDescription } }
            if g == generation { loading = false }
        }
    }
    func attach(_ img: NSImage) {
        guard let rep = img.tiffRepresentation.flatMap({ NSBitmapImageRep(data: $0) }),
            let d = rep.representation(using: .png, properties: [:]), d.count < 16_000_000
        else {
            notice = tr("Choose an image smaller than 16 MB", "Выберите изображение до 16 МБ")
            return
        }
        draft.images.append(d)
    }
    func pick() {
        let panel = NSOpenPanel()
        panel.directoryURL = URL(fileURLWithPath: cwd)
        panel.allowsMultipleSelection = true
        if panel.runModal() == .OK { for url in panel.urls { attachFile(url) } }
    }
    func send(branch: Bool = false) {
        if busy {
            steer()
            return
        }
        guard canSend else { return }
        plan = []
        guard fm.fileExists(atPath: cwd) else {
            notice = tr("Folder unavailable · ", "Папка недоступна: ") + cwd
            return
        }
        locked = false
        busy = true
        turn = ""
        notice = ""
        status = tr("Connecting…", "Подключение…")
        let copy = draft
        let key = draftKey
        let mode = access
        Task {
            do {
                if branch || selected.isEmpty || attached != selected {
                    if !attached.isEmpty {
                        _ = try? await server.call("thread/unsubscribe", ["threadId": attached])
                        attached = ""
                    }
                    var args: Obj = [
                        "cwd": cwd, "sandbox": mode.sandbox, "approvalPolicy": mode.approval,
                        "approvalsReviewer": mode.reviewer,
                    ]
                    let fresh = selected.isEmpty
                    if !fresh {
                        args["threadId"] = selected
                        args["excludeTurns"] = true
                    }
                    if !model.isEmpty { args["model"] = model }
                    let method = fresh ? "thread/start" : (branch ? "thread/fork" : "thread/resume")
                    let thread = try await server.call(method, args).obj("thread")
                    guard !thread.str("id").isEmpty else {
                        throw Failure(
                            tr("The server did not return a thread ID", "Сервер не вернул идентификатор чата")
                        )
                    }
                    let previous = activeTitle
                    selected = thread.str("id")
                    attached = selected
                    if fresh || branch {
                        usage = Tokens()
                        readUsage()
                    }
                    if branch {
                        var row = thread
                        let title = tr("Branch · ", "Ветка · ") + String(previous.prefix(110))
                        row["name"] = title
                        chats.insert(Chat(row), at: 0)
                        search = ""
                        _ = try? await server.call("thread/name/set", ["threadId": selected, "name": title])
                        let page = try? await server.history(selected)
                        if let page, !page.isEmpty { messages = page }
                    }
                    if fresh {
                        scope = scope == "#" ? "*" : scope
                        search = ""
                        var row = thread
                        row["preview"] = copy.text
                        chats.insert(Chat(row), at: 0)
                    }
                }
                var items: [Obj] = copy.images.map {
                    ["type": "image", "url": "data:image/png;base64," + $0.base64EncodedString()]
                }
                let content = ([copy.text] + copy.files.map { tr("File: ", "Файл: ") + $0 }).filter {
                    !$0.isEmpty
                }.joined(separator: "\n")
                if !content.isEmpty {
                    items.append(["type": "text", "text": content, "text_elements": [Obj]()])
                }
                if let skill = copy.skill {
                    items.append(["type": "skill", "name": skill.str("name"), "path": skill.str("path")])
                }
                var params: Obj = [
                    "threadId": selected, "input": items, "sandboxPolicy": mode.policy,
                    "approvalPolicy": mode.approval, "approvalsReviewer": mode.reviewer,
                ]
                if effortChoices.contains(effort) { params["effort"] = effort }
                if !model.isEmpty { params["model"] = model }
                if !defaultModel.isEmpty && (planMode || lastPlan == selected) {
                    let settings: Obj = [
                        "model": model.isEmpty ? defaultModel : model,
                        "reasoning_effort": effortChoices.contains(effort) ? effort as Any : NSNull(),
                        "developer_instructions": NSNull(),
                    ]
                    params["collaborationMode"] =
                        ["mode": planMode ? "plan" : "default", "settings": settings] as Obj
                }
                let pendingID = UUID().uuidString
                messages.append(
                    Msg(id: pendingID, user: true, text: copy.text, images: copy.images, paths: copy.files))
                revision += 1
                status = tr("Codex is replying…", "Codex отвечает…")
                let r: Obj
                do { r = try await server.call("turn/start", params) } catch {
                    messages.removeAll { $0.id == pendingID }
                    throw error
                }
                lastPlan = planMode ? selected : ""
                drafts[key] = nil
                draft = Draft()
                if busy { turn = r.obj("turn").str("id") }
            } catch {
                busy = false
                status = ""
                let reason = error.localizedDescription
                if !selected.isEmpty && !branch && reason.localizedCaseInsensitiveContains("active writer") {
                    attached = ""
                    locked = true
                    notice = ""
                } else {
                    notice = reason
                }
            }
        }
    }
    func stop() {
        Task {
            do { _ = try await server.call("turn/interrupt", ["threadId": selected, "turnId": turn]) } catch {
                notice = error.localizedDescription
            }
        }
    }
    func notify(_ method: String, _ p: Obj) {
        if method == "blocked" {
            notice = tr(
                "Turnleaf declined an unsupported request. Open this chat in Codex to handle it.",
                "Запрос инструмента не поддерживается и отклонён. Для него откройте чат в Codex.")
            return
        }
        if method == "account/rateLimits/updated" {
            updateQuota(p.obj("rateLimits"))
            return
        }
        guard p.str("threadId") == selected else { return }
        if method == "thread/tokenUsage/updated" {
            usage = Tokens.parse(p.obj("tokenUsage"))
            return
        }
        guard busy else { return }
        let item = p.obj("item")
        switch method {
        case "turn/plan/updated": plan = p.array("plan")
        case "item/agentMessage/delta":
            let id = p.str("itemId")
            if messages.last?.id == id {
                messages[messages.count - 1].text += p.str("delta")
            } else {
                messages.append(Msg(id: id, user: false, text: p.str("delta")))
            }
            revision += 1
        case "item/started":
            status =
                item.str("type") == "commandExecution"
                ? tr("Running command…", "Выполняется команда…") : tr("Codex is working…", "Codex работает…")
        case "item/completed":
            if item.str("type") == "fileChange" {
                let paths = item.array("changes").map { $0.str("path") }.filter { !$0.isEmpty }
                if !paths.isEmpty {
                    messages.append(Msg(id: item.str("id"), user: false, text: "", paths: paths))
                    revision += 1
                }
            }
            if item.str("type") == "agentMessage" {
                let msg = Msg(id: item.str("id"), user: false, text: item.str("text"))
                if let i = messages.lastIndex(where: { $0.id == msg.id }) {
                    messages[i] = msg
                } else {
                    messages.append(msg)
                }
                revision += 1
            }
        case "turn/completed":
            busy = false
            turn = ""
            status = ""
            if let s = p.obj("turn").obj("error")["message"] as? String { notice = s }
            Task { await refresh() }
        default: break
        }
    }
}
