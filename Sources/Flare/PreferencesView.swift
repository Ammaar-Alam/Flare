import AppKit
import ServiceManagement
import SwiftUI

/// Preferences with a toolbar of tabs, like other Mac apps
final class PreferencesController: NSTabViewController {
    init(settings: Settings, importRocket: @escaping () -> Int?) {
        super.init(nibName: nil, bundle: nil)
        tabStyle = .toolbar
        // keeps the window's title when the tab changes
        canPropagateSelectedChildViewControllerTitle = false
        add("General", "gearshape", GeneralTab(settings: settings, importRocket: importRocket))
        add("Typing", "keyboard", TypingTab(settings: settings))
        add("Popup", "list.bullet.rectangle", PopupTab(settings: settings))
        add("Exceptions", "nosign", ExceptionsTab(settings: settings))
    }

    required init?(coder: NSCoder) { nil }

    private func add(_ title: String, _ symbol: String, _ view: some View) {
        let host = NSHostingController(rootView: view.formStyle(.grouped).tint(.flare).frame(width: 480).fixedSize(horizontal: false, vertical: true))
        host.sizingOptions = .preferredContentSize
        let tab = NSTabViewItem(viewController: host)
        tab.label = title
        tab.image = NSImage(systemSymbolName: symbol, accessibilityDescription: title)
        addTabViewItem(tab)
    }
}

struct GeneralTab: View {
    @Bindable var settings: Settings
    let importRocket: () -> Int?
    @State private var opensAtLogin = SMAppService.mainApp.status == .enabled
    @State private var imported: Int?

    var body: some View {
        Form {
            Section {
                Toggle("Start at login", isOn: $opensAtLogin)
                    .onChange(of: opensAtLogin) { setLogin() }
                Toggle(isOn: $settings.current.showsMenuBarIcon) {
                    Text("Show in menu bar")
                    if !settings.current.showsMenuBarIcon { Text("Open Flare again to come back here.") }
                }
            }
            Section {
                LabeledContent("Browse & Search shortcut") { ShortcutField(shortcut: $settings.current.browseShortcut) }
                Picker("Emoji names", selection: $settings.current.language) {
                    Text("System language").tag(Preferences.Language.system)
                    Text("English").tag(Preferences.Language.english)
                    Text("Français").tag(Preferences.Language.french)
                }
            }
            Section {
                Toggle("Speak the selected emoji with VoiceOver", isOn: $settings.current.speaksWithVoiceOver)
                Slider(value: $settings.current.speechRate, in: 0.3...0.7) { Text("Speaking rate") } minimumValueLabel: { Text("Slow").foregroundStyle(Color.secondary) } maximumValueLabel: { Text("Fast").foregroundStyle(Color.secondary) }
                    .disabled(!settings.current.speaksWithVoiceOver)
            }
            Section {
                Toggle("Include beta versions in updates", isOn: $settings.current.includesBetas)
                if RocketImport.isAvailable {
                    LabeledContent {
                        Button("Import") {
                            imported = importRocket()
                            opensAtLogin = SMAppService.mainApp.status == .enabled
                        }
                    } label: {
                        Text("Counts and settings from Rocket")
                        if let imported { Text("\(imported.formatted()) uses imported") }
                    }
                }
            }
        }
    }

    private func setLogin() {
        let service = SMAppService.mainApp
        guard opensAtLogin != (service.status == .enabled) else { return }
        report { try opensAtLogin ? service.register() : service.unregister() }
        opensAtLogin = service.status == .enabled
    }
}

struct TypingTab: View {
    @Bindable var settings: Settings

    var body: some View {
        Form {
            Section {
                LabeledContent("Trigger key") {
                    TextField("Trigger key", text: trigger).labelsHidden()
                        .textFieldStyle(.plain)
                        .multilineTextAlignment(.center)
                        .frame(width: 36, height: 24)
                        .background(.quaternary, in: .rect(cornerRadius: 6))
                }
                Toggle("Type it twice to start", isOn: $settings.current.isDoubleTrigger)
                Picker("Open the popup after", selection: $settings.current.popupLength) {
                    ForEach(1..<5) { Text($0 == 1 ? "1 letter" : "\($0) letters").tag($0) }
                }
            }
            Section {
                Toggle(isOn: $settings.current.relatedWords) {
                    Text("Search related words")
                    Text("“suspicious” finds 🤨")
                }
                Toggle(isOn: $settings.current.skippedLetters) {
                    Text("Allow missing letters")
                    Text("“rckt” finds 🚀")
                }
            }
            Section {
                Toggle("Also copy what you insert", isOn: $settings.current.copiesToClipboard)
            }
        }
    }

    /// Keeps the newest character, if it can be told apart from a name
    private var trigger: Binding<String> {
        Binding { settings.current.trigger } set: { text in
            let typed = text.count > 1 && text.hasPrefix(settings.current.trigger) ? text.last : text.first
            guard let typed, !typed.isLetter, !typed.isNumber, !typed.isWhitespace, typed.isASCII || typed.isPunctuation else { return }
            settings.current.trigger = String(typed)
        }
    }
}

struct PopupTab: View {
    @Bindable var settings: Settings

