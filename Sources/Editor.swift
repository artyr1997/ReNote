import AppKit

// A note's text: plain words, a highlight kept in them as ==marked words== and a drawing as a line of its
// own, ⟦drawing {"w":…,"h":…,"s":[…]}⟧: how wide the place was when drawn (it grows and shrinks with the
// text, its lines with it), how tall, and its strokes (rounded to a tenth), so the note stays one text.

// ── drawings ──

struct Stroke {
    var rub: Bool
    var points: [CGPoint]
}

struct Drawing {
    var w: CGFloat
    var h: CGFloat
    var strokes: [Stroke]

    /// the pen's line and the rubber's, in the drawing's own pixels
    static let pen: CGFloat = 1.5
    static let rub: CGFloat = 14
    /// a new drawing's height, and how much it grows when drawn near its bottom
    static let height: CGFloat = 220
    static let grow: CGFloat = 120

    /// a drawing's line in a note's text, with the line's end after it
    static let pattern = try! NSRegularExpression(pattern: "⟦drawing (\\{.*?\\})⟧\\n?")

    func encode() -> String {
        func n(_ v: CGFloat) -> String {
            let r = (v * 10).rounded() / 10
            return r == r.rounded() ? String(Int(r)) : String(Double(r))
        }
        let strokes = strokes.map { s -> String in
            let points = s.points.map { "[\(n($0.x)),\(n($0.y))]" }.joined(separator: ",")
            return "{" + (s.rub ? "\"k\":\"rub\"," : "") + "\"p\":[\(points)]}"
        }
        return "{\"w\":\(Int(w.rounded())),\"h\":\(Int(h.rounded())),\"s\":[\(strokes.joined(separator: ","))]}"
    }

    static func decode(_ json: String) -> Drawing {
        guard let d = (try? JSONSerialization.jsonObject(with: Data(json.utf8))) as? [String: Any] else {
            return Drawing(w: 600, h: height, strokes: [])
        }
        var strokes: [Stroke] = ((d["s"] as? [[String: Any]]) ?? []).map { s in
            let points = ((s["p"] as? [[Double]]) ?? []).compactMap { $0.count >= 2 ? CGPoint(x: $0[0], y: $0[1]) : nil }
            return Stroke(rub: (s["k"] as? String) == "rub", points: points)
        }
        if let w = d["w"] as? Double, let h = d["h"] as? Double, w > 0, h > 0 {
            return Drawing(w: w, h: h, strokes: strokes)
        }
        // drawn before on a page of its own (from its middle): moved to start at its top left
        let all = strokes.flatMap(\.points)
        guard let minX = all.map(\.x).min(), let minY = all.map(\.y).min(),
              let maxX = all.map(\.x).max(), let maxY = all.map(\.y).max() else { return Drawing(w: 600, h: height, strokes: []) }
        let pad: CGFloat = 16
        for i in strokes.indices { strokes[i].points = strokes[i].points.map { CGPoint(x: $0.x - minX + pad, y: $0.y - minY + pad) } }
        return Drawing(w: max(900, maxX - minX + 2 * pad), h: maxY - minY + 2 * pad, strokes: strokes)
    }

    /// a stroke: a curve through the middles of its points, round at its ends
    static func draw(_ s: Stroke, in c: CGContext) {
        guard let first = s.points.first else { return }
        c.setBlendMode(s.rub ? .clear : .normal)
        c.setStrokeColor(Ink.drawing.cgColor)
        c.setFillColor(Ink.drawing.cgColor)
        let width = s.rub ? rub : pen
        if s.points.count == 1 {
            c.fillEllipse(in: CGRect(x: first.x - width / 2, y: first.y - width / 2, width: width, height: width))
            return
        }
        c.setLineWidth(width)
        c.setLineCap(.round)
        c.setLineJoin(.round)
        c.beginPath()
        c.move(to: first)
        let pts = s.points
        for i in 1..<pts.count {
            let p = pts[i - 1], q = pts[i]
            if i == 1 { c.addLine(to: CGPoint(x: (p.x + q.x) / 2, y: (p.y + q.y) / 2)); continue }
            c.addQuadCurve(to: CGPoint(x: (p.x + q.x) / 2, y: (p.y + q.y) / 2), control: p)
        }
        c.addLine(to: pts[pts.count - 1])
        c.strokePath()
        c.setBlendMode(.normal)
    }
}

