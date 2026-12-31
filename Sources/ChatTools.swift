import AppKit
import SwiftUI

@MainActor func askQuestions(_ params: Obj) -> Obj {
    var replies = Obj()
    for q in params.array("questions") {
        if q["isSecret"] as? Bool == true { continue }
        let a = NSAlert()
        a.messageText = q.str("header").isEmpty ? tr("Codex question", "Вопрос Codex") : q.str("header")
        let opts = q.array("options")
        a.informativeText =
            ([q.str("question")] + opts.map { $0.str("label") + " — " + $0.str("description") }).joined(
                separator: "\n\n")
        let field = NSComboBox(frame: NSRect(x: 0, y: 0, width: 400, height: 28))
        field.addItems(withObjectValues: opts.map { $0.str("label") })
        field.placeholderString =
            opts.isEmpty
            ? tr("Enter your answer", "Введите ответ")
            : tr("Choose or type an answer", "Выберите или введите ответ")
        a.accessoryView = field
        a.window.initialFirstResponder = field
        a.addButton(withTitle: tr("Reply", "Ответить"))
        a.addButton(withTitle: tr("Skip", "Пропустить"))
        if a.runModal() == .alertFirstButtonReturn && !field.stringValue.isEmpty {
            replies[q.str("id")] = ["answers": [field.stringValue]]
        }
    }
    return ["answers": replies]
}
extension Store {
    func rename(_ c: Chat) {
        let panel = NSAlert()
        panel.messageText = tr("Conversation name", "Название диалога")
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 370, height: 25))
        field.stringValue = c.title
        panel.accessoryView = field
        panel.window.initialFirstResponder = field
        panel.addButton(withTitle: tr("Save", "Сохранить"))
        panel.addButton(withTitle: tr("Cancel", "Отмена"))
        guard panel.runModal() == .alertFirstButtonReturn else { return }
        let name = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        if !name.isEmpty { mutate(c, "thread/name/set", ["name": name]) }
    }
    func mutate(_ c: Chat, _ method: String, _ extra: Obj = [:]) {
        guard !busy else { return }
        Task {
            do {
                var args = extra
                args["threadId"] = c.id
                if attached == c.id && method == "thread/archive" {
                    _ = try await server.call("thread/unsubscribe", ["threadId": c.id])
                    attached = ""
                }
                _ = try await server.call(method, args)
                await refresh()
                if selected == c.id, let updated = current { reveal(updated) }
            } catch { notice = error.localizedDescription }
        }
    }
    func attachFile(_ url: URL) {
        if let image = NSImage(contentsOf: url),
            ["png", "gif", "jpg", "jpeg", "webp", "heic", "tiff", "bmp"].contains(
                url.pathExtension.lowercased())
        {
            attach(image)
        } else if !draft.files.contains(url.path) {
            draft.files.append(url.path)
        }
    }
    func addFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.directoryURL = URL(fileURLWithPath: base)
        panel.prompt = tr("Open in Turnleaf", "Открыть в Turnleaf")
        if panel.runModal() == .OK, let url = panel.url {
            var paths = UserDefaults.standard.stringArray(forKey: "folders") ?? []
            if !paths.contains(url.path) {
                paths.append(url.path)
                UserDefaults.standard.set(paths, forKey: "folders")
            }
            folders = Folder.folders(chats)
            newIn(url.path)
        }
    }
    func lookup(_ q: String) async {
        fullText = [:]
        guard ready, q.count > 1 else { return }
        do {
            try await Task.sleep(nanoseconds: 350_000_000)
            let r = try await server.call("thread/search", ["searchTerm": q, "limit": 100])
            guard !Task.isCancelled, search == q else { return }
            for hit in r.array("data") { fullText[hit.obj("thread").str("id")] = hit.str("snippet") }
        } catch {}
    }
    func loadSkills() async {
        let dir = cwd
        do {
            let result = try await server.call("skills/list", ["cwds": [dir]])
            if cwd == dir {
                skills = result.array("data").flatMap { $0.array("skills") }.filter {
                    $0["enabled"] as? Bool == true
                }
            }
        } catch { notice = error.localizedDescription }
    }
    func steer() {
        guard busy, !turn.isEmpty, !steering, !draft.text.isEmpty, draft.files.isEmpty, draft.images.isEmpty,
            draft.skill == nil
        else { return }
        let text = draft.text
        steering = true
        let tid = turn
        Task {
            defer { steering = false }
            do {
                let input: Obj = ["type": "text", "text": text, "text_elements": [Obj]()]
                _ = try await server.call(
                    "turn/steer", ["threadId": selected, "expectedTurnId": tid, "input": [input]])
                if draft.text == text { draft.text = "" }
                messages.append(Msg(id: UUID().uuidString, user: true, text: text))
                revision += 1
            } catch { notice = error.localizedDescription }
        }
    }
    func copyChat() {
        let body = messages.map {
            ($0.user ? tr("### You", "### Вы") : "### Codex") + "\n\n" + $0.text + "\n"
                + $0.paths.joined(separator: "\n")
        }.joined(separator: "\n\n")
        copyText("# " + activeTitle + "\n\n" + body)
    }
}
struct ChatActions: View {
    @ObservedObject var s: Store
    let c: Chat
    var body: some View {
        Button(tr("Open project in VS Code", "Открыть проект в VS Code")) { s.openCode(folder: c.cwd) }
        Button(tr("Show in Finder", "Показать в Finder")) {
            NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: c.cwd)
        }
        Button(tr("Copy ID", "Скопировать ID")) { copyText(c.id) }
        if c.id == s.selected {
            Button(tr("Copy as Markdown", "Скопировать чат в Markdown")) { s.copyChat() }
        }
        Divider()
        if !c.archived {
            Button(tr("Rename…", "Переименовать…")) { s.rename(c) }.disabled(s.busy)
            Button(tr("Archive", "В архив")) { s.mutate(c, "thread/archive") }.disabled(s.busy)
        } else {
            Button(tr("Restore", "Восстановить")) { s.mutate(c, "thread/unarchive") }.disabled(s.busy)
        }
    }
}
struct DraftChips: View {
    @ObservedObject var s: Store
    var body: some View {
        if !s.draft.files.isEmpty || s.draft.skill != nil {
            ScrollView(.horizontal) {
                HStack {
                    if let skill = s.draft.skill {
                        Button {
                            s.draft.skill = nil
                        } label: {
                            Label(skill.str("name"), systemImage: "xmark.circle")
                        }.help(tr("Remove skill", "Убрать навык"))
                    }
                    ForEach(s.draft.files, id: \.self) { path in
                        Button {
                            s.draft.files.removeAll { $0 == path }
                        } label: {
                            Label((path as NSString).lastPathComponent, systemImage: "xmark.circle")
                        }.help(path + tr(" · Remove reference", " · Убрать ссылку"))
                    }
                }
            }
        }
    }
}
struct ToolsMenu: View {
    @ObservedObject var s: Store
    var body: some View {
        Menu {
            Button(tr("Files and images…", "Файлы и изображения…")) { s.pick() }
            Button(s.planMode ? tr("✓ Plan mode", "✓ Режим плана") : tr("Plan mode", "Режим плана")) {
                s.planMode.toggle()
            }.disabled(s.defaultModel.isEmpty)
            Menu(tr("Skills", "Навыки")) {
                if s.skills.isEmpty { Text(tr("No skills loaded", "Нет загруженных навыков")) }
                ForEach(s.skills.indices, id: \.self) { i in
                    let skill = s.skills[i]
                    Button(skill.str("name")) { s.draft.skill = skill }
                }
            }
            Button(tr("Refresh skills", "Обновить навыки")) { Task { await s.loadSkills() } }
        } label: {
            Image(systemName: "plus").font(.system(size: 16, weight: .medium)).foregroundStyle(Palette.text)
                .frame(width: 26, height: 28)
        }
        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().tint(Palette.text).help(
            tr("Files, plans and skills", "Файлы, план и навыки")
        ).task(id: s.ready ? s.cwd : "") { if s.ready { await s.loadSkills() } }
    }
}
