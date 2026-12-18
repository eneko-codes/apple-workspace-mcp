import Foundation
import Testing

@testable import WorkspaceMCPCore

@Suite("Host application")
struct HostApplicationTests {

    @Test("The outermost application bundle of a path is the one that contains the rest")
    func outermost() {
        let url = HostApplication.outermostBundleURL(
            containing: "/Applications/Invented.app/Contents/Frameworks/Invented Helper.app/Contents/MacOS/helper")
        #expect(url?.path == "/Applications/Invented.app")
        #expect(HostApplication.outermostBundleURL(containing: "/usr/bin/true") == nil)
        #expect(HostApplication.outermostBundleURL(containing: "/Users/user/tool/server") == nil)
    }

    private static let table: [Int32: (parent: Int32, path: String)] = [
        900: (800, "/Applications/Invented.app/Contents/Helpers/disclaimer"),
        800: (700, "/Applications/Invented.app/Contents/Frameworks/Invented Helper.app/Contents/MacOS/helper"),
        700: (600, "/Applications/Invented.app/Contents/MacOS/Invented"),
        600: (1, "/Applications/Outer.app/Contents/MacOS/Outer"),
    ]

    @Test("The chain of parents gives each application once, nearest first")
    func chain() {
        let identifiers = HostApplication.bundleIdentifiers(
            startingAt: 900,
            parent: { Self.table[$0]?.parent },
            executablePath: { Self.table[$0]?.path },
            bundleIdentifier: { url in
                ["/Applications/Invented.app": "com.example.Invented", "/Applications/Outer.app": "com.example.Outer"][url.path]
            })
        #expect(identifiers == ["com.example.Invented", "com.example.Outer"])
    }

    @Test("A process with no application above it protects nothing")
    func none() {
        let identifiers = HostApplication.bundleIdentifiers(
            startingAt: 50, parent: { _ in 1 }, executablePath: { _ in "/usr/bin/true" }, bundleIdentifier: { _ in nil })
        #expect(identifiers.isEmpty)
    }

    @Test("A loop in the parent chain ends")
    func loop() {
        let identifiers = HostApplication.bundleIdentifiers(
            startingAt: 10, parent: { $0 == 10 ? 11 : 10 },
            executablePath: { _ in "/Applications/Invented.app/Contents/MacOS/Invented" },
            bundleIdentifier: { _ in "com.example.Invented" })
        #expect(identifiers == ["com.example.Invented"])
    }

    @Test("The test process's own ancestors can be read")
    func realChain() {
        for identifier in HostApplication.systemBundleIdentifiers() {
            #expect(AllowList.isBundleIdentifier(identifier))
        }
    }
}
