import SwiftUI
import UIKit

/// AirPrint for boards, the app's own (Penpot prints nothing; its exporter makes PDFs): the
/// vector PDF the app draws on the device, a page per board (a board taller than WebKit's
/// 14,400 pt page limit on several), handed to the system's print panel, which scales each
/// page to the paper and turns the wide ones.
struct BoardPrintJob: Identifiable {
    let id = UUID()
    /// The print job's name: the board's, or the file's for several.
    let name: String
    /// Each board with the renders of its own revision (one may have changed live).
    let boards: [(board: Board, renders: BoardRenders)]
}

@MainActor
enum BoardPrinting {
    /// The boards as one PDF, drawn on the device or by the exporter: nil when one of them
    /// can't be drawn, so a print never lacks a board.
    static func document(of job: BoardPrintJob) async -> Data? {
        let data = NSMutableData()
        guard let consumer = CGDataConsumer(data: data as CFMutableData),
              let context = CGContext(consumer: consumer, mediaBox: nil, nil) else { return nil }
        for item in job.boards {
            guard !Task.isCancelled, let document = await item.renders.vector(of: item.board),
                  BoardRenders.append(document, to: context) else {
                context.closePDF()
                return nil
            }
        }
        context.closePDF()
        return data as Data
    }

    /// The system's print panel for a PDF; false where the device can't print.
    static func present(_ pdf: Data, name: String) -> Bool {
        guard UIPrintInteractionController.isPrintingAvailable else { return false }
        let info = UIPrintInfo.printInfo()
        info.outputType = .general
        info.jobName = name
        let controller = UIPrintInteractionController.shared
        controller.printInfo = info
        controller.printingItem = pdf
        controller.present(animated: true)
        return true
    }
}

private struct BoardPrintPresentation: ViewModifier {
    @Binding var job: BoardPrintJob?
    @State private var failed = false

    func body(content: Content) -> some View {
        content
            .overlay {
                if job != nil {
                    ZStack {
                        Color.black.opacity(0.25).ignoresSafeArea()
                        PencilLoadingBadge(message: Text("Preparing to print…"))
                    }
                }
            }
            .task(id: job?.id) {
                guard let job else { return }
                let pdf = await BoardPrinting.document(of: job)
                guard !Task.isCancelled, self.job?.id == job.id else { return }
                self.job = nil
                if pdf.map({ BoardPrinting.present($0, name: job.name) }) != true { failed = true }
            }
            .alert("Something went wrong", isPresented: $failed) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("The boards couldn't be drawn for printing.")
            }
    }
}

extension View {
    /// Draws the job's boards while a pencil says so, then shows the print panel.
    func boardPrinting(_ job: Binding<BoardPrintJob?>) -> some View {
        modifier(BoardPrintPresentation(job: job))
    }
}
