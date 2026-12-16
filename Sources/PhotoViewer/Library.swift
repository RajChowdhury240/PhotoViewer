import AppKit
import Foundation

// MARK: - Photo model

struct Photo: Identifiable, Hashable {
    let url: URL
    let name: String
    let fileSize: Int64
    let createdDate: Date?
    let modifiedDate: Date?

    var id: String { url.path }
}

extension URL {
    /// A stable, comparable file URL (resolves `..`, `~`-free symlinks such as /tmp → /private/tmp).
    var canonicalFileURL: URL {
        standardizedFileURL.resolvingSymlinksInPath()
    }
}

// MARK: - Sorting

enum LibrarySortOption: String, CaseIterable, Identifiable {
    case name
    case dateModified
    case dateCreated
    case fileSize

    var id: String { rawValue }

    var label: String {
        switch self {
        case .name: return "Name"
        case .dateModified: return "Date Modified"
        case .dateCreated: return "Date Created"
        case .fileSize: return "File Size"
        }
    }

    var systemImage: String {
        switch self {
        case .name: return "textformat"
        case .dateModified: return "clock"
        case .dateCreated: return "calendar"
        case .fileSize: return "internaldrive"
        }
    }
}

// MARK: - Folder scanning

enum LibraryError: LocalizedError {
    case notAFolder(String)
    case unreadable(String)

    var errorDescription: String? {
        switch self {
        case .notAFolder(let name):
            return "“\(name)” isn’t a folder that can be opened."
        case .unreadable(let name):
            return "Photo Viewer couldn’t read “\(name)”. Check that you have permission to open it."
        }
    }
}

enum LibraryScanner {
    static let supportedExtensions: Set<String> = [
        // Common photo formats
        "jpg", "jpeg", "jpe", "jfif", "pjpeg", "pjp",
        "png", "gif", "bmp", "tif", "tiff", "heic", "heif", "webp", "avif",
        "jp2", "j2k", "jpf", "jpx", "ico", "icns", "psd", "exr", "hdr",
        // Camera RAW formats supported by ImageIO
        "dng", "cr2", "cr3", "nef", "nrw", "arw", "srf", "sr2", "raf",
        "rw2", "orf", "pef", "srw", "raw", "3fr", "erf", "kdc", "mef",
        "mos", "mrw", "x3f"
    ]

    static func isSupportedImage(_ url: URL) -> Bool {
        supportedExtensions.contains(url.pathExtension.lowercased())
    }

    static func scan(folder: URL, includeSubfolders: Bool) throws -> [Photo] {
        let fileManager = FileManager.default
        var isDirectory: ObjCBool = false
        guard fileManager.fileExists(atPath: folder.path, isDirectory: &isDirectory), isDirectory.boolValue else {
            throw LibraryError.notAFolder(folder.lastPathComponent)
        }

        let keys: Set<URLResourceKey> = [
            .isRegularFileKey, .isDirectoryKey, .isHiddenKey, .isPackageKey,
            .isSymbolicLinkKey, .contentModificationDateKey, .creationDateKey,
            .fileSizeKey
        ]

        var photos: [Photo] = []

        if includeSubfolders {
            let enumerator: FileManager.DirectoryEnumerator
            do {
                guard let created = fileManager.enumerator(
                    at: folder,
                    includingPropertiesForKeys: Array(keys),
                    options: [.skipsHiddenFiles, .skipsPackageDescendants],
                    errorHandler: { _, _ in true }
                ) else {
                    throw LibraryError.unreadable(folder.lastPathComponent)
                }
                enumerator = created
            }

            for case let url as URL in enumerator {
                if let photo = makePhoto(for: url, keys: keys) {
                    photos.append(photo)
                }
            }
        } else {
            let contents: [URL]
            do {
                contents = try fileManager.contentsOfDirectory(
                    at: folder,
                    includingPropertiesForKeys: Array(keys),
                    options: [.skipsHiddenFiles]
                )
            } catch {
                throw LibraryError.unreadable(folder.lastPathComponent)
            }

            for url in contents where !url.lastPathComponent.hasPrefix(".") {
                if let photo = makePhoto(for: url, keys: keys) {
                    photos.append(photo)
                }
            }
        }

        return photos
    }

