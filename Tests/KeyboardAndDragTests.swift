import XCTest
@testable import PenpotiOS

/// Keyboard shortcuts (``PenpotShortcut``) and boards dragged into other apps (``BoardDrag``).
@MainActor
final class KeyboardAndDragTests: XCTestCase {

    // MARK: - Shortcuts

    /// The same keys twice would run whichever comes first.
    func testNoKeysTwice() {
        let keys = PenpotShortcut.allCases.flatMap(\.keys)
        XCTAssertEqual(Set(keys).count, keys.count)
        XCTAssertFalse(keys.contains(.init("g")), "G waits for a second key")
    }

    func testLabels() {
        XCTAssertEqual(PenpotShortcut.inspect.keys[0].label, "G I")
        XCTAssertEqual(PenpotShortcut.fullScreen.keys[0].label, "⇧F")
        XCTAssertEqual(PenpotShortcut.search.keys[0].label, "⌘F")
        XCTAssertEqual(PenpotShortcut.theme.keys[0].label, "⌥M")
        XCTAssertEqual(PenpotShortcut.nextBoard.keys[0].label, "→")
        XCTAssertEqual(PenpotShortcut.cancel.keys[0].label, "esc")
    }

    private func catcher(_ actions: [PenpotShortcut: () -> Void]) -> ShortcutCatcherView {
        let view = ShortcutCatcherView()
        view.actions = actions
        view.isActive = true
        return view
    }

    private func press(_ input: String, _ modifiers: UIKeyModifierFlags = [], on view: ShortcutCatcherView) {
        guard let command = view.keyCommands?.first(where: { $0.input == input && $0.modifierFlags == modifiers }),
              let action = command.action else { return XCTFail("no command for \(input)") }
        view.perform(action, with: command)
    }

    func testRunsWhatTheScreenGives() {
        var ran: [String] = []
        let view = catcher([.zoomIn: { ran.append("in") }, .cancel: { ran.append("cancel") }])
        press("+", on: view)
        press("=", .command, on: view)
        press(UIKeyCommand.inputEscape, on: view)
        press(".", .command, on: view)
        XCTAssertEqual(ran, ["in", "in", "cancel", "cancel"])
        XCTAssertNil(view.keyCommands?.first { $0.input == "f" }, "nothing the screen doesn't do")
    }

    /// Penpot's "G I": I alone does nothing, and G counts once.
    func testTwoKeys() {
        var opened = 0
        let view = catcher([.inspect: { opened += 1 }])
        press("i", on: view)
        XCTAssertEqual(opened, 0)
        press("g", on: view)
        press("i", on: view)
        XCTAssertEqual(opened, 1)
        press("i", on: view)
        XCTAssertEqual(opened, 1)
    }

    /// On a German keyboard ⇧0 types the "=" that zooms in: the one with Shift comes first.
    func testShiftedKeysComeFirst() throws {
        let commands = try XCTUnwrap(catcher([.zoomIn: {}, .resetZoom: {}]).keyCommands)
        let reset = try XCTUnwrap(commands.firstIndex { $0.input == "0" && $0.modifierFlags == .shift })
        let zoomIn = try XCTUnwrap(commands.firstIndex { $0.input == "=" && $0.modifierFlags.isEmpty })
        XCTAssertLessThan(reset, zoomIn)
    }

    /// A covered screen has no keys.
    func testInactiveScreen() {
        let view = catcher([.zoomIn: {}])
        view.isActive = false
        XCTAssertNil(view.keyCommands)
        XCTAssertFalse(view.canBecomeFirstResponder)
    }

    /// Penpot's `toggle-theme`: dark, light, system.
    func testThemeOrder() {
        XCTAssertEqual(PenpotTheme.dark.next, .light)
        XCTAssertEqual(PenpotTheme.light.next, .system)
        XCTAssertEqual(PenpotTheme.system.next, .dark)
    }

    // MARK: - Dragging a board

    /// A slash would be a folder.
    func testFileNames() {
        XCTAssertEqual(BoardDrag.fileName(for: "Flat white"), "Flat white")
        XCTAssertEqual(BoardDrag.fileName(for: "Icon / Home"), "Icon - Home")
        XCTAssertEqual(BoardDrag.fileName(for: "Button/Style=Primary"), "Button - Style=Primary")
        XCTAssertEqual(BoardDrag.fileName(for: " / "), "Penpot")
    }

    func testPictureScale() {
        XCTAssertEqual(BoardRenders.pictureScale(for: CGSize(width: 402, height: 874)), 2)
        let huge = CGSize(width: 10_000, height: 16_000)
        let scale = BoardRenders.pictureScale(for: huge)
        XCTAssertEqual(huge.width * scale * huge.height * scale, 40_000_000, accuracy: 1)
        XCTAssertEqual(BoardRenders.pictureScale(for: .zero), 1)
    }

    /// The picture at twice the board's size, the PDF with the board's own.
    func testPictureAndPDF() async throws {
        let bounds = CGRect(x: 0, y: 0, width: 100, height: 60)
        let data = UIGraphicsPDFRenderer(bounds: bounds).pdfData { context in
            context.beginPage()
            UIColor.red.setFill()
            context.fill(bounds)
        }
        let document = try XCTUnwrap(CGDataProvider(data: data as CFData).flatMap(CGPDFDocument.init))
        let drawn = await BoardRenders.image(of: document)
        let image = try XCTUnwrap(drawn)
        XCTAssertEqual(image.size, CGSize(width: 200, height: 120))
        let copy = try XCTUnwrap(BoardRenders.data(of: document))
        let again = try XCTUnwrap(CGDataProvider(data: copy as CFData).flatMap(CGPDFDocument.init))
        XCTAssertEqual(again.numberOfPages, 1)
        XCTAssertEqual(again.page(at: 1)?.getBoxRect(.mediaBox).size, bounds.size)
    }
}
