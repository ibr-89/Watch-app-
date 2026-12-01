import Charts
import SwiftUI

struct HealthView: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var bridge: GarminBridge
    @State private var days = 1

    private let colors: [String: Color] = [
        "hr": .red, "stress": .orange, "bb": .blue, "spo2": .teal, "temp": .purple,
    ]
    private let stats: [(String, String)] = [
        ("hr", "Heart rate"), ("restHr", "Resting HR"), ("bb", "Body Battery"), ("stress", "Stress"),
        ("spo2", "Pulse Ox"), ("resp", "Respiration"), ("steps", "Steps"), ("floors", "Floors"),
        ("activeMin", "Active min"), ("recoveryH", "Recovery h"),
    ]

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack {
                        Circle().fill(bridge.status == .ready ? .green : .orange).frame(width: 10, height: 10)
                        Text("\(bridge.deviceName ?? "No watch") · \(bridge.status.rawValue)")
                            .font(.subheadline)
                    }
                    HStack {
                        Button("Sync from watch") { bridge.requestSync() }.buttonStyle(.borderedProminent)
                        ShareLink(items: store.exportCSV()) { Label("Export CSV", systemImage: "square.and.arrow.up") }
                            .buttonStyle(.bordered)
                    }
                }

                Section(header: Text(latestHeader)) {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 90))], alignment: .leading, spacing: 12) {
                        ForEach(stats, id: \.0) { stat in
                            if let v = store.latest[stat.0] {
                                VStack(alignment: .leading) {
                                    Text(v == v.rounded() ? String(Int(v)) : String(format: "%.1f", v))
                                        .font(.title2.bold())
                                    Text(stat.1).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                    .padding(.vertical, 4)
                }

                Section {
                    Picker("Range", selection: $days) {
                        Text("24 h").tag(1); Text("7 days").tag(7); Text("30 days").tag(30)
                    }
                    .pickerStyle(.segmented)

                    ForEach(Metric.kinds, id: \.self) { kind in
                        let pts = store.points(kind, since: Int(Date().timeIntervalSince1970) - days * 86400)
                        if pts.count > 1 { chart(kind, pts) }
                    }
                }

                if !store.history.isEmpty {
                    Section("Recent workouts") {
                        ForEach(store.history.reversed().prefix(20)) { w in
                            VStack(alignment: .leading) {
                                Text(w.name).font(.headline)
                                Text("\(Date(timeIntervalSince1970: TimeInterval(w.start)).formatted(date: .abbreviated, time: .shortened)) · \(w.durationSec / 60):\(String(format: "%02d", w.durationSec % 60)) · HR \(w.avgHr.map(String.init) ?? "-")/\(w.maxHr.map(String.init) ?? "-") · HRV \(w.avgRmssd.map(String.init) ?? "-") ms")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }

                LogSection()
            }
            .navigationTitle("Venu Plus")
            .refreshable { bridge.requestSync() }
        }
    }

    private var latestHeader: String {
        guard let ts = store.latest["ts"] else { return "No data yet. Open Venu Plus on the watch and sync." }
        return "Latest · " + Date(timeIntervalSince1970: ts).formatted(date: .abbreviated, time: .shortened)
    }

    @ViewBuilder
    private func chart(_ kind: String, _ pts: [(date: Date, value: Double)]) -> some View {
        let values = pts.map(\.value)
        let avg = values.reduce(0, +) / Double(values.count)
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(Metric.title(kind)).font(.headline).foregroundStyle(colors[kind] ?? .green)
                Spacer()
                Text("min \(fmt(values.min()!)) · avg \(fmt(avg)) · max \(fmt(values.max()!)) \(Metric.unit(kind))")
                    .font(.caption2).foregroundStyle(.secondary)
            }
            Chart(pts.indices, id: \.self) { i in
                LineMark(x: .value("Time", pts[i].date), y: .value(kind, pts[i].value))
                    .foregroundStyle(colors[kind] ?? .green)
                    .interpolationMethod(.monotone)
            }
            .chartYScale(domain: (kind == "bb" || kind == "stress") ? 0...100 : (values.min()! - 2)...(values.max()! + 2))
            .frame(height: 140)
        }
        .padding(.vertical, 4)
    }

    private func fmt(_ v: Double) -> String {
        v > 50 || v == v.rounded() ? String(Int(v.rounded())) : String(format: "%.1f", v)
    }
}

struct LogSection: View {
    @EnvironmentObject var bridge: GarminBridge
    var body: some View {
        if !bridge.log.isEmpty {
            Section("Connection log") {
                ForEach(bridge.log.prefix(8), id: \.self) { Text($0).font(.caption.monospaced()) }
            }
        }
    }
}
