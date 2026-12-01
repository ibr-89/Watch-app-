import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var bridge: GarminBridge
    @State private var result: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Button("Choose watch in Garmin Connect") { bridge.chooseDevice() }
                    Button("Ping watch") { bridge.ping() }
                } header: {
                    Text("Watch")
                } footer: {
                    Text("Background export from the watch (works without this app open), HR alerts and up to 3 simple quick actions are set in Garmin Connect → Devices → Venu 3 → Connect IQ apps → Venu Plus → Settings.")
                }

                Section {
                    TextField("Webhook URL", text: $store.webhookUrl)
                        .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                    SecureField("Bearer token (optional)", text: $store.webhookToken)
                    Toggle("Auto-forward", isOn: $store.autoForward)
                    Button("Send test") {
                        result = "Sending..."
                        Task {
                            let r = await Http.send(store.webhookUrl, body: ["type": "test", "now": store.latest],
                                                    token: store.webhookToken)
                            result = r.ok ? "OK (HTTP \(r.code))" : "Failed: \(r)"
                        }
                    }
                    if let result { Text(result).font(.caption) }
                } header: {
                    Text("Forward to your server")
                } footer: {
                    Text("Every health payload from the watch is POSTed as JSON (see docs/PROTOCOL.md). Use it with your own database, Google Sheets (Apps Script), n8n, Home Assistant, InfluxDB and so on.")
                }

                LogSection()
            }
            .navigationTitle("Settings")
        }
    }
}
