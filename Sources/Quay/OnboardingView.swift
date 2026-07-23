import SwiftUI

// First-run walkthrough, shown once over the manage window.
struct OnboardingView: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage("didOnboard") private var didOnboard = false

    var body: some View {
        VStack(spacing: 18) {
            Image(systemName: "dock.rectangle")
                .font(.system(size: 40))
                .foregroundStyle(.teal)
            Text("Welcome to Quay").font(.title.bold())
            Text("One Dock per workflow — work, design, demo, personal —\nswitched in about a second.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)

            VStack(alignment: .leading, spacing: 14) {
                step("1.square.fill", "Save your first preset",
                     "Arrange the Dock how you like it, then New Preset → Save Current Dock.")
                step("2.square.fill", "Switch instantly",
                     "Click a preset, record a hotkey for it, or press ⌃⌥⌘0 to cycle.")
                step("3.square.fill", "Automate it",
                     "Auto-apply on a schedule, when a trigger app opens, when a display or Wi-Fi network connects (Smart Switch), or from the Apply Dock Preset action in Shortcuts.")
                step("clock.arrow.circlepath", "Never lose a layout",
                     "Every change lands in Dock Time Machine — restore any moment.")
            }
            .padding(.horizontal, 8)

            Button {
                didOnboard = true
                dismiss()
            } label: {
                Text("Get Started").fontWeight(.semibold).frame(minWidth: 160)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .keyboardShortcut(.defaultAction)
        }
        .padding(28)
        .frame(width: 460)
    }

    private func step(_ icon: String, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .font(.title3).foregroundStyle(.teal)
                .frame(width: 26)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.body.weight(.semibold))
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}
