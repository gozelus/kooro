import AppKit
import ApplicationServices
import CapiCore
import Foundation

/// Lightweight contextual payload captured non-blockingly when summoning `Capi` from a foreground app.
struct FrontmostCapturedContext: Equatable, Sendable {
    enum SourceKind: Equatable, Sendable {
        case selectedText(appName: String, summary: String)
        case finderFiles(count: Int)
        case recentScreenshot(dimensions: String)
    }

    let sourceKind: SourceKind
    let bannerLabel: String
    let iconSymbol: String
    let chip: ComposerPastedChip
}

/// Zero-latency foreground context probe reading AX text selections (`50ms` timeout cap),
/// Finder file selections, or newly copied screenshots off the main thread.
enum FrontmostContextService {
    static func capture(
        previousApp: NSRunningApplication?,
        latestClipboardEntry: ClipboardEntry?,
        clipboardStore: ClipboardStore
    ) async -> FrontmostCapturedContext? {
        let appPID = previousApp?.processIdentifier
        let appBundleID = previousApp?.bundleIdentifier
        let appName = previousApp?.localizedName ?? "当前应用"
        let mainBundleID = Bundle.main.bundleIdentifier

        return await Task.detached(priority: .userInitiated) {
            if AXIsProcessTrusted(),
               let pid = appPID,
               appBundleID != mainBundleID
            {
                let appElement = AXUIElementCreateApplication(pid)
                AXUIElementSetMessagingTimeout(appElement, 0.05)

                if let focused = copyElementAttribute(appElement, attribute: kAXFocusedUIElementAttribute) {
                    AXUIElementSetMessagingTimeout(focused, 0.05)

                    if appBundleID == "com.apple.finder" {
                        let urls = extractSelectedFileURLs(from: focused)
                        if !urls.isEmpty {
                            let paths = urls.map(\.path)
                            let preview = urls.count == 1
                                ? urls[0].lastPathComponent
                                : "Finder 选中 \(urls.count) 个文件"
                            let title = preview.count > 24 ? String(preview.prefix(24)) + "…" : preview
                            let chip = ComposerPastedChip(
                                kind: .textSnippet(previewTitle: title, countBadge: "\(urls.count) 项"),
                                rawText: "[Finder 当前选中文件]\n" + paths.joined(separator: "\n")
                            )
                            return FrontmostCapturedContext(
                                sourceKind: .finderFiles(count: urls.count),
                                bannerLabel: "附带 Finder 选中的 \(urls.count) 个文件",
                                iconSymbol: "folder.badge.plus",
                                chip: chip
                            )
                        }
                    } else if let selectedText = copyStringAttribute(focused, attribute: kAXSelectedTextAttribute) {
                        let trimmed = selectedText.trimmingCharacters(in: .whitespacesAndNewlines)
                        if trimmed.count >= 2 && trimmed.count <= 40_000 {
                            let lines = trimmed.components(separatedBy: .newlines)
                            let summary = lines.count >= 2 ? "\(lines.count) 行" : "\(trimmed.count) 字"
                            let firstLine = lines
                                .map { $0.trimmingCharacters(in: .whitespaces) }
                                .first(where: { !$0.isEmpty }) ?? "选中文本"
                            let snippetPreview = firstLine.count > 20
                                ? String(firstLine.prefix(20)) + "…"
                                : firstLine
                            let chip = ComposerPastedChip(
                                kind: .textSnippet(previewTitle: "\(appName): \(snippetPreview)", countBadge: summary),
                                rawText: "[来自 \(appName) 的选中文本]\n\(selectedText)"
                            )
                            return FrontmostCapturedContext(
                                sourceKind: .selectedText(appName: appName, summary: summary),
                                bannerLabel: "附带 \(appName) 选中文本 · \(summary)",
                                iconSymbol: "selection.pin.in.out",
                                chip: chip
                            )
                        }
                    }
                }
            }

            if let entry = latestClipboardEntry,
               case .image(let meta) = entry.content,
               Date().timeIntervalSince(entry.copiedAt) <= 45
            {
                let imagePath = clipboardStore.imageURL(for: meta).path
                if FileManager.default.fileExists(atPath: imagePath) {
                    let dimensions = "\(meta.pixelWidth)×\(meta.pixelHeight)"
                    let chip = ComposerPastedChip(
                        kind: .textSnippet(previewTitle: "刚截的屏幕图片", countBadge: dimensions),
                        rawText: "[刚刚复制的本地图片路径: \(imagePath) (\(dimensions))]"
                    )
                    return FrontmostCapturedContext(
                        sourceKind: .recentScreenshot(dimensions: dimensions),
                        bannerLabel: "附带刚截的图片 \(dimensions)",
                        iconSymbol: "photo.on.rectangle",
                        chip: chip
                    )
                }
            }

            return nil
        }.value
    }

    // MARK: - Accessibility Helpers

    private static func copyElementAttribute(_ element: AXUIElement, attribute: String) -> AXUIElement? {
        var value: CFTypeRef?
        let err = AXUIElementCopyAttributeValue(element, attribute as CFString, &value)
        guard err == .success, let raw = value, CFGetTypeID(raw) == AXUIElementGetTypeID() else {
            return nil
        }
        return (raw as! AXUIElement)
    }

    private static func copyStringAttribute(_ element: AXUIElement, attribute: String) -> String? {
        var value: CFTypeRef?
        let err = AXUIElementCopyAttributeValue(element, attribute as CFString, &value)
        guard err == .success else { return nil }
        return value as? String
    }

    private static func extractSelectedFileURLs(from focusedElement: AXUIElement) -> [URL] {
        for attr in [kAXSelectedChildrenAttribute, kAXSelectedRowsAttribute] {
            var value: CFTypeRef?
            let err = AXUIElementCopyAttributeValue(focusedElement, attr as CFString, &value)
            guard err == .success, let children = value as? [AnyObject], !children.isEmpty else {
                continue
            }
            var urls: [URL] = []
            for child in children.prefix(20) {
                guard CFGetTypeID(child) == AXUIElementGetTypeID() else { continue }
                let axChild = child as! AXUIElement
                AXUIElementSetMessagingTimeout(axChild, 0.03)
                var urlValue: CFTypeRef?
                if AXUIElementCopyAttributeValue(axChild, kAXURLAttribute as CFString, &urlValue) == .success,
                   let nsURL = urlValue as? URL,
                   nsURL.isFileURL
                {
                    urls.append(nsURL)
                }
            }
            if !urls.isEmpty {
                return urls
            }
        }
        return []
    }
}
