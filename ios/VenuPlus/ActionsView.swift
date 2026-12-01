import SwiftUI

struct ActionsView: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var bridge: GarminBridge
    @State private var editing: QuickAction?
    @State private var isNew = false

    private let templates: [(String, QuickAction)] = [
        ("Home Assistant script", QuickAction(
            name: "Good night", url: "https://YOUR-HA/api/services/script/turn_on",
            body: #"{"entity_id": "script.good_night"}"#)),
        ("Webhook + health", QuickAction(
            name: "Log my HR", url: "https://example.com/hook",
            body: #"{"hr": "$hr", "stress": "$stress", "bb": "$bb", "ts": "$ts"}"#)),
        ("Blank", QuickAction(name: "New action", url: "https://")),
    ]

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text("One-tap web requests from the watch: smart home, logging, automations. Body values like \"$hr\", \"$stress\", \"$bb\", \"$spo2\", \"$steps\", \"$rmssd\" and \"$ts\" are filled in live on the watch. URLs must be https.")
                        .font(.footnote).foregroundStyle(.secondary)
                    Button("Send to watch") { bridge.push(actions: store.actions) }
                }
                ForEach(store.actions) { a in
                    Button { isNew = false; editing = a } label: {
                        VStack(alignment: .leading) {
                            Text(a.name).font(.headline).foregroundStyle(.primary)
                            Text("\(a.method) \(a.url)").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                }
                .onDelete { store.actions.remove(atOffsets: $0) }
            }
            .navigationTitle("Quick actions")
            .toolbar {
                Menu {
                    ForEach(templates, id: \.0) { tpl in
                        Button(tpl.0) { isNew = true; var t = tpl.1; t.id = UUID(); editing = t }
                    }
                } label: { Image(systemName: "plus") }
            }
            .sheet(item: $editing) { a in
                ActionEditor(action: a) { saved in
                    if isNew { store.actions.append(saved) }
                    else if let i = store.actions.firstIndex(where: { $0.id == saved.id }) { store.actions[i] = saved }
                }
            }
        }
    }
}

struct ActionEditor: View {
    @State var action: QuickAction
    let onSave: (QuickAction) -> Void
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var message: String?

    private var bodyValid: Bool {
        (try? JSONSerialization.jsonObject(with: Data(action.body.utf8))) is [String: Any]
    }

    var body: some View {
        NavigationStack {
            Form {
                TextField("Name on watch", text: $action.name)
                TextField("URL (https)", text: $action.url)
                    .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                Picker("Method", selection: $action.method) {
                    ForEach(["POST", "GET", "PUT"], id: \.self) { Text($0) }
                }
                .pickerStyle(.segmented)
                SecureField("Bearer token (optional)", text: $action.token)
                Section("JSON body") {
                    TextEditor(text: $action.body)
                        .font(.body.monospaced()).frame(minHeight: 100)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                    if !bodyValid { Text("Body must be a JSON object").foregroundStyle(.red).font(.caption) }
                }
                Section {
                    Button("Test from phone") {
                        message = "Testing..."
                        let a = action
                        Task {
                            let r = await Http.send(a.url, method: a.method,
                                                    body: Http.fillTemplate(a.bodyObject, latest: store.latest),
                                                    token: a.token)
                            message = r.ok ? "Works: HTTP \(r.code)" : "Failed: \(r)"
                        }
                    }
                    if let message { Text(message).font(.caption) }
                }
            }
            .navigationTitle("Edit action")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { onSave(action); dismiss() }
                        .disabled(!action.url.hasPrefix("https://") || !bodyValid)
                }
            }
        }
    }
}
