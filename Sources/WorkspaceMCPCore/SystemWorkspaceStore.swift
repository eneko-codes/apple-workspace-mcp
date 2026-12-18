import AppKit
import Foundation

public struct SystemWorkspaceStore: WorkspaceStore {

    public init() {}

    public func applicationURL(bundleIdentifier: String) -> URL? {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier),
            let found = Bundle(url: url)?.bundleIdentifier,
            AllowList.isSameIdentifier(found, bundleIdentifier)
        else { return nil }
        return url
    }

    public func localizedName(bundleIdentifier: String) -> String? {
        guard let url = applicationURL(bundleIdentifier: bundleIdentifier) else { return nil }
        let displayed = FileManager.default.displayName(atPath: url.path)
        let name = displayed.hasSuffix(".app") ? String(displayed.dropLast(4)) : displayed
        return name.isEmpty ? nil : name
    }

    public func runningApplications(bundleIdentifier: String) -> [any RunningApplication] {
        NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier)
            .filter { application in
                !application.isTerminated
                    && application.bundleIdentifier.map { AllowList.isSameIdentifier($0, bundleIdentifier) } == true
            }
            .map { SystemRunningApplication(application: $0) }
    }

    public func openApplication(
        bundleIdentifier: String, activates: Bool, hides: Bool
    ) async throws(WorkspaceStoreError) {
        guard let url = applicationURL(bundleIdentifier: bundleIdentifier) else { throw .notInstalled }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = activates
        configuration.hides = hides
        configuration.promptsUserIfNeeded = false
        configuration.addsToRecentItems = false
        configuration.createsNewApplicationInstance = false
        configuration.allowsRunningApplicationSubstitution = false
        do {
            _ = try await NSWorkspace.shared.openApplication(at: url, configuration: configuration)
        } catch {
            throw .launchFailed((error as NSError).localizedDescription)
        }
    }
}

struct SystemRunningApplication: RunningApplication {
    let application: NSRunningApplication

    var state: ApplicationState {
        ApplicationState(
            localizedName: application.localizedName,
            bundleIdentifier: application.bundleIdentifier ?? "",
            bundleURL: application.bundleURL?.path,
            processIdentifier: application.processIdentifier,
            launchDate: application.launchDate,
            isActive: application.isActive,
            isHidden: application.isHidden,
            isFinishedLaunching: application.isFinishedLaunching,
            activationPolicy: Self.name(of: application.activationPolicy))
    }

    static func name(of policy: NSApplication.ActivationPolicy) -> String {
        switch policy {
        case .regular: "regular"
        case .accessory: "accessory"
        case .prohibited: "prohibited"
        @unknown default: "unknown"
        }
    }

    func activate(allWindows: Bool) -> Bool {
        application.activate(options: allWindows ? [.activateAllWindows] : [])
    }

    func hide() -> Bool { application.hide() }
    func unhide() -> Bool { application.unhide() }
    func terminate() -> Bool { application.terminate() }
    func forceTerminate() -> Bool { application.forceTerminate() }
}
