# apple-workspace-mcp

A local MCP server, written in Swift, that lets Claude open, activate, hide and quit the applications you allow, through AppKit's `NSWorkspace` and `NSRunningApplication`. It ships as a Claude extension.

Its purpose is the moment another server answers that its application is not running: Claude can open Music or Mail itself and repeat the call. It covers that one framework and nothing else: no shell, no signal sent by process identifier, no process monitoring, and no document or URL is opened. It never opens or quits an application by itself: every change is a tool call.

Not affiliated with or endorsed by Apple Inc.

## Tools

Names, arguments and results use AppKit's own: `bundleIdentifier`, `localizedName`, `bundleURL`, `processIdentifier`, `launchDate`, `isActive`, `isHidden`, `isFinishedLaunching`, `activationPolicy` (`regular`, `accessory`, `prohibited`), and the `activates` and `hides` of `NSWorkspace.OpenConfiguration`. Results are JSON. An application is addressed by `bundleIdentifier` and shown by its `localizedName` beside it, in every result and receipt.

| Tool | AppKit | What it does |
|---|---|---|
| `workspace_status` | `urlForApplication(withBundleIdentifier:)` | The allow-list with each application's name and whether it is installed, the applications that are never quit, and the bounds. Changes nothing. |
| `workspace_list_applications` | `runningApplications(withBundleIdentifier:)` | The allowed applications only, one row per running instance, with the properties above; an application that is not running has one row with `isRunning` false and its installed name. |
| `workspace_open_application` | `openApplication(at:configuration:)` | Launches an allowed application and waits until `isFinishedLaunching`. It does not take the screen unless `activates` is true. Already running: says so and changes nothing, unless `activates` is true. |
| `workspace_activate_application` | `activate(options:)` | Brings a running application to the front. `activateAllWindows` is `NSApplicationActivateAllWindows`. |
| `workspace_hide_application` | `hide()` | Hides every running instance. |
| `workspace_unhide_application` | `unhide()` | Unhides every running instance. |
| `workspace_terminate_application` | `terminate()` | A normal quit. Needs `confirm=true` and `expected_name`, the name the application has now. Waits until the application has exited; if it has not, the result says it is still running, probably asking about unsaved changes, and that nothing was forced. |
| `workspace_force_terminate_application` | `forceTerminate()` | Ends the application at once. Needs `confirm=true` and `expected_name`. Unsaved changes are lost. |

Each tool is its own permission switch in Claude, so opening and quitting are chosen separately. `expected_name` is compared with the name the application has when the call is made, ignoring letter case and the spaces around it; if it differs, nothing is done and the error gives both names. Listings come in pages (`limit`, `offset`). `wait_seconds` bounds how long a launch or a quit is waited for, from 0 to 60. A quantity outside its range is moved to the nearest allowed value and the result says which was used; an argument a tool does not take is refused.

Several instances of one application: hide, unhide and both quit tools address every instance and say so; activate refuses, because only one application can be frontmost.

## The allow-list

The extension has one setting, **Applications Claude may open and quit**: bundle identifiers separated by commas, at most 50. Only those applications can be opened, activated, hidden or quit; an application outside the list is never named, and the list does not even count it. An identifier is compared in full and without regard to case, as Apple defines bundle identifiers (`CFBundleIdentifier`): a prefix or a part matches nothing. macOS has no control that limits which applications a process may open or quit, so this setting is the only one.

The default works without configuring anything, and again after a reinstall, which erases settings. It holds the identifiers below, each read from the `Info.plist` of the application installed on the Mac the server was built on:

| Application | Bundle identifier |
|---|---|
| Mail | `com.apple.mail` |
| Notes | `com.apple.Notes` |
| Music | `com.apple.Music` |
| Safari | `com.apple.Safari` |
| Messages | `com.apple.MobileSMS` |
| Pages | `com.apple.Pages` |
| Numbers | `com.apple.Numbers` |
| Contacts | `com.apple.AddressBook` |
| UTM | `com.utmapp.UTM` |

Pages and Numbers are the "Creator Studio" applications there, and keep these identifiers. Mail, Notes, Music, Safari, Messages, Pages, Numbers, Contacts and UTM are the applications that servers drive with Apple events, which need the application to be running. Calendar, Reminders, Photos and Shortcuts are not listed: their servers use EventKit, PhotoKit and Shortcuts Events, which need no open application.

A malformed entry is not skipped. The server starts, `workspace_status` says what is wrong, and every other tool refuses with the same message until the setting is fixed. A terminal, a script editor or anything else that runs commands is allowed only if you list it; nothing flags it.

