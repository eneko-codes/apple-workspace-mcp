import Foundation

public struct Application: Sendable, Equatable {
    public var name: String
    public var identifier: String

    public init(name: String, identifier: String) {
        self.name = name
        self.identifier = identifier
    }

    public var label: String { name == identifier ? identifier : "\(name) (\(identifier))" }
    var object: TouchedObject { TouchedObject(name: name, identifier: identifier) }
}

public enum ToolError: Error, Equatable {
    case configuration(ConfigurationError)
    case missingArgument(String)
    case badArgument(name: String, reason: String)
    case unknownTool(String)
    case unknownArgument(name: String, tool: String, taken: [String])
    case notAllowed(requested: String, allowed: [String])
    case notInstalled(Application)
    case protectedHost(Application)
    case confirmationRequired(application: Application, tool: String, effect: String)
    case nameMismatch(application: Application, expected: String, present: String)
    case notRunning(Application)
    case severalInstances(application: Application, count: Int)
    case launchFailed(application: Application, reason: String)
    case timedOut(seconds: Int, changes: Bool)
    case unexpected

    public var objects: [TouchedObject] {
        switch self {
        case .notAllowed(let requested, _):
            return [TouchedObject(name: ToolStandard.echo(requested), identifier: ToolStandard.echo(requested))]
        case .notInstalled(let application), .protectedHost(let application), .notRunning(let application),
            .confirmationRequired(let application, _, _), .nameMismatch(let application, _, _),
            .severalInstances(let application, _), .launchFailed(let application, _):
            return [application.object]
        default:
            return []
        }
    }

    public var message: String {
        switch self {
        case .configuration(let error):
            return error.message

        case .missingArgument(let name):
            return "Missing required argument '\(name)'."

        case .badArgument(let name, let reason):
            return "Argument '\(name)' is not valid: \(reason)"

        case .unknownTool(let name):
            return "'\(ToolStandard.echo(name))' is not a tool of this server."

        case .unknownArgument(let name, let tool, let taken):
            let list = taken.isEmpty ? "It takes no arguments." : "It takes: \(taken.joined(separator: ", "))."
            return "'\(ToolStandard.echo(name))' is not an argument of \(tool). \(list)"

        case .notAllowed(let requested, let allowed):
            let shown = allowed.prefix(Self.listedIdentifiers).joined(separator: ", ")
            let more = allowed.count > Self.listedIdentifiers ? " and \(allowed.count - Self.listedIdentifiers) more" : ""
            return """
                '\(ToolStandard.echo(requested))' is not on this server's allow-list, so nothing was done. \
                Allowed: \(shown)\(more). workspace_status lists them all; the owner changes the list in the \
                client's settings for this server.
                """

        case .notInstalled(let application):
            return """
                \(application.identifier) is on the allow-list but no installed application has that bundle \
                identifier, so nothing was opened. workspace_status says which allowed applications are installed.
                """

        case .protectedHost(let application):
            return """
                \(application.label) is the application that hosts this server, or one that started it. Quitting \
                it would end the conversation and this server, so it is never quit, whatever the allow-list says. \
                Nothing was done.
                """

        case .confirmationRequired(let application, let tool, let effect):
            return "\(tool) \(effect) Pass confirm=true to do it; nothing was done to \(application.label)."

        case .nameMismatch(let application, let expected, let present):
            return """
                \(application.identifier) is named '\(ToolStandard.echo(present))' now, not \
                '\(ToolStandard.echo(expected))', so nothing was done. Pass expected_name='\(ToolStandard.echo(present))' \
                if that is the application meant.
                """

        case .notRunning(let application):
            return "\(application.label) is not running, so nothing was done. workspace_open_application launches it."

        case .severalInstances(let application, let count):
            return """
                \(count) instances of \(application.label) are running. An application is addressed by \
                bundleIdentifier alone and only one application can be frontmost, so nothing was done.
                """

        case .launchFailed(let application, let reason):
            return "Opening \(application.label) failed: \(reason)"

        case .timedOut(let seconds, let changes):
            let tail =
                changes
                ? """
                The change may still have happened: read the application with workspace_list_applications \
                before repeating it.
                """
                : "Nothing was changed."
            return "The call did not finish within \(seconds) seconds and was abandoned. \(tail)"

        case .unexpected:
            return "The call failed for a reason this server cannot name. Read the application with workspace_list_applications before repeating a change."
        }
    }

    static let listedIdentifiers = 10
}
