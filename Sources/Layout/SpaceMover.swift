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
    }

    private static func mouse(_ type: CGEventType, _ p: CGPoint) {
        let e = CGEvent(mouseEventSource: source, mouseType: type, mouseCursorPosition: p, mouseButton: .left)
        e?.post(tap: .cghidEventTap)
    }

    /// Switch the given display to the desktop with `index` using Ctrl+←/→.
    @discardableResult
    static func switchDesktop(on displayUUID: String, to index: Int, log: (String) -> Void) -> Bool {
        for _ in 0 ..< 20 {
            let snap = SpaceCatalog.snapshot()
            guard let curID = snap.currentByDisplay[displayUUID],
                  let cur = snap.space(id: curID), let target = snap.desktop(index: index, on: displayUUID)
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
            guard switchDesktop(on: src.displayUUID, to: src.desktopIndex, log: log) else { return false }
            AX.focus(window: w.element, pid: w.pid)
        }
        Thread.sleep(forTimeInterval: 0.25)

        // 2. Grab the title bar (right of the traffic lights).
        guard let frame = AX.frame(w.element) else { return false }
        let grab = CGPoint(x: frame.minX + min(90, frame.width / 2), y: frame.minY + 12)
        CGWarpMouseCursorPosition(grab)
        Thread.sleep(forTimeInterval: 0.05)
        mouse(.leftMouseDown, grab)
        Thread.sleep(forTimeInterval: 0.1)
        mouse(.leftMouseDragged, CGPoint(x: grab.x + 1, y: grab.y))
        Thread.sleep(forTimeInterval: 0.05)
        mouse(.leftMouseDragged, grab)
        Thread.sleep(forTimeInterval: 0.1)

        // 3. Walk to the target desktop while holding the window.
        var ok = true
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
        }
        Thread.sleep(forTimeInterval: 0.15)
        mouse(.leftMouseUp, grab)
        Thread.sleep(forTimeInterval: 0.2)

        if ok, waitUntil(0.8, { isOn(w.windowID, target.id) }) { return true }
        log(String(localized: "\(w.appName) “\(w.title)”: dragging did not move the window (unusual title bar?)"))
        return false
    }
}
