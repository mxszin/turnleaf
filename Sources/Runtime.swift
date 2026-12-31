import Foundation

let useRussian =
    Bundle.main.preferredLocalizations.first == "ru"
    || (Bundle.main.localizations.isEmpty && Locale.preferredLanguages.first?.hasPrefix("ru") == true)

func tr(_ english: String, _ russian: String) -> String {
    useRussian ? russian : english
}

let codexHome =
    ProcessInfo.processInfo.environment["CODEX_HOME"].flatMap {
        $0.hasPrefix("/") ? URL(fileURLWithPath: $0).standardizedFileURL.path : nil
    } ?? home + "/.codex"

enum CodexCLI {
    static let bundled = "/Applications/ChatGPT.app/Contents/Resources/codex-cli"
    static func locate(
        environment env: [String: String] = ProcessInfo.processInfo.environment,
        executable: (String) -> Bool = { path in
            var directory: ObjCBool = false
            return fm.fileExists(atPath: path, isDirectory: &directory) && !directory.boolValue
                && fm.isExecutableFile(atPath: path)
        }
    ) throws -> (path: String, search: String) {
        let dirs =
            (env["PATH"] ?? "").split(separator: ":").map(String.init).filter { $0.hasPrefix("/") }
            + [
                "/opt/homebrew/bin", "/usr/local/bin", home + "/.local/bin", home + "/.volta/bin",
                home + "/.npm-global/bin", "/usr/bin", "/bin", "/usr/sbin", "/sbin",
            ]
        let fallback = bundled + "/bin/codex"
        let candidates = env["TURNLEAF_CODEX"].map { [$0] } ?? (dirs.map { $0 + "/codex" } + [fallback])
        guard let path = candidates.first(where: { $0.hasPrefix("/") && executable($0) }) else {
            throw Failure(
                tr(
                    "Install Codex CLI, run codex login, then reopen Turnleaf. For a custom location set TURNLEAF_CODEX to the absolute executable path.",
                    "Установите Codex CLI, выполните codex login и откройте Turnleaf заново. Для нестандартной установки задайте полный путь в TURNLEAF_CODEX."
                ))
        }
        let parent = URL(fileURLWithPath: path).deletingLastPathComponent().path
        let paths = [parent] + (path == fallback ? [bundled + "/codex-path"] : []) + dirs
        return (path, paths.joined(separator: ":"))
    }
}
