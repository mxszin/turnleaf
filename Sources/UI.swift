import AppKit
import ImageIO
import SwiftUI

let sea = Color(red: 0.31, green: 0.63, blue: 1)
enum Palette {
    static func gray(_ value: Double) -> Color { Color(.sRGB, white: value / 255, opacity: 1) }
    static let chat = gray(24), sidebar = gray(31), field = gray(38), selected = gray(52)
    static let text = gray(235), muted = gray(166), line = Color.white.opacity(0.10)
    static let bubble = Color(.sRGB, red: 25 / 255, green: 62 / 255, blue: 116 / 255, opacity: 1)
}
struct SidebarHighlight: ViewModifier {
    let selected: Bool
    @LegacyState private var hovered = false
    func body(content: Content) -> some View {
        content.background(
            selected ? Palette.selected : (hovered ? Color.white.opacity(0.055) : Color.clear),
            in: RoundedRectangle(cornerRadius: 8)
        )
        .contentShape(Rectangle()).onHover { hovered = $0 }
    }
}
struct HeaderButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        HoverIcon(content: configuration.label, pressed: configuration.isPressed)
    }
    struct HoverIcon: View {
        let content: ButtonStyleConfiguration.Label
        let pressed: Bool
        @LegacyState var hovered = false
        var body: some View {
            content.frame(width: 28, height: 28).foregroundStyle(hovered ? Color.white : Palette.muted)
                .background(
                    Color.white.opacity(pressed ? 0.13 : (hovered ? 0.075 : 0)),
                    in: RoundedRectangle(cornerRadius: 7)
                )
                .contentShape(Rectangle()).onHover { hovered = $0 }
        }
    }
}
func copyText(_ s: String) {
    let pb = NSPasteboard.general
    pb.clearContents()
    pb.setString(s, forType: .string)
}
class InputView: NSTextView {
    var store: Store?
    override func paste(_ sender: Any?) {
        if let image = NSImage(pasteboard: .general) {
            store?.attach(image)
        } else {
            pasteAsPlainText(sender)
        }
    }
    override func keyDown(with e: NSEvent) {
        if (e.keyCode == 36 || e.keyCode == 76) && !e.modifierFlags.contains(.shift) && !hasMarkedText() {
            store?.send()
        } else {
            super.keyDown(with: e)
        }
    }
}
struct Editor: NSViewRepresentable {
    @ObservedObject var store: Store
    final class Delegate: NSObject, NSTextViewDelegate {
        var store: Store?
        func textDidChange(_ notification: Notification) {
            if let v = notification.object as? NSTextView { store?.draft.text = v.string }
        }
    }
    func makeCoordinator() -> Delegate { Delegate() }
    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
        let v = InputView()
        v.isRichText = false
        v.isAutomaticSpellingCorrectionEnabled = false
        v.isAutomaticQuoteSubstitutionEnabled = false
        v.isAutomaticDashSubstitutionEnabled = false
        v.font = .systemFont(ofSize: 15)
        v.textColor = NSColor(white: 0.94, alpha: 1)
        v.insertionPointColor = .white
        v.drawsBackground = false
        v.autoresizingMask = [.width]
        v.isVerticallyResizable = true
        v.textContainer?.widthTracksTextView = true
        v.store = store
        v.delegate = context.coordinator
        context.coordinator.store = store
        v.setAccessibilityLabel(tr("Message Codex", "Сообщение для Codex"))
        scroll.documentView = v
        return scroll
    }
    func updateNSView(_ ns: NSScrollView, context: Context) {
        if let v = ns.documentView as? InputView {
            if v.string != store.draft.text { v.string = store.draft.text }
            v.isEditable = !store.busy || (!store.turn.isEmpty && !store.steering)
        }
    }
}
struct CodeBlock: View {
    let source: String
    var body: some View {
        let parts = source.split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: false)
        let code = parts.count > 1 ? String(parts[1]) : source
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text(parts.count > 1 ? String(parts[0]) : tr("Code", "Код")).foregroundStyle(.secondary)
                Spacer()
                Button(tr("Copy", "Скопировать")) { copyText(code) }.buttonStyle(.plain).foregroundStyle(sea)
            }.font(.caption)
            ScrollView(.horizontal) {
                Text(verbatim: code).font(.system(size: 13, design: .monospaced)).textSelection(.enabled)
                    .fixedSize()
            }
        }.padding(12).background(Palette.sidebar, in: RoundedRectangle(cornerRadius: 12)).overlay(
            RoundedRectangle(cornerRadius: 12).stroke(Palette.line, lineWidth: 0.7))
    }
}
struct AttachmentTile: View {
    let path: String?
    let data: Data?
    @LegacyState private var enlarged = false
    @LegacyState private var thumb: NSImage?
    @LegacyState private var failed = false
    private func load(_ size: Int) -> NSImage? {
        let src: CGImageSource?
        if let path {
            src = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil)
        } else if let data {
            src = CGImageSourceCreateWithData(data as CFData, nil)
        } else {
            return nil
        }
        let opts =
            [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: size,
            ] as CFDictionary
        guard let src, let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts) else { return nil }
        return NSImage(cgImage: cg, size: .zero)
    }
    var body: some View {
        Button {
            enlarged = true
        } label: {
            Group {
                if let thumb {
                    Image(nsImage: thumb).resizable().scaledToFill()
                } else if failed {
                    Image(systemName: "photo.badge.exclamationmark").font(.title2).foregroundStyle(.secondary)
                } else {
                    ProgressView().controlSize(.small)
                }
            }.frame(width: 80, height: 80).background(Color.secondary.opacity(0.08))
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .overlay(
                    RoundedRectangle(cornerRadius: 12).stroke(Color.secondary.opacity(0.35), lineWidth: 0.75)
                )
                .contentShape(Rectangle())
        }.buttonStyle(.plain).disabled(failed)
            .accessibilityLabel(
                failed
                    ? tr("Image unavailable", "Изображение недоступно")
                    : tr("Open image", "Открыть изображение")
            )
            .help(
                failed
                    ? tr("Original image unavailable", "Исходное изображение недоступно")
                    : tr("Open image", "Открыть изображение")
            )
            .task {
                thumb = load(230)
                failed = thumb == nil
            }
            .popover(isPresented: $enlarged) {
                if let image = load(2000) ?? thumb {
                    let bounds = NSScreen.main?.visibleFrame.size ?? CGSize(width: 1000, height: 750)
                    let scale = min(
                        1, bounds.width * 0.68 / image.size.width, bounds.height * 0.68 / image.size.height)
                    Image(nsImage: image).resizable().scaledToFit()
                        .frame(
                            width: max(150, image.size.width * scale),
                            height: max(90, image.size.height * scale)
                        ).padding(8)
                        .onTapGesture { enlarged = false }
                }
            }
    }
}
struct Bubble: View {
    @EnvironmentObject var store: Store
    let msg: Msg
    var body: some View {
        VStack(alignment: msg.user ? .trailing : .leading, spacing: 8) {
            if !msg.images.isEmpty || !msg.localImages.isEmpty {
                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 80, maximum: 80), spacing: 8)],
                    alignment: .trailing, spacing: 8
                ) {
                    ForEach(Array(msg.localImages.enumerated()), id: \.offset) { _, path in
                        AttachmentTile(path: path, data: nil)
                    }
                    ForEach(Array(msg.images.enumerated()), id: \.offset) { _, data in
                        AttachmentTile(path: nil, data: data)
                    }
                }.frame(maxWidth: CGFloat(min(4, msg.localImages.count + msg.images.count)) * 88 - 8)
            }
            ForEach(msg.paths, id: \.self) { path in
                Button {
                    store.openCode(path)
                } label: {
                    Label((path as NSString).lastPathComponent, systemImage: "doc")
                }.buttonStyle(.link).help(path)
            }
            if msg.user {
                if !msg.text.isEmpty {
                    Text(verbatim: msg.text).textSelection(.enabled).fixedSize(
                        horizontal: false, vertical: true
                    )
                    .padding(.horizontal, 16).padding(.vertical, 11)
                    .foregroundStyle(Color.white)
                    .background(Palette.bubble, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                }
            } else if !msg.text.isEmpty {
                MarkdownText(raw: msg.text, root: store.cwd).equatable()
            }
        }.font(.system(size: 15)).lineSpacing(3)
            .frame(maxWidth: msg.user ? 600 : .infinity, alignment: msg.user ? .trailing : .leading)
            .padding(.leading, msg.user ? 46 : 0).padding(.trailing, msg.user ? 0 : 14)
            .frame(maxWidth: .infinity, alignment: msg.user ? .trailing : .leading)
            .contextMenu { if !msg.text.isEmpty { Button(tr("Copy", "Скопировать")) { copyText(msg.text) } } }
    }
}
struct WindowTop: NSViewRepresentable {
    final class Host: NSView {
        var monitor: Any?
        var previous: NSRect?
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let monitor {
                NSEvent.removeMonitor(monitor)
                self.monitor = nil
            }
            guard let win = window else { return }
            win.titlebarAppearsTransparent = true
            win.appearance = NSAppearance(named: .darkAqua)
            win.backgroundColor = NSColor(srgbRed: 24 / 255, green: 24 / 255, blue: 24 / 255, alpha: 1)
            if let content = win.contentView as? NSHostingView<AnyView> { content.safeAreaRegions = [] }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self, weak win] e in
                guard let self, let w = win, e.window === w, e.clickCount == 2,
                    !w.styleMask.contains(.fullScreen),
                    e.locationInWindow.y > w.frame.height - 48, let screen = w.screen
                else { return e }
                let point = e.locationInWindow
                if point.x < 130 || point.x > w.frame.width - 176 { return e }
                let target = screen.visibleFrame
                let close = abs(w.frame.width - target.width) < 3 && abs(w.frame.height - target.height) < 3
                if close {
                    let restore =
                        self.previous ?? target.insetBy(dx: target.width * 0.1, dy: target.height * 0.09)
                    w.setFrame(w.constrainFrameRect(restore, to: screen), display: true, animate: false)
                    self.previous = nil
                } else {
                    self.previous = w.frame
                    w.setFrame(target, display: true, animate: false)
                }
                return nil
            }
        }
        deinit { if let monitor { NSEvent.removeMonitor(monitor) } }
    }
    func makeNSView(context: Context) -> Host { Host() }
    func updateNSView(_ v: Host, context: Context) {}
}
struct DragZone: NSViewRepresentable {
    class Zone: NSView {
        override var mouseDownCanMoveWindow: Bool { true }
        override func mouseDown(with event: NSEvent) {
            if event.clickCount == 1 { window?.performDrag(with: event) }
        }
    }
    func makeNSView(context: Context) -> Zone { Zone() }
    func updateNSView(_ v: Zone, context: Context) {}
}
struct Sidebar: View {
    @ObservedObject var s: Store
    func row(_ c: Chat) -> some View {
        Button {
            s.open(c)
        } label: {
            HStack(spacing: 6) {
                Text(c.title).lineLimit(1).font(
                    .system(size: 13, weight: s.selected == c.id ? .medium : .regular))
                Spacer(minLength: 0)
                Text(c.date.formatted(.dateTime.day().month(.abbreviated).locale(Locale.current))).font(
                    .system(size: 10)
                ).foregroundStyle(.secondary)
            }.padding(.leading, 26).padding(.trailing, 8).frame(height: 32).foregroundStyle(
                s.selected == c.id ? Color.white : Palette.text
            ).modifier(SidebarHighlight(selected: s.selected == c.id))
        }.help(s.fullText[c.id] ?? c.title).contextMenu { ChatActions(s: s, c: c) }
    }
    func group(_ key: String, _ name: String, _ icon: String, _ chats: [Chat]) -> some View {
        let open = s.expanded.contains(key)
        return VStack(spacing: 1) {
            HStack(spacing: 5) {
                Button {
                    if chats.isEmpty && key != "#" { s.newIn(key) } else { s.toggle(key) }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: icon == "folder" && open ? "folder.open" : icon).frame(width: 17)
                            .foregroundStyle(Palette.muted)
                        Text(name).font(.system(size: 13, weight: .medium)).lineLimit(1).truncationMode(
                            .middle)
                        Spacer(minLength: 0)
                        if !chats.isEmpty {
                            Image(systemName: open ? "chevron.down" : "chevron.right").font(
                                .system(size: 9, weight: .medium)
                            ).foregroundStyle(.secondary)
                        }
                    }.frame(height: 33).contentShape(Rectangle())
                }.help(key.hasPrefix("/") ? key : name).contextMenu {
                    if key.hasPrefix("/") {
                        Button(tr("Open in VS Code", "Открыть в VS Code")) { s.openCode(folder: key) }
                        Button(tr("Show in Finder", "Показать в Finder")) {
                            NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: key)
                        }
                    }
                }
                if key != "#" {
                    Button {
                        s.newIn(key)
                    } label: {
                        Image(systemName: "plus").frame(width: 21, height: 24).foregroundStyle(.secondary)
                    }.help(tr("New chat · ", "Новый диалог · ") + name)
                }
            }.padding(.leading, 7).padding(.trailing, 3)
            if open { ForEach(chats) { row($0) } }
        }
    }
    var body: some View {
        VStack(spacing: 6) {
            HStack {
                Spacer()
                Button {
                    if !s.busy { s.addFolder() }
                } label: {
                    Image(systemName: "folder.badge.plus")
                }.help(tr("Add folder to Turnleaf", "Добавить папку в Turnleaf"))
                Button {
                    s.showSidebar = false
                } label: {
                    Image(systemName: "sidebar.left")
                }.help(tr("Hide sidebar", "Скрыть панель"))
            }.padding(.trailing, 9).frame(height: 46)
            Button {
                if !s.busy { s.newIn(s.scope) }
            } label: {
                HStack(spacing: 9) {
                    Image(systemName: "square.and.pencil").foregroundStyle(Palette.text)
                    Text(tr("New chat", "Новый диалог")).fontWeight(.medium)
                    Spacer()
                    Text("⌘N").font(.caption).foregroundStyle(.secondary)
                }.padding(.horizontal, 8).frame(height: 33).modifier(SidebarHighlight(selected: false))
            }
            HStack {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField(tr("Search chats", "Поиск по диалогам"), text: $s.search).textFieldStyle(.plain)
                    .task(id: s.search) { await s.lookup(s.search) }
                if !s.search.isEmpty {
                    Button {
                        s.search = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                    }
                }
            }.padding(.horizontal, 9).frame(height: 33).background(
                Color.white.opacity(0.045), in: RoundedRectangle(cornerRadius: 8))
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 4) {
                    if s.search.isEmpty {
                        Text(tr("Projects", "Проекты")).font(.system(size: 12, weight: .medium))
                            .foregroundStyle(Palette.muted).padding(.top, 11).padding(.leading, 8)
                        let groups = Dictionary(
                            grouping: s.chats.filter { !$0.archived }, by: { s.group($0) })
                        ForEach(s.folders.filter { groups[$0.id] != nil || $0.id == s.scope }) { f in
                            group(f.id, f.name, "folder", groups[f.id] ?? [])
                        }
                        let rest = s.folders.filter { groups[$0.id] == nil && $0.id != s.scope }
                        if !rest.isEmpty {
                            Button {
                                s.showRest.toggle()
                            } label: {
                                Label(
                                    s.showRest
                                        ? tr("Show fewer folders", "Скрыть остальные")
                                        : tr("More folders (\(rest.count))", "Ещё папки (\(rest.count))"),
                                    systemImage: s.showRest ? "chevron.up" : "ellipsis"
                                ).font(.callout).foregroundStyle(.secondary).padding(8)
                            }
                            if s.showRest { ForEach(rest) { f in group(f.id, f.name, "folder", []) } }
                        }
                        Divider().padding(.vertical, 7)
                        group(
                            "-", tr("No project", "Без проекта"), "bubble.left.and.bubble.right",
                            groups["-"] ?? [])
                        group("#", tr("Archive", "Архив"), "archivebox", s.chats.filter { $0.archived })
                    } else {
                        let found = s.chats.filter {
                            $0.title.localizedCaseInsensitiveContains(s.search)
                                || $0.cwd.localizedCaseInsensitiveContains(s.search)
                                || s.fullText[$0.id] != nil
                        }
                        Text(tr("\(found.count) results", "Найдено: \(found.count)")).font(.caption)
                            .foregroundStyle(.secondary).padding(8)
                        ForEach(found) { row($0) }
                    }
                }
            }.disabled(s.busy)
            HStack {
                Circle().fill(s.ready ? sea : Color.orange).frame(width: 7, height: 7)
                Text("Turnleaf").font(.callout.weight(.medium))
                Spacer()
                QuotaButton(s: s)
                Button {
                    Task {
                        await s.refresh()
                        if let c = s.current, !s.busy { s.open(c) }
                    }
                } label: {
                    Image(systemName: "arrow.clockwise")
                }.help(tr("Refresh", "Обновить")).keyboardShortcut("r")
            }.foregroundStyle(Palette.muted).padding(6).overlay(alignment: .top) {
                Rectangle().fill(Palette.line).frame(height: 0.5)
            }
        }.buttonStyle(.plain).padding(.horizontal, 10).padding(.bottom, 5).frame(maxHeight: .infinity)
            .background(Palette.sidebar)
    }
}
struct AccessControl: View {
    @ObservedObject var s: Store
    @LegacyState private var show = false
    @LegacyState private var confirm = false
    var body: some View {
        Button {
            show.toggle()
        } label: {
            HStack(spacing: 5) {
                Image(systemName: s.access.icon)
                ViewThatFits(in: .horizontal) {
                    Text(s.access.title).fixedSize()
                    EmptyView().frame(width: 0)
                }
                Image(systemName: "chevron.down").font(.caption2)
            }.foregroundStyle(s.access == .full ? Color.orange : Palette.muted).padding(.vertical, 5)
                .contentShape(Rectangle())
        }.buttonStyle(.plain).help(tr("Permissions · ", "Разрешения · ") + s.access.title).accessibilityLabel(
            tr("Permissions · ", "Разрешения · ") + s.access.title
        )
        .popover(isPresented: $show, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 3) {
                Text(tr("Permissions", "Разрешения")).font(.headline).padding(10)
                ForEach(AccessMode.allCases, id: \.self) { mode in
                    Button {
                        show = false
                        if mode == .full && s.access != .full { confirm = true } else { s.access = mode }
                    } label: {
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: mode.icon).frame(width: 18)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(mode.title).fontWeight(.medium)
                                Text(mode.detail).font(.callout).foregroundStyle(Palette.muted).fixedSize(
                                    horizontal: false, vertical: true)
                            }
                            Spacer()
                            if mode == s.access { Image(systemName: "checkmark").foregroundStyle(Color.blue) }
                        }.padding(10).contentShape(Rectangle())
                    }.buttonStyle(OptionStyle()).foregroundStyle(mode == .full ? Color.orange : Palette.text)
                }
            }.padding(6).frame(width: 340)
        }
        .alert(tr("Enable full access?", "Включить полный доступ?"), isPresented: $confirm) {
            Button(tr("Cancel", "Отмена"), role: .cancel) {}
            Button(tr("Enable", "Включить"), role: .destructive) { if !s.busy { s.access = .full } }
        } message: {
            Text(
                tr(
                    "Codex can run commands, edit and delete files outside this project, and access the network without asking. This lasts until you change chats or permissions.",
                    "Codex сможет запускать команды, изменять и удалять файлы за пределами проекта и обращаться к сети без запроса. Действует до смены диалога или режима."
                ))
        }
    }
}
struct OptionStyle: ButtonStyle {
    @LegacyState private var over = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.background(
            Color.white.opacity(configuration.isPressed ? 0.14 : over ? 0.08 : 0),
            in: RoundedRectangle(cornerRadius: 9)
        ).onHover { over = $0 }
    }
}
struct ModelControl: View {
    @ObservedObject var s: Store
    func level(_ id: String) -> String {
        [
            "none": tr("Off", "Выкл."), "minimal": tr("Minimal", "Минимальный"), "low": tr("Low", "Низкий"),
            "medium": tr("Medium", "Средний"), "high": tr("High", "Высокий"),
            "xhigh": tr("Extra high", "Очень высокий"), "max": tr("Max", "Максимальный"),
            "ultra": tr("Ultra", "Ультра"), "persistent": "Persistent",
        ][id] ?? id
    }
    var body: some View {
        Menu {
            if !s.effortChoices.isEmpty {
                Picker(tr("Reasoning effort", "Уровень рассуждения"), selection: $s.effort) {
                    ForEach(s.effortChoices, id: \.self) { value in Text(level(value)).tag(value) }
                }.pickerStyle(.menu)
                Divider()
            }
            Picker(tr("Model", "Модель"), selection: Binding(get: { s.model }, set: { s.pickModel($0) })) {
                ForEach(s.models, id: \.self) { id in Text(s.labels[id] ?? id).tag(id) }
            }.pickerStyle(.inline)
        } label: {
            Text(s.modelTitle + (s.effort.isEmpty ? "" : " · " + level(s.effort))).lineLimit(1)
        }.menuStyle(.borderlessButton).fixedSize().tint(Palette.text).layoutPriority(1).help(
            tr("Model and reasoning effort", "Модель и уровень рассуждения"))
    }
}

