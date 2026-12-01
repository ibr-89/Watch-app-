import ConnectIQ
import Foundation

/// Wraps Garmin's ConnectIQ iOS SDK: device selection via Garmin Connect,
/// receiving messages from the Venu Plus watch app, and sending commands.
@MainActor
final class GarminBridge: NSObject, ObservableObject {

    /// Must match the id in watch/manifest.xml.
    static let appId = UUID(uuidString: "1cf5c75b-b48e-4a98-9021-438e113d44ac")!
    /// Connect IQ Store id. Only matters once the app is published; any UUID works for sideloading.
    static let storeId = UUID(uuidString: "1cf5c75b-b48e-4a98-9021-438e113d44ac")!
    static let urlScheme = "venuplus-ciq"

    enum Status: String {
        case noDevice = "Choose your watch in Garmin Connect"
        case disconnected = "Watch not connected"
        case appMissing = "Install Venu Plus on the watch"
        case ready = "Connected"
    }

    @Published private(set) var status: Status = .noDevice
    @Published private(set) var deviceName: String?
    @Published private(set) var log: [String] = []

    private let store: Store
    private var device: IQDevice?
    private var app: IQApp?
    private let ciq = ConnectIQ.sharedInstance()!

    init(store: Store) {
        self.store = store
        super.init()
        ciq.initialize(withUrlScheme: Self.urlScheme, uiOverrideDelegate: nil)
        restoreDevice()
    }

    // MARK: device selection

    /// Opens Garmin Connect so the user can pick which watch to share.
    func chooseDevice() {
        ciq.showConnectIQDeviceSelection()
    }

    /// Called from .onOpenURL when Garmin Connect returns the selection.
    func handle(url: URL) {
        guard url.scheme == Self.urlScheme,
              let devices = ciq.parseDeviceSelectionResponse(from: url) as? [IQDevice],
              !devices.isEmpty else { return }
        let chosen = devices.first { ($0.friendlyName ?? "").localizedCaseInsensitiveContains("venu") } ?? devices[0]
        if let data = try? NSKeyedArchiver.archivedData(withRootObject: chosen, requiringSecureCoding: true) {
            UserDefaults.standard.set(data, forKey: "device")
        }
        use(chosen)
    }

    private func restoreDevice() {
        guard let data = UserDefaults.standard.data(forKey: "device"),
              let d = try? NSKeyedUnarchiver.unarchivedObject(ofClass: IQDevice.self, from: data) else { return }
        use(d)
    }

    private func use(_ d: IQDevice) {
        ciq.unregister(forAllDeviceEvents: self)
        ciq.unregister(forAllAppMessages: self)
        device = d
        deviceName = d.friendlyName
        let a = IQApp(uuid: Self.appId, storeUuid: Self.storeId, device: d)
        app = a
        ciq.register(forDeviceEvents: d, delegate: self)
        ciq.register(forAppMessages: a, delegate: self)
        add("Using \(d.friendlyName ?? "watch")")
        updateStatus(ciq.getDeviceStatus(d))
    }

    private func updateStatus(_ s: IQDeviceStatus) {
        guard s == .connected, let app else {
            status = device == nil ? .noDevice : .disconnected
            return
        }
        ciq.getAppStatus(app) { [weak self] appStatus in
            Task { @MainActor in
                self?.status = (appStatus?.isInstalled ?? false) ? .ready : .appMissing
            }
        }
    }

    // MARK: commands

    func requestSync(hours: Int = 24) { send(["cmd": "requestSync", "hours": hours]) }
    func ping() { send(["cmd": "ping"]) }
    func push(workouts: [Workout]) { send(["cmd": "setWorkouts", "workouts": workouts.map(\.message)]) }
    func push(actions: [QuickAction]) { send(["cmd": "setActions", "actions": actions.map(\.message)]) }

    private func send(_ msg: [String: Any]) {
        guard let app else { add("No watch selected"); return }
        let cmd = msg["cmd"] as? String ?? ""
        ciq.sendMessage(msg, to: app, progress: { _, _ in }, completion: { [weak self] result in
            Task { @MainActor in
                self?.add(result == .success ? "Sent \(cmd)" : "Send failed (\(result.rawValue)). Is Venu Plus open on the watch?")
            }
        })
    }

    private func handleMessage(_ message: Any) {
        guard let dict = message as? [String: Any] else { return }
        let type = store.ingest(dict)
        switch type {
        case "health":
            add("Health data received")
            if store.autoForward, !store.webhookUrl.isEmpty {
                let url = store.webhookUrl, token = store.webhookToken
                Task {
                    let r = await Http.send(url, body: dict, token: token)
                    add(r.ok ? "Forwarded to webhook (HTTP \(r.code))" : "Webhook failed: \(r)")
                }
            }
        case "workout": add("Workout saved: \(dict["name"] as? String ?? "")")
        case "ack": add("Watch stored \(dict["count"] ?? 0) items (\(dict["cmd"] ?? ""))")
        case "pong": add("Watch replied to ping")
        default: add("Unknown message \(type)")
        }
    }

    private func add(_ line: String) {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        log.insert("\(f.string(from: Date()))  \(line)", at: 0)
        if log.count > 50 { log.removeLast() }
    }
}

extension GarminBridge: IQDeviceEventDelegate {
    nonisolated func deviceStatusChanged(_ device: IQDevice!, status: IQDeviceStatus) {
        Task { @MainActor in
            self.add("\(device.friendlyName ?? "Watch"): \(status == .connected ? "connected" : "not connected")")
            self.updateStatus(status)
        }
    }

    nonisolated func deviceCharacteristicsDiscovered(_ device: IQDevice!) {}
}

extension GarminBridge: IQAppMessageDelegate {
    nonisolated func receivedMessage(_ message: Any!, from app: IQApp!) {
        let msg: Any = message as Any
        Task { @MainActor in self.handleMessage(msg) }
    }
}
