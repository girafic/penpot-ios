import SwiftUI

/// Penpot's password input (`fm/input` of type password, `components/forms.cljs`): a
/// ``penpotField(label:error:)`` box with an eye at its trailing end that shows what was
/// typed (Penpot's `shown` icon) and hides it again (`hide`), 16 pt in the secondary
/// foreground. Every password field of the app is one, as every one of Penpot's is.
struct PenpotPasswordField: View {
    let label: LocalizedStringKey
    @Binding var text: String
    /// `.password` to sign in, `.newPassword` where one is chosen.
    var contentType: UITextContentType = .password
    var error: Text?
    var onSubmit: () -> Void = {}

    @State private var isRevealed = false
    @FocusState private var isFocused: Bool

    var body: some View {
        Group {
            if isRevealed {
                TextField("", text: $text)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            } else {
                SecureField("", text: $text)
            }
        }
        .textContentType(contentType)
        .focused($isFocused)
        .onSubmit(onSubmit)
        .penpotField(label: label, error: error) {
            Button(action: toggle) {
                (isRevealed ? AppIcon.hide : AppIcon.shown).image(size: 16)
                    .foregroundStyle(Color.penpotForegroundSecondary)
                    .frame(width: 22, height: 22)
                    // A finger's worth to tap, without making the box taller.
                    .contentShape(Rectangle().inset(by: -11))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isRevealed ? Text("Hide") : Text("Show"))
        }
    }

    /// The field swaps between a secure and a plain one, so the keyboard stays up only
    /// when focus moves to the new one.
    private func toggle() {
        let wasFocused = isFocused
        isRevealed.toggle()
        guard wasFocused else { return }
        Task { @MainActor in isFocused = true }
    }
}
