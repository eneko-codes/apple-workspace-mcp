import Foundation
import Synchronization

@testable import WorkspaceMCPCore

struct FakeProcess: Sendable {
    var identifier: String
    var processIdentifier: Int32
    var localizedName: String
    var isActive = false
    var isHidden = false
    var isFinishedLaunching = true
    var activationPolicy = "regular"
    var quitsPolitely = true
    var quitDelayTicks = 0
    var forceQuitDelayTicks = 0
    var activationWorks = true
    var hidingWorks = true
    var exitTick: Int?
}

struct FakeLaunch: Sendable {
    var finishesAfterTicks: Int? = 0
    var failure: String?
    var untracked = false
    var activationPolicy = "regular"
}

final class FakeWorkspaceStore: WorkspaceStore, Sendable {

    struct State: Sendable {
        var installed: [String: URL] = [:]
        var processes: [FakeProcess] = []
        var launches: [String: FakeLaunch] = [:]
        var tick = 0
        var log: [String] = []
        var nextProcessIdentifier: Int32 = 5000
        var launchTicks: [Int32: Int] = [:]
    }

    let state: Mutex<State>

    init(installed: [String] = [], processes: [FakeProcess] = []) {
        var initial = State()
        for identifier in installed {
            initial.installed[identifier] = URL(fileURLWithPath: "/Applications/\(identifier).app")
        }
        initial.processes = processes
        state = Mutex(initial)
    }

    var log: [String] { state.withLock { $0.log } }
    var actions: [String] { log.filter { !$0.hasPrefix("running:") && !$0.hasPrefix("url:") } }
    var tick: Int { state.withLock { $0.tick } }

    func install(_ identifier: String) {
        state.withLock { $0.installed[identifier] = URL(fileURLWithPath: "/Applications/\(identifier).app") }
    }

    func setLaunch(_ identifier: String, _ launch: FakeLaunch) {
        state.withLock { $0.launches[identifier] = launch }
    }

    func add(_ process: FakeProcess) {
        state.withLock { $0.processes.append(process) }
    }

    func advance() {
        state.withLock { state in
            state.tick += 1
            let now = state.tick
            state.processes.removeAll { $0.exitTick.map { $0 <= now } ?? false }
            for index in state.processes.indices {
                if let due = state.launchTicks[state.processes[index].processIdentifier], due <= now {
                    state.processes[index].isFinishedLaunching = true
                    state.launchTicks[state.processes[index].processIdentifier] = nil
                }
            }
        }
    }

    func applicationURL(bundleIdentifier: String) -> URL? {
        state.withLock { state in
            state.log.append("url:\(bundleIdentifier)")
            return state.installed.first { AllowList.isSameIdentifier($0.key, bundleIdentifier) }?.value
        }
    }

    func localizedName(bundleIdentifier: String) -> String? {
        state.withLock { state in
            state.installed.keys.contains { AllowList.isSameIdentifier($0, bundleIdentifier) }
                ? "Invented \(bundleIdentifier)" : nil
        }
    }

    func runningApplications(bundleIdentifier: String) -> [any RunningApplication] {
        state.withLock { state in
            state.log.append("running:\(bundleIdentifier)")
            return state.processes.filter { AllowList.isSameIdentifier($0.identifier, bundleIdentifier) }
                .map { FakeRunningApplication(store: self, processIdentifier: $0.processIdentifier) }
        }
    }

    func openApplication(bundleIdentifier: String, activates: Bool, hides: Bool) async throws(WorkspaceStoreError) {
        let outcome: Result<Void, WorkspaceStoreError> = state.withLock { state in
            state.log.append("open:\(bundleIdentifier) activates=\(activates) hides=\(hides)")
            guard state.installed.keys.contains(where: { AllowList.isSameIdentifier($0, bundleIdentifier) }) else {
                return .failure(.notInstalled)
            }
            let launch = state.launches[bundleIdentifier] ?? FakeLaunch()
            if let failure = launch.failure { return .failure(.launchFailed(failure)) }
            if launch.untracked { return .success(()) }
            state.nextProcessIdentifier += 1
            let pid = state.nextProcessIdentifier
            var process = FakeProcess(
                identifier: bundleIdentifier, processIdentifier: pid, localizedName: "Invented \(bundleIdentifier)")
            process.isActive = activates
            process.isHidden = hides
            process.activationPolicy = launch.activationPolicy
            if let ticks = launch.finishesAfterTicks, ticks > 0 {
                process.isFinishedLaunching = false
                state.launchTicks[pid] = state.tick + ticks
            } else if launch.finishesAfterTicks == nil {
                process.isFinishedLaunching = false
            }
            state.processes.append(process)
            return .success(())
        }
        try outcome.get()
    }