/// a note's words, without its drawings (for search)
func withoutDrawings(_ text: String) -> String {
    Drawing.pattern.stringByReplacingMatches(in: text, range: NSRange(location: 0, length: (text as NSString).length), withTemplate: "")
}

/// A drawing between the words (from when notes could be drawn in): a line of its own, as wide as the text,
/// only to look at now. No frame.
final class DrawingCell: NSTextAttachmentCell {
    var drawing: Drawing { didSet { picture = nil } }
    private var picture: (width: CGFloat, image: NSImage)?

    /// the room above and under it
    static let margin: CGFloat = 0.9 * 16

    init(_ drawing: Drawing) {
        self.drawing = drawing
        super.init(textCell: "")
    }

    required init(coder: NSCoder) { fatalError() }

    private func width(in container: NSTextContainer) -> CGFloat {
        max(40, container.size.width - 2 * container.lineFragmentPadding)
    }

    override func cellFrame(for textContainer: NSTextContainer, proposedLineFragment lineFrag: NSRect,
                            glyphPosition position: NSPoint, characterIndex charIndex: Int) -> NSRect {
        let w = width(in: textContainer)
        return NSRect(x: 0, y: -4, width: w, height: drawing.h * w / drawing.w + 2 * Self.margin)
    }

    override func cellSize() -> NSSize { NSSize(width: drawing.w, height: drawing.h + 2 * Self.margin) }

    private func image(width: CGFloat) -> NSImage {
        if let picture, picture.width == width { return picture.image }
        let scale = width / drawing.w
        let size = NSSize(width: width, height: drawing.h * scale)
        let strokes = drawing.strokes
        let image = NSImage(size: size, flipped: true) { _ in
            guard let c = NSGraphicsContext.current?.cgContext else { return false }
            c.scaleBy(x: scale, y: scale)
            for s in strokes { Drawing.draw(s, in: c) }
            return true
        }
        picture = (width, image)
        return image
    }

    override func draw(withFrame cellFrame: NSRect, in controlView: NSView?) {
        let content = cellFrame.insetBy(dx: 0, dy: Self.margin)
        image(width: content.width).draw(in: content, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
    }
}

// ── the text ──

final class NoteText: NSTextView {
    static let mark = NSAttributedString.Key("reMark")

    var size: CGFloat = 16 { didSet { restyle() } }
    var lineHeight: CGFloat = 1.8 { didSet { restyle() } }
    var placeholder = "" { didSet { needsDisplay = true } }
    var onChange: (() -> Void)?
    var disabled = false {
        didSet {
            isEditable = !disabled
            isSelectable = !disabled
            enclosingScrollView?.alphaValue = disabled ? 0.3 : 1
        }
    }

    /// the text in its scroll, its lines fading at the edges
    static func make() -> (FadeScroll, NoteText) {
        let storage = NSTextStorage()
        let layout = NSLayoutManager()
        storage.addLayoutManager(layout)
        let container = NSTextContainer(size: NSSize(width: 100, height: CGFloat.greatestFiniteMagnitude))
        container.widthTracksTextView = true
        layout.addTextContainer(container)
        let text = NoteText(frame: NSRect(x: 0, y: 0, width: 100, height: 100), textContainer: container)
        text.isVerticallyResizable = true
        text.isHorizontallyResizable = false
        text.autoresizingMask = [.width]
        text.minSize = .zero
        text.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        text.setUp()
        let scroll = FadeScroll()
        scroll.documentView = text
        return (scroll, text)
    }

