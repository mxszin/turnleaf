import AppKit
import SwiftUI

struct CodeLocation: Equatable {
    let path: String
    var suffix: String = ""
    init?(_ raw: String, root: String) {
        var input = raw
        if input.hasPrefix("file://") {
            guard let u = URL(string: input), u.host == nil || u.host == "" || u.host == "localhost" else {
                return nil
            }
            input = u.path + (u.fragment.map { "#" + $0 } ?? "")
        } else {
            input = raw.removingPercentEncoding ?? raw
        }
        if input.contains("://") || input.contains("\0") || input.contains("\n") { return nil }
        let pattern = #"(?::|#L)([0-9]+)(?:[:C]([0-9]+))?(?:-L?[0-9]+(?:C[0-9]+)?)?$"#
        if let rx = try? NSRegularExpression(pattern: pattern),
            let match = rx.firstMatch(in: input, range: NSRange(input.startIndex..., in: input)),
            let range = Range(match.range, in: input)
        {
            for n in 1...2 { if let r = Range(match.range(at: n), in: input) { suffix += ":" + input[r] } }
            input.removeSubrange(range)
        }
        guard !input.isEmpty, !input.hasPrefix("#") else { return nil }
        let expanded = (input as NSString).expandingTildeInPath
        let file = URL(fileURLWithPath: expanded, relativeTo: URL(fileURLWithPath: root, isDirectory: true))
            .standardizedFileURL
        self.path = file.path
    }
    static func looksLikeFile(_ s: String) -> Bool {
        guard s.count < 1024, !s.contains("\n"), !s.contains("://"), !s.contains(" | "), !s.contains(" && ")
        else { return false }
        if s.hasPrefix("/") || s.hasPrefix("~/") { return true }
        if s.contains(" ") || s.contains("(") || s.contains("=") { return false }
        return s.contains("/")
            || s.range(
                of: #"^[\w.\-]+\.[a-zA-Z0-9]{1,14}([:#]L?\d+([:C]\d+)?)?$"#, options: .regularExpression)
                != nil
    }
    static func arguments(folder: String, file: CodeLocation?) -> [String] {
        guard let f = file else { return [folder] }
        if f.path == folder { return [folder] }
        return [folder, "--goto", f.path + f.suffix]
    }
}
extension Store {
    func openCode(_ raw: String? = nil, folder: String? = nil) {
        let dir = folder ?? cwd
        var loc: CodeLocation?
        if let raw {
            var directory: ObjCBool = false
            guard let target = CodeLocation(raw, root: dir),
                fm.fileExists(atPath: target.path, isDirectory: &directory)
            else {
                notice = tr("File not found · ", "Файл не найден · ") + raw
                return
            }
            if directory.boolValue {
                openCode(folder: target.path)
                return
            }
            loc = target
        }
        guard fm.fileExists(atPath: dir) else {
            notice = tr("Cannot access folder ", "Нет доступа к папке ") + dir
            return
        }
        let options = ["/Applications", home + "/Applications"].map {
            $0 + "/Visual Studio Code.app/Contents/Resources/app/bin/code"
        }
        guard let cli = options.first(where: { fm.isExecutableFile(atPath: $0) }) else {
            notice = tr("Visual Studio Code not found", "Не найден Visual Studio Code")
            return
        }
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: cli)
        proc.arguments = CodeLocation.arguments(folder: dir, file: loc)
        proc.currentDirectoryURL = URL(fileURLWithPath: dir)
        proc.standardInput = FileHandle.nullDevice
        proc.standardOutput = FileHandle.nullDevice
        proc.standardError = FileHandle.nullDevice
        proc.terminationHandler = { [weak self] p in
            if p.terminationStatus != 0 {
                DispatchQueue.main.async {
                    self?.notice = tr("VS Code could not open the file", "VS Code не смог открыть файл")
                }
            }
        }
        do { try proc.run() } catch { notice = error.localizedDescription }
    }
    func handleLink(_ url: URL) -> OpenURLAction.Result {
        switch url.scheme?.lowercased() {
        case "http", "https", "mailto": return .systemAction
        case nil, "file":
            openCode(url.absoluteString)
            return .handled
        default:
            notice = tr("Unsupported link type", "Ссылка с такой схемой не поддерживается")
            return .discarded
        }
    }
}
