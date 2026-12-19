import AppKit
import SwiftUI

struct LayoutApp: App {
    @StateObject private var model = AppModel.shared

    var body: some Scene {
        MenuBarExtra("Layout", systemImage: "rectangle.3.group") {
            MenuContent().environmentObject(model)
        }
        Window("Layout — Window Layouts", id: "manager") {
            ManagerView().environmentObject(model)
        }
        .defaultSize(width: 860, height: 540)
    }
}

@main
enum Entry {
    static func main() {
        if CLI.run(Array(CommandLine.arguments.dropFirst())) { exit(0) }
        LayoutApp.main()
    }
}

/// Command line interface — handy for scripting (Shortcuts, Raycast, skhd…) and diagnostics.
enum CLI {
    static func run(_ args: [String]) -> Bool {
        guard let cmd = args.first, cmd.hasPrefix("--") else { return false }
        let store = LayoutStore.shared
        let log: (String) -> Void = { FileHandle.standardError.write(($0 + "\n").data(using: .utf8)!) }

        switch cmd {
        case "--help":
            print(String(localized: """
            Layout — save and restore window and desktop arrangements

              Layout                     starts the menu bar app
              Layout --list              lists saved layouts
              Layout --save NAME         saves the current layout (replaces one with the same name)
              Layout --restore NAME      restores a layout
                       [--only APP]      only windows of this app
              Layout --dump              diagnostics: displays, desktops, windows
            """))
        case "--list":
            for (i, l) in store.load().enumerated() { print(String(localized: "\(i + 1). \(l.name)  (windows: \(l.windows.count))")) }
        case "--save":
            guard args.count > 1 else { log(String(localized: "Please provide a name")); exit(2) }
            guard AX.isTrusted else { log(String(localized: "This process has no Accessibility permission")); exit(1) }
            var layouts = store.load()
            var new = LayoutEngine.capture(name: args[1], log: log)
            if let i = layouts.firstIndex(where: { $0.name == args[1] }) {
                new.id = layouts[i].id
                new.createdAt = layouts[i].createdAt
                layouts[i] = new
            } else {
                layouts.append(new)
            }
            do { try store.save(layouts) } catch { log("\(error)"); exit(1) }
        case "--restore":
            guard args.count > 1, let l = store.load().first(where: { $0.name == args[1] }) else { log(String(localized: "No such layout")); exit(2) }
            var layout = l
            if let i = args.firstIndex(of: "--only") {
                let name = i + 1 < args.count ? args[i + 1].lowercased() : ""
                layout.windows.removeAll { $0.appName.lowercased() != name }
                guard !layout.windows.isEmpty else { log(String(localized: "No such app in this layout")); exit(2) }
            }
            let r = LayoutEngine.restore(layout, options: .fromDefaults(), log: { s in
                log(s)
                LogFile.append("\(Date().formatted(.iso8601))  [cli] \(s)")
            })
            LogFile.flush()
            exit(r.problems.isEmpty && r.missing.isEmpty ? 0 : 3)
        case "--dump":
            dump()
        case "--self-test":
            SelfTest.run()
        default:
            log(String(localized: "Unknown option \(cmd), see --help")); exit(2)
        }
        return true
    }

    private static func dump() {
        print("Accessibility trusted: \(AX.isTrusted)")
        print("Private API:", Private.availability().sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value ? "ok" : "MISSING")" }.joined(separator: " "))
        let snap = SpaceCatalog.snapshot()
        for d in snap.displays {
            print("\nDisplay \(d.name) \(d.uuid) \(d.frame)")
            for s in snap.spacesByDisplay[d.uuid] ?? [] {
                let cur = snap.currentByDisplay[d.uuid] == s.id ? " *" : ""
                print("  space id=\(s.id) type=\(s.type) desktop=\(s.desktopIndex)\(cur)")
            }
        }
        let t0 = Date()
        let windows = WindowCatalog.liveWindows { print("  [ax] \($0)") }
        print("\nWindows (\(windows.count), \(String(format: "%.2f", Date().timeIntervalSince(t0)))s):")
        for w in windows {
            let desk = w.spaceIDs.compactMap(snap.space(id:)).map { "\($0.desktopIndex)" }.joined(separator: ",")
            print("  [\(w.windowID)] \(w.appName) “\(w.title)” \(w.frame) desktop=\(desk)\(w.isMinimized ? " min" : "") grab=\(SpaceMover.safeGrabPoints(w)) \(SpaceMover.describeGrab(w))")
        }
    }
}
