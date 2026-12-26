# CLAUDE.md

## Data rule

This server opens and quits applications on the owner's Mac. Nothing it holds is data to read; everything it does is a change to what is running.

Tests run against fakes. `FakeWorkspaceStore` is an in-memory set of invented applications, with a fake `Pause` that advances it one poll at a time. The suite never opens, activates, hides or quits a real application, and never lists the real ones. `HostApplicationTests` reads only the test process's own chain of parents.

A trial against real applications is the owner's call, not yours. Never open, activate, hide or quit one to check a change, and never run `open` or `osascript`. Ask once, as an explicit choice, saying which application, what the call changes and whether that can be undone. A yes covers that run only.

## What this is

A local MCP server (Swift 6, stdio transport) that opens, activates, hides and quits the applications on an owner-chosen allow-list, through AppKit's `NSWorkspace` and `NSRunningApplication`. One framework. No shell, no signal sent by process identifier, no process monitoring (`apple-system-mcp` does that), no document or URL opened, no Apple events. **No third-party dependency**: `Package.swift` lists none, and the MCP protocol (JSON-RPC over stdio) is `MCPServer.swift` over Foundation. Adding a package needs the owner's say-so.

## Not sandboxed, deliberately

Apple documents that `NSRunningApplication.terminate()` and `forceTerminate()` return `false` from a sandboxed app, and a throwaway application measured on macOS 27.3 confirmed it: both returned `false` and the application kept running, while open, activate, hide, unhide and the list worked sandboxed. So this server runs without the App Sandbox and with no entitlements; it has no `entitlements.plist` and no `scripts/check-sandbox.sh`, and `VersionTests` holds that. `scripts/pack.sh` fails if the signed binary is sandboxed. It does not force the hardened runtime: whether `terminate()` works under it with no entitlements was never measured, and `MCPB_HARDENED=1` is only for a build that is to be notarised.

**The consequence is that the allow-list in code is the only boundary.** Nothing else limits what this process may do. Every tool resolves its `bundleIdentifier` through `AllowList.canonical` before it reads or changes anything, and `BoundaryTests` holds each acting tool to leaving the store untouched for an identifier that is not on the list, near misses included. Keep it that way: a new tool takes the identifier through `WorkspaceTools.allowedIdentifier`, and never names, counts or lists an application outside the list.

## The allow-list

The extension has one `user_config` entry, `applications`: a single string of bundle identifiers separated by commas, passed to the binary as `--applications <text>`. The MCPB manifest documents `multiple` for the `directory` and `file` types only, so a list of strings is comma-separated text, as in the other servers. The manifest `default` is the default allow-list, which survives a reinstall; an option that arrives as the literal `${user_config.…}` is unset and means the same default (`AllowList.parse`).

- Identifiers are compared in full and without regard to case, because Apple's `CFBundleIdentifier` page says bundle IDs are case-insensitive (`AllowList.isSameIdentifier`). A prefix or a part never matches. What AppKit returns is compared the same way, so `runningApplications(withBundleIdentifier:)` cannot widen the list.
- A malformed entry (not letters, digits, hyphens and periods in at least two parts), an empty list, more than 50 entries, or an unknown option is an error. The server still starts: `workspace_status` reports the message and every other tool refuses with it, because a process that exits is only seen by the owner as a disconnected extension.
- The default identifiers were verified against the `Info.plist` of the installed applications; none differed: `com.apple.mail`, `com.apple.Notes`, `com.apple.Music`, `com.apple.Safari`, `com.apple.MobileSMS`, `com.apple.Pages` and `com.apple.Numbers` (the "Creator Studio" applications), `com.apple.AddressBook`, `com.utmapp.UTM`.
- An application belongs in the default list when its server drives it with Apple events and needs it running. EventKit (Calendar, Reminders), PhotoKit (Photos) and Shortcuts Events need no open application, so those are not listed. `manifest.json` repeats the default, and `VersionTests` holds the two equal.
- A terminal, a script editor or anything that runs commands is allowed only if the owner lists it. No tool flags it and the default holds none.

## The host is never quit

Quitting Claude would end the conversation and the server. `HostApplication.systemBundleIdentifiers()` walks the chain of parent processes from the server's own parent (`proc_pidinfo` with `PROC_PIDT_SHORTBSDINFO`, `proc_pidpath`), takes the outermost `.app` in each executable path and reads its `CFBundleIdentifier`. Every one is refused by both quit tools before `confirm` and `expected_name` are looked at, whatever the allow-list says, and `workspace_status` lists them under `protectedFromQuitting`. It reads the ancestors of this one process and no other process.

## Names

Every result shows `localizedName` beside `bundleIdentifier`. A running application gives it from `NSRunningApplication.localizedName`; one that is not running gives the installed name from `FileManager.displayName(atPath:)` with `.app` removed (`WorkspaceStore.localizedName`). The two quit tools check `expected_name` against the running instances' names, or against the installed name when none runs, before sending anything, ignoring letter case and surrounding spaces only; every instance must match. Each reply and each failure carries the application as the object it touched, so the call log names it; an application outside the allow-list is named by the identifier the caller typed and nothing is looked up for it.

## Native surface used

