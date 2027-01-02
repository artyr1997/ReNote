import AppKit

// A space, the app's page, its notes as a browser's tabs (ReSurf's, ReTerm's): its notes on the left, the
// search in the header over every space's notes, the space's name on the line at the foot; and the note chosen on the right, written in right
// there. FAVO top left (the note a favourite, ⇧⌘D), NOVA top right (a new note right here, ⌘T), FULL bottom
// right (the note's text over the whole window, its title on top, its space at the foot; Esc back), INFO bottom left. Down the left column the
// favourite notes, down the right the space's other notes, a dash each. ⌘H: the list away, the
// note's title on the title's line, its space's name on the line at the foot.

final class SpacePage: Page {
    private let space: Space?
    private var notes: [Note] = []
    private var active: Int64?

    private let favo = SideButton("FAVO") {}
    private let nova = SideButton("NOVA") {}
    private let full = SideButton("FULL", as: "FULL NOTE") {}
    /// the space's name, on the line at the foot
    private let footName: NSTextField
    private let search = Field(size: 18, align: .center)
    private let list = NotesList()
    private let listScroll = FadeScroll()
    /// the line between the notes and the note: left of the middle until it is moved, the note the larger
    private let columnLine = ColumnLine(key: "columnLine", plain: 0.38)
    private let title = Field(size: 18, align: .center)
    private let bodyScroll: FadeScroll
    private let body: NoteText

    private var saving: DispatchWorkItem?
    /// the favourite notes (left) and the space's other notes (right), on the side buttons' columns
    private let favs = FavouritesColumn()
    private let others = NotesColumn()
    /// FULL: the note's text alone, over the whole window
    private(set) var whole = false

