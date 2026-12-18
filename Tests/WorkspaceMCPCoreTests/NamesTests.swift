import Foundation
import Testing

@testable import WorkspaceMCPCore

@Suite("Applications are named beside their bundle identifier")
struct NamesTests {

    private static let quits = [ToolCatalog.terminateName, ToolCatalog.forceTerminateName]

    @Test("A quit with another name than the present one is refused with both names and nothing is done", arguments: quits)
    func mismatch(tool: String) async {
        let store = Fixtures.store(running: [Fixtures.process("com.example.Music", 100, name: "Music")])
        let result = await call(
            tool, ["bundleIdentifier": "com.example.Music", "expected_name": "Podcasts", "confirm": true], store: store)
        #expect(result.isError)
        #expect(result.failure == "ToolError.nameMismatch")
        #expect(result.text.contains("'Music'") && result.text.contains("'Podcasts'"))
        #expect(result.objects == [TouchedObject(name: "Music", identifier: "com.example.Music")])
        #expect(store.actions.isEmpty, "\(store.log)")
    }

    @Test("Only letter case and surrounding spaces are ignored in the name", arguments: quits)
    func sameName(tool: String) async {
        for spelling in ["music", " MUSIC \n", "Music"] {
            let store = Fixtures.store(running: [Fixtures.process("com.example.Music", 100, name: "Music")])
            let result = await call(
                tool, ["bundleIdentifier": "com.example.Music", "expected_name": .string(spelling), "confirm": true],
                store: store)
            #expect(!result.isError, "\(spelling): \(result.text)")
            #expect(store.actions.count == 1, "\(spelling)")
        }
        for refused in ["Mus ic", "Músic", "Music 2"] {
            let store = Fixtures.store(running: [Fixtures.process("com.example.Music", 100, name: "Music")])
            let result = await call(
                tool, ["bundleIdentifier": "com.example.Music", "expected_name": .string(refused), "confirm": true],
                store: store)
            #expect(result.failure == "ToolError.nameMismatch", "\(refused)")
            #expect(store.actions.isEmpty, "\(refused)")
        }
    }

    @Test("Instances with different names are refused when any of them is not the one expected", arguments: quits)
    func severalNames(tool: String) async {
        let store = Fixtures.store(running: [
            Fixtures.process("com.example.Music", 100, name: "Music"),
            Fixtures.process("com.example.Music", 101, name: "Music Beta"),
        ])
        let result = await call(
            tool, ["bundleIdentifier": "com.example.Music", "expected_name": "Music", "confirm": true], store: store)
        #expect(result.failure == "ToolError.nameMismatch")
        #expect(result.text.contains("'Music Beta'"))
        #expect(store.actions.isEmpty)
    }

    @Test("An application that is not running is compared with its installed name, and nothing is done either way", arguments: quits)
    func notRunning(tool: String) async {
        let store = Fixtures.store()
        let right = await call(
            tool, ["bundleIdentifier": "com.example.Music", "expected_name": "Invented com.example.Music", "confirm": true],
            store: store)
        #expect(!right.isError)
        #expect(right.text.contains("is not running; nothing was done"))
        #expect(right.objects == [TouchedObject(name: "Invented com.example.Music", identifier: "com.example.Music")])
        let wrong = await call(
            tool, ["bundleIdentifier": "com.example.Music", "expected_name": "Other", "confirm": true], store: store)
        #expect(wrong.failure == "ToolError.nameMismatch")
        #expect(store.actions.isEmpty)
    }

    @Test("The name is checked after the allow-list, the host and the confirmation, and a missing one is a missing argument", arguments: quits)
    func order(tool: String) async {
        let store = Fixtures.store(running: [Fixtures.process("com.example.Music", 100)])
        let missing = await call(tool, ["bundleIdentifier": "com.example.Music", "confirm": true], store: store)
        #expect(missing.failure == "ToolError.missingArgument")
        let unconfirmed = await call(
            tool, ["bundleIdentifier": "com.example.Music", "expected_name": "Other", "confirm": false], store: store)
        #expect(unconfirmed.failure == "ToolError.confirmationRequired")
        let outside = await call(
            tool, ["bundleIdentifier": .string(Fixtures.outsider), "expected_name": "Other", "confirm": true], store: store)
        #expect(outside.failure == "ToolError.notAllowed")
        #expect(store.log.isEmpty, "A refusal that needs no state reads none: \(store.log)")
    }

