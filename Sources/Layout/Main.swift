import AppKit
import SwiftUI

struct LayoutApp: App {
    @StateObject private var model = AppModel.shared

    var body: some Scene {
        MenuBarExtra("Layout", systemImage: "rectangle.3.group") {
            MenuContent().environmentObject(model)
        }
        Window("Layout — układy okien", id: "manager") {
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
            print("""
            Layout — zapis i przywracanie układu okien i biurek

              Layout                     uruchamia aplikację w pasku menu
              Layout --list              lista zapisanych układów
              Layout --save NAZWA        zapisuje bieżący układ (nadpisuje istniejący o tej nazwie)
              Layout --restore NAZWA     przywraca układ
              Layout --dump              diagnostyka: monitory, biurka, okna
            """)
        case "--list":
            for (i, l) in store.load().enumerated() { print("\(i + 1). \(l.name)  (\(l.windows.count) okien)") }
        case "--save":
            guard args.count > 1 else { log("Podaj nazwę"); exit(2) }
            guard AX.isTrusted else { log("Brak uprawnień Dostępności dla tego procesu"); exit(1) }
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
            guard args.count > 1, let l = store.load().first(where: { $0.name == args[1] }) else { log("Nie ma takiego układu"); exit(2) }
            let r = LayoutEngine.restore(l, options: .fromDefaults(), log: log)
            exit(r.problems.isEmpty && r.missing.isEmpty ? 0 : 3)
        case "--dump":
            dump()
        default:
            log("Nieznana opcja \(cmd), zobacz --help"); exit(2)
        }
        return true
    }

    private static func dump() {
        print("Accessibility trusted: \(AX.isTrusted)")
        print("Private API:", Private.availability().sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value ? "ok" : "BRAK")" }.joined(separator: " "))
        let snap = SpaceCatalog.snapshot()
        for d in snap.displays {
            print("\nMonitor \(d.name) \(d.uuid) \(d.frame)")
            for s in snap.spacesByDisplay[d.uuid] ?? [] {
                let cur = snap.currentByDisplay[d.uuid] == s.id ? " *" : ""
                print("  space id=\(s.id) type=\(s.type) desktop=\(s.desktopIndex)\(cur)")
            }
        }
        let t0 = Date()
        let windows = WindowCatalog.liveWindows { print("  [ax] \($0)") }
        print("\nOkna (\(windows.count), \(String(format: "%.2f", Date().timeIntervalSince(t0)))s):")
        for w in windows {
            let desk = w.spaceIDs.compactMap(snap.space(id:)).map { "\($0.desktopIndex)" }.joined(separator: ",")
            print("  [\(w.windowID)] \(w.appName) „\(w.title)” \(w.frame) biurko=\(desk)\(w.isMinimized ? " min" : "")")
        }
    }
}
