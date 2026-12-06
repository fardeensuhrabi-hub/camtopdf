import MessageUI
import SwiftUI
import UIKit

/// Standard iOS share sheet. `onComplete` reports whether the user
/// actually shared (true) or cancelled (false).
struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    var onComplete: ((Bool) -> Void)? = nil

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let controller = UIActivityViewController(activityItems: items, applicationActivities: nil)
        controller.completionWithItemsHandler = { _, completed, _, _ in
            onComplete?(completed)
        }
        return controller
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

/// Mail composer with the PDF attached. Only present when
/// MFMailComposeViewController.canSendMail() is true.
struct MailComposer: UIViewControllerRepresentable {
    let pdf: BuiltPDF
    var onFinish: ((Bool) -> Void)? = nil // true if the mail was sent

    func makeUIViewController(context: Context) -> MFMailComposeViewController {
        let composer = MFMailComposeViewController()
        composer.mailComposeDelegate = context.coordinator
        composer.setSubject(pdf.fileName)
        if let data = try? Data(contentsOf: pdf.url) {
            composer.addAttachmentData(data, mimeType: "application/pdf", fileName: pdf.fileName)
        }
        return composer
    }

    func updateUIViewController(_ uiViewController: MFMailComposeViewController, context: Context) {}

    func makeCoordinator() -> Coordinator {
        Coordinator(onFinish: onFinish)
    }

    final class Coordinator: NSObject, MFMailComposeViewControllerDelegate {
        private let onFinish: ((Bool) -> Void)?

        init(onFinish: ((Bool) -> Void)?) {
            self.onFinish = onFinish
        }

        func mailComposeController(
            _ controller: MFMailComposeViewController,
            didFinishWith result: MFMailComposeResult,
            error: Error?
        ) {
            controller.dismiss(animated: true)
            onFinish?(result == .sent)
        }
    }
}

/// Sends the PDF straight to WhatsApp using its document UTI, falling back
/// to the standard share sheet when WhatsApp is not installed.
/// Requires "whatsapp" in LSApplicationQueriesSchemes (see Info.plist).
final class WhatsAppSharer: NSObject, UIDocumentInteractionControllerDelegate {
    static let shared = WhatsAppSharer()

    private var controller: UIDocumentInteractionController?
    private var onSent: (() -> Void)?

    private override init() {
        super.init()
    }

    static var isWhatsAppInstalled: Bool {
        guard let url = URL(string: "whatsapp://") else { return false }
        return UIApplication.shared.canOpenURL(url)
    }

    /// Returns false when WhatsApp is unavailable or the menu could not be
    /// shown, so the caller can fall back to the share sheet.
    func share(_ pdf: BuiltPDF, onSent: @escaping () -> Void) -> Bool {
        guard Self.isWhatsAppInstalled,
              let presenter = UIApplication.shared.topViewController else {
            return false
        }
        let interaction = UIDocumentInteractionController(url: pdf.url)
        interaction.uti = "net.whatsapp.document"
        interaction.name = pdf.fileName
        interaction.delegate = self
        controller = interaction
        self.onSent = onSent
        return interaction.presentOpenInMenu(from: presenter.view.bounds, in: presenter.view, animated: true)
    }

    func documentInteractionController(
        _ controller: UIDocumentInteractionController,
        didEndSendingToApplication application: String?
    ) {
        onSent?()
        onSent = nil
        self.controller = nil
    }

    func documentInteractionControllerDidDismissOpenInMenu(
        _ controller: UIDocumentInteractionController
    ) {
        // Menu dismissed without picking an app: keep the PDF sheet open.
        onSent = nil
        self.controller = nil
    }
}

extension UIApplication {
    /// The view controller currently on screen, for presenting UIKit UI.
    var topViewController: UIViewController? {
        let scenes = connectedScenes.compactMap { $0 as? UIWindowScene }
        let window = scenes.flatMap(\.windows).first { $0.isKeyWindow }
        var top = window?.rootViewController
        while let presented = top?.presentedViewController {
            top = presented
        }
        return top
    }
}
