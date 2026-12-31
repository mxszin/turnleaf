import AppKit

@MainActor final class Server {
    let process = Process(), input = Pipe(), output = Pipe()
    var seq = 0, pending = [Int: CheckedContinuation<Obj, Error>]()
    var event: ((String, Obj) -> Void)?
    var ended: (() -> Void)?
    func start() async throws {
        let cli = try CodexCLI.locate()
        if !fm.fileExists(atPath: base) {
            try fm.createDirectory(atPath: base, withIntermediateDirectories: true)
        }
        process.executableURL = URL(fileURLWithPath: cli.path)
        process.arguments = ["app-server", "--listen", "stdio://"]
        process.currentDirectoryURL = URL(fileURLWithPath: base)
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = cli.search
        process.environment = env
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        try process.run()
        let h = output.fileHandleForReading
        DispatchQueue.global(qos: .userInitiated).async {
            var buf = Data()
            while true {
                let chunk = h.availableData
                if chunk.isEmpty { break }
                buf.append(chunk)
                while let i = buf.firstIndex(of: 10) {
                    let line = buf[..<i]
                    buf.removeSubrange(...i)
                    autoreleasepool {
                        if let json = try? JSONSerialization.jsonObject(with: line) as? Obj {
                            DispatchQueue.main.async { self.receive(json) }
                        }
                    }
                }
            }
            DispatchQueue.main.async {
                let p = self.pending
                self.pending.removeAll()
                for c in p.values { c.resume(throwing: Failure(tr("Server stopped", "Сервер остановлен"))) }
                self.ended?()
            }
        }
        _ = try await call(
            "initialize",
            [
                "clientInfo": ["name": "turnleaf", "title": "Turnleaf", "version": "1.5.0"],
                "capabilities": ["experimentalApi": true],
            ])
        send(["method": "initialized"])
    }
    let writes = DispatchQueue(label: "io.github.mxszin.turnleaf.input")
    func send(_ o: Obj) {
        let h = input.fileHandleForWriting
        writes.async {
            if var d = try? JSONSerialization.data(withJSONObject: o) {
                d.append(10)
                try? h.write(contentsOf: d)
            }
        }
    }
    func call(_ m: String, _ params: Obj = [:]) async throws -> Obj {
        guard process.isRunning else { throw Failure(tr("Restart Turnleaf", "Перезапустите Turnleaf")) }
        seq += 1
        return try await withCheckedThrowingContinuation { c in
            pending[seq] = c
            send(["method": m, "id": seq, "params": params])
        }
    }
    func receive(_ o: Obj) {
        let m = o.str("method")
        let p = o.obj("params")
        if m.isEmpty, let id = o["id"] as? Int, let c = pending.removeValue(forKey: id) {
            if o["error"] != nil {
                c.resume(throwing: Failure(o.obj("error").str("message")))
            } else {
                c.resume(returning: o.obj("result"))
            }
        } else if let id = o["id"] {
            var result: Obj = [:]
            switch m {
            case "item/commandExecution/requestApproval", "item/fileChange/requestApproval":
                let alert = NSAlert()
                alert.messageText = tr("Allow this Codex action?", "Разрешить действие Codex?")
                alert.informativeText = [p.str("cwd"), p.str("reason"), p.str("command"), p.str("grantRoot")]
                    .filter { !$0.isEmpty }.joined(separator: "\n")
                alert.addButton(withTitle: tr("Decline", "Отклонить"))
                alert.addButton(withTitle: tr("Allow once", "Разрешить один раз"))
                let known = !p.str("command").isEmpty || !p.str("grantRoot").isEmpty
                result["decision"] =
                    known && alert.runModal() == .alertSecondButtonReturn ? "accept" : "decline"
                if !known { event?("blocked", p) }
            case "item/permissions/requestApproval": result = ["permissions": Obj(), "scope": "turn"]
            case "item/tool/requestUserInput": result = askQuestions(p)
            default:
                send(["id": id, "error": ["code": -32601, "message": "Unsupported by Turnleaf"]])
                event?("blocked", p)
                return
            }
            send(["id": id, "result": result])
        } else {
            event?(m, p)
        }
    }
    func all() async throws -> [Chat] {
        var a = [Chat]()
        var seen = Set<String>()
        for old in [false, true] {
            var q: Obj = [
                "archived": old, "sortKey": "updated_at", "limit": 80, "modelProviders": [String](),
                "sourceKinds": ["vscode", "cli", "appServer", "exec", "unknown"],
            ]
            while true {
                let res = try await call("thread/list", q)
                for t in res.array("data") where seen.insert(t.str("id")).inserted { a.append(Chat(t, old)) }
                guard let cursor = res["nextCursor"] as? String else { break }
                q["cursor"] = cursor
            }
        }
        return a
    }
    func history(_ id: String, _ valid: () -> Bool = { true }) async throws -> [Msg] {
        var q: Obj = ["threadId": id, "limit": 6, "itemsView": "full", "sortDirection": "asc"]
        var a = [Msg]()
        while valid() {
            let r = try await call("thread/turns/list", q)
            a += parsePage(r)
            guard let cursor = r["nextCursor"] as? String else { break }
            q["cursor"] = cursor
        }
        return a
    }
}