    init(element: String, note: Int64?) {
        space = Store.shared.space(element)
        // the space's name at the top, as a title is written (its letters, size and ink)
        footName = label(space?.english ?? "", Fonts.words(18), Ink.text, align: .center)
        (bodyScroll, body) = NoteText.make()
        super.init(frame: .zero)
        active = note

        favo.action = { [weak self] in self?.toggleFavourite() }
        favo.title = "Favourite (⇧⌘D)"
        nova.action = { [weak self] in self?.newNote() }
        nova.title = "New note (⌘T)"
        full.action = { [weak self] in self?.toggleWhole() }
        full.title = "Full (⇧⌘F)"

        addSubview(footName)
        search.placeholder = "Search"
        search.toolTip = "Search (/)"
        search.onChange = { [weak self] in self?.refreshList() }
        search.stringValue = Self.carried
        Self.carried = ""
        addSubview(search)
        listScroll.documentView = list
        list.pick = { [weak self] id in self?.pick(id) }
        addSubview(listScroll)
        columnLine.onMove = { [weak self] in self?.needsLayout = true }
        addSubview(columnLine)

        title.placeholder = "Title"
        title.placeholderAlpha = 0.25
        title.maxLength = TITLE_MAX
        title.onChange = { [weak self] in
            self?.changed()
            self?.refreshList()
        }
        addSubview(title)
        body.size = 16
        body.lineHeight = 1.8
        body.onChange = { [weak self] in self?.changed() }
        addSubview(bodyScroll)
        [favo, nova, full].forEach(addSubview)
        addSubview(favs)
        addSubview(others)
        favs.open = { [weak self] note in self?.open(note) }
        others.open = { [weak self] note in self?.open(note) }
        Hints.mark(favs, "Favourites", "A dash for each favourite note, the one open longer. A click opens it; ⇧⌘D makes the note a favourite, or not.")
        Hints.mark(others, "Notes", "A dash for each of the space's other notes, the one open longer. A click opens it.")
        NotificationCenter.default.addObserver(self, selector: #selector(favouritesChanged), name: Favourites.changed, object: nil)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func appear() {
        reload()
        let initial = notes.first { $0.id == active } ?? notes.first
        active = nil
        if let initial { show(initial) }
        enable()
        refreshList()
    }

    override func leave() {
        flush()
        dropIfEmpty()
    }

    private func enable() {
        body.disabled = notes.isEmpty
        title.isEnabled = !notes.isEmpty
        title.alphaValue = notes.isEmpty ? 0.3 : 1
    }

    /// ⌘H: the list away, or back; kept
    static var listHidden: Bool {
        get { UserDefaults.standard.bool(forKey: "notesListHidden") }
        set { UserDefaults.standard.set(newValue, forKey: "notesListHidden") }
    }

    func toggleList() {
        Self.listHidden.toggle()
        needsLayout = true
    }

    /// FULL, ⇧⌘F: the note's text over the whole window, its title above, its space below; again (or Esc) back
    func toggleWhole() {
        guard whole || active != nil else { return }
        whole.toggle()
        needsLayout = true
        host?.needsLayout = true
        if whole, !typing { body.focusAtEnd() }
    }

    override var bare: Bool { whole }

    /// NOVA, ⌘T, N: a new note right here, in this space, its title to write
    private func newNote() {
        guard let space else { return }
        flush()
        dropIfEmpty()
        search.stringValue = ""
        let t = now()
        let id = Store.shared.add(space: space.id, title: "", body: "", createdAt: t, updatedAt: t)
        reload()
        if let note = notes.first(where: { $0.id == id }) { show(note) }
        enable()
        list.reveal(id)
        if whole { body.focusAtEnd() } else { title.focus() }
    }

    /// a note left with nothing in it (a new one never written in) goes
    private func dropIfEmpty() {
        guard let id = active, title.stringValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              body.value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        Store.shared.delete(id)
        notes.removeAll { $0.id == id }
        if Favourites.contains(id) { Favourites.toggle(id) }
    }

    /// FAVO, ⇧⌘D: the note a favourite, or not
    private func toggleFavourite() {
        guard let id = active else { return }
        flush()
        Favourites.toggle(id)
    }

    @objc private func favouritesChanged() {
        favo.chosen = active.map(Favourites.contains) ?? false
        refreshOthers()
    }

    private func reload() {
        guard let space else { return }
        notes = NoteOrder.sorted(Store.shared.notes(in: space.id))
    }

    /// ⇧⌘↑ / ⇧⌘↓ (not writing): the note open up or down its column, as ReSurf's tabs; a favourite among the
    /// favourites, another among the space's others (the list goes the same way)
    private func moveTab(_ d: Int) {
        guard let id = active else { return }
        if Favourites.contains(id) { return Favourites.move(id, d) }
        let column = others.notes
        guard let i = column.firstIndex(where: { $0.id == id }), column.indices.contains(i + d),
              let a = notes.firstIndex(where: { $0.id == id }),
              let b = notes.firstIndex(where: { $0.id == column[i + d].id }) else { return NSSound.beep() }
        notes.swapAt(a, b)
        NoteOrder.keep(notes)
        refreshList()
        list.reveal(id)
    }

    /// what is searched for, kept going to another space (a note found there opened)
    private static var carried = ""

    /// the space's notes; searched: what is found in every space's (this one's as written here)
    private var filtered: [Note] {
        let q = search.stringValue.lowercased()
        guard !q.trimmingCharacters(in: .whitespaces).isEmpty else { return notes }
        let here = Dictionary(uniqueKeysWithValues: notes.map { ($0.id, $0) })
        return Store.shared.notes().map { here[$0.id] ?? $0 }
            .filter { $0.title.lowercased().contains(q) || withoutDrawings($0.body).lowercased().contains(q) }
    }

    private func name(_ n: Note) -> String {
        let t = n.id == active ? title.stringValue : n.title
        return t.isEmpty ? "Untitled" : t
    }

    private func refreshList() {
        // found in another space: its name after the title
        list.rows = filtered.map { n in
            guard n.spaceId != space?.id, let other = Store.shared.space(id: n.spaceId) else { return (n.id, name(n)) }
            return (n.id, name(n) + "  · " + other.english)
        }
        list.active = active
        list.empty = notes.isEmpty || filtered.isEmpty
        refreshOthers()
        needsLayout = true
    }

    /// the right column: the space's notes, the favourites left out (they are down the left one)
    private func refreshOthers() {
        let ids = Set(Favourites.ids)
        others.notes = notes.filter { !ids.contains($0.id) }
        others.words = others.notes.map(name)
        others.current = active
    }

    // ── the note chosen ──

    private func show(_ note: Note) {
        active = note.id
        favs.current = note.id
        favo.chosen = Favourites.contains(note.id)
        title.stringValue = note.title
        body.load(note.body)
        refreshList()
    }

    private func select(_ id: Int64) {
        guard id != active, let note = notes.first(where: { $0.id == id }) else { return }
        flush()
        dropIfEmpty()
        show(note)
        list.reveal(id)
    }

    /// a note from a column: here, or its own space
    private func open(_ note: Note) {
        if note.spaceId == space?.id { select(note.id) }
        else if let other = Store.shared.space(id: note.spaceId) {
            flush()
            host?.go(.space(other.element, note.id))
        }
    }

    /// a note from the list (what the search found, perhaps in another space: the search goes along)
    private func pick(_ id: Int64) {
        if notes.contains(where: { $0.id == id }) { return select(id) }
        guard let note = filtered.first(where: { $0.id == id }) else { return }
        let searching = search.editing
        Self.carried = search.stringValue
        open(note)
        if searching, let page = host?.page as? SpacePage { DispatchQueue.main.async { page.search.focus() } }
    }

    /// written shortly after a change
    private func changed() {
        saving?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.saving = nil
            self?.save()
        }
        saving = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8, execute: work)
    }

    private func flush() {
        guard let work = saving else { return }
        work.cancel()
        saving = nil
        save()
    }

    private func save() {
        guard let id = active else { return }
        let t = String(title.stringValue.trimmingCharacters(in: .whitespacesAndNewlines).prefix(TITLE_MAX))
        let b = body.value
        let time = now()
        // the list keeps the text saved, for when it is chosen again
        if let i = notes.firstIndex(where: { $0.id == id }) {
            notes[i].title = t
            notes[i].body = b
            notes[i].updatedAt = time
        }
        Store.shared.update(id, title: t, body: b, updatedAt: time)
        if Favourites.contains(id) { favs.reload() }
    }

    /// ⌘S: saved, the list in order again
    private func saveNow() {
        saving?.cancel()
        saving = nil
        save()
        reload()
        refreshList()
    }

    /// ↑ / ↓: through the list (what the search found)
    private func selectRelative(_ delta: Int) {
        let rows = filtered
        guard !rows.isEmpty else { return }
        let i = rows.firstIndex { $0.id == active }
        let next = i.map { ($0 + delta + rows.count) % rows.count } ?? (delta > 0 ? 0 : rows.count - 1)
        pick(rows[next].id)
    }

    /// ⇧↑ / ⇧↓, ⌃Tab: through the tabs, the favourites then the space's others, round
    private func cycle(_ delta: Int) {
        let all = favs.notes + others.notes
        guard !all.isEmpty else { return }
        let i = all.firstIndex { $0.id == active }
        let next = i.map { ($0 + delta + all.count) % all.count } ?? (delta > 0 ? 0 : all.count - 1)
        open(all[next])
    }

    /// ⇧← / ⇧→: to the favourites' column, or the others'
    private func toColumn(favourites: Bool) {
        let column = favourites ? favs.notes : others.notes
        if let first = column.first, !column.contains(where: { $0.id == active }) { open(first) }
    }

    private func switchSpace(_ delta: Int) {
        guard let space, let i = SPACES.firstIndex(where: { $0.element == space.element }) else { return }
        host?.go(.space(SPACES[(i + delta + SPACES.count) % SPACES.count].element, nil))
    }

    private func confirmDelete() {
        guard let host, active != nil else { return }
        let text = label(tx("Delete this note?"), Fonts.buttons(16), kern: 3.2)
        let yes = BoxButton(tx("YES"), kern: 3.2, pad: NSSize(width: 19.2, height: 6.4)) { [weak self] in self?.delete() }
        let no = BoxButton(tx("NO"), kern: 3.2, pad: NSSize(width: 19.2, height: 6.4)) { [weak self] in self?.host?.close() }
        let buttons = NSStackView(views: [yes, no])
        buttons.spacing = 32
        let content = NSStackView(views: [text, buttons])
        content.orientation = .vertical
        content.spacing = 24
        host.show(content, modal: true) { [weak self] e in
            switch e.keyCode {
            case 36, 76: self?.delete(); return true
            case 53: self?.host?.close(); return true
            default: return false
            }
        }
    }

    private func delete() {
        host?.close()
        guard let id = active else { return }
        saving?.cancel()
        saving = nil
        Store.shared.delete(id)
        if Favourites.contains(id) { Favourites.toggle(id) }
        active = nil
        title.stringValue = ""
        body.load("")
        if whole { whole = false; host?.needsLayout = true }
        appear()
    }

    // ── keys: as ReSurf's and ReTerm's, the notes its tabs ──

    override func key(_ e: NSEvent) -> Bool {
        let mods = e.modifierFlags.intersection([.command, .control, .option, .shift])
        let cmd: NSEvent.ModifierFlags = .command, cmdShift: NSEvent.ModifierFlags = [.command, .shift]
        switch (mods, e.keyCode) {
        case (cmd, 1): saveNow(); return true                                 // ⌘S
        case (cmd, 17): newNote(); return true                                // ⌘T
        case (cmdShift, 2): toggleFavourite(); return true                    // ⇧⌘D
        case (cmdShift, 3): toggleWhole(); return true                        // ⇧⌘F
        case (cmdShift, 34): host?.showInfo(); return true                    // ⇧⌘I
        case (cmdShift, 51): if active != nil { confirmDelete() }; return true // ⇧⌘⌫
        case (cmd, 4): if !whole { toggleList() }; return true                // ⌘H
        case ([.control, .shift], 123), ([.control, .shift], 124):            // ⌃⇧← / ⌃⇧→: the line moved
            if !columnLine.isHidden { columnLine.nudge(e.keyCode == 123 ? -1 : 1) }
            return true
        case (.control, 48): cycle(1); return true                            // ⌃Tab
        case ([.control, .shift], 48): cycle(-1); return true                 // ⌃⇧Tab
        default: break
        }
        if e.keyCode == 53 {                                                   // Esc: out of FULL, out of the writing
            if whole { toggleWhole(); return true }
            if typing { window?.makeFirstResponder(self); return true }
            return false
        }
        if mods == .command && e.keyCode == 3 {                                // ⌘F: the search (the list back)
            if whole { toggleWhole() }
            if Self.listHidden { toggleList() }
            search.focus()
            return true
        }
        // in the search: the arrows move through what it found, Enter writes in the one chosen
        if search.editing {
            switch e.keyCode {
            case 125: selectRelative(1); return true
            case 126: selectRelative(-1); return true
            case 36, 76: if active != nil { body.focusAtEnd() }; return true
            default: return false
            }
        }
        if typing { return false }
        if mods == cmdShift && (e.keyCode == 126 || e.keyCode == 125) {       // ⇧⌘↑ / ⇧⌘↓: the tab moved
            moveTab(e.keyCode == 126 ? -1 : 1)
            return true
        }
        if mods == .shift {
            switch e.keyCode {
            case 126: cycle(-1)                                                // ⇧↑
            case 125: cycle(1)                                                 // ⇧↓
            case 123: toColumn(favourites: !Arrange.sidesTraded)               // ⇧←
            case 124: toColumn(favourites: Arrange.sidesTraded)                // ⇧→
            default: return false
            }
            return true
        }
        guard mods.isEmpty else { return false }
        switch e.keyCode {
        case 45: newNote()                                                     // N
        // F / B / M / S: Feel, Body, Mind, Soul (the keys where they are, whatever the keyboard's letters)
        case 3: host?.go(.space("water", nil))
        case 11: host?.go(.space("earth", nil))
        case 46: host?.go(.space("fire", nil))
        case 1: host?.go(.space("air", nil))
        case 14, 36, 76:                                                       // E / Enter
            guard active != nil else { return false }
            body.focusAtEnd()
        case 44: if whole { return false }; search.focus()                   // / (the search at the foot, the list shown or not)
        case 125: selectRelative(1)
        case 126: selectRelative(-1)
        case 123: switchSpace(-1)
        case 124: switchSpace(1)
        case 51, 117: if active != nil { confirmDelete() } else { return false } // Backspace
        default: return false
        }
        return true
    }

    // ── laid out ──

    override func layout() {
        super.layout()
        place(favo, .topLeft)
        place(nova, .topRight)
        place(full, .bottomRight)
        // a small window: no side buttons, no columns, the keys only
        favo.isHidden = whole || active == nil || !wide
        full.isHidden = whole || active == nil || !wide
        nova.isHidden = whole || !wide
        full.chosen = whole

        let away = Self.listHidden
        // what is shown well clear of the title's line (a small window's too)
        // (with the list; the list hidden or FULL, the title alone on its line: the text as far under it as it is
        // from the window's top, and as far above the foot's line)
        // (half as far from the title as the title is from the top)
        // the title's line and the foot's, and what is shown between them, as ReFile has them: on the bands in a
        // large window; a small one's 12 points in from its top and 8 from its foot, what is shown 52 in from both
        let traded = Arrange.bandsTraded
        let headY = wide ? Spacing.titleLine(H) - 16 : (traded ? H - 8 - 32 : 12)
        let footY = wide ? Spacing.footLine(H) - 16 : (traded ? 12 : H - 8 - 32)
        let top: CGFloat = wide ? Spacing.innerTop(H) : 52
        columnLine.isHidden = whole || away
        if whole || away {
            // FULL: the text across the whole window, the note's title on the title's line, the space's name on
            // the line at the foot. ⌘H: in the middle, as wide as it stood beside the list, the note's title on the
            // title's line, the search at the foot (no space's name)
            listScroll.isHidden = true
            search.isHidden = whole
            title.isHidden = false
            footName.isHidden = !whole
            let x = W * 0.28125 - 181.5
            let c = whole || !wide ? NSRect(x: 40, y: top, width: max(0, W - 80), height: max(0, H - top * 2))
                          : NSRect(x: x, y: top, width: W * 0.71875 + 181.5 - x, height: max(0, H - top * 2))
            title.frame = NSRect(x: c.minX, y: headY, width: c.width, height: 32)
            bodyScroll.frame = c
            if !whole {
                search.frame = NSRect(x: W / 2 - min(200, W / 2 - 40), y: footY, width: min(400, W - 80), height: 32)
            }
        } else {
            [search, listScroll, title, footName].forEach { $0.isHidden = false }
            // the search at the foot, across the middle (the space's name on the title's line)
            search.frame = NSRect(x: W / 2 - min(200, W / 2 - 40), y: footY, width: min(400, W - 80), height: 32)
            // the notes from the side column's dashes to the line, the note from the line to the other side's, each
            // as far from the line as from its edge (a small window: from the window's edges)
            // (a small window: 40 in from its edges, 28 clear of the line, not 16: too near it)
            let edge = wide ? Spacing.column(W) + 29 : 12
            let gap = wide ? max(28, (W / 2 - edge) * 0.1) : 28
            let h = max(0, H - top * 2)
            columnLine.mirrored = Arrange.sidesTraded
            let line = columnLine.x(W, from: edge, to: W - edge, least: 2 * gap + 120)
            let left = max(0, line - edge - 2 * gap), right = max(0, W - edge - line - 2 * gap)
            // the names drawn 8 in from the list's frame
            listScroll.frame = NSRect(x: edge + gap - 8, y: top, width: left + 16, height: h)
            title.frame = NSRect(x: line + gap, y: top, width: right, height: 32)
            bodyScroll.frame = NSRect(x: line + gap, y: top + 56, width: right, height: max(0, h - 56))
            columnLine.place(x: line, top: top, height: h)
            // the sides traded (Arrange): the list on the right, the note on the left, the line between them
            if Arrange.sidesTraded {
                for v in [listScroll, title, bodyScroll, columnLine] as [NSView] {
                    v.frame.origin.x = W - v.frame.maxX
                }
            }
        }
        // the space's name on the title's line, in the middle (in FULL on the line at the foot, the note's title on its own)
        footName.frame = NSRect(x: 40, y: (whole ? footY : headY), width: max(0, W - 80), height: 32)
        list.frame.size.width = listScroll.contentSize.width
        list.layoutRows()
        placeWidgets(favs, others, W, H)
        favs.shown = !whole && wide
        others.shown = !whole && wide
    }
}