    private func setUp() {
        drawsBackground = false
        isRichText = true
        importsGraphics = false
        allowsUndo = true
        usesFontPanel = false
        isAutomaticQuoteSubstitutionEnabled = false
        isAutomaticDashSubstitutionEnabled = false
        isAutomaticTextReplacementEnabled = false
        isAutomaticSpellingCorrectionEnabled = false
        isContinuousSpellCheckingEnabled = false
        isGrammarCheckingEnabled = false
        isAutomaticLinkDetectionEnabled = false
        smartInsertDeleteEnabled = false
        insertionPointColor = Ink.text
        // room for a highlight's line at the edge
        textContainer?.lineFragmentPadding = 8
        textContainerInset = .zero
        selectedTextAttributes = [.backgroundColor: NSColor(white: 1, alpha: 0.22)]
        restyle()
    }

    var attrs: [NSAttributedString.Key: Any] {
        let p = NSMutableParagraphStyle()
        p.minimumLineHeight = size * lineHeight
        return [.font: Fonts.words(size), .foregroundColor: Ink.text, .paragraphStyle: p]
    }

    static let marked: [NSAttributedString.Key: Any] = [
        mark: true, .underlineStyle: NSUnderlineStyle.single.rawValue, .underlineColor: Ink.text,
    ]

    private func restyle() {
        typingAttributes = attrs
        guard let s = textStorage, s.length > 0 else { return }
        s.beginEditing()
        for (k, v) in attrs { s.addAttribute(k, value: v, range: NSRange(location: 0, length: s.length)) }
        s.endEditing()
    }

    // ── to and from the note's text ──

    /// the text as the note keeps it
    var value: String { Self.serialize(textStorage ?? NSAttributedString()) }

    /// another note's text: its history starts fresh
    func load(_ text: String) {
        textStorage?.setAttributedString(render(text))
        typingAttributes = attrs
        undoManager?.removeAllActions(withTarget: self)
        undoManager?.removeAllActions()
        setSelectedRange(NSRange(location: 0, length: 0))
        needsDisplay = true
    }

    /// the words as they are written, the drawings as drawings
    func render(_ text: String) -> NSMutableAttributedString {
        let out = NSMutableAttributedString()
        let ns = text as NSString
        var last = 0
        for m in Drawing.pattern.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            out.append(words(ns.substring(with: NSRange(location: last, length: m.range.location - last))))
            out.append(drawing(Drawing.decode(ns.substring(with: m.range(at: 1)))))
            last = m.range.location + m.range.length
        }
        out.append(words(ns.substring(from: last)))
        return out
    }

    private static let markPattern = try! NSRegularExpression(pattern: "==([\\s\\S]+?)==")

