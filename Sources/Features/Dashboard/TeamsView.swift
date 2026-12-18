import SwiftUI
import PhotosUI
import UIKit

struct TeamsView: View {
    @Environment(AppState.self) private var appState

    @State private var path = NavigationPath()
    @State private var teams: [Team] = []
    @State private var unreadThreads: [CommentThread] = []
    @State private var isLoading = true
    @State private var errorMessage: String?
    @State private var actionError: String?
    @State private var showingCreateTeam = false
    @State private var newTeamName = ""
    @State private var teamToRename: Team?
    @State private var renameText = ""
    @State private var teamToDelete: Team?
    @State private var photoTeam: Team?
    @State private var showTeamPhotoPicker = false
    @State private var teamPhotoItem: PhotosPickerItem?
    @State private var isUploadingPhoto = false
    @State private var showsOpenLink = false
    /// The link the Open Link sheet took, opened once the sheet is gone.
    @State private var pickedLink: PenpotLink?
    /// The account these screens are for (`RootView` makes new ones for another).
    @State private var accountID = SessionStore.activeAccountID
    /// The teams have been asked for (in or failed): a link's team can be looked up.
    @State private var teamsLoaded = false

    var body: some View {
        NavigationStack(path: $path) {
            content
                .penpotPageBackground()
                .navigationTitle("Dashboard")
                .accountSubtitle()
                .toolbar {
                    profileToolbarItem
                    ToolbarItem(placement: .topBarTrailing) {
                        Button { showsOpenLink = true } label: {
                            AppIcon.externalLink.image
                        }
                        .accessibilityLabel("Open Link")
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button { newTeamName = ""; showingCreateTeam = true } label: {
                            AppIcon.add.image
                        }
                        .accessibilityLabel("New Team")
                    }
                    // No account menu here: logging out lives in Settings, one tap away
                    // behind the profile avatar.
                }
                .task { await load() }
                .refreshable { await load() }
                .navigationDestination(for: LinkedFile.self) { linked in
                    // Its own identity: a second link to the same place would otherwise
                    // find the view of the first, which has followed its link already.
                    FileViewerView(file: linked.item, link: linked.link)
                        .id(linked)
                }
                .sheet(isPresented: $showsOpenLink, onDismiss: openPickedLink) {
                    OpenLinkSheet { pickedLink = $0 }
                }
                .onChange(of: appState.pendingLink) { openPendingLink() }
                .alert("New Team", isPresented: $showingCreateTeam) {
                    TextField("Team name", text: $newTeamName)
                    Button("Cancel", role: .cancel) {}
                    Button("Create") { Task { await createTeam() } }
                } message: {
                    Text("Enter a name for the new team.")
                }
                .alert("Rename Team", isPresented: renameAlert, presenting: teamToRename) { team in
                    TextField("Name", text: $renameText)
                    Button("Cancel", role: .cancel) {}
                    Button("Save") { Task { await rename(team) } }
                }
                .alert("Something went wrong", isPresented: actionErrorAlert) {
                    Button("OK", role: .cancel) {}
                } message: {
                    Text(actionError ?? "")
                }
                .photosPicker(isPresented: $showTeamPhotoPicker,
                              selection: $teamPhotoItem, matching: .images)
                .onChange(of: teamPhotoItem) { _, item in
                    if let item { Task { await uploadTeamPhoto(item) } }
                }
        }
    }

