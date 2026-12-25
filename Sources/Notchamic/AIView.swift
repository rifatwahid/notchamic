import AppKit
import SwiftUI

/// AI page: Claude Code and Codex usage read from local logs, plus app shortcuts.
struct AIView: View {
    @ObservedObject var store: AIUsageStore
    @ObservedObject var layout: HubLayout

    var body: some View {
        CardRow {
            ClaudeCard(store: store).card(.claude)
            if layout.shows(.codex, on: .ai) { CodexCard(store: store).card(.codex) }
            if layout.shows(.models, on: .ai) { ModelsCard(store: store).card(.models) }
            AIAppsCard().card(.apps)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private func compact(_ value: Int) -> String {
    switch value {
    case 1_000_000...: return String(format: "%.1fM", Double(value) / 1_000_000)
    case 10_000...: return String(format: "%.0fK", Double(value) / 1_000)
    case 1_000...: return String(format: "%.1fK", Double(value) / 1_000)
    default: return "\(value)"
    }
}

private func barColor(_ fraction: Double) -> Color {
    fraction > 0.9 ? .red : (fraction > 0.7 ? .orange : .brand)
}

private struct UsageBar: View {
    let fraction: Double
    var height: CGFloat = 6
    /// Fixed colour for bars that are not a share of a limit.
    var tint: Color?

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.14))
                Capsule().fill(tint ?? barColor(fraction)).frame(width: proxy.size.width * min(max(fraction, 0), 1))
            }
        }
        .frame(height: height)
    }
}

private struct WeekBars: View {
    let daily: [(day: Date, tokens: Int)]

    var body: some View {
        let peak = max(daily.map(\.tokens).max() ?? 1, 1)
        HStack(alignment: .bottom, spacing: 5) {
            ForEach(Array(daily.enumerated()), id: \.offset) { index, entry in
                VStack(spacing: 2) {
                    Capsule()
                        .fill(index == daily.count - 1 ? Color.brand : Color.white.opacity(0.3))
                        .frame(width: 12, height: max(3, 24 * CGFloat(entry.tokens) / CGFloat(peak)))
                    Text(entry.day.formatted(.dateTime.weekday(.narrow)))
                        .font(.system(size: 8))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .help("\(entry.day.formatted(.dateTime.weekday(.wide))): \(compact(entry.tokens)) tokens")
            }
        }
        .frame(height: 38)
    }
}

private struct ClaudeCard: View {
    @ObservedObject var store: AIUsageStore

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                caption("Claude Code")
                Spacer()
                if let usage = store.planUsage {
                    Text("checked \(usage.age())").font(.system(size: 9)).foregroundStyle(.secondary)
                        .help("From the Claude app. Open usage there to update it.")
                } else {
                    Menu {
                        ForEach(ClaudePlan.allCases) { plan in
                            Button {
                                store.plan = plan
                            } label: {
                                Text(plan.title + (plan == store.plan ? "  ✓" : ""))
                            }
                        }
                    } label: {
                        Text(store.plan.title).font(.system(size: 10))
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                    .help("Plan used to estimate the limit")
                }
            }

            if !store.hasClaudeLogs {
                empty("No Claude Code history found", "Notchamic reads ~/.claude on this Mac.")
            } else if let claude = store.claude {
                content(claude)
            } else {
                ProgressView().controlSize(.small).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .card()
    }

    @ViewBuilder
    private func content(_ claude: ClaudeSummary) -> some View {
        if let usage = store.planUsage {
            limits(usage)
        } else {
            estimate(claude)
        }
        HStack(spacing: 14) {
            if store.planUsage != nil { stat("5 hours", claude.blockTokens) }
            stat("Today", claude.today)
            stat("7 days", claude.week)
            Spacer()
        }
        WeekBars(daily: claude.daily)
    }

