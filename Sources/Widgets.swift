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
}

/// A column of dashes, the one marked long and strong, each easing to its length; a click picks one.
class DashColumn: Flipped, HintShaped {
    /// the dashes' words, for the pointer
    var words: [String] = [] { didSet { relaid() } }
    var marked: Int? { didSet { if marked != oldValue { ease() } } }
    var pick: ((Int) -> Void)?
    private var hover: Int? { didSet { if hover != oldValue { ease() } } }
    private var widths: [CGFloat] = []
    private var easing: Timer?
    private static let most: CGFloat = 16

    private var count: Int { words.count }
    private var step: CGFloat { count == 0 ? Self.most : min(Self.most, bounds.height / CGFloat(count)) }
    private var top: CGFloat { max(0, (bounds.height - CGFloat(count) * step) / 2) }
    private func rect(_ i: Int) -> NSRect { NSRect(x: bounds.midX - 22, y: top + CGFloat(i) * step, width: 44, height: step) }
    private func target(_ i: Int) -> CGFloat { i == marked ? 20 : hover == i ? 14 : 10 }

    var hintRect: NSRect {
        guard count > 0 else { return .zero }
        return NSRect(x: bounds.midX - 14, y: top, width: 28, height: CGFloat(count) * step)
    }

    override func layout() {
        super.layout()
        relaid()
    }

    private func relaid() {
        if widths.count != count { widths = (0..<count).map(target) }
        removeAllToolTips()
        for i in 0..<count { addToolTip(rect(i), owner: words[i] as NSString, userData: nil) }
        window?.invalidateCursorRects(for: self)
        needsDisplay = true
    }

    /// the dashes ease to their lengths
    private func ease() {
        if widths.count != count { widths = (0..<count).map(target); needsDisplay = true; return }
        guard easing == nil else { return }
        let t = Timer(timeInterval: 1.0 / 120, repeats: true) { [weak self] timer in
            guard let self else { return timer.invalidate() }
            var done = true
            for i in self.widths.indices {
                let goal = self.target(i), d = goal - self.widths[i]
                if abs(d) < 0.3 { self.widths[i] = goal } else { self.widths[i] += d * 0.18; done = false }
            }
            self.needsDisplay = true
            if done { timer.invalidate(); self.easing = nil }
        }
        RunLoop.main.add(t, forMode: .common)
        easing = t
    }

    override func draw(_ dirtyRect: NSRect) {
        let h: CGFloat = step < 6 ? 1 : 2
        for i in 0..<count {
            let y = top + CGFloat(i) * step + step / 2
            let w = i < widths.count ? widths[i] : target(i)
            let alpha: CGFloat = i == marked ? 0.5 : hover == i ? 0.4 : 0.25
            NSColor(white: 1, alpha: alpha).setFill()
            NSBezierPath(roundedRect: NSRect(x: bounds.midX - w / 2, y: y - h / 2, width: w, height: h), xRadius: h / 2, yRadius: h / 2).fill()
        }
    }

    private func index(_ e: NSEvent) -> Int? {
        let p = convert(e.locationInWindow, from: nil)
        return (0..<count).first { rect($0).contains(p) }
    }

    override func updateTrackingAreas() {
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }
    override func mouseMoved(with event: NSEvent) { hover = index(event) }
    override func mouseExited(with event: NSEvent) { hover = nil }
    override func resetCursorRects() { for i in 0..<count { addCursorRect(rect(i), cursor: .pointingHand) } }
    override func mouseDown(with event: NSEvent) {}
    override func mouseUp(with event: NSEvent) { if let i = index(event) { pick?(i) } }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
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

    @objc private func edited() {
        // once the text is laid out again
        DispatchQueue.main.async { [weak self] in self?.refresh() }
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
}

/// where the two stand: on the side buttons' columns, between their top and bottom buttons
func placeWidgets(_ favourites: NSView, _ parts: NSView, _ W: CGFloat, _ H: CGFloat) {
    let colTop = Spacing.innerTop(H) + 135
    let h = max(0, H - 2 * colTop)
    favourites.frame = Spacing.side(NSRect(x: Spacing.column(W) - 29, y: colTop, width: 58, height: h), W)
    parts.frame = Spacing.side(NSRect(x: W - Spacing.column(W) - 29, y: colTop, width: 58, height: h), W)
    // the note laid out anew with the window: where its parts stand, read again once it is
    if let parts = parts as? PartsColumn { DispatchQueue.main.async { [weak parts] in parts?.refresh() } }
}
