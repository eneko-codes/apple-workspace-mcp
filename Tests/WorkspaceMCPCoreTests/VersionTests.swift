import Foundation
import Testing

@testable import WorkspaceMCPCore

@Suite("Package")
struct VersionTests {

    private static let repositoryRoot = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()

    private func read(_ path: String) throws -> String {
        try String(contentsOf: Self.repositoryRoot.appending(path: path), encoding: .utf8)
    }

    private func manifest() throws -> [String: Any] {
        let data = try Data(contentsOf: Self.repositoryRoot.appending(path: "extension/manifest.json"))
        return try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    private func infoPlist() throws -> [String: Any] {
        let data = try Data(contentsOf: Self.repositoryRoot.appending(path: "Resources/Info.plist"))
        return try #require(try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
    }

    @Test("The manifest, the server constant and Info.plist carry the same version")
    func versionsAgree() throws {
        #expect(try manifest()["version"] as? String == WorkspaceMCPServer.version)
        #expect(try infoPlist()["CFBundleShortVersionString"] as? String == WorkspaceMCPServer.version)
        #expect(WorkspaceMCPServer.version == "1.0.0")
    }

    @Test("The manifest lists exactly the tools the server offers")
    func manifestListsEveryTool() throws {
        let listed = try #require(try manifest()["tools"] as? [[String: Any]])
        #expect(listed.compactMap { $0["name"] as? String } == ToolCatalog.all().map(\.name))
        for tool in listed { #expect((tool["description"] as? String)?.isEmpty == false) }
    }

    @Test("The manifest states the sizes the server enforces")
    func manifestStatesTheSizes() throws {
        let manifest = try manifest()
        let description = try #require(manifest["long_description"] as? String)
        #expect(description.contains("after \(Configuration.callTimeout.components.seconds) seconds"))
        let setting = try #require((manifest["user_config"] as? [String: Any])?["applications"] as? [String: Any])
        #expect((setting["description"] as? String)?.contains("at most \(Configuration.mostApplications)") == true)
    }

    @Test("The allow-list is one text setting, passed as one argument, whose default is the default allow-list")
    func allowListSetting() throws {
        let manifest = try manifest()
        let setting = try #require((manifest["user_config"] as? [String: Any])?["applications"] as? [String: Any])
        #expect(setting["type"] as? String == "string")
        #expect(setting["required"] as? Bool == false)
        let defaultText = try #require(setting["default"] as? String)
        #expect(defaultText.components(separatedBy: ",") == Configuration.defaultApplications)
        #expect(try AllowList.parse([Configuration.applicationsOption, defaultText]) == .standard)
        let server = try #require(manifest["server"] as? [String: Any])
        let configuration = try #require(server["mcp_config"] as? [String: Any])
        #expect(configuration["args"] as? [String] == [Configuration.applicationsOption, "${user_config.applications}"])
    }

    @Test("The bundle identifier matches the one pack.sh signs with")
    func bundleIdentifierIsPinned() throws {
        let plist = try infoPlist()
        #expect(plist["CFBundleIdentifier"] as? String == "codes.eneko.\(WorkspaceMCPServer.name)")
        #expect(plist["CFBundleName"] as? String == WorkspaceMCPServer.name)
        let script = try read("scripts/pack.sh")
        #expect(script.contains("--identifier \"codes.eneko.$NAME\""))
        #expect(script.contains("NAME=\"\(WorkspaceMCPServer.name)\""))
    }

    @Test("The server is signed without the App Sandbox, packaging checks it, and the icon is its own drawing")
    func signature() throws {
        let script = try read("scripts/pack.sh")
        #expect(!script.contains("--entitlements \""))
        #expect(!script.contains("check-sandbox"))
        #expect(script.contains("com\\.apple\\.security\\.app-sandbox"))
        #expect(script.contains("prepare-icon.sh\" Resources/icon.png extension/icon.png\n"))
        #expect(script.contains("check-tools.sh"))
        for path in ["Resources/entitlements.plist", "scripts/check-sandbox.sh"] {
            #expect(!FileManager.default.fileExists(atPath: Self.repositoryRoot.appending(path: path).path), "\(path)")
        }
    }

    @Test("The drawing of the icon is in the repository, as the source of Icon Composer and its render")
    func iconDrawing() {
        for path in ["Resources/icon.icon/icon.json", "Resources/icon.icon/Assets/WindowFront.svg", "Resources/icon.png"] {
            #expect(FileManager.default.fileExists(atPath: Self.repositoryRoot.appending(path: path).path), "\(path)")
        }
    }

    @Test("The package declares no third-party dependency and targets macOS 27")
    func noDependencies() throws {
        let package = try read("Package.swift")
        #expect(!package.contains(".package("))
        #expect(!package.contains(".product("))
        #expect(package.contains(".macOS(\"27.0\")"))
        #expect(package.contains("swift-tools-version: 6.0"))
    }

    @Test("The continuous integration runs on the Xcode 27.2 image in every job")
    func continuousIntegration() throws {
        let workflow = try read(".github/workflows/ci.yml")
        #expect(workflow.components(separatedBy: "runs-on: xcode-27").count == 3)
        #expect(workflow.components(separatedBy: "xcode-select -s /Applications/Xcode_27.2.app").count == 3)
    }

    @Test("README and CLAUDE.md state that the server is not sandboxed and that the allow-list is the boundary")
    func documentationStatesTheBoundary() throws {
        for path in ["README.md", "CLAUDE.md"] {
            let text = try read(path)
            #expect(text.contains("App Sandbox"), "\(path)")
            #expect(text.contains("allow-list"), "\(path)")
            #expect(text.contains("terminate()"), "\(path)")
        }
    }
}
