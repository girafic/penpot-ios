import SwiftUI

/// Opens a Penpot link copied elsewhere (a message, a mail, Penpot's "Copy link"): its
/// file, board, comment or team, with the account it belongs to (``AppState/open(_:)``).
/// The link goes to `onOpen` and the sheet closes; the presenter opens it once the sheet
/// is gone, since what it opens may be presented itself (a share link, a question).
struct OpenLinkSheet: View {
    @Environment(\.dismiss) private var dismiss
    let onOpen: (PenpotLink) -> Void

    @State private var text = ""
    @State private var isInvalid = false
    @FocusState private var fieldFocused: Bool

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("Paste a link from Penpot to a file, a board, a comment or a team.")
                        .font(.workSans(.subheadline))
                        .foregroundStyle(.secondary)
                    TextField(text: $text, prompt: Text(verbatim: "https://design.penpot.app/…")) {
                        Text("Link")
                    }
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.go)
                    .focused($fieldFocused)
                    .onSubmit(open)
                    .onChange(of: text) { isInvalid = false }
                    .penpotField(label: "Link", error: isInvalid ? Text("This isn’t a link to Penpot.") : nil)

                    // The system's paste control: it reads the clipboard without iOS
                    // asking for permission first. Its own icon is Apple's, so title only.
                    PasteButton(payloadType: String.self) { strings in
                        Task { @MainActor in
                            text = strings.first ?? ""
                            open()
                        }
                    }
                    .labelStyle(.titleOnly)
                    .controlSize(.large)
                    .buttonBorderShape(.roundedRectangle(radius: 8))
                    .tint(Color.penpotAccent)
                    .frame(maxWidth: .infinity)

                    Button("Open", action: open)
                        .buttonStyle(.penpot(.primary, fullWidth: true))
                        .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
            .penpotPageBackground()
            .navigationTitle("Open Link")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
        .penpotSheetDetents([.medium, .large], centeredHeight: 360)
    }

    private func open() {
        guard let link = PenpotLink(text: text) else {
            isInvalid = true
            return
        }
        onOpen(link)
        dismiss()
    }
}
