import Foundation
import Testing

@testable import WorkspaceMCPCore

@Suite("Allow-list")
struct AllowListTests {

    @Test("With nothing configured the default applications are allowed")
    func defaults() throws {
        #expect(try AllowList.parse([]) == .standard)
        #expect(
            try AllowList.parse([Configuration.applicationsOption, "${user_config.applications}"]) == .standard)
        #expect(AllowList.standard.bundleIdentifiers.count == 9)
        #expect(AllowList.standard.bundleIdentifiers.last == "com.utmapp.UTM")
    }

    @Test("Entries are split on commas, trimmed and kept in order without duplicates")
    func parsing() throws {
        let list = try AllowList.parse([
            Configuration.applicationsOption, " com.example.One , com.example.Two,,COM.EXAMPLE.ONE ",
            Configuration.applicationsOption, "com.example.Three",
        ])
        #expect(list.bundleIdentifiers == ["com.example.One", "com.example.Two", "com.example.Three"])
    }

    @Test("An identifier is compared in full and without regard to case")
    func comparison() {
        let list = AllowList(bundleIdentifiers: ["com.example.Music"])
        #expect(list.canonical("com.example.Music") == "com.example.Music")
        #expect(list.canonical("COM.EXAMPLE.MUSIC") == "com.example.Music")
        #expect(list.canonical("com.example") == nil)
        #expect(list.canonical("com.example.Music.Helper") == nil)
        #expect(list.canonical("com.example.Musi") == nil)
        #expect(list.canonical(" com.example.Music") == nil)
        #expect(list.canonical("com.example.Music\n") == nil)
        #expect(list.canonical("com.example.Mus*") == nil)
        #expect(list.canonical("") == nil)
    }

    @Test("A malformed entry is refused with the form expected, never skipped")
    func malformed() {
        for entry in ["Music", "com..example", ".com.example", "com.example.", "com.exa mple.One", "com.example/One", "com.example.Ünï"] {
            #expect(throws: ConfigurationError.notABundleIdentifier(entry)) {
                try AllowList.parse([Configuration.applicationsOption, "com.example.Good," + entry])
            }
        }
        let message = ConfigurationError.notABundleIdentifier("Music").message
        #expect(message.contains("com.apple.Music"))
        #expect(message.contains("restart"))
    }

    @Test("An empty list, too many entries, an unknown option and a missing value are refused")
    func refusals() {
        #expect(throws: ConfigurationError.noApplications) {
            try AllowList.parse([Configuration.applicationsOption, " , "])
        }
        let many = (0...Configuration.mostApplications).map { "com.example.App\($0)" }.joined(separator: ",")
        #expect(throws: ConfigurationError.tooManyApplications(Configuration.mostApplications + 1)) {
            try AllowList.parse([Configuration.applicationsOption, many])
        }
        #expect(throws: ConfigurationError.unknownOption("--other")) { try AllowList.parse(["--other", "x"]) }
        #expect(throws: ConfigurationError.missingValue(Configuration.applicationsOption)) {
            try AllowList.parse([Configuration.applicationsOption])
        }
        let exactly = (0..<Configuration.mostApplications).map { "com.example.App\($0)" }.joined(separator: ",")
        #expect(throws: Never.self) { try AllowList.parse([Configuration.applicationsOption, exactly]) }
    }

    @Test("A bundle identifier has letters, digits, hyphens and periods, in at least two parts")
    func form() {
        #expect(AllowList.isBundleIdentifier("com.apple.mail"))
        #expect(AllowList.isBundleIdentifier("org.example-name.App2"))
        #expect(!AllowList.isBundleIdentifier("single"))
        #expect(!AllowList.isBundleIdentifier(""))
        #expect(!AllowList.isBundleIdentifier("a." + String(repeating: "b", count: Configuration.longestBundleIdentifier)))
        #expect(AllowList.isBundleIdentifier("a." + String(repeating: "b", count: Configuration.longestBundleIdentifier - 2)))
    }

    @Test("Every default is a bundle identifier")
    func defaultsAreWellFormed() {
        for identifier in Configuration.defaultApplications {
            #expect(AllowList.isBundleIdentifier(identifier))
        }
    }
}
