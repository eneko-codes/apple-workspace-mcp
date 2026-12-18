import Darwin
import Foundation

public enum HostApplication {

    public static let deepestChain = 64

    public static func outermostBundleURL(containing path: String) -> URL? {
        var components: [String] = []
        for component in path.split(separator: "/", omittingEmptySubsequences: true) {
            components.append(String(component))
            if component.hasSuffix(".app") {
                return URL(fileURLWithPath: "/" + components.joined(separator: "/"), isDirectory: true)
            }
        }
        return nil
    }

    public static func bundleIdentifiers(
        startingAt processIdentifier: Int32,
        parent: (Int32) -> Int32?,
        executablePath: (Int32) -> String?,
        bundleIdentifier: (URL) -> String?
    ) -> [String] {
        var identifiers: [String] = []
        var current = processIdentifier
        var visited = Set<Int32>()
        while current > 1, visited.insert(current).inserted, visited.count <= deepestChain {
            if let path = executablePath(current), let bundle = outermostBundleURL(containing: path),
                let identifier = bundleIdentifier(bundle),
                !identifiers.contains(where: { AllowList.isSameIdentifier($0, identifier) })
            {
                identifiers.append(identifier)
            }
            guard let next = parent(current) else { break }
            current = next
        }
        return identifiers
    }

    public static func systemBundleIdentifiers() -> [String] {
        bundleIdentifiers(
            startingAt: getppid(),
            parent: { processIdentifier in
                var information = proc_bsdshortinfo()
                let size = Int32(MemoryLayout<proc_bsdshortinfo>.size)
                guard proc_pidinfo(processIdentifier, PROC_PIDT_SHORTBSDINFO, 0, &information, size) == size
                else { return nil }
                return Int32(information.pbsi_ppid)
            },
            executablePath: { processIdentifier in
                var buffer = [UInt8](repeating: 0, count: 4096)
                let length = proc_pidpath(processIdentifier, &buffer, UInt32(buffer.count))
                guard length > 0 else { return nil }
                return String(decoding: buffer.prefix(Int(length)), as: UTF8.self)
            },
            bundleIdentifier: { Bundle(url: $0)?.bundleIdentifier })
    }
}
