import AppKit

// The two widgets beside a note (a space's page, a note's own page), on the side buttons' columns as ReSurf's
// tabs and ReTerm's dashes: on the left the favourite notes (⌘K makes the one written in a favourite, or not),
// a dash each, the one open long; on the right the note's parts (its paragraphs, or its lines when it has no
// paragraphs), a dash each, the one in sight long, a click glides the note there.

/// the favourite notes, kept between launches, the same in every window
enum Favourites {
    static let changed = Notification.Name("ReNote.favourites")
    private static let key = "favouriteNotes"

    static var ids: [Int64] {
        get { (UserDefaults.standard.array(forKey: key) as? [NSNumber])?.map(\.int64Value) ?? [] }
        set {
            UserDefaults.standard.set(newValue.map { NSNumber(value: $0) }, forKey: key)
            NotificationCenter.default.post(name: changed, object: nil)
        }
    }

    static func contains(_ id: Int64) -> Bool { ids.contains(id) }

    static func toggle(_ id: Int64) {
        var all = ids
        if let i = all.firstIndex(of: id) { all.remove(at: i) } else { all.append(id) }
        ids = all
    }

    /// those still there, with their titles
    static func notes() -> [Note] { ids.compactMap { Store.shared.note($0) } }

    /// a favourite traded with the one shown above (-1) or below (1) it
    static func move(_ id: Int64, _ d: Int) {
        var all = ids
        let shown = notes().map(\.id)
        guard let at = shown.firstIndex(of: id), shown.indices.contains(at + d),
              let a = all.firstIndex(of: id), let b = all.firstIndex(of: shown[at + d]) else { return }
        all.swapAt(a, b)
        ids = all
    }
}

/// A column of dashes, the one marked long and strong, each easing to its length; a click picks one. Many:
/// at most half the column is shown, the dashes beyond it fading out at its ends as a text's lines do, the
/// shown part gliding to keep the one marked in its middle (the wheel moves it too).
class DashColumn: Flipped, HintShaped {
    /// the dashes' words, for the pointer
    var words: [String] = [] { didSet { relaid() } }
    var marked: Int? { didSet { if marked != oldValue { follow = true; ease() } } }
    var pick: ((Int) -> Void)?
    private var hover: Int? { didSet { if hover != oldValue { ease() } } }
    private var widths: [CGFloat] = []
    private var easing: Timer?
    private static let step: CGFloat = 16
    private static let fade: CGFloat = 28
    /// how far down the dashes the shown part is, and whether it keeps to the one marked
    private var offset: CGFloat = 0
    private var follow = true

    private var count: Int { words.count }
    private var full: CGFloat { CGFloat(count) * Self.step }
    /// the part shown: all of them, or half the column
    private var shownPart: NSRect {
        let h = min(full, bounds.height * 0.5)
        return NSRect(x: 0, y: (bounds.height - h) / 2, width: bounds.width, height: h)
    }
    private var most: CGFloat { max(0, full - shownPart.height) }
    private var goal: CGFloat {
        guard follow, let m = marked else { return min(max(0, offset), most) }
        return min(max(0, CGFloat(m) * Self.step + Self.step / 2 - shownPart.height / 2), most)
    }
    private func rect(_ i: Int) -> NSRect {
        NSRect(x: bounds.midX - 22, y: shownPart.minY + CGFloat(i) * Self.step - offset, width: 44, height: Self.step)
    }
    private func target(_ i: Int) -> CGFloat { i == marked ? 20 : hover == i ? 14 : 10 }

    var hintRect: NSRect {
        guard count > 0 else { return .zero }
        return NSRect(x: bounds.midX - 14, y: shownPart.minY, width: 28, height: shownPart.height)
    }

    private var laidSize = NSSize.zero
    override func layout() {
        super.layout()
        // only when its own size changed (the window gliding lays it out at every step)
        guard bounds.size != laidSize else { return }
        laidSize = bounds.size
        offset = goal
        relaid()
    }

    private func relaid() {
        if widths.count != count { widths = (0..<count).map(target) }
        offset = min(offset, most)
        tips()
        ease()
    }

    private func tips() {
        removeAllToolTips()
        for i in 0..<count where shownPart.contains(NSPoint(x: bounds.midX, y: rect(i).midY)) {
            addToolTip(rect(i).intersection(shownPart), owner: words[i] as NSString, userData: nil)
        }
        window?.invalidateCursorRects(for: self)
        needsDisplay = true
    }