struct Composer: View {
    @ObservedObject var s: Store
    var body: some View {
        VStack(spacing: 8) {
            DraftChips(s: s)
            if s.planMode {
                HStack {
                    Button(tr("Plan  ×", "План  ×")) { s.planMode = false }.buttonStyle(.bordered).tint(sea)
                        .disabled(s.busy)
                    Spacer()
                }
            }
            if !s.draft.images.isEmpty {
                ScrollView(.horizontal) {
                    HStack {
                        ForEach(Array(s.draft.images.enumerated()), id: \.offset) { i, data in
                            if let im = NSImage(data: data) {
                                Image(nsImage: im).resizable().scaledToFit().frame(height: 54).overlay(
                                    alignment: .topTrailing
                                ) {
                                    Button {
                                        if s.draft.images.indices.contains(i) { s.draft.images.remove(at: i) }
                                    } label: {
                                        Image(systemName: "xmark.circle.fill")
                                    }.buttonStyle(.plain).disabled(s.busy)
                                }
                            }
                        }
                    }
                }
            }
            ZStack(alignment: .topLeading) {
                if s.draft.text.isEmpty {
                    Text(
                        s.busy
                            ? tr("Send a follow-up while Codex works…", "Уточнить задачу во время работы…")
                            : tr("Ask Codex or describe a task…", "Спросите Codex или опишите задачу…")
                    ).font(.system(size: 15)).foregroundStyle(Palette.muted).padding(.leading, 5)
                }
                Editor(store: s).frame(height: 47)
            }
            HStack {
                ToolsMenu(s: s).disabled(s.busy)
                AccessControl(s: s).disabled(s.busy)
                Spacer(minLength: 0)
                ModelControl(s: s).disabled(s.busy || s.models.isEmpty)
                UsageView(s: s)
                if s.busy {
                    if !s.draft.text.isEmpty && !s.turn.isEmpty {
                        Button {
                            s.steer()
                        } label: {
                            Image(systemName: "arrow.up.circle.fill").font(.title)
                        }.buttonStyle(.plain).help(tr("Send follow-up", "Уточнить задачу")).disabled(
                            s.steering)
                    }
                    Button {
                        s.stop()
                    } label: {
                        Image(systemName: "stop.circle.fill").font(.title)
                    }.buttonStyle(.plain).disabled(s.turn.isEmpty)
                } else {
                    Button {
                        s.send()
                    } label: {
                        Image(systemName: "arrow.up").font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(s.canSend ? Color.white : Palette.chat).frame(
                                width: 30, height: 30
                            ).background(s.canSend ? Color.blue : Palette.gray(136), in: Circle())
                    }.buttonStyle(.plain).disabled(!s.canSend).help(
                        tr("Send ↵   New line ⇧↵", "Отправить ↵   Новая строка ⇧↵"))
                }
            }
        }.padding(.top, 15).padding(.horizontal, 12).padding(.bottom, 10)
            .background(Palette.field, in: RoundedRectangle(cornerRadius: 23, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 23, style: .continuous).stroke(
                    Color.white.opacity(0.14), lineWidth: 0.8)
            )
            .shadow(color: .black.opacity(0.14), radius: 7, y: 3)
            .padding(.horizontal, 20).padding(.bottom, 18).padding(.top, 5)
    }
}
struct Detail: View {
    @ObservedObject var s: Store

