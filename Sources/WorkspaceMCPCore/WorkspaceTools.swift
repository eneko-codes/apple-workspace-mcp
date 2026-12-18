import Foundation

public struct WorkspaceReply: Sendable {
    public var text: String
    public var objects: [TouchedObject]
    public var count: Int?

    public init(_ text: String, objects: [TouchedObject], count: Int? = nil) {
        self.text = text
        self.objects = objects
        self.count = count
    }
}

public struct WorkspaceTools: ToolHandler {
    private let store: any WorkspaceStore
    private let allowList: Result<AllowList, ConfigurationError>
    private let protectedIdentifiers: [String]
    private let pause: any Pause
    private let timeout: Duration

    public init(
        store: any WorkspaceStore,
        allowList: Result<AllowList, ConfigurationError>,
        protectedIdentifiers: [String],
        pause: any Pause = SystemPause(),
        timeout: Duration = Configuration.callTimeout
    ) {
        self.store = store
        self.allowList = allowList
        self.protectedIdentifiers = protectedIdentifiers
        self.pause = pause
        self.timeout = timeout
    }

    public func handle(_ call: ToolCall) async -> ToolOutput {
        let started = ContinuousClock.now
        let outcome = await Deadline.run(within: timeout) {
            do {
                return Result<WorkspaceReply, any Error>.success(try await run(call))
            } catch {
                return .failure(error)
            }
        }
        switch outcome {
        case .success(let reply)?:
            return ToolOutput(text: reply.text, objects: reply.objects, count: reply.count)
        case .failure(let error)?:
            return failure(error, tool: call.name, since: started)
        case nil:
            let changes = ![ToolCatalog.statusName, ToolCatalog.listName].contains(call.name)
            return failure(
                ToolError.timedOut(seconds: Int(timeout.components.seconds), changes: changes),
                tool: call.name, since: started)
        }
    }

    private func failure(
        _ error: any Error, tool: String, since started: ContinuousClock.Instant
    ) -> ToolOutput {
        Diagnostics.toolFailed(tool, error: error, since: started)
        let known = (error as? ToolError) ?? ToolError.unexpected
        return ToolOutput(failure: Diagnostics.kind(of: known), text: known.message, objects: known.objects)
    }

    private func run(_ call: ToolCall) async throws -> WorkspaceReply {
        guard let tool = ToolCatalog.all().first(where: { $0.name == call.name }) else {
            throw ToolError.unknownTool(call.name)
        }
        let taken = (tool.inputSchema.objectValue?["properties"]?.objectValue ?? [:]).keys.sorted()
        if let stray = (call.arguments ?? [:]).keys.sorted().first(where: { !taken.contains($0) }) {
            throw ToolError.unknownArgument(name: stray, tool: tool.name, taken: taken)
        }
        let arguments = Arguments(call.arguments)

        if call.name == ToolCatalog.statusName { return status() }
        let allowed: AllowList
        switch allowList {
        case .success(let list): allowed = list
        case .failure(let error): throw ToolError.configuration(error)
        }

        switch call.name {
        case ToolCatalog.listName: return try list(arguments, allowed)
        case ToolCatalog.openName: return try await open(arguments, allowed)
        case ToolCatalog.activateName: return try await activate(arguments, allowed)
        case ToolCatalog.hideName: return try await setHidden(true, arguments, allowed)
        case ToolCatalog.unhideName: return try await setHidden(false, arguments, allowed)
        case ToolCatalog.terminateName: return try await quit(force: false, arguments, allowed)
        case ToolCatalog.forceTerminateName: return try await quit(force: true, arguments, allowed)
        default: throw ToolError.unknownTool(call.name)
        }
    }

    private func allowedIdentifier(_ arguments: Arguments, _ allowed: AllowList) throws -> String {
        let requested = try arguments.requiredString("bundleIdentifier")
        guard let canonical = allowed.canonical(requested) else {
            throw ToolError.notAllowed(requested: requested, allowed: allowed.bundleIdentifiers)
        }
        return canonical
    }

    private func application(_ identifier: String) -> Application {
        let running = store.runningApplications(bundleIdentifier: identifier).compactMap(\.state.localizedName).first
        return Application(
            name: running ?? store.localizedName(bundleIdentifier: identifier) ?? identifier, identifier: identifier)
    }

    private func fields(of application: Application) -> [String: Value] {
        ["bundleIdentifier": .string(application.identifier), "localizedName": .string(application.name)]
    }

    static func isSameName(_ first: String, _ second: String) -> Bool {
        first.trimmingCharacters(in: .whitespacesAndNewlines).compare(
            second.trimmingCharacters(in: .whitespacesAndNewlines), options: [.caseInsensitive, .literal])
            == .orderedSame
    }

