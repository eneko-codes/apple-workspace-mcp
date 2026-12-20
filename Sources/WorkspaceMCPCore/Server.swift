import Foundation

public enum WorkspaceMCPServer {

    public static let name = "apple-workspace-mcp"
    public static let version = "2.0.1"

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
            name: name, version: version, catalog: ToolCatalog.all(),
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
