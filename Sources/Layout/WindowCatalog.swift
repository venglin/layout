import AppKit
import ApplicationServices

struct LiveWindow {
    let windowID: CGWindowID
    let pid: pid_t
    let bundleID: String?
    let appName: String
    let appPath: String?
    let title: String
    let frame: CGRect
    let element: AXUIElement
    let spaceIDs: [UInt64]
    let isMinimized: Bool

    var appKey: String { bundleID ?? appName }
}

enum WindowCatalog {
    private struct CGEntry {
        let wid: CGWindowID
        let pid: pid_t
        let bounds: CGRect
        let name: String?
        let spaces: [UInt64]
    }

    static let acceptedSubroles: Set<String> = [kAXStandardWindowSubrole as String, kAXDialogSubrole as String]

    /// All controllable, regular app windows across every Space.
    static func liveWindows(bruteForce: Bool = true, log: (String) -> Void = { _ in }) -> [LiveWindow] {
        guard let info = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]
        else { return [] }

        let myPid = getpid()
        var byPid: [pid_t: [CGEntry]] = [:]
        var apps: [pid_t: NSRunningApplication] = [:]

        for d in info {
            guard (d[kCGWindowLayer as String] as? Int) == 0,
                  let pid = d[kCGWindowOwnerPID as String] as? pid_t, pid != myPid,
                  let wid = d[kCGWindowNumber as String] as? CGWindowID,
                  let bd = d[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: bd),
                  bounds.width >= 20, bounds.height >= 20
            else { continue }
            if apps[pid] == nil {
                guard let app = NSRunningApplication(processIdentifier: pid), app.activationPolicy == .regular else { continue }
                apps[pid] = app
            }
            byPid[pid, default: []].append(CGEntry(wid: wid, pid: pid, bounds: bounds,
                                                   name: d[kCGWindowName as String] as? String,
                                                   spaces: SpaceCatalog.spaces(forWindow: wid)))
        }

        guard AX.isTrusted else { return [] }

        var result: [LiveWindow] = []
        let lock = NSLock()
        let work = Array(byPid)
        // AX calls are blocking IPC; scanning apps in parallel keeps capture fast.
        DispatchQueue.concurrentPerform(iterations: work.count) { idx in
            let (pid, entries) = work[idx]
            guard let app = apps[pid] else { return }
            var elements: [CGWindowID: AXUIElement] = [:]
            for el in AX.windows(ofApp: pid) {
                if let wid = AX.windowID(el) { elements[wid] = el }
            }
            // Only windows that live on some Space are worth hunting for; the rest are
            // off-screen helper windows that never show up in AX.
            let missing = Set(entries.filter { !$0.spaces.isEmpty && elements[$0.wid] == nil }.map(\.wid))
            if bruteForce, !missing.isEmpty {
                let t0 = Date()
                let extra = AX.bruteForceWindows(pid: pid, wanted: missing)
                elements.merge(extra) { a, _ in a }
                let secs = String(format: "%.2f", Date().timeIntervalSince(t0))
                let name = app.localizedName ?? "?"
                let msg = String(localized: "\(name): windows on other desktops \(extra.count)/\(missing.count) (\(secs)s)")
                lock.withLock { log(msg) }
            }

            var found: [LiveWindow] = []
            for e in entries {
                guard let el = elements[e.wid],
                      let sub = AX.subrole(el), acceptedSubroles.contains(sub)
                else { continue }
                found.append(LiveWindow(
                    windowID: e.wid, pid: pid,
                    bundleID: app.bundleIdentifier,
                    appName: app.localizedName ?? app.bundleIdentifier ?? "?",
                    appPath: app.bundleURL?.path,
                    title: AX.title(el) ?? e.name ?? "",
                    frame: AX.frame(el) ?? e.bounds,
                    element: el,
                    spaceIDs: e.spaces,
                    isMinimized: AX.bool(el, kAXMinimizedAttribute) ?? false))
            }
            lock.withLock { result += found }
        }
        return result.sorted { ($0.appName, $0.title) < ($1.appName, $1.title) }
    }

    /// Re-read a single window's current state.
    static func refreshed(_ w: LiveWindow) -> LiveWindow {
        LiveWindow(windowID: w.windowID, pid: w.pid, bundleID: w.bundleID, appName: w.appName, appPath: w.appPath,
                   title: AX.title(w.element) ?? w.title,
                   frame: AX.frame(w.element) ?? w.frame,
                   element: w.element,
                   spaceIDs: SpaceCatalog.spaces(forWindow: w.windowID),
                   isMinimized: AX.bool(w.element, kAXMinimizedAttribute) ?? w.isMinimized)
    }
}
