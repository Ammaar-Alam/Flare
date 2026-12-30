import SwiftUI

extension Color {
    static let flare = Color(red: 1, green: 0.44, blue: 0.24)
    static let duskTop = Color(red: 0.23, green: 0.16, blue: 0.55)
    static let duskBottom = Color(red: 0.07, green: 0.04, blue: 0.2)
}

struct WelcomeView: View {
    let isAllowed: Bool
    let allow: () -> Void
    let finish: () -> Void
    @State private var landed = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                LinearGradient(colors: [.duskTop, .duskBottom], startPoint: .top, endPoint: .bottom)
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .frame(width: 128, height: 128)
                    .shadow(color: .flare.opacity(0.45), radius: 36)
                    .offset(x: landed ? 0 : -180, y: landed ? 8 : 200)
                    .accessibilityHidden(true)
            }
            .frame(height: 232)
            .clipped()
            VStack(spacing: 6) {
                Text(isAllowed ? "You’re all set" : "Meet Flare")
                    .font(.system(size: 26, weight: .bold, design: .rounded))
                Text(isAllowed ? "Flare is ready when you are." : "Emoji at your fingertips, in every app.")
                    .font(.system(size: 14))
                    .foregroundStyle(.secondary)
            }
            .contentTransition(.opacity)
            .padding(.top, 28)
            Spacer()
            Button(action: isAllowed ? finish : allow) {
                Text(isAllowed ? "Done" : "Turn On Flare")
                    .font(.system(size: 14, weight: .semibold))
                    .frame(width: 200, height: 24)
            }
            .buttonStyle(.glassProminent)
            .tint(.flare)
            .keyboardShortcut(.defaultAction)
            Text(isAllowed ? " " : "macOS calls this Accessibility access.")
                .font(.system(size: 11))
                .foregroundStyle(.tertiary)
                .padding(.top, 10)
                .padding(.bottom, 22)
        }
        .frame(width: 440, height: 440)
        .background(Color(nsColor: .windowBackgroundColor))
        .ignoresSafeArea()
        .animation(.smooth, value: isAllowed)
        .onAppear {
            withAnimation(reduceMotion ? nil : .spring(duration: 0.9, bounce: 0.3)) { landed = true }
        }
    }
}
