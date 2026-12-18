import Foundation
import Testing

@testable import WorkspaceMCPCore

@Suite("Allow-list boundary")
struct BoundaryTests {

    private static let acting: [(tool: String, arguments: [String: Value])] = [
        (ToolCatalog.openName, [:]),
        (ToolCatalog.openName, ["activates": true]),
        (ToolCatalog.activateName, [:]),
        (ToolCatalog.hideName, [:]),
        (ToolCatalog.unhideName, [:]),
        (ToolCatalog.terminateName, ["expected_name": "Invented com.example.Music", "confirm": true]),
        (ToolCatalog.forceTerminateName, ["expected_name": "Invented com.example.Music", "confirm": true]),
    ]

    private static let notOnTheList = [
        Fixtures.outsider, "COM.EXAMPLE.OUTSIDER", "com.example", "com.example.Musi", "com.example.Music.Extra",
        "com.example.*", "com.example.Music,com.example.Mail", " com.example.Music\n com.example.Outsider",
        "../com.example.Music", "com.example.Music;",
    ]

    @Test("Every tool that acts refuses an application that is not on the list, and touches nothing", arguments: acting.indices)
    func refusesWhatIsNotListed(index: Int) async {
        let entry = Self.acting[index]
        for identifier in Self.notOnTheList {
            let store = Fixtures.store(running: [
                Fixtures.process(Fixtures.outsider, 400), Fixtures.process("com.example.Music", 100),
            ])
            var arguments = entry.arguments
            arguments["bundleIdentifier"] = .string(identifier)
            let result = await call(entry.tool, arguments, store: store, protectedIdentifiers: [])
            #expect(result.isError, "\(entry.tool) \(identifier)")
            #expect(result.text.contains("allow-list"), "\(entry.tool) \(identifier)")
            #expect(store.log.isEmpty, "\(entry.tool) \(identifier) reached the store: \(store.log)")
        }
    }

    @Test("An identifier that differs only in case names the same application")
    func caseIsIgnored() async {
        let store = Fixtures.store(running: [Fixtures.process("com.example.Music", 100)])
        let result = await call(ToolCatalog.hideName, ["bundleIdentifier": "COM.EXAMPLE.MUSIC"], store: store)
        #expect(!result.isError)
        #expect(store.log.contains("hide:100"))
    }

    @Test("The refusal names the allowed applications and never an outside one")
    func refusalText() async {
        let store = Fixtures.store(running: [Fixtures.process(Fixtures.outsider, 400)])
        let result = await call(ToolCatalog.openName, ["bundleIdentifier": .string(Fixtures.outsider)], store: store)
        for identifier in Fixtures.allowed.bundleIdentifiers {
            #expect(result.text.contains(identifier))
        }
        #expect(result.text.components(separatedBy: Fixtures.outsider).count == 2)
        #expect(!result.text.contains(Fixtures.host))
    }

    @Test("A long list of allowed applications is cut to a few with the count of the others")
    func refusalIsShort() {
        let allowed = (0..<50).map { "com.example.App\($0)" }
        let text = ToolError.notAllowed(requested: String(repeating: "x", count: 5000), allowed: allowed).message
        #expect(text.contains("and 40 more"))
        #expect(text.count < 1000)
    }

    @Test("The list never names or counts an application outside the list")
    func listStaysInside() async {
        let store = Fixtures.store(running: [
            Fixtures.process(Fixtures.outsider, 400), Fixtures.process(Fixtures.host, 500),
            Fixtures.process("com.example.Music", 100),
        ])
        let result = await call(ToolCatalog.listName, store: store)
        #expect(!result.text.contains("Outsider"))
        #expect(!result.text.contains(Fixtures.host))
        #expect(!result.text.contains("400"))
        #expect(!store.log.contains { $0.contains(Fixtures.outsider) || $0.contains(Fixtures.host) })
    }

    @Test("The application that hosts the server is never quit, even when the list names it")
    func hostIsNeverQuit() async {
        let hosted = AllowList(bundleIdentifiers: [Fixtures.host, "com.example.Music"])
        for tool in [ToolCatalog.terminateName, ToolCatalog.forceTerminateName] {
            for spelling in [Fixtures.host, Fixtures.host.uppercased(), Fixtures.host.lowercased()] {
                for confirm in [true, false] {
                    let store = Fixtures.store(running: [Fixtures.process(Fixtures.host, 700)])
                    let result = await call(
                        tool, ["bundleIdentifier": .string(spelling), "expected_name": "Invented com.example.Music", "confirm": .bool(confirm)], store: store,
                        allowList: .success(hosted), protectedIdentifiers: [Fixtures.host, "com.example.Terminal"])
                    #expect(result.isError, "\(tool) \(spelling)")
                    #expect(result.text.contains("hosts this server"), "\(tool) \(spelling)")
                    #expect(store.actions.isEmpty, "\(tool) \(store.log)")
                }
            }
        }
    }

