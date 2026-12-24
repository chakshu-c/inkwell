import AppKit
import SwiftUI

/// The part of a page you write on yourself, in the diary's hand and on its lines.
struct NoteEditor: NSViewRepresentable {
    let day: Date
    let style: DiaryStyle
    let text: String
    let write: (String) -> Void

    func makeNSView(context: Context) -> NoteScroller {
        let scroller = NoteScroller()
        scroller.note.delegate = context.coordinator
        return scroller
    }

    func updateNSView(_ scroller: NoteScroller, context: Context) {
        context.coordinator.write = write
        scroller.note.dress(style)
        // While you type, what's on the page is newer than anything that could come from here.
        if scroller.note.string != text, scroller.window?.firstResponder !== scroller.note { scroller.note.string = text }
        scroller.note.dressText()
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var write: (String) -> Void = { _ in }

        func textDidChange(_ notification: Notification) {
            guard let note = notification.object as? NoteView else { return }
            write(note.string)
        }
    }
}

/// Scrolls only once a note is longer than its page, and hides that it can.
final class NoteScroller: NSScrollView {
    let note = NoteView(usingTextLayoutManager: false)

    init() {
        super.init(frame: .zero)
        drawsBackground = false
        borderType = .noBorder
        hasVerticalScroller = false
        verticalScrollElasticity = .none
        automaticallyAdjustsContentInsets = false
        note.isVerticallyResizable = true
        note.isHorizontallyResizable = false
        note.autoresizingMask = [.width]
        note.textContainer?.widthTracksTextView = true
        note.textContainer?.lineFragmentPadding = 0
        note.textContainerInset = .zero
        documentView = note
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("Not used") }

    override func layout() {
        super.layout()
        // Clicking anywhere in the empty part starts a note.
        note.minSize = NSSize(width: 0, height: contentSize.height)
        if note.frame.width != contentSize.width || note.frame.height < contentSize.height {
            note.setFrameSize(NSSize(width: contentSize.width, height: max(note.frame.height, contentSize.height)))
        }
    }

    /// Swipes across the page turn it, so pass them on.
    override func scrollWheel(with event: NSEvent) {
        if note.frame.height > contentSize.height + 1 { super.scrollWheel(with: event) } else { nextResponder?.scrollWheel(with: event) }
    }
}

final class NoteView: NSTextView {
    private var style: DiaryStyle?
    private var attributes: [NSAttributedString.Key: Any] = [:]

    func dress(_ style: DiaryStyle) {
        guard style != self.style else { return }
        let old = self.style
        self.style = style
        guard old?.hand != style.hand || old?.rule != style.rule || old?.theme != style.theme else { return }
        drawsBackground = false
        isRichText = false
        allowsUndo = true
        isAutomaticQuoteSubstitutionEnabled = true
        isAutomaticDashSubstitutionEnabled = false
        setAccessibilityLabel("Your notes")

        let font = style.handFont
        let paragraph = NSMutableParagraphStyle()
        paragraph.minimumLineHeight = style.rule
        paragraph.maximumLineHeight = style.rule
        // A line this tall has its writing at the bottom. Lift it to where the entries' is.
        let lift = style.rule * (1 - RuledText.baseline) + font.descender
        attributes = [.font: font, .foregroundColor: style.theme.onPlate.nsColor, .paragraphStyle: paragraph, .baselineOffset: lift]
        insertionPointColor = style.theme.onPlate.nsColor
        selectedTextAttributes = [.backgroundColor: style.theme.barMuted.nsColor]
        typingAttributes = attributes
        needsDisplay = true
    }

    /// Setting the text drops its look, so put that back on.
    func dressText() {
        guard let storage = textStorage else { return }
        let all = NSRange(location: 0, length: storage.length)
        typingAttributes = attributes
        guard storage.length > 0 else { return }
        let current = storage.attributes(at: 0, effectiveRange: nil)
        if current[.font] as? NSFont != attributes[.font] as? NSFont || current[.foregroundColor] as? NSColor != attributes[.foregroundColor] as? NSColor || current[.paragraphStyle] as? NSParagraphStyle != attributes[.paragraphStyle] as? NSParagraphStyle {
            storage.setAttributes(attributes, range: all)
        }
    }

    override func becomeFirstResponder() -> Bool {
        needsDisplay = true
        return super.becomeFirstResponder()
    }

    override func resignFirstResponder() -> Bool {
        needsDisplay = true
        return super.resignFirstResponder()
    }

    /// An empty page invites you to write on it.
    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard string.isEmpty, window?.firstResponder !== self, let style, var hint = Optional(attributes) else { return }
        hint[.foregroundColor] = style.theme.quiet.nsColor.withAlphaComponent(0.55)
        NSAttributedString(string: "Write anything here", attributes: hint).draw(in: bounds)
    }

    /// Esc puts the pen down.
    override func cancelOperation(_ sender: Any?) { window?.makeFirstResponder(nil) }
}
