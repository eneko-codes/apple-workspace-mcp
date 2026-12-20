import Foundation
import Testing

@testable import WorkspaceMCPCore

@Suite("Workspace tools")
struct WorkspaceToolsTests {

    private func json(_ text: String) throws -> [String: Any] {
        let start = try #require(text.firstIndex(of: "{"))
        let data = Data(text[start...].utf8)
        return try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    private func applications(_ text: String) throws -> [[String: Any]] {
        try #require(try json(text)["applications"] as? [[String: Any]])
    }

    @Test("Status lists the allow-list with what is installed, the protected host and the bounds")
    func status() async throws {
        let store = Fixtures.store()
        store.state.withLock { $0.installed["com.example.Mail"] = nil }
        let result = await call(ToolCatalog.statusName, store: store)
        #expect(!result.isError)
        let fields = try json(result.text)
        #expect(fields["isSandboxed"] as? Bool == false)
        #expect(fields["version"] as? String == WorkspaceMCPServer.version)
        #expect(fields["protectedFromQuitting"] as? [String] == [Fixtures.host])
        let entries = try #require(fields["allowList"] as? [[String: Any]])
        #expect(entries.map { $0["bundleIdentifier"] as? String } == Fixtures.allowed.bundleIdentifiers)
        #expect(entries.map { $0["isInstalled"] as? Bool } == [true, false, true])
        #expect(entries[1]["bundleURL"] is NSNull)
        let bounds = try #require(fields["bounds"] as? [String: Any])
        #expect((bounds["callTimeoutSeconds"] as? Int) == Int(Configuration.callTimeout.components.seconds))
        #expect(!store.log.contains { $0.hasPrefix("open:") || $0.contains("terminate") })
    }

    @Test("Status reports a malformed allow-list and every other tool refuses with it")
    func configurationError() async throws {
        let failure = Result<AllowList, ConfigurationError>.failure(.notABundleIdentifier("Music"))
        let status = await call(ToolCatalog.statusName, allowList: failure)
        #expect(!status.isError)
        #expect(status.text.contains("not a bundle identifier"))
        for tool in ToolCatalog.all().map(\.name) where tool != ToolCatalog.statusName {
            let store = Fixtures.store(running: [Fixtures.process("com.example.Music", 100)])
            let taken = Set((ToolCatalog.all().first { $0.name == tool }?.inputSchema.objectValue?["properties"]?.objectValue ?? [:]).keys)
            var arguments: [String: Value] = ["bundleIdentifier": "com.example.Music", "expected_name": "Invented com.example.Music", "confirm": true]
            arguments = arguments.filter { taken.contains($0.key) }
            let result = await call(tool, arguments, store: store, allowList: failure)
            #expect(result.isError, "\(tool)")
            #expect(result.text.contains("not a bundle identifier"), "\(tool)")
            #expect(!store.log.contains { $0.contains("terminate") || $0.hasPrefix("open:") }, "\(tool)")
        }
    }

    @Test("The list holds the allowed applications only, running or not, in allow-list order")
    func list() async throws {
        let store = Fixtures.store(running: [
            Fixtures.process("com.example.Notes", 300), Fixtures.process("com.example.Music", 200),
            Fixtures.process("com.example.Music", 150), Fixtures.process(Fixtures.outsider, 400),
            Fixtures.process(Fixtures.host, 500),
        ])
        let result = await call(ToolCatalog.listName, store: store)
        #expect(!result.isError)
        #expect(!result.text.contains(Fixtures.outsider))
        #expect(!result.text.contains(Fixtures.host))
        #expect(result.text.contains(Configuration.notRunningMeaning))
        let text = result.text
        let rows = try #require(
            try JSONSerialization.jsonObject(with: Data(text[text.firstIndex(of: "[")!...].utf8)) as? [[String: Any]])
        #expect(rows.map { $0["bundleIdentifier"] as? String } == [
            "com.example.Music", "com.example.Music", "com.example.Mail", "com.example.Notes",
        ])
        #expect(rows.map { $0["processIdentifier"] as? Int } == [150, 200, nil, 300])
        #expect(rows.map { $0["isRunning"] as? Bool } == [true, true, false, true])
        let idle = rows[2]
        #expect(idle["localizedName"] as? String == "Invented com.example.Mail")
        #expect((idle["bundleURL"] as? String) == "/Applications/com.example.Mail.app")
        #expect(Set(rows[0].keys) == [
            "localizedName", "bundleIdentifier", "bundleURL", "isRunning", "processIdentifier", "launchDate",
            "isActive", "isHidden", "isFinishedLaunching", "activationPolicy",
        ])
    }

    @Test("A list with no idle row does not carry the notice about untracked applications")
    func listWithoutIdleRows() async {
        let store = Fixtures.store(running: Fixtures.allowed.bundleIdentifiers.enumerated().map {
            Fixtures.process($0.element, Int32(100 + $0.offset))
        })
        let result = await call(ToolCatalog.listName, store: store)
        #expect(!result.text.contains(Configuration.notRunningMeaning))
    }

    @Test("Opening an application that is not running launches it quietly and waits for it")
    func open() async throws {
        let store = Fixtures.store()
        let pause = FakePause(store: store)
        store.setLaunch("com.example.Music", FakeLaunch(finishesAfterTicks: 3))
        let result = await call(
            ToolCatalog.openName, ["bundleIdentifier": "com.example.Music"], store: store, pause: pause)
        #expect(!result.isError)
        #expect(store.log.contains("open:com.example.Music activates=false hides=false"))
        #expect(pause.count == 3)
        #expect(pause.total == Configuration.pollInterval * 3)
        let fields = try json(result.text)
        #expect(fields["outcome"] as? String == "launched")
        #expect(fields["isFinishedLaunching"] as? Bool == true)
        #expect(try applications(result.text).count == 1)
        #expect(result.text.contains("reports isFinishedLaunching"))
    }

    @Test("Activates and hides are passed to the launch")
    func openOptions() async {
        let store = Fixtures.store()
        _ = await call(ToolCatalog.openName, ["bundleIdentifier": "com.example.Music", "activates": true], store: store)
        let hidden = Fixtures.store()
        _ = await call(ToolCatalog.openName, ["bundleIdentifier": "com.example.Music", "hides": true], store: hidden)
        #expect(store.log.contains("open:com.example.Music activates=true hides=false"))
        #expect(hidden.log.contains("open:com.example.Music activates=false hides=true"))
        let both = await call(
            ToolCatalog.openName, ["bundleIdentifier": "com.example.Music", "activates": true, "hides": true])
        #expect(both.isError)
        #expect(both.text.contains("cannot both be true"))
    }

    @Test("An application that never reports isFinishedLaunching is waited for no longer than asked")
    func openNeverFinishes() async throws {
        let store = Fixtures.store()
        store.setLaunch("com.example.Music", FakeLaunch(finishesAfterTicks: nil))
        let pause = FakePause(store: store)
        let result = await call(
            ToolCatalog.openName, ["bundleIdentifier": "com.example.Music", "wait_seconds": 2], store: store,
            pause: pause)
        #expect(!result.isError)
        #expect(pause.total == .seconds(2))
        #expect(result.text.contains("isFinishedLaunching is still false after 2 seconds"))
        #expect(try json(result.text)["isFinishedLaunching"] as? Bool == false)
    }

    @Test("A wait of 0 seconds returns at once")
    func openWithoutWaiting() async {
        let store = Fixtures.store()
        store.setLaunch("com.example.Music", FakeLaunch(finishesAfterTicks: nil))
        let pause = FakePause(store: store)
        let result = await call(
            ToolCatalog.openName, ["bundleIdentifier": "com.example.Music", "wait_seconds": 0], store: store,
            pause: pause)
        #expect(!result.isError)
        #expect(pause.count == 0)
    }

    @Test("A launch that shows no instance says so")
    func openUntracked() async {
        let store = Fixtures.store()
        store.setLaunch("com.example.Music", FakeLaunch(untracked: true))
        let result = await call(
            ToolCatalog.openName, ["bundleIdentifier": "com.example.Music", "wait_seconds": 1], store: store)
        #expect(result.text.contains("shows no instance after 1 seconds"))
    }

    @Test("An application that is already running is not launched and nothing changes")
    func openAlreadyRunning() async throws {
        let store = Fixtures.store(running: [Fixtures.process("com.example.Music", 100)])
        let result = await call(ToolCatalog.openName, ["bundleIdentifier": "com.example.Music"], store: store)
        #expect(!result.isError)
        #expect(result.text.contains("already running; nothing was launched"))
        #expect(try json(result.text)["outcome"] as? String == "alreadyRunning")
        #expect(!store.log.contains { $0.hasPrefix("open:") || $0.hasPrefix("activate") })
        #expect(try applications(result.text).first?["isActive"] as? Bool == false)
    }

    @Test("Already running with activates=true activates it, and hides is said not to apply")
    func openAlreadyRunningActivates() async throws {
        let store = Fixtures.store(running: [Fixtures.process("com.example.Music", 100)])
        let result = await call(
            ToolCatalog.openName, ["bundleIdentifier": "com.example.Music", "activates": true], store: store)
        #expect(store.log.contains("activate allWindows=false:100"))
        #expect(try applications(result.text).first?["isActive"] as? Bool == true)
        #expect(!store.log.contains { $0.hasPrefix("open:") })

        let hidden = await call(
            ToolCatalog.openName, ["bundleIdentifier": "com.example.Music", "hides": true],
            store: Fixtures.store(running: [Fixtures.process("com.example.Music", 100)]))
        #expect(hidden.text.contains("hides applies to a launch, so it was not applied"))
    }

    @Test("Several instances running: open with activates=true is refused, open without it only reports")
    func openSeveralInstances() async throws {
        let running = [Fixtures.process("com.example.Music", 100), Fixtures.process("com.example.Music", 101)]
        let store = Fixtures.store(running: running)
        let refused = await call(
            ToolCatalog.openName, ["bundleIdentifier": "com.example.Music", "activates": true], store: store)
        #expect(refused.isError)
        #expect(refused.text.contains("2 instances"))
        #expect(!store.log.contains { $0.hasPrefix("activate") })
        let reported = await call(ToolCatalog.openName, ["bundleIdentifier": "com.example.Music"], store: store)
        #expect(!reported.isError)
        #expect(try applications(reported.text).count == 2)
    }

    @Test("An allowed application that is not installed is refused before any launch")
    func openNotInstalled() async {
        let store = Fixtures.store()
        store.state.withLock { $0.installed["com.example.Music"] = nil }
        let result = await call(ToolCatalog.openName, ["bundleIdentifier": "com.example.Music"], store: store)
        #expect(result.isError)
        #expect(result.text.contains("no installed application"))
        #expect(!store.log.contains { $0.hasPrefix("open:") })
    }

    @Test("A launch AppKit refuses is an error that quotes AppKit's reason, clipped")
    func openFails() async {
        let store = Fixtures.store()
        store.setLaunch("com.example.Music", FakeLaunch(failure: String(repeating: "x", count: 1000)))
        let result = await call(ToolCatalog.openName, ["bundleIdentifier": "com.example.Music"], store: store)
        #expect(result.isError)
        #expect(result.text.hasPrefix("Opening Invented com.example.Music (com.example.Music) failed: xxx"))
        #expect(result.text.count < 400)
        #expect(result.text.hasSuffix("x…"))
    }

    @Test("Activate asks AppKit once and reports what it reads afterwards")
    func activate() async throws {
        let store = Fixtures.store(running: [Fixtures.process("com.example.Music", 100)])
        let result = await call(
            ToolCatalog.activateName, ["bundleIdentifier": "com.example.Music", "activateAllWindows": true], store: store)
        #expect(!result.isError)
        #expect(store.log.filter { $0.hasPrefix("activate") } == ["activate allWindows=true:100"])
        #expect(try json(result.text)["requestAccepted"] as? Bool == true)
        #expect(result.text.contains("frontmost"))
    }

    @Test("An activation macOS does not carry out is reported as it reads")
    func activateDeclined() async throws {
        var process = Fixtures.process("com.example.Music", 100)
        process.activationWorks = false
        let store = Fixtures.store(running: [process])
        let pause = FakePause(store: store)
        let result = await call(
            ToolCatalog.activateName, ["bundleIdentifier": "com.example.Music"], store: store, pause: pause)
        #expect(!result.isError)
        #expect(result.text.contains("isActive is still false after 3 seconds"))
        #expect(pause.total == Configuration.settleWait)
        #expect(try applications(result.text).first?["isActive"] as? Bool == false)
    }

    @Test("Activate refuses an application that is not running and one with several instances")
    func activateRefusals() async {
        let none = await call(ToolCatalog.activateName, ["bundleIdentifier": "com.example.Music"])
        #expect(none.isError)
        #expect(none.text.contains("is not running"))
        let store = Fixtures.store(running: [Fixtures.process("com.example.Music", 100), Fixtures.process("com.example.Music", 101)])
        let several = await call(ToolCatalog.activateName, ["bundleIdentifier": "com.example.Music"], store: store)
        #expect(several.isError)
        #expect(several.text.contains("2 instances"))
        #expect(!store.log.contains { $0.hasPrefix("activate") })
    }

    @Test("Hide and unhide address every instance")
    func hideAndUnhide() async throws {
        let store = Fixtures.store(running: [Fixtures.process("com.example.Music", 100), Fixtures.process("com.example.Music", 101)])
        let hidden = await call(ToolCatalog.hideName, ["bundleIdentifier": "com.example.Music"], store: store)
        #expect(store.log.filter { $0.hasPrefix("hide") } == ["hide:100", "hide:101"])
        #expect(hidden.text.contains("2 instances of Invented com.example.Music (com.example.Music) are running; the request went to every one"))
        #expect(try applications(hidden.text).allSatisfy { $0["isHidden"] as? Bool == true })
        let shown = await call(ToolCatalog.unhideName, ["bundleIdentifier": "com.example.Music"], store: store)
        #expect(store.log.filter { $0.hasPrefix("unhide") } == ["unhide:100", "unhide:101"])
        #expect(try applications(shown.text).allSatisfy { $0["isHidden"] as? Bool == false })
    }

    @Test("An application that cannot be hidden is reported as it reads")
    func hideDoesNotTake() async {
        var process = Fixtures.process("com.example.Music", 100)
        process.hidingWorks = false
        let store = Fixtures.store(running: [process])
        let result = await call(ToolCatalog.hideName, ["bundleIdentifier": "com.example.Music"], store: store)
        #expect(!result.isError)
        #expect(result.text.contains("isHidden does not show Invented com.example.Music (com.example.Music) hidden after 3 seconds"))
    }

    @Test("Hide and unhide refuse an application that is not running")
    func hideNotRunning() async {
        for tool in [ToolCatalog.hideName, ToolCatalog.unhideName] {
            let store = Fixtures.store()
            let result = await call(tool, ["bundleIdentifier": "com.example.Music"], store: store)
            #expect(result.isError, "\(tool)")
            #expect(!store.log.contains { $0.hasPrefix("hide") || $0.hasPrefix("unhide") })
        }
    }

    @Test("A normal quit that is obeyed says the application has exited")
    func terminate() async throws {
        var process = Fixtures.process("com.example.Music", 100)
        process.quitDelayTicks = 2
        let store = Fixtures.store(running: [process])
        let pause = FakePause(store: store)
        let result = await call(
            ToolCatalog.terminateName, ["bundleIdentifier": "com.example.Music", "expected_name": "Invented com.example.Music", "confirm": true], store: store,
            pause: pause)
        #expect(!result.isError)
        #expect(store.log.contains("terminate:100"))
        #expect(!store.log.contains { $0.hasPrefix("forceTerminate") })
        let fields = try json(result.text)
        #expect(fields["hasExited"] as? Bool == true)
        #expect(fields["requestsSent"] as? [Bool] == [true])
        #expect(pause.count == 2)
        #expect(result.text.contains("Invented com.example.Music (com.example.Music) has exited."))
    }

    @Test("An application that does not quit is still running when the wait ends, and nothing is forced")
    func terminateStubborn() async throws {
        var process = Fixtures.process("com.example.Music", 100)
        process.quitsPolitely = false
        let store = Fixtures.store(running: [process])
        let pause = FakePause(store: store)
        let result = await call(
            ToolCatalog.terminateName, ["bundleIdentifier": "com.example.Music", "expected_name": "Invented com.example.Music", "confirm": true, "wait_seconds": 5],
            store: store, pause: pause)
        #expect(!result.isError)
        #expect(pause.total == .seconds(5))
        #expect(!store.log.contains { $0.hasPrefix("forceTerminate") })
        #expect(store.log.filter { $0.hasPrefix("terminate") } == ["terminate:100"])
        let fields = try json(result.text)
        #expect(fields["hasExited"] as? Bool == false)
        #expect(try applications(result.text).count == 1)
        #expect(result.text.contains("is still running after 5 seconds (1 instance)"))
        #expect(result.text.contains("unsaved changes"))
        #expect(result.text.contains("nothing was forced"))
    }

    @Test("The wait of a quit is bounded by the maximum, however long it is asked to be")
    func terminateWaitIsBounded() async {
        var process = Fixtures.process("com.example.Music", 100)
        process.quitsPolitely = false
        let store = Fixtures.store(running: [process])
        let pause = FakePause(store: store)
        let result = await call(
            ToolCatalog.terminateName, ["bundleIdentifier": "com.example.Music", "expected_name": "Invented com.example.Music", "confirm": true, "wait_seconds": 100_000],
            store: store, pause: pause)
        #expect(pause.total == .seconds(Configuration.quitWaitRange.upperBound))
        #expect(result.text.contains("wait_seconds=100000 is outside 0–60; 60 was used."))
    }

    @Test("A quit with wait_seconds=0 sends the request and returns at once")
    func terminateWithoutWaiting() async throws {
        var process = Fixtures.process("com.example.Music", 100)
        process.quitDelayTicks = 5
        let store = Fixtures.store(running: [process])
        let pause = FakePause(store: store)
        let result = await call(
            ToolCatalog.terminateName, ["bundleIdentifier": "com.example.Music", "expected_name": "Invented com.example.Music", "confirm": true, "wait_seconds": 0],
            store: store, pause: pause)
        #expect(pause.count == 0)
        #expect(try json(result.text)["hasExited"] as? Bool == false)
    }

    @Test("A quit addresses every instance and says so")
    func terminateSeveralInstances() async throws {
        let store = Fixtures.store(running: [Fixtures.process("com.example.Music", 100), Fixtures.process("com.example.Music", 101)])
        let result = await call(
            ToolCatalog.terminateName, ["bundleIdentifier": "com.example.Music", "expected_name": "Invented com.example.Music", "confirm": true], store: store,
            pause: FakePause(store: store))
        #expect(store.log.filter { $0.hasPrefix("terminate") } == ["terminate:100", "terminate:101"])
        #expect(result.text.contains("2 instances of Invented com.example.Music (com.example.Music) were running; the request went to every one"))
        #expect(try json(result.text)["hasExited"] as? Bool == true)
    }

    @Test("A quit of an application that is not running does nothing and says so")
    func terminateNotRunning() async throws {
        let store = Fixtures.store()
        let result = await call(
            ToolCatalog.terminateName, ["bundleIdentifier": "com.example.Music", "expected_name": "Invented com.example.Music", "confirm": true], store: store)
        #expect(!result.isError)
        #expect(result.text.contains("is not running; nothing was done"))
        #expect(!store.log.contains { $0.hasPrefix("terminate") })
    }

    @Test("A force quit without confirm says its unsaved changes are lost and quits nothing")
    func forceTerminateAsksConfirmation() async {
        let store = Fixtures.store(running: [Fixtures.process("com.example.Music", 100)])
        let result = await call(
            ToolCatalog.forceTerminateName,
            ["bundleIdentifier": "com.example.Music", "expected_name": "Invented com.example.Music"], store: store)
        #expect(result.isError)
        #expect(result.text.contains("unsaved changes are lost"))
        #expect(!store.log.contains { $0.contains("erminate") })
    }

    @Test("A force quit ends the application and says its unsaved changes are lost")
    func forceTerminate() async throws {
        var process = Fixtures.process("com.example.Music", 100)
        process.quitsPolitely = false
        let store = Fixtures.store(running: [process])
        let result = await call(
            ToolCatalog.forceTerminateName, ["bundleIdentifier": "com.example.Music", "expected_name": "Invented com.example.Music", "confirm": true], store: store,
            pause: FakePause(store: store))
        #expect(!result.isError)
        #expect(store.log.filter { $0.contains("erminate") } == ["forceTerminate:100"])
        #expect(try json(result.text)["hasExited"] as? Bool == true)
    }

    @Test("A force quit that has not taken effect says it may still be ending")
    func forceTerminateLate() async {
        let store = Fixtures.store(running: [Fixtures.process("com.example.Music", 100)])
        store.state.withLock { $0.processes[0].forceQuitDelayTicks = 1_000_000 }
        let result = await call(
            ToolCatalog.forceTerminateName,
            ["bundleIdentifier": "com.example.Music", "expected_name": "Invented com.example.Music", "confirm": true, "wait_seconds": 1], store: store,
            pause: FakePause(store: store))
        #expect(result.text.contains("forceTerminate() was sent, but Invented com.example.Music (com.example.Music) is still running after 1 seconds (1 instance)"))
    }

    @Test("A quit AppKit does not send is reported")
    func requestNotSent() async {
        let store = Fixtures.store(running: [Fixtures.process("com.example.Music", 100)])
        let racing = RacingStore(store: store)
        let tools = WorkspaceTools(
            store: racing, allowList: .success(Fixtures.allowed), protectedIdentifiers: [], pause: FakePause(store: store))
        let output = await tools.handle(
            ToolCall(name: ToolCatalog.terminateName, arguments: ["bundleIdentifier": "com.example.Music", "expected_name": "Invented com.example.Music", "confirm": true]))
        #expect(output.text.contains("AppKit did not send the request to 1 of 1 instances"))
    }

    @Test("An abandoned call says whether the change may still happen")
    func timeouts() async {
        let store = Fixtures.store(running: [Fixtures.process("com.example.Music", 100)])
        store.state.withLock { $0.processes[0].quitsPolitely = false }
        let write = await call(
            ToolCatalog.terminateName, ["bundleIdentifier": "com.example.Music", "expected_name": "Invented com.example.Music", "confirm": true], store: store,
            pause: HangingPause(), timeout: .milliseconds(200))
        #expect(write.isError)
        #expect(write.text.contains("did not finish within 0 seconds"))
        #expect(write.text.contains("may still have happened"))
        let read = await call(
            ToolCatalog.statusName, store: BlockingStore(), timeout: .milliseconds(200))
        #expect(read.isError)
        #expect(read.text.contains("Nothing was changed"))
    }

    @Test("Wrong types are refused with the form expected")
    func wrongTypes() async {
        let cases: [(String, [String: Value], String)] = [
            (ToolCatalog.openName, ["bundleIdentifier": 3], "text was expected"),
            (ToolCatalog.openName, ["bundleIdentifier": "com.example.Music", "activates": "yes"], "true or false was expected"),
            (ToolCatalog.openName, ["bundleIdentifier": "com.example.Music", "wait_seconds": "ten"], "a whole number was expected"),
            (ToolCatalog.listName, ["limit": 1.5], "a whole number was expected"),
            (ToolCatalog.terminateName, ["bundleIdentifier": "com.example.Music", "expected_name": "Invented com.example.Music", "confirm": "true"], "true or false was expected"),
            (ToolCatalog.openName, [:], "Missing required argument 'bundleIdentifier'"),
            (ToolCatalog.openName, ["bundleIdentifier": "  "], "Missing required argument 'bundleIdentifier'"),
        ]
        for (tool, arguments, expected) in cases {
            let store = Fixtures.store()
            let result = await call(tool, arguments, store: store)
            #expect(result.isError, "\(tool) \(arguments)")
            #expect(result.text.contains(expected), "\(tool) \(arguments): \(result.text)")
            #expect(!store.log.contains { $0.hasPrefix("open:") || $0.contains("erminate") })
        }
    }
}

