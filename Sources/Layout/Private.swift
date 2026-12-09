import ApplicationServices
import Foundation

/// Private SkyLight / HIServices symbols, resolved at runtime with dlsym so a missing
/// symbol on a future macOS degrades gracefully instead of failing to launch.
enum Private {
    typealias ConnectionID = Int32

    private static let skyLight = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY)
    private static let rtldDefault = UnsafeMutableRawPointer(bitPattern: -2)

    private static func sym<T>(_ names: [String], as _: T.Type) -> T? {
        for name in names {
            if let h = skyLight, let p = dlsym(h, name) { return unsafeBitCast(p, to: T.self) }
            if let p = dlsym(rtldDefault, name) { return unsafeBitCast(p, to: T.self) }
        }
        return nil
    }

    // MARK: SkyLight

    typealias MainConnectionFn = @convention(c) () -> ConnectionID
    typealias CopyManagedDisplaySpacesFn = @convention(c) (ConnectionID) -> Unmanaged<CFArray>?
    typealias CopySpacesForWindowsFn = @convention(c) (ConnectionID, Int32, CFArray) -> Unmanaged<CFArray>?
    typealias MoveWindowsToManagedSpaceFn = @convention(c) (ConnectionID, CFArray, UInt64) -> Void
    typealias SpaceSetCompatIDFn = @convention(c) (ConnectionID, UInt64, Int32) -> Int32
    typealias SetWindowListWorkspaceFn = @convention(c) (ConnectionID, UnsafePointer<UInt32>, Int32, Int32) -> Int32

    static let mainConnectionID = sym(["SLSMainConnectionID", "CGSMainConnectionID"], as: MainConnectionFn.self)
    static let copyManagedDisplaySpaces = sym(["SLSCopyManagedDisplaySpaces", "CGSCopyManagedDisplaySpaces"], as: CopyManagedDisplaySpacesFn.self)
    static let copySpacesForWindows = sym(["SLSCopySpacesForWindows", "CGSCopySpacesForWindows"], as: CopySpacesForWindowsFn.self)
    static let moveWindowsToManagedSpace = sym(["SLSMoveWindowsToManagedSpace", "CGSMoveWindowsToManagedSpace"], as: MoveWindowsToManagedSpaceFn.self)
    static let spaceSetCompatID = sym(["SLSSpaceSetCompatID", "CGSSpaceSetCompatID"], as: SpaceSetCompatIDFn.self)
    static let setWindowListWorkspace = sym(["SLSSetWindowListWorkspace", "CGSSetWindowListWorkspace"], as: SetWindowListWorkspaceFn.self)

    static var cid: ConnectionID { mainConnectionID?() ?? 0 }

    /// kCGSAllSpacesMask
    static let allSpacesMask: Int32 = 0x7

    // MARK: HIServices

    typealias AXGetWindowFn = @convention(c) (AXUIElement, UnsafeMutablePointer<CGWindowID>) -> AXError
    typealias AXCreateWithRemoteTokenFn = @convention(c) (CFData) -> Unmanaged<AXUIElement>?

    static let axGetWindow = sym(["_AXUIElementGetWindow"], as: AXGetWindowFn.self)
    static let axCreateWithRemoteToken = sym(["_AXUIElementCreateWithRemoteToken"], as: AXCreateWithRemoteTokenFn.self)

    static func availability() -> [String: Bool] {
        [
            "MainConnectionID": mainConnectionID != nil,
            "CopyManagedDisplaySpaces": copyManagedDisplaySpaces != nil,
            "CopySpacesForWindows": copySpacesForWindows != nil,
            "MoveWindowsToManagedSpace": moveWindowsToManagedSpace != nil,
            "SpaceSetCompatID": spaceSetCompatID != nil,
            "SetWindowListWorkspace": setWindowListWorkspace != nil,
            "_AXUIElementGetWindow": axGetWindow != nil,
            "_AXUIElementCreateWithRemoteToken": axCreateWithRemoteToken != nil,
        ]
    }
}