    var body: some View {
        ScrollViewReader { proxy in
            VStack(spacing: 0) {
                HStack(spacing: 4) {
                    if !s.showSidebar {
                        Button {
                            s.showSidebar = true
                        } label: {
                            Image(systemName: "sidebar.left")
                        }.padding(.leading, 80)
                        QuotaButton(s: s)
                    }
                    Text(s.activeTitle).font(.system(size: 14, weight: .semibold)).lineLimit(1).help(s.cwd)
                        .padding(.trailing, 4)
                    Spacer()
                    if let c = s.current {
                        Menu {
                            ChatActions(s: s, c: c)
                        } label: {
                            Image(systemName: "ellipsis").frame(width: 24, height: 22).foregroundStyle(
                                Palette.muted)
                        }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                    }
                    Button {
                        s.openCode()
                    } label: {
                        Image(systemName: "chevron.left.forwardslash.chevron.right")
                    }.help(tr("Open project in VS Code", "Открыть проект в VS Code")).keyboardShortcut(
                        "o", modifiers: [.command, .shift])
                    Button {
                        s.find = ""
                        s.pos = 0
                        s.showFind.toggle()
                    } label: {
                        Image(systemName: "magnifyingglass")
                    }.keyboardShortcut("f").help(tr("Search this chat", "Поиск по переписке"))
                    Button {
                        if let first = s.messages.first { proxy.scrollTo(first.id, anchor: .top) }
                    } label: {
                        Image(systemName: "arrow.up.to.line")
                    }.help(tr("Scroll to top", "К началу"))
                    Button {
                        proxy.scrollTo("end", anchor: .bottom)
                    } label: {
                        Image(systemName: "arrow.down.to.line")
                    }.help(tr("Latest reply", "К последнему ответу"))
                }.buttonStyle(HeaderButton()).padding(.leading, 21).padding(.trailing, 14).frame(height: 48)
                    .background(DragZone())
                if s.showFind {
                    let hits = s.messages.filter {
                        $0.text.localizedCaseInsensitiveContains(s.find) && !s.find.isEmpty
                    }
                    HStack {
                        TextField(tr("Find message", "Найти сообщение"), text: $s.find).onSubmit {
                            if !hits.isEmpty {
                                s.pos = (s.pos + 1) % hits.count
                                proxy.scrollTo(hits[s.pos].id, anchor: .top)
                            }
                        }.onChange(of: s.find) { _, _ in
                            s.pos = 0
                            if let h = hits.first { proxy.scrollTo(h.id, anchor: .top) }
                        }
                        Text(hits.isEmpty ? "0" : "\(s.pos+1) / \(hits.count)")
                        Button(tr("Done", "Готово")) {
                            s.showFind = false
                            s.find = ""
                        }
                    }.padding([.horizontal, .bottom])
                }
                if s.loading || (!s.ready && s.notice.isEmpty) {
                    Spacer()
                    ProgressView(tr("Loading history…", "Загрузка истории…"))
                    Spacer()
                } else if s.messages.isEmpty {
                    Spacer()
                    Image(systemName: "bubble.left.and.bubble.right").font(.largeTitle).foregroundStyle(sea)
                    Text(
                        s.selected.isEmpty
                            ? tr("New chat", "Новый диалог") : tr("No messages", "Нет сообщений")
                    ).font(.title2.bold()).padding(8)
                    Text(
                        tr(
                            "Enter to send     ⇧ Enter for a new line     ⌘ V to paste",
                            "Enter — отправить     ⇧ Enter — новая строка     ⌘ V — вставить")
                    ).font(.caption).foregroundStyle(.secondary)
                    Spacer()
                } else {
                    ScrollView {
                        LazyVStack(spacing: 23) {
                            ForEach(s.messages) { m in
                                Bubble(msg: m).environmentObject(s).environment(
                                    \.openURL, OpenURLAction { s.handleLink($0) }
                                ).id(m.id)
                            }
                            Color.clear.frame(height: 1).id("end")
                        }.frame(maxWidth: 764).padding(.horizontal, 26).padding(.top, 9).padding(.bottom, 22)
                            .frame(maxWidth: .infinity)
                    }.defaultScrollAnchor(.bottom, for: .initialOffset).defaultScrollAnchor(
                        .top, for: .alignment
                    ).onChange(of: s.revision) { _, _ in
                        if !s.showFind { proxy.scrollTo("end", anchor: .bottom) }
                    }
                }
                if s.locked {
                    VStack(alignment: .leading, spacing: 7) {
                        Text(
                            tr(
                                "Another client is writing to this chat",
                                "Этот диалог открыт для записи в другом клиенте")
                        ).fontWeight(.medium)
                        Text(
                            tr(
                                "Close the other client and try again, or send your draft in a new branch. The original conversation will stay unchanged.",
                                "Закройте другой клиент и повторите отправку или отправьте сообщение в новую ветку с этой историей. Исходный чат останется без изменений."
                            )
                        ).font(.callout).foregroundStyle(.secondary).fixedSize(
                            horizontal: false, vertical: true)
                        HStack {
                            Button(tr("Retry", "Повторить")) { s.send() }.disabled(!s.canSend)
                            Button(tr("Send in new branch", "Отправить в новую ветку")) {
                                s.send(branch: true)
                            }.buttonStyle(.borderedProminent).disabled(!s.canSend)
                            Spacer()
                            Button(tr("Close", "Закрыть")) { s.locked = false }
                        }
                    }.padding(12).background(sea.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
                        .padding(10)
                }
                if !s.notice.isEmpty {
                    HStack {
                        Text(s.notice).textSelection(.enabled).lineLimit(6)
                        Spacer()
                        Button(tr("Close", "Закрыть")) { s.notice = "" }
                    }.padding(9).background(Color.orange.opacity(0.14)).padding(8)
                }
                if s.busy && !s.plan.isEmpty {
                    VStack(alignment: .leading) {
                        ForEach(s.plan.indices, id: \.self) { i in
                            let step = s.plan[i]
                            Label(
                                step.str("step"),
                                systemImage: step.str("status") == "completed"
                                    ? "checkmark.circle.fill"
                                    : step.str("status") == "inProgress" ? "circle.dotted" : "circle"
                            ).lineLimit(1)
                        }
                    }.font(.callout).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 18)
                }
                if s.busy {
                    HStack {
                        ProgressView().controlSize(.small)
                        Text(s.status).font(.caption)
                        Spacer()
                    }.padding(10)
                }
                if s.current?.archived == true {
                    Text(tr("Archive · Read only", "Архив · Только просмотр")).padding()
                } else {
                    Composer(s: s).frame(maxWidth: 824).dropDestination(for: URL.self) { urls, _ in
                        guard !s.busy else { return false }
                        for url in urls where url.isFileURL { s.attachFile(url) }
                        return true
                    }
                }
            }
        }
    }

}
