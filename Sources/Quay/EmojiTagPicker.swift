import SwiftUI

// Icon chooser for a preset's emoji tag: a compact button that shows the
// current tag (or a placeholder) and pops a grid of curated emoji, with a
// free-form field for anything not in the grid.
struct EmojiTagPicker: View {
    @Binding var emoji: String
    @State private var showingPicker = false
    @State private var custom = ""

    private static let choices: [String] = [
        "💼", "🧑‍💻", "🎨", "✍️", "📚", "🔬", "🛠️", "⚙️",
        "🎬", "🎵", "🎧", "🎮", "📷", "🍿", "📺", "🎙️",
        "📈", "💰", "📅", "✉️", "💬", "🗂️", "🌐", "🖥️",
        "🚀", "🎯", "⚡️", "🔥", "🧠", "☕️", "🌙", "☀️",
        "🏠", "✈️", "🏋️", "🧘", "🔒", "🧪", "📦", "🌈",
    ]

    var body: some View {
        Button {
            showingPicker.toggle()
        } label: {
            Group {
                if emoji.isEmpty {
                    Image(systemName: "tag")
                        .foregroundStyle(.secondary)
                } else {
                    Text(emoji)
                }
            }
            .frame(width: 28, height: 20)
        }
        .popover(isPresented: $showingPicker, arrowEdge: .bottom) {
            picker
        }
    }

    var picker: some View {
        VStack(alignment: .leading, spacing: 8) {
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(30)), count: 8),
                      spacing: 2) {
                ForEach(Self.choices, id: \.self) { choice in
                    Button {
                        emoji = choice
                        showingPicker = false
                    } label: {
                        Text(choice)
                            .font(.system(size: 16))
                            .frame(width: 28, height: 28)
                            .background(
                                emoji == choice ? Color.accentColor.opacity(0.25) : .clear,
                                in: RoundedRectangle(cornerRadius: 6))
                    }
                    .buttonStyle(.plain)
                }
            }
            HStack(spacing: 6) {
                TextField("Other…", text: $custom)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { commitCustom() }
                Button("Set") { commitCustom() }
                    .disabled(custom.trimmingCharacters(in: .whitespaces).isEmpty)
                Spacer()
                Button("Clear") {
                    emoji = ""
                    showingPicker = false
                }
                .disabled(emoji.isEmpty)
            }
            .controlSize(.small)
        }
        .padding(10)
        .onAppear { custom = "" }
    }

    private func commitCustom() {
        let trimmed = custom.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        emoji = trimmed
        showingPicker = false
    }
}
