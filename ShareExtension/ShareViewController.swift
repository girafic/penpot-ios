import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// "Share → Viewer": hands a Penpot link from any app (Mail, Messages, Safari, a chat) to
/// the app, which opens it as it opens a pasted one (`viewerforpenpot://open?url=<link>`,
/// ``PenpotLink``).
///
/// iOS gives a share extension no API to open its app (`NSExtensionContext.open` serves
/// widgets and iMessage apps only), so the app is opened through the `UIApplication` the
/// responder chain leads to. Where that doesn't work, the link goes to the clipboard and
/// the extension says to paste it in the app (the dashboard's ↗).
final class ShareViewController: UIViewController {
    private let model = ShareModel()

    override func viewDidLoad() {
        super.viewDidLoad()
        let host = UIHostingController(rootView: ShareView(model: model) { [weak self] in self?.finish() })
        addChild(host)
        host.view.frame = view.bounds
        host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        host.view.backgroundColor = .clear
        view.addSubview(host.view)
        host.didMove(toParent: self)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard model.state == .working else { return }
        Task { await handOver() }
    }

    private func handOver() async {
        guard let link = await sharedLink(), let appURL = link.appURL else {
            model.state = .notPenpot
            return
        }
        if await openApp(appURL) {
            finish()
        } else {
            UIPasteboard.general.string = link.url.absoluteString
            model.state = .copied
        }
    }

    private func finish() {
        extensionContext?.completeRequest(returningItems: nil)
    }

    /// The first Penpot link among what was shared: a URL, or one in shared text.
    private func sharedLink() async -> PenpotLink? {
        let items = extensionContext?.inputItems as? [NSExtensionItem] ?? []
        for item in items {
            for provider in item.attachments ?? [] {
                if provider.hasItemConformingToTypeIdentifier(UTType.url.identifier),
                   let url = try? await provider.loadItem(forTypeIdentifier: UTType.url.identifier) as? URL,
                   let link = PenpotLink(url: url) {
                    return link
                }
                if provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier),
                   let text = try? await provider.loadItem(forTypeIdentifier: UTType.plainText.identifier) as? String,
                   let link = PenpotLink(text: text) {
                    return link
                }
            }
            if let text = item.attributedContentText?.string, let link = PenpotLink(text: text) {
                return link
            }
        }
        return nil
    }

    /// Opens the app at `url` through its `UIApplication`. Its `open(_:options:)` is
    /// declared unavailable to extensions, so it goes by selector; the answer comes from
    /// its completion (false where iOS refuses), or after two seconds without one.
    private func openApp(_ url: URL) async -> Bool {
        let selector = NSSelectorFromString("openURL:options:completionHandler:")
        var responder: UIResponder? = self
        while let current = responder, !(current is UIApplication) { responder = current.next }
        guard let application = responder as? UIApplication, application.responds(to: selector) else { return false }

        typealias Open = @convention(c) (UIApplication, Selector, NSURL, NSDictionary,
                                         (@convention(block) (Bool) -> Void)?) -> Void
        let open = unsafeBitCast(application.method(for: selector), to: Open.self)
        return await withCheckedContinuation { continuation in
            let answer = OnceAnswer(continuation)
            open(application, selector, url as NSURL, NSDictionary()) { answer.give($0) }
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { answer.give(false) }
        }
    }
}

/// Resumes its continuation once, with whichever answer comes first.
private final class OnceAnswer: @unchecked Sendable {
    private var continuation: CheckedContinuation<Bool, Never>?
    private let lock = NSLock()

    init(_ continuation: CheckedContinuation<Bool, Never>) { self.continuation = continuation }

    func give(_ value: Bool) {
        lock.lock()
        let waiting = continuation
        continuation = nil
        lock.unlock()
        waiting?.resume(returning: value)
    }
}

@MainActor
private final class ShareModel: ObservableObject {
    enum State { case working, copied, notPenpot }
    @Published var state = State.working
}

/// Only shown where the app couldn't be opened, or nothing shared was a Penpot link.
private struct ShareView: View {
    @ObservedObject var model: ShareModel
    let done: () -> Void

    var body: some View {
        ZStack {
            Color.penpotPage.ignoresSafeArea()
            if model.state != .working {
                VStack(spacing: 16) {
                    VStack(spacing: 8) {
                        if model.state == .copied {
                            Text("Link copied")
                                .font(.workSans(.headline))
                            Text("Open Viewer and paste it there with ↗.")
                                .font(.workSans(.subheadline))
                                .foregroundStyle(.secondary)
                        } else {
                            Text("This isn’t a link to Penpot.")
                                .font(.workSans(.subheadline))
                                .foregroundStyle(.secondary)
                        }
                    }
                    .multilineTextAlignment(.center)
                    Button("Done", action: done)
                        .buttonStyle(.penpot(.primary, fullWidth: true))
                }
                .padding(24)
                .frame(maxWidth: 420)
            }
        }
    }
}
