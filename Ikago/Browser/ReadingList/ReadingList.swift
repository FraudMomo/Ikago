import Foundation

/// A page saved to read later (Bookmarks ▸ Add to Reading List): unread until it is opened from the list or marked
/// read. Kept with the session and shared by every window, like bookmarks; newest first.
struct ReadingItem: Codable, Equatable, Identifiable {
    var id = UUID().uuidString
    var url: String
    var title: String
    var favicon: String? = nil
    /// Seconds since 1970.
    var added: Double
    /// When it was read; nil while unread.
    var read: Double? = nil

    static let maxItems = 5000

    /// The item, if a saved session's copy can be used: a web page, a sane title and dates.
    var checked: ReadingItem? {
        guard Session.isValidID(id), AddressResolver.isWebURL(url), title.utf8.count <= 2048, added.isFinite, added >= 0, added < 1e11
        else { return nil }
        var item = self
        if let read, !(read.isFinite && read >= 0 && read < 1e11) { item.read = nil }
        return item
    }
}

extension BrowserState {
    var unreadCount: Int { readingList.reduce(0) { $0 + ($1.read == nil ? 1 : 0) } }

    func isInReadingList(_ url: String) -> Bool { readingList.contains { $0.url == url } }

    /// Adds the tab's page, unread, at the top; a page already there moves to the top unread again.
    func addToReadingList(_ tab: TabItem) {
        guard !isPrivate, AddressResolver.isWebURL(tab.url) else { return }
        readingList.removeAll { $0.url == tab.url }
        readingList.insert(ReadingItem(url: tab.url, title: String(tab.displayTitle.prefix(512)), favicon: tab.faviconURL?.absoluteString,
                                       added: Date().timeIntervalSince1970), at: 0)
        if readingList.count > ReadingItem.maxItems { readingList.removeLast(readingList.count - ReadingItem.maxItems) }
        changedReadingList()
    }

    func setRead(_ id: String, _ read: Bool) {
        guard let index = readingList.firstIndex(where: { $0.id == id }), (readingList[index].read != nil) != read else { return }
        readingList[index].read = read ? Date().timeIntervalSince1970 : nil
        changedReadingList()
    }

    func removeFromReadingList(_ ids: Set<String>) {
        readingList.removeAll { ids.contains($0.id) }
        changedReadingList()
    }

    /// The first window's state saves it and shares it with the others.
    private func changedReadingList() {
        shareChanges()
        scheduleSave()
    }
}
