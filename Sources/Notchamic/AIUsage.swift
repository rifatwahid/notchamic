import AppKit

// MARK: Claude Code

struct ClaudeRecord {
    let id: String
    let date: Date
    /// input + output tokens, which is what the community plan estimates are based on.
    let tokens: Int
    let model: String
}

/// Reads Claude Code's local session logs (~/.claude/projects/**/*.jsonl) incrementally:
/// each file is only parsed from the offset it was last read to.
final class ClaudeLogScanner: @unchecked Sendable {
    private var offsets: [String: UInt64] = [:]
    private var records: [String: ClaudeRecord] = [:]
    private let lock = NSLock()
    private let formatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    var roots: [URL] {
        let home = FileManager.default.homeDirectoryForCurrentUser
        return [home.appendingPathComponent(".claude/projects"), home.appendingPathComponent(".config/claude/projects")]
            .filter { FileManager.default.fileExists(atPath: $0.path) }
    }

    func refresh(days: Int) -> [ClaudeRecord] {
        lock.lock()
        defer { lock.unlock() }
        let cutoff = Date().addingTimeInterval(-Double(days) * 86_400)

        for root in roots {
            for file in LogFiles.changed(in: root, since: cutoff) { parse(file.url, size: file.size) }
        }
        records = records.filter { $0.value.date >= cutoff }
        return Array(records.values)
    }

    private func parse(_ url: URL, size: UInt64) {
        var offset = offsets[url.path] ?? 0
        if size < offset { offset = 0 }
        guard size > offset else { return }

        let usageMarker = Data("\"output_tokens\"".utf8)
        offsets[url.path] = LogLines.read(url, from: offset) { line in
            guard line.range(of: usageMarker) != nil,
                  let object = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
                  (object["type"] as? String) == "assistant",
                  let message = object["message"] as? [String: Any],
                  let usage = message["usage"] as? [String: Any],
                  let stamp = object["timestamp"] as? String,
                  let date = formatter.date(from: stamp) else { return }

            let model = message["model"] as? String ?? "unknown"
            guard model != "<synthetic>" else { return }

            let tokens = Int(logged: usage["input_tokens"]) + Int(logged: usage["output_tokens"])
            let id = (message["id"] as? String).map { $0 + (object["requestId"] as? String ?? "") } ?? (object["uuid"] as? String ?? UUID().uuidString)

            // A message is logged once per content block; keep the most complete copy.
            if let existing = records[id], existing.tokens >= tokens { return }
            records[id] = ClaudeRecord(id: id, date: date, tokens: tokens, model: model)
        }
    }
}

enum ClaudePlan: String, CaseIterable, Identifiable {
    case auto, pro, max5, max20

    var id: String { rawValue }

    var title: String {
        switch self {
        case .auto: return "Auto (your peak)"
        case .pro: return "Pro"
        case .max5: return "Max 5x"
        case .max20: return "Max 20x"
        }
    }

    /// Community estimates of tokens (input + output) per five-hour window.
    var presetLimit: Int? {
        switch self {
        case .auto: return nil
        case .pro: return 19_000
        case .max5: return 88_000
        case .max20: return 220_000
        }
    }
}

struct ClaudeSummary {
    var blockTokens = 0
    var blockMessages = 0
    var blockEnd: Date?
    var limit = 0
    var today = 0
    var week = 0
    var daily: [(day: Date, tokens: Int)] = []
    var models: [(name: String, tokens: Int)] = []
}

enum ClaudeAggregator {
    static let blockLength: TimeInterval = 5 * 3_600