    /// The plan's own percentages. An old five-hour figure is dimmed: that window has moved on.
    private func limits(_ usage: PlanUsage) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            limit("5-hour limit", usage.fiveHour).opacity(usage.isFresh() ? 1 : 0.4)
            limit("Weekly limit", usage.weekly)
        }
    }

    @ViewBuilder
    private func limit(_ title: String, _ percent: Int?) -> some View {
        if let percent {
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text(title).font(.system(size: 10, weight: .semibold))
                    Spacer()
                    Text("\(percent)%").font(.system(size: 11, weight: .semibold)).monospacedDigit()
                }
                UsageBar(fraction: Double(percent) / 100, height: 5)
            }
        }
    }

    private func estimate(_ claude: ClaudeSummary) -> some View {
        let fraction = claude.limit > 0 ? Double(claude.blockTokens) / Double(claude.limit) : 0
        return VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(compact(claude.blockTokens)).font(.system(size: 22, weight: .bold, design: .rounded))
                Text("/ \(compact(claude.limit)) est.").font(.system(size: 11)).foregroundStyle(.secondary)
                Spacer()
                Text("\(Int(min(fraction, 9.99) * 100))%")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(barColor(fraction))
            }
            UsageBar(fraction: fraction)
            HStack(spacing: 3) {
                if let end = claude.blockEnd {
                    Text("5-hour window resets in")
                    Text(end, style: .relative)
                } else {
                    Text("No active 5-hour window")
                }
                Spacer()
                if claude.blockMessages > 0 { Text("\(claude.blockMessages) msgs") }
            }
            .font(.system(size: 10))
            .foregroundStyle(.secondary)
        }
    }

    private func stat(_ title: String, _ value: Int) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(compact(value)).font(.system(size: 13, weight: .semibold)).monospacedDigit()
            Text(title).font(.system(size: 9)).foregroundStyle(.secondary)
        }
    }

    private func empty(_ title: String, _ detail: String) -> some View {
        VStack(spacing: 4) {
            Text(title).font(.system(size: 12, weight: .semibold))
            Text(detail).font(.system(size: 10)).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct CodexCard: View {
    @ObservedObject var store: AIUsageStore

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            caption("Codex CLI")
            if !store.hasCodexLogs {
                Text("No Codex history found").font(.system(size: 11)).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let codex = store.codex {
                if codex.limits.isEmpty {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Limits").font(.system(size: 10, weight: .semibold))
                        Text("Codex has not logged limit data for this sign-in.")
                            .font(.system(size: 9))
                            .foregroundStyle(.secondary)
                    }
                } else {
                    ForEach(Array(codex.limits.enumerated()), id: \.offset) { _, limit in
                        VStack(alignment: .leading, spacing: 3) {
                            // On one line: with a line of its own, two limits make the page too tall.
                            HStack(spacing: 5) {
                                Text(limit.label).font(.system(size: 10, weight: .semibold))
                                if let reset = limit.resetsAt {
                                    HStack(spacing: 3) {
                                        Text("resets in")
                                        Text(reset, style: .relative)
                                    }
                                    .font(.system(size: 9))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                }
                                Spacer(minLength: 0)
                                Text("\(Int(limit.usedPercent))%").font(.system(size: 10)).foregroundStyle(.secondary)
                            }
                            UsageBar(fraction: limit.usedPercent / 100, height: 5)
                        }
                    }
                }
                HStack(spacing: 14) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(compact(codex.today)).font(.system(size: 13, weight: .semibold)).monospacedDigit()
                        Text("Today").font(.system(size: 9)).foregroundStyle(.secondary)
                    }
                    VStack(alignment: .leading, spacing: 0) {
                        Text(compact(codex.week)).font(.system(size: 13, weight: .semibold)).monospacedDigit()
                        Text("7 days").font(.system(size: 9)).foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                Spacer(minLength: 0)
                WeekBars(daily: codex.daily)
            } else {
                ProgressView().controlSize(.small).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .card()
    }
}

private struct ModelsCard: View {
    @ObservedObject var store: AIUsageStore

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            caption("Models · 7 days")
            if let models = store.claude?.models, !models.isEmpty {
                let peak = Double(max(models.first?.tokens ?? 1, 1))
                ForEach(Array(models.prefix(4)), id: \.name) { model in
                    VStack(alignment: .leading, spacing: 3) {
                        HStack {
                            Text(model.name.replacingOccurrences(of: "claude-", with: ""))
                                .font(.system(size: 10, weight: .semibold))
                                .lineLimit(1)
                            Spacer(minLength: 2)
                            Text(compact(model.tokens)).font(.system(size: 10)).foregroundStyle(.secondary).monospacedDigit()
                        }
                        UsageBar(fraction: Double(model.tokens) / peak, height: 4, tint: .brand)
                    }
                }
                Spacer(minLength: 0)
                Text("Input + output tokens. Cache is not counted.")
                    .font(.system(size: 8))
                    .foregroundStyle(Color.white.opacity(0.35))
            } else {
                Text("No model data yet.").font(.system(size: 11)).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .card()
    }
}

private struct AIAppsCard: View {
    private struct Entry: Identifiable {
        let name: String
        let appPath: String
        let fallback: String
        var id: String { name }
    }

    private let entries = [
        Entry(name: "Claude", appPath: "/Applications/Claude.app", fallback: "https://claude.ai/settings/usage"),
        Entry(name: "ChatGPT", appPath: "/Applications/ChatGPT.app", fallback: "https://chatgpt.com"),
        Entry(name: "Gemini", appPath: "/Applications/Gemini.app", fallback: "https://gemini.google.com/app"),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            caption("Open")
            ForEach(entries) { entry in
                Button { open(entry) } label: {
                    HStack(spacing: 8) {
                        icon(for: entry).frame(width: 22, height: 22)
                        Text(entry.name).font(.system(size: 11, weight: .medium))
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 7)
                    .padding(.vertical, 5)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white.opacity(0.08)))
                }
                .buttonStyle(.plain)
            }
            Button {
                if let url = URL(string: "https://claude.ai/settings/usage") { NSWorkspace.shared.open(url) }
            } label: {
                Label("Claude usage page", systemImage: "arrow.up.right.square").font(.system(size: 9))
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            Spacer(minLength: 0)
        }
        .card()
    }

    @ViewBuilder
    private func icon(for entry: Entry) -> some View {
        if FileManager.default.fileExists(atPath: entry.appPath) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: entry.appPath)).resizable().aspectRatio(contentMode: .fit)
        } else {
            Image(systemName: "globe").font(.system(size: 14))
        }
    }

    private func open(_ entry: Entry) {
        if FileManager.default.fileExists(atPath: entry.appPath) {
            NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: entry.appPath), configuration: NSWorkspace.OpenConfiguration())
        } else if let url = URL(string: entry.fallback) {
            NSWorkspace.shared.open(url)
        }
    }
}

