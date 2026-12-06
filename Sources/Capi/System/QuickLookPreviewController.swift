import AppKit
import Quartz

/// Coordinates macOS QuickLook (`QLPreviewPanel`) previews for selected local files.
@MainActor
final class QuickLookPreviewController: NSObject, QLPreviewPanelDataSource, QLPreviewPanelDelegate {
    static let shared = QuickLookPreviewController()

    private var currentURL: URL?

    private override init() {
        super.init()
    }

    var isVisible: Bool {
        QLPreviewPanel.sharedPreviewPanelExists() && (QLPreviewPanel.shared()?.isVisible == true)
    }

    /// Toggles the shared QuickLook preview panel for `url`.
    /// - If the panel is already visible for the same file, hides it.
    /// - If the panel is visible for a different file, switches the preview to `url`.
    /// - Otherwise opens the panel displaying `url`.
    func togglePreview(for url: URL) {
        if QLPreviewPanel.sharedPreviewPanelExists(),
           let panel = QLPreviewPanel.shared(),
           panel.isVisible
        {
            if currentURL?.standardizedFileURL == url.standardizedFileURL {
                panel.orderOut(nil)
                currentURL = nil
                return
            }

            currentURL = url
            panel.dataSource = self
            panel.delegate = self
            panel.currentPreviewItemIndex = 0
            panel.reloadData()
            panel.refreshCurrentPreviewItem()
            panel.orderFront(nil)
            return
        }

        currentURL = url
        guard let panel = QLPreviewPanel.shared() else { return }
        panel.dataSource = self
        panel.delegate = self
        panel.currentPreviewItemIndex = 0
        panel.reloadData()
        panel.orderFront(nil)
    }

    /// Updates the displayed preview item if and only if the shared QuickLook panel already exists and is visible.
    func updatePreviewIfVisible(for url: URL) {
        guard QLPreviewPanel.sharedPreviewPanelExists(),
              let panel = QLPreviewPanel.shared(),
              panel.isVisible
        else {
            return
        }

        guard currentURL?.standardizedFileURL != url.standardizedFileURL else {
            return
        }

        currentURL = url
        panel.dataSource = self
        panel.delegate = self
        panel.currentPreviewItemIndex = 0
        panel.reloadData()
        panel.refreshCurrentPreviewItem()
    }

    /// Closes the shared QuickLook panel if it already exists and is visible, without instantiating it otherwise.
    func closeIfVisible() {
        guard QLPreviewPanel.sharedPreviewPanelExists(),
              let panel = QLPreviewPanel.shared()
        else {
            return
        }

        if panel.isVisible {
            panel.orderOut(nil)
        }
        currentURL = nil
    }

    // MARK: - QLPreviewPanelDataSource

    nonisolated func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int {
        MainActor.assumeIsolated {
            currentURL == nil ? 0 : 1
        }
    }

    nonisolated func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> (any QLPreviewItem)! {
        let url: URL? = MainActor.assumeIsolated {
            guard index == 0 else { return nil }
            return currentURL
        }
        return url.map { $0 as NSURL }
    }
}
