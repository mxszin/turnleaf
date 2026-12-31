import AppKit
import SwiftUI

struct WindowLimit {
    let title: String
    let left: Int?
    let reset: Date?
    init(_ raw: Obj, primary: Bool) {
        let minutes = raw["windowDurationMins"] as? Int ?? 0
        switch minutes {
        case 300: title = tr("5-hour limit", "Лимит на 5 часов")
        case 10080: title = tr("Weekly limit", "Лимит на неделю")
        case 0:
            title =
                primary
                ? tr("Primary limit", "Основной лимит") : tr("Secondary limit", "Дополнительный лимит")
        default:
            title =
                minutes % 60 == 0
                ? tr("\(minutes/60)-hour limit", "Лимит на \(minutes/60) ч")
                : tr("\(minutes)-minute limit", "Лимит на \(minutes) мин")
        }
        left = (raw["usedPercent"] as? NSNumber).map { min(100, max(0, 100 - $0.intValue)) }
        reset = (raw["resetsAt"] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue) }
    }
    var caption: String { left.map { tr("\($0)% left", "\($0)% осталось") } ?? "—" }
    var when: String {
        guard let reset else { return tr("Reset time unavailable", "Время сброса не указано") }
        let f = DateFormatter()
        f.locale = Locale.current
        f.dateFormat = "d MMMM, HH:mm"
        return tr("Resets · ", "Сброс · ") + f.string(from: reset)
    }
}
struct LimitLine: View {
    let data: WindowLimit
    @LegacyState var hovered = false
    @LegacyState var expanded = false
    var body: some View {
        Button {
            expanded.toggle()
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(data.title)
                    Spacer()
                    Text(data.caption).monospacedDigit()
                }
                if expanded { Text(data.when).foregroundStyle(.secondary).font(.caption) }
            }.padding(.horizontal, 9).padding(.vertical, 9).contentShape(Rectangle())
                .background(
                    hovered ? Color.primary.opacity(0.09) : .clear, in: RoundedRectangle(cornerRadius: 9))
        }.buttonStyle(.plain).onHover { hovered = $0 }.help(data.when)
    }
}
typealias LegacyState<T> = SwiftUI.State<T>
struct QuotaButton: View {
    @ObservedObject var s: Store
    var primary: WindowLimit { WindowLimit(s.quota.obj("primary"), primary: true) }
    var secondary: WindowLimit { WindowLimit(s.quota.obj("secondary"), primary: false) }
    var credits: String {
        let d = s.quota.obj("credits")
        if d["unlimited"] as? Bool == true { return tr("Unlimited", "Без лимита") }
        if let n = d["balance"] as? String, !n.isEmpty { return n }
        if d["hasCredits"] as? Bool == false { return "0" }
        return "—"
    }
    var body: some View {
        Button {
            s.showQuota.toggle()
        } label: {
            HStack(spacing: 6) {
                ZStack {
                    ForEach(0..<2, id: \.self) { i in
                        let limit = i == 0 ? primary : secondary
                        let size: CGFloat = i == 0 ? 21 : 14
                        Circle().stroke(Color.secondary.opacity(0.25), lineWidth: 2).frame(
                            width: size, height: size)
                        Circle().trim(from: 0, to: CGFloat(limit.left ?? 0) / 100).stroke(
                            (limit.left ?? 100) <= 10 ? Color.orange : (i == 0 ? sea : Color.secondary),
                            style: StrokeStyle(lineWidth: 2, lineCap: .round)
                        ).rotationEffect(.degrees(-90)).frame(width: size, height: size)
                    }
                }
                if let p = primary.left {
                    Text("\(p)%").monospacedDigit().font(.callout)
                } else {
                    Text(tr("Limits", "Лимиты")).font(.callout)
                }
            }.padding(.horizontal, 6).frame(height: 29).contentShape(Rectangle())
        }.buttonStyle(.plain).help(tr("Plan limits and credits", "Лимиты тарифа и кредиты"))
            .accessibilityLabel(tr("Plan limits and credits", "Лимиты тарифа и кредиты"))
            .popover(isPresented: $s.showQuota, arrowEdge: .bottom) {
                VStack(alignment: .leading, spacing: 0) {
                    HStack {
                        let plan = s.quota.str("planType")
                        Text(
                            plan.isEmpty
                                ? tr("Account limits", "Лимиты аккаунта")
                                : tr("Plan · ", "Тариф · ") + plan.capitalized
                        ).foregroundStyle(.secondary)
                        Spacer()
                        if s.quotaLoading {
                            ProgressView().controlSize(.small)
                        } else {
                            Button {
                                Task { await s.readQuota() }
                            } label: {
                                Image(systemName: "arrow.clockwise")
                            }.buttonStyle(.plain).help(tr("Refresh limits", "Обновить лимиты"))
                        }
                    }.padding(.horizontal, 9).padding(.vertical, 10)
                    Divider().padding(.horizontal, 8).padding(.bottom, 5)
                    if !s.quota.isEmpty {
                        LimitLine(data: primary)
                        LimitLine(data: secondary)
                        HStack {
                            Text(tr("Credits", "Кредиты"))
                            Spacer()
                            Text(credits).monospacedDigit()
                        }.padding(9)
                    }
                    if !s.quotaStatus.isEmpty {
                        Text(s.quotaStatus).font(.caption).foregroundStyle(.secondary).padding(9)
                    }
                    Divider().padding(.horizontal, 8).padding(.vertical, 5)
                    Link(destination: URL(string: "https://chatgpt.com/settings/usage")!) {
                        HStack {
                            Text(tr("Manage limits", "Управление лимитами"))
                            Spacer()
                            Image(systemName: "arrow.up.right").font(.caption)
                        }.padding(9).contentShape(Rectangle())
                    }.foregroundStyle(.primary)
                }.font(.system(size: 14)).padding(8).frame(width: 295)
                    .task { await s.readQuota() }
            }.task(id: s.ready) {
                guard s.ready else { return }
                while !Task.isCancelled {
                    if NSApp.isActive || s.quota.isEmpty { await s.readQuota() }
                    do { try await Task.sleep(nanoseconds: 300_000_000_000) } catch { return }
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) {
                _ in
                if s.ready && Date().timeIntervalSince(s.quotaDate) > 60 { Task { await s.readQuota() } }
            }
    }
}