    @Test("Every result names the application beside its identifier and reports it as the object touched")
    func objects() async throws {
        let store = Fixtures.store(running: [Fixtures.process("com.example.Music", 100, name: "Music")])
        let expected = TouchedObject(name: "Music", identifier: "com.example.Music")
        for (tool, extra) in [
            (ToolCatalog.activateName, [:]), (ToolCatalog.hideName, [:]), (ToolCatalog.unhideName, [:]),
            (ToolCatalog.openName, [:]),
        ] as [(String, [String: Value])] {
            let arguments: [String: Value] = ["bundleIdentifier": "com.example.Music"]
            let result = await call(tool, arguments.merging(extra) { current, _ in current }, store: store)
            #expect(!result.isError, "\(tool): \(result.text)")
            #expect(result.objects == [expected], Comment(rawValue: tool))
            #expect(result.text.contains("\"localizedName\":\"Music\""), Comment(rawValue: tool))
        }
        let quit = await call(
            ToolCatalog.terminateName,
            ["bundleIdentifier": "com.example.Music", "expected_name": "Music", "confirm": true], store: store,
            pause: FakePause(store: store))
        #expect(quit.objects == [expected])
        #expect(quit.text.contains("Music (com.example.Music) has exited."))
    }

    @Test("A launch names the application after it is running, and an idle row carries the installed name")
    func launchedName() async throws {
        let store = Fixtures.store()
        let opened = await call(ToolCatalog.openName, ["bundleIdentifier": "com.example.Music"], store: store)
        #expect(opened.objects == [TouchedObject(name: "Invented com.example.Music", identifier: "com.example.Music")])
        let listed = await call(ToolCatalog.listName, store: Fixtures.store())
        #expect(listed.objects.map(\.identifier) == Fixtures.allowed.bundleIdentifiers)
        #expect(listed.objects.map(\.name) == Fixtures.allowed.bundleIdentifiers.map { "Invented \($0)" })
    }

    @Test("The listing reports each application once, however many instances run")
    func listedOnce() async {
        let store = Fixtures.store(running: [
            Fixtures.process("com.example.Music", 100, name: "Music"), Fixtures.process("com.example.Music", 101, name: "Music"),
        ])
        let listed = await call(ToolCatalog.listName, store: store)
        #expect(listed.objects.filter { $0.identifier == "com.example.Music" }.count == 1)
    }

    @Test("A failure names the application it was about where it is known")
    func failures() async {
        let store = Fixtures.store(running: [Fixtures.process("com.example.Music", 100, name: "Music")])
        let notRunning = await call(ToolCatalog.activateName, ["bundleIdentifier": "com.example.Mail"], store: store)
        #expect(notRunning.failure == "ToolError.notRunning")
        #expect(notRunning.objects == [TouchedObject(name: "Invented com.example.Mail", identifier: "com.example.Mail")])
        let outsider: [String: Value] = ["bundleIdentifier": .string(Fixtures.outsider)]
        let outside = await call(ToolCatalog.openName, outsider, store: store)
        #expect(outside.failure == "ToolError.notAllowed")
        #expect(outside.objects == [TouchedObject(name: Fixtures.outsider, identifier: Fixtures.outsider)])
        let host = await call(
            ToolCatalog.terminateName,
            ["bundleIdentifier": "com.example.Music", "expected_name": "Music", "confirm": true], store: store,
            protectedIdentifiers: ["com.example.Music"])
        #expect(host.failure == "ToolError.protectedHost")
        #expect(host.objects == [TouchedObject(name: "com.example.Music", identifier: "com.example.Music")])
    }
}
