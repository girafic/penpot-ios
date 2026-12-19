import Foundation

/// What a team's menu shows: its projects and the counts beside Penpot's sections, and its
/// recent files. The phone's team screen (``TeamDashboardView``) and the dashboard's sidebar
/// on wide screens (``DashboardSidebar``) read the same.
@MainActor @Observable
final class TeamOverview {
    let team: Team

    var projects: [Project] = []
    /// nil until loaded (or when the fetch failed) — the row then shows no count.
    var memberCount: Int?
    /// nil until loaded (or on servers without the trash API) — the row then shows no count.
    var deletedCount: Int?
    /// Font FAMILIES (matching the grouped Fonts screen), not individual variants.
    var fontCount: Int?
    var libraryCount: Int?
    var templateCount: Int?
    /// The team's recently modified files; empty hides the section.
    var recentFiles: [FileListItem] = []
    var isLoading = true
    var errorMessage: String?

    init(team: Team) {
        self.team = team
    }

    /// Active (non-deleted) projects in API order.
    var activeProjects: [Project] { projects.filter { $0.deletedAt == nil } }
    var defaultProject: Project? { activeProjects.first(where: \.isDefaultProject) }
    var regularProjects: [Project] { activeProjects.filter { !$0.isDefaultProject } }
    var pinnedProjects: [Project] { regularProjects.filter(\.isPinnedFlag) }

    /// Loads everything; a 401 signs the account out, as everywhere.
    func load(appState: AppState) async {
        guard let client = appState.client else { return }
        isLoading = true
        errorMessage = nil
        do {
            // The counts are garnish — a failing fetch (flaky connection, trash needs
            // Penpot ≥ 2.12) must not blank the menu.
            async let loadedProjects = client.projects(teamID: team.id)
            async let loadedDeleted = try? client.deletedFiles(teamID: team.id)
            async let loadedFonts = try? client.fontVariants(teamID: team.id)
            async let loadedLibraries = try? client.sharedLibraries(teamID: team.id)
            async let loadedTemplates = try? client.builtinTemplates()
            async let loadedRecent = try? client.recentFiles(teamID: team.id)
            if team.isDefault != true {
                // No members row for the personal team — skip the extra request there.
                async let loadedMembers = try? client.teamMembers(teamID: team.id)
                memberCount = await loadedMembers?.count
            }
            projects = try await loadedProjects
            deletedCount = await loadedDeleted?.count
            // Families, not variants — the Fonts screen groups by family.
            fontCount = await loadedFonts.map { variants in
                Set(variants.map { $0.fontId ?? $0.fontFamily }).count
            }
            libraryCount = await loadedLibraries?.count
            templateCount = await loadedTemplates?.count
            recentFiles = await loadedRecent ?? []
        } catch {
            if case PenpotError.unauthorized = error {
                appState.logout()
            } else {
                errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            }
        }
        isLoading = false
    }
}