    private func isProtected(_ identifier: String) -> Bool {
        protectedIdentifiers.contains { AllowList.isSameIdentifier($0, identifier) }
    }

    private func states(of identifier: String) -> [ApplicationState] {
        store.runningApplications(bundleIdentifier: identifier).map(\.state)
            .sorted { $0.processIdentifier < $1.processIdentifier }
    }

    private func wait(
        upTo limit: Duration, until condition: () -> Bool
    ) async throws -> (met: Bool, waited: Duration) {
        var waited = Duration.zero
        while true {
            if condition() { return (true, waited) }
            if waited >= limit { return (false, waited) }
            let step = min(Configuration.pollInterval, limit - waited)
            try await pause.sleep(for: step)
            waited += step
        }
    }

    private func render(_ notices: [String], _ fields: [String: Value]) -> String {
        ToolStandard.withNotices(notices, Format.json(.object(fields)))
    }

    private func reply(_ notices: [String], _ fields: [String: Value], application: Application) -> WorkspaceReply {
        WorkspaceReply(render(notices, self.fields(of: application).merging(fields) { current, _ in current }), objects: [application.object])
    }

    private func plural(_ count: Int, _ thing: String) -> String {
        "\(count) \(thing)\(count == 1 ? "" : "s")"
    }

    private func status() -> WorkspaceReply {
        var fields: [String: Value] = [
            "server": .string(WorkspaceMCPServer.name),
            "version": .string(WorkspaceMCPServer.version),
            "isSandboxed": false,
            "protectedFromQuitting": .array(protectedIdentifiers.map(Value.string)),
            "bounds": .object([
                "listLimit": Self.bound(Configuration.listLimitRange, Configuration.defaultListLimit),
                "launchWaitSeconds": Self.bound(Configuration.launchWaitRange, Configuration.defaultLaunchWait),
                "quitWaitSeconds": Self.bound(Configuration.quitWaitRange, Configuration.defaultQuitWait),
                "settleSeconds": Format.seconds(Configuration.settleWait),
                "callTimeoutSeconds": .int(Int(Configuration.callTimeout.components.seconds)),
                "mostAllowedApplications": .int(Configuration.mostApplications),
            ]),
        ]
        switch allowList {
        case .success(let allowed):
            fields["allowList"] = .array(
                allowed.bundleIdentifiers.map { identifier in
                    let url = store.applicationURL(bundleIdentifier: identifier)
                    return [
                        "bundleIdentifier": .string(identifier), "isInstalled": .bool(url != nil),
                        "localizedName": Format.text(store.localizedName(bundleIdentifier: identifier)),
                        "bundleURL": Format.text(url?.path),
                    ]
                })
            return WorkspaceReply(render([], fields), objects: [])
        case .failure(let error):
            fields["allowList"] = .null
            return WorkspaceReply(render([error.message], fields), objects: [])
        }
    }

    private static func bound(_ range: ClosedRange<Int>, _ fallback: Int) -> Value {
        ["default": .int(fallback), "minimum": .int(range.lowerBound), "maximum": .int(range.upperBound)]
    }

    private func list(_ arguments: Arguments, _ allowed: AllowList) throws -> WorkspaceReply {
        let (limit, offset) = try arguments.page(
            defaultLimit: Configuration.defaultListLimit, limits: Configuration.listLimitRange)
        var rows: [Value] = []
        var hasIdleRow = false
        for identifier in allowed.bundleIdentifiers {
            let running = states(of: identifier)
            if running.isEmpty {
                hasIdleRow = true
                rows.append(
                    Format.notRunning(
                        bundleIdentifier: identifier, localizedName: store.localizedName(bundleIdentifier: identifier),
                        bundleURL: store.applicationURL(bundleIdentifier: identifier)?.path))
            } else {
                rows += running.map(Format.value)
            }
        }
        let notices = arguments.notices + (hasIdleRow ? [Configuration.notRunningMeaning] : [])
        var shown: [Value] = []
        let text = ToolStandard.page(
            of: rows, limit: limit, offset: offset, things: "rows", notices: notices
        ) { page in
            shown = page
            return Format.json(.array(page))
        }
        var seen = Set<String>()
        let objects = shown.compactMap { row -> TouchedObject? in
            guard let identifier = row.objectValue?["bundleIdentifier"]?.stringValue,
                seen.insert(identifier.lowercased()).inserted
            else { return nil }
            return TouchedObject(
                name: row.objectValue?["localizedName"]?.stringValue ?? identifier, identifier: identifier)
        }
        return WorkspaceReply(text, objects: objects)
    }

