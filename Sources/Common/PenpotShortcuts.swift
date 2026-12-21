import SwiftUI
import UIKit

/// The keyboard shortcuts, Penpot's own where it has them (`data/viewer/shortcuts.cljs`,
/// `data/dashboard/shortcuts.cljs`, `data/workspace/shortcuts.cljs`), for an iPad or an
/// iPhone with a keyboard. Screens say what each one does with
/// ``SwiftUICore/View/penpotShortcuts(isActive:_:)``; Settings lists them
/// (``KeyboardShortcutsView``).
enum PenpotShortcut: String, CaseIterable, Identifiable {
    // Dashboard
    case search, drafts, libraries, theme
    // Boards: the detail, the page canvas, the player
    case zoomIn, zoomOut, resetZoom, fitAll, zoomStyle, fullScreen
    case previousBoard, nextBoard
    case play, inspect, comments, guides, print
    case cancel

    var id: String { rawValue }

    struct Keys: Hashable {
        /// `UIKeyCommand`'s input.
        let input: String
        var modifiers: UIKeyModifierFlags = []
        /// Penpot's two-key shortcuts: "G", then this one.
        var afterG = false

        init(_ input: String, _ modifiers: UIKeyModifierFlags = [], afterG: Bool = false) {
            self.input = input
            self.modifiers = modifiers
            self.afterG = afterG
        }

        func hash(into hasher: inout Hasher) {
            hasher.combine(input)
            hasher.combine(modifiers.rawValue)
            hasher.combine(afterG)
        }

        /// The keys as Penpot writes them: "G I", "⇧F", "⌘F".
        var label: String {
            var label = afterG ? "G " : ""
            if modifiers.contains(.alternate) { label += "⌥" }
            if modifiers.contains(.shift) { label += "⇧" }
            if modifiers.contains(.command) { label += "⌘" }
            switch input {
            case UIKeyCommand.inputLeftArrow: return label + "←"
            case UIKeyCommand.inputRightArrow: return label + "→"
            case UIKeyCommand.inputEscape: return label + "esc"
            default: return label + input.uppercased()
            }
        }
    }

    /// Every way to press it; the first is the one shown.
    var keys: [Keys] {
        switch self {
        case .search: [Keys("f", .command)]
        case .drafts: [Keys("d", afterG: true)]
        case .libraries: [Keys("l", afterG: true)]
        case .theme: [Keys("m", .alternate)]
        // A US keyboard types "+" with Shift and Penpot takes the bare "=" too; ⌘ as in
        // every other app on the iPad.
        case .zoomIn: [Keys("+"), Keys("+", .shift), Keys("="), Keys("+", .command), Keys("=", .command)]
        case .zoomOut: [Keys("-"), Keys("-", .command)]
        case .resetZoom: [Keys("0", .shift), Keys("0", .command)]
        case .fitAll: [Keys("1", .shift)]
        case .zoomStyle: [Keys("f")]
        case .fullScreen: [Keys("f", .shift)]
        case .previousBoard: [Keys(UIKeyCommand.inputLeftArrow), Keys(UIKeyCommand.inputUpArrow),
                              Keys(UIKeyCommand.inputPageUp), Keys(" ", .shift), Keys("\r", .shift)]
        case .nextBoard: [Keys(UIKeyCommand.inputRightArrow), Keys(UIKeyCommand.inputDownArrow),
                          Keys(UIKeyCommand.inputPageDown), Keys(" "), Keys("\r")]
        case .play: [Keys("v", afterG: true)]
        case .inspect: [Keys("i", afterG: true)]
        case .comments: [Keys("c", afterG: true)]
        case .guides: [Keys("'", .command)]
        case .print: [Keys("p", .command)]
        // Many of the iPad's keyboards have no Esc key: ⌘. is theirs.
        case .cancel: [Keys(UIKeyCommand.inputEscape), Keys(".", .command)]
        }
    }

    var title: String {
        switch self {
        case .search: .appLocalized("Search")
        case .drafts: .appLocalized("Go to drafts")
        case .libraries: .appLocalized("Go to shared libraries")
        case .theme: .appLocalized("Change theme")
        case .zoomIn: .appLocalized("Zoom in")
        case .zoomOut: .appLocalized("Zoom out")
        case .resetZoom: .appLocalized("Reset zoom")
        case .fitAll: .appLocalized("Zoom to fit all")
        case .zoomStyle: .appLocalized("Toggle zoom style")
        case .fullScreen: .appLocalized("Toggle fullscreen")
        case .previousBoard: .appLocalized("Previous board")
        case .nextBoard: .appLocalized("Next board")
        case .play: .appLocalized("Play prototype")
        case .inspect: .appLocalized("Inspect")
        case .comments: .appLocalized("Comments")
        case .guides: .appLocalized("Show / Hide guides")
        case .print: .appLocalized("Print")
        case .cancel: .appLocalized("Cancel")
        }
    }

    /// Penpot's zoom step.
    static let zoomStep: CGFloat = 1.3

