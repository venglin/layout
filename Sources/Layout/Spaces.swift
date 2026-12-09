import AppKit
import ColorSync
import CoreGraphics

struct DisplayInfo: Hashable {
    let displayID: CGDirectDisplayID
    let uuid: String
    let name: String
    /// Global coordinates, top-left origin.
    let frame: CGRect
}

struct SpaceInfo: Hashable {
    let id: UInt64
    let uuid: String
    /// 0 = regular desktop, 4 = fullscreen app space.
    let type: Int
    let displayUUID: String
    /// 1-based index among regular desktops on its display; 0 for fullscreen spaces.
    let desktopIndex: Int

    var isDesktop: Bool { type == 0 }
}

struct SpaceSnapshot {
    var displays: [DisplayInfo] = []
    var spacesByDisplay: [String: [SpaceInfo]] = [:]
    var currentByDisplay: [String: UInt64] = [:]

    func space(id: UInt64) -> SpaceInfo? {
        for list in spacesByDisplay.values { if let s = list.first(where: { $0.id == id }) { return s } }
        return nil
    }

    func desktops(on displayUUID: String) -> [SpaceInfo] {
        (spacesByDisplay[displayUUID] ?? []).filter(\.isDesktop)
    }

    func desktop(index: Int, on displayUUID: String) -> SpaceInfo? {
        let list = desktops(on: displayUUID)
        guard index >= 1, index <= list.count else { return nil }
        return list[index - 1]
    }

    func display(uuid: String) -> DisplayInfo? { displays.first { $0.uuid == uuid } }

    var mainDisplay: DisplayInfo? {
        displays.first { $0.displayID == CGMainDisplayID() } ?? displays.first
    }

    func display(for rect: CGRect) -> DisplayInfo? {
        var best: (DisplayInfo, CGFloat)?
        for d in displays {
            let i = d.frame.intersection(rect)
            let area = i.isNull ? 0 : i.width * i.height
            if area > (best?.1 ?? 0) { best = (d, area) }
        }
        return best?.0 ?? mainDisplay
    }
}

enum SpaceCatalog {
    static func displayUUID(_ id: CGDirectDisplayID) -> String {
        guard let u = CGDisplayCreateUUIDFromDisplayID(id)?.takeRetainedValue(),
              let s = CFUUIDCreateString(nil, u) as String?
        else { return "display-\(id)" }
        return s
    }

    static func displays() -> [DisplayInfo] {
        NSScreen.screens.compactMap { screen in
            guard let num = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else { return nil }
            let id = CGDirectDisplayID(num.uint32Value)
            return DisplayInfo(displayID: id, uuid: displayUUID(id), name: screen.localizedName, frame: CGDisplayBounds(id))
        }
    }

    static func snapshot() -> SpaceSnapshot {
        var snap = SpaceSnapshot()
        snap.displays = displays()
        let mainUUID = displayUUID(CGMainDisplayID())

        guard let fn = Private.copyManagedDisplaySpaces,
              let arr = fn(Private.cid)?.takeRetainedValue() as? [NSDictionary]
        else { return snap }

        for d in arr {
            var duuid = d["Display Identifier"] as? String ?? "Main"
            if duuid == "Main" { duuid = mainUUID }
            if let cur = d["Current Space"] as? NSDictionary, let sid = spaceID(cur) {
                snap.currentByDisplay[duuid] = sid
            }
            var list: [SpaceInfo] = []
            var idx = 0
            for s in (d["Spaces"] as? [NSDictionary]) ?? [] {
                guard let sid = spaceID(s) else { continue }
                let type = (s["type"] as? NSNumber)?.intValue ?? 0
                if type == 0 { idx += 1 }
                list.append(SpaceInfo(id: sid, uuid: s["uuid"] as? String ?? "", type: type,
                                      displayUUID: duuid, desktopIndex: type == 0 ? idx : 0))
            }
            snap.spacesByDisplay[duuid] = list
        }
        return snap
    }

    private static func spaceID(_ d: NSDictionary) -> UInt64? {
        ((d["ManagedSpaceID"] ?? d["id64"]) as? NSNumber)?.uint64Value
    }

    static func spaces(forWindow wid: CGWindowID) -> [UInt64] {
        guard let fn = Private.copySpacesForWindows,
              let arr = fn(Private.cid, Private.allSpacesMask, [NSNumber(value: wid)] as CFArray)?.takeRetainedValue() as? [NSNumber]
        else { return [] }
        return arr.map(\.uint64Value)
    }

    static func currentSpace(on displayUUID: String) -> UInt64? {
        snapshot().currentByDisplay[displayUUID]
    }
}
