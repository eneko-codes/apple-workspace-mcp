import Foundation

public struct AllowList: Sendable, Equatable {

    public let bundleIdentifiers: [String]

    public init(bundleIdentifiers: [String]) {
        self.bundleIdentifiers = bundleIdentifiers
    }

    public static let standard = AllowList(bundleIdentifiers: Configuration.defaultApplications)

    public func canonical(_ requested: String) -> String? {
        bundleIdentifiers.first { Self.isSameIdentifier($0, requested) }
    }

    public static func isSameIdentifier(_ first: String, _ second: String) -> Bool {
        first.compare(second, options: [.caseInsensitive, .literal]) == .orderedSame
    }

    public static func isBundleIdentifier(_ text: String) -> Bool {
        guard !text.isEmpty, text.utf8.count <= Configuration.longestBundleIdentifier else { return false }
        let permitted = Set("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-.")
        guard text.allSatisfy({ permitted.contains($0) }) else { return false }
        let components = text.split(separator: ".", omittingEmptySubsequences: false)
        return components.count >= 2 && components.allSatisfy { !$0.isEmpty }
    }

    public static func parse(_ arguments: [String]) throws(ConfigurationError) -> AllowList {
        var entries: [String] = []
        var index = 0
        var given = false
        while index < arguments.count {
            let flag = arguments[index]
            guard flag == Configuration.applicationsOption else {
                throw .unknownOption(ToolStandard.echo(flag))
            }
            guard index + 1 < arguments.count else { throw .missingValue(flag) }
            let value = arguments[index + 1]
            index += 2
            if value.hasPrefix("${user_config.") { continue }
            given = true
            for part in value.split(separator: ",", omittingEmptySubsequences: false) {
                let entry = part.trimmingCharacters(in: .whitespacesAndNewlines)
                if entry.isEmpty { continue }
                guard isBundleIdentifier(entry) else { throw .notABundleIdentifier(ToolStandard.echo(entry)) }
                if !entries.contains(where: { isSameIdentifier($0, entry) }) { entries.append(entry) }
            }
        }
        guard given else { return standard }
        guard !entries.isEmpty else { throw .noApplications }
        guard entries.count <= Configuration.mostApplications else { throw .tooManyApplications(entries.count) }
        return AllowList(bundleIdentifiers: entries)
    }
}

public enum ConfigurationError: Error, Equatable, Sendable {
    case unknownOption(String)
    case missingValue(String)
    case notABundleIdentifier(String)
    case noApplications
    case tooManyApplications(Int)

    public var message: String {
        let fix = "Fix it in the client's settings for this server, then restart the server."
        switch self {
        case .unknownOption(let option):
            return "The server was started with the unknown option '\(option)'. It takes \(Configuration.applicationsOption). \(fix)"
        case .missingValue(let option):
            return "The server was started with \(option) and no value after it. \(fix)"
        case .notABundleIdentifier(let entry):
            return """
                The allow-list holds '\(entry)', which is not a bundle identifier: at least two \
                parts separated by periods, made of letters, digits and hyphens only, as in \
                com.apple.Music. \(fix)
                """
        case .noApplications:
            return "The allow-list is empty: no application may be opened or quit. \(fix)"
        case .tooManyApplications(let count):
            return "The allow-list holds \(count) applications and at most \(Configuration.mostApplications) are allowed. \(fix)"
        }
    }
}