    static let dashboard: [PenpotShortcut] = [.search, .drafts, .libraries, .theme]
    static let boards: [PenpotShortcut] = allCases.filter { !dashboard.contains($0) }
}

extension View {
    /// What keyboard shortcuts do on this screen, with Penpot's "Change theme" on every one.
    /// Not `isActive` while a sheet or another screen covers it.
    func penpotShortcuts(isActive: Bool = true, _ actions: [PenpotShortcut: () -> Void]) -> some View {
        modifier(PenpotShortcutsModifier(isActive: isActive, actions: actions))
    }
}

private struct PenpotShortcutsModifier: ViewModifier {
    @Environment(AppSettings.self) private var settings
    let isActive: Bool
    let actions: [PenpotShortcut: () -> Void]

    func body(content: Content) -> some View {
        var actions = actions
        actions[.theme] = { [settings] in settings.theme = settings.theme.next }
        return content.background {
            ShortcutCatcher(isActive: isActive && !TextEditing.shared.isActive, actions: actions)
                .accessibilityHidden(true)
        }
    }
}

/// Takes the keys as the first responder, so it is always one screen that has them. SwiftUI's
/// `keyboardShortcut` knows no shortcuts of two keys, and can't keep the second one out of
/// the list iPadOS shows while ⌘ is held.
private struct ShortcutCatcher: UIViewRepresentable {
    let isActive: Bool
    let actions: [PenpotShortcut: () -> Void]

    func makeUIView(context: Context) -> ShortcutCatcherView { ShortcutCatcherView() }

    func updateUIView(_ view: ShortcutCatcherView, context: Context) {
        view.actions = actions
        view.isActive = isActive
    }
}

final class ShortcutCatcherView: UIView {
    var actions: [PenpotShortcut: () -> Void] = [:]
    var isActive = false {
        didSet {
            guard isActive != oldValue else { return }
            if isActive { claim() } else { resignFirstResponder() }
        }
    }

    /// When "G" was pressed, and how long it waits for the second key (Penpot's Mousetrap).
    private var prefixPressed: Date?
    private static let prefixTimeout: TimeInterval = 1

    override var canBecomeFirstResponder: Bool { isActive }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        claim()
    }

    /// A turn later: what had the keys (a closing sheet, a text field) is done with them.
    private func claim() {
        guard isActive, window != nil else { return }
        Task { @MainActor [weak self] in
            guard let self, isActive, window != nil, !TextEditing.shared.isActive else { return }
            becomeFirstResponder()
        }
    }

    override var keyCommands: [UIKeyCommand]? {
        guard isActive else { return nil }
        let shortcuts = PenpotShortcut.allCases.filter { actions[$0] != nil }
        var commands = shortcuts.flatMap { shortcut in
            shortcut.keys.enumerated().map { index, keys in
                let command = UIKeyCommand(title: shortcut.title, action: #selector(pressed(_:)),
                                           input: keys.input, modifierFlags: keys.modifiers,
                                           propertyList: [shortcut.rawValue, index])
                // iPadOS lists the titles while ⌘ is held: each once, and it can't show two keys.
                if index > 0 || keys.afterG { command.attributes = .hidden }
                return command
            }
        }
        if shortcuts.contains(where: { $0.keys.contains(where: \.afterG) }) {
            let prefix = UIKeyCommand(title: "", action: #selector(prefixKeyPressed), input: "g", modifierFlags: [])
            prefix.attributes = .hidden
            commands.append(prefix)
        }
        // Space and the arrows too, which would move the focus otherwise.
        for command in commands { command.wantsPriorityOverSystemBehavior = true }
        // The first match counts: ⇧0 is "Reset zoom" on a German keyboard too, where it
        // types the "=" that zooms in.
        return commands.filter { !$0.modifierFlags.isEmpty } + commands.filter(\.modifierFlags.isEmpty)
    }

    @objc private func prefixKeyPressed() { prefixPressed = .now }

    @objc private func pressed(_ command: UIKeyCommand) {
        let prefix = prefixPressed
        prefixPressed = nil
        guard let list = command.propertyList as? [Any], let name = list.first as? String,
              let index = list.last as? Int, let shortcut = PenpotShortcut(rawValue: name) else { return }
        if shortcut.keys[index].afterG {
            guard let prefix, -prefix.timeIntervalSinceNow < Self.prefixTimeout else { return }
        }
        actions[shortcut]?()
    }
}

/// Whether a text field has the keyboard, anywhere in the app.
@MainActor @Observable
final class TextEditing {
    static let shared = TextEditing()
    private(set) var isActive = false

    private init() {
        let center = NotificationCenter.default
        for name in [UITextField.textDidBeginEditingNotification, UITextView.textDidBeginEditingNotification] {
            center.addObserver(forName: name, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { TextEditing.shared.isActive = true }
            }
        }
        for name in [UITextField.textDidEndEditingNotification, UITextView.textDidEndEditingNotification] {
            center.addObserver(forName: name, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { TextEditing.shared.isActive = false }
            }
        }
    }
}
