import Foundation
import SQLite3
import SwiftUI

struct Tokens: Equatable {
    var total: Int?
    var input: Int?
    var cached: Int?
    var output: Int?
    var reasoning: Int?
    var last: Int?
    var window: Int?
    var percent: Int? {
        guard let last, let window, window > 0 else { return nil }
        return Int((100 * Double(last) / Double(window)).rounded())
    }
    static func parse(_ info: Obj) -> Tokens {
        let t = info.obj("total").merging(info.obj("total_token_usage")) { $1 }
        let l = info.obj("last").merging(info.obj("last_token_usage")) { $1 }
        func n(_ d: Obj, _ a: String, _ b: String) -> Int? { (d[a] as? Int) ?? (d[b] as? Int) }
        return Tokens(
            total: n(t, "totalTokens", "total_tokens"), input: n(t, "inputTokens", "input_tokens"),
            cached: n(t, "cachedInputTokens", "cached_input_tokens"),
            output: n(t, "outputTokens", "output_tokens"),
            reasoning: n(t, "reasoningOutputTokens", "reasoning_output_tokens"),
            last: n(l, "totalTokens", "total_tokens"),
            window: n(info, "modelContextWindow", "model_context_window"))
    }
    static func history(_ id: String) -> Tokens {
        var db: OpaquePointer?
        var q: OpaquePointer?
        defer {
            sqlite3_finalize(q)
            sqlite3_close(db)
        }
        guard UUID(uuidString: id) != nil,
            sqlite3_open_v2(codexHome + "/state_5.sqlite", &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK,
            sqlite3_prepare_v2(db, "SELECT tokens_used,rollout_path FROM threads WHERE id=?", -1, &q, nil)
                == SQLITE_OK,
            sqlite3_bind_text(q, 1, id, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self)) == SQLITE_OK,
            sqlite3_step(q) == SQLITE_ROW
        else { return Tokens() }
        let count = Int(sqlite3_column_int64(q, 0))
        let fallback = Tokens(total: count > 0 ? count : nil)
        guard let ptr = sqlite3_column_text(q, 1) else { return fallback }
        let url = URL(fileURLWithPath: String(cString: ptr)).resolvingSymlinksInPath()
        guard url.path.hasPrefix(URL(fileURLWithPath: codexHome).resolvingSymlinksInPath().path + "/"),
            url.pathExtension == "jsonl",
            let h = try? FileHandle(forReadingFrom: url)
        else { return fallback }
        defer { try? h.close() }
        var end = (try? h.seekToEnd()) ?? 0
        let minOffset = end > 8_388_608 ? end - 8_388_608 : 0
        var carry = Data()
        while end > minOffset {
            let start = end > 131072 ? end - 131072 : 0
            guard (try? h.seek(toOffset: start)) != nil, var chunk = try? h.read(upToCount: Int(end - start))
            else { break }
            chunk.append(carry)
            let lines = chunk.split(separator: 10, omittingEmptySubsequences: false)
            for line in lines.dropFirst(start > 0 ? 1 : 0).reversed()
            where line.count < 65536 && line.range(of: Data("token_count".utf8)) != nil {
                guard let event = try? JSONSerialization.jsonObject(with: line) as? Obj,
                    event.str("type") == "event_msg"
                else { continue }
                let p = event.obj("payload")
                if p.str("type") == "token_count" {
                    let result = parse(p.obj("info"))
                    if let total = result.total {
                        if total < count { return fallback }
                        return result
                    }
                }
            }
            if let line = lines.first, line.count < 65536 { carry = Data(line) } else { carry = Data() }
            end = start
        }
        return fallback
    }
    static func short(_ v: Int) -> String {
        if v >= 1_000_000 { return String(format: "%.1fM", Double(v) / 1_000_000) }
        if v >= 1000 { return String(format: "%.1fk", Double(v) / 1000) }
        return String(v)
    }
}
struct UsageView: View {
    @ObservedObject var s: Store
    var u: Tokens { s.usage }
    func row(_ label: String, _ n: Int) -> some View {
        HStack {
            Text(label).foregroundStyle(.secondary)
            Spacer()
            Text(n.formatted(.number.locale(Locale.current))).monospacedDigit()
        }
    }
    var body: some View {
        Button {
            s.showUsage.toggle()
        } label: {
            HStack(spacing: 5) {
                ZStack {
                    Circle().stroke(.secondary.opacity(0.25), lineWidth: 2.5)
                    Circle().trim(from: 0, to: min(1, CGFloat(u.percent ?? 0) / 100)).stroke(
                        (u.percent ?? 0) > 85 ? Color.orange : sea,
                        style: StrokeStyle(lineWidth: 2.5, lineCap: .round)
                    ).rotationEffect(.degrees(-90))
                }.frame(width: 14, height: 14)
                Text(u.total.map(Tokens.short) ?? tr("Tokens", "Токены")).monospacedDigit()
                if let p = u.percent { Text("· \(p)%") }
            }.font(.caption).foregroundStyle(.secondary)
        }.buttonStyle(.plain).help(tr("Chat tokens and context", "Токены диалога и контекст")).popover(
            isPresented: $s.showUsage, arrowEdge: .bottom
        ) {
            VStack(alignment: .leading, spacing: 9) {
                Text(tr("Chat tokens", "Токены диалога")).font(.headline)
                if let n = u.total {
                    row(tr("Total", "Всего"), n)
                } else {
                    Text(tr("Usage unavailable", "Нет данных о расходе")).foregroundStyle(.secondary)
                }
                if let n = u.input { row(tr("Input", "Входящие"), n) }
                if let n = u.cached { row(tr("    cached", "    из кеша"), n) }
                if let n = u.output { row(tr("Output", "Исходящие"), n) }
                if let n = u.reasoning { row(tr("    reasoning", "    на рассуждение"), n) }
                if let p = u.percent, let n = u.last, let w = u.window {
                    Divider()
                    Text(tr("Context · \(p)%", "Контекст · \(p)%")).fontWeight(.medium)
                    ProgressView(value: min(1, Double(n) / Double(w))).tint(sea)
                    Text(
                        tr(
                            "\(n.formatted()) of \(w.formatted()) in the last request",
                            "\(n.formatted()) из \(w.formatted()) по последнему запросу")
                    ).font(.caption).foregroundStyle(.secondary)
                } else {
                    Text(
                        tr(
                            "Context data is unavailable for this chat.",
                            "Для этого чата пока нет данных об окне контекста.")
                    ).font(.caption).foregroundStyle(.secondary)
                }
            }.padding(16).frame(width: 314)
        }
    }
}
extension Store {
    func readQuota() async {
        guard ready, !quotaLoading else { return }
        quotaLoading = true
        defer { quotaLoading = false }
        let started = Date()
        do {
            let r = try await server.call("account/rateLimits/read")
            let codex = r.obj("rateLimitsByLimitId").obj("codex")
            let data = codex.isEmpty ? r.obj("rateLimits") : codex
            guard !data.isEmpty else { throw Failure(tr("No limits reported", "Лимиты не указаны")) }
            if quotaDate < started { updateQuota(data) }
        } catch {
            quotaStatus =
                quota.isEmpty
                ? tr("Could not load limits", "Не удалось получить лимиты")
                : tr(
                    "Refresh failed. Showing previous values.",
                    "Не удалось обновить. Показаны последние данные.")
        }
    }
    func updateQuota(_ snapshot: Obj) {
        guard ["", "codex"].contains(snapshot.str("limitId")) else { return }
        quota = snapshot
        quotaDate = Date()
        quotaStatus = ""
    }
    func readUsage() {
        let id = selected
        guard !id.isEmpty else {
            usage = Tokens()
            return
        }
        Task {
            let value = await Task.detached(priority: .utility) { Tokens.history(id) }.value
            if selected == id && (usage.total ?? -1) <= (value.total ?? -1)
                && (value.last != nil || usage.last == nil || usage.total != value.total)
            {
                usage = value
            }
        }
    }
}