    static func summarize(_ records: [ClaudeRecord], plan: ClaudePlan, now: Date = Date()) -> ClaudeSummary {
        let sorted = records.sorted { $0.date < $1.date }
        var summary = ClaudeSummary()

        // Five-hour blocks: a block starts at the hour of its first message.
        var blocks: [(start: Date, end: Date, tokens: Int, messages: Int)] = []
        let calendar = Calendar.current
        for record in sorted {
            if let last = blocks.last, record.date < last.end {
                blocks[blocks.count - 1].tokens += record.tokens
                blocks[blocks.count - 1].messages += 1
            } else {
                let start = calendar.dateInterval(of: .hour, for: record.date)?.start ?? record.date
                blocks.append((start, start.addingTimeInterval(blockLength), record.tokens, 1))
            }
        }

        if let current = blocks.last, current.end > now {
            summary.blockTokens = current.tokens
            summary.blockMessages = current.messages
            summary.blockEnd = current.end
        }

        let peak = blocks.map(\.tokens).max() ?? 0
        if let preset = plan.presetLimit {
            summary.limit = preset
        } else {
            summary.limit = max(peak, summary.blockTokens, 1)
        }

        let week = UsageWeek.totals(of: sorted.map { ($0.date, $0.tokens) }, now: now)
        summary.daily = week
        summary.today = week.last?.tokens ?? 0
        summary.week = week.reduce(0) { $0 + $1.tokens }

        var perModel: [String: Int] = [:]
        for record in sorted where record.date >= (week.first?.day ?? now) { perModel[record.model, default: 0] += record.tokens }
        summary.models = perModel.map { (name: $0.key, tokens: $0.value) }.sorted { $0.tokens > $1.tokens }
        return summary
    }
}

// MARK: Codex CLI

struct CodexLimit {
    let label: String
    let usedPercent: Double
    let resetsAt: Date?
}

struct CodexSummary {
    var today = 0
    var week = 0
    var daily: [(day: Date, tokens: Int)] = []
    var limits: [CodexLimit] = []
}

final class CodexLogScanner: @unchecked Sendable {
    private var offsets: [String: UInt64] = [:]
    /// By file, so that one that was started over is not counted twice.
    private var events: [String: [(date: Date, tokens: Int)]] = [:]
    private var limits: (date: Date, value: [CodexLimit])?
    private let lock = NSLock()
    private let formatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    var root: URL { FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex/sessions") }
    var exists: Bool { FileManager.default.fileExists(atPath: root.path) }

    func summarize(days: Int, now: Date = Date()) -> CodexSummary {
        lock.lock()
        defer { lock.unlock() }
        let cutoff = now.addingTimeInterval(-Double(days) * 86_400)
        for file in LogFiles.changed(in: root, since: cutoff) { parse(file.url, size: file.size) }
        events = events.mapValues { $0.filter { $0.date >= cutoff } }

        var summary = CodexSummary()
        summary.daily = UsageWeek.totals(of: events.values.flatMap { $0 }, now: now)
        summary.today = summary.daily.last?.tokens ?? 0
        summary.week = summary.daily.reduce(0) { $0 + $1.tokens }
        // Limits only count while their window can still be running.
        summary.limits = (limits?.value ?? []).filter { ($0.resetsAt ?? now) > now }
        return summary
    }

    private func parse(_ url: URL, size: UInt64) {
        var offset = offsets[url.path] ?? 0
        if size < offset {
            offset = 0
            events[url.path] = nil
        }
        guard size > offset else { return }

        let marker = Data("token_count".utf8)
        offsets[url.path] = LogLines.read(url, from: offset) { line in
            guard line.range(of: marker) != nil,
                  let object = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
                  let payload = object["payload"] as? [String: Any],
                  (payload["type"] as? String) == "token_count",
                  let stamp = object["timestamp"] as? String,
                  let date = formatter.date(from: stamp) else { return }

            if let info = payload["info"] as? [String: Any],
               let last = info["last_token_usage"] as? [String: Any] {
                events[url.path, default: []].append((date, Int(logged: last["total_tokens"])))
            }
            if let rate = payload["rate_limits"] as? [String: Any], (limits?.date ?? .distantPast) <= date {
                let parsed = ["primary", "secondary"].compactMap { key -> CodexLimit? in
                    guard let window = rate[key] as? [String: Any],
                          let used = (window["used_percent"] as? Double) ?? (window["used_percent"] as? Int).map(Double.init) else { return nil }
                    let minutes = window["window_minutes"] as? Int ?? 0
                    var resets: Date?
                    if let seconds = window["resets_in_seconds"] as? Int {
                        resets = date.addingTimeInterval(Double(seconds))
                    } else if let epoch = window["resets_at"] as? Double {
                        resets = Date(timeIntervalSince1970: epoch)
                    }
                    if let time = resets?.timeIntervalSince(date), !(0...40 * 86_400).contains(time) { resets = nil }
                    let label = minutes >= 10_000 ? "Weekly" : (minutes >= 1_000 ? "Daily" : (minutes > 0 ? "\(minutes / 60)h window" : key.capitalized))
                    return CodexLimit(label: label, usedPercent: used.asPercent, resetsAt: resets)
                }
                if !parsed.isEmpty { limits = (date, parsed) }
            }
        }
    }
}

// MARK: Store

@MainActor
final class AIUsageStore: ObservableObject {
    @Published var plan: ClaudePlan {
        didSet {
            UserDefaults.standard.set(plan.rawValue, forKey: "claudePlan")
            if claude != nil { recompute() }
        }
    }
    @Published private(set) var claude: ClaudeSummary?
    @Published private(set) var codex: CodexSummary?
    /// Real percentages from the Claude desktop app; without it only an estimate is possible.
    @Published private(set) var planUsage: PlanUsage?
    @Published private(set) var isLoading = false
    @Published private(set) var hasClaudeLogs = true
    @Published private(set) var hasCodexLogs = true
    /// The Gemini app keeps no usage figures on disk, so only its state can be shown.
    @Published private(set) var isGeminiRunning = false