    /// the dashes ease to their lengths, the shown part to the one marked
    private func ease() {
        if widths.count != count { widths = (0..<count).map(target) }
        guard easing == nil else { return }
        let t = Timer(timeInterval: 1.0 / 120, repeats: true) { [weak self] timer in
            guard let self else { return timer.invalidate() }
            var done = true
            for i in self.widths.indices {
                let goal = self.target(i), d = goal - self.widths[i]
                if abs(d) < 0.3 { self.widths[i] = goal } else { self.widths[i] += d * 0.18; done = false }
            }
            let d = self.goal - self.offset
            if abs(d) < 0.3 { if self.offset != self.goal { self.offset = self.goal; self.tips() } } else { self.offset += d * 0.15; done = false }
            self.needsDisplay = true
            if done { timer.invalidate(); self.easing = nil; self.tips() }
        }
        RunLoop.main.add(t, forMode: .common)
        easing = t
    }

    override func draw(_ dirtyRect: NSRect) {
        let w0 = shownPart
        for i in 0..<count {
            let y = rect(i).midY
            guard y > w0.minY - 1, y < w0.maxY + 1 else { continue }
            // fading out towards the ends of the part shown, where there are more beyond
            var k: CGFloat = 1
            if offset > 0.5 { k = min(k, (y - w0.minY) / Self.fade) }
            if offset < most - 0.5 { k = min(k, (w0.maxY - y) / Self.fade) }
            k = max(0, min(1, k))
            let w = i < widths.count ? widths[i] : target(i)
            let alpha: CGFloat = (i == marked ? 0.5 : hover == i ? 0.4 : 0.25) * k
            NSColor(white: 1, alpha: alpha).setFill()
            NSBezierPath(roundedRect: NSRect(x: bounds.midX - w / 2, y: y - 1, width: w, height: 2), xRadius: 1, yRadius: 1).fill()
        }
    }

    private func index(_ e: NSEvent) -> Int? {
        let p = convert(e.locationInWindow, from: nil)
        guard shownPart.contains(p) else { return nil }
        return (0..<count).first { rect($0).contains(p) }
    }

    /// the wheel over it moves the part shown (till another is marked)
    override func scrollWheel(with event: NSEvent) {
        guard most > 0 else { return super.scrollWheel(with: event) }
        follow = false
        offset = min(max(0, offset - event.scrollingDeltaY), most)
        tips()
    }

