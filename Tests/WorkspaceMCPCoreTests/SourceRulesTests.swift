import Foundation
import Testing

@Suite("Source rules")
struct SourceRulesTests {

    private static let repositoryRoot = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()

    private static let sharedFiles: Set<String> = [
        "MCPServer.swift", "Value.swift", "ToolStandard.swift", "CallLog.swift", "UserHome.swift",
        "MCPProtocolTests.swift", "ToolStandardTests.swift", "CallLogTests.swift", "UserHomeTests.swift",
        "RepositoryTests.swift",
    ]

    private func ownSwiftFiles(in directory: String) -> [URL] {
        let root = Self.repositoryRoot.appending(path: directory)
        let enumerator = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil)
        return (enumerator?.allObjects as? [URL] ?? []).filter {
            $0.pathExtension == "swift" && !Self.sharedFiles.contains($0.lastPathComponent)
        }
    }

    @Test("Own code sends no Apple event, runs no program, and opens no document or URL")
    func narrowSurface() throws {
        let forbidden = [
            "NSAppleScript", "ScriptingBridge", "Process(", "posix_spawn", "system(", "kill(",
            "NSWorkspace.shared.open(", "openURL", "launchApplication", "NSAppleEventDescriptor",
            "createsNewApplicationInstance = true", "configuration.arguments", "configuration.environment",
            "hidesOthers = true", "hideOtherApplications",
        ]
        for file in ownSwiftFiles(in: "Sources") {
            let text = try String(contentsOf: file, encoding: .utf8)
            for word in forbidden {
                #expect(!text.contains(word), "\(file.lastPathComponent) uses \(word)")
            }
        }
    }
}
