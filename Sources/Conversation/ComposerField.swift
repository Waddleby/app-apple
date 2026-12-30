import SwiftUI

#if os(macOS)
typealias PlatformFont = NSFont
typealias PlatformColor = NSColor
typealias PlatformTextView = NSTextView
typealias PlatformViewRepresentable = NSViewRepresentable
#else
typealias PlatformFont = UIFont
typealias PlatformColor = UIColor
typealias PlatformTextView = UITextView
typealias PlatformViewRepresentable = UIViewRepresentable
#endif

/// Puts something at the cursor of the composer, also from a button next to it.
@Observable final class ComposerCursor {
    @ObservationIgnored fileprivate weak var view: ComposerTextView?

    func insert(_ pieces: [CopiedPiece], first: Int) { view?.insert(pieces, first: first) }
}

/// The message field. SwiftUI's own can't show a chip in the text or take a pasted image.
/// The text stays plain. A marker is only drawn as a chip, so undo, drafts and VoiceOver know nothing else.
struct ComposerField: PlatformViewRepresentable {
    let label: String
    @Binding var text: String
    @Binding var focused: Bool
    /// The preview of each image, also of those still being prepared.
    let images: [Data?]
    let cursor: ComposerCursor
    var acceptsImages: Bool
    /// Returns the number of the first image, or nothing if they can't be added.
    let attach: ([AttachmentSource]) -> Int?
    let submit: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    private func makeText() -> ComposerTextView {
        let storage = NSTextStorage(), layout = ChipLayoutManager(), container = NSTextContainer(size: CGSize(width: 0, height: CGFloat.greatestFiniteMagnitude))
        container.lineFragmentPadding = 0
        container.widthTracksTextView = true
        layout.addTextContainer(container)
        storage.addLayoutManager(layout)
        return ComposerTextView(frame: .zero, textContainer: container)
    }

    #if os(macOS)
    func makeNSView(context: Context) -> NSScrollView {
        let view = makeText(), scroll = NSScrollView()
        view.isRichText = false
        view.importsGraphics = false
        view.allowsUndo = true
        view.drawsBackground = false
        view.isVerticallyResizable = true
        view.autoresizingMask = .width
        view.textContainerInset = .zero
        view.delegate = context.coordinator
        scroll.documentView = view
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.scrollerStyle = .overlay
        context.coordinator.start(view)
        return scroll
    }
    func updateNSView(_ scroll: NSScrollView, context: Context) {
        if let view = scroll.documentView as? ComposerTextView { context.coordinator.update(view, to: self) }
    }
    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSScrollView, context: Context) -> CGSize? {
        (nsView.documentView as? ComposerTextView)?.size(for: proposal)
    }
    #else
    func makeUIView(context: Context) -> ComposerTextView {
        let view = makeText()
        view.backgroundColor = .clear
        view.textContainerInset = .zero
        view.adjustsFontForContentSizeCategory = false
        view.showsHorizontalScrollIndicator = false
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        view.delegate = context.coordinator
        context.coordinator.start(view)
        return view
    }
    func updateUIView(_ view: ComposerTextView, context: Context) {
        _ = context.environment.dynamicTypeSize
        context.coordinator.update(view, to: self)
    }
    func sizeThatFits(_ proposal: ProposedViewSize, uiView: ComposerTextView, context: Context) -> CGSize? {
        uiView.size(for: proposal)
    }
    #endif

    @MainActor final class Coordinator: NSObject {
        var field: ComposerField
        private var wanted = false
        #if os(macOS)
        fileprivate let undo = UndoManager()
        #else
        fileprivate var last = NSRange()
        #endif
        init(_ field: ComposerField) { self.field = field }

        func start(_ view: ComposerTextView) {
            view.coordinator = self
            field.cursor.view = view
            view.plain = field.text
            view.selection = NSRange(location: (field.text as NSString).length, length: 0)
            update(view, to: field)
        }

        func update(_ view: ComposerTextView, to field: ComposerField) {
            self.field = field
            field.cursor.view = view
            view.name = field.label
            if view.plain != field.text {
                let end = view.selection.location == (view.plain as NSString).length
                let length = (field.text as NSString).length
                let place = end ? length : min(view.selection.location, length)
                view.plain = field.text
                view.selection = NSRange(location: place, length: 0)
                view.undoManager?.removeAllActions()
            }
            view.show(field.images)
            if wanted != field.focused {
                wanted = field.focused
                view.focus(wanted)
            }
        }

        fileprivate func changed(_ view: ComposerTextView) {
            if field.text != view.plain { field.text = view.plain }
            view.restyle()
            view.invalidateIntrinsicContentSize()
        }
        fileprivate func focus(_ on: Bool) {
            wanted = on
            if field.focused != on { field.focused = on }
        }

        /// A chip is one piece. An edit of a part of it covers all of it.
        fileprivate func whole(_ range: NSRange, in view: ComposerTextView) -> NSRange {
            view.markers.reduce(range) { range, marker in
                let part = NSIntersectionRange(range, marker.range).length > 0
                    || range.length == 0 && range.location > marker.range.location && range.location < NSMaxRange(marker.range)
                return part ? NSUnionRange(range, marker.range) : range
            }
        }
        /// The cursor passes over a chip and never stops in it.
        fileprivate func snapped(_ new: NSRange, from old: NSRange, in view: ComposerTextView) -> NSRange {
            func edge(_ place: Int, _ previous: Int) -> Int {
                guard let chip = view.markers.first(where: { place > $0.range.location && place < NSMaxRange($0.range) })?.range else { return place }
                if previous <= chip.location { return NSMaxRange(chip) }
                if previous >= NSMaxRange(chip) { return chip.location }
                return place - chip.location < NSMaxRange(chip) - place ? chip.location : NSMaxRange(chip)
            }
            if new.length == 0 { return NSRange(location: edge(new.location, old.location), length: 0) }
            let start = edge(new.location, old.location), end = edge(NSMaxRange(new), NSMaxRange(old))
            return NSRange(location: min(start, end), length: abs(end - start))
        }
    }
}

