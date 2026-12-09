import CoreGraphics
import Foundation

struct SavedLayout: Codable, Identifiable, Hashable {
    var id = UUID()
    var name: String
    var createdAt = Date()
    var updatedAt = Date()
    var displays: [SavedDisplay]
    var windows: [SavedWindow]
}

struct SavedDisplay: Codable, Hashable {
    var uuid: String
    var name: String
    /// Global coordinates, top-left origin (same space as CGDisplayBounds / AX).
    var frame: CGRect
    var desktopCount: Int
}

struct SavedWindow: Codable, Hashable, Identifiable {
    var id = UUID()
    var bundleID: String?
    var appName: String
    var appPath: String?
    var title: String
    /// Only meaningful within the same login session; used as a strong matching hint.
    var windowID: UInt32
    /// Global coordinates, top-left origin.
    var frame: CGRect
    var displayUUID: String
    /// 1-based index among regular desktops of `displayUUID`; 0 = unknown.
    var desktopIndex: Int
    var onAllDesktops: Bool
    var isMinimized: Bool

    var appKey: String { bundleID ?? appName }
}

struct RestoreReport {
    var matched = 0
    var moved = 0
    var resized = 0
    var missing: [String] = []
    var problems: [String] = []
    var finishedAt = Date()

    var summary: String {
        var s = "Przywrócono \(matched) okien"
        if moved > 0 { s += ", przeniesiono między biurkami: \(moved)" }
        if !missing.isEmpty { s += ", brak: \(missing.count)" }
        if !problems.isEmpty { s += ", problemy: \(problems.count)" }
        return s
    }
}
