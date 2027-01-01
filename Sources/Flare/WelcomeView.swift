import SwiftUI

extension Color {
    static let flare = Color(red: 1, green: 0.48, blue: 0.24)
}

struct WelcomeView: View {
    enum Step { case access, rocket, ready }

    @State var step: Step
    let settings: Settings
    let allow: () -> Void
    /// Returns how many uses came along, nil when it failed
    let importRocket: () -> Int?
    let skipRocket: () -> Void
    let finish: () -> Void
    @State private var imported: Int?
    @State private var attempt = ""
    @FocusState private var isTrying: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 56, height: 56)
                .accessibilityHidden(true)
            Group {
                if step == .ready { trial } else { TypingDemo() }
            }
            .padding(.top, 32)
            Spacer()
            Text(title)
                .font(.system(size: 15, weight: .semibold))
            Text(detail)
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 340, alignment: .leading)
                .padding(.top, 4)
            buttons
                .controlSize(.large)
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(.top, 20)
        }
        .padding(.top, 52)
        .padding([.horizontal, .bottom], 28)
        .frame(width: 440, height: 380)
        .background(Color(nsColor: .windowBackgroundColor))
        .ignoresSafeArea()
        .animation(.easeOut(duration: 0.25), value: step)
    }

    private var trial: some View {
        TextField("Type \(shortcode)", text: $attempt)
            .textFieldStyle(.plain)
            .font(.system(size: 28, weight: .medium))
            .frame(height: 36)
            .focused($isTrying)
            .onAppear { isTrying = true }
    }

    @ViewBuilder private var buttons: some View {
        switch step {
        case .access:
            primary("Allow Access", action: allow)
        case .rocket:
            HStack {
                Button("Skip") {
                    skipRocket()
                    step = .ready
                }
                primary("Import") {
                    imported = importRocket()
                    if imported != nil { step = .ready }
                }
            }
        case .ready:
            primary("Done", action: finish)
        }
    }

    private func primary(_ title: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action).buttonStyle(.glassProminent).tint(.flare).keyboardShortcut(.defaultAction)
    }

    // MARK: text

    private var shortcode: String {
        let trigger = settings.current.trigger
        return (settings.current.isDoubleTrigger ? trigger + trigger : trigger) + "wave" + trigger
    }

    private var title: String {
        switch step {
        case .access: "Meet Flare"
        case .rocket: "Coming from Rocket?"
        case .ready: attempt.contains { !$0.isASCII } ? "You’re all set" : "Try it"
        }
    }

    private var detail: String {
        switch step {
        case .access:
            // System Settings renamed the list in macOS 27
            let name = if #available(macOS 27, *) { "Accessibility access (Device Control and Data Access)" } else { "Accessibility access" }
            return "Flare only needs \(name), to turn the names you type into emoji. What you type stays on your Mac."
        case .rocket:
            return "Bring your emoji counts, shortcuts and settings. Rocket quits afterwards, because both apps answer the same keys."
        case .ready:
            guard let imported else { return "It works like this in every app. Flare is in your menu bar." }
            let note = RocketImport.opensAtLogin ? " Rocket still opens when you log in, so move it to the Trash once you no longer need it." : ""
            return "\(imported.formatted()) uses came along, and your favorites are first in the list.\(note)"
        }
    }
}

/// Short messages being typed, each ending in a shortcode that turns into its emoji
private struct TypingDemo: View {
    private static let messages = [("we have liftoff ", ":rocket:", "🚀"), ("that’s so good ", ":fire:", "🔥"), ("see you there ", ":wave:", "👋")]
    @State private var text = messages[0].0
    @State private var ending = messages[0].2
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Text("\(text)\(Text(ending).foregroundStyle(Color.flare))")
            .font(.system(size: 28, weight: .medium))
            .frame(height: 36)
            .accessibilityHidden(true)
            .task { if !reduceMotion { try? await play() } }
    }

    private func play() async throws {
        while true {
            for (message, shortcode, emoji) in Self.messages {
                (text, ending) = ("", "")
                for character in message {
                    text.append(character)
                    try await Task.sleep(for: .milliseconds(45))
                }
                for character in shortcode {
                    ending.append(character)
                    try await Task.sleep(for: .milliseconds(85))
                }
                ending = emoji
                try await Task.sleep(for: .seconds(2))
            }
        }
    }
}
