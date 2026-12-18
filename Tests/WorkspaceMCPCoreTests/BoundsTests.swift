import Foundation
import Testing

@testable import WorkspaceMCPCore

@Suite("Bounds")
struct BoundsTests {

    private static func crowded(applications: Int, instances: Int) -> (AllowList, FakeWorkspaceStore) {
        let identifiers = (0..<applications).map { "com.example.Application\(String(format: "%02d", $0))" }
        let store = FakeWorkspaceStore(installed: identifiers)
        var processIdentifier: Int32 = 1000
        for identifier in identifiers {
            for _ in 0..<instances {
                processIdentifier += 1
                store.add(
                    FakeProcess(
                        identifier: identifier, processIdentifier: processIdentifier,
                        localizedName: "Invented application with a name of ordinary width \(processIdentifier)"))
            }
        }
        return (AllowList(bundleIdentifiers: identifiers), store)
    }

    private func rows(_ text: String) throws -> [[String: Any]] {
        let start = try #require(text.firstIndex(of: "["))
        return try #require(try JSONSerialization.jsonObject(with: Data(text[start...].utf8)) as? [[String: Any]])
    }

    @Test("A call with no optional argument returns one usual page and says where the rest is")
    func firstPage() async throws {
        let (allowed, store) = Self.crowded(applications: 50, instances: 3)
        let result = await call(ToolCatalog.listName, store: store, allowList: .success(allowed))
        #expect(!result.isError)
        #expect(try rows(result.text).count == Configuration.defaultListLimit)
        #expect(result.text.hasPrefix("Showing 1–25 of 150 rows. Pass offset=25 for the next page."))
        #expect(result.text.utf16.count <= ToolStandard.usualPage + 2_000)
    }

    @Test("Pages chain: each starts where the last ended, and the last says that is all")
    func chaining() async throws {
        let (allowed, store) = Self.crowded(applications: 12, instances: 2)
        var seen: [Int] = []
        var offset = 0
        var last = ""
        while true {
            let result = await call(
                ToolCatalog.listName, ["limit": 10, "offset": .int(offset)], store: store, allowList: .success(allowed))
            let page = try rows(result.text)
            seen += page.compactMap { $0["processIdentifier"] as? Int }
            last = result.text
            if result.text.contains("That is all.") { break }
            offset += page.count
            #expect(result.text.contains("Pass offset=\(offset) for the next page."))
        }
        #expect(seen == Array(1001...1024))
        #expect(last.hasPrefix("Showing 21–24 of 24 rows. That is all."))
    }

    @Test("The largest page of the widest ordinary rows fits the longest result")
    func largestPage() async throws {
        let (allowed, store) = Self.crowded(applications: 50, instances: 4)
        let result = await call(
            ToolCatalog.listName, ["limit": .int(Configuration.listLimitRange.upperBound)], store: store,
            allowList: .success(allowed))
        #expect(result.text.utf16.count < ToolStandard.longestResult)
        #expect(!result.text.contains("Cut at"))
        #expect(try rows(result.text).count == Configuration.listLimitRange.upperBound)
    }

    @Test("A page whose rows are wider than ordinary holds fewer and still says where to resume")
    func wideRows() async throws {
        let (allowed, store) = Self.crowded(applications: 4, instances: 1)
        for index in 0..<4 {
            store.state.withLock { $0.processes[index].localizedName = String(repeating: "w", count: 30_000) }
        }
        let result = await call(ToolCatalog.listName, ["limit": 4], store: store, allowList: .success(allowed))
        #expect(result.text.utf16.count <= ToolStandard.longestResult)
        #expect(!result.text.contains("Cut at"))
        #expect(result.text.contains("Pass offset="))
    }

    @Test("A limit or an offset outside its range is moved and the result says which was used")
    func clamps() async {
        let (allowed, store) = Self.crowded(applications: 3, instances: 1)
        let high = await call(ToolCatalog.listName, ["limit": 9999], store: store, allowList: .success(allowed))
        #expect(high.text.hasPrefix("limit=9999 is outside 1–50; 50 was used."))
        let low = await call(ToolCatalog.listName, ["limit": 0, "offset": -5], store: store, allowList: .success(allowed))
        #expect(low.text.contains("limit=0 is outside 1–50; 1 was used."))
        #expect(low.text.contains("offset=-5 is outside 0–10000000; 0 was used."))
        let past = await call(ToolCatalog.listName, ["offset": 99], store: store, allowList: .success(allowed))
        #expect(past.text.contains("Showing 0 of 3 rows: offset=99 is past the end. That is all."))
    }

    @Test("A wait outside its range is moved to the nearest value for both opening and quitting")
    func waitsAreClamped() async {
        let store = Fixtures.store()
        let open = await call(
            ToolCatalog.openName, ["bundleIdentifier": "com.example.Music", "wait_seconds": -3], store: store)
        #expect(open.text.contains("wait_seconds=-3 is outside 0–60; 0 was used."))
        let quit = await call(
            ToolCatalog.terminateName,
            ["bundleIdentifier": "com.example.Music", "expected_name": "Invented com.example.Music", "confirm": true, "wait_seconds": 61], store: store)
        #expect(quit.text.contains("wait_seconds=61 is outside 0–60; 60 was used."))
    }

    @Test("An open that waits for a launch never waits past the maximum")
    func launchWaitIsBounded() async {
        let store = Fixtures.store()
        store.setLaunch("com.example.Music", FakeLaunch(finishesAfterTicks: nil))
        let pause = FakePause(store: store)
        _ = await call(
            ToolCatalog.openName, ["bundleIdentifier": "com.example.Music", "wait_seconds": 100_000], store: store,
            pause: pause)
        #expect(pause.total == .seconds(Configuration.launchWaitRange.upperBound))
    }

    @Test("The waits ask for the running applications again each time, never one object")
    func waitsAskAgain() async {
        var process = Fixtures.process("com.example.Music", 100)
        process.quitDelayTicks = 4
        let store = Fixtures.store(running: [process])
        _ = await call(
            ToolCatalog.terminateName, ["bundleIdentifier": "com.example.Music", "expected_name": "Invented com.example.Music", "confirm": true], store: store,
            pause: FakePause(store: store))
        #expect(store.log.filter { $0.hasPrefix("running:") }.count >= 6)
    }

    @Test("An error is within the longest error, and echoes a caller's text clipped")
    func errors() async {
        let result = await call(ToolCatalog.openName, ["bundleIdentifier": .string(String(repeating: "x", count: 100_000))])
        #expect(result.isError)
        #expect(result.text.utf16.count <= ToolStandard.longestError)
        #expect(result.text.count < 1000)
        let stray = await call(ToolCatalog.listName, [String(repeating: "y", count: 100_000): 1])
        #expect(stray.text.count < 1000)
    }
}
