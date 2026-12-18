import Foundation

public enum Configuration {

    public static let offsetRange = 0...10_000_000

    public static let listLimitRange = 1...50
    public static let defaultListLimit = 25

    public static let mostApplications = 50
    public static let longestBundleIdentifier = 255

    public static let launchWaitRange = 0...60
    public static let defaultLaunchWait = 15
    public static let quitWaitRange = 0...60
    public static let defaultQuitWait = 10

    public static let settleWait = Duration.seconds(3)
    public static let pollInterval = Duration.milliseconds(250)

    public static let callTimeout = Duration.seconds(100)

    public static let storeFailureWidth = 300

    public static let applicationsOption = "--applications"

    public static let defaultApplications = [
        "com.apple.mail", "com.apple.Notes", "com.apple.Music", "com.apple.Safari",
        "com.apple.MobileSMS", "com.apple.Pages", "com.apple.Numbers", "com.apple.AddressBook", "com.utmapp.UTM",
    ]

    public static let notRunningMeaning =
        "isRunning=false means NSRunningApplication tracks no instance; it tracks user applications only."
}
