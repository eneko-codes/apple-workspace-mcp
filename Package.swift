// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "apple-workspace-mcp",
    platforms: [.macOS("27.0")],
    targets: [
        .target(name: "WorkspaceMCPCore"),
        .executableTarget(
            name: "apple-workspace-mcp",
            dependencies: ["WorkspaceMCPCore"],
            linkerSettings: [
                .unsafeFlags([
                    "-Xlinker", "-sectcreate",
                    "-Xlinker", "__TEXT",
                    "-Xlinker", "__info_plist",
                    "-Xlinker", "Resources/Info.plist",
                ])
            ]
        ),
        .testTarget(name: "WorkspaceMCPCoreTests", dependencies: ["WorkspaceMCPCore"]),
    ]
)
