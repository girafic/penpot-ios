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

    // The wide layout (an iPad, the iPhone Duo's inner screen): Penpot's dashboard, its
    // sidebar on the left (``DashboardSidebar``), the picked screen beside it.
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var width: CGFloat?
    /// The app's window is smaller than the iPad's screen: iPadOS puts its close, minimize and
    /// resize buttons into the sidebar's bar, before the avatar.
    @State private var hasWindowControls = false
    @State private var sidebarTeamID: String?
    @State private var sidebarSection: DashboardSection = .projects
    @State private var sidebarOverview: TeamOverview?
    /// The picked screen's navigation, for a pick to leave what was opened from it.
    @State private var sidebarNavigation = NavigationProbe.Target()

    /// Room for the sidebar and a screen beside it. A compact window keeps the phone's
    /// stack, which a split view would otherwise collapse into on its own terms.
    private var usesSidebar: Bool {
        horizontalSizeClass == .regular && (width ?? 0) >= 700 && !teams.isEmpty
    }

    private var sidebarTeam: Team? {
        teams.first { $0.id == sidebarTeamID } ?? teams.first
    }

    var body: some View {
        Group {
            if usesSidebar {
                splitLayout
            } else {
                stackLayout
            }
        }
        .onGeometryChange(for: CGSize.self) { $0.size } action: { size in
            width = size.width
            hasWindowControls = WideLayout.hasWindowControls
        }
        .task { await load() }
        // Penpot's dashboard shortcuts, as long as no file is open beside the sidebar.
        .penpotShortcuts(isActive: usesSidebar && appState.openFiles.isEmpty && appState.sharedLink == nil && !showsOpenLink
                            && !showingCreateTeam && teamToRename == nil,
                         [.search: { pick(.search) }, .drafts: { pick(.drafts) }, .libraries: { pick(.libraries) }])
        // The sidebar's team: its projects and counts.
        .task(id: usesSidebar ? sidebarTeam?.id : nil) {
            guard usesSidebar, let team = sidebarTeam, sidebarOverview?.team.id != team.id else { return }
            let overview = TeamOverview(team: team)
            sidebarOverview = overview
            await overview.load(appState: appState)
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

    /// The phone's dashboard: the teams, each a push away.
    private var stackLayout: some View {
        NavigationStack(path: $path) {
            content
                .penpotPageBackground()
                .navigationTitle("Dashboard")
                .accountSubtitle()
                .toolbar {
                    profileToolbarItem
                    openLinkToolbarItem
                    newTeamToolbarItem
                    // No account menu here: logging out lives in Settings, one tap away
                    // behind the profile avatar.
                }
                .penpotRefreshable { await load() }
                .navigationDestination(for: LinkedFile.self) { linked in
                    // Its own identity: a second link to the same place would otherwise
                    // find the view of the first, which has followed its link already.
                    FileViewerView(file: linked.item, link: linked.link)
                        .id(linked)
                }
        }
    }

    /// Penpot's dashboard on a wide screen: the sidebar, and the screen picked in it with
    /// its own navigation, so the sidebar stays while that screen goes deeper.
    private var splitLayout: some View {
        NavigationSplitView {
            DashboardSidebar(
                teams: teams, team: sidebarTeam, overview: sidebarOverview, section: sidebarSection,
                unreadCount: unreadThreads.count, offlineCount: offlineFiles.count,
                favoritesCount: Favorites.shared.list(accountID: appState.accountID).count,
                onSelectTeam: { team in
                    sidebarTeamID = team.id
                    pick(.projects)
                },
                onSelect: pick,
                onNewTeam: { newTeamName = ""; showingCreateTeam = true },
                teamActions: { team in teamMenu(team) })
            .penpotPageBackground()
            // Beside the window's buttons a title would be cut after a few letters.
            .navigationTitle(hasWindowControls ? Text(verbatim: "") : Text("Dashboard"))
            .accountSubtitle(isShown: !hasWindowControls)
            .safeAreaInset(edge: .bottom, spacing: 0) { sidebarProfile }
            .toolbar {
                openLinkToolbarItem
            }
            .penpotRefreshable {
                await load()
                await sidebarOverview?.load(appState: appState)
            }
            .confirmationDialog("Delete Team", isPresented: Binding(get: { teamToDelete != nil },
                                                                     set: { if !$0 { teamToDelete = nil } }),
                                presenting: teamToDelete) { team in
                Button("Delete", role: .destructive) { Task { await delete(team) } }
                Button("Cancel", role: .cancel) {}
            } message: { team in
                Text("“\(team.displayName)” and all of its projects and files will be deleted.")
            }
            .navigationSplitViewColumnWidth(min: 260, ideal: 300, max: 360)
        } detail: {
            NavigationStack(path: $path) {
                sidebarDetail
                    // Two pinned projects, or two teams' projects, are the same kind of screen.
                    .id("\(sidebarTeam?.id ?? "")|\(sidebarSection)")
                    .background(NavigationProbe(target: sidebarNavigation))
                    .navigationDestination(for: LinkedFile.self) { linked in
                        FileViewerView(file: linked.item, link: linked.link)
                            .id(linked)
                    }
                    .navigationDestination(for: Team.self) { team in
                        TeamDashboardView(team: team, onTeamGone: teamGone)
                    }
            }
        }
    }

    /// A pick in the sidebar: its screen, from the start.
    private func pick(_ section: DashboardSection) {
        fromTheStart { sidebarSection = section }
    }

    /// Leaves what is open beside the sidebar, then goes on. Only once the stack is back at
    /// its start: a screen put in while the others still go appears, disappears and appears
    /// again, its first load cancelled, and one pushed stays blank.
    private func fromTheStart(_ goOn: @escaping @MainActor () -> Void) {
        let leavesScreens = sidebarNavigation.popToRoot()
        path = NavigationPath()
        if leavesScreens {
            Task { @MainActor in goOn() }
        } else {
            goOn()
        }
    }

    /// The screen the sidebar picked.
    @ViewBuilder
    private var sidebarDetail: some View {
        switch sidebarSection {
        case .comments:
            CommentsInboxView(teams: teams, threads: $unreadThreads)
        case .offline:
            OfflineFilesView()
        case .favorites:
            FavoritesView()
        case .settings:
            SettingsView()
        default:
            if let team = sidebarTeam, let overview = sidebarOverview, overview.team.id == team.id {
                teamSection(team, overview)
            } else {
                LoadingView(message: "Loading projects…")
            }
        }
    }

    @ViewBuilder
    private func teamSection(_ team: Team, _ overview: TeamOverview) -> some View {
        let reload: () async -> Void = { await overview.load(appState: appState) }
        switch sidebarSection {
        case .search:
            TeamSearchView(team: team, projects: overview.activeProjects)
        case .recent:
            TeamRecentFilesView(team: team, initialFiles: overview.recentFiles, projects: overview.activeProjects)
        case .drafts:
            if let drafts = overview.defaultProject {
                ProjectFilesView(project: drafts)
            } else {
                LoadingView(message: "Loading projects…")
            }
        case .members:
            TeamMembersView(team: team, onTeamLeft: teamGone)
        case .fonts:
            FontsView(team: team)
        case .libraries:
            LibrariesView(team: team)
        case .templates:
            TemplatesView(team: team)
        case .deleted:
            DeletedFilesView(team: team, onChanged: reload)
        case .project(let id):
            if let project = overview.activeProjects.first(where: { $0.id == id }) {
                ProjectFilesView(project: project)
            } else {
                LoadingView(message: "Loading projects…")
            }
        default:
            ProjectsListView(team: team, onProjectsChanged: reload)
        }
    }

    /// The user left a team: no screen of it may stay, and the teams load again.
    private func teamGone() {
        sidebarTeamID = nil
        pick(.projects)
        sidebarOverview = nil
        Task { await load() }
    }

    private var openLinkToolbarItem: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            Button { showsOpenLink = true } label: {
                AppIcon.externalLink.image
            }
            .accessibilityLabel("Open Link")
        }
    }

    private var newTeamToolbarItem: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            Button { newTeamName = ""; showingCreateTeam = true } label: {
                AppIcon.add.image
            }
            .accessibilityLabel("New Team")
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
            Group {
                if usesSidebar {
                    // Beside the sidebar, as every pick there.
                    Button {
                        pick(.settings)
                    } label: { profileAvatar(leadingInset: leadingInset) }
                } else {
                    NavigationLink { SettingsView() } label: { profileAvatar(leadingInset: leadingInset) }
                }
            }
            .accessibilityLabel(profileName ?? String.appLocalized("Account"))
            // Touch and hold switches accounts, without going through Settings.
            .contextMenu { accountSwitchMenu }
        }
    }

    private var profileName: String? { appState.profile?.displayName ?? SessionStore.email }

    /// Penpot's profile at the foot of its dashboard sidebar (`profile-section*`): the
    /// avatar and the name (the account's server or email below where there are several).
    /// A tap opens Settings, touch and hold switches accounts. Not in the sidebar's bar:
    /// in an iPad window the avatar ran into the window's buttons and the bar's top.
    private var sidebarProfile: some View {
        let isSelected = sidebarSection == .settings
        let active = appState.accounts.first { $0.id == appState.accountID }
        return Button { pick(.settings) } label: {
            HStack(spacing: 10) {
                avatar(photoID: appState.profile?.photoId, fallbackIcon: .user, initials: profileName, size: 32)
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: profileName ?? String.appLocalized("Account"))
                        .font(.workSans(.subheadline, weight: isSelected ? .semibold : .medium))
                        .foregroundStyle(isSelected ? Color.penpotAccent : Color.primary)
                        .lineLimit(1)
                    if appState.accounts.count > 1, let active {
                        Text(verbatim: active.distinction(among: appState.accounts))
                            .font(.workSans(.caption))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 8).fill(isSelected ? Color.penpotSurfacePressed : Color.clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .contextMenu { accountSwitchMenu }
        .padding(8)
        .background(Color.penpotPage)
        .overlay(alignment: .top) { Divider() }
    }

    /// The accounts to switch to, each with its server (or email) on a second line.
    @ViewBuilder
    private var accountSwitchMenu: some View {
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

    private func profileAvatar(leadingInset: CGFloat) -> some View {
        avatar(photoID: appState.profile?.photoId,
               fallbackIcon: .user,
               initials: appState.profile?.displayName ?? SessionStore.email,
               // 44pt = the exact diameter of the glass capsule iOS 26 draws
               // around the "+" opposite it, so both bar items read as one size.
               size: 44)
            .padding(.leading, leadingInset)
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
                .penpotReadableWidth(.list)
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
                        PenpotCardDivider()
                        NavigationLink {
                            FavoritesView()
                        } label: {
                            let count = Favorites.shared.list(accountID: appState.accountID).count
                            PenpotCardRow {
                                AppIcon.star.label("Favorites")
                            } trailing: {
                                if count > 0 { Text(verbatim: count.formatted()) }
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
                .penpotReadableWidth(.list)
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
            .navigationDestination(for: Team.self) { team in
                // The user left this team: pop everything and refresh the list so no
                // screen of a team they no longer belong to stays on the stack.
                TeamDashboardView(team: team, onTeamGone: teamGone)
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
        let team = teams.first { $0.id == link.teamID }
        let file = link.fileID.map { LinkedFile(link: link, fileID: $0) }
        if usesSidebar {
            // The team is the sidebar's; the file opens beside it.
            fromTheStart {
                if let team, team.id != sidebarTeam?.id {
                    sidebarTeamID = team.id
                    sidebarSection = .projects
                } else if !sidebarSection.isTeamSection {
                    sidebarSection = .projects
                }
                if let file { path.append(file) }
            }
            return
        }
        var newPath = NavigationPath()
        if let team { newPath.append(team) }
        if let file { newPath.append(file) }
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
