import Foundation

@main struct Handshake {
    @MainActor static func main() async throws {
        let s = Server()
        try await s.start()
        defer { if s.process.isRunning { s.process.terminate() } }
        _ = try await s.call("thread/list", ["limit": 1])
        print("OK: initialized Codex app-server and listed threads without sending a prompt.")
    }
}
