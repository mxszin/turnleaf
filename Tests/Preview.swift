import AppKit
import SwiftUI

// Render a fixture through the real views without loading a profile or starting Codex.
@main struct Preview {
    @MainActor static func main() throws {
        _ = NSApplication.shared
        NSApp.appearance = NSAppearance(named: .darkAqua)
        let s = Store()
        s.ready = true
        s.folders = ["atlas", "notebook", "weather-kit"].map { Folder(id: "/demo/" + $0, name: $0) }
        s.expanded = Set(s.folders.map { $0.id })
        let titles = [
            "Fix stale search results", "Refactor the cache", "Search bar layout", "Add Markdown export",
            "Review keyboard shortcuts", "Offline forecast",
        ]
        for (i, t) in titles.enumerated() {
            let dir = s.folders[i < 3 ? 0 : (i < 5 ? 1 : 2)].id
            s.chats.append(
                Chat(["id": String(i), "cwd": dir, "name": t, "updatedAt": 1_796_000_000 - i * 86400]))
        }
        s.selected = "0"
        s.cwd = s.folders[0].id
        s.models = ["GPT"]
        s.model = "GPT"
        s.efforts["GPT"] = ["low", "medium", "high"]
        s.effort = "medium"
        s.usage = Tokens(total: 13200, last: 4100, window: 32000)
        s.updateQuota(["limitId": "codex", "primary": ["windowDurationMins": 300, "usedPercent": 18]])
        s.messages = [
            Msg(id: "1", user: true, text: "Why do old results sometimes replace my latest search?"),
            Msg(
                id: "2", user: false,
                text:
                    "## Overlapping requests\n\nTyping **atlas** starts a second request while **at** is still loading. If the first one finishes last, it overwrites the newer results.\n\n| Query | Started | Completed |\n| --- | --- | --- |\n| at | 0 ms | 480 ms |\n| atlas | 90 ms | 210 ms |"
            ),
            Msg(id: "3", user: true, text: "Show me the smallest fix in Swift."),
            Msg(
                id: "4", user: false,
                text:
                    "Check the query again before updating the view.\n\n~~~swift\nlet matches = try await search(query)\nguard query == currentQuery else { return }\nresults = matches\n~~~\n\nThis keeps the latest results visible even if the earlier request finishes late."
            ),
        ]
        let content = HStack(spacing: 0) {
            Sidebar(s: s).frame(width: 264)
            Divider()
            Detail(s: s).background(Palette.chat)
        }
        .frame(width: 1180, height: 808).foregroundStyle(Palette.text).background(Palette.chat).environment(
            \.colorScheme, .dark
        ).tint(sea)
        let view = NSHostingView(rootView: content)
        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1180, height: 808), styleMask: [.borderless],
            backing: .buffered, defer: false)
        win.contentView = view
        view.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.7))
        let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
        view.cacheDisplay(in: view.bounds, to: rep)
        try rep.representation(using: .png, properties: [:])!.write(
            to: URL(fileURLWithPath: "docs/preview.png"))
    }
}