    override func updateTrackingAreas() {
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }
    override func mouseMoved(with event: NSEvent) { hover = index(event) }
    override func mouseExited(with event: NSEvent) { hover = nil }
    override func resetCursorRects() {
        for i in 0..<count {
            let r = rect(i).intersection(shownPart)
            if !r.isEmpty { addCursorRect(r, cursor: .pointingHand) }
        }
    }
    override func mouseDown(with event: NSEvent) {}
    override func mouseUp(with event: NSEvent) { if let i = index(event) { pick?(i) } }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// A note's parts, as the right column has them: its paragraphs (lines with words after a blank one), or each
/// line when it has fewer than two; each part's range, from its first word to the end of its last line.
func noteParts(_ s: NSString) -> [NSRange] {
    var lines: [(range: NSRange, blank: Bool)] = []
    s.enumerateSubstrings(in: NSRange(location: 0, length: s.length), options: [.byParagraphs, .substringNotRequired]) { _, r, _, _ in
        lines.append((r, s.substring(with: r).trimmingCharacters(in: .whitespaces).isEmpty))
    }
    var paragraphs: [NSRange] = []
    var before = true
    for l in lines {
        if l.blank { before = true; continue }
        if before { paragraphs.append(l.range) } else if let last = paragraphs.popLast() { paragraphs.append(NSUnionRange(last, l.range)) }
        before = false
    }
    return paragraphs.count >= 2 ? paragraphs : lines.filter { !$0.blank }.map(\.range)
}

extension NoteText {
    /// ⌘⇧↑ / ⌘⇧↓: the part the cursor is in traded with the one above (-1) or below (1), what lies between
    /// them kept, the cursor going with it; one undo. False at the end, or with fewer than two parts.
    func movePart(_ d: Int) -> Bool {
        guard let storage = textStorage else { return false }
        let parts = noteParts(storage.string as NSString)
        let caret = selectedRange()
        guard parts.count >= 2, let i = parts.lastIndex(where: { $0.location <= caret.location }) ?? (parts.isEmpty ? nil : 0),
              parts.indices.contains(i + d) else { return false }
        let a = parts[min(i, i + d)], b = parts[max(i, i + d)]
        let whole = NSRange(location: a.location, length: NSMaxRange(b) - a.location)
        let between = NSRange(location: NSMaxRange(a), length: b.location - NSMaxRange(a))
        let out = NSMutableAttributedString(attributedString: storage.attributedSubstring(from: b))
        out.append(storage.attributedSubstring(from: between))
        out.append(storage.attributedSubstring(from: a))
        guard shouldChangeText(in: whole, replacementString: out.string) else { return false }
        storage.replaceCharacters(in: whole, with: out)
        didChangeText()
        // the cursor where its part went, as far into it as it was
        let mine = parts[i]
        let into = min(max(0, caret.location - mine.location), mine.length)
        let at = d < 0 ? whole.location : whole.location + b.length + between.length
        setSelectedRange(NSRange(location: at + into, length: min(caret.length, mine.length - into)))
        scrollRangeToVisible(selectedRange())
        return true
    }
}

/// The note's parts down the right column: a dash for each paragraph (or line, when it has no paragraphs),
/// the one in sight long; a click glides the note to it.
final class PartsColumn: DashColumn {
    weak var text: NoteText? {
        didSet {
            NotificationCenter.default.removeObserver(self)
            guard let text, let clip = text.enclosingScrollView?.contentView else { return }
            clip.postsBoundsChangedNotifications = true
            NotificationCenter.default.addObserver(self, selector: #selector(scrolled), name: NSView.boundsDidChangeNotification, object: clip)
            NotificationCenter.default.addObserver(self, selector: #selector(edited), name: NSTextStorage.didProcessEditingNotification, object: text.textStorage)
            refresh()
        }
    }
    /// where each part starts in the note (its y)
    private var tops: [CGFloat] = []
    /// the one clicked, and where that left the note: it stays marked till scrolled elsewhere
    private var picked: (index: Int, y: CGFloat)?
    private var glide: Timer?

    override init(frame: NSRect) {
        super.init(frame: frame)
        pick = { [weak self] i in self?.go(i) }
    }

    required init?(coder: NSCoder) { fatalError() }

    @objc private func edited() { refreshSoon() }

    /// read anew a moment after the last change (typing, the window resized), once
    private var soon: DispatchWorkItem?
    func refreshSoon() {
        soon?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.refresh() }
        soon = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: work)
    }

    /// the parts read anew
    func refresh() {
        guard let t = text, let storage = t.textStorage, let layout = t.layoutManager, let container = t.textContainer else {
            tops = []; words = []; return
        }
        let s = storage.string as NSString
        // its lines, each with where it starts
        var lines: [(start: Int, text: String)] = []
        s.enumerateSubstrings(in: NSRange(location: 0, length: s.length), options: [.byParagraphs, .substringNotRequired]) { _, r, _, _ in
            lines.append((r.location, s.substring(with: r)))
        }
        let blank = { (l: String) in l.trimmingCharacters(in: .whitespaces).isEmpty }
        // paragraphs: a line with words after a blank one (or the first)
        var starts: [(Int, String)] = []
        var before = true
        for l in lines {
            if blank(l.text) { before = true; continue }
            if before { starts.append((l.start, l.text)) }
            before = false
        }
        // no paragraphs: each line
        if starts.count < 2 { starts = lines.filter { !blank($0.text) }.map { ($0.start, $0.text) } }
        guard starts.count >= 2 else { tops = []; words = []; isHidden = true; return }
        layout.ensureLayout(for: container)
        let origin = t.textContainerOrigin.y
        tops = starts.map { start, _ in
            let g = layout.glyphIndexForCharacter(at: start)
            return layout.lineFragmentRect(forGlyphAt: g, effectiveRange: nil).minY + origin
        }
        words = starts.map { _, w in
            let clean = w.replacingOccurrences(of: "\u{FFFC}", with: "").trimmingCharacters(in: .whitespaces)
            return String((clean.isEmpty ? "Drawing" : clean).prefix(60))
        }
        isHidden = !shown
        scrolled()
    }

    /// whether the page wants it (a wide window, a note shown)
    var shown = true { didSet { isHidden = !shown || tops.count < 2 } }

    @objc private func scrolled() {
        guard let t = text, let clip = t.enclosingScrollView?.contentView else { return }
        let seen = clip.bounds
        var now: Int?
        if let p = picked, p.index < tops.count, glide != nil || abs(seen.minY - p.y) < 2 {
            now = p.index
        } else {
            picked = nil
            if seen.maxY >= t.frame.height - 2 && seen.minY > 0 {
                now = tops.indices.last
            } else {
                now = tops.lastIndex { $0 <= seen.minY + 24 } ?? (tops.isEmpty ? nil : 0)
            }
        }
        marked = now
    }

