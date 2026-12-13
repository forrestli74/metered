import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var controller: StatusController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        LoginItem.registerOnFirstLaunch()
        controller = StatusController()
        if CommandLine.arguments.contains("--open") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
                self?.controller?.show()
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        controller?.saveNow()
        controller?.hide()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }
}

let arguments = CommandLine.arguments

// Offscreen render used to check the panel without taking a screenshot.
if let index = arguments.firstIndex(of: "--render"), index + 1 < arguments.count {
    let path = arguments[index + 1]
    let range: RangeMode = {
        if arguments.contains("--history") || arguments.contains("--all") { return .history }
        if arguments.contains("--month") || arguments.contains("--cycle") { return .cycle }
        return .today
    }()
    let showSettings = arguments.contains("--settings")
    let meteredOnly: Bool? = arguments.contains("--metered") ? true : nil
    var focus: String?
    if let f = arguments.firstIndex(of: "--focus"), f + 1 < arguments.count {
        focus = arguments[f + 1]
    }
    var bucket: Int?
    if let b = arguments.firstIndex(of: "--bucket"), b + 1 < arguments.count {
        bucket = Int(arguments[b + 1])
    }
    var startDay: Int?
    if let d = arguments.firstIndex(of: "--start-day"), d + 1 < arguments.count {
        startDay = Int(arguments[d + 1])
    }
    MainActor.assumeIsolated {
        RenderSnapshot.write(
            to: path,
            range: range,
            focus: focus,
            bucket: bucket,
            showSettings: showSettings,
            cycleStartDay: startDay,
            meteredOnly: meteredOnly,
            menuBar: arguments.contains("--menubar")
        )
    }
    exit(0)
}

// Only one menu bar item at a time.
if let bundleID = Bundle.main.bundleIdentifier {
    let others = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
        .filter { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }
    if !others.isEmpty { exit(0) }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