    private func words(_ text: String) -> NSAttributedString {
        let out = NSMutableAttributedString()
        let ns = text as NSString
        var last = 0
        for m in Self.markPattern.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            out.append(NSAttributedString(string: ns.substring(with: NSRange(location: last, length: m.range.location - last)), attributes: attrs))
            out.append(NSAttributedString(string: ns.substring(with: m.range(at: 1)), attributes: attrs.merging(Self.marked) { $1 }))
            last = m.range.location + m.range.length
        }
        out.append(NSAttributedString(string: ns.substring(from: last), attributes: attrs))
        return out
    }

    private func drawing(_ d: Drawing) -> NSAttributedString {
        let cell = DrawingCell(d)
        let attachment = NSTextAttachment()
        attachment.attachmentCell = cell
        let s = NSMutableAttributedString(attachment: attachment)
        s.addAttributes(attrs, range: NSRange(location: 0, length: s.length))
        return s
    }

    static func serialize(_ s: NSAttributedString, range: NSRange? = nil, withMarks: Bool = true) -> String {
        var out = ""
        var marked: String?
        func close() {
            if let m = marked, !m.isEmpty { out += withMarks ? "==" + m + "==" : m }
            marked = nil
        }
        let ns = s.string as NSString
        s.enumerateAttributes(in: range ?? NSRange(location: 0, length: s.length)) { a, r, _ in
            if let cell = (a[.attachment] as? NSTextAttachment)?.attachmentCell as? DrawingCell {
                close()
                guard withMarks else { return }
                for _ in 0..<r.length {
                    if !out.isEmpty && !out.hasSuffix("\n") { out += "\n" }
                    out += "⟦drawing \(cell.drawing.encode())⟧\n"
                }
                return
            }
            let piece = ns.substring(with: r).replacingOccurrences(of: "\u{FFFC}", with: "")
            if a[mark] != nil {
                marked = (marked ?? "") + piece
            } else {
                close()
                out += piece
            }
        }
        close()
        return out
    }

    // ── changes ──

    override func didChangeText() {
        super.didChangeText()
        onChange?()
    }

    /// ⌘B: the words chosen highlighted, or, the caret (or the words) in a highlight, that highlight gone
    func toggleMark() {
        guard isEditable, let s = textStorage else { return }
        let r = selectedRange()
        var run = NSRange()
        let probe = r.location < s.length ? r.location : r.location - 1
        let inMark = probe >= 0 && probe < s.length && s.attribute(Self.mark, at: probe, longestEffectiveRange: &run,
                                                                   in: NSRange(location: 0, length: s.length)) != nil
        if inMark && (r.length == 0 || NSIntersectionRange(run, r) == r) {
            guard shouldChangeText(in: run, replacementString: nil) else { return }
            s.beginEditing()
            for k in Self.marked.keys { s.removeAttribute(k, range: run) }
            s.endEditing()
            typingAttributes = attrs
        } else if r.length > 0 {
            guard shouldChangeText(in: r, replacementString: nil) else { return }
            s.beginEditing()
            s.addAttributes(Self.marked, range: r)
            s.endEditing()
        } else {
            return
        }
        didChangeText()
    }

    override func keyDown(with event: NSEvent) {
        let mods = event.modifierFlags.intersection([.command, .control, .option, .shift])
        if mods == .command && event.keyCode == 11 { return toggleMark() } // ⌘B
        if mods == .control && event.keyCode == 16 { undoManager?.redo(); return } // ⌃Y
        super.keyDown(with: event)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let mods = event.modifierFlags.intersection([.command, .control, .option, .shift])
        if window?.firstResponder === self && mods == .command && event.keyCode == 11 {
            keyDown(with: event)
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    // ── copied and pasted as the note's text: highlights and drawings go with it ──

    override func copy(_ sender: Any?) {
        guard let s = textStorage, selectedRange().length > 0 else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(Self.serialize(s, range: selectedRange()), forType: .string)
    }

    override func cut(_ sender: Any?) {
        guard isEditable, selectedRange().length > 0 else { return }
        copy(sender)
        insertText("", replacementRange: selectedRange())
    }

    override func paste(_ sender: Any?) {
        guard isEditable, let s = textStorage, let text = NSPasteboard.general.string(forType: .string) else { return }
        let piece = render(text)
        let r = selectedRange()
        guard shouldChangeText(in: r, replacementString: piece.string) else { return }
        s.replaceCharacters(in: r, with: piece)
        didChangeText()
        setSelectedRange(NSRange(location: r.location + piece.length, length: 0))
        scrollRangeToVisible(selectedRange())
    }

    override func pasteAsPlainText(_ sender: Any?) { paste(sender) }
    override func pasteAsRichText(_ sender: Any?) { paste(sender) }
    override var readablePasteboardTypes: [NSPasteboard.PasteboardType] { [.string] }

    // ── the placeholder, gone while it is typed in ──

    override func becomeFirstResponder() -> Bool {
        let ok = super.becomeFirstResponder()
        needsDisplay = true
        return ok
    }

    override func resignFirstResponder() -> Bool {
        let ok = super.resignFirstResponder()
        needsDisplay = true
        return ok
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        if (textStorage?.length ?? 0) == 0, !placeholder.isEmpty, window?.firstResponder !== self {
            let pad = textContainer?.lineFragmentPadding ?? 0
            let s = attributed(placeholder, Fonts.words(size), Ink.line.withAlphaComponent(0.5 * 0.25))
            s.draw(at: NSPoint(x: textContainerOrigin.x + pad, y: textContainerOrigin.y + (size * lineHeight - s.size().height)))
        }
    }

    /// the caret at the end, ready to write
    func focusAtEnd() {
        window?.makeFirstResponder(self)
        let end = textStorage?.length ?? 0
        setSelectedRange(NSRange(location: end, length: 0))
        scrollRangeToVisible(selectedRange())
    }

    /// whether it is being typed in now
    var editing: Bool { window?.firstResponder === self }
}
