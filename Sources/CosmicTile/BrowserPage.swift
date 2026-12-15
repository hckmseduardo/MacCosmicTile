import AppKit
import TileCore

@MainActor enum BrowserPage {
    private static let supported: Set<String> = [
        "com.apple.Safari", "com.google.Chrome", "com.google.Chrome.canary",
        "org.chromium.Chromium", "com.microsoft.edgemac", "com.brave.Browser",
        "org.mozilla.firefox", "com.vivaldi.Vivaldi", "company.thebrowser.Browser"
    ]

    static func url(in app: NSRunningApplication) -> URL? {
        guard !app.isTerminated, let bundle = app.bundleIdentifier, supported.contains(bundle),
              AXIsProcessTrusted() else { return nil }
        let root = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(root, 0.15)
        guard let window = (Accessibility.value(root, kAXFocusedWindowAttribute)
                            ?? Accessibility.value(root, kAXMainWindowAttribute)),
              CFGetTypeID(window) == AXUIElementGetTypeID() else { return nil }
        let element = unsafeDowncast(window, to: AXUIElement.self)
        if let url = pageURL(Accessibility.value(element, kAXDocumentAttribute)) { return url }
        var queue = [element]
        var cursor = 0
        let end = ContinuousClock.now + .milliseconds(300)
        while cursor < queue.count, cursor < 100, ContinuousClock.now < end {
            let candidate = queue[cursor]
            cursor += 1
            if Accessibility.value(candidate, kAXRoleAttribute) as? String == "AXWebArea" {
                // The outer web area represents the page. Skip the contents and any embedded frames.
                if let url = pageURL(Accessibility.value(candidate, kAXURLAttribute)) { return url }
                continue
            }
            if let children = Accessibility.value(candidate, kAXChildrenAttribute) as? [AXUIElement] {
                queue.append(contentsOf: children.prefix(100 - queue.count))
            }
        }
        return nil
    }

    private static func pageURL(_ value: CFTypeRef?) -> URL? {
        let text = (value as? URL)?.absoluteString ?? value as? String
        return text.flatMap(ReminderTimer.webURL)
    }
}
