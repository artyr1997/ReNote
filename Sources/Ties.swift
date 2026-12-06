import AppKit

/// ReNote's Monolith: two windows joined become one page, a space's list beside a note. The window with a
/// note in it keeps it; the other turns into that note's space's list, the note chosen there. A note picked in
/// the list (a click, the arrows) opens beside it; the note written, or moved to another space, the list
/// follows. Both without their side buttons. Apart again, each is a window of its own as it was.
extension Notification.Name {
    /// a note written (its id the object; "space": the space it is in now)
    static let noteWritten = Notification.Name("ReNoteNoteWritten")
}

enum Ties {
    enum Role { case list, note }

    private static var roles: [ObjectIdentifier: Role] = [:]

    static func role(of host: Host?) -> Role? { host.flatMap { roles[ObjectIdentifier($0)] } }

    static func partner(of host: Host?) -> Host? { (Monolith.partner(of: host?.window) as? NoteWindow)?.host }

    private static var all: [NoteWindow] { NSApp.windows.compactMap { $0 as? NoteWindow } }

    static func start() {
        NotificationCenter.default.addObserver(forName: Monolith.changed, object: nil, queue: .main) { _ in update() }
        NotificationCenter.default.addObserver(forName: .noteWritten, object: nil, queue: .main) { n in
            guard let id = n.object as? Int64 else { return }
            for w in all where role(of: w.host) == .list && partner(of: w.host)?.shownNote == id { follow(w.host, id) }
        }
    }

    /// who is joined to whom now: new pairs tied, those apart let go, each laid out again
    private static func update() {
        for w in all where !Monolith.joined(w) { roles[ObjectIdentifier(w.host)] = nil }
        for w in all where Monolith.leads(w) {
            guard let o = Monolith.partner(of: w) as? NoteWindow, role(of: w.host) == nil || role(of: o.host) == nil else { continue }
            tie(w.host, o.host)
        }
        for w in all { w.host.joined = Monolith.joined(w) }
    }

    private static func showsNote(_ h: Host) -> Bool {
        switch h.route {
        case .note, .new: return true
        default: return false
        }
    }

    /// `a` the first (left, or on top): the list, unless only `a` has a note in it
    private static func tie(_ a: Host, _ b: Host) {
        let (list, note) = showsNote(a) && !showsNote(b) ? (b, a) : (a, b)
        roles[ObjectIdentifier(list)] = .list
        roles[ObjectIdentifier(note)] = .note
        if let id = note.shownNote {
            follow(list, id)
        } else if showsNote(note) {
            // a new note not yet written: the list its space's
            if let element = note.shownSpace { list.go(.space(element, nil), remember: false) }
        } else if let page = list.page as? SpacePage, let id = page.chosen {
            note.go(.note(id), remember: false)
        } else if let page = note.page as? SpacePage, let id = page.chosen {
            // both lists: the second shows the first's note
            follow(list, id)
            note.go(.note(id), remember: false)
        }
    }

    /// the list: the note's space's, the note chosen in it
    private static func follow(_ list: Host, _ id: Int64) {
        guard let note = Store.shared.note(id), let element = Store.shared.space(id: note.spaceId)?.element else { return }
        if let page = list.page as? SpacePage, page.element == element {
            page.follow(id)
        } else {
            list.go(.space(element, id), remember: false)
        }
    }

    /// a note picked in the list: open beside it
    static func picked(_ list: Host?, _ id: Int64) {
        guard role(of: list) == .list, let note = partner(of: list), note.shownNote != id else { return }
        note.go(.note(id), remember: false)
    }

    /// a page shown in a window: the note window's new note, the list follows
    static func went(_ host: Host) {
        guard role(of: host) == .note, let list = partner(of: host), let id = host.shownNote else { return }
        follow(list, id)
    }
}