    private func open(_ arguments: Arguments, _ allowed: AllowList) async throws -> WorkspaceReply {
        let identifier = try allowedIdentifier(arguments, allowed)
        let activates = try arguments.bool("activates", default: false)
        let hides = try arguments.bool("hides", default: false)
        let limit = Duration.seconds(
            try arguments.int(
                "wait_seconds", default: Configuration.defaultLaunchWait, in: Configuration.launchWaitRange))
        guard !(activates && hides) else {
            throw ToolError.badArgument(name: "hides", reason: "activates and hides cannot both be true")
        }

        let before = application(identifier)
        let running = states(of: identifier)
        if !running.isEmpty {
            var notices = arguments.notices
            notices.append("\(before.label) is already running; nothing was launched.")
            if hides { notices.append("hides applies to a launch, so it was not applied.") }
            var accepted: Bool?
            if activates {
                guard running.count == 1 else {
                    throw ToolError.severalInstances(application: before, count: running.count)
                }
                let instances = store.runningApplications(bundleIdentifier: identifier)
                accepted = instances.first?.activate(allWindows: false) ?? false
                let outcome = try await wait(upTo: Configuration.settleWait) {
                    states(of: identifier).allSatisfy(\.isActive)
                }
                notices.append(Self.activationSentence(accepted: accepted == true, active: outcome.met))
            }
            return reply(
                notices,
                [
                    "outcome": "alreadyRunning",
                    "activationRequestAccepted": accepted.map(Value.bool) ?? .null,
                    "applications": .array(states(of: identifier).map(Format.value)),
                ], application: before)
        }

        guard store.applicationURL(bundleIdentifier: identifier) != nil else {
            throw ToolError.notInstalled(before)
        }
        do {
            try await store.openApplication(bundleIdentifier: identifier, activates: activates, hides: hides)
        } catch {
            switch error {
            case .notInstalled: throw ToolError.notInstalled(before)
            case .launchFailed(let reason):
                let clipped = reason.count > Configuration.storeFailureWidth ? "…" : ""
                throw ToolError.launchFailed(
                    application: before, reason: String(reason.prefix(Configuration.storeFailureWidth)) + clipped)
            }
        }
        let outcome = try await wait(upTo: limit) {
            store.runningApplications(bundleIdentifier: identifier).contains { $0.state.isFinishedLaunching }
        }
        let launched = states(of: identifier)
        let launchedName = Application(name: launched.first?.localizedName ?? before.name, identifier: identifier)
        var notices = arguments.notices
        if outcome.met {
            notices.append("Launched \(launchedName.label); it reports isFinishedLaunching.")
        } else if launched.isEmpty {
            notices.append(
                """
                The launch of \(launchedName.label) was accepted, but NSRunningApplication shows no instance after \
                \(Int(outcome.waited.components.seconds)) seconds. It tracks user applications only, and the \
                application may have exited. Read it with workspace_list_applications.
                """)
        } else {
            notices.append(
                """
                Launched \(launchedName.label), but isFinishedLaunching is still false after \
                \(Int(outcome.waited.components.seconds)) seconds. Applications that do not rely on \
                NSApplication never report it, and a slow one may still be starting. Read it with \
                workspace_list_applications.
                """)
        }
        return reply(
            notices,
            [
                "outcome": "launched", "isFinishedLaunching": .bool(outcome.met),
                "waitedSeconds": Format.seconds(outcome.waited),
                "applications": .array(launched.map(Format.value)),
            ], application: launchedName)
    }

    private static func activationSentence(accepted: Bool, active: Bool) -> String {
        if !accepted { return "AppKit declined the activation request." }
        if active { return "Activation was accepted and the application is frontmost." }
        return """
            AppKit accepted the activation request, but isActive is still false after \
            \(Int(Configuration.settleWait.components.seconds)) seconds. macOS may have declined it.
            """
    }

    private func activate(_ arguments: Arguments, _ allowed: AllowList) async throws -> WorkspaceReply {
        let identifier = try allowedIdentifier(arguments, allowed)
        let allWindows = try arguments.bool("activateAllWindows", default: false)
        let target = application(identifier)
        let instances = store.runningApplications(bundleIdentifier: identifier)
        guard !instances.isEmpty else { throw ToolError.notRunning(target) }
        guard instances.count == 1 else {
            throw ToolError.severalInstances(application: target, count: instances.count)
        }
        let accepted = instances[0].activate(allWindows: allWindows)
        let outcome = try await wait(upTo: Configuration.settleWait) {
            states(of: identifier).allSatisfy(\.isActive)
        }
        return reply(
            arguments.notices + [Self.activationSentence(accepted: accepted, active: outcome.met)],
            [
                "requestAccepted": .bool(accepted),
                "applications": .array(states(of: identifier).map(Format.value)),
            ], application: target)
    }

