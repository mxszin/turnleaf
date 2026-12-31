import Foundation

@main struct Check {
    @MainActor static func main() async throws {
        let direct = try CodexCLI.locate(
            environment: ["TURNLEAF_CODEX": "/tools with spaces/codex"],
            executable: { $0 == "/tools with spaces/codex" })
        precondition(direct.path == "/tools with spaces/codex")
        let standalone = try CodexCLI.locate(
            environment: ["PATH": "relative::/custom/bin"], executable: { _ in true })
        precondition(standalone.path == "/custom/bin/codex")
        let fallback = try CodexCLI.locate(
            environment: [:], executable: { $0 == CodexCLI.bundled + "/bin/codex" })
        precondition(fallback.search.contains(CodexCLI.bundled + "/codex-path"))
        do {
            _ = try CodexCLI.locate(environment: ["TURNLEAF_CODEX": "./codex"], executable: { _ in true })
            preconditionFailure("Accepted a relative override")
        } catch is Failure {}
        do {
            _ = try CodexCLI.locate(environment: [:], executable: { _ in false })
            preconditionFailure("Missing executable was accepted")
        } catch is Failure {}
        print("OK: override, standalone CLI, bundled CLI, missing CLI")
        let md = MarkdownReader.parse(
            """
            ## Проверка

            | Файл | Статус | Число |
            | :--- | :----: | ---: |
            | [Имя](src/a%20b.swift#L8C7) | **OK** | 15 |
            | `B` | | 4 |

            > Цитата

            1. Первый
            2. Второй

            ~~~swift
            let x = 1
            ~~~
            """, root: "/tmp")
        precondition(md.first?.header == 2)
        let table = md.first { !$0.table.isEmpty }!
        print(table.tsv)
        precondition(table.tsv == "Файл\tСтатус\tЧисло\nИмя\tOK\t15\nB\t\t4")
        precondition(
            md.contains { $0.quote } && md.contains { $0.marker == "2." } && md.last?.language == "swift")
        let link = table.table[1][0].runs.first!.link!
        let loc = CodeLocation(link.absoluteString, root: "/tmp")!
        precondition(loc.path == "/tmp/src/a b.swift" && loc.suffix == ":8:7")
        precondition(CodeLocation("file:///tmp/one%20file.swift:23", root: "/tmp")?.suffix == ":23")
        precondition(CodeLocation("https://example.com", root: "/tmp") == nil)
        precondition(
            CodeLocation.arguments(folder: "/tmp", file: loc) == ["/tmp", "--goto", "/tmp/src/a b.swift:8:7"])
        let marker =
            "\n# Files mentioned by the user:\n\n## x.png: /tmp/x.png\nImage attachment: true\n\n## y.png: /tmp/y.png\nImage attachment: true\n\n## My request:\n"
        let items: [Obj] = [
            ["type": "text", "text": marker + "Привет\n"], ["type": "localImage", "path": "/tmp/x.png"],
            ["type": "localImage", "path": "/tmp/y.png"],
        ]
        let samplePage: Obj = ["data": [["items": [["type": "userMessage", "id": "a", "content": items]]]]]
        let first = parsePage(samplePage)[0]
        precondition(first.text == "Привет" && first.localImages.count == 2 && first.paths.isEmpty)
        var plain = Msg(id: "p", user: true, text: "## My request:\nТекст")
        plain.normalizeUserText()
        precondition(plain.text == "## My request:\nТекст")
        print("OK: image metadata, multiple attachments, plain text")
        let store = Store()
        store.updateQuota([
            "limitId": "codex", "primary": ["windowDurationMins": 300, "usedPercent": 53],
            "secondary": ["windowDurationMins": 10080, "usedPercent": 12], "credits": ["balance": "0"],
        ])
        store.updateQuota(["limitId": "other"])
        let quota = QuotaButton(s: store)
        precondition(quota.primary.left == 47 && quota.secondary.left == 88 && quota.credits == "0")
        precondition(WindowLimit([:], primary: true).left == nil)
        let sample = Tokens.parse([
            "total": ["totalTokens": 9999], "last": ["totalTokens": 100], "modelContextWindow": 400,
        ])
        precondition(sample.total == 9999 && sample.percent == 25)
        print("OK: Markdown, file references, quota, context")

        store.loadModels(
            [
                [
                    "model": "a", "isDefault": true, "defaultReasoningEffort": "low",
                    "supportedReasoningEfforts": [["reasoningEffort": "low"]],
                ],
                [
                    "model": "b", "displayName": "Test B",
                    "supportedReasoningEfforts": [["reasoningEffort": "medium"]],
                ],
            ], ["model": "b", "model_reasoning_effort": "medium"])
        precondition(store.modelTitle == "Test B" && store.effort == "medium")
        store.pickModel("a")
        precondition(store.effort == "low")
        store.ready = true
        store.selected = "test-original"
        store.draft.text = "test draft"
        store.send()
        while store.busy { try await Task.sleep(nanoseconds: 5_000_000) }
        precondition(store.locked && store.draft.text == "test draft" && store.messages.isEmpty)
        store.send(branch: true)
        while store.turn.isEmpty && store.busy { try await Task.sleep(nanoseconds: 5_000_000) }
        precondition(
            store.selected == "test-branch" && store.turn == "test-turn" && store.draft.text.isEmpty
                && !store.locked)
        precondition(store.server.lastThread.str("sandbox") == "workspace-write")
        precondition(
            store.server.lastTurn.str("model") == "a" && store.server.lastTurn.str("effort") == "low")
        for (mode, kind, approval, reviewer) in [
            (AccessMode.read, "readOnly", "never", "user"),
            (.review, "workspaceWrite", "on-request", "auto_review"),
            (.full, "dangerFullAccess", "never", "user"), (.project, "workspaceWrite", "on-request", "user"),
        ] {
            store.busy = false
            store.access = mode
            store.draft.text = "test draft"
            store.send()
            while store.turn.isEmpty && store.busy { try await Task.sleep(nanoseconds: 5_000_000) }
            let sent = store.server.lastTurn
            precondition(
                sent.obj("sandboxPolicy").str("type") == kind && sent.str("approvalPolicy") == approval
                    && sent.str("approvalsReviewer") == reviewer)
        }
        store.busy = false
        store.access = .full
        store.newChat()
        precondition(store.access == .project)
        print("OK: model, effort, four permission modes, reset")
        print("OK: conflict, draft retention, fork, branch-only delivery")
    }
}
