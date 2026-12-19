import AppKit
import Combine
import ServiceManagement
import SwiftUI

@MainActor
final class AppModel: ObservableObject {
    static let shared = AppModel()

    @Published private(set) var layouts: [SavedLayout] = []
    @Published private(set) var axTrusted = AX.isTrusted
    @Published private(set) var busy: String?
    @Published private(set) var lastReport: RestoreReport?
    @Published private(set) var logLines: [String] = []

    private var timer: Timer?

    init() {
        layouts = LayoutStore.shared.load()
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                let t = AX.isTrusted
                if t != self.axTrusted { self.axTrusted = t }
            }
        }
        updateHotKeys()
    }

    // MARK: log

    nonisolated func log(_ s: String) {
        let line = "\(Date().formatted(date: .omitted, time: .standard))  \(s)"
        LogFile.append("\(Date().formatted(.iso8601))  \(s)")
        Task { @MainActor in
            self.logLines.append(line)
            if self.logLines.count > 500 { self.logLines.removeFirst(self.logLines.count - 500) }
        }
    }

    // MARK: persistence

    private func persist() {
        do { try LayoutStore.shared.save(layouts) } catch { log(String(localized: "Save error: \(error.localizedDescription)")) }
        updateHotKeys()
    }

    func rename(_ id: UUID, to name: String) {
        guard let i = layouts.firstIndex(where: { $0.id == id }), !name.isEmpty else { return }
        layouts[i].name = name
        layouts[i].updatedAt = Date()
        persist()
    }

    func delete(_ id: UUID) {
        layouts.removeAll { $0.id == id }
        persist()
    }

    func move(from: IndexSet, to: Int) {
        layouts.move(fromOffsets: from, toOffset: to)
        persist()
    }

    func removeWindow(_ windowID: UUID, from layoutID: UUID) {
        guard let i = layouts.firstIndex(where: { $0.id == layoutID }) else { return }
        layouts[i].windows.removeAll { $0.id == windowID }
        layouts[i].updatedAt = Date()
        persist()
    }

    // MARK: actions

    private func ensureTrusted() -> Bool {
        axTrusted = AX.isTrusted
        if !axTrusted {
            AX.requestTrust()
            log(String(localized: "Accessibility permission required (System Settings › Privacy & Security › Accessibility)"))
        }
        return axTrusted
    }

    func requestAccessibility() {
        AX.requestTrust()
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }

    func promptSaveNew() {
        guard ensureTrusted() else { return }
        let def = String(localized: "Layout \(layouts.count + 1)")
        guard let name = Self.askForName(title: String(localized: "Save current window layout"), defaultValue: def) else { return }
        capture { [weak self] new in
            var l = new
            l.name = name
            self?.layouts.append(l)
            self?.persist()
        }
    }

    func overwrite(_ id: UUID) {
        guard ensureTrusted(), let name = layouts.first(where: { $0.id == id })?.name else { return }
        let alert = NSAlert()
        alert.messageText = String(localized: "Overwrite layout “\(name)” with the current window arrangement?")
        alert.addButton(withTitle: String(localized: "Overwrite"))
        alert.addButton(withTitle: String(localized: "Cancel"))
        NSApp.activate()
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        capture { [weak self] new in
            guard let self, let i = self.layouts.firstIndex(where: { $0.id == id }) else { return }
            self.layouts[i].windows = new.windows
            self.layouts[i].displays = new.displays
            self.layouts[i].updatedAt = Date()
            self.persist()
        }
    }

    private func capture(_ done: @escaping (SavedLayout) -> Void) {
        guard busy == nil else { return }
        busy = String(localized: "Saving…")
        Task.detached { [weak self] in
            guard let self else { return }
            let l = LayoutEngine.capture(name: "", log: self.log)
            await MainActor.run {
                self.busy = nil
                done(l)
            }
        }
    }

    func restore(_ id: UUID) {
        guard busy == nil, ensureTrusted(), let layout = layouts.first(where: { $0.id == id }) else { return }
        busy = String(localized: "Restoring “\(layout.name)”…")
        log(String(localized: "— Restoring “\(layout.name)” —"))
        let options = RestoreOptions.fromDefaults()
        Task.detached { [weak self] in
            guard let self else { return }
            let report = LayoutEngine.restore(layout, options: options, log: self.log)
            await MainActor.run {
                self.busy = nil
                self.lastReport = report
            }
        }
    }

    // MARK: hotkeys / login item

    func updateHotKeys() {
        HotKeys.shared.unregisterAll()
        guard UserDefaults.standard.object(forKey: Settings.hotkeysEnabled) as? Bool ?? true else { return }
        for (i, l) in layouts.prefix(9).enumerated() {
            let id = l.id
            HotKeys.shared.register(id: UInt32(i + 1), keyCode: HotKeys.digitKeyCodes[i], modifiers: HotKeys.modifiers) { [weak self] in
                self?.restore(id)
            }
        }
    }

    var launchAtLogin: Bool {
        get { SMAppService.mainApp.status == .enabled }
        set {
            do {
                if newValue { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            } catch {
                log(String(localized: "Could not change launch at login: \(error.localizedDescription)"))
            }
            objectWillChange.send()
        }
    }

    // MARK: language

    /// "" = follow the system, otherwise a language code stored in this app's AppleLanguages.
    static var currentLanguageOverride: String {
        guard UserDefaults.standard.persistentDomain(forName: Bundle.main.bundleIdentifier ?? "")?["AppleLanguages"] != nil,
              let first = UserDefaults.standard.stringArray(forKey: "AppleLanguages")?.first
        else { return "" }
        return String(first.prefix(2))
    }

    func setLanguage(_ code: String) {
        guard code != Self.currentLanguageOverride else { return }
        if code.isEmpty {
            UserDefaults.standard.removeObject(forKey: "AppleLanguages")
        } else {
            UserDefaults.standard.set([code], forKey: "AppleLanguages")
        }
        let alert = NSAlert()
        alert.messageText = String(localized: "Restart Layout to apply the language change?")
        alert.addButton(withTitle: String(localized: "Restart Now"))
        alert.addButton(withTitle: String(localized: "Later"))
        NSApp.activate()
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "sleep 0.5; /usr/bin/open \"$0\"", Bundle.main.bundlePath]
        try? p.run()
        NSApp.terminate(nil)
    }

    // MARK: helpers

    static func askForName(title: String, defaultValue: String) -> String? {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = String(localized: "Layout name:")
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        field.stringValue = defaultValue
        alert.accessoryView = field
        alert.addButton(withTitle: String(localized: "Save"))
        alert.addButton(withTitle: String(localized: "Cancel"))
        NSApp.activate()
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        let name = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? defaultValue : name
    }
}