final class ComposerTextView: PlatformTextView {
    fileprivate weak var coordinator: ComposerField.Coordinator?
    private var images: [Data?] = []
    private var chips: ChipLayoutManager? { layoutManager as? ChipLayoutManager }
    fileprivate var markers: [(range: NSRange, number: Int)] { ImageMarker.ranges(in: plain, count: images.count) }

    #if os(macOS)
    private var store: NSTextStorage? { textStorage }
    fileprivate var plain: String { get { string } set { string = newValue } }
    fileprivate var selection: NSRange { get { selectedRange() } set { setSelectedRange(newValue) } }
    fileprivate var composing: Bool { hasMarkedText() }
    fileprivate var name = "" { didSet { setAccessibilityLabel(name) } }
    private var bodyFont: NSFont { .preferredFont(forTextStyle: .body) }
    private var ink: NSColor { .labelColor }
    #else
    private var store: NSTextStorage? { textStorage }
    fileprivate var plain: String { get { text } set { text = newValue } }
    fileprivate var selection: NSRange { get { selectedRange } set { selectedRange = newValue } }
    fileprivate var composing: Bool { markedTextRange != nil }
    fileprivate var name = "" { didSet { accessibilityLabel = name } }
    private var bodyFont: UIFont { .preferredFont(forTextStyle: .body) }
    private var ink: UIColor { .label }
    #endif

    fileprivate func show(_ new: [Data?]) {
        let changed = images != new
        if changed {
            let known = Dictionary(zip(images, chips?.faces ?? []).compactMap { data, face in data.map { ($0, face) } }, uniquingKeysWith: { a, _ in a })
            images = new
            chips?.faces = new.map { data in data.flatMap { known[$0] ?? chipFace($0).map(chipSquare) } }
        }
        if changed || styled != plain || styledFont != bodyFont { restyle() }
    }

