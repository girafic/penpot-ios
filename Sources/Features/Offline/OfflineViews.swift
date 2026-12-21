import SwiftUI

/// "Make Available Offline" / "Remove Offline Copy" in a file's context menu.
struct OfflineMenuButton: View {
    @Environment(AppState.self) private var appState
    let file: FileListItem

    var body: some View {
        if let client = appState.client, let accountID = appState.accountID {
            let offline = OfflineFiles.shared
            if offline.isKept(file.id, server: client.baseURL, accountID: accountID) {
                Button(role: .destructive) {
                    offline.release(file.id, server: client.baseURL, accountID: accountID)
                } label: {
                    AppIcon.delete.destructiveLabel("Remove Offline Copy")
                }
            } else {
                Button {
                    offline.keep(file, client: client, accountID: accountID, profileID: appState.profile?.id)
                } label: {
                    AppIcon.offline.label("Make Available Offline")
                }
            }
        }
    }
}

/// On a file's thumbnail: kept offline, or being saved (a ring filling up).
struct OfflineBadge: View {
    @Environment(AppState.self) private var appState
    let fileID: String
    var size: CGFloat = 24

    var body: some View {
        if let server = appState.client?.baseURL {
            switch OfflineFiles.shared.state(of: fileID, server: server, accountID: appState.accountID) {
            case .notKept:
                EmptyView()
            case .saved:
                badge(progress: nil)
                    .accessibilityLabel("Available Offline")
            case .saving(let progress):
                badge(progress: progress.map { $0.total > 0 ? Double($0.done) / Double($0.total) : 0 } ?? 0)
                    .accessibilityLabel("Saving…")
            case .failed:
                badge(progress: 0)
                    .accessibilityLabel("Available Offline")
            }
        }
    }

    private func badge(progress: Double?) -> some View {
        ZStack {
            Circle().fill(Color.penpotPage)
            if let progress {
                Circle().stroke(Color.penpotIconGray.opacity(0.3), lineWidth: 2)
                Circle().trim(from: 0, to: progress)
                    .stroke(Color.penpotAccent, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.easeOut(duration: 0.3), value: progress)
            } else {
                AppIcon.offline.image(size: size * 0.8)
                    .foregroundStyle(Color.penpotAccent)
            }
        }
        .frame(width: size, height: size)
    }
}

/// What a file's copy is at, in a line: for the info sheet's switch and the offline list.
struct OfflineStatusText: View {
    @Environment(\.locale) private var locale
    let state: OfflineFiles.State

    var body: some View {
        switch state {
        case .notKept:
            Text("Opens without a connection, prototypes and Inspect included.")
        case .saving(let progress):
            if let progress, progress.total > 0 {
                Text("Saving… \(progress.done) / \(progress.total)")
                    .monospacedDigit()
            } else {
                Text("Saving…")
            }
        case .saved(let manifest):
            Text("Saved \(PenpotDate.relative(from: manifest.savedAt, locale: locale)) · \(manifest.bytes.formatted(.byteCount(style: .file)))")
        case .failed:
            Text("Not saved completely. Saving continues when there is a connection.")
        }
    }
}

/// The info sheet's bottom bar: the file's "Available Offline" switch and where it is at.
struct OfflineToggleBar: View {
    @Environment(AppState.self) private var appState
    let file: FileListItem

    var body: some View {
        if let client = appState.client, let accountID = appState.accountID {
            let offline = OfflineFiles.shared
            let state = offline.state(of: file.id, server: client.baseURL, accountID: accountID)
            // Penpot's switch draws its label beside the track: the icon and the lines.
            Toggle(isOn: Binding(
                get: { state != .notKept },
                set: { keep in
                    if keep {
                        offline.keep(file, client: client, accountID: accountID, profileID: appState.profile?.id)
                    } else {
                        offline.release(file.id, server: client.baseURL, accountID: accountID)
                    }
                })) {
                HStack(spacing: 12) {
                    AppIcon.offline.image
                        .foregroundStyle(Color.penpotIconGray)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Available Offline")
                            .font(.workSans(.subheadline, weight: .medium))
                        OfflineStatusText(state: state)
                            .font(.workSans(.caption))
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .toggleStyle(.penpot)
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(.bar)
            .overlay(alignment: .top) { Divider() }
        }
    }
}

/// The account's files kept offline, as cards that open them: on their own screen
/// (``OfflineFilesView``), and on the dashboard when the server can't be reached.
struct OfflineFileCards: View {
    @Environment(AppState.self) private var appState
    let files: [OfflineStore.Manifest]

    var body: some View {
        PenpotCard {
            ForEach(Array(files.enumerated()), id: \.element.file.id) { index, manifest in
                NavigationLink {
                    FileViewerView(file: manifest.file)
                } label: {
                    PenpotCardRow {
                        HStack(spacing: 12) {
                            KeptFileThumbnail(manifest: manifest)
                                .frame(width: 56, height: 42)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(verbatim: manifest.file.name)
                                    .lineLimit(1)
                                OfflineStatusText(state: OfflineFiles.shared.state(
                                    of: manifest.file.id, server: manifest.server, accountID: appState.accountID))
                                    .font(.workSans(.caption))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(2)
                            }
                        }
                    }
                }
                .buttonStyle(.plain)
                .contextMenu {
                    OfflineMenuButton(file: manifest.file)
                    FavoriteMenuButton(file: manifest.file)
                }
                .penpotSwipeActions(id: manifest.file.id) {
                    PenpotSwipeAction("Remove", icon: .delete, isDestructive: true) {
                        if let accountID = appState.accountID {
                            OfflineFiles.shared.release(manifest.file.id, server: manifest.server, accountID: accountID)
                        }
                    }
                }
                if index < files.count - 1 {
                    PenpotCardDivider()
                }
            }
        }
    }
}

/// A kept file's first board, from its copy: no request, so it shows offline too.
private struct KeptFileThumbnail: View {
    let manifest: OfflineStore.Manifest
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 8).fill(.quaternary)
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .padding(4)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(.separator))
        .task(id: manifest.revision) {
            let (server, fileID, revision) = (manifest.server, manifest.file.id, manifest.revision ?? 0)
            image = await Task.detached(priority: .utility) { () -> UIImage? in
                let store = OfflineStore.shared
                guard let board = store.outline(server: server, fileID: fileID)?.outline.pages
                        .lazy.flatMap(\.boards).first else { return nil }
                let key = BoardPreviewRenderer.Key(server: server.absoluteString, fileID: fileID,
                                                   boardID: board.id, revision: revision, kind: .preview)
                return store.render(for: key, anyRevision: true).flatMap(UIImage.init(data:))
            }.value
        }
    }
}

/// The account's files kept offline (the dashboard's "Offline" row).
struct OfflineFilesView: View {
    @Environment(AppState.self) private var appState

    private var files: [OfflineStore.Manifest] {
        OfflineFiles.shared.files(accountID: appState.accountID, server: appState.client?.baseURL)
    }

    var body: some View {
        content
            .penpotPageBackground()
            .navigationTitle("Offline")
            .accountSubtitle()
    }

    @ViewBuilder
    private var content: some View {
        if files.isEmpty {
            EmptyStateView(title: "No offline files", icon: .offline,
                           description: "Touch and hold a file and choose Make Available Offline. It then opens without a connection, prototypes and Inspect included.")
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    OfflineFileCards(files: files)
                    Text("Comments, versions and sharing need a connection.")
                        .font(.workSans(.caption))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 4)
                }
                .penpotReadableWidth(.list)
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
        }
    }
}
