import SwiftUI

extension Color {
    static let flare = Color(red: 1, green: 0.48, blue: 0.24)
}

struct WelcomeView: View {
    let isAllowed: Bool
    let allow: () -> Void
    let finish: () -> Void

    private static var reason: String {
        let reason = "Flare only needs Accessibility access, to turn the names you type into emoji. What you type stays on your Mac."
        // System Settings renamed the list in macOS 27
        guard #available(macOS 27, *) else { return reason }
        return reason + " macOS lists it as Device Control and Data Access."
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 56, height: 56)
                .accessibilityHidden(true)
            TypingDemo()
                .padding(.top, 32)
            Spacer()
            Text(isAllowed ? "You’re all set" : "Meet Flare")
                .font(.system(size: 15, weight: .semibold))
            Text(isAllowed
                ? "Flare is in your menu bar."
                : Self.reason)
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 340, alignment: .leading)
                .padding(.top, 4)
            Button(isAllowed ? "Done" : "Allow Access", action: isAllowed ? finish : allow)
                .buttonStyle(.glassProminent)
                .controlSize(.large)
                .tint(.flare)
                .keyboardShortcut(.defaultAction)
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(.top, 20)
        }
        .padding(.top, 52)
        .padding([.horizontal, .bottom], 28)
        .frame(width: 440, height: 380)
        .background(Color(nsColor: .windowBackgroundColor))
        .ignoresSafeArea()
        .animation(.easeOut(duration: 0.25), value: isAllowed)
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