private struct RacingStore: WorkspaceStore {
    let store: FakeWorkspaceStore

    func applicationURL(bundleIdentifier: String) -> URL? { store.applicationURL(bundleIdentifier: bundleIdentifier) }

    func localizedName(bundleIdentifier: String) -> String? { store.localizedName(bundleIdentifier: bundleIdentifier) }

    func runningApplications(bundleIdentifier: String) -> [any RunningApplication] {
        store.runningApplications(bundleIdentifier: bundleIdentifier).map { Declining(application: $0) }
    }

    func openApplication(bundleIdentifier: String, activates: Bool, hides: Bool) async throws(WorkspaceStoreError) {
        try await store.openApplication(bundleIdentifier: bundleIdentifier, activates: activates, hides: hides)
    }

    struct Declining: RunningApplication {
        let application: any RunningApplication
        var state: ApplicationState { application.state }
        func activate(allWindows: Bool) -> Bool { false }
        func hide() -> Bool { false }
        func unhide() -> Bool { false }
        func terminate() -> Bool { _ = application.terminate(); return false }
        func forceTerminate() -> Bool { false }
    }
}

private struct BlockingStore: WorkspaceStore {
    func applicationURL(bundleIdentifier: String) -> URL? {
        Thread.sleep(forTimeInterval: 2)
        return nil
    }

    func localizedName(bundleIdentifier: String) -> String? { nil }

    func runningApplications(bundleIdentifier: String) -> [any RunningApplication] { [] }

    func openApplication(bundleIdentifier: String, activates: Bool, hides: Bool) async throws(WorkspaceStoreError) {}
}
