import AppKit
import SwiftUI

struct MenuContent: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        if let busy = model.busy {
            Text(busy)
            Divider()
        }
        if !model.axTrusted {
            Button("⚠️ Grant Accessibility Permission…") { model.requestAccessibility() }
            Divider()
        }

        Button("Save Current Layout…") { model.promptSaveNew() }

        if !model.layouts.isEmpty {
            Section("Restore") {
                ForEach(Array(model.layouts.enumerated()), id: \.element.id) { i, l in
                    if i < 9 {
                        Button(l.name) { model.restore(l.id) }
                            .keyboardShortcut(KeyEquivalent(Character("\(i + 1)")), modifiers: [.control, .option, .command])
                    } else {
                        Button(l.name) { model.restore(l.id) }
                    }
                }
            }
            Menu("Overwrite with Current Layout") {
                ForEach(model.layouts) { l in Button(l.name) { model.overwrite(l.id) } }
            }
        }

        if let r = model.lastReport {
            Divider()
            Text(r.summary)
        }

        Divider()
        Button("Manage Layouts…") {
            openWindow(id: "manager")
            NSApp.activate()
        }
        .keyboardShortcut(",")
        Button("Quit Layout") { NSApp.terminate(nil) }
            .keyboardShortcut("q")
    }
}

// MARK: - Manager window

struct ManagerView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        TabView {
            LayoutsTab().tabItem { Label("Layouts", systemImage: "rectangle.3.group") }
            SettingsTab().tabItem { Label("Settings", systemImage: "gearshape") }
            LogTab().tabItem { Label("Log", systemImage: "list.bullet.rectangle") }
        }
        .padding(.top, 4)
        .frame(minWidth: 760, minHeight: 460)
    }
}

struct LayoutsTab: View {
    @EnvironmentObject var model: AppModel
    @State private var selection: UUID?

    var body: some View {
        NavigationSplitView {
            List(selection: $selection) {
                ForEach(Array(model.layouts.enumerated()), id: \.element.id) { i, l in
                    HStack {
                        Text(l.name)
                        Spacer()
                        if i < 9 { Text(verbatim: "⌃⌥⌘\(i + 1)").foregroundStyle(.secondary).font(.caption) }
                    }
                    .tag(l.id)
                    .contextMenu {
                        Button("Restore") { model.restore(l.id) }
                        Button("Rename…") { rename(l) }
                        Button("Overwrite with Current Layout") { model.overwrite(l.id) }
                        Divider()
                        Button("Delete", role: .destructive) { model.delete(l.id) }
                    }
                }
                .onMove { model.move(from: $0, to: $1) }
            }
            .navigationSplitViewColumnWidth(min: 200, ideal: 230)
            .safeAreaInset(edge: .bottom) {
                Button {
                    model.promptSaveNew()
                } label: {
                    Label("Save Current Layout", systemImage: "plus")
                        .frame(maxWidth: .infinity)
                }
                .padding(8)
                .disabled(model.busy != nil)
            }
        } detail: {
            if let id = selection, let layout = model.layouts.first(where: { $0.id == id }) {
                LayoutDetail(layout: layout)
            } else {
                ContentUnavailableView("Select a Layout", systemImage: "rectangle.3.group",
                                       description: Text("Save the current window arrangement, then restore it with one click or the ⌃⌥⌘1…9 shortcuts."))
            }
        }
    }

    private func rename(_ l: SavedLayout) {
        if let n = AppModel.askForName(title: String(localized: "Rename Layout"), defaultValue: l.name) { model.rename(l.id, to: n) }
    }
}

struct LayoutDetail: View {
    @EnvironmentObject var model: AppModel
    let layout: SavedLayout

    private struct Group: Identifiable {
        let id: String
        let title: String
        let windows: [SavedWindow]
    }

    private var groups: [Group] {
        let names = Dictionary(layout.displays.map { ($0.uuid, $0.name) }, uniquingKeysWith: { a, _ in a })
        let multi = Set(layout.windows.map(\.displayUUID)).count > 1
        let grouped = Dictionary(grouping: layout.windows) { "\($0.displayUUID)|\($0.onAllDesktops ? -1 : $0.desktopIndex)" }
        return grouped.map { key, ws in
            let w = ws[0]
            var t = w.onAllDesktops ? String(localized: "All Desktops")
                : (w.desktopIndex > 0 ? String(localized: "Desktop \(w.desktopIndex)") : String(localized: "Unknown Desktop"))
            if multi { t = "\(names[w.displayUUID] ?? String(localized: "Display")) — \(t)" }
            return Group(id: key, title: t, windows: ws.sorted { ($0.appName, $0.title) < ($1.appName, $1.title) })
        }
        .sorted { a, b in
            let ia = a.windows[0].onAllDesktops ? 999 : a.windows[0].desktopIndex
            let ib = b.windows[0].onAllDesktops ? 999 : b.windows[0].desktopIndex
            return (a.windows[0].displayUUID, ia) < (b.windows[0].displayUUID, ib)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading) {
                    Text(layout.name).font(.title2.bold())
                    Text("Windows: \(layout.windows.count) · updated \(layout.updatedAt.formatted(date: .abbreviated, time: .shortened))")
                        .foregroundStyle(.secondary).font(.callout)
                }
                Spacer()
                Button("Overwrite") { model.overwrite(layout.id) }
                Button("Restore") { model.restore(layout.id) }
                    .buttonStyle(.borderedProminent)
                    .disabled(model.busy != nil)
            }
            .padding()
            Divider()
            List {
                ForEach(groups) { g in
                    Section(g.title) {
                        ForEach(g.windows) { w in
                            WindowRow(window: w)
                                .contextMenu {
                                    Button("Remove from Layout", role: .destructive) { model.removeWindow(w.id, from: layout.id) }
                                }
                        }
                    }
                }
            }
        }
    }
}

