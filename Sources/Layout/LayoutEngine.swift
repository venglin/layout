import AppKit
import ApplicationServices

struct RestoreOptions {
    var launchMissingApps = false
    var moveMethod: SpaceMover.Method = .automatic
    var restoreMinimized = true
    var returnToOriginalDesktop = true

    static func fromDefaults() -> RestoreOptions {
        let d = UserDefaults.standard
        return RestoreOptions(
            launchMissingApps: d.bool(forKey: Settings.launchMissingApps),
            moveMethod: SpaceMover.Method(rawValue: d.string(forKey: Settings.moveMethod) ?? "") ?? .automatic,
            restoreMinimized: d.object(forKey: Settings.restoreMinimized) as? Bool ?? true,
            returnToOriginalDesktop: d.object(forKey: Settings.returnToOriginalDesktop) as? Bool ?? true)
    }
}

enum Settings {
    static let launchMissingApps = "launchMissingApps"
    static let moveMethod = "moveMethod"
    static let restoreMinimized = "restoreMinimized"
    static let returnToOriginalDesktop = "returnToOriginalDesktop"
    static let hotkeysEnabled = "hotkeysEnabled"
}

enum LayoutEngine {
    // MARK: capture

    static func capture(name: String, log: (String) -> Void = { _ in }) -> SavedLayout {
        let snap = SpaceCatalog.snapshot()
        let live = WindowCatalog.liveWindows(visitDesktops: true, log: log)
        returnToDesktops(of: snap, log: log)
        var windows: [SavedWindow] = []

        for w in live {
            let spaces = w.spaceIDs.compactMap(snap.space(id:))
            if spaces.contains(where: { !$0.isDesktop }) {
                log(String(localized: "Skipping full-screen window: \(w.appName) “\(w.title)”"))
                continue
            }
            let onAll = w.spaceIDs.count > 1
            let space = spaces.first
            let display = space.flatMap { snap.display(uuid: $0.displayUUID) } ?? snap.display(for: w.frame)
            windows.append(SavedWindow(
                bundleID: w.bundleID, appName: w.appName, appPath: w.appPath, title: w.title,
                windowID: w.windowID, frame: w.frame,
                displayUUID: display?.uuid ?? "",
                desktopIndex: onAll ? 0 : (space?.desktopIndex ?? 0),
                onAllDesktops: onAll, isMinimized: w.isMinimized))
        }

        let displays = snap.displays.map {
            SavedDisplay(uuid: $0.uuid, name: $0.name, frame: $0.frame, desktopCount: snap.desktops(on: $0.uuid).count)
        }
        log(String(localized: "Saved windows: \(windows.count) (displays: \(displays.count))"))
        return SavedLayout(name: name, displays: displays, windows: windows)
    }

    // MARK: matching