    private var styled: String?
    private var styledFont: PlatformFont?
    fileprivate func restyle() {
        // An unfinished word of an input method keeps its own marking.
        guard let store, !composing else { return }
        let font = bodyFont, all = NSRange(location: 0, length: store.length)
        let base: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: ink]
        store.beginEditing()
        store.setAttributes(base, range: all)
        for (range, number) in markers {
            let opening = NSRange(location: range.location, length: 1), closing = NSRange(location: NSMaxRange(range) - 1, length: 1)
            store.addAttributes([.imageChip: number, .font: PlatformFont.systemFont(ofSize: font.pointSize * 0.88, weight: .semibold)], range: range)
            store.addAttributes([.foregroundColor: PlatformColor.clear, .kern: font.pointSize * 1.05], range: opening)
            store.addAttributes([.foregroundColor: PlatformColor.clear], range: closing)
        }
        store.endEditing()
        typingAttributes = base
        styled = plain
        styledFont = font
    }

    fileprivate func size(for proposal: ProposedViewSize) -> CGSize? {
        #if os(macOS)
        guard let layoutManager, let textContainer else { return nil }
        #endif
        guard let width = proposal.width, width > 0, width.isFinite else { return nil }
        if textContainer.size.width != width { textContainer.size = CGSize(width: width, height: .greatestFiniteMagnitude) }
        layoutManager.ensureLayout(for: textContainer)
        #if os(macOS)
        let line = layoutManager.defaultLineHeight(for: bodyFont)
        #else
        let line = bodyFont.lineHeight
        #endif
        let used = max(line, layoutManager.usedRect(for: textContainer).height)
        return CGSize(width: width, height: ceil(min(used, line * 5)))
    }

    fileprivate func insert(_ pieces: [CopiedPiece], first: Int) {
        let source = plain as NSString, range = selection
        func character(_ at: Int) -> Character? { at >= 0 && at < source.length ? source.substring(with: source.rangeOfComposedCharacterSequence(at: at)).first : nil }
        type(ImageMarker.joined(pieces, first: first, before: character(range.location - 1), after: character(NSMaxRange(range))))
    }

    /// Attaches the images and puts everything at the cursor. False if a plain paste should run.
    private func take(_ pieces: [CopiedPiece]) -> Bool {
        guard !pieces.isEmpty, let field = coordinator?.field, field.acceptsImages else { return false }
        let images = pieces.compactMap { if case .image(let source) = $0 { source } else { nil } }
        if let first = field.attach(images) {
            insert(pieces, first: first)
        } else {
            type(pieces.compactMap { if case .text(let text) = $0 { text } else { nil } }.joined())
        }
        return true
    }

    #if os(macOS)
    private func type(_ text: String) {
        guard !text.isEmpty else { return }
        breakUndoCoalescing()
        insertText(text, replacementRange: selection)
        breakUndoCoalescing()
    }
    // An input method's unfinished word belongs to the draft too. It hides the placeholder.
    override func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
        super.setMarkedText(string, selectedRange: selectedRange, replacementRange: replacementRange)
        coordinator?.changed(self)
    }
    fileprivate func focus(_ on: Bool) {
        // SwiftUI may still be building the window.
        DispatchQueue.main.async { [weak self] in
            guard let self, let window, coordinator?.field.focused == on else { return }
            if on, window.firstResponder !== self { window.makeFirstResponder(self) }
            if !on, window.firstResponder === self { window.makeFirstResponder(nil) }
        }
    }
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if coordinator?.field.focused == true { focus(true) }
    }
    override func becomeFirstResponder() -> Bool {
        let done = super.becomeFirstResponder()
        if done { DispatchQueue.main.async { [weak self] in self?.coordinator?.focus(true) } }
        return done
    }
    override func resignFirstResponder() -> Bool {
        let done = super.resignFirstResponder()
        if done { DispatchQueue.main.async { [weak self] in self?.coordinator?.focus(false) } }
        return done
    }
    override func validateUserInterfaceItem(_ item: any NSValidatedUserInterfaceItem) -> Bool {
        if item.action == #selector(paste(_:)), coordinator?.field.acceptsImages == true, !NSPasteboard.general.piecesWithImages.isEmpty { return true }
        return super.validateUserInterfaceItem(item)
    }
    override func paste(_ sender: Any?) {
        if !take(NSPasteboard.general.piecesWithImages) { pasteAsPlainText(sender) }
    }
    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        let pieces = sender.draggingPasteboard.piecesWithImages
        guard !pieces.isEmpty, sender.draggingSource as? NSTextView !== self else { return super.performDragOperation(sender) }
        selection = NSRange(location: characterIndexForInsertion(at: convert(sender.draggingLocation, from: nil)), length: 0)
        return take(pieces)
    }
    #else
    private func type(_ text: String) {
        guard !text.isEmpty else { return }
        insertText(text)
    }
    fileprivate func focus(_ on: Bool) {
        DispatchQueue.main.async { [weak self] in
            guard let self, window != nil, coordinator?.field.focused == on else { return }
            if on, !isFirstResponder { becomeFirstResponder() }
            if !on, isFirstResponder { resignFirstResponder() }
        }
    }
    override func didMoveToWindow() {
        super.didMoveToWindow()
        if coordinator?.field.focused == true { focus(true) }
    }
    override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
        if action == #selector(paste(_:)), coordinator?.field.acceptsImages == true, UIPasteboard.general.mayHaveImages { return true }
        return super.canPerformAction(action, withSender: sender)
    }
    override func paste(_ sender: Any?) {
        if !take(UIPasteboard.general.piecesWithImages) { super.paste(sender) }
    }
    #endif
}

