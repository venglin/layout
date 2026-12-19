import AppKit
import ApplicationServices

enum AX {
    static var isTrusted: Bool { AXIsProcessTrusted() }

    static func requestTrust() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }

    // MARK: attributes

    static func copy(_ el: AXUIElement, _ attr: String) -> CFTypeRef? {
        var v: CFTypeRef?
        guard AXUIElementCopyAttributeValue(el, attr as CFString, &v) == .success else { return nil }
        return v
    }

    static func string(_ el: AXUIElement, _ attr: String) -> String? { copy(el, attr) as? String }

    static func bool(_ el: AXUIElement, _ attr: String) -> Bool? { (copy(el, attr) as? NSNumber)?.boolValue }

    static func elements(_ el: AXUIElement, _ attr: String) -> [AXUIElement] {
        guard let v = copy(el, attr), CFGetTypeID(v) == CFArrayGetTypeID() else { return [] }
        return (v as! [AnyObject]).compactMap { o in
            CFGetTypeID(o) == AXUIElementGetTypeID() ? (o as! AXUIElement) : nil
        }
    }

    static func element(_ el: AXUIElement, _ attr: String) -> AXUIElement? {
        guard let v = copy(el, attr), CFGetTypeID(v) == AXUIElementGetTypeID() else { return nil }
        return (v as! AXUIElement)
    }

    static func role(_ el: AXUIElement) -> String? { string(el, kAXRoleAttribute) }
    static func subrole(_ el: AXUIElement) -> String? { string(el, kAXSubroleAttribute) }
    static func title(_ el: AXUIElement) -> String? { string(el, kAXTitleAttribute) }

    static func windowID(_ el: AXUIElement) -> CGWindowID? {
        guard let fn = Private.axGetWindow else { return nil }
        var wid: CGWindowID = 0
        return fn(el, &wid) == .success && wid != 0 ? wid : nil
    }

    static func frame(_ el: AXUIElement) -> CGRect? {
        guard let pv = copy(el, kAXPositionAttribute), CFGetTypeID(pv) == AXValueGetTypeID(),
              let sv = copy(el, kAXSizeAttribute), CFGetTypeID(sv) == AXValueGetTypeID()
        else { return nil }
        var p = CGPoint.zero, s = CGSize.zero
        AXValueGetValue(pv as! AXValue, .cgPoint, &p)
        AXValueGetValue(sv as! AXValue, .cgSize, &s)
        return CGRect(origin: p, size: s)
    }

    @discardableResult
    static func setPosition(_ el: AXUIElement, _ p: CGPoint) -> Bool {
        var p = p
        guard let v = AXValueCreate(.cgPoint, &p) else { return false }
        return AXUIElementSetAttributeValue(el, kAXPositionAttribute as CFString, v) == .success
    }

    @discardableResult
    static func setSize(_ el: AXUIElement, _ s: CGSize) -> Bool {
        var s = s
        guard let v = AXValueCreate(.cgSize, &s) else { return false }
        return AXUIElementSetAttributeValue(el, kAXSizeAttribute as CFString, v) == .success
    }

    /// Position → size → position: the second move fixes cases where the size change
    /// was clamped because the window was still partially off-screen.
    @discardableResult
    static func setFrame(_ el: AXUIElement, _ r: CGRect) -> Bool {
        let a = setPosition(el, r.origin)
        let b = setSize(el, r.size)
        let c = setPosition(el, r.origin)
        return (a || c) && b
    }

    @discardableResult
    static func set(_ el: AXUIElement, _ attr: String, _ value: Bool) -> Bool {
        AXUIElementSetAttributeValue(el, attr as CFString, value as CFBoolean) == .success
    }

    static func raise(_ el: AXUIElement) {
        AXUIElementPerformAction(el, kAXRaiseAction as CFString)
    }

    /// Bring the window's app to front and the window to the top of it.
    static func focus(window el: AXUIElement, pid: pid_t) {
        let app = AXUIElementCreateApplication(pid)
        set(app, kAXFrontmostAttribute, true)
        NSRunningApplication(processIdentifier: pid)?.activate()
        set(el, kAXMainAttribute, true)
        raise(el)
    }

    // MARK: window discovery

    static func windows(ofApp pid: pid_t) -> [AXUIElement] {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 1.0)
        return elements(app, kAXWindowsAttribute)
    }

    /// AXWindows usually only lists windows on the active Space. Windows on other
    /// Spaces can still be reached by synthesizing remote tokens for element ids
    /// (technique used by yabai). Window ids are small, so a short scan is enough.
    /// A window whose desktop has not been shown since its app started has no AX
    /// element at all yet; WindowCatalog visits that desktop instead.
    static func bruteForceWindows(pid: pid_t, wanted: Set<CGWindowID>, budget: TimeInterval = 2.0) -> [CGWindowID: AXUIElement] {
        guard let create = Private.axCreateWithRemoteToken, !wanted.isEmpty else { return [:] }
        var found: [CGWindowID: AXUIElement] = [:]
        var token = Data(count: 20)
        token.withUnsafeMutableBytes { p in
            p.storeBytes(of: Int32(pid), toByteOffset: 0, as: Int32.self)
            p.storeBytes(of: Int32(0), toByteOffset: 4, as: Int32.self)
            p.storeBytes(of: Int32(0x636F_636F), toByteOffset: 8, as: Int32.self)
        }
        let deadline = Date().addingTimeInterval(budget)
        for eid in UInt64(0) ..< 0x1000 {
            token.withUnsafeMutableBytes { p in p.storeBytes(of: eid, toByteOffset: 12, as: UInt64.self) }
            guard let el = create(token as CFData)?.takeRetainedValue() else { continue }
            AXUIElementSetMessagingTimeout(el, 0.2)
            if role(el) == kAXWindowRole as String, let wid = windowID(el), wanted.contains(wid) {
                found[wid] = el
                if found.count == wanted.count { break }
            }
            if eid & 0xFF == 0, Date() > deadline { break }
        }
        return found
    }
}
