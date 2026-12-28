import AppKit

// A space, the app's page: its shape with its name on the left, its notes under it (a search over them on
// top), and the note chosen on the right, written in right there. FAVO top left (the note a favourite, ⌘K),
// NOVA top right (a new note right here, in this space), FULL bottom right (the note on the whole page), INFO
// bottom left. ⌘H: the shape and the list away, the note wider. A small window: no shape, the list and the
// note side by side.

final class SpacePage: Page {
    private let space: Space?
    private var notes: [Note] = []
    private var active: Int64?

    private let favo = SideButton("FAVO") {}
    private let nova = SideButton("NOVA") {}
    private let full = SideButton("FULL", as: "FULL NOTE") {}
    private let shape: BigShape
    private let compactTitle: NSTextField
    private let search = Field(size: 18, align: .center)
    private let list = NotesList()
    private let listScroll = FadeScroll()
    private let title = Field(size: 18, align: .center)
    private let bodyScroll: FadeScroll
    private let body: NoteText

    private var saving: DispatchWorkItem?
    /// the favourite notes (left) and the note's parts (right), on the side buttons' columns
    private let favs = FavouritesColumn()
    private let parts = PartsColumn()

    init(element: String, note: Int64?) {
        space = Store.shared.space(element)
        shape = BigShape(element: element, name: space?.english.uppercased() ?? "")
        compactTitle = label(space?.english.uppercased() ?? "", Fonts.buttons(12), NSColor(white: 1, alpha: 0.48), kern: 3.6, align: .center)
        (bodyScroll, body) = NoteText.make()
        super.init(frame: .zero)
        active = note

        favo.action = { [weak self] in self?.toggleFavourite() }
        favo.title = "Favourite (⌘K)"
        nova.action = { [weak self] in self?.newNote() }
        nova.title = "New note (N)"
        full.action = { [weak self] in
            guard let self, let id = self.active else { return }
            self.host?.go(.note(id))
        }
        full.title = "Full note (⌘F)"

        addSubview(shape)
        addSubview(compactTitle)
        search.placeholder = "Search"
        search.toolTip = "Search (/)"
        search.onChange = { [weak self] in self?.refreshList() }
        addSubview(search)
        listScroll.documentView = list
        list.pick = { [weak self] id in
            guard let self else { return }
            // a narrow window has the list alone: the note opens on its own page
            if self.narrow { self.flush(); self.host?.go(.note(id)) } else { self.select(id) }
        }
        addSubview(listScroll)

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
        addSubview(parts)
        parts.text = body
        favs.open = { [weak self] note in
            guard let self else { return }
            if note.spaceId == self.space?.id {
                if self.narrow { self.flush(); self.host?.go(.note(note.id)) } else { self.select(note.id); self.list.reveal(note.id) }
            } else if let other = Store.shared.space(id: note.spaceId) {
                self.flush()
                self.host?.go(.space(other.element, note.id))
            }
        }
        Hints.mark(favs, "Favourites", "A dash for each favourite note, the one open longer. A click opens it; ⌘K makes the note a favourite, or not.")
        Hints.mark(parts, "Parts", "A dash for each paragraph of the note, the one in sight longer. A click goes there.")
    }

    required init?(coder: NSCoder) { fatalError() }

    override func appear() {
        reload()
        let initial = notes.first { $0.id == active } ?? notes.first
        active = nil
        if let initial { show(initial) }
        body.disabled = notes.isEmpty
        title.isEnabled = !notes.isEmpty
        title.alphaValue = notes.isEmpty ? 0.3 : 1
        refreshList()
    }

    override func leave() {
        flush()
        dropIfEmpty()
    }

    /// ⌘H: the shape and the list away (the note wider), or back; kept
    static var listHidden: Bool {
        get { UserDefaults.standard.bool(forKey: "notesListHidden") }
        set { UserDefaults.standard.set(newValue, forKey: "notesListHidden") }
    }

    func toggleList() {
        Self.listHidden.toggle()
        needsLayout = true
    }

    /// NOVA, N: a new note right here, in this space, its title to write
    private func newNote() {
        guard let space else { return }
        flush()
        dropIfEmpty()
        search.stringValue = ""
        let t = now()
        let id = Store.shared.add(space: space.id, title: "", body: "", createdAt: t, updatedAt: t)
        reload()
        if narrow { host?.go(.note(id)); return }
        if let note = notes.first(where: { $0.id == id }) { show(note) }
        body.disabled = false
        title.isEnabled = true
        title.alphaValue = 1
        list.reveal(id)
        title.focus()
    }

