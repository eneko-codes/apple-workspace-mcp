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
        "description": .string(
            """
            The CFBundleIdentifier of an application on the allow-list, such as com.apple.Music. It is \
            compared with the allow-list in full and without regard to case, as Apple defines bundle \
            identifiers; a prefix or a part does not match. workspace_status lists the allowed ones.
            """),
    ])

    private static let expectedName = Value.object([
        "type": .string("string"),
        "description": .string(
            """
            The localizedName the application has now, as workspace_list_applications shows it, such as \
            Music. Only letter case and spaces around it are ignored. If the application has another \
            name, nothing is done and the error gives both names. Two applications can have the same \
            name: this only confirms the one that bundleIdentifier selects.
            """),
    ])

    private static let confirm = boolean(
        "Must be true: the call does nothing without it.", default: false)

    private static let limit = integer(
        "Maximum number of rows in one page.", range: Configuration.listLimitRange,
        default: Configuration.defaultListLimit)

    private static let offset = integer(
        "Number of rows to skip. A result that does not hold every row says, in its first lines, the offset to pass for the next page.",
        range: Configuration.offsetRange, default: 0)

    private static let launchWait = integer(
        "Seconds to wait for the application to report isFinishedLaunching. 0 returns at once.",
        range: Configuration.launchWaitRange, default: Configuration.defaultLaunchWait)

    private static let quitWait = integer(
        "Seconds to wait for the application to exit. 0 returns at once.",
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
        description: """
            Reads this server's allow-list of applications and, with NSWorkspace \
            urlForApplication(withBundleIdentifier:), whether each is installed on this Mac. Opens, \
            activates, hides and quits nothing.

            Returns server (its name), version, isSandboxed (false), allowList (each allowed \
            bundleIdentifier with isInstalled, localizedName and bundleURL; the name is null when it is \
            not installed), protectedFromQuitting (the \
            bundleIdentifiers it never quits: the application that hosts it and the applications that \
            started it) and bounds (the default and range of limit, wait_seconds for opening and for \
            quitting, the settle time, the call time limit and the most allowed applications). A \
            malformed allow-list is reported here as well, and every other tool refuses with it.
            """,
        inputSchema: object(properties: [:]),
        annotations: readOnly, effect: .read, on: "server")

    static let list = Tool(
        name: listName,
        title: "List allowed applications",
        description: """
            Reads the allowed applications with NSRunningApplication \
            runningApplications(withBundleIdentifier:) and NSWorkspace urlForApplication(withBundleIdentifier:). \
            Changes nothing. An application that is not on the allow-list is never named or counted.

            Returns one row per running instance, or one row with isRunning false for an allowed \
            application with none, in allow-list order and then by processIdentifier: localizedName (the \
            installed application's name for a row with isRunning false, null when it is not installed), \
            bundleIdentifier, bundleURL, isRunning, processIdentifier, launchDate, isActive, isHidden, \
            isFinishedLaunching and activationPolicy (regular, accessory or prohibited). A page holds \
            \(Configuration.defaultListLimit) rows by default.
            """,
        inputSchema: object(properties: ["limit": limit, "offset": offset]),
        annotations: readOnly, effect: .read, on: "application")

    static let open = Tool(
        name: openName,
        title: "Open an application",
        description: """
            Launches an allowed application with NSWorkspace openApplication(at:configuration:) at the \
            installed application that has the bundleIdentifier, then waits up to wait_seconds for \
            NSRunningApplication to report isFinishedLaunching. The application is brought to the front \
            only when activates is true, is not added to Recent Items, and is given no document, URL, \
            command-line argument, environment variable or Apple event; no second instance is created. \
            An application that is already running is not launched: nothing changes, unless activates is \
            true, which activates it. A launch is undone only by quitting.

            Returns bundleIdentifier and localizedName, outcome (launched or alreadyRunning) and applications, the state of \
            each instance: localizedName, bundleIdentifier, bundleURL, processIdentifier, launchDate, \
            isActive, isHidden, isFinishedLaunching and activationPolicy. For launched it adds \
            isFinishedLaunching (whether it was reached) and waitedSeconds; for alreadyRunning it adds \
            activationRequestAccepted (null unless activates was true).

            Refuses an application that is not installed, activates and hides both true, and activates for \
            an application with several instances running.
            """,
        inputSchema: object(
            properties: [
                "bundleIdentifier": bundleIdentifier,
                "activates": boolean(
                    "Bring the application to the front. False keeps the user's current screen.", default: false),
                "hides": boolean(
                    "Have the application hide itself after it launches. It has no effect on one already running.",
                    default: false),
                "wait_seconds": launchWait,
            ], required: ["bundleIdentifier"]),
        annotations: changesState, effect: .create, on: "application")

    static let activate = Tool(
        name: activateName,
        title: "Activate an application",
        description: """
            Asks NSRunningApplication activate(options:) to bring a running allowed application to the \
            front, which takes the user's screen. It does not launch anything. macOS may decline, and \
            activation is not guaranteed to be complete when the call returns.

            Returns bundleIdentifier and localizedName, requestAccepted (whether AppKit accepted the request), and \
            applications, the state of the instance read again afterwards: localizedName, bundleIdentifier, bundleURL, processIdentifier, launchDate, \
            isActive, isHidden, isFinishedLaunching and activationPolicy.

            Refuses an application that is not running and one with several instances running.
            """,
        inputSchema: object(
            properties: [
                "bundleIdentifier": bundleIdentifier,
                "activateAllWindows": boolean(
                    "NSApplicationActivateAllWindows: bring every window forward, not only the main and key ones.",
                    default: false),
            ], required: ["bundleIdentifier"]),
        annotations: changesState, effect: .update, on: "application")

    static let hide = Tool(
        name: hideName,
        title: "Hide an application",
        description: """
            Hides every running instance of an allowed application with NSRunningApplication hide(). The \
            application keeps running and its windows come back when it is unhidden or the user brings it \
            forward. It does not launch anything.

            Returns bundleIdentifier and localizedName, and applications, the state of each instance \
            read again afterwards: localizedName, bundleIdentifier, bundleURL, processIdentifier, \
            launchDate, isActive, isHidden, isFinishedLaunching and activationPolicy.

            Refuses an application that is not running.
            """,
        inputSchema: object(properties: ["bundleIdentifier": bundleIdentifier], required: ["bundleIdentifier"]),
        annotations: changesState, effect: .update, on: "application")

    static let unhide = Tool(
        name: unhideName,
        title: "Unhide an application",
        description: """
            Unhides every running instance of an allowed application with NSRunningApplication unhide(). \
            It does not bring the application to the front and does not launch anything.

            Returns bundleIdentifier and localizedName, and applications, the state of each instance \
            read again afterwards: localizedName, bundleIdentifier, bundleURL, processIdentifier, \
            launchDate, isActive, isHidden, isFinishedLaunching and activationPolicy.

            Refuses an application that is not running.
            """,
        inputSchema: object(properties: ["bundleIdentifier": bundleIdentifier], required: ["bundleIdentifier"]),
        annotations: changesState, effect: .update, on: "application")

    static let terminate = Tool(
        name: terminateName,
        title: "Quit an application",
        description: """
            Asks every running instance of an allowed application to quit normally with \
            NSRunningApplication terminate(), as Quit in its menu does, then waits up to wait_seconds for \
            it to exit. An application with unsaved changes asks its user and stays open; nothing is \
            forced. Quitting ends what the application was doing, such as playback or a download.

            Returns bundleIdentifier and localizedName, requestsSent (a boolean for each instance saying \
            whether AppKit sent it the request; empty when the application was not running, which is \
            answered as a success that did nothing), hasExited (whether every instance has exited), waitedSeconds and applications, \
            the state of each instance still running: localizedName, bundleIdentifier, bundleURL, \
            processIdentifier, launchDate, isActive, isHidden, isFinishedLaunching and activationPolicy.

            Refuses without confirm=true, an application whose localizedName is not expected_name, and the \
            application that hosts this server or started it, whatever the allow-list says.
            """,
        inputSchema: object(
            properties: [
                "bundleIdentifier": bundleIdentifier, "expected_name": expectedName, "confirm": confirm,
                "wait_seconds": quitWait,
            ], required: ["bundleIdentifier", "expected_name", "confirm"]),
        annotations: quits, effect: .delete, on: "application")

    static let forceTerminate = Tool(
        name: forceTerminateName,
        title: "Force-quit an application",
        description: """
            Ends every running instance of an allowed application at once with NSRunningApplication \
            forceTerminate(), without asking it to save. Unsaved changes are lost and cannot be \
            recovered. It then waits up to wait_seconds for the instances to be gone.

            Returns bundleIdentifier and localizedName, requestsSent (a boolean for each instance saying \
            whether AppKit sent it the request; empty when the application was not running, which is \
            answered as a success that did nothing), hasExited (whether every instance has exited), waitedSeconds and applications, \
            the state of each instance still running: localizedName, bundleIdentifier, bundleURL, \
            processIdentifier, launchDate, isActive, isHidden, isFinishedLaunching and activationPolicy.

            Refuses without confirm=true, an application whose localizedName is not expected_name, and the \
            application that hosts this server or started it, whatever the allow-list says.
            """,
        inputSchema: object(
            properties: [
                "bundleIdentifier": bundleIdentifier, "expected_name": expectedName, "confirm": confirm,
                "wait_seconds": quitWait,
            ], required: ["bundleIdentifier", "expected_name", "confirm"]),
        annotations: quits, effect: .delete, on: "application")
}
