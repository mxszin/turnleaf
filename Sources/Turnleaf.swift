import AppKit
import SwiftUI

@main struct Turnleaf: App {
    @StateObject var store = Store()
    var body: some Scene {
        Window("Turnleaf", id: "turnleafSidebar") {
            HSplitView {
                if store.showSidebar {
                    Sidebar(s: store).ignoresSafeArea(.container, edges: .top).frame(
                        minWidth: 220, idealWidth: 250, maxWidth: 278)
                }
                Detail(s: store).ignoresSafeArea(.container, edges: .top).frame(
                    minWidth: 500, maxWidth: .infinity, maxHeight: .infinity
                ).background(Palette.chat)
            }.foregroundStyle(Palette.text).background(Palette.chat).preferredColorScheme(.dark).background(
                WindowTop()
            ).ignoresSafeArea(.container, edges: .top).frame(minHeight: 510).tint(sea).task {
                if !store.ready && !store.server.process.isRunning { await store.connect() }
            }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) {
                _ in if store.server.process.isRunning { store.server.process.terminate() }
            }
        }.defaultSize(width: 1170, height: 755).windowStyle(.hiddenTitleBar).commands {
            CommandGroup(replacing: .newItem) {
                Button(tr("New chat", "Новый диалог")) { store.newIn(store.scope) }.keyboardShortcut("n")
                    .disabled(store.busy)
            }
        }
    }
}
