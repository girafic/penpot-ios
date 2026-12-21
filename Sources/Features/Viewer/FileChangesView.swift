import SwiftUI

/// What others saved while the file is open (``LiveFile/changes``), the app's own: who, on
/// which page, which boards, how long ago. A board opens from here.
struct FileChangesSheet: View {
    @Environment(\.dismiss) private var dismiss
    let live: LiveFile
    let baseURL: URL
    let onOpen: (Board) -> Void

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Saved by others since you opened the file.")
                        .font(.workSans(.footnote))
                        .foregroundStyle(.secondary)
                    // The times move on while the sheet is open.
                    TimelineView(.periodic(from: .now, by: 30)) { context in
                        PenpotCard {
                            ForEach(Array(live.changes.enumerated()), id: \.element.id) { index, change in
                                if index > 0 { PenpotCardDivider() }
                                row(change, now: context.date)
                            }
                        }
                    }
                }
                .penpotReadableWidth(.list)
                .padding()
            }
            .penpotPageBackground()
            .navigationTitle("Changes")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .penpotSheetDetents([.medium, .large])
    }

    private func row(_ change: LiveFile.Change, now: Date) -> some View {
        HStack(alignment: .top, spacing: 10) {
            if change.kind == .restored {
                AppIcon.history.image(size: 16)
                    .frame(width: 28, height: 28)
                    .foregroundStyle(Color.penpotIconGray)
            } else {
                let profile = change.profileIDs.first.flatMap { live.profiles[$0] }
                PenpotAvatar(photoID: profile?.photoId, baseURL: baseURL, initials: profile?.displayName, size: 28)
            }
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline) {
                    Text(verbatim: LiveFileChanges.who(change, in: live))
                        .font(.workSans(.subheadline, weight: .semibold))
                        .lineLimit(2)
                    Spacer(minLength: 8)
                    Text(verbatim: PenpotDate.relative(change.date, now: now))
                        .font(.workSans(.caption))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                switch change.kind {
                case .restored:
                    EmptyView()
                case .pages:
                    Text("Pages added, renamed or deleted")
                        .font(.workSans(.footnote))
                        .foregroundStyle(.secondary)
                case .boards:
                    if let page = change.pageName {
                        Text(verbatim: page)
                            .font(.workSans(.footnote))
                            .foregroundStyle(.secondary)
                    }
                    if !change.boards.isEmpty {
                        FlowLayout(spacing: 6, lineSpacing: 6) {
                            ForEach(change.boards, id: \.id) { board in
                                Button { onOpen(board) } label: {
                                    Label { Text(verbatim: board.name).lineLimit(1) } icon: {
                                        AppIcon.board.image(size: AppIcon.defaultSize)
                                    }
                                }
                                .buttonStyle(.penpot(.secondary, size: .compact))
                            }
                        }
                        .padding(.top, 2)
                    }
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .accessibilityElement(children: .contain)
    }
}

/// The file screen's row for ``LiveFile/changes``: the latest one, a tap lists them all.
struct FileChangesRow: View {
    let live: LiveFile
    let action: () -> Void

    var body: some View {
        if let latest = live.changes.first {
            Button(action: action) {
                HStack(spacing: 10) {
                    AppIcon.edit.image(size: 16)
                        .frame(width: 26, height: 26)
                        .foregroundStyle(Color.penpotIconGray)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Changes")
                            .font(.workSans(.caption, weight: .semibold))
                            .foregroundStyle(Color.penpotIconGray)
                        TimelineView(.periodic(from: .now, by: 30)) { context in
                            Text(verbatim: LiveFileChanges.summary(latest, in: live, now: context.date))
                                .font(.workSans(.footnote))
                                .lineLimit(1)
                        }
                    }
                    Spacer(minLength: 8)
                    AppIcon.chevronRight.image(size: 13)
                        .foregroundStyle(.tertiary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }
}

/// Words for a change.
enum LiveFileChanges {
    /// Who saved it: their names, or "Unknown" before the team's profiles are in.
    @MainActor
    static func who(_ change: LiveFile.Change, in live: LiveFile) -> String {
        if change.kind == .restored { return .appLocalized("A version was restored") }
        let names = change.profileIDs.map { live.profiles[$0]?.displayName ?? .appLocalized("Unknown") }
        return names.isEmpty ? .appLocalized("Unknown") : names.formatted(.list(type: .and))
    }

    /// "Taylor Reed · Home, Cart · 2 minutes ago".
    @MainActor
    static func summary(_ change: LiveFile.Change, in live: LiveFile, now: Date) -> String {
        var parts = [who(change, in: live)]
        switch change.kind {
        case .boards:
            if !change.boards.isEmpty {
                parts.append(change.boards.map(\.name).formatted(.list(type: .and)))
            } else if let page = change.pageName {
                parts.append(page)
            }
        case .pages:
            parts.append(.appLocalized("Pages added, renamed or deleted"))
        case .restored:
            break
        }
        parts.append(PenpotDate.relative(change.date, now: now))
        return parts.joined(separator: " · ")
    }
}