    nonisolated static let geminiBundleID = "com.google.GeminiMacOS"

    var hasClaudeData: Bool { planUsage != nil || (hasClaudeLogs && claude.map { $0.week > 0 } ?? true) }
    var hasCodexData: Bool { hasCodexLogs && codex.map { $0.week > 0 || !$0.limits.isEmpty } ?? false }
    /// The dashboard's card has at least one line.
    var hasSummary: Bool { hasClaudeData || hasCodexData || isGeminiRunning }

    private let claudeScanner = ClaudeLogScanner()
    private let codexScanner = CodexLogScanner()
    private var records: [ClaudeRecord] = []
    private var timer: Timer?

    init() {
        plan = ClaudePlan(rawValue: UserDefaults.standard.string(forKey: "claudePlan") ?? "") ?? .auto
        hasClaudeLogs = !claudeScanner.roots.isEmpty
        hasCodexLogs = codexScanner.exists
    }

    func setActive(_ active: Bool) {
        timer?.invalidate()
        timer = nil
        guard active else { return }
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 20, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
    }

    func refresh() {
        isGeminiRunning = !NSRunningApplication.runningApplications(withBundleIdentifier: Self.geminiBundleID).isEmpty
        planUsage = PlanUsage.read()
        guard !isLoading else { return }
        isLoading = true
        let claudeScanner = self.claudeScanner, codexScanner = self.codexScanner
        Task { [weak self] in
            let records = await Task.detached(priority: .utility) { claudeScanner.refresh(days: 14) }.value
            let codex = await Task.detached(priority: .utility) { codexScanner.summarize(days: 14) }.value
            guard let self else { return }
            self.records = records
            self.codex = codex
            self.hasClaudeLogs = !claudeScanner.roots.isEmpty
            self.hasCodexLogs = codexScanner.exists
            self.recompute()
            self.isLoading = false
        }
    }

    private func recompute() {
        // Also without records: an empty summary means "nothing", none at all means "still reading".
        claude = ClaudeAggregator.summarize(records, plan: plan)
    }
}
