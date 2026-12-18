import Foundation
import Testing

@testable import WorkspaceMCPCore

@Suite("Diagnostics")
struct DiagnosticsTests {

    private enum SampleError: Error {
        case notFound(identifier: String)
        case plain
    }

    @Test("An enum error is reported by case, never by its payload")
    func enumPayloadStaysOut() {
        let kind = Diagnostics.kind(of: SampleError.notFound(identifier: "com.example.Secret"))
        #expect(kind.hasSuffix("SampleError.notFound"))
        #expect(!kind.contains("Secret"))
        #expect(Diagnostics.kind(of: SampleError.plain).hasSuffix("SampleError.plain"))
    }

    @Test("A tool error carrying a bundle identifier is reported by case alone")
    func toolErrorPayloadStaysOut() {
        let kind = Diagnostics.kind(of: ToolError.notAllowed(requested: "com.example.Secret", allowed: ["com.example.Music"]))
        #expect(kind.hasSuffix("ToolError.notAllowed"))
        #expect(!kind.contains("example"))
    }

    @Test("A non-enum error is reduced to domain and code, dropping its description")
    func foundationErrorHasNoDescription() {
        let error = NSError(
            domain: "TestDomain", code: 7, userInfo: [NSLocalizedDescriptionKey: "could not open com.example.Secret"])
        #expect(Diagnostics.kind(of: error) == "TestDomain#7")
    }

    @Test("A tool name that is not a plain identifier cannot reach the log")
    func toolNameIsSanitised() {
        #expect(Diagnostics.toolName("workspace_status") == "workspace_status")
        #expect(Diagnostics.toolName("evil\nforged line") == "invalid")
        #expect(Diagnostics.toolName("") == "invalid")
        #expect(Diagnostics.toolName(String(repeating: "a", count: 65)) == "invalid")
    }

    @Test("Every line names the process that wrote it")
    func lineCarriesProcessID() {
        let first = Diagnostics.line("info", "started", processID: 4242)
        #expect(first.contains("[4242] started"))
        #expect(first != Diagnostics.line("info", "started", processID: 4243))
    }
}