    private func setHidden(_ hidden: Bool, _ arguments: Arguments, _ allowed: AllowList) async throws -> WorkspaceReply {
        let identifier = try allowedIdentifier(arguments, allowed)
        let target = application(identifier)
        let instances = store.runningApplications(bundleIdentifier: identifier)
        guard !instances.isEmpty else { throw ToolError.notRunning(target) }
        for instance in instances { _ = hidden ? instance.hide() : instance.unhide() }
        let outcome = try await wait(upTo: Configuration.settleWait) {
            states(of: identifier).allSatisfy { $0.isHidden == hidden }
        }
        var notices = arguments.notices
        if instances.count > 1 {
            notices.append("\(instances.count) instances of \(target.label) are running; the request went to every one.")
        }
        let verb = hidden ? "hidden" : "unhidden"
        if outcome.met {
            notices.append("\(target.label) is \(verb).")
        } else {
            notices.append(
                """
                isHidden does not show \(target.label) \(verb) after \
                \(Int(Configuration.settleWait.components.seconds)) seconds; an application of a type that \
                cannot be hidden, or one that has quit, stays as it was.
                """)
        }
        return reply(
            notices, ["applications": .array(states(of: identifier).map(Format.value))], application: target)
    }

    private func quit(force: Bool, _ arguments: Arguments, _ allowed: AllowList) async throws -> WorkspaceReply {
        let identifier = try allowedIdentifier(arguments, allowed)
        let confirmed = try arguments.bool("confirm", default: false)
        let expected = try arguments.requiredString("expected_name")
        let limit = Duration.seconds(
            try arguments.int("wait_seconds", default: Configuration.defaultQuitWait, in: Configuration.quitWaitRange))
        let unread = Application(name: identifier, identifier: identifier)
        if isProtected(identifier) { throw ToolError.protectedHost(unread) }
        guard confirmed else {
            throw ToolError.confirmationRequired(
                application: unread,
                tool: force ? ToolCatalog.forceTerminateName : ToolCatalog.terminateName,
                effect: force
                    ? "force-quits \(unread.label) at once; its unsaved changes are lost."
                    : "quits \(unread.label), which ends what it is doing.")
        }

        let target = application(identifier)
        let instances = store.runningApplications(bundleIdentifier: identifier)
        let presentNames = instances.compactMap(\.state.localizedName)
        let mismatch = presentNames.first { !Self.isSameName($0, expected) }
            ?? (presentNames.isEmpty && !Self.isSameName(target.name, expected) ? target.name : nil)
        if let mismatch {
            throw ToolError.nameMismatch(
                application: Application(name: mismatch, identifier: identifier), expected: expected, present: mismatch)
        }

        var notices = arguments.notices
        guard !instances.isEmpty else {
            notices.append("\(target.label) is not running; nothing was done.")
            return reply(
                notices, ["requestsSent": .array([]), "hasExited": true, "waitedSeconds": 0, "applications": .array([])],
                application: target)
        }
        let sent = instances.map { force ? $0.forceTerminate() : $0.terminate() }
        let outcome = try await wait(upTo: limit) {
            store.runningApplications(bundleIdentifier: identifier).isEmpty
        }
        let remaining = states(of: identifier)
        let seconds = Int(outcome.waited.components.seconds)
        if instances.count > 1 {
            notices.append("\(instances.count) instances of \(target.label) were running; the request went to every one.")
        }
        if sent.contains(false) {
            notices.append(
                """
                AppKit did not send the request to \(sent.filter { !$0 }.count) of \(sent.count) \
                instances: they had already quit, or cannot be quit.
                """)
        }
        if outcome.met {
            notices.append("\(target.label) has exited.")
        } else if force {
            notices.append(
                """
                forceTerminate() was sent, but \(target.label) is still running after \(seconds) seconds \
                (\(plural(remaining.count, "instance"))). Read it again with workspace_list_applications.
                """)
        } else {
            notices.append(
                """
                \(target.label) is still running after \(seconds) seconds (\(plural(remaining.count, "instance"))). \
                terminate() asked it to quit and nothing was forced: it is probably asking about unsaved \
                changes, which only its user can answer. workspace_force_terminate_application ends it at \
                once and loses unsaved changes.
                """)
        }
        return reply(
            notices,
            [
                "requestsSent": .array(sent.map(Value.bool)), "hasExited": .bool(outcome.met),
                "waitedSeconds": Format.seconds(outcome.waited),
                "applications": .array(remaining.map(Format.value)),
            ], application: target)
    }
}
