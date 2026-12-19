import AppKit

/// `--self-test`: drags Layout's own window to another desktop and back, so the drag
/// mechanism can be checked without touching any other app. Results go to the log file.
enum SelfTest {
    static func run() {
        let app = NSApplication.shared
        app.setActivationPolicy(.regular)
        let window = NSWindow(contentRect: NSRect(x: 200, y: 300, width: 500, height: 200),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.title = "Layout self-test"
        window.makeKeyAndOrderFront(nil)
        app.activate()
        DispatchQueue.global().async {
            Thread.sleep(forTimeInterval: 1)
            let ok = test(CGWindowID(window.windowNumber))
            log("self-test: \(ok ? "PASS" : "FAIL")")
            LogFile.flush()
            exit(ok ? 0 : 1)
        }
        app.run()
    }

    private static func log(_ s: String) {
        print(s)
        LogFile.append("\(Date().formatted(.iso8601))  \(s)")
    }

    private static func test(_ wid: CGWindowID) -> Bool {
        guard AX.isTrusted else { log("self-test: no Accessibility permission"); return false }
        guard let el = AX.windows(ofApp: getpid()).first(where: { AX.windowID($0) == wid }), let frame = AX.frame(el) else {
            log("self-test: own window not found"); return false
        }
        let snap = SpaceCatalog.snapshot()
        guard let home = SpaceCatalog.spaces(forWindow: wid).compactMap(snap.space(id:)).first,
              let other = snap.desktops(on: home.displayUUID).first(where: { $0.id != home.id }) else {
            log("self-test: needs at least two desktops"); return false
        }
        let w = LiveWindow(windowID: wid, pid: getpid(), bundleID: nil, appName: "Layout", appPath: nil, title: "self-test",
                           frame: frame, element: el, spaceIDs: [home.id], isMinimized: false)
        log("self-test: grab points \(SpaceMover.safeGrabPoints(w))")
        let there = SpaceMover.move(w, to: other, method: .dragOnly, log: log)
        log("self-test: desktop \(home.desktopIndex) -> \(other.desktopIndex): \(there)")
        let back = SpaceMover.move(w, to: home, method: .dragOnly, log: log)
        log("self-test: and back: \(back)")
        SpaceMover.switchDesktop(to: home, log: log)
        return there && back
    }
}