    private static func words(_ s: String) -> Set<String> {
        Set(s.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init))
    }

    static func score(_ s: SavedWindow, _ l: LiveWindow) -> Double {
        var score = 0.0
        if s.windowID == l.windowID { score += 1000 }
        if !s.title.isEmpty, s.title == l.title { score += 100 }
        else if !s.title.isEmpty, !l.title.isEmpty, s.title.contains(l.title) || l.title.contains(s.title) { score += 50 }
        else {
            let a = words(s.title), b = words(l.title)
            if !a.isEmpty, !b.isEmpty { score += 40 * Double(a.intersection(b).count) / Double(a.union(b).count) }
        }
        let dx = s.frame.midX - l.frame.midX, dy = s.frame.midY - l.frame.midY
        score += max(0, 10 - (dx * dx + dy * dy).squareRoot() / 200)
        return score
    }

    /// Greedy best-score assignment within each application.
    static func match(_ saved: [SavedWindow], _ live: [LiveWindow]) -> (pairs: [(SavedWindow, LiveWindow)], unmatched: [SavedWindow]) {
        var pairs: [(SavedWindow, LiveWindow)] = []
        var unmatched: [SavedWindow] = []
        let liveByApp = Dictionary(grouping: live, by: \.appKey)
        for (app, savedGroup) in Dictionary(grouping: saved, by: \.appKey) {
            var candidates = liveByApp[app] ?? []
            var remaining = savedGroup
            var scored: [(Double, Int, Int)] = []
            for (i, s) in remaining.enumerated() {
                for (j, l) in candidates.enumerated() { scored.append((score(s, l), i, j)) }
            }
            scored.sort { $0.0 > $1.0 }
            var usedS = Set<Int>(), usedL = Set<Int>()
            for (_, i, j) in scored where !usedS.contains(i) && !usedL.contains(j) {
                usedS.insert(i); usedL.insert(j)
                pairs.append((remaining[i], candidates[j]))
            }
            remaining = remaining.enumerated().filter { !usedS.contains($0.offset) }.map(\.element)
            candidates = []
            unmatched += remaining
        }
        return (pairs, unmatched)
    }

    // MARK: restore

    static func restore(_ layout: SavedLayout, options: RestoreOptions, log: (String) -> Void) -> RestoreReport {
        var report = RestoreReport()
        guard AX.isTrusted else {
            report.problems.append(String(localized: "Accessibility permission missing"))
            log(String(localized: "Accessibility permission missing — cannot move windows"))
            return report
        }

        if options.launchMissingApps { launchMissingApps(layout, log: log) }

        let initialSnap = SpaceCatalog.snapshot()
        let frontApp = NSWorkspace.shared.frontmostApplication
        let frontWindow = frontApp.flatMap { AX.element(AXUIElementCreateApplication($0.processIdentifier), kAXFocusedWindowAttribute) }

        let live = WindowCatalog.liveWindows(visitDesktops: true, onlyApps: Set(layout.windows.map(\.appKey)), log: log)
        let (pairs, unmatched) = match(layout.windows, live)
        report.missing = unmatched.map { "\($0.appName) — \($0.title)" }
        let runningKeys = Set(NSWorkspace.shared.runningApplications.map { $0.bundleIdentifier ?? $0.localizedName ?? "?" })
        for m in unmatched {
            log(runningKeys.contains(m.appKey)
                ? String(localized: "Not found: \(m.appName) “\(m.title)”")
                : String(localized: "Not running: \(m.appName)"))
        }

        // API moves are invisible and fast, drag moves switch desktops; do the
        // former first, then sort drags by display/desktop to minimise switching.
        var deferred: [(SavedWindow, LiveWindow, SpaceInfo, CGRect)] = []

        for (saved, w) in pairs {
            report.matched += 1
            let snap = SpaceCatalog.snapshot()
            let (frame, displayUUID) = targetFrame(for: saved, in: layout, snap: snap)

            if w.isMinimized { AX.set(w.element, kAXMinimizedAttribute, false) }

            // Cross-display: moving the frame moves the window to that display's current Space.
            if let cur = w.spaceIDs.compactMap(snap.space(id:)).first, cur.displayUUID != displayUUID {
                AX.setFrame(w.element, frame)
                Thread.sleep(forTimeInterval: 0.1)
            }

            var target: SpaceInfo?
            if !saved.onAllDesktops, saved.desktopIndex > 0 {
                // Use the order from the start: macOS may reorder desktops as we visit them.
                let desktops = initialSnap.desktops(on: displayUUID)
                if let t = initialSnap.desktop(index: saved.desktopIndex, on: displayUUID) {
                    target = t
                } else if let last = desktops.last {
                    target = last
                    let msg = String(localized: "Desktop \(saved.desktopIndex) does not exist on that display — \(saved.appName) goes to desktop \(last.desktopIndex)")
                    report.problems.append(msg); log(msg)
                }
            }

            if let target, !SpaceCatalog.spaces(forWindow: w.windowID).elementsEqual([target.id]) {
                if options.moveMethod != .dragOnly,
                   SpaceMover.move(w, to: target, method: .apiOnly, log: { _ in }) {
                    report.moved += 1
                } else if options.moveMethod != .apiOnly {
                    deferred.append((saved, w, target, frame))
                    continue
                } else {
                    let msg = String(localized: "\(saved.appName) “\(saved.title)”: could not move to desktop \(target.desktopIndex)")
                    report.problems.append(msg); log(msg)
                }
            }
            applyFrame(saved, w, frame, options: options, report: &report, log: log)
        }

        deferred.sort { ($0.2.displayUUID, $0.2.desktopIndex) < ($1.2.displayUUID, $1.2.desktopIndex) }
        for (saved, w, target, frame) in deferred {
            let fresh = WindowCatalog.refreshed(w)
            if SpaceMover.move(fresh, to: target, method: .dragOnly, log: log) {
                report.moved += 1
            } else {
                report.problems.append(String(localized: "\(saved.appName) “\(saved.title)”: could not move to desktop \(target.desktopIndex)"))
            }
            applyFrame(saved, w, frame, options: options, report: &report, log: log)
        }

        if options.returnToOriginalDesktop {
            if !deferred.isEmpty, let frontApp, let frontWindow {
                AX.focus(window: frontWindow, pid: frontApp.processIdentifier)
                Thread.sleep(forTimeInterval: 0.3)
            }
            returnToDesktops(of: initialSnap, log: log)
        }

        report.finishedAt = Date()
        log(report.summary)
        return report
    }

    private static func returnToDesktops(of snap: SpaceSnapshot, log: (String) -> Void) {
        for (display, sid) in snap.currentByDisplay {
            guard let s = snap.space(id: sid), s.isDesktop, SpaceCatalog.currentSpace(on: display) != sid else { continue }
            SpaceMover.switchDesktop(to: s, log: log)
        }
    }

    private static func applyFrame(_ saved: SavedWindow, _ w: LiveWindow, _ frame: CGRect, options: RestoreOptions,
                                   report: inout RestoreReport, log: (String) -> Void) {
        // Fixed-size windows reject the size change even when they already match.
        let accepted = AX.setFrame(w.element, frame)
        let matches = AX.frame(w.element).map {
            abs($0.minX - frame.minX) < 3 && abs($0.minY - frame.minY) < 3
                && abs($0.width - frame.width) < 3 && abs($0.height - frame.height) < 3
        } ?? false
        if accepted || matches {
            report.resized += 1
        } else {
            log(String(localized: "\(saved.appName) “\(saved.title)”: the app refused to change size/position"))
        }
        if options.restoreMinimized, saved.isMinimized {
            AX.set(w.element, kAXMinimizedAttribute, true)
        }
    }

    /// Saved frame, translated onto the main display if the original display is gone
    /// or has moved, and clamped to the display bounds.
    static func targetFrame(for saved: SavedWindow, in layout: SavedLayout, snap: SpaceSnapshot) -> (CGRect, String) {
        let savedDisplay = layout.displays.first { $0.uuid == saved.displayUUID }
        guard let display = snap.display(uuid: saved.displayUUID) ?? snap.mainDisplay else {
            return (saved.frame, saved.displayUUID)
        }
        var f = saved.frame
        if let sd = savedDisplay, sd.frame != display.frame {
            f.origin.x = display.frame.minX + (saved.frame.minX - sd.frame.minX)
            f.origin.y = display.frame.minY + (saved.frame.minY - sd.frame.minY)
        }
        if display.uuid != saved.displayUUID || savedDisplay?.frame != display.frame {
            f.size.width = min(f.width, display.frame.width)
            f.size.height = min(f.height, display.frame.height)
            f.origin.x = min(max(f.minX, display.frame.minX), display.frame.maxX - f.width)
            f.origin.y = min(max(f.minY, display.frame.minY), display.frame.maxY - f.height)
        }
        return (f, display.uuid)
    }

    // MARK: launching

    private static func launchMissingApps(_ layout: SavedLayout, log: (String) -> Void) {
        let running = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        var expected: [String: Int] = [:]
        var urls: [String: URL] = [:]
        for w in layout.windows {
            guard let b = w.bundleID, !running.contains(b) else { continue }
            expected[b, default: 0] += 1
            if urls[b] == nil {
                urls[b] = NSWorkspace.shared.urlForApplication(withBundleIdentifier: b)
                    ?? w.appPath.map { URL(fileURLWithPath: $0) }
            }
        }
        guard !expected.isEmpty else { return }

        let group = DispatchGroup()
        let errors = NSMutableArray()
        defer { for e in errors { log(e as! String) } }
        for (b, url) in urls {
            group.enter()
            log(String(localized: "Launching \(url.deletingPathExtension().lastPathComponent)"))
            let cfg = NSWorkspace.OpenConfiguration()
            cfg.activates = false
            NSWorkspace.shared.openApplication(at: url, configuration: cfg) { _, err in
                if let err { objc_sync_enter(errors); errors.add(String(localized: "Could not launch \(b): \(err.localizedDescription)")); objc_sync_exit(errors) }
                group.leave()
            }
        }
        _ = group.wait(timeout: .now() + 15)

        // Wait until the freshly launched apps have opened (roughly) as many windows as saved.
        let deadline = Date().addingTimeInterval(15)
        while Date() < deadline {
            let ready = expected.allSatisfy { b, n in
                guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: b).first else { return false }
                return AX.windows(ofApp: app.processIdentifier).count >= n
            }
            if ready { break }
            Thread.sleep(forTimeInterval: 0.5)
        }
        Thread.sleep(forTimeInterval: 0.5)
    }
}