    /// a note left with nothing in it (a new one never written in) goes
    private func dropIfEmpty() {
        guard let id = active, title.stringValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              body.value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        Store.shared.delete(id)
        notes.removeAll { $0.id == id }
    }

    /// FAVO, ⌘K: the note a favourite, or not
    private func toggleFavourite() {
        guard let id = active else { return }
        flush()
        Favourites.toggle(id)
        favo.chosen = Favourites.contains(id)
    }

    private func reload() {
        guard let space else { return }
        notes = Store.shared.notes(in: space.id)
    }

    private var filtered: [Note] {
        let q = search.stringValue.lowercased()
        guard !q.trimmingCharacters(in: .whitespaces).isEmpty else { return notes }
        return notes.filter { $0.title.lowercased().contains(q) || withoutDrawings($0.body).lowercased().contains(q) }
    }

    private func refreshList() {
        list.rows = filtered.map { n in
            (n.id, (n.id == active ? title.stringValue : n.title).isEmpty ? "Untitled" : (n.id == active ? title.stringValue : n.title))
        }
        list.active = active
        list.empty = notes.isEmpty || filtered.isEmpty
        full.isHidden = active == nil || !wide
        needsLayout = true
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
        show(notes.first { $0.id == note.id } ?? note)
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

    private func selectRelative(_ delta: Int) {
        let rows = filtered
        guard !rows.isEmpty else { return }
        let i = rows.firstIndex { $0.id == active }
        let next = i.map { ($0 + delta + rows.count) % rows.count } ?? (delta > 0 ? 0 : rows.count - 1)
        select(rows[next].id)
        list.reveal(rows[next].id)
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
        active = nil
        title.stringValue = ""
        body.load("")
        appear()
    }

    // ── keys ──

    override func key(_ e: NSEvent) -> Bool {
        let mods = e.modifierFlags.intersection([.command, .control, .option, .shift])
        if mods == .command && e.keyCode == 1 { saveNow(); return true }            // ⌘S
        if mods == .command && e.keyCode == 40 { toggleFavourite(); return true }         // ⌘K
        if mods == .command && e.keyCode == 4 { toggleList(); return true }               // ⌘H
        if e.keyCode == 53 {                                                               // Esc: out of the writing
            if typing { window?.makeFirstResponder(self); return true }
            return false
        }
        if mods == .command && e.keyCode == 3 {                                            // ⌘F
            if body.editing, let id = active { host?.go(.note(id)) } else { search.focus() }
            return true
        }
        // in the search: the arrows move through what it found, Enter writes in the one chosen
        if search.editing {
            switch e.keyCode {
            case 125: selectRelative(1); return true
            case 126: selectRelative(-1); return true
            case 36, 76:
                if let id = active { if narrow { flush(); host?.go(.note(id)) } else { body.focusAtEnd() } }
                return true
            default: return false
            }
        }
        if typing || !mods.isEmpty { return false }
        switch e.keyCode {
        case 45: newNote()                                                                  // N
        // F / B / M / S: Feel, Body, Mind, Soul (the keys where they are, whatever the keyboard's letters)
        case 3: host?.go(.space("water", nil))
        case 11: host?.go(.space("earth", nil))
        case 46: host?.go(.space("fire", nil))
        case 1: host?.go(.space("air", nil))
        case 14, 36, 76:                                                                    // E / Enter
            guard let id = active else { return false }
            if narrow { flush(); host?.go(.note(id)) } else { body.focusAtEnd() }
        case 44: search.focus()                                                             // /
        case 125: selectRelative(1)
        case 126: selectRelative(-1)
        case 123: switchSpace(-1)
        case 124: switchSpace(1)
        case 51, 117: if active != nil { confirmDelete() } else { return false }           // Backspace
        default: return false
        }
        return true
    }

    // ── laid out ──

    override func layout() {
        super.layout()
        place(favo, .topLeft)
        favo.isHidden = favo.isHidden || active == nil
        place(nova, .topRight)
        place(full, .bottomRight)
        full.isHidden = active == nil || !wide
        shape.isHidden = !wide
        compactTitle.isHidden = wide

        if wide {
            let x = W * 0.28125 - 181.5
            let top = Spacing.innerTop(H)
            shape.frame = NSRect(x: x, y: top, width: 398, height: 320)
            search.alignment = .center
            let left = NSRect(x: x, y: top + 264 + 24, width: 398, height: max(0, H - top * 2 - 264 - 24))
            search.frame = NSRect(x: left.minX, y: left.minY, width: left.width, height: 32)
            listScroll.frame = NSRect(x: left.minX + 112, y: left.minY + 32 + 32, width: left.width - 112, height: max(0, left.height - 64))
            // ⌘H: the note from where the shape stood to where it ends
            let right = Self.listHidden ? NSRect(x: x, y: top, width: W * 0.71875 + 181.5 - x, height: max(0, H - top * 2))
                                        : NSRect(x: W * 0.5, y: top, width: W * 0.21875 + 181.5, height: max(0, H - top * 2))
            title.frame = NSRect(x: right.minX + 24, y: right.minY, width: right.width - 48, height: 32)
            bodyScroll.frame = NSRect(x: right.minX + 24, y: right.minY + 56, width: right.width - 48, height: max(0, right.height - 56))
        } else {
            compactTitle.frame = NSRect(x: 0, y: 16, width: W, height: 18)
            search.alignment = .left
            let left = NSRect(x: 36, y: 48, width: W * 0.34, height: max(0, H - 48 - 44))
            search.frame = NSRect(x: left.minX + 8, y: left.minY, width: left.width - 8, height: 32)
            listScroll.frame = NSRect(x: left.minX, y: left.minY + 32 + 16, width: left.width, height: max(0, left.height - 48))
            let rx: CGFloat = Self.listHidden ? 36 : 36 + W * 0.34 + 12
            let right = NSRect(x: rx, y: 48, width: max(0, W - rx - 24), height: max(0, H - 48 - 44))
            title.frame = NSRect(x: right.minX + 24, y: right.minY, width: right.width - 48, height: 28)
            bodyScroll.frame = NSRect(x: right.minX + 24, y: right.minY + 40, width: right.width - 48, height: max(0, right.height - 40))
        }
        // ⌘H: no shape, no list (not in a narrow window, the list alone there)
        let away = Self.listHidden && !narrow
        if away { [shape, search, listScroll].forEach { $0.isHidden = true } } else { search.isHidden = false; listScroll.isHidden = false }
        // narrow: the list alone, the whole width
        title.isHidden = narrow
        bodyScroll.isHidden = narrow
        if narrow {
            let left = NSRect(x: 36, y: 48, width: max(0, W - 36 - 24), height: max(0, H - 48 - 44))
            search.frame = NSRect(x: left.minX + 8, y: left.minY, width: left.width - 8, height: 32)
            listScroll.frame = NSRect(x: left.minX, y: left.minY + 32 + 16, width: left.width, height: max(0, left.height - 48))
        }
        // the sides traded (Arrange): the list on the right, the note on the left, each side moved as one
        // (what is in it stands as it did, the list under the figure as before)
        if Arrange.sidesTraded {
            let listSide: [NSView] = wide ? [shape, search, listScroll] : [search, listScroll]
            let noteSide: [NSView] = [title, bodyScroll]
            for group in [listSide, noteSide] {
                let whole = group.map(\.frame).reduce(group[0].frame) { $0.union($1) }
                let dx = Spacing.side(whole, W).minX - whole.minX
                for v in group { v.frame = v.frame.offsetBy(dx: dx, dy: 0) }
            }
        }
        list.frame.size.width = listScroll.contentSize.width
        list.layoutRows()
        placeWidgets(favs, parts, W, H)
        favs.shown = wide && !narrow
        parts.shown = wide && !narrow && active != nil
    }
}

/// a space's shape, large, its name in it
final class BigShape: Flipped {
    let element: String
    let name: String

    init(element: String, name: String) {
        self.element = element
        self.name = name
        super.init(frame: .zero)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        // its top edge (not its box's) level with HOME and NOVA
        let inset: [String: CGFloat] = ["water": 1, "earth": 2, "fire": 1.67, "air": 1.75]
        let y = -300 * (inset[element] ?? 1) / 16 + 1
        let box = NSRect(x: (bounds.width - 300) / 2, y: y, width: 300, height: 300)
        Shape.draw(element, in: box, stroke: 2)
        let s = attributed(name, Fonts.buttons(20), kern: 6.4)
        let size = s.size()
        s.draw(at: NSPoint(x: box.midX - (size.width - 6.4) / 2, y: box.midY - size.height / 2))
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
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