struct WindowRow: View {
    let window: SavedWindow

    private var icon: NSImage {
        if let b = window.bundleID, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: b) {
            return NSWorkspace.shared.icon(forFile: url.path)
        }
        if let p = window.appPath { return NSWorkspace.shared.icon(forFile: p) }
        return NSWorkspace.shared.icon(for: .application)
    }

    var body: some View {
        HStack {
            Image(nsImage: icon).resizable().frame(width: 22, height: 22)
            VStack(alignment: .leading, spacing: 1) {
                Text(window.appName).fontWeight(.medium)
                Group {
                    if window.title.isEmpty { Text("(untitled)") } else { Text(window.title) }
                }
                .foregroundStyle(.secondary).font(.caption).lineLimit(1)
            }
            Spacer()
            if window.isMinimized { Image(systemName: "minus.square").foregroundStyle(.secondary).help("Minimized") }
            Text(verbatim: "\(Int(window.frame.minX)),\(Int(window.frame.minY))  \(Int(window.frame.width))×\(Int(window.frame.height))")
                .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
        }
    }
}

struct SettingsTab: View {
    @EnvironmentObject var model: AppModel
    @AppStorage(Settings.launchMissingApps) private var launchMissingApps = false
    @AppStorage(Settings.moveMethod) private var moveMethod = SpaceMover.Method.automatic.rawValue
    @AppStorage(Settings.restoreMinimized) private var restoreMinimized = true
    @AppStorage(Settings.returnToOriginalDesktop) private var returnToOriginalDesktop = true
    @AppStorage(Settings.hotkeysEnabled) private var hotkeysEnabled = true
    @State private var language = AppModel.currentLanguageOverride

    var body: some View {
        Form {
            Section("Permissions") {
                HStack {
                    Image(systemName: model.axTrusted ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(model.axTrusted ? .green : .orange)
                    Text(model.axTrusted ? "Accessibility access: granted" : "Accessibility access: not granted")
                    Spacer()
                    if !model.axTrusted { Button("Open Settings…") { model.requestAccessibility() } }
                }
            }
            Section("Restoring") {
                Toggle("Launch missing apps", isOn: $launchMissingApps)
                Toggle("Restore minimized state", isOn: $restoreMinimized)
                Toggle("Return to the previous desktop afterwards", isOn: $returnToOriginalDesktop)
                Picker("Moving between desktops", selection: $moveMethod) {
                    ForEach(SpaceMover.Method.allCases) { Text($0.label).tag($0.rawValue) }
                }
                Text("Dragging requires the “Move left a space” / “Move right a space” (⌃← / ⌃→) shortcuts to be enabled in System Settings › Keyboard › Keyboard Shortcuts › Mission Control.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("General") {
                Picker("Language", selection: $language) {
                    Text("System").tag("")
                    Text(verbatim: "English").tag("en")
                    Text(verbatim: "Polski").tag("pl")
                }
                .onChange(of: language) { model.setLanguage(language) }
                Toggle("Global shortcuts ⌃⌥⌘1…9 restore layouts", isOn: $hotkeysEnabled)
                    .onChange(of: hotkeysEnabled) { model.updateHotKeys() }
                Toggle("Launch at login", isOn: Binding(get: { model.launchAtLogin }, set: { model.launchAtLogin = $0 }))
                LabeledContent("Layouts file") {
                    Button(LayoutStore.shared.url.path(percentEncoded: false)) {
                        NSWorkspace.shared.activateFileViewerSelecting([LayoutStore.shared.url])
                    }
                    .buttonStyle(.link)
                }
            }
        }
        .formStyle(.grouped)
    }
}

struct LogTab: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        ScrollViewReader { proxy in
            List(Array(model.logLines.enumerated()), id: \.offset) { i, line in
                Text(line).font(.system(.caption, design: .monospaced)).textSelection(.enabled).id(i)
            }
            .onChange(of: model.logLines.count) { proxy.scrollTo(model.logLines.count - 1) }
        }
        .safeAreaInset(edge: .bottom) {
            HStack {
                Button("Show Log File") { NSWorkspace.shared.activateFileViewerSelecting([LogFile.url]) }
                Spacer()
                Button("Copy All") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(model.logLines.joined(separator: "\n"), forType: .string)
                }
                .disabled(model.logLines.isEmpty)
            }
            .padding(8)
            .background(.bar)
        }
    }
}
