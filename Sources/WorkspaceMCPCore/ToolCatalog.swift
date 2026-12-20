import Foundation

public enum ToolCatalog {

    public static let statusName = "workspace_status"
    public static let listName = "workspace_list_applications"
    public static let openName = "workspace_open_application"
    public static let activateName = "workspace_activate_application"
    public static let hideName = "workspace_hide_application"
    public static let unhideName = "workspace_unhide_application"
    public static let terminateName = "workspace_terminate_application"
    public static let forceTerminateName = "workspace_force_terminate_application"

    public static func all() -> [Tool] {
        [status, list, open, activate, hide, unhide, terminate, forceTerminate]
    }

    private static func object(properties: [String: Value], required: [String] = []) -> Value {
        var schema: [String: Value] = [
            "type": .string("object"),
            "properties": .object(properties),
            "additionalProperties": .bool(false),
        ]
        if !required.isEmpty {
            schema["required"] = .array(required.map { .string($0) })
        }
        return .object(schema)
    }

    private static func integer(_ description: String, range: ClosedRange<Int>, default def: Int) -> Value {
        .object([
            "type": .string("integer"), "description": .string(description),
            "minimum": .int(range.lowerBound), "maximum": .int(range.upperBound),
            "default": .int(def),
        ])
    }

    private static func boolean(_ description: String, default def: Bool) -> Value {
        .object([
            "type": .string("boolean"), "description": .string(description), "default": .bool(def),
        ])
    }

    private static let bundleIdentifier: Value = .object([
        "type": .string("string"),
        "description": .string("The bundle identifier of an allowed application, such as com.apple.Music."),
    ])

    private static let expectedName = Value.object([
        "type": .string("string"),
        "description": .string("The localized name the application has now, such as Music."),
    ])

    private static let confirm = boolean("Whether the caller acknowledges the quit.", default: false)

    private static let limit = integer(
        "Number of rows in one page.", range: Configuration.listLimitRange,
        default: Configuration.defaultListLimit)

    private static let offset = integer(
        "Number of rows to skip.", range: Configuration.offsetRange, default: 0)

    private static let launchWait = integer(
        "Seconds to wait for the application to finish launching.",
        range: Configuration.launchWaitRange, default: Configuration.defaultLaunchWait)

    private static let quitWait = integer(
        "Seconds to wait for the application to exit.",
        range: Configuration.quitWaitRange, default: Configuration.defaultQuitWait)

    private static let readOnly = Tool.Annotations(
        readOnlyHint: true, destructiveHint: false, idempotentHint: true, openWorldHint: false)

    private static let changesState = Tool.Annotations(
        readOnlyHint: false, destructiveHint: false, idempotentHint: true, openWorldHint: false)

    private static let quits = Tool.Annotations(
        readOnlyHint: false, destructiveHint: true, idempotentHint: true, openWorldHint: false)

    static let status = Tool(
        name: statusName,
        title: "Workspace server status",
        description: "Lists the allowed applications and whether each is installed.",
        inputSchema: object(properties: [:]),
        annotations: readOnly, effect: .read, on: "server")

    static let list = Tool(
        name: listName,
        title: "List allowed applications",
        description: "Lists the allowed applications and their running state.",
        inputSchema: object(properties: ["limit": limit, "offset": offset]),
        annotations: readOnly, effect: .read, on: "application")

    static let open = Tool(
        name: openName,
        title: "Open an application",
        description: "Launches an allowed application.",
        inputSchema: object(
            properties: [
                "bundleIdentifier": bundleIdentifier,
                "activates": boolean(
                    "Whether to bring the application to the front.", default: false),
                "hides": boolean(
                    "Whether the application hides itself after it launches.",
                    default: false),
                "wait_seconds": launchWait,
            ], required: ["bundleIdentifier"]),
        annotations: changesState, effect: .create, on: "application")

    static let activate = Tool(
        name: activateName,
        title: "Activate an application",
        description: "Brings a running allowed application to the front.",
        inputSchema: object(
            properties: [
                "bundleIdentifier": bundleIdentifier,
                "activateAllWindows": boolean(
                    "Whether to bring every window forward, not only the main and key ones.",
                    default: false),
            ], required: ["bundleIdentifier"]),
        annotations: changesState, effect: .update, on: "application")

    static let hide = Tool(
        name: hideName,
        title: "Hide an application",
        description: "Hides a running allowed application.",
        inputSchema: object(properties: ["bundleIdentifier": bundleIdentifier], required: ["bundleIdentifier"]),
        annotations: changesState, effect: .update, on: "application")

    static let unhide = Tool(
        name: unhideName,
        title: "Unhide an application",
        description: "Unhides a running allowed application.",
        inputSchema: object(properties: ["bundleIdentifier": bundleIdentifier], required: ["bundleIdentifier"]),
        annotations: changesState, effect: .update, on: "application")

    static let terminate = Tool(
        name: terminateName,
        title: "Quit an application",
        description: "Quits an allowed application, as Quit in its menu does.",
        inputSchema: object(
            properties: [
                "bundleIdentifier": bundleIdentifier, "expected_name": expectedName, "confirm": confirm,
                "wait_seconds": quitWait,
            ], required: ["bundleIdentifier", "expected_name", "confirm"]),
        annotations: quits, effect: .delete, on: "application")

    static let forceTerminate = Tool(
        name: forceTerminateName,
        title: "Force-quit an application",
        description: "Force-quits an allowed application without letting it save.",
        inputSchema: object(
            properties: [
                "bundleIdentifier": bundleIdentifier, "expected_name": expectedName, "confirm": confirm,
                "wait_seconds": quitWait,
            ], required: ["bundleIdentifier", "expected_name", "confirm"]),
        annotations: quits, effect: .delete, on: "application")
}
