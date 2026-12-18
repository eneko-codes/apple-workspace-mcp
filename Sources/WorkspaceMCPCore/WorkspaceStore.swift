import Foundation

public struct ApplicationState: Sendable, Equatable {
    public var localizedName: String?
    public var bundleIdentifier: String
    public var bundleURL: String?
    public var processIdentifier: Int32
    public var launchDate: Date?
    public var isActive: Bool
    public var isHidden: Bool
    public var isFinishedLaunching: Bool
    public var activationPolicy: String

    public init(
        localizedName: String?, bundleIdentifier: String, bundleURL: String?, processIdentifier: Int32,
        launchDate: Date?, isActive: Bool, isHidden: Bool, isFinishedLaunching: Bool,
        activationPolicy: String
    ) {
        self.localizedName = localizedName
        self.bundleIdentifier = bundleIdentifier
        self.bundleURL = bundleURL
        self.processIdentifier = processIdentifier
        self.launchDate = launchDate
        self.isActive = isActive
        self.isHidden = isHidden
        self.isFinishedLaunching = isFinishedLaunching
        self.activationPolicy = activationPolicy
    }
}

public protocol RunningApplication: Sendable {
    var state: ApplicationState { get }
    func activate(allWindows: Bool) -> Bool
    func hide() -> Bool
    func unhide() -> Bool
    func terminate() -> Bool
    func forceTerminate() -> Bool
}

public enum WorkspaceStoreError: Error, Equatable, Sendable {
    case notInstalled
    case launchFailed(String)
}

public protocol WorkspaceStore: Sendable {
    func applicationURL(bundleIdentifier: String) -> URL?
    func localizedName(bundleIdentifier: String) -> String?
    func runningApplications(bundleIdentifier: String) -> [any RunningApplication]
    func openApplication(bundleIdentifier: String, activates: Bool, hides: Bool) async throws(WorkspaceStoreError)
}

public protocol Pause: Sendable {
    func sleep(for duration: Duration) async throws
}

public struct SystemPause: Pause {
    public init() {}

    public func sleep(for duration: Duration) async throws {
        try await Task.sleep(for: duration)
    }
}