    @Test("A process that started the server is protected like the host")
    func ancestorIsProtected() async {
        let allowed = AllowList(bundleIdentifiers: ["com.example.Terminal"])
        let store = Fixtures.store(running: [Fixtures.process("com.example.Terminal", 800)])
        let result = await call(
            ToolCatalog.terminateName, ["bundleIdentifier": "com.example.Terminal", "expected_name": "Invented com.example.Music", "confirm": true], store: store,
            allowList: .success(allowed), protectedIdentifiers: [Fixtures.host, "com.example.Terminal"])
        #expect(result.isError)
        #expect(store.actions.isEmpty)
    }

    @Test("The host can still be hidden and is reported as protected when the list names it")
    func hostIsOtherwiseOrdinary() async {
        let hosted = AllowList(bundleIdentifiers: [Fixtures.host])
        let store = Fixtures.store(running: [Fixtures.process(Fixtures.host, 700)])
        let hidden = await call(
            ToolCatalog.hideName, ["bundleIdentifier": .string(Fixtures.host)], store: store, allowList: .success(hosted))
        #expect(!hidden.isError)
        let status = await call(ToolCatalog.statusName, store: store, allowList: .success(hosted))
        #expect(status.text.contains("protectedFromQuitting"))
    }

    @Test("Without confirm=true neither quit tool does anything", arguments: [ToolCatalog.terminateName, ToolCatalog.forceTerminateName])
    func confirmIsRequired(tool: String) async {
        let values: [[String: Value]] = [
            ["bundleIdentifier": "com.example.Music", "expected_name": "Invented com.example.Music"],
            ["bundleIdentifier": "com.example.Music", "expected_name": "Invented com.example.Music", "confirm": false],
            ["bundleIdentifier": "com.example.Music", "expected_name": "Invented com.example.Music", "confirm": nil],
        ]
        for arguments in values {
            let store = Fixtures.store(running: [Fixtures.process("com.example.Music", 100)])
            let result = await call(tool, arguments, store: store)
            #expect(result.isError, "\(arguments)")
            #expect(result.text.contains("confirm=true"))
            #expect(store.actions.isEmpty, "\(store.log)")
        }
    }

    @Test("The two confirmations say what each quit costs")
    func confirmationWording() async {
        let normal = await call(ToolCatalog.terminateName, ["bundleIdentifier": "com.example.Music", "expected_name": "Invented com.example.Music"])
        #expect(normal.text.contains("ends what it is doing"))
        let forced = await call(ToolCatalog.forceTerminateName, ["bundleIdentifier": "com.example.Music", "expected_name": "Invented com.example.Music"])
        #expect(forced.text.contains("unsaved changes are lost"))
    }

    @Test("An argument a tool does not take is refused with the ones it takes, before anything runs")
    func unlistedArgumentsAreRefused() async {
        for tool in ToolCatalog.all() {
            let store = Fixtures.store(running: [Fixtures.process("com.example.Music", 100)])
            let taken = (tool.inputSchema.objectValue?["properties"]?.objectValue ?? [:]).keys.sorted()
            for stray in ["arguments", "environment", "appleEvent", "createsNewApplicationInstance", "path", "url", "pid", "force"] {
                var arguments: [String: Value] = ["bundleIdentifier": "com.example.Music", "expected_name": "Invented com.example.Music", "confirm": true]
                arguments = arguments.filter { taken.contains($0.key) }
                arguments[stray] = "x"
                let result = await call(tool.name, arguments, store: store)
                #expect(result.isError, "\(tool.name) \(stray)")
                #expect(result.text.contains("'\(stray)' is not an argument of \(tool.name)"))
                for name in taken { #expect(result.text.contains(name)) }
                #expect(store.actions.isEmpty, "\(tool.name) \(stray)")
            }
        }
    }

    @Test("An unknown tool is refused")
    func unknownTool() async {
        let result = await call("workspace_run_command")
        #expect(result.isError)
        #expect(result.text.contains("is not a tool of this server"))
    }
}