/// a space's notes, by title; the chosen one underlined
final class NotesList: Flipped {
    var rows: [(id: Int64, title: String)] = [] { didSet { layoutRows() } }
    var active: Int64? { didSet { needsDisplay = true } }
    var empty = false { didSet { needsDisplay = true } }
    var pick: ((Int64) -> Void)?

    private let rowH: CGFloat = 20
    private let gap: CGFloat = 16
    private let pad = NSSize(width: 8, height: 4.8)

    func layoutRows() {
        let n = CGFloat(rows.count)
        let h = pad.height * 2 + n * rowH + max(0, n - 1) * gap
        let visible = enclosingScrollView?.contentSize.height ?? 0
        setFrameSize(NSSize(width: enclosingScrollView?.contentSize.width ?? frame.width, height: max(h, visible)))
        needsDisplay = true
    }

    private func rect(_ i: Int) -> NSRect {
        NSRect(x: pad.width, y: pad.height + CGFloat(i) * (rowH + gap), width: bounds.width - pad.width * 2, height: rowH)
    }

    override func draw(_ dirtyRect: NSRect) {
        if empty && rows.isEmpty {
            attributed("No notes yet.", Fonts.words(16), Ink.line.withAlphaComponent(0.5 * 0.4)).draw(at: NSPoint(x: pad.width, y: pad.height))
            return
        }
        for (i, row) in rows.enumerated() {
            let r = rect(i)
            guard r.intersects(dirtyRect) else { continue }
            let on = row.id == active
            var attrs: [NSAttributedString.Key: Any] = [.font: Fonts.words(16), .foregroundColor: on ? Ink.text : Ink.line]
            if on {
                attrs[.underlineStyle] = NSUnderlineStyle.single.rawValue
                attrs[.underlineColor] = Ink.text
            }
            let p = NSMutableParagraphStyle()
            p.lineBreakMode = .byTruncatingTail
            attrs[.paragraphStyle] = p
            NSAttributedString(string: row.title, attributes: attrs).draw(with: r, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
        }
    }

    override func mouseDown(with event: NSEvent) {}
    override func mouseUp(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        for i in rows.indices where rect(i).insetBy(dx: 0, dy: -gap / 2).contains(p) {
            return pick?(rows[i].id) ?? ()
        }
    }

    /// the row chosen by key kept in sight, clear of the faded edges
    func reveal(_ id: Int64) {
        guard let i = rows.firstIndex(where: { $0.id == id }) else { return }
        NSAnimationContext.runAnimationGroup { c in
            c.duration = 0.25
            c.allowsImplicitAnimation = true
            scrollToVisible(rect(i).insetBy(dx: 0, dy: -FadeScroll.fade))
        }
    }
}