    fileprivate func snapshot(_ processIdentifier: Int32) -> FakeProcess? {
        state.withLock { state in state.processes.first { $0.processIdentifier == processIdentifier } }
    }

    fileprivate func act(_ processIdentifier: Int32, _ name: String, _ change: (inout FakeProcess, Int) -> Bool) -> Bool {
        state.withLock { state in
            state.log.append("\(name):\(processIdentifier)")
            guard let index = state.processes.firstIndex(where: { $0.processIdentifier == processIdentifier }) else {
                return false
            }
            return change(&state.processes[index], state.tick)
        }
    }
}

struct FakeRunningApplication: RunningApplication {
    let store: FakeWorkspaceStore
    let processIdentifier: Int32

    var state: ApplicationState {
        let process = store.snapshot(processIdentifier)
        return ApplicationState(
            localizedName: process?.localizedName, bundleIdentifier: process?.identifier ?? "",
            bundleURL: process.map { "/Applications/\($0.identifier).app" }, processIdentifier: processIdentifier,
            launchDate: Date(timeIntervalSince1970: 1_700_000_000), isActive: process?.isActive ?? false,
            isHidden: process?.isHidden ?? false, isFinishedLaunching: process?.isFinishedLaunching ?? false,
            activationPolicy: process?.activationPolicy ?? "regular")
    }

    func activate(allWindows: Bool) -> Bool {
        store.act(processIdentifier, "activate allWindows=\(allWindows)") { process, _ in
            if process.activationWorks { process.isActive = true }
            return true
        }
    }

    func hide() -> Bool {
        store.act(processIdentifier, "hide") { process, _ in
            if process.hidingWorks { process.isHidden = true }
            return true
        }
    }

    func unhide() -> Bool {
        store.act(processIdentifier, "unhide") { process, _ in
            if process.hidingWorks { process.isHidden = false }
            return true
        }
    }

    func terminate() -> Bool {
        store.act(processIdentifier, "terminate") { process, tick in
            if process.quitsPolitely { process.exitTick = tick + process.quitDelayTicks }
            return true
        }
    }

    func forceTerminate() -> Bool {
        store.act(processIdentifier, "forceTerminate") { process, tick in
            process.exitTick = tick + process.forceQuitDelayTicks
            return true
        }
    }
}

final class FakePause: Pause, Sendable {
    private let slept = Mutex<[Duration]>([])
    private let store: FakeWorkspaceStore?

    init(store: FakeWorkspaceStore? = nil) {
        self.store = store
    }

    var total: Duration { slept.withLock { $0.reduce(.zero, +) } }
    var count: Int { slept.withLock { $0.count } }

    func sleep(for duration: Duration) async throws {
        slept.withLock { $0.append(duration) }
        store?.advance()
    }
}

struct HangingPause: Pause {
    func sleep(for duration: Duration) async throws {
        try await Task.sleep(for: .seconds(3600))
    }
}

struct ToolResult {
    var text: String
    var isError: Bool
    var objects: [TouchedObject] = []
    var count = 0
    var failure: String?
}

enum Fixtures {
    static let allowed = AllowList(bundleIdentifiers: ["com.example.Music", "com.example.Mail", "com.example.Notes"])
    static let host = "com.example.Host"
    static let outsider = "com.example.Outsider"

    static func process(
        _ identifier: String, _ processIdentifier: Int32, name: String? = nil
    ) -> FakeProcess {
        FakeProcess(
            identifier: identifier, processIdentifier: processIdentifier,
            localizedName: name ?? "Invented \(identifier)")
    }

    static func store(running: [FakeProcess] = []) -> FakeWorkspaceStore {
        FakeWorkspaceStore(
            installed: ["com.example.Music", "com.example.Mail", "com.example.Notes", host, outsider],
            processes: running)
    }
}

func call(
    _ tool: String, _ arguments: [String: Value] = [:], store: any WorkspaceStore = Fixtures.store(),
    allowList: Result<AllowList, ConfigurationError> = .success(Fixtures.allowed),
    protectedIdentifiers: [String] = [Fixtures.host], pause: any Pause = FakePause(),
    timeout: Duration = Configuration.callTimeout
) async -> ToolResult {
    let tools = WorkspaceTools(
        store: store, allowList: allowList, protectedIdentifiers: protectedIdentifiers, pause: pause,
        timeout: timeout)
    let output = await tools.handle(ToolCall(name: tool, arguments: arguments)).withinTheStandard()
    return ToolResult(
        text: output.text, isError: output.isError, objects: output.objects, count: output.count,
        failure: output.failure)
}
