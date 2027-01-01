/// Mac-style multiple selection of page thumbnails.
public enum PageSelection {
    /// The selection after a modified click. `anchor` is where a range starts, usually the open page;
    /// `available` holds the pages that can be selected. `extend` is Shift, `toggle` is ⌘.
    public static func clicked(_ page: PageIdentity, in selection: Set<PageIdentity>, anchor: PageIdentity,
                               available: [PageIdentity], extend: Bool, toggle: Bool) -> Set<PageIdentity> {
        guard available.contains(page) else { return selection }
        if extend, anchor.notebook == page.notebook {
            let numbers = min(anchor.page, page.page)...max(anchor.page, page.page)
            let range = Set(available.filter { $0.notebook == page.notebook && numbers.contains($0.page) })
            return toggle ? selection.union(range) : range
        }
        // The first addition keeps the page already open, as Finder keeps the highlighted item.
        if selection.isEmpty { return available.contains(anchor) ? [anchor, page] : [page] }
        return selection.symmetricDifference([page])
    }
}