    /// to a part, gliding, slow at both ends
    private func go(_ i: Int) {
        guard let t = text, let scroll = t.enclosingScrollView, i < tops.count else { return }
        let clip = scroll.contentView
        let y = max(0, min(tops[i] - 8, t.frame.height - scroll.contentSize.height))
        picked = (i, y)
        marked = i
        glide?.invalidate()
        let from = clip.bounds.minY
        let start = CACurrentMediaTime(), length = 0.45
        let timer = Timer(timeInterval: 1.0 / 120, repeats: true) { [weak self] timer in
            let k = min(1, (CACurrentMediaTime() - start) / length)
            let e = k < 0.5 ? 4 * k * k * k : 1 - pow(-2 * k + 2, 3) / 2
            clip.scroll(to: NSPoint(x: 0, y: from + (y - from) * CGFloat(e)))
            scroll.reflectScrolledClipView(clip)
            guard k >= 1 else { return }
            timer.invalidate()
            guard let self else { return }
            self.glide = nil
            self.picked = (i, clip.bounds.minY)
            self.scrolled()
        }
        RunLoop.main.add(timer, forMode: .common)
        glide = timer
    }
}

/// The favourite notes down the left column: a dash each, the one open long; a click opens it.
final class FavouritesColumn: DashColumn {
    private(set) var notes: [Note] = []
    /// the note open now
    var current: Int64? { didSet { mark() } }
    var open: ((Note) -> Void)?
    var shown = true { didSet { isHidden = !shown || notes.isEmpty } }

    override init(frame: NSRect) {
        super.init(frame: frame)
        pick = { [weak self] i in
            guard let self, i < self.notes.count else { return }
            self.open?(self.notes[i])
        }
        NotificationCenter.default.addObserver(self, selector: #selector(reload), name: Favourites.changed, object: nil)
        reload()
    }

    required init?(coder: NSCoder) { fatalError() }

    @objc func reload() {
        notes = Favourites.notes()
        words = notes.map { $0.title.isEmpty ? "Untitled" : $0.title }
        isHidden = !shown || notes.isEmpty
        mark()
    }

    private func mark() { marked = notes.firstIndex { $0.id == current } }

    /// ⌥⌘⇧↑ / ⌥⌘⇧↓ in a window: the open note, if a favourite, up or down the column shown there; ⌘⇧↑ / ⌘⇧↓:
    /// the part (paragraph, or line) the cursor is in, up or down past its neighbour, as the right column has them
    static func key(_ e: NSEvent, in window: NSWindow) -> Bool {
        let mods = e.modifierFlags.intersection([.command, .control, .option, .shift])
        guard e.keyCode == 125 || e.keyCode == 126, let root = window.contentView else { return false }
        if mods == [.command, .shift] {
            guard let text = window.firstResponder as? NoteText, text.isEditable else { return false }
            if !text.movePart(e.keyCode == 126 ? -1 : 1) { NSSound.beep() }
            return true
        }
        guard mods == [.command, .option, .shift] else { return false }
        func find(_ v: NSView) -> FavouritesColumn? {
            if let c = v as? FavouritesColumn, !c.isHiddenOrHasHiddenAncestor, c.current != nil { return c }
            for s in v.subviews { if let c = find(s) { return c } }
            return nil
        }
        guard let column = find(root), let id = column.current, Favourites.contains(id) else { return false }
        Favourites.move(id, e.keyCode == 126 ? -1 : 1)
        return true
    }
}

/// where the two stand: on the side buttons' columns, between their top and bottom buttons
func placeWidgets(_ favourites: NSView, _ parts: NSView, _ W: CGFloat, _ H: CGFloat) {
    let colTop = Spacing.innerTop(H) + 135
    let h = max(0, H - 2 * colTop)
    favourites.frame = Spacing.side(NSRect(x: Spacing.column(W) - 29, y: colTop, width: 58, height: h), W)
    parts.frame = Spacing.side(NSRect(x: W - Spacing.column(W) - 29, y: colTop, width: 58, height: h), W)
    // the note laid out anew with the window: where its parts stand, read again once the window stands still
    // (not at each step of its gliding: the app must answer the tiling at once)
    (parts as? PartsColumn)?.refreshSoon()
}