#if os(macOS)
extension ComposerField.Coordinator: NSTextViewDelegate {
    func undoManager(for view: NSTextView) -> UndoManager? { undo }
    func textDidChange(_ note: Notification) { (note.object as? ComposerTextView).map(changed) }
    func textView(_ view: NSTextView, shouldChangeTextIn range: NSRange, replacementString: String?) -> Bool {
        guard let view = view as? ComposerTextView, let replacementString, !view.composing, undo.isUndoing == false, undo.isRedoing == false else { return true }
        let all = whole(range, in: view)
        guard all != range else { return true }
        view.insertText(replacementString, replacementRange: all)
        return false
    }
    func textView(_ view: NSTextView, willChangeSelectionFromCharacterRange old: NSRange, toCharacterRange new: NSRange) -> NSRange {
        (view as? ComposerTextView).map { snapped(new, from: old, in: $0) } ?? new
    }
    func textView(_ view: NSTextView, doCommandBy command: Selector) -> Bool {
        guard command == #selector(NSResponder.insertNewline(_:)) else { return false }
        if NSApp.currentEvent?.modifierFlags.intersection([.shift, .option, .control, .command]).isEmpty ?? true { field.submit() }
        else { view.insertNewlineIgnoringFieldEditor(nil) }
        return true
    }
}
#else
extension ComposerField.Coordinator: UITextViewDelegate {
    func textViewDidChange(_ view: UITextView) { (view as? ComposerTextView).map(changed) }
    func textViewDidBeginEditing(_ view: UITextView) { focus(true) }
    func textViewDidEndEditing(_ view: UITextView) { focus(false) }
    func textView(_ view: UITextView, shouldChangeTextIn range: NSRange, replacementText: String) -> Bool {
        guard let view = view as? ComposerTextView, !view.composing, view.undoManager?.isUndoing != true, view.undoManager?.isRedoing != true else { return true }
        let all = whole(range, in: view)
        guard all != range, let start = view.position(from: view.beginningOfDocument, offset: all.location),
              let end = view.position(from: start, offset: all.length), let place = view.textRange(from: start, to: end) else { return true }
        view.replace(place, withText: replacementText)
        return false
    }
    func textViewDidChangeSelection(_ view: UITextView) {
        guard let view = view as? ComposerTextView, !view.composing else { return }
        let new = snapped(view.selection, from: last, in: view)
        last = new
        if new != view.selection { view.selection = new }
    }
}
#endif

nonisolated extension NSAttributedString.Key {
    static let imageChip = NSAttributedString.Key("waddleby.imageChip")
}

/// Draws a pill with a small picture behind each marker. Its brackets are clear and leave the room.
nonisolated private final class ChipLayoutManager: NSLayoutManager, NSLayoutManagerDelegate {
    var faces: [CGImage?] = [] { didSet { textStorage.map { invalidateDisplay(forCharacterRange: NSRange(location: 0, length: $0.length)) } } }
    override init() { super.init(); delegate = self }
    required init?(coder: NSCoder) { nil }

    func layoutManager(_ manager: NSLayoutManager, shouldBreakLineByWordBeforeCharacterAt index: Int) -> Bool {
        guard let textStorage, index > 0, index < textStorage.length else { return true }
        var range = NSRange()
        guard textStorage.attribute(.imageChip, at: index, effectiveRange: &range) != nil else { return true }
        return textStorage.attribute(.imageChip, at: index - 1, effectiveRange: nil) == nil
    }

    override func drawBackground(forGlyphRange glyphs: NSRange, at origin: CGPoint) {
        super.drawBackground(forGlyphRange: glyphs, at: origin)
        guard let textStorage else { return }
        for (range, number) in ImageMarker.ranges(in: textStorage.string, count: faces.count)
        where NSIntersectionRange(range, characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)).length > 0 {
            let own = glyphRange(forCharacterRange: range, actualCharacterRange: nil)
            guard let container = textContainer(forGlyphAt: own.location, effectiveRange: nil) else { continue }
            let area = boundingRect(forGlyphRange: own, in: container).offsetBy(dx: origin.x, dy: origin.y).insetBy(dx: 0.5, dy: 0.5)
            let side = area.height - 4
            let frame = CGRect(x: area.minX + 2, y: area.minY + 2, width: side, height: side)
            #if os(macOS)
            NSColor.labelColor.withAlphaComponent(0.1).setFill()
            NSBezierPath(roundedRect: area, xRadius: 6, yRadius: 6).fill()
            guard let context = NSGraphicsContext.current?.cgContext else { continue }
            context.saveGState()
            NSBezierPath(roundedRect: frame, xRadius: 4, yRadius: 4).addClip()
            #else
            UIColor.label.withAlphaComponent(0.1).setFill()
            UIBezierPath(roundedRect: area, cornerRadius: 6).fill()
            guard let context = UIGraphicsGetCurrentContext() else { continue }
            context.saveGState()
            UIBezierPath(roundedRect: frame, cornerRadius: 4).addClip()
            #endif
            if let face = faces[number - 1] {
                // Text is laid out from the top, a picture is drawn from the bottom.
                context.translateBy(x: frame.minX, y: frame.maxY)
                context.scaleBy(x: 1, y: -1)
                context.draw(face, in: CGRect(origin: .zero, size: frame.size))
            } else {
                context.setFillColor(CGColor(gray: 0.5, alpha: 0.35))
                context.fill(frame)
            }
            context.restoreGState()
        }
    }
}
