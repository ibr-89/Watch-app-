import Foundation

enum Http {
    struct Result: CustomStringConvertible {
        let code: Int
        let body: String
        var ok: Bool { (200..<300).contains(code) }
        var description: String { code < 0 ? body : "HTTP \(code) \(body.prefix(120))" }
    }

    static func send(_ urlString: String, method: String = "POST", body: [String: Any]? = nil,
                     token: String? = nil) async -> Result {
        guard let url = URL(string: urlString) else { return Result(code: -1, body: "Invalid URL") }
        var req = URLRequest(url: url, timeoutInterval: 20)
        req.httpMethod = method
        if let token, !token.isEmpty { req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        if let body, method != "GET" {
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try? JSONSerialization.data(withJSONObject: body)
        }
        do {
            let (data, resp) = try await URLSession.shared.data(for: req)
            return Result(code: (resp as? HTTPURLResponse)?.statusCode ?? -1,
                          body: String(data: data, encoding: .utf8) ?? "")
        } catch {
            return Result(code: -1, body: error.localizedDescription)
        }
    }

    /// Same "$hr"-style substitution the watch performs (docs/PROTOCOL.md).
    static func fillTemplate(_ body: [String: Any], latest: [String: Double]) -> [String: Any] {
        body.mapValues { v -> Any in
            if let d = v as? [String: Any] { return fillTemplate(d, latest: latest) }
            if let s = v as? String, s.count > 1, s.hasPrefix("$") {
                let key = String(s.dropFirst())
                if key == "ts" { return Int(Date().timeIntervalSince1970) }
                return latest[key] ?? NSNull()
            }
            return v
        }
    }
}