    private static let samples = [
        Match(item: Item(kind: .emoji, category: "", content: "👋", name: "", shortcodes: [], tones: ["👋🏻", "👋🏼", "👋🏽", "👋🏾", "👋🏿"]), shortcode: "wave"),
        Match(item: Item(kind: .emoji, category: "", content: "🌊", name: "", shortcodes: []), shortcode: "ocean", word: "wave")
    ]

    var body: some View {
        Form {
            Section {
                PopupView(matches: Self.samples, selected: 0, tone: settings.current.skinTone, size: settings.current.popupSize, onPick: { _ in }, onBrowse: {})
                    .frame(width: settings.current.popupSize.width)
                    .frame(maxWidth: .infinity)
                    .frame(height: Preferences.PopupSize.large.frame(rows: 2).height + 24)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                    .animation(.easeOut(duration: 0.2), value: settings.current.popupSize)
            }
            Section {
                Picker("Size", selection: $settings.current.popupSize) {
                    Text("Small").tag(Preferences.PopupSize.small)
                    Text("Regular").tag(Preferences.PopupSize.regular)
                    Text("Large").tag(Preferences.PopupSize.large)
                }
                .pickerStyle(.segmented)
                Picker("Theme", selection: $settings.current.theme) {
                    Text("System").tag(Preferences.Theme.system)
                    Text("Light").tag(Preferences.Theme.light)
                    Text("Dark").tag(Preferences.Theme.dark)
                }
                .pickerStyle(.segmented)
                Picker("Skin tone", selection: $settings.current.skinTone) {
                    ForEach(Array(["👍", "👍🏻", "👍🏼", "👍🏽", "👍🏾", "👍🏿"].enumerated()), id: \.offset) { Text($1).tag($0) }
                }
                .pickerStyle(.segmented)
            }
        }
    }
}

struct ExceptionsTab: View {
    @Bindable var settings: Settings
    @State private var website = ""

    var body: some View {
        Form {
            Section("Flare is off in these apps") {
                list(apps.map(\.id), remove: { id in settings.current.disabledApps.removeAll { $0 == id } }) { id in
                    if let url = apps.first(where: { $0.id == id })?.url {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().frame(width: 20, height: 20)
                        Text(url.deletingPathExtension().lastPathComponent)
                    }
                }
                Button("Add App…", action: chooseApp)
            }
            Section("And on these websites") {
                list(settings.current.disabledWebsites, remove: { site in settings.current.disabledWebsites.removeAll { $0 == site } }) { Text($0) }
                TextField("Add a website", text: $website, prompt: Text("example.com"))
                    .labelsHidden()
                    .onSubmit(addWebsite)
            }
        }
        .frame(height: 460)
    }

    /// Apps that are not on this Mac stay on the list, but are not shown
    private var apps: [(id: String, url: URL)] {
        settings.current.disabledApps.compactMap { id in NSWorkspace.shared.urlForApplication(withBundleIdentifier: id).map { (id, $0) } }
    }

    private func list(_ entries: [String], remove: @escaping (String) -> Void, @ViewBuilder label: @escaping (String) -> some View) -> some View {
        ForEach(entries, id: \.self) { entry in
            HStack(spacing: 8) {
                label(entry)
                Spacer()
                Button("Remove", systemImage: "minus.circle") { remove(entry) }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .tint(.secondary)
            }
        }
    }

    private func chooseApp() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(filePath: "/Applications")
        guard panel.runModal() == .OK, let url = panel.url, let id = Bundle(url: url)?.bundleIdentifier,
              !settings.current.disabledApps.contains(id) else { return }
        settings.current.disabledApps.append(id)
    }

    private func addWebsite() {
        let entry = website.trimmingCharacters(in: .whitespaces)
        guard entry.contains("."), !settings.current.disabledWebsites.contains(entry) else { return }
        settings.current.disabledWebsites.append(entry)
        website = ""
    }
}

/// Click, then press the keys
private struct ShortcutField: View {
    @Binding var shortcut: Preferences.Shortcut?
    @State private var monitor: Any?

    var body: some View {
        HStack {
            Button(monitor != nil ? "Press the keys" : shortcut?.label ?? "Record") { monitor == nil ? record() : stop() }
            if shortcut != nil, monitor == nil {
                Button("Remove", systemImage: "xmark.circle.fill") { shortcut = nil }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
            }
        }
        .onDisappear(perform: stop)
    }

    private func record() {
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let modifiers = event.modifierFlags.intersection([.command, .control, .option, .shift])
            // escape cancels, and a key alone could no longer be typed
            if event.keyCode != 53 {
                guard !modifiers.subtracting(.shift).isEmpty else { return nil }
                shortcut = .init(key: event.keyCode, modifiers: modifiers, label: Self.label(for: event, modifiers))
            }
            stop()
            return nil
        }
    }

    private func stop() {
        monitor.map(NSEvent.removeMonitor)
        monitor = nil
    }

    private static func label(for event: NSEvent, _ modifiers: NSEvent.ModifierFlags) -> String {
        let symbols: [(NSEvent.ModifierFlags, String)] = [(.control, "⌃"), (.option, "⌥"), (.shift, "⇧"), (.command, "⌘")]
        let key = event.keyCode == 49 ? "Space" : event.characters(byApplyingModifiers: [])?.uppercased() ?? ""
        return symbols.filter { modifiers.contains($0.0) }.map(\.1).joined() + key
    }
}
