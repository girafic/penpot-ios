import SwiftUI

/// What the wide dashboard shows beside its sidebar.
enum DashboardSection: Hashable {
    case search, recent, projects, drafts, members, fonts, libraries, templates, deleted
    /// A pinned project's files.
    case project(String)
    case comments, offline, favorites, settings

    /// Sections of the team picked in the sidebar; the others are the account's.
    var isTeamSection: Bool {
        switch self {
        case .comments, .offline, .favorites, .settings: false
        default: true
        }
    }
}

/// The dashboard's sidebar on wide screens, as Penpot's dashboard has it
/// (`dashboard/sidebar.cljs`): the team selector, the team's projects, drafts and sources,
/// its pinned projects; above them the app's own inbox and files kept offline. A pick
/// shows its screen beside the sidebar, which stays while that screen goes deeper.
struct DashboardSidebar<TeamActions: View>: View {
    @Environment(AppState.self) private var appState
    let teams: [Team]
    let team: Team?
    let overview: TeamOverview?
    let section: DashboardSection
    let unreadCount: Int
    let offlineCount: Int
    var favoritesCount: Int = 0
    let onSelectTeam: (Team) -> Void
    let onSelect: (DashboardSection) -> Void
    let onNewTeam: () -> Void
    /// Rename, change the photo, delete: the team list's context menu on the phone.
    @ViewBuilder let teamActions: (Team) -> TeamActions

    private static var rowHeight: CGFloat { 40 }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 2) {
                row("Comments", icon: .comments, count: unreadCount > 0 ? unreadCount : nil, section: .comments)
                row("Offline", icon: .offline, count: offlineCount > 0 ? offlineCount : nil, section: .offline)
                row("Favorites", icon: .star, count: favoritesCount > 0 ? favoritesCount : nil, section: .favorites)
                Divider()
                    .padding(.vertical, 10)
                    .padding(.horizontal, 12)
                teamPicker
                    .padding(.bottom, 8)
                if let overview, let team {
                    teamRows(team, overview)
                } else {
                    PencilLoaderView()
                        .frame(width: 36)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 16)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 8)
        }
    }

    /// Penpot's team selector: the team on screen, the others a tap away.
    private var teamPicker: some View {
        Menu {
            Section("Teams") {
                ForEach(teams) { item in
                    Button { onSelectTeam(item) } label: {
                        PenpotMenuCheckLabel(label: Text(verbatim: item.displayName), isOn: item.id == team?.id)
                    }
                }
            }
            if let team {
                Section { teamActions(team) }
            }
            Section {
                Button(action: onNewTeam) { AppIcon.add.label("New Team") }
            }
        } label: {
            HStack(spacing: 10) {
                if let team {
                    PenpotAvatar(photoID: team.photoId, baseURL: appState.client?.baseURL,
                                 fallbackIcon: .teams,
                                 fallbackAsset: team.isDefault == true ? "PenpotLogo" : nil,
                                 initials: team.isDefault == true ? nil : team.displayName,
                                 size: 28)
                    Text(verbatim: team.displayName)
                        .font(.workSans(.subheadline, weight: .semibold))
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                AppIcon.chevronDown.image(size: 12)
                    .foregroundStyle(Color.penpotIconGray)
            }
            .foregroundStyle(Color.primary)
            .padding(.horizontal, 12)
            .frame(height: 48)
            .background(RoundedRectangle(cornerRadius: 8).fill(Color.penpotSurface))
            .contentShape(Rectangle())
        }
        .accessibilityLabel(Text("Teams"))
        .accessibilityValue(Text(verbatim: team?.displayName ?? ""))
    }

    @ViewBuilder
    private func teamRows(_ team: Team, _ overview: TeamOverview) -> some View {
        row("Search files", icon: .search, section: .search)
        if !overview.recentFiles.isEmpty {
            row("Recent Files", icon: .recent, section: .recent)
        }
        row("Projects", icon: .folder, count: overview.isLoading ? nil : overview.regularProjects.count, section: .projects)
        if let drafts = overview.defaultProject {
            row("Drafts", icon: .document, count: drafts.fileCount, section: .drafts)
        }
        // The default "Personal Projects" team is personal: no members page, as on the web.
        if team.isDefault != true {
            row("Members", icon: .user, count: overview.memberCount, section: .members)
        }
        sectionTitle("Sources")
        row("Fonts", icon: .text, count: overview.fontCount, section: .fonts)
        row("Libraries", icon: .library, count: overview.libraryCount, section: .libraries)
        row("Templates", icon: .template, count: overview.templateCount, section: .templates)
        row("Recently Deleted", icon: .delete, count: overview.deletedCount, section: .deleted)
        sectionTitle("Pinned Projects")
        if overview.pinnedProjects.isEmpty {
            Text("Pinned projects will appear here")
                .font(.workSans(.footnote))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
        } else {
            ForEach(overview.pinnedProjects) { project in
                row(verbatim: project.name, icon: .pin, count: project.fileCount, section: .project(project.id))
            }
        }
    }

    private func sectionTitle(_ title: LocalizedStringKey) -> some View {
        Text(title)
            .font(.workSans(.caption, weight: .semibold))
            .textCase(.uppercase)
            .kerning(0.5)
            .foregroundStyle(Color.penpotIconGray)
            .padding(.horizontal, 12)
            .padding(.top, 14)
            .padding(.bottom, 4)
    }

    private func row(_ title: LocalizedStringKey, icon: AppIcon, count: Int? = nil,
                     section item: DashboardSection) -> some View {
        rowButton(Text(title), icon: icon, count: count, section: item)
    }

    /// A row whose title is a name (a project's), not a text to translate.
    private func row(verbatim title: String, icon: AppIcon, count: Int? = nil, section item: DashboardSection) -> some View {
        rowButton(Text(verbatim: title), icon: icon, count: count, section: item)
    }

    private func rowButton(_ title: Text, icon: AppIcon, count: Int?, section item: DashboardSection) -> some View {
        let isSelected = item == section
        return Button { onSelect(item) } label: {
            HStack(spacing: 10) {
                icon.image(size: 16)
                    .frame(width: 20)
                title
                    .font(.workSans(.subheadline, weight: isSelected ? .semibold : .regular))
                    .lineLimit(1)
                Spacer(minLength: 8)
                if let count {
                    Text(verbatim: count.formatted())
                        .font(.workSans(.footnote))
                        .foregroundStyle(.secondary)
                }
            }
            .foregroundStyle(isSelected ? Color.penpotAccent : Color.primary)
            .padding(.horizontal, 12)
            .frame(height: Self.rowHeight)
            .background(RoundedRectangle(cornerRadius: 8).fill(isSelected ? Color.penpotSurfacePressed : Color.clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