/// Compact AI summary for the main dashboard: one line per service, tap for the details.
struct AISummaryCard: View {
    @ObservedObject var store: AIUsageStore
    let onOpen: () -> Void

    var body: some View {
        let rows = [store.hasClaudeData, store.hasCodexData, store.isGeminiRunning].filter { $0 }.count
        // Three rows only fit the card's height with tighter spacing.
        VStack(alignment: .leading, spacing: rows > 2 ? 6 : 9) {
            HStack {
                caption("AI usage")
                Spacer()
                Image(systemName: "chevron.right").font(.system(size: 9, weight: .semibold)).foregroundStyle(.secondary)
            }
            if store.hasClaudeData { claudeRow }
            if store.hasCodexData { codexRow }
            if store.isGeminiRunning { geminiRow }
            Spacer(minLength: 0)
            // Room is left when a service is not used, with two rows for either the week or the hint.
            let daily = store.claude?.daily ?? []
            let showsWeek = rows < 3 && daily.contains { $0.tokens > 0 }
            if showsWeek { WeekBars(daily: daily) }
            if store.hasClaudeData, store.planUsage?.isFresh() != true, rows != 2 || !showsWeek {
                Text(store.planUsage == nil ? "Claude limit is an estimate" : "Opening usage in Claude updates the %")
                    .font(.system(size: 8))
                    .foregroundStyle(Color.white.opacity(0.35))
            }
        }
        .card()
        .contentShape(Rectangle())
        .onTapGesture(perform: onOpen)
        .help("Open AI usage")
    }

    @ViewBuilder
    private var claudeRow: some View {
        if let usage = store.planUsage {
            let weekly = usage.weekly.map { "\($0)% weekly" }
            if usage.isFresh(), let percent = usage.fiveHour {
                row(
                    name: "Claude Code",
                    value: "\(percent)%",
                    fraction: Double(percent) / 100,
                    detail: ["5-hour limit", weekly, usage.age()].compactMap { $0 }.joined(separator: " · ")
                )
            } else {
                row(
                    name: "Claude Code",
                    value: store.claude.map { compact($0.blockTokens) } ?? "–",
                    fraction: nil,
                    detail: ["tokens in 5h", weekly.map { "\($0), \(usage.age())" }].compactMap { $0 }.joined(separator: " · ")
                )
            }
        } else if let claude = store.claude {
            let fraction = claude.limit > 0 ? Double(claude.blockTokens) / Double(claude.limit) : 0
            row(
                name: "Claude Code",
                value: "\(Int(min(fraction, 9.99) * 100))%",
                fraction: fraction,
                detail: claude.blockEnd == nil ? "No active window" : "\(compact(claude.blockTokens)) / \(compact(claude.limit)) · \(timeLeft(claude.blockEnd))"
            )
        } else if store.hasClaudeLogs {
            row(name: "Claude Code", value: "…", fraction: 0, detail: "Reading usage")
        } else {
            row(name: "Claude Code", value: "–", fraction: 0, detail: "No history found")
        }
    }

    @ViewBuilder
    private var codexRow: some View {
        if let codex = store.codex, store.hasCodexLogs {
            if let limit = codex.limits.first {
                row(
                    name: "Codex",
                    value: "\(Int(limit.usedPercent))%",
                    fraction: limit.usedPercent / 100,
                    detail: "\(limit.label)\(limit.resetsAt.map { " · " + timeLeft($0) } ?? "")"
                )
            } else {
                row(name: "Codex", value: compact(codex.today), fraction: nil, detail: "tokens today · no limit data")
            }
        } else {
            row(name: "Codex", value: "–", fraction: nil, detail: "No history found")
        }
    }

    private var geminiRow: some View {
        row(
            name: "Gemini",
            value: store.isGeminiRunning ? "Running" : "Not open",
            fraction: nil,
            detail: "App does not share usage"
        )
    }

    private func row(name: String, value: String, fraction: Double?, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(name).font(.system(size: 11, weight: .semibold))
                Spacer()
                Text(value)
                    .font(.system(size: 11, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(fraction.map(barColor) ?? Color.white)
            }
            if let fraction {
                UsageBar(fraction: fraction, height: 4)
            }
            Text(detail).font(.system(size: 9)).foregroundStyle(.secondary).lineLimit(1)
        }
    }

    /// "2h 14m" style, without a live-updating Text so the row stays compact.
    private func timeLeft(_ date: Date?) -> String {
        guard let date else { return "" }
        let minutes = max(0, Int(date.timeIntervalSinceNow / 60))
        return minutes >= 60 ? "\(minutes / 60)h \(minutes % 60)m" : "\(minutes)m"
    }
}
