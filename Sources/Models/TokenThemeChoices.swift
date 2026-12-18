import Foundation
import Observation

/// Token themes picked in the app's token view, per file, while the app runs: only for
/// looking at what the tokens resolve to under another theme (dark mode, a density). The
/// file keeps its own active themes; nothing goes to the server. The Styles tab in Inspect
/// resolves the applied tokens under the same themes.
@MainActor @Observable
final class TokenThemeChoices {
    static let shared = TokenThemeChoices()

    private var byFile: [String: [String]] = [:]

    /// The themes picked for the file, nil while it shows its own.
    func themes(for fileID: String) -> [String]? { byFile[fileID] }

    func set(_ themes: [String]?, for fileID: String) { byFile[fileID] = themes }

    /// The file's tokens under the themes picked for it.
    func tokens(_ library: TokenLibrary?, fileID: String) -> TokenLibrary? {
        guard let library, let themes = byFile[fileID] else { return library }
        return library.activating(themes)
    }
}
