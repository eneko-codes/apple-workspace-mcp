import Foundation

public enum WorkspaceMCPServer {

    public static let name = "apple-workspace-mcp"
    public static let version = "1.0.0"

    public static let instructions = """
        Opens, activates, hides and quits applications on this Mac through AppKit's NSWorkspace and NSRunningApplication, for the applications on this server's allow-list and no others. No shell, no signal sent by process identifier, no process monitoring, and no document or URL is opened.

        The allow-list is the boundary: this server runs outside the App Sandbox, because AppKit's terminate() and forceTerminate() return false from a sandboxed process. The owner sets the list in the client's settings, as bundle identifiers; by default it holds Mail, Notes, Music, Safari, Messages, Pages, Numbers, Contacts and UTM. An identifier is compared in full, ignoring case. An application outside the list is never opened, named or counted, and the application that hosts this server is never quit. workspace_status lists the allowed applications and whether each is installed.

        An application is addressed by bundleIdentifier and shown by its localizedName beside it. Both quit tools need confirm=true and expected_name, the localizedName the application has now; a different name is refused with both names and nothing is done. A normal quit may return before the application exits, and one with unsaved changes asks its user and stays open; a force quit loses unsaved changes.

        When another server answers that its application is not running, open it here with workspace_open_application, using its bundleIdentifier, and repeat the call that failed. Opening does not bring the application to the front unless activates is true, and makes no sound. Quit only what was opened for the task, unless the user asks to quit something else.

        workspace_list_applications returns pages; a result that leaves rows out says what to pass for the rest. A quantity outside its range is moved and the result says which value was used. A call that has not finished after \(Configuration.callTimeout.components.seconds) seconds is abandoned; a change abandoned that way may still happen, so read the application with workspace_list_applications before repeating it.
        """

    public static func run(
        arguments: [String], store: any WorkspaceStore = SystemWorkspaceStore(),
        protectedIdentifiers: [String] = HostApplication.systemBundleIdentifiers(),
        pause: any Pause = SystemPause()
    ) async {
        Diagnostics.started(version: version)
        await serveStandardStreams(
            handler: handler(
                allowList: allowList(arguments), store: store, protectedIdentifiers: protectedIdentifiers,
                pause: pause, log: CallLog(server: name).append))
    }

    public static func allowList(_ arguments: [String]) -> Result<AllowList, ConfigurationError> {
        do {
            return .success(try AllowList.parse(arguments))
        } catch {
            return .failure(error)
        }
    }

    public static func handler(
        allowList: Result<AllowList, ConfigurationError>, store: any WorkspaceStore,
        protectedIdentifiers: [String], pause: any Pause = SystemPause(),
        log: @escaping @Sendable (String) -> Void
    ) -> MCPHandler {
        MCPHandler(
            name: name, version: version, instructions: instructions, catalog: ToolCatalog.all(),
            tools: WorkspaceTools(
                store: store, allowList: allowList, protectedIdentifiers: protectedIdentifiers, pause: pause),
            log: log)
    }

    public static func runOnMainRunLoop(arguments: [String]) -> Never {
        Task.detached {
            await run(arguments: arguments)
            exit(0)
        }
        RunLoop.main.add(Port(), forMode: .common)
        while true {
            RunLoop.main.run(mode: .default, before: .distantFuture)
        }
    }
}