The application that hosts the server is never quit, whatever the list says, because that would end the conversation and the server. It is found from the chain of parent processes: the outermost application bundle above each ancestor. Every one of them is refused, and `workspace_status` lists them under `protectedFromQuitting`.

## Why it is outside the App Sandbox

The server runs as the person who started it, with no entitlements and no App Sandbox, because AppKit's `terminate()` and `forceTerminate()` return `false` from a sandboxed process. Apple documents it on both pages. Measured on macOS 27.3 with a throwaway application: sandboxed, `terminate()` and `forceTerminate()` returned `false` and the application kept running, while `openApplication`, `activate`, `hide` and `unhide` and the list of running applications worked. An Apple event sent to quit the application is the only route that works from a sandbox, and it needs an entitlement naming each application at signing time, which cannot follow a setting, and has no force quit.

So **the allow-list in the server's code is the boundary**: the sandbox does not limit what the process may do, so list only what you want Claude to be able to open and quit. `scripts/pack.sh` fails if the signed binary is sandboxed.

## What it can reach

It asks macOS for no permission: no dialog appears from this server. It opens, activates, hides and quits only the applications on the list. Opening is given `activates` and `hides` as asked, `promptsUserIfNeeded` off so a call never waits for a dialog nobody sees, `addsToRecentItems` off, and `createsNewApplicationInstance` and `allowsRunningApplicationSubstitution` off. It is never given `arguments`, `environment`, `appleEvent`, `hidesOthers` or an application path: each would let an allowed application be used to do something you did not allow. The application is found from its bundle identifier with `urlForApplication(withBundleIdentifier:)`, and the bundle found there must carry exactly that identifier. Opening Music or any other application makes no sound; sound starts only when something is played. It writes only its own log.

## Log

Every call is logged, reads included, to `~/Library/Logs/codes.eneko.mcp/apple-workspace-mcp-<date>.jsonl`, one JSON object a line, readable by your account only and kept for 90 days. A line holds the time, the tool, its effect, the kind of object, the name and bundle identifier of the application touched (a name is cut to 60 characters), how many there were, the outcome, the kind of error and the duration. A call that quits is written once before it acts and once after. It never holds an argument.

## Install and build

Requirements: macOS 27.0 or later on Apple silicon, and Swift 6.0 or later (Xcode 27 ships it).

Run `./scripts/pack.sh` from the repository folder. It builds the release binary for Apple silicon, prepares the icon from `Resources/icon.png`, signs the binary, checks that it is not sandboxed and checks the tools, and writes `dist/apple-workspace-mcp.mcpb`. Set `MCPB_SIGN_IDENTITY` to a signing identity to keep one code identity across rebuilds; without it the binary is signed ad hoc. Then open `dist/apple-workspace-mcp.mcpb` with Claude Desktop: double-click it, or choose Settings › Extensions › Advanced settings › Install Extension.

```bash
swift build --build-tests
swift test
```

All tests run against an in-memory `WorkspaceStore` with invented applications and a fake clock. They never open, activate, hide or quit a real application.

## Known limits

- **What was run against real applications.** Nothing in this version. In an earlier trial on macOS 27.3 with Music: opening it in the background, hiding, unhiding and a normal quit, which exited in half a second with no permission dialog; another server drove Music as soon as it was open. Not run against a real application: the name beside each identifier (`FileManager.displayName` for an application that is not running), the `expected_name` check, activating, an application that asks about unsaved changes, a forced quit, several instances, the refusal to quit the host when the allow-list names it, and the log written by the signed extension.
- **AppKit answers false to a hide or an unhide that it carries out**, at least for Music, so the result goes by `isHidden` read afterwards and does not repeat that answer.
- **`terminate()` may return before the application exits, and an application with unsaved changes asks its user and stays open.** The quit tool waits at most `wait_seconds` and says what it saw.
- **Time-varying properties refresh only when the main run loop turns.** The server keeps its main run loop turning and asks for the running applications again on every poll instead of reading one `NSRunningApplication` repeatedly. A state read right after a change may still lag it.
- **`NSRunningApplication` tracks user applications only.** `isRunning=false` does not prove that no process exists.
- **Some applications never report `isFinishedLaunching`**, those that do not rely on `NSApplication`. The open tool then says so after the wait.
- **Activation is a request.** macOS may decline it; the result reports `isActive` as read afterwards.
- **A launch cannot be undone except by quitting**, and a quit cannot be undone.

## Licence

MIT.
