import Foundation

/// Workout definition (docs/PROTOCOL.md). Same defaults as the watch.
struct Workout: Codable, Identifiable, Hashable {
    var id = UUID()
    var name: String
    var sport: Int = 10
    var subSport: Int = 26
    var gps: Bool = false
    var warmup: Int = 0
    var cooldown: Int = 0
    var rounds: Int = 1
    var steps: [Step]
    var hrHigh: Int = 0
    var hrLow: Int = 0

    struct Step: Codable, Hashable, Identifiable {
        var id = UUID()
        var name: String
        var sec: Int
        var kind: String = "work"

        enum CodingKeys: String, CodingKey { case name, sec, kind }
    }

    enum CodingKeys: String, CodingKey {
        case name, sport, subSport, gps, warmup, cooldown, rounds, steps, hrHigh, hrLow
    }

    var approxMinutes: Int {
        var total = warmup + cooldown + rounds * steps.reduce(0) { $0 + $1.sec }
        if steps.count > 1, let last = steps.last, last.kind == "rest" { total -= last.sec }
        return (total + 59) / 60
    }

    /// Dictionary for Connect IQ messaging.
    var message: [String: Any] {
        [
            "name": name, "sport": sport, "subSport": subSport, "gps": gps,
            "warmup": warmup, "cooldown": cooldown, "rounds": rounds,
            "hrHigh": hrHigh, "hrLow": hrLow,
            "steps": steps.map { ["name": $0.name, "sec": $0.sec, "kind": $0.kind] },
        ]
    }

    static let sports: [(label: String, sport: Int, sub: Int)] = [
        ("Cardio", 10, 26), ("Strength", 10, 20), ("Run", 1, 0), ("Bike", 2, 0), ("Other", 0, 0),
    ]

    static let defaults: [Workout] = [
        Workout(name: "Tabata", warmup: 120, cooldown: 120, rounds: 8,
                steps: [Step(name: "Work", sec: 20, kind: "work"), Step(name: "Rest", sec: 10, kind: "rest")]),
        Workout(name: "4x4 intervals", warmup: 600, cooldown: 300, rounds: 4,
                steps: [Step(name: "Hard (85-95%)", sec: 240, kind: "work"), Step(name: "Easy", sec: 180, kind: "rest")]),
        Workout(name: "Strength 5x5", subSport: 20, rounds: 5,
                steps: [Step(name: "Set - tap when done", sec: 0, kind: "work"), Step(name: "Rest", sec: 120, kind: "rest")]),
        Workout(name: "EMOM 12", rounds: 12, steps: [Step(name: "Every minute", sec: 60, kind: "work")]),
        Workout(name: "Box breathing 5'", sport: 0, subSport: 0, rounds: 19,
                steps: ["Inhale", "Hold", "Exhale", "Hold"].map { Step(name: $0, sec: 4, kind: "breathe") }),
    ]
}

/// Quick action executed by the watch (docs/PROTOCOL.md).
struct QuickAction: Codable, Identifiable, Hashable {
    var id = UUID()
    var name: String
    var url: String
    var method: String = "POST"
    var token: String = ""
    /// JSON object text; "$hr"-style values are filled in on the watch.
    var body: String = "{}"

    enum CodingKeys: String, CodingKey { case name, url, method, token, body }

    var bodyObject: [String: Any] {
        (try? JSONSerialization.jsonObject(with: Data(body.utf8))) as? [String: Any] ?? [:]
    }

    var message: [String: Any] {
        ["name": name, "url": url, "method": method, "token": token, "body": bodyObject]
    }
}

/// Workout summary sent by the watch after saving.
struct WorkoutRecord: Codable, Identifiable {
    var id: Int { start }
    var name: String
    var start: Int
    var durationSec: Int
    var phasesDone: Int?
    var phasesTotal: Int?
    var avgHr: Int?
    var maxHr: Int?
    var avgRmssd: Int?
}

enum Metric {
    static let kinds = ["hr", "stress", "bb", "spo2", "temp"]

    static func title(_ k: String) -> String {
        ["hr": "Heart rate", "stress": "Stress", "bb": "Body Battery", "spo2": "Pulse Ox",
         "temp": "Skin temperature"][k] ?? k
    }

    static func unit(_ k: String) -> String { ["hr": "bpm", "spo2": "%", "temp": "°C"][k] ?? "" }
}