    private static func makePhoto(for url: URL, keys: Set<URLResourceKey>) -> Photo? {
        guard isSupportedImage(url) else { return nil }
        guard let values = try? url.resourceValues(forKeys: keys) else { return nil }
        guard values.isRegularFile == true, values.isDirectory != true, values.isPackage != true else { return nil }
        guard values.isHidden != true, !url.lastPathComponent.hasPrefix(".") else { return nil }

        let modified = values.contentModificationDate
        let created = values.creationDate ?? modified
        return Photo(
            url: url.canonicalFileURL,
            name: url.lastPathComponent,
            fileSize: Int64(values.fileSize ?? 0),
            createdDate: created,
            modifiedDate: modified
        )
    }
}

// MARK: - Library model

@MainActor
final class LibraryModel: ObservableObject {
    @Published private(set) var folderURL: URL?

    @Published private(set) var allPhotos: [Photo] = [] {
        didSet { rebuildVisiblePhotos() }
    }

    @Published var searchText: String = "" {
        didSet {
            if oldValue != searchText { rebuildVisiblePhotos() }
        }
    }

    @Published var sortOption: LibrarySortOption = .name {
        didSet {
            if oldValue != sortOption { rebuildVisiblePhotos() }
        }
    }

    @Published var includeSubfolders: Bool = false
    @Published var thumbnailSize: Double = 180

    /// Photos after applying search and sort. This is what the grid and viewer display.
    @Published private(set) var photos: [Photo] = []

    @Published var selectedPhotoID: Photo.ID?
    /// Set when keyboard navigation should scroll a cell into view.
    @Published var scrollTarget: Photo.ID?

    @Published private(set) var isLoading: Bool = false
    @Published var errorMessage: String?

    /// Kept in sync by PhotoGridView (not published; only used for arrow-key movement).
    var gridColumns: Int = 4

    /// Wired up by the app so opening a dropped image can present the viewer.
    var onOpenPhoto: ((Photo, [Photo]) -> Void)?

    private var scanTask: Task<Void, Never>?
    private var scanGeneration: Int = 0

    var folderName: String {
        folderURL?.lastPathComponent ?? "No Folder Open"
    }

    // MARK: Loading

    func chooseFolder() {
        let panel = NSOpenPanel()
        panel.title = "Open Photo Folder"
        panel.message = "Choose a folder to browse its photos."
        panel.prompt = "Open"
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = false
        panel.resolvesAliases = true
        panel.showsHiddenFiles = false
        if let folderURL {
            panel.directoryURL = folderURL
        }
        if panel.runModal() == .OK, let url = panel.url {
            loadFolder(url)
        }
    }

    func reload() {
        guard let folderURL else { return }
        loadFolder(folderURL)
    }

    func loadFolder(
        _ url: URL,
        openPhoto: URL? = nil,
        completion: (([Photo]) -> Void)? = nil
    ) {
        let folder = url.canonicalFileURL
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: folder.path, isDirectory: &isDirectory), isDirectory.boolValue else {
            errorMessage = LibraryError.notAFolder(url.lastPathComponent).errorDescription
            return
        }

        scanTask?.cancel()
        scanGeneration += 1
        let generation = scanGeneration

        let changedFolder = folderURL != folder
        if changedFolder {
            searchText = ""
            selectedPhotoID = nil
            scrollTarget = nil
            allPhotos = []
            photos = []
        }

        folderURL = folder
        isLoading = true
        errorMessage = nil

