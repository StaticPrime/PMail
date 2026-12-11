import AppKit
import SwiftUI

/// An event's description, to read, select and follow links from; a long one scrolls. An AppKit text view rather than
/// SwiftUI's text, which can't say when the mouse is over one of its links.
struct EventNotesText: View {
    let text: NSAttributedString
    @State private var isOverLink = false

    var body: some View {
        NotesTextView(text: text, isOverLink: $isOverLink)
            .linkCursor(isOverLink, overText: true)
    }
}

private struct NotesTextView: NSViewRepresentable {
    static let maxHeight: CGFloat = 180
    let text: NSAttributedString
    @Binding var isOverLink: Bool

    func makeNSView(context: Context) -> NSScrollView {
        let textView = LinkTextView(usingTextLayoutManager: false)
        textView.isEditable = false
        textView.isSelectable = true
        textView.drawsBackground = false
        textView.textContainerInset = .zero
        textView.textContainer?.lineFragmentPadding = 0
        textView.textContainer?.widthTracksTextView = true
        textView.isVerticallyResizable = true
        textView.autoresizingMask = [.width]
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        textView.linkTextAttributes = [.foregroundColor: NSColor(Theme.accent), .cursor: NSCursor.pointingHand]
        textView.textStorage?.setAttributedString(text)
        let scrollView = NSScrollView()
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.scrollerStyle = .overlay
        scrollView.documentView = textView
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        guard let textView = scrollView.documentView as? LinkTextView else { return }
        textView.onLinkHover = { over in
            if isOverLink != over { isOverLink = over }
        }
        if textView.textStorage?.isEqual(to: text) == false { textView.textStorage?.setAttributedString(text) }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSScrollView, context: Context) -> CGSize? {
        let width = proposal.width.flatMap { $0.isFinite && $0 > 0 ? $0 : nil } ?? 340
        let storage = NSTextStorage(attributedString: text)
        let layout = NSLayoutManager()
        let container = NSTextContainer(size: NSSize(width: width, height: .greatestFiniteMagnitude))
        container.lineFragmentPadding = 0
        layout.addTextContainer(container)
        storage.addLayoutManager(layout)
        layout.ensureLayout(for: container)
        return CGSize(width: width, height: min(Self.maxHeight, ceil(layout.usedRect(for: container).height)))
    }
}

/// A text view that says when the mouse is over one of its links.
final class LinkTextView: NSTextView {
    var onLinkHover: ((Bool) -> Void)?
    private var hoverArea: NSTrackingArea?

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hoverArea { removeTrackingArea(hoverArea) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        hoverArea = area
    }

    override func mouseMoved(with event: NSEvent) {
        super.mouseMoved(with: event)
        onLinkHover?(isLink(at: convert(event.locationInWindow, from: nil)))
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        onLinkHover?(false)
    }

    /// Whether a link's text is at a point of the view.
    func isLink(at point: NSPoint) -> Bool {
        guard let layoutManager, let textContainer, let textStorage, textStorage.length > 0 else { return false }
        let inText = NSPoint(x: point.x - textContainerOrigin.x, y: point.y - textContainerOrigin.y)
        let glyph = layoutManager.glyphIndex(for: inText, in: textContainer)
        // The nearest character, which counts only when the point is on it.
        guard layoutManager.boundingRect(forGlyphRange: NSRange(location: glyph, length: 1), in: textContainer).contains(inText) else { return false }
        return textStorage.attribute(.link, at: layoutManager.characterIndexForGlyph(at: glyph), effectiveRange: nil) != nil
    }
}