`NSWorkspace.shared.urlForApplication(withBundleIdentifier:)`, `FileManager.displayName(atPath:)`, `NSWorkspace.shared.openApplication(at:configuration:)`, `NSWorkspace.OpenConfiguration` (`activates`, `hides`, `promptsUserIfNeeded`, `addsToRecentItems`, `createsNewApplicationInstance`, `allowsRunningApplicationSubstitution`), `NSRunningApplication.runningApplications(withBundleIdentifier:)`, and on an instance `localizedName`, `bundleIdentifier`, `bundleURL`, `processIdentifier`, `launchDate`, `isActive`, `isHidden`, `isFinishedLaunching`, `isTerminated`, `activationPolicy`, `activate(options:)` with `activateAllWindows`, `hide()`, `unhide()`, `terminate()`, `forceTerminate()`.

## Native surface not used

- **`OpenConfiguration.arguments`, `environment`, `appleEvent`, `architecture`, `hidesOthers`, `createsNewApplicationInstance=true`, and any application path.** Each would let an allowed application be used for something the owner did not allow: a command line, an environment, a first Apple event, hiding every other application, a second instance. `SourceRulesTests` fails on `configuration.arguments`, `configuration.environment`, `hidesOthers = true` and `createsNewApplicationInstance = true`.
- **`NSWorkspace.open(_:)` and the other ways to open a document or URL**, `urlsForApplications(...)`, `frontmostApplication`, `menuBarOwningApplication`, the full `runningApplications` list. They would name or count applications outside the list.
- **`NSRunningApplication.init(processIdentifier:)`**, `executableURL`, `executableArchitecture`, `icon`, `ownsMenuBar`, `terminateAutomaticallyTerminableApplications()`. Applications are addressed by `bundleIdentifier` only.
- **`activate(from:options:)`**, the cooperative activation of macOS 14, which needs another application to yield.
- **Workspace notifications.** A request and response server has nowhere to deliver them.

## Facts easy to get wrong

- **Header and documentation differ on `forceTerminate()`.** The documentation says it returns `true` if the application terminated; `NSRunningApplication.h` says `true` if the request was sent. The SDK header wins here: the return value is never read as "it exited", and the tools wait and re-read.
- **`terminate()` may return before the application exits**, and one with unsaved changes asks its user and stays open. The quit tools wait at most `wait_seconds` (`Configuration.quitWaitRange`) and say what they saw; they never fall back to `forceTerminate()`.
- **Time-varying properties refresh only when the main run loop turns** (`NSRunningApplication`, `NSWorkspace.runningApplications`). `WorkspaceMCPServer.runOnMainRunLoop` runs the server on a detached task and keeps `RunLoop.main` turning with a port source, because a main run loop with no source returns at once. Every wait asks `runningApplications(withBundleIdentifier:)` again and never polls one object (`BoundsTests.waitsAskAgain`).
- **`NSRunningApplication` tracks user applications only.** An empty answer proves nothing about a process.
- **`isFinishedLaunching` is never reported by applications that do not use `NSApplication`.** The open tool waits `wait_seconds` and says so rather than failing.
- **`OpenConfiguration.activates` defaults to true in AppKit** and `promptsUserIfNeeded` and `addsToRecentItems` too; this server sets all three, `activates` from the argument, which defaults to false so an open does not take the user's screen.
- **`launchDate` exists only for applications LaunchServices launched.** It is `null` otherwise.
- **`activate(options:)` is a request.** macOS may decline it; the result reports `isActive` as read after `Configuration.settleWait`.

## Commands

```bash
swift build --build-tests
swift test
./scripts/pack.sh
```

## Architecture

**Apple silicon only, deliberately.** `scripts/pack.sh` builds for arm64 alone and fails if the binary holds another architecture. The minimum is macOS 27.0; no symbol that exists only in the 27.3 SDK is used, so that Xcode 27.2 can build it.

**`WorkspaceStore` is the only door to AppKit.** `SystemWorkspaceStore` implements it over `NSWorkspace` and `NSRunningApplication`; the tests use `FakeWorkspaceStore`. A `RunningApplication` is one instance with its state and the five requests; the store hands out fresh ones on every call. `Pause` is the only clock: the waits count the time they asked it to sleep, so `FakePause` makes them instant and exact.

**Every call runs under `Deadline`**, which abandons it after `Configuration.callTimeout`. Quitting and launching cannot be cancelled once asked, so an abandoned change may still happen; the error says so and names `workspace_list_applications` to check.

**How a tool keeps to the tool standard here.** Sizes are constants in `Configuration`, and the schemas and `workspace_status` quote them by interpolation. `Arguments.int` moves a quantity into its range and collects the sentence that says so; a wrong type and an argument the tool does not list are refused before any store call. `workspace_list_applications` goes through `ToolStandard.page`. `BoundsTests` and `CatalogueTests` hold the lengths, the notices and the pages.

## Icon

The icon is the server's own, three overlapping windows with three dots on the front one, graphite to silver-blue. `Resources/icon.icon` is the source in Icon Composer's format and `Resources/icon.png` its render at 512 pixels, made with `ictool` outside the shell sandbox (`ictool Resources/icon.icon --export-image --output-file Resources/icon.png --platform macOS --rendition Default --width 512 --height 512 --scale 1 --design-generation 27`, from `Icon Composer.app/Contents/Executables`).

## Changes

- Three files carry the version and must agree: `extension/manifest.json`, `WorkspaceMCPServer.version` in `Server.swift`, and `CFBundleShortVersionString` in `Resources/Info.plist`. `VersionTests` checks it.
- The text the model reads is code: the tool and argument descriptions and the manifest `tools` and `long_description` change in the same commit as the behaviour. A shipped string never names another server; `CatalogueTests` greps for `-mcp`.
