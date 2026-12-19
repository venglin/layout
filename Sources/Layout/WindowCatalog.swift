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
    ///
    /// Apps expose a window to Accessibility only after its desktop has been shown once,
    /// so after a reboot most windows are unreachable. With `visitDesktops` those desktops
    /// are shown briefly; `onlyApps` (app keys) limits that to relevant apps. The caller
    /// is responsible for returning to the original desktop.
    static func liveWindows(visitDesktops: Bool = false, onlyApps: Set<String>? = nil,
                            log: (String) -> Void = { _ in }) -> [LiveWindow] {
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
        var unreachable: [CGEntry] = []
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
            if !missing.isEmpty {
                let t0 = Date()
                let extra = AX.bruteForceWindows(pid: pid, wanted: missing)
                elements.merge(extra) { a, _ in a }
                let secs = String(format: "%.2f", Date().timeIntervalSince(t0))
                let name = app.localizedName ?? "?"
                let msg = String(localized: "\(name): windows on other desktops \(extra.count)/\(missing.count) (\(secs)s)")
                lock.withLock { log(msg) }
            }

            let found = entries.compactMap { e in elements[e.wid].flatMap { liveWindow(e, app, $0) } }
            // Windows on several desktops would already be visible on the current one.
            let lost = entries.filter { elements[$0.wid] == nil && $0.spaces.count == 1 }
            lock.withLock { result += found; unreachable += lost }
        }

        if visitDesktops {
            if let onlyApps {
                unreachable.removeAll { e in
                    guard let app = apps[e.pid] else { return true }
                    return !onlyApps.contains(app.bundleIdentifier ?? app.localizedName ?? "?")
                }
            }
            for (spaceID, entries) in Dictionary(grouping: unreachable, by: { $0.spaces[0] }) {
                guard let space = SpaceCatalog.snapshot().space(id: spaceID), space.isDesktop,
                      SpaceMover.switchDesktop(to: space, log: log) else { continue }
                var pending = entries
                let deadline = Date().addingTimeInterval(1.5)
                while !pending.isEmpty, Date() < deadline {
                    Thread.sleep(forTimeInterval: 0.15)
                    for pid in Set(pending.map(\.pid)) {
                        for el in AX.windows(ofApp: pid) {
                            guard let wid = AX.windowID(el), let i = pending.firstIndex(where: { $0.wid == wid }),
                                  let app = apps[pid] else { continue }
                            if let w = liveWindow(pending[i], app, el) { result.append(w) }
                            pending.remove(at: i)
                        }
                    }
                }
            }
        }
        return result.sorted { ($0.appName, $0.title) < ($1.appName, $1.title) }
    }

    private static func liveWindow(_ e: CGEntry, _ app: NSRunningApplication, _ el: AXUIElement) -> LiveWindow? {
        guard let sub = AX.subrole(el), acceptedSubroles.contains(sub) else { return nil }
        return LiveWindow(
            windowID: e.wid, pid: e.pid,
            bundleID: app.bundleIdentifier,
            appName: app.localizedName ?? app.bundleIdentifier ?? "?",
            appPath: app.bundleURL?.path,
            title: AX.title(el) ?? e.name ?? "",
            frame: AX.frame(el) ?? e.bounds,
            element: el,
            spaceIDs: e.spaces,
            isMinimized: AX.bool(el, kAXMinimizedAttribute) ?? false)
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
