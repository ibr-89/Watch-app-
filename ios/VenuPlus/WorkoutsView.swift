import SwiftUI

struct WorkoutsView: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var bridge: GarminBridge
    @State private var editing: Workout?
    @State private var isNew = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text("Build interval, strength and breathing workouts, then send them to the watch. Venu Plus must be open on the watch to receive them.")
                        .font(.footnote).foregroundStyle(.secondary)
                    Button("Send to watch") { bridge.push(workouts: store.workouts) }
                }
                ForEach(store.workouts) { w in
                    Button { isNew = false; editing = w } label: {
                        VStack(alignment: .leading) {
                            Text(w.name).font(.headline).foregroundStyle(.primary)
                            Text("\(w.rounds)× [" + w.steps.map { "\($0.name) \($0.sec == 0 ? "open" : "\($0.sec)s")" }
                                .joined(separator: " / ") + "] · ~\(w.approxMinutes) min")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                .onDelete { store.workouts.remove(atOffsets: $0) }
                .onMove { store.workouts.move(fromOffsets: $0, toOffset: $1) }
            }
            .navigationTitle("Workouts")
            .toolbar {
                EditButton()
                Button {
                    isNew = true
                    editing = Workout(name: "My workout", warmup: 300, cooldown: 180, rounds: 6, steps: [
                        .init(name: "Work", sec: 45, kind: "work"), .init(name: "Rest", sec: 15, kind: "rest"),
                    ])
                } label: { Image(systemName: "plus") }
            }
            .sheet(item: $editing) { w in
                WorkoutEditor(workout: w) { saved in
                    if isNew { store.workouts.append(saved) }
                    else if let i = store.workouts.firstIndex(where: { $0.id == saved.id }) { store.workouts[i] = saved }
                }
            }
        }
    }
}

struct WorkoutEditor: View {
    @State var workout: Workout
    let onSave: (Workout) -> Void
    @Environment(\.dismiss) private var dismiss

    private let kinds = ["work", "rest", "breathe", "warmup", "cooldown"]

    var body: some View {
        NavigationStack {
            Form {
                TextField("Name", text: $workout.name)
                Picker("Type", selection: Binding(
                    get: { Workout.sports.firstIndex { $0.sport == workout.sport && $0.sub == workout.subSport } ?? 0 },
                    set: { workout.sport = Workout.sports[$0].sport; workout.subSport = Workout.sports[$0].sub }
                )) {
                    ForEach(Workout.sports.indices, id: \.self) { Text(Workout.sports[$0].label).tag($0) }
                }
                Section("Structure") {
                    Stepper("Warm-up: \(workout.warmup / 60) min", value: $workout.warmup, in: 0...3600, step: 60)
                    Stepper("Rounds: \(workout.rounds)", value: $workout.rounds, in: 1...99)
                    Stepper("Cool-down: \(workout.cooldown / 60) min", value: $workout.cooldown, in: 0...3600, step: 60)
                }
                Section {
                    ForEach($workout.steps) { $step in
                        VStack(alignment: .leading) {
                            TextField("Step name", text: $step.name)
                            Stepper(step.sec == 0 ? "Until tap" : "\(step.sec) s", value: $step.sec, in: 0...3600, step: 5)
                            Picker("Kind", selection: $step.kind) {
                                ForEach(kinds, id: \.self) { Text($0).tag($0) }
                            }
                            .pickerStyle(.segmented)
                        }
                    }
                    .onDelete { workout.steps.remove(atOffsets: $0) }
                    Button("Add step") { workout.steps.append(.init(name: "Step", sec: 30, kind: "work")) }
                } header: {
                    Text("Steps (repeated each round)")
                } footer: {
                    Text("0 s = open-ended: the step lasts until you tap the watch, ideal for strength sets.")
                }
                Section("Alerts") {
                    Stepper("High HR: \(workout.hrHigh == 0 ? "off" : "\(workout.hrHigh)")", value: $workout.hrHigh, in: 0...230, step: 5)
                    Stepper("Low HR: \(workout.hrLow == 0 ? "off" : "\(workout.hrLow)")", value: $workout.hrLow, in: 0...230, step: 5)
                    Toggle("Record GPS", isOn: $workout.gps)
                }
            }
            .navigationTitle("Edit workout")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { onSave(workout); dismiss() }.disabled(workout.steps.isEmpty)
                }
            }
        }
    }
}
