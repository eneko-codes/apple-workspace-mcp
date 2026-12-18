import Foundation

enum Format {

    static func json(_ value: Value) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        guard let data = try? encoder.encode(value), let text = String(data: data, encoding: .utf8)
        else { return "null" }
        return text
    }

    static func date(_ date: Date?) -> Value {
        guard let date else { return .null }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        formatter.timeZone = .current
        return .string(formatter.string(from: date))
    }

    static func text(_ text: String?) -> Value { text.map(Value.string) ?? .null }

    static func seconds(_ duration: Duration) -> Value {
        let parts = duration.components
        return .double(Double(parts.seconds) + Double(parts.attoseconds) / 1e18)
    }

    static func value(_ state: ApplicationState) -> Value {
        [
            "localizedName": text(state.localizedName),
            "bundleIdentifier": .string(state.bundleIdentifier),
            "bundleURL": text(state.bundleURL),
            "isRunning": true,
            "processIdentifier": .int(Int(state.processIdentifier)),
            "launchDate": date(state.launchDate),
            "isActive": .bool(state.isActive),
            "isHidden": .bool(state.isHidden),
            "isFinishedLaunching": .bool(state.isFinishedLaunching),
            "activationPolicy": .string(state.activationPolicy),
        ]
    }

    static func notRunning(bundleIdentifier: String, localizedName: String?, bundleURL: String?) -> Value {
        [
            "localizedName": text(localizedName),
            "bundleIdentifier": .string(bundleIdentifier),
            "bundleURL": text(bundleURL),
            "isRunning": false,
            "processIdentifier": .null,
            "launchDate": .null,
            "isActive": .null,
            "isHidden": .null,
            "isFinishedLaunching": .null,
            "activationPolicy": .null,
        ]
    }
}
