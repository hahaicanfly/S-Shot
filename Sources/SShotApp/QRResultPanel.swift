import AppKit
import SShotCore

/// Shows what an OCR run found as QR codes (FR-58): copy the content, or open a link after an explicit
/// confirmation. S-Shot itself never connects to anything (NFR-3); opening hands the URL to the default browser.
@MainActor
enum QRResultPanel {
    /// `ocrText` is what text recognition found in the same area, offered as an alternative copy.
    static func present(_ codes: [DetectedCode], ocrText: String, over window: NSWindow?) {
        let link = QRPayload.openableLink(in: codes)
        let alert = NSAlert()
        alert.messageText = L10n.plural("qr.title", codes.count)
        alert.informativeText = codes.map { QRPayload.displayText($0.payload) }.joined(separator: "\n\n")
        alert.addButton(withTitle: L10n.tr("qr.copy"))
        var openIndex: Int?
        if link != nil {
            alert.addButton(withTitle: L10n.tr("qr.open"))
            openIndex = 1
        }
        var textIndex: Int?
        if !ocrText.isEmpty {
            alert.addButton(withTitle: L10n.tr("qr.copyText"))
            textIndex = (openIndex ?? 0) + 1
        }
        alert.addButton(withTitle: L10n.tr("qr.close"))
        let chosen = alert.runModal().rawValue - NSApplication.ModalResponse.alertFirstButtonReturn.rawValue
        if chosen == 0 {
            copy(QRPayload.joined(codes))
            HUD.shared.show(L10n.tr("qr.copied"), kind: .success)
        } else if let link, chosen == openIndex {
            confirmAndOpen(link)
        } else if chosen == textIndex {
            copy(ocrText)
            HUD.shared.show(L10n.plural("ocr.copied", ocrText.split(separator: "\n").count), kind: .success)
        }
    }

    private static func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    /// Cancel is the first (default) button; nothing is opened unless the user presses Open.
    private static func confirmAndOpen(_ url: URL) {
        let confirm = NSAlert()
        confirm.messageText = L10n.tr("qr.confirm.title")
        confirm.informativeText = L10n.tr("qr.confirm.message", url.absoluteString)
        confirm.addButton(withTitle: L10n.tr("qr.confirm.cancel"))
        confirm.addButton(withTitle: L10n.tr("qr.confirm.open"))
        guard confirm.runModal() == .alertSecondButtonReturn else { return }
        NSWorkspace.shared.open(url)
    }
}