    /// The avatar sits bare in the bar: iOS 26 draws a Liquid Glass capsule behind every
    /// toolbar item, which around an already-round filled avatar reads as a white ring.
    /// `sharedBackgroundVisibility` is the only way to opt a single item out of it, and it
    /// is 26-only — before that there was no capsule to hide anyway.
    @ToolbarContentBuilder
    private var profileToolbarItem: some ToolbarContent {
        if #available(iOS 26.0, *) {
            // Hiding the capsule doesn't reclaim the padding it reserved, so the item
            // still starts ~14pt inside the bar's own 16pt margin; pulling that back
            // lands the avatar on the same 16pt edge as the title and the cards.
            profileItem(leadingInset: -14).sharedBackgroundVisibility(.hidden)
        } else {
            // No capsule before 26 — the bar item already sits on the content edge.
            profileItem(leadingInset: 0)
        }
    }

    private func profileItem(leadingInset: CGFloat) -> some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            NavigationLink { SettingsView() } label: {
                avatar(photoID: appState.profile?.photoId,
                       fallbackIcon: .user,
                       initials: appState.profile?.displayName ?? SessionStore.email,
                       // 44pt = the exact diameter of the glass capsule iOS 26 draws
                       // around the "+" opposite it, so both bar items read as one size.
                       size: 44)
                    .padding(.leading, leadingInset)
            }
            .accessibilityLabel(
                appState.profile?.displayName ?? SessionStore.email ?? String.appLocalized("Account"))
            // Touch and hold switches accounts, without going through Settings.
            .contextMenu {
                if appState.accounts.count > 1 {
                    Section("Switch Account") {
                        ForEach(appState.accounts) { account in
                            Button {
                                Task { await appState.switchAccount(to: account.id) }
                            } label: {
                                // The server on its own line: after a long name on one
                                // line it was cut off, and two accounts looked the same.
                                let name = account.fullname ?? account.email ?? account.serverLabel
                                let distinction = account.distinction(among: appState.accounts)
                                PenpotMenuCheckLabel(
                                    label: Text(verbatim: name),
                                    subtitle: Text(verbatim: distinction == name ? account.serverLabel : distinction),
                                    isOn: account.id == appState.accountID)
                            }
                        }
                    }
                }
            }
        }
    }

    /// The account's files kept offline (``OfflineFiles``).
    private var offlineFiles: [OfflineStore.Manifest] {
        OfflineFiles.shared.files(accountID: appState.accountID, server: appState.client?.baseURL)
    }

    @ViewBuilder
    private var content: some View {
        if isLoading && teams.isEmpty {
            LoadingView(message: "Loading teams…")
        } else if let errorMessage, teams.isEmpty, !offlineFiles.isEmpty {
            // No server, but files kept offline: those, right away.
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    connectionNotice(errorMessage)
                    Text("Available Offline")
                        .font(.workSans(.footnote, weight: .medium))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 4)
                    OfflineFileCards(files: offlineFiles)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
        } else if let errorMessage, teams.isEmpty {
            ErrorStateView(message: errorMessage) { Task { await load() } }
        } else if teams.isEmpty {
            EmptyStateView(title: "No teams", icon: .teams)
        } else {
            // Hand-built cards rather than a List: this screen is a menu, and Penpot's
            // outlined panel can't be drawn behind a List section (see PenpotCard).
            // Deleting a team lives in the context menu; swiping is restored by
            // penpotSwipeActions.
            ScrollView {
                VStack(spacing: 16) {
                    PenpotCard {
                        NavigationLink {
                            CommentsInboxView(teams: teams, threads: $unreadThreads)
                        } label: {
                            PenpotCardRow {
                                AppIcon.comments.label("Comments")
                            } trailing: {
                                if !unreadThreads.isEmpty {
                                    Text("\(unreadThreads.count)")
                                }
                            }
                        }
                        .buttonStyle(.plain)
                        PenpotCardDivider()
                        NavigationLink {
                            OfflineFilesView()
                        } label: {
                            PenpotCardRow {
                                AppIcon.offline.label("Offline")
                            } trailing: {
                                if !offlineFiles.isEmpty {
                                    Text(verbatim: offlineFiles.count.formatted())
                                }
                            }
                        }
                        .buttonStyle(.plain)
                    }

                    PenpotCard {
                        ForEach(Array(teams.enumerated()), id: \.element.id) { index, team in
                            NavigationLink(value: team) {
                                PenpotCardRow {
                                    HStack(spacing: 12) {
                                        avatar(
                                            photoID: team.photoId,
                                            fallbackIcon: .teams,
                                            fallbackAsset: team.isDefault == true ? "PenpotLogo" : nil,
                                            initials: team.isDefault == true ? nil : team.displayName,
                                            size: 28)
                                        Text(team.displayName)
                                    }
                                }
                            }
                            .buttonStyle(.plain)
                            .contextMenu { teamMenu(team) }
                            .penpotSwipeActions(id: team.id) {
                                // Same gate as teamMenu: the server rejects deleting the
                                // default team, so it must not be swipeable either.
                                if team.isDefault != true {
                                    PenpotSwipeAction("Delete", icon: .delete,
                                                      isDestructive: true) { teamToDelete = team }
                                }
                            }
                            // Attached to the row (not the screen) so the dialog's popover
                            // anchors to the team it will delete.
                            .confirmationDialog("Delete Team", isPresented: deleteDialog(for: team)) {
                                Button("Delete", role: .destructive) { Task { await delete(team) } }
                                Button("Cancel", role: .cancel) {}
                            } message: {
                                Text("“\(team.displayName)” and all of its projects and files will be deleted.")
                            }
                            if index < teams.count - 1 {
                                PenpotCardDivider()
                            }
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
            .navigationDestination(for: Team.self) { team in
                TeamDashboardView(team: team, onTeamGone: {
                    // The user left this team: pop everything and refresh the list so no
                    // screen of a team they no longer belong to stays on the stack.
                    path = NavigationPath()
                    Task { await load() }
                })
            }
        }
    }

    /// The server can't be reached: why, and another try.
    private func connectionNotice(_ message: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            AppIcon.noConnection.image
                .foregroundStyle(Color.penpotIconGray)
            Text(message)
                .font(.workSans(.footnote))
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button("Retry") { Task { await load() } }
                .buttonStyle(.penpot(.link))
        }
    }

    /// A Penpot avatar (profile or team — both are served like any media id), falling back to a
    /// glyph, or to an initial letter when `initials` is supplied.
    private func avatar(photoID: String?, fallbackIcon: AppIcon, fallbackAsset: String? = nil,
                        initials: String? = nil, size: CGFloat) -> some View {
        PenpotAvatar(photoID: photoID, baseURL: appState.client?.baseURL,
                     fallbackIcon: fallbackIcon, fallbackAsset: fallbackAsset,
                     initials: initials, size: size)
    }

    private func load() async {
        guard let client = appState.client else { return }
        isLoading = true
        errorMessage = nil
        do {
            teams = try await client.teams()
            teamsLoaded = true
            openPendingLink()
            // Online: the copies kept offline catch up (a 304 each when unchanged).
            OfflineFiles.shared.refresh(client: client, accountID: appState.accountID,
                                        profileID: appState.profile?.id)
            // iOS search and Shortcuts: the teams' recent files (at most every 30 minutes).
            if let accountID = appState.accountID {
                let teams = teams
                Task { await FileDirectory.shared.refresh(client: client, accountID: accountID, teams: teams) }
            }
            if let first = teams.first {
                await appState.resolveProfileIfNeeded(teamID: first.id)
            }
            // Only drives the unread badge — a failure here must not blank the team list.
            unreadThreads = (try? await client.unreadCommentThreads(teams: teams)) ?? []
        } catch {
            handle(error)
        }
        isLoading = false
        teamsLoaded = true
        openPendingLink()
    }

    /// Opens the link the app was handed (``AppState/open(_:)``) once the teams are in:
    /// its team, then its file over it, so going back leads through the team.
    /// The Open Link sheet is gone: only now can what the link opens be presented (a share
    /// link's view, the question for an account) or its file be pushed.
    private func openPickedLink() {
        guard let link = pickedLink else { return }
        pickedLink = nil
        Task { await appState.open(link) }
    }

    private func openPendingLink() {
        // Only while these screens' account is the active one: during a switch the next
        // account is already set up while these screens are still there (the change
        // reaches them a moment later), and they would take the link along when they go.
        guard teamsLoaded, appState.phase == .authenticated, appState.accountID == accountID,
              let link = appState.pendingLink,
              let account = SessionStore.accounts.first(where: { $0.id == accountID }),
              StoredAccount.sameServer(account.server, link.server) else { return }
        appState.pendingLink = nil
        var newPath = NavigationPath()
        if let team = teams.first(where: { $0.id == link.teamID }) { newPath.append(team) }
        if let fileID = link.fileID {
            newPath.append(LinkedFile(link: link, fileID: fileID))
        }
        path = newPath
    }

    /// Rename and delete are hidden for the default team — the server rejects both.
    /// Photo changes additionally need admin/owner rights (a violation would 404).
    @ViewBuilder
    private func teamMenu(_ team: Team) -> some View {
        if team.isDefault != true {
            Button { startRename(team) } label: { AppIcon.edit.label("Rename") }
            if team.permissions?.isAdminOrOwner == true {
                Button { photoTeam = team; showTeamPhotoPicker = true } label: {
                    AppIcon.image.label("Change Photo")
                }
                .disabled(isUploadingPhoto)
            }
            Button(role: .destructive) { teamToDelete = team } label: {
                AppIcon.delete.destructiveLabel("Delete")
            }
        }
    }

    /// Mirrors ProfileSettingsView's avatar flow; the response already carries the new
    /// photoId, but a full reload keeps every row (and permissions) fresh in one go.
    private func uploadTeamPhoto(_ item: PhotosPickerItem) async {
        guard let client = appState.client, let team = photoTeam else { return }
        isUploadingPhoto = true
        defer {
            isUploadingPhoto = false
            teamPhotoItem = nil
            photoTeam = nil
        }
        do {
            guard let data = try await item.loadTransferable(type: Data.self),
                  let image = UIImage(data: data),
                  let jpeg = image.jpegData(compressionQuality: 0.9) else {
                actionError = .appLocalized("Couldn’t read that image.")
                return
            }
            try await client.updateTeamPhoto(teamID: team.id, data: jpeg,
                                             mimeType: "image/jpeg", filename: "team.jpg")
            await load()
        } catch { handleActionError(error) }
    }

    private var actionErrorAlert: Binding<Bool> {
        Binding(get: { actionError != nil }, set: { if !$0 { actionError = nil } })
    }
    private var renameAlert: Binding<Bool> {
        Binding(get: { teamToRename != nil }, set: { if !$0 { teamToRename = nil } })
    }
    private func deleteDialog(for team: Team) -> Binding<Bool> {
        Binding(get: { teamToDelete == team }, set: { if !$0 { teamToDelete = nil } })
    }

    private func createTeam() async {
        let name = newTeamName.trimmingCharacters(in: .whitespaces)
        guard let client = appState.client, !name.isEmpty else { return }
        do {
            try await client.createTeam(name: name)
            await load()
        } catch { handleActionError(error) }
    }

    private func startRename(_ team: Team) {
        renameText = team.name
        teamToRename = team
    }

    private func rename(_ team: Team) async {
        let name = renameText.trimmingCharacters(in: .whitespaces)
        guard let client = appState.client, !name.isEmpty else { return }
        do {
            try await client.renameTeam(id: team.id, name: name)
            await load()
        } catch { handleActionError(error) }
    }

    private func delete(_ team: Team) async {
        guard let client = appState.client else { return }
        do {
            try await client.deleteTeam(id: team.id)
            await load()
        } catch { handleActionError(error) }
    }

    private func handleActionError(_ error: Error) {
        if case PenpotError.unauthorized = error {
            appState.logout()
            return
        }
        actionError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
    }

    private func handle(_ error: Error) {
        if case PenpotError.unauthorized = error {
            appState.logout()
            return
        }
        errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
    }
}

extension Team: Hashable {
    static func == (lhs: Team, rhs: Team) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

/// A file a Penpot link opens (``PenpotLink``). The link has no name for it: the file
/// view takes it from the file.
private struct LinkedFile: Hashable {
    let link: PenpotLink
    let fileID: String
    /// Every opening is a new one, the same link twice too.
    let opened = UUID()

    var item: FileListItem {
        FileListItem(id: fileID, name: "", projectId: link.projectID, teamId: link.teamID,
                     modifiedAt: nil, isShared: nil, thumbnailId: nil)
    }
}
