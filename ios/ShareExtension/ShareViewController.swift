import receive_sharing_intent

/// iOS Share Extension entry point forwarding shared URLs and text to SAVEBOX.
class ShareViewController: RSIShareViewController {
    // Auto-redirect directly into SAVEBOX so the Flutter QuickSaveSheet handles
    // live platform detection, collection selection, and personal notes.
    // Override to return false to show the extension's inline compose card first.
    override func shouldAutoRedirect() -> Bool {
        return true
    }
}
