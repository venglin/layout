import AppKit
import ApplicationServices
import Carbon.HIToolbox

/// Moves windows between Spaces. macOS has no public API for this, so we try, in order:
///  1. SkyLight "compat workspace" trick (works without SIP on recent macOS),
///  2. SLSMoveWindowsToManagedSpace (works on older macOS),
///  3. Simulated title-bar drag + Ctrl+←/→ (what a human would do; always works when
///     "Move left/right a space" shortcuts are enabled, but visibly switches Spaces).
/// Every step is verified with SLSCopySpacesForWindows.
enum SpaceMover {
    enum Method: String, CaseIterable, Identifiable {
        case automatic, apiOnly, dragOnly
        var id: String { rawValue }
        var label: String {
            switch self {
            case .automatic: String(localized: "Automatic (API, then drag)")
            case .apiOnly: String(localized: "Private API only (no desktop switching)")
            case .dragOnly: String(localized: "Drag simulation only")
            }
        }
    }

    private static func isOn(_ wid: CGWindowID, _ sid: UInt64) -> Bool {
        SpaceCatalog.spaces(forWindow: wid) == [sid]
    }

    private static func waitUntil(_ timeout: TimeInterval, poll: TimeInterval = 0.05, _ cond: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if cond() { return true }
            Thread.sleep(forTimeInterval: poll)
        }
        return cond()
    }

    static func move(_ w: LiveWindow, to target: SpaceInfo, method: Method, log: (String) -> Void) -> Bool {
        if isOn(w.windowID, target.id) { return true }

        if method != .dragOnly {
            if let setCompat = Private.spaceSetCompatID, let setWS = Private.setWindowListWorkspace {
                let cid = Private.cid
                let workspace: Int32 = 0x7961_6265
                _ = setCompat(cid, target.id, workspace)
                var wid = UInt32(w.windowID)
                _ = setWS(cid, &wid, 1, workspace)
                _ = setCompat(cid, target.id, 0)
                if waitUntil(0.3, { isOn(w.windowID, target.id) }) { return true }
            }
            if let mv = Private.moveWindowsToManagedSpace {
                mv(Private.cid, [NSNumber(value: w.windowID)] as CFArray, target.id)
                if waitUntil(0.3, { isOn(w.windowID, target.id) }) { return true }
            }
            if method == .apiOnly {
                log(String(localized: "\(w.appName) “\(w.title)”: private API did not move the window"))
                return false
            }
        }
        return dragMove(w, to: target, log: log)
    }

    // MARK: keyboard / mouse simulation

    private static let source = CGEventSource(stateID: .hidSystemState)

    private static func pressSpaceArrow(right: Bool) {
        let key = CGKeyCode(right ? kVK_RightArrow : kVK_LeftArrow)
        let flags: CGEventFlags = [.maskControl, .maskSecondaryFn, .maskNumericPad]
        for down in [true, false] {
            let e = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: down)
            e?.flags = flags
            e?.post(tap: .cghidEventTap)
            Thread.sleep(forTimeInterval: 0.02)
        }
        releaseModifiers()
    }

    private static let clickModifiers: CGEventFlags = [.maskControl, .maskCommand, .maskAlternate, .maskShift]

    /// The flags of a synthetic key event stay latched in the system. Without this reset the
    /// next click becomes Ctrl+click: it opens a context menu and the drag picks an item.
    private static func releaseModifiers() {
        let e = CGEvent(source: source)
        e?.type = .flagsChanged
        e?.flags = []
        e?.post(tap: .cghidEventTap)
        Thread.sleep(forTimeInterval: 0.02)
    }

    private static var modifiersAreUp: Bool {
        CGEventSource.flagsState(.combinedSessionState).isDisjoint(with: clickModifiers)
            && CGEventSource.flagsState(.hidSystemState).isDisjoint(with: clickModifiers)
    }

    private static func mouse(_ type: CGEventType, _ p: CGPoint) {
        let e = CGEvent(mouseEventSource: source, mouseType: type, mouseCursorPosition: p, mouseButton: .left)
        e?.flags = []
        e?.post(tap: .cghidEventTap)
    }

    /// Show the given desktop using Ctrl+←/→. Desktops are tracked by id because macOS
    /// may reorder them while we work ("rearrange Spaces based on most recent use").
    @discardableResult
    static func switchDesktop(to space: SpaceInfo, log: (String) -> Void) -> Bool {
        let displayUUID = space.displayUUID
        for _ in 0 ..< 20 {
            let snap = SpaceCatalog.snapshot()
            guard let curID = snap.currentByDisplay[displayUUID],
                  let cur = snap.space(id: curID), let target = snap.space(id: space.id)
            else { return false }
            if cur.id == target.id { return true }
            // Fullscreen spaces sit between desktops; compare positions in the full list.
            let all = snap.spacesByDisplay[displayUUID] ?? []
            let ci = all.firstIndex(of: cur) ?? 0, ti = all.firstIndex(of: target) ?? 0
            if let d = snap.display(uuid: displayUUID) {
                CGWarpMouseCursorPosition(CGPoint(x: d.frame.midX, y: d.frame.midY))
            }
            pressSpaceArrow(right: ti > ci)
            if !waitUntil(1.0, { SpaceCatalog.currentSpace(on: displayUUID) != curID }) {
                log(String(localized: "Could not switch desktops with Ctrl+←/→ — check System Settings › Keyboard › Keyboard Shortcuts › Mission Control"))
                return false
            }
            Thread.sleep(forTimeInterval: 0.15)
        }
        return false
    }

    private static func bounds(_ wid: CGWindowID) -> CGRect? {
        guard let d = (CGWindowListCopyWindowInfo([.optionIncludingWindow], wid) as? [[String: Any]])?.first,
              let b = d[kCGWindowBounds as String] as? NSDictionary else { return nil }
        return CGRect(dictionaryRepresentation: b)
    }

    /// Frontmost normal window under a point, so we never drag somebody else's window.
    private static func topWindow(at p: CGPoint) -> CGWindowID? {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        for d in list where (d[kCGWindowLayer as String] as? Int) == 0 && (d[kCGWindowAlpha as String] as? Double ?? 1) > 0 {
            if let b = d[kCGWindowBounds as String] as? NSDictionary, let r = CGRect(dictionaryRepresentation: b), r.contains(p) {
                return d[kCGWindowNumber as String] as? CGWindowID
            }
        }
        return nil
    }

    /// Spots that are blank title bar in every app: right next to the traffic lights.
    /// Anything further along the top edge may be a tab, a button or a search field.
    static func safeGrabPoints(_ w: LiveWindow) -> [CGPoint] {
        guard let win = AX.frame(w.element) else { return [] }
        guard let close = AX.element(w.element, kAXCloseButtonAttribute).flatMap(AX.frame),
              close.width > 0, win.contains(close) else {
            // Some apps (Java) do not report their buttons. Accept the usual title bar spot
            // only if the system says it is the bare window itself.
            let p = CGPoint(x: win.minX + min(90, win.width / 2), y: win.minY + 12)
            var hit: AXUIElement?
            let app = AXUIElementCreateApplication(w.pid)
            guard AXUIElementCopyElementAtPosition(app, Float(p.x), Float(p.y), &hit) == .success,
                  let hit, AX.role(hit) == kAXWindowRole else { return [] }
            return [p]
        }
        let last = [kAXZoomButtonAttribute, kAXMinimizeButtonAttribute]
            .compactMap { AX.element(w.element, $0).flatMap(AX.frame) }
            .filter { $0.width > 0 && win.contains($0) }
            .max { $0.maxX < $1.maxX } ?? close
        var points = [CGPoint(x: last.maxX + 5, y: last.midY)]
        if close.minY - win.minY >= 8 { points.append(CGPoint(x: close.midX, y: win.minY + (close.minY - win.minY) * 0.6)) }
        return points.filter { win.contains($0) && !hitsControl(at: $0, pid: w.pid, window: win) }
    }

    /// Diagnostics for --dump: what sits next to the traffic lights. Does not click.
    static func describeGrab(_ w: LiveWindow) -> String {
        guard let win = AX.frame(w.element) else { return "no frame" }
        let buttons = [kAXCloseButtonAttribute, kAXMinimizeButtonAttribute, kAXZoomButtonAttribute]
            .map { AX.element(w.element, $0).flatMap(AX.frame) }
        guard let r = buttons.compactMap({ $0 }).filter({ $0.width > 0 }).max(by: { $0.maxX < $1.maxX }) else { return "no buttons" }
        let p = CGPoint(x: r.maxX + 5, y: r.midY)
        var hit: AXUIElement?
        let e = AXUIElementCopyElementAtPosition(AXUIElementCreateApplication(w.pid), Float(p.x), Float(p.y), &hit)
        var actions: CFArray?
        if let hit { AXUIElementCopyActionNames(hit, &actions) }
        return "inside=\(win.contains(r)) at=\(p) err=\(e.rawValue) role=\(hit.flatMap(AX.role) ?? "-") size=\(hit.flatMap(AX.frame).map { "\($0)" } ?? "-") actions=\(actions as? [String] ?? [])"
    }

    /// True unless we can positively tell that the point is not an interactive element.
    private static func hitsControl(at p: CGPoint, pid: pid_t, window win: CGRect) -> Bool {
        var hit: AXUIElement?
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 1.0)
        guard AXUIElementCopyElementAtPosition(app, Float(p.x), Float(p.y), &hit) == .success, let hit,
              let role = AX.role(hit) else { return true }
        let passive: Set<String> = [kAXWindowRole, kAXToolbarRole, kAXGroupRole, kAXSplitGroupRole, kAXTabGroupRole, "AXWebArea"]
        if !passive.contains(role) { return true }
        var actions: CFArray?
        AXUIElementCopyActionNames(hit, &actions)
        guard (actions as? [String] ?? []).contains(kAXPressAction) else { return false }
        // Gecko (Thunderbird, Firefox) reports the toolbar background as a pressable group.
        // A group spanning at least half of the window is background, not a button.
        guard role == kAXGroupRole, let hitFrame = AX.frame(hit) else { return true }
        return hitFrame.width < win.width / 2
    }

    /// Presses the mouse on blank title bar and confirms the window follows the cursor.
    /// On success the button stays down and the current cursor position is returned.
    private static func grabTitleBar(_ w: LiveWindow) -> CGPoint? {
        for p in safeGrabPoints(w) {
            // Never click while a modifier is down, ours or one held by the user.
            guard waitUntil(2.0, { modifiersAreUp }) else { return nil }
            guard topWindow(at: p) == w.windowID, let before = bounds(w.windowID) else { continue }
            CGWarpMouseCursorPosition(p)
            mouse(.mouseMoved, p)
            Thread.sleep(forTimeInterval: 0.05)
            mouse(.leftMouseDown, p)
            Thread.sleep(forTimeInterval: 0.12)
            var q = p
            for _ in 0 ..< 4 {
                q.x += 4
                q.y += 2
                mouse(.leftMouseDragged, q)
                Thread.sleep(forTimeInterval: 0.03)
            }
            if waitUntil(0.4, { bounds(w.windowID).map { $0.origin != before.origin } ?? false }) { return q }
            mouse(.leftMouseUp, q)
            Thread.sleep(forTimeInterval: 0.15)
        }
        return nil
    }

    private static func dragMove(_ w: LiveWindow, to target: SpaceInfo, log: (String) -> Void) -> Bool {
        let snap = SpaceCatalog.snapshot()
        let current = SpaceCatalog.spaces(forWindow: w.windowID).compactMap(snap.space(id:)).first
        guard let src = current, src.isDesktop else {
            log(String(localized: "\(w.appName) “\(w.title)”: cannot tell which desktop the window is on"))
            return false
        }
        guard src.displayUUID == target.displayUUID else {
            log(String(localized: "\(w.appName) “\(w.title)”: the window is on a different display than the target desktop"))
            return false
        }
        let originalCursor = CGEvent(source: nil)?.location ?? .zero
        defer { CGWarpMouseCursorPosition(originalCursor) }

        if AX.bool(w.element, kAXMinimizedAttribute) == true {
            AX.set(w.element, kAXMinimizedAttribute, false)
            Thread.sleep(forTimeInterval: 0.3)
        }

        // 1. Make the window's desktop visible and the window frontmost.
        AX.focus(window: w.element, pid: w.pid)
        if !waitUntil(1.0, { SpaceCatalog.currentSpace(on: src.displayUUID) == src.id }) {
            guard switchDesktop(to: src, log: log) else { return false }
            AX.focus(window: w.element, pid: w.pid)
        }
        Thread.sleep(forTimeInterval: 0.25)

        // 2. Grab the title bar.
        guard let grab = grabTitleBar(w) else {
            log(String(localized: "\(w.appName) “\(w.title)”: could not grab the title bar"))
            log("  grab points=\(safeGrabPoints(w)) \(describeGrab(w)) top=\(safeGrabPoints(w).map { topWindow(at: $0) ?? 0 }) window=\(w.windowID) modifiersUp=\(modifiersAreUp)")
            return false
        }

        // 3. Walk to the target desktop while holding the window.
        var ok = true
        var trace = ["grab=\(Int(grab.x)),\(Int(grab.y))"]
        func note(_ step: String) {
            let cur = SpaceCatalog.currentSpace(on: target.displayUUID) ?? 0
            let b = bounds(w.windowID).map { "\(Int($0.minX)),\(Int($0.minY))" } ?? "?"
            let held = CGEventSource.buttonState(.combinedSessionState, button: .left)
            trace.append("\(step): shown=\(cur) window=\(SpaceCatalog.spaces(forWindow: w.windowID)) at=\(b) held=\(held)")
        }
        note("start")
        for _ in 0 ..< 20 {
            let s = SpaceCatalog.snapshot()
            guard let curID = s.currentByDisplay[target.displayUUID], let cur = s.space(id: curID) else { ok = false; break }
            if cur.id == target.id { break }
            let all = s.spacesByDisplay[target.displayUUID] ?? []
            let ci = all.firstIndex(of: cur) ?? 0, ti = all.firstIndex(where: { $0.id == target.id }) ?? 0
            pressSpaceArrow(right: ti > ci)
            if !waitUntil(1.2, { SpaceCatalog.currentSpace(on: target.displayUUID) != curID }) {
                log(String(localized: "Ctrl+←/→ does not switch desktops — enable these shortcuts in System Settings › Keyboard › Keyboard Shortcuts › Mission Control"))
                ok = false
                break
            }
            Thread.sleep(forTimeInterval: 0.2)
            note("switched")
        }
        Thread.sleep(forTimeInterval: 0.15)
        mouse(.leftMouseUp, grab)
        Thread.sleep(forTimeInterval: 0.2)
        note("released")

        if ok, waitUntil(0.8, { isOn(w.windowID, target.id) }) { return true }
        log(String(localized: "\(w.appName) “\(w.title)”: dragging did not move the window (unusual title bar?)"))
        log("  drag trace, target=\(target.id): " + trace.joined(separator: "; "))
        return false
    }
}
