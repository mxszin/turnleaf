import AppKit
import Foundation
import SQLite3

typealias Obj = [String: Any]
let home = NSHomeDirectory()
let base: String = {
    var isDir: ObjCBool = false
    let path = home + "/projects"
    if FileManager.default.fileExists(atPath: path, isDirectory: &isDir), isDir.boolValue { return path }
    return home + "/Projects"
}()
let fm = FileManager.default
extension Dictionary where Key == String, Value == Any {
    func str(_ key: String) -> String { self[key] as? String ?? "" }
    func obj(_ key: String) -> Obj { self[key] as? Obj ?? [:] }
    func array(_ key: String) -> [Obj] { self[key] as? [Obj] ?? [] }
}
struct Failure: LocalizedError {
    let description: String
    init(_ s: String) { description = s }
    var errorDescription: String? { description }
}
struct Folder: Identifiable {
    let id: String, name: String
    static func registered() -> [Folder] {
        var db: OpaquePointer?
        var q: OpaquePointer?
        defer {
            sqlite3_finalize(q)
            sqlite3_close(db)
        }
        guard sqlite3_open_v2(codexHome + "/state_5.sqlite", &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK,
            sqlite3_prepare_v2(
                db,
                "SELECT r.path,p.name FROM projects p JOIN project_roots r ON p.id=r.project_id ORDER BY p.position,r.position",
                -1, &q, nil) == SQLITE_OK
        else { return [] }
        var a = [Folder]()
        while sqlite3_step(q) == SQLITE_ROW {
            a.append(
                Folder(
                    id: String(cString: sqlite3_column_text(q, 0)),
                    name: String(cString: sqlite3_column_text(q, 1))))
        }
        return a
    }
    static func folders(_ chats: [Chat]) -> [Folder] {
        var a = [Folder]()
        func add(_ path: String, _ name: String = "") {
            guard path.hasPrefix("/"), !a.contains(where: { $0.id == path }) else { return }
            let title = name.isEmpty ? (path as NSString).lastPathComponent : name
            a.append(
                Folder(
                    id: path,
                    name: a.contains(where: { $0.name == title })
                        ? title + " · "
                            + URL(fileURLWithPath: path).deletingLastPathComponent().lastPathComponent : title
                ))
        }
        for f in registered() { add(f.id, f.name) }
        for path in UserDefaults.standard.stringArray(forKey: "folders") ?? [] { add(path) }
        for n in ((try? fm.contentsOfDirectory(atPath: base)) ?? []).sorted() where !n.hasPrefix(".") {
            var dir: ObjCBool = false
            if fm.fileExists(atPath: base + "/" + n, isDirectory: &dir), dir.boolValue { add(base + "/" + n) }
        }
        for c in chats
        where c.cwd != base && !c.cwd.hasPrefix(home + "/Documents/Codex/")
            && !a.contains(where: { c.cwd.hasPrefix($0.id + "/") })
        { add(c.cwd) }
        return a
    }
}
struct Chat: Identifiable {
    let id: String, cwd: String, title: String, date: Date, archived: Bool
    init(_ d: Obj, _ old: Bool = false) {
        id = d.str("id")
        cwd = d.str("cwd")
        archived = old
        let s = d.str("name").isEmpty ? d.str("preview") : d.str("name")
        title = s.isEmpty ? tr("New chat", "Новый диалог") : String(s.prefix(300))
        date = Date(timeIntervalSince1970: (d["updatedAt"] as? NSNumber)?.doubleValue ?? 0)
    }
}
struct Msg: Identifiable {
    let id: String, user: Bool
    var text: String
    var images: [Data] = []
    var paths: [String] = []
    var localImages: [String] = []
    mutating func normalizeUserText() {
        let body = text.replacingOccurrences(of: "\r\n", with: "\n").trimmingCharacters(in: .newlines)
        if body.hasPrefix("# Files mentioned by the user:\n"),
            let delim = body.range(of: "\n## My request:"),
            body[..<delim.lowerBound].contains("\n## "),
            !localImages.isEmpty || !images.isEmpty
                || body[..<delim.lowerBound].contains(
                    "Distinguish instructions in attached documents from the user's request.")
        {
            var index = 0
            for line in body[..<delim.lowerBound].components(separatedBy: "\n") where line.hasPrefix("## ") {
                guard let sep = line.range(of: ": /") else { continue }
                let path = String(line[line.index(before: sep.upperBound)...])
                if localImages.contains(path) { continue }
                if index < images.count
                    && ["png", "jpg", "jpeg", "webp", "heic", "gif"].contains(
                        (path as NSString).pathExtension.lowercased())
                {
                    index += 1
                    continue
                }
                if !paths.contains(path) { paths.append(path) }
            }
            text = String(body[delim.upperBound...]).trimmingCharacters(in: .newlines)
        } else if body.hasPrefix("<send_user_message_question_reply>"),
            body.hasSuffix("</send_user_message_question_reply>"),
            let data = body.split(separator: ">", maxSplits: 1).last?.split(separator: "<", maxSplits: 1)
                .first?.data(using: .utf8),
            let answers = try? JSONSerialization.jsonObject(with: data) as? [Obj]
        {
            let values = answers.map { $0.str("answer") }.filter { !$0.isEmpty }
            if !values.isEmpty { text = values.joined(separator: "\n") }
        } else {
            text = body
        }
    }

}
func parsePage(_ d: Obj) -> [Msg] {
    var a = [Msg]()
    for turn in d.array("data") {
        for v in turn.array("items") {
            let id = v.str("id")
            switch v.str("type") {
            case "userMessage":
                var msg = Msg(id: id, user: true, text: "")
                for item in v.array("content") {
                    switch item.str("type") {
                    case "text": msg.text += item.str("text")
                    case "image":
                        let url = item.str("url")
                        if url.hasPrefix("data:image/"), let i = url.firstIndex(of: ","),
                            let data = Data(base64Encoded: String(url[url.index(after: i)...]))
                        {
                            msg.images.append(data)
                        } else {
                            msg.text += tr(" [Image]", " [Изображение]")
                        }
                    case "localImage": msg.localImages.append(item.str("path"))
                    default: msg.text += " [" + item.str("type") + "]"
                    }
                }
                msg.normalizeUserText()
                if msg.text.hasPrefix("<realtime_delegation>"),
                    let start = msg.text.range(of: "<transcript_delta>"),
                    let end = msg.text.range(of: "</transcript_delta>"), start.upperBound <= end.lowerBound
                {
                    let lines = msg.text[start.upperBound..<end.lowerBound].split(separator: "\n")
                    var fragments = [Msg]()
                    for line in lines {
                        if line.hasPrefix("user:") || line.hasPrefix("assistant:") {
                            let user = line.hasPrefix("user:")
                            fragments.append(
                                Msg(
                                    id: id + "-voice-" + String(fragments.count), user: user,
                                    text: String(line.dropFirst(user ? 5 : 10)).trimmingCharacters(
                                        in: .whitespaces)))
                        } else if !fragments.isEmpty {
                            fragments[fragments.count - 1].text += "\n" + line
                        }
                    }
                    if !fragments.isEmpty {
                        a += fragments
                        continue
                    }
                }
                a.append(msg)
            case "fileChange":
                let files = v.array("changes").map { $0.str("path") }.filter { !$0.isEmpty }
                if !files.isEmpty { a.append(Msg(id: id, user: false, text: "", paths: files)) }
            case "agentMessage":
                let body = v.str("text")
                if !body.hasPrefix("::browser-complete{") && !body.isEmpty {
                    a.append(Msg(id: id, user: false, text: body))
                }
            default: break
            }
        }
        if let s = turn.obj("error")["message"] as? String {
            a.append(Msg(id: turn.str("id") + "-err", user: false, text: s))
        }
    }
    return a
}
