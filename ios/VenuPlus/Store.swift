import Foundation

/// Local data: health series from the watch, workout history, and the workout /
/// action definitions edited on the phone. Persisted as JSON in Documents.
@MainActor
final class Store: ObservableObject {

    @Published private(set) var series: [String: [Int: Double]] = [:]
    @Published private(set) var latest: [String: Double] = [:]
    @Published private(set) var history: [WorkoutRecord] = []
    @Published var workouts: [Workout] = [] { didSet { save(workouts, "workouts.json") } }
    @Published var actions: [QuickAction] = [] { didSet { save(actions, "actions.json") } }

    @Published var webhookUrl: String { didSet { defaults.set(webhookUrl, forKey: "webhookUrl") } }
    @Published var webhookToken: String { didSet { defaults.set(webhookToken, forKey: "webhookToken") } }
    @Published var autoForward: Bool { didSet { defaults.set(autoForward, forKey: "autoForward") } }

    private let defaults = UserDefaults.standard
    private let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    static let retentionDays = 90

    init() {
        webhookUrl = UserDefaults.standard.string(forKey: "webhookUrl") ?? ""
        webhookToken = UserDefaults.standard.string(forKey: "webhookToken") ?? ""
        autoForward = UserDefaults.standard.bool(forKey: "autoForward")
        series = load("series.json") ?? [:]
        latest = load("latest.json") ?? [:]
        history = load("history.json") ?? []
        workouts = load("workouts.json") ?? Workout.defaults
        actions = load("actions.json") ?? []
    }

    // MARK: ingest

    /// Handle a decoded watch message. Returns its "type".
    @discardableResult
    func ingest(_ msg: [String: Any]) -> String {
        let type = msg["type"] as? String ?? ""
        switch type {
        case "health":
            if let now = msg["now"] as? [String: Any] {
                latest = now.compactMapValues { ($0 as? NSNumber)?.doubleValue }
            }
            var s = series
            for (kind, raw) in msg["series"] as? [String: Any] ?? [:] {
                guard let o = raw as? [String: Any],
                      let t = o["t"] as? [NSNumber], let v = o["v"] as? [NSNumber] else { continue }
                var map = s[kind] ?? [:]
                for (ti, vi) in zip(t, v) { map[ti.intValue] = vi.doubleValue } // dedupe by timestamp
                s[kind] = map
            }
            let cutoff = Int(Date().timeIntervalSince1970) - Self.retentionDays * 86400
            series = s.mapValues { $0.filter { $0.key >= cutoff } }
            save(series, "series.json")
            save(latest, "latest.json")
        case "workout":
            if let data = try? JSONSerialization.data(withJSONObject: msg),
               let rec = try? JSONDecoder().decode(WorkoutRecord.self, from: data) {
                history.append(rec)
                save(history, "history.json")
            }
        default:
            break
        }
        return type
    }

    // MARK: queries

    func points(_ kind: String, since: Int) -> [(date: Date, value: Double)] {
        (series[kind] ?? [:]).filter { $0.key >= since }.sorted { $0.key < $1.key }
            .map { (Date(timeIntervalSince1970: TimeInterval($0.key)), $0.value) }
    }

    // MARK: CSV

    func exportCSV() -> [URL] {
        let iso = ISO8601DateFormatter()
        iso.timeZone = .current
        var health = "epoch,local_time,metric,value\n"
        for kind in series.keys.sorted() {
            for (t, v) in (series[kind] ?? [:]).sorted(by: { $0.key < $1.key }) {
                health += "\(t),\(iso.string(from: Date(timeIntervalSince1970: TimeInterval(t)))),\(kind),\(v)\n"
            }
        }
        var w = "start_epoch,local_time,name,duration_sec,phases_done,phases_total,avg_hr,max_hr,avg_rmssd_ms\n"
        func s(_ v: Int?) -> String { v.map(String.init) ?? "" }
        for r in history {
            let name = r.name.replacingOccurrences(of: "\"", with: "'")
            w += "\(r.start),\(iso.string(from: Date(timeIntervalSince1970: TimeInterval(r.start)))),\"\(name)\","
            w += "\(r.durationSec),\(s(r.phasesDone)),\(s(r.phasesTotal)),\(s(r.avgHr)),\(s(r.maxHr)),\(s(r.avgRmssd))\n"
        }
        let tmp = FileManager.default.temporaryDirectory
        let a = tmp.appendingPathComponent("venu_health.csv")
        let b = tmp.appendingPathComponent("venu_workouts.csv")
        try? health.write(to: a, atomically: true, encoding: .utf8)
        try? w.write(to: b, atomically: true, encoding: .utf8)
        return [a, b]
    }

    // MARK: persistence

    private func load<T: Decodable>(_ name: String) -> T? {
        guard let data = try? Data(contentsOf: dir.appendingPathComponent(name)) else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }

    private func save<T: Encodable>(_ value: T, _ name: String) {
        guard let data = try? JSONEncoder().encode(value) else { return }
        try? data.write(to: dir.appendingPathComponent(name), options: .atomic)
    }
}
