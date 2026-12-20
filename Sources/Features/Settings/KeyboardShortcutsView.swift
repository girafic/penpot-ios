import GameController
import SwiftUI
import UIKit

/// Settings → Keyboard shortcuts, what Penpot lists under the same name: on an iPad, and on
/// an iPhone with a keyboard connected.
struct KeyboardShortcutsView: View {
    @MainActor static var isOffered: Bool {
        UIDevice.current.userInterfaceIdiom == .pad || GCKeyboard.coalesced != nil
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                section("Dashboard", PenpotShortcut.dashboard)
                section("Boards", PenpotShortcut.boards)
            }
            .penpotReadableWidth(.form)
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .penpotPageBackground()
        .navigationTitle("Keyboard shortcuts")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func section(_ title: LocalizedStringKey, _ shortcuts: [PenpotShortcut]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.workSans(.footnote, weight: .medium))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 4)
            PenpotCard {
                ForEach(Array(shortcuts.enumerated()), id: \.element) { index, shortcut in
                    PenpotCardRow(showsChevron: false) {
                        Text(verbatim: shortcut.title)
                    } trailing: {
                        Text(verbatim: shortcut.keys[0].label)
                            // Work Sans has no ⇧.
                            .font(.system(.subheadline, weight: .medium))
                    }
                    .accessibilityElement(children: .combine)
                    if index < shortcuts.count - 1 { PenpotCardDivider() }
                }
            }
        }
    }
}
