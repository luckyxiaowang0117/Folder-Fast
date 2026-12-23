import Foundation
import Combine

@MainActor
package final class FolderStore: ObservableObject {
    @Published package private(set) var folders: [FolderBookmark]
    @Published package private(set) var selectedID: UUID?
    package var preferences: BrowserPreferences { selected?.preferences ?? BrowserPreferences() }

    func update(_ value: BrowserPreferences) {
        guard let index = folders.firstIndex(where: { $0.id == selectedID }) else { return }
        folders[index].preferences = value
        save()
    }

    @Published package var searchScope: SearchScope {
        didSet { defaults.set(searchScope.rawValue, forKey: "searchScope") }
    }

    private let defaults: UserDefaults
    package var selected: FolderBookmark? { folders.first { $0.id == selectedID } }

    package init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        searchScope = SearchScope(rawValue: defaults.string(forKey: "searchScope") ?? "") ?? .all
        let decoded = defaults.data(forKey: "folders").flatMap {
            try? JSONDecoder().decode([FolderBookmark].self, from: $0)
        } ?? []
        let sorted = decoded.sorted { $0.sortOrder < $1.sortOrder }
        let legacySort = SortMode(rawValue: defaults.string(forKey: "sortMode") ?? "") ?? .modified
        folders = sorted.map { bookmark in
            guard bookmark.preferences == nil else { return bookmark }
            var upgraded = bookmark
            var options = BrowserPreferences()
            options.display = .list
            options.sort = legacySort
            upgraded.preferences = options
            upgraded.iconName = FolderBookmark.symbol(for: bookmark.name)
            return upgraded
        }
        let lastID = defaults.string(forKey: "selectedID").flatMap(UUID.init(uuidString:))
        selectedID = sorted.first { $0.id == lastID }?.id ?? sorted.first?.id
        if sorted.contains(where: { $0.preferences == nil }) { save() }
    }

    private func save() {
        for index in folders.indices where folders[index].sortOrder != index {
            folders[index].sortOrder = index
        }
        if let data = try? JSONEncoder().encode(folders) { defaults.set(data, forKey: "folders") }
    }

    package func select(_ id: UUID?) {
        selectedID = id
        defaults.set(id?.uuidString, forKey: "selectedID")
    }

    package func add(name: String, data: Data) {
        let folder = FolderBookmark(name: name, bookmarkData: data, sortOrder: folders.count)
        folders.append(folder)
        save()
        select(folder.id)
    }

    package func updateBookmark(_ id: UUID, data: Data) {
        guard let index = folders.firstIndex(where: { $0.id == id }) else { return }
        folders[index].bookmarkData = data
        save()
    }

    package func rename(_ id: UUID, to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let index = folders.firstIndex(where: { $0.id == id }) else { return }
        folders[index].name = trimmed
        save()
    }

    package func move(_ id: UUID, by offset: Int) {
        guard let index = folders.firstIndex(where: { $0.id == id }),
              folders.indices.contains(index + offset) else { return }
        let folder = folders.remove(at: index)
        folders.insert(folder, at: index + offset)
        save()
    }

    package func remove(_ id: UUID) {
        guard let index = folders.firstIndex(where: { $0.id == id }) else { return }
        folders.remove(at: index)
        if selectedID == id {
            select(folders.isEmpty ? nil : folders[min(index, folders.count - 1)].id)
        }
        save()
    }
}