        let recursive = includeSubfolders
        scanTask = Task { [weak self] in
            let result: Result<[Photo], Error> = await Task.detached(priority: .userInitiated) {
                Result { try LibraryScanner.scan(folder: folder, includeSubfolders: recursive) }
            }.value

            guard let self, !Task.isCancelled, generation == self.scanGeneration else { return }
            self.scanTask = nil

            switch result {
            case .success(let scanned):
                self.allPhotos = scanned
                self.isLoading = false
                completion?(self.photos)
            case .failure(let error):
                self.allPhotos = []
                self.isLoading = false
                self.errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            }
        }
    }

    /// Handles folders and image files dropped on the window or sent by Finder / `open`.
    func open(urls: [URL]) {
        let fileManager = FileManager.default
        let existing = urls.filter { fileManager.fileExists(atPath: $0.path) }
        guard !existing.isEmpty else {
            errorMessage = "That item couldn’t be found."
            return
        }

        var isDirectory: ObjCBool = false
        if let folder = existing.first(where: {
            fileManager.fileExists(atPath: $0.path, isDirectory: &isDirectory) && isDirectory.boolValue
        }) {
            loadFolder(folder)
            return
        }

        if let image = existing.first(where: { LibraryScanner.isSupportedImage($0) }) {
            let target = image.canonicalFileURL
            // Make sure the dropped photo itself isn't hidden by an old search.
            searchText = ""
            loadFolder(target.deletingLastPathComponent(), openPhoto: target) { [weak self] photos in
                guard let self else { return }
                if let photo = photos.first(where: { $0.url == target }) {
                    self.selectedPhotoID = photo.id
                    self.onOpenPhoto?(photo, photos)
                }
            }
            return
        }

        errorMessage = "Photo Viewer can’t open that item. Choose a folder of images, or drop a photo instead."
    }

    func open(path: String) {
        let expanded = (path as NSString).expandingTildeInPath
        open(urls: [URL(fileURLWithPath: expanded)])
    }

    // MARK: Filtering & sorting

    private func rebuildVisiblePhotos() {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        var result = allPhotos
        if !query.isEmpty {
            result = result.filter { $0.name.localizedCaseInsensitiveContains(query) }
        }
        result.sort(by: areInIncreasingOrder)
        photos = result

        if let selectedPhotoID, !result.contains(where: { $0.id == selectedPhotoID }) {
            self.selectedPhotoID = nil
        }
        if let scrollTarget, !result.contains(where: { $0.id == scrollTarget }) {
            self.scrollTarget = nil
        }
    }

    private func areInIncreasingOrder(_ a: Photo, _ b: Photo) -> Bool {
        switch sortOption {
        case .name:
            let order = a.name.localizedStandardCompare(b.name)
            if order != .orderedSame { return order == .orderedAscending }
        case .dateModified:
            let left = a.modifiedDate ?? .distantPast
            let right = b.modifiedDate ?? .distantPast
            if left != right { return left > right }
        case .dateCreated:
            let left = a.createdDate ?? .distantPast
            let right = b.createdDate ?? .distantPast
            if left != right { return left > right }
        case .fileSize:
            if a.fileSize != b.fileSize { return a.fileSize > b.fileSize }
        }
        let order = a.name.localizedStandardCompare(b.name)
        if order != .orderedSame { return order == .orderedAscending }
        return a.url.path < b.url.path
    }

    // MARK: Selection

    func clearSearch() {
        searchText = ""
    }

    var selectedPhoto: Photo? {
        guard let selectedPhotoID else { return nil }
        return photos.first(where: { $0.id == selectedPhotoID })
    }

    func select(_ photo: Photo, scroll: Bool = false) {
        selectedPhotoID = photo.id
        if scroll { scrollTarget = photo.id }
    }

    func selectFirst(scroll: Bool = true) {
        guard let first = photos.first else { return }
        selectedPhotoID = first.id
        if scroll { scrollTarget = first.id }
    }

    func selectLast(scroll: Bool = true) {
        guard let last = photos.last else { return }
        selectedPhotoID = last.id
        if scroll { scrollTarget = last.id }
    }

    /// Moves the grid selection with arrow keys. `columns` is the current column count.
    func moveSelection(dx: Int, dy: Int, columns: Int) {
        let list = photos
        guard !list.isEmpty else { return }
        let cols = max(1, columns)

        guard let selectedPhotoID, let index = list.firstIndex(where: { $0.id == selectedPhotoID }) else {
            selectFirst()
            return
        }

        var target = index
        if dx != 0 {
            target = max(0, min(list.count - 1, index + dx))
        } else if dy != 0 {
            let row = index / cols
            let column = index % cols
            let lastRow = (list.count - 1) / cols
            let newRow = max(0, min(lastRow, row + dy))
            if newRow != row {
                target = min(newRow * cols + column, list.count - 1)
            }
        }

        if target != index {
            let photo = list[target]
            self.selectedPhotoID = photo.id
            self.scrollTarget = photo.id
        }
    }
}
