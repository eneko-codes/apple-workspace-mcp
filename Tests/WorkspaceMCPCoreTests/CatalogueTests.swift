import Foundation
import Testing

@testable import WorkspaceMCPCore

@Suite("Catalogue")
struct CatalogueTests {

    @Test("The instructions and every description are within the standard's limit")
    func lengths() {
        #expect(ToolStandard.overlongTexts(instructions: WorkspaceMCPServer.instructions, catalog: ToolCatalog.all()).isEmpty)
        #expect(WorkspaceMCPServer.instructions.utf16.count <= ToolStandard.longestDescription)
        for tool in ToolCatalog.all() {
            #expect((tool.description ?? "").utf16.count <= ToolStandard.longestDescription, "\(tool.name)")
            #expect(!(tool.description ?? "").isEmpty, "\(tool.name)")
        }
    }

    @Test("Every tool is named workspace_<verb>_<object>, once, and the status tool is workspace_status")
    func names() {
        let names = ToolCatalog.all().map(\.name)
        #expect(Set(names).count == names.count)
        #expect(names == [
            "workspace_status", "workspace_list_applications", "workspace_open_application",
            "workspace_activate_application", "workspace_hide_application", "workspace_unhide_application",
            "workspace_terminate_application", "workspace_force_terminate_application",
        ])
    }

    @Test("A description has Does, then Returns, then Refuses where it has refusals, each a paragraph")
    func shape() {
        for tool in ToolCatalog.all() {
            let paragraphs = (tool.description ?? "").components(separatedBy: "\n\n")
            #expect((2...3).contains(paragraphs.count), "\(tool.name)")
            #expect(paragraphs[1].hasPrefix("Returns"), "\(tool.name)")
            if paragraphs.count == 3 { #expect(paragraphs[2].hasPrefix("Refuses"), "\(tool.name)") }
            #expect(paragraphs[0].first?.isUppercase == true, "\(tool.name)")
        }
    }

    @Test("No description says when to call a tool, how paging works or which tool comes next")
    func noAdvice() {
        for tool in ToolCatalog.all() {
            let text = (tool.description ?? "").lowercased()
            #expect(!text.contains("use this"), "\(tool.name)")
            #expect(!text.contains("call workspace_"), "\(tool.name)")
            #expect(!text.contains("pass offset"), "\(tool.name)")
        }
    }

    @Test("Nothing the model reads names another server")
    func noOtherServers() {
        var texts = [WorkspaceMCPServer.instructions]
        for tool in ToolCatalog.all() {
            texts.append(tool.description ?? "")
            texts.append(String(describing: tool.inputSchema))
        }
        for text in texts {
            #expect(!text.contains("-mcp"))
        }
    }

    @Test("Every schema refuses unlisted arguments and holds the ranges the code enforces")
    func schemas() throws {
        for tool in ToolCatalog.all() {
            let schema = try #require(tool.inputSchema.objectValue)
            #expect(schema["additionalProperties"] == .bool(false), "\(tool.name)")
        }
        func property(_ tool: Tool, _ name: String) throws -> [String: Value] {
            try #require(tool.inputSchema.objectValue?["properties"]?.objectValue?[name]?.objectValue)
        }
        let limit = try property(ToolCatalog.list, "limit")
        #expect(limit["maximum"] == .int(Configuration.listLimitRange.upperBound))
        #expect(limit["default"] == .int(Configuration.defaultListLimit))
        let launch = try property(ToolCatalog.open, "wait_seconds")
        #expect(launch["maximum"] == .int(Configuration.launchWaitRange.upperBound))
        #expect(launch["default"] == .int(Configuration.defaultLaunchWait))
        #expect(try property(ToolCatalog.open, "activates")["default"] == .bool(false))
        #expect(try property(ToolCatalog.open, "hides")["default"] == .bool(false))
        let quit = try property(ToolCatalog.terminate, "wait_seconds")
        #expect(quit["maximum"] == .int(Configuration.quitWaitRange.upperBound))
        #expect(try property(ToolCatalog.forceTerminate, "confirm")["default"] == .bool(false))
    }

    @Test("Only the arguments that are native to AppKit, or bound the call, are exposed")
    func exposedArguments() {
        let names = ToolCatalog.all().flatMap { tool in
            (tool.inputSchema.objectValue?["properties"]?.objectValue ?? [:]).keys
        }
        let allowed: Set<String> = [
            "bundleIdentifier", "expected_name", "activates", "hides", "activateAllWindows", "confirm", "wait_seconds", "limit",
            "offset",
        ]
        #expect(Set(names).isSubset(of: allowed))
        for forbidden in ["arguments", "environment", "appleEvent", "createsNewApplicationInstance", "path", "url", "pid", "processIdentifier", "hidesOthers"] {
            #expect(!names.contains(forbidden))
        }
    }

    @Test("Every acting tool requires the bundleIdentifier, and the quit tools the name and confirm as well")
    func required() throws {
        for tool in ToolCatalog.all() where ![ToolCatalog.statusName, ToolCatalog.listName].contains(tool.name) {
            let required = try #require(tool.inputSchema.objectValue?["required"]?.arrayValue).compactMap(\.stringValue)
            #expect(required.contains("bundleIdentifier"), "\(tool.name)")
            #expect(required.contains("confirm") == tool.name.contains("terminate"), "\(tool.name)")
            #expect(required.contains("expected_name") == tool.name.contains("terminate"), "\(tool.name)")
        }
    }

    @Test("Every tool declares its effect and the kind of object, and the effects match the hints")
    func declarations() {
        let effects: [String: ToolEffect] = [
            ToolCatalog.statusName: .read, ToolCatalog.listName: .read, ToolCatalog.openName: .create,
            ToolCatalog.activateName: .update, ToolCatalog.hideName: .update, ToolCatalog.unhideName: .update,
            ToolCatalog.terminateName: .delete, ToolCatalog.forceTerminateName: .delete,
        ]
        for tool in ToolCatalog.all() {
            #expect(tool.effect == effects[tool.name], "\(tool.name)")
            #expect(!tool.objectKind.isEmpty, "\(tool.name)")
            #expect((tool.effect == .read) == (tool.annotations.readOnlyHint == true), "\(tool.name)")
            #expect((tool.effect == .delete) == (tool.annotations.destructiveHint == true), "\(tool.name)")
            #expect(tool.unconfirmedBecause == nil, "\(tool.name)")
        }
    }

    @Test("Read-only tools are marked so, and the quit tools are marked destructive")
    func annotations() {
        #expect(ToolCatalog.status.annotations.readOnlyHint == true)
        #expect(ToolCatalog.list.annotations.readOnlyHint == true)
        #expect(ToolCatalog.open.annotations.readOnlyHint == false)
        #expect(ToolCatalog.terminate.annotations.destructiveHint == true)
        #expect(ToolCatalog.forceTerminate.annotations.destructiveHint == true)
        #expect(ToolCatalog.hide.annotations.destructiveHint == false)
    }

    @Test("The instructions say how this server fits with the others")
    func fit() {
        let text = WorkspaceMCPServer.instructions
        #expect(text.contains("open it here with workspace_open_application"))
        #expect(text.contains("repeat the call that failed"))
        #expect(text.contains("makes no sound"))
        #expect(text.contains("Quit only what was opened for the task, unless the user asks"))
        #expect(text.contains("outside the App Sandbox"))
        #expect(text.contains("The allow-list is the boundary"))
        #expect(text.contains("expected_name"))
        #expect(text.contains("\(Configuration.callTimeout.components.seconds) seconds"))
    }

    @Test("The server answers server/discover and tools/list over the protocol with the same texts")
    func overProtocol() async throws {
        let handler = WorkspaceMCPServer.handler(
            allowList: .success(.standard), store: Fixtures.store(), protectedIdentifiers: [], log: { _ in })
        let initialize = try #require(
            await handler.respond(
                to: #"{"jsonrpc":"2.0","id":1,"method":"server/discover","params":{"_meta":{"io.modelcontextprotocol/protocolVersion":"2026-07-28","io.modelcontextprotocol/clientCapabilities":{}}}}"#))
        let object = try #require(try JSONSerialization.jsonObject(with: Data(initialize.utf8)) as? [String: Any])
        let result = try #require(object["result"] as? [String: Any])
        #expect(result["instructions"] as? String == WorkspaceMCPServer.instructions)
        let info = try #require((result["_meta"] as? [String: Any])?["io.modelcontextprotocol/serverInfo"] as? [String: Any])
        #expect(info["name"] as? String == "apple-workspace-mcp")
        let listing = try #require(await handler.respond(to: #"{"jsonrpc":"2.0","id":2,"method":"tools/list","params":{"_meta":{"io.modelcontextprotocol/protocolVersion":"2026-07-28","io.modelcontextprotocol/clientCapabilities":{}}}}"#))
        let decoded = try #require(try JSONSerialization.jsonObject(with: Data(listing.utf8)) as? [String: Any])
        let tools = try #require((decoded["result"] as? [String: Any])?["tools"] as? [[String: Any]])
        #expect(tools.count == ToolCatalog.all().count)
        for tool in tools {
            #expect(((tool["description"] as? String)?.utf16.count ?? 0) <= ToolStandard.longestDescription)
        }
    }
}
