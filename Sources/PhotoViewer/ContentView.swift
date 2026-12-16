import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @EnvironmentObject private var library: LibraryModel
    @EnvironmentObject private var viewer: ViewerModel

    @State private var isDropTargeted = false
    @State private var window: NSWindow?

    var body: some View {
        ZStack {
            LibraryBackground()

            VStack(spacing: 0) {
                LibraryHeader()

                Divider()
                    .overlay(Color.primary.opacity(0.07))

                libraryContent
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                Divider()
                    .overlay(Color.primary.opacity(0.07))

                LibraryFooter()
            }
            .allowsHitTesting(!viewer.isPresented)
            .accessibilityHidden(viewer.isPresented)

            if viewer.isPresented {
                Viewer(viewer: viewer)
                    .transition(.opacity)
                    .zIndex(10)
            }

            if isDropTargeted {
                DropOverlay()
                    .transition(.opacity)
                    .zIndex(20)
            }
        }
        .frame(minWidth: 900, minHeight: 600)
        .ignoresSafeArea()
        .animation(.easeInOut(duration: 0.2), value: viewer.isPresented)
        .animation(.easeOut(duration: 0.15), value: isDropTargeted)
        .background(WindowAccessor { window in
            configure(window)
        })
        .background(KeyboardMonitor(handler: handleKeyDown))
        .onDrop(of: [UTType.fileURL.identifier], isTargeted: $isDropTargeted, perform: handleDrop)
        .onChange(of: library.includeSubfolders) { _ in
            if library.folderURL != nil {
                library.reload()
            }
        }
        .onChange(of: library.photos) { newPhotos in
            viewer.syncPhotos(newPhotos)
        }
        .onChange(of: viewer.isPresented) { presented in
            window?.isMovableByWindowBackground = !presented
            if presented {
                DispatchQueue.main.async {
                    window?.makeFirstResponder(nil)
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didEnterFullScreenNotification)) { notification in
            guard let noteWindow = notification.object as? NSWindow, noteWindow === window else { return }
            viewer.isFullScreen = true
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didExitFullScreenNotification)) { notification in
            guard let noteWindow = notification.object as? NSWindow, noteWindow === window else { return }
            viewer.isFullScreen = false
        }
        .alert(
            "Couldn’t Open",
            isPresented: Binding(
                get: { library.errorMessage != nil },
                set: { isPresented in
                    if !isPresented { library.errorMessage = nil }
                }
            )
        ) {
            Button("OK", role: .cancel) {
                library.errorMessage = nil
            }
        } message: {
            Text(library.errorMessage ?? "")
        }
    }

    // MARK: Main content

    @ViewBuilder
    private var libraryContent: some View {
        if library.folderURL == nil {
            EmptyLibraryView(isDropTargeted: isDropTargeted, onOpen: { library.chooseFolder() })
        } else if library.isLoading && library.allPhotos.isEmpty {
            LoadingLibraryView(folderName: library.folderName)
        } else if library.allPhotos.isEmpty {
            EmptyFolderView(
                folderName: library.folderName,
                includeSubfolders: library.includeSubfolders,
                onOpen: { library.chooseFolder() },
                onIncludeSubfolders: { library.includeSubfolders = true }
            )
        } else if library.photos.isEmpty {
            NoSearchResultsView(query: library.searchText, onClear: { library.clearSearch() })
        } else {
            PhotoGridView(thumbnailSize: CGFloat(library.thumbnailSize), onOpen: openPhoto)
        }
    }

    // MARK: Window

    private func configure(_ newWindow: NSWindow) {
        window = newWindow
        newWindow.title = "Photo Viewer"
        newWindow.titlebarAppearsTransparent = true
        newWindow.tabbingMode = .disallowed
        newWindow.backgroundColor = .windowBackgroundColor
        newWindow.isMovableByWindowBackground = !viewer.isPresented
        newWindow.collectionBehavior.insert(.fullScreenPrimary)
    }

    // MARK: Opening photos

    private func openPhoto(_ photo: Photo) {
        library.select(photo)
        window?.makeFirstResponder(nil)
        viewer.open(photo: photo, in: library.photos)
    }

    private func openSelectedPhoto() {
        if let selected = library.selectedPhoto {
            openPhoto(selected)
        } else if let first = library.photos.first {
            openPhoto(first)
        }
    }

    // MARK: Keyboard

    private func handleKeyDown(_ event: NSEvent) -> Bool {
        guard KeyEventFilter.shouldHandle(event) else { return false }
        return viewer.isPresented ? handleViewerKey(event) : handleLibraryKey(event)
    }

    private func handleLibraryKey(_ event: NSEvent) -> Bool {
        guard !library.photos.isEmpty else { return false }
        let columns = max(1, library.gridColumns)

        switch event.keyCode {
        case 123: // ←
            library.moveSelection(dx: -1, dy: 0, columns: columns)
            return true
        case 124: // →
            library.moveSelection(dx: 1, dy: 0, columns: columns)
            return true
        case 126: // ↑
            library.moveSelection(dx: 0, dy: -1, columns: columns)
            return true
        case 125: // ↓
            library.moveSelection(dx: 0, dy: 1, columns: columns)
            return true
        case 115: // Home
            library.selectFirst()
            return true
        case 119: // End
            library.selectLast()
            return true
        case 36, 76, 49: // Return, keypad Enter, Space
            openSelectedPhoto()
            return true
        default:
            return false
        }
    }

    private func handleViewerKey(_ event: NSEvent) -> Bool {
        let code = event.keyCode
        switch code {
        case 123, 126, 116: // ←, ↑, Page Up
            viewer.previous()
            return true
        case 124, 125, 121: // →, ↓, Page Down
            viewer.next()
            return true
        case 115: // Home
            viewer.first()
            return true
        case 119: // End
            viewer.last()
            return true
        case 49: // Space
            viewer.toggleSlideshow()
            return true
        case 53: // Esc
            viewer.handleEscape()
            return true
        case 36, 76: // Return / keypad Enter — swallow to avoid beeps
            return true
        case 24, 69: // = / + and keypad +
            viewer.zoomIn()
            return true
        case 27, 78: // - and keypad -
            viewer.zoomOut()
            return true
        case 29, 82: // 0 and keypad 0
            viewer.resetZoom()
            return true
        default:
            break
        }

        let characters = (event.charactersIgnoringModifiers ?? "").lowercased()
        switch characters {
        case "s":
            viewer.toggleSlideshow()
            return true
        case "f":
            viewer.toggleFullScreen()
            return true
        case "i":
            viewer.toggleInfo()
            return true
        default:
            return false
        }
    }

    // MARK: Drag & drop

    private func handleDrop(providers: [NSItemProvider]) -> Bool {
        let typeIdentifier = UTType.fileURL.identifier
        let matching = providers.filter { $0.hasItemConformingToTypeIdentifier(typeIdentifier) }
        guard !matching.isEmpty else { return false }

        let group = DispatchGroup()
        let lock = NSLock()
        var collected: [URL] = []

        for provider in matching {
            group.enter()
            provider.loadItem(forTypeIdentifier: typeIdentifier, options: nil) { item, _ in
                var resolved: URL?
                if let data = item as? Data {
                    resolved = URL(dataRepresentation: data, relativeTo: nil)
                } else if let url = item as? URL {
                    resolved = url
                } else if let string = item as? String {
                    resolved = URL(string: string)
                }
                if let resolved {
                    lock.lock()
                    collected.append(resolved)
                    lock.unlock()
                }
                group.leave()
            }
        }

        group.notify(queue: .main) {
            lock.lock()
            let urls = collected
            lock.unlock()
            guard !urls.isEmpty else { return }
            Task { @MainActor in
                library.open(urls: urls)
            }
        }

        return true
    }
}

// MARK: - Header

private struct LibraryHeader: View {
    @EnvironmentObject private var library: LibraryModel

    var body: some View {
        HStack(spacing: 14) {
            appMark

            VStack(alignment: .leading, spacing: 2) {
                Text(library.folderURL == nil ? "Photo Viewer" : library.folderName)
                    .font(.system(size: 15, weight: .semibold))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(subtitle)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .frame(maxWidth: 260, alignment: .leading)

            Spacer(minLength: 6)

            SearchField(text: $library.searchText, enabled: library.folderURL != nil)
                .frame(width: 196)

            SortMenu(selection: $library.sortOption)
                .fixedSize()

            RefreshButton()
            OpenFolderButton()
        }
        .padding(.leading, 84)
        .padding(.trailing, 20)
        .frame(height: 60)
        .background(.bar)
    }

    private var appMark: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [Color(red: 0.25, green: 0.52, blue: 1.0), Color(red: 0.54, green: 0.34, blue: 0.95)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            Image(systemName: "photo.on.rectangle.angled")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.white)
        }
        .frame(width: 32, height: 32)
        .shadow(color: Color.accentColor.opacity(0.28), radius: 6, x: 0, y: 2)
        .accessibilityHidden(true)
    }

    private var subtitle: String {
        guard let folder = library.folderURL else {
            return "Open a folder to start browsing"
        }
        if library.isLoading && library.allPhotos.isEmpty {
            return "Scanning folder…"
        }
        let count = library.allPhotos.count
        let noun = count == 1 ? "photo" : "photos"
        return "\(count) \(noun) · \(Self.abbreviatedPath(folder))"
    }

    private static func abbreviatedPath(_ url: URL) -> String {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let path = url.path
        if path == home { return "~" }
        if path.hasPrefix(home + "/") {
            return "~" + path.dropFirst(home.count)
        }
        return path
    }
}

private struct OpenFolderButton: View {
    @EnvironmentObject private var library: LibraryModel
    @State private var hovering = false

    var body: some View {
        Button(action: { library.chooseFolder() }) {
            HStack(spacing: 6) {
                Image(systemName: "folder")
                    .font(.system(size: 12, weight: .semibold))
                Text("Open Folder")
                    .font(.system(size: 12.5, weight: .semibold))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 12)
            .frame(height: 30)
            .background(
                Color.accentColor.opacity(hovering ? 0.86 : 1),
                in: RoundedRectangle(cornerRadius: 8, style: .continuous)
            )
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .help("Open a folder (⌘O)")
        .onHover { hovering = $0 }
    }
}

private struct RefreshButton: View {
    @EnvironmentObject private var library: LibraryModel
    @State private var hovering = false

    var body: some View {
        Button(action: { library.reload() }) {
            Group {
                if library.isLoading {
                    ProgressView()
                        .controlSize(.small)
                } else {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color.primary.opacity(0.82))
                }
            }
            .frame(width: 30, height: 30)
            .background(
                Color.primary.opacity(hovering ? 0.1 : 0.055),
                in: RoundedRectangle(cornerRadius: 8, style: .continuous)
            )
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(library.folderURL == nil || library.isLoading)
        .opacity(library.folderURL == nil ? 0.45 : 1)
        .help("Refresh folder (⌘R)")
        .accessibilityLabel(Text("Refresh folder"))
        .onHover { hovering = $0 }
    }
}

private struct SearchField: View {
    @Binding var text: String
    let enabled: Bool
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.secondary)

            TextField("Search photos", text: $text)
                .textFieldStyle(.plain)
                .font(.system(size: 12.5))
                .focused($focused)
                .disabled(!enabled)
                .onSubmit {
                    focused = false
                    NSApp.keyWindow?.makeFirstResponder(nil)
                }

            if !text.isEmpty {
                Button(action: { text = "" }) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help("Clear search")
                .accessibilityLabel(Text("Clear search"))
            }
        }
        .padding(.horizontal, 9)
        .frame(height: 30)
        .background(
            Color.primary.opacity(0.055),
            in: RoundedRectangle(cornerRadius: 8, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(
                    focused ? Color.accentColor.opacity(0.85) : Color.primary.opacity(0.08),
                    lineWidth: focused ? 1.5 : 1
                )
        }
        .opacity(enabled ? 1 : 0.55)
        .onExitCommand {
            if !text.isEmpty {
                text = ""
            } else {
                focused = false
                NSApp.keyWindow?.makeFirstResponder(nil)
            }
        }
    }
}

private struct SortMenu: View {
    @Binding var selection: LibrarySortOption
    @State private var hovering = false

    var body: some View {
        Menu {
            ForEach(LibrarySortOption.allCases) { option in
                Button {
                    selection = option
                } label: {
                    if selection == option {
                        Label(option.label, systemImage: "checkmark")
                    } else {
                        Label(option.label, systemImage: option.systemImage)
                    }
                }
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "arrow.up.arrow.down")
                    .font(.system(size: 11, weight: .semibold))
                Text(selection.label)
                    .font(.system(size: 12, weight: .medium))
                    .lineLimit(1)
                Image(systemName: "chevron.down")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(.secondary)
            }
            .foregroundStyle(Color.primary.opacity(0.84))
            .padding(.horizontal, 10)
            .frame(height: 30)
            .background(
                Color.primary.opacity(hovering ? 0.1 : 0.055),
                in: RoundedRectangle(cornerRadius: 8, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.07), lineWidth: 1)
            }
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Sort photos")
        .accessibilityLabel(Text("Sort photos by \(selection.label)"))
        .onHover { hovering = $0 }
    }
}

// MARK: - Empty / loading states

private struct EmptyLibraryView: View {
    let isDropTargeted: Bool
    let onOpen: () -> Void

    private let formats = ["JPEG", "PNG", "HEIC", "TIFF", "GIF", "WebP", "RAW"]

    var body: some View {
        VStack(spacing: 18) {
            ZStack {
                Circle()
                    .fill(
                        LinearGradient(
                            colors: [Color(red: 0.27, green: 0.52, blue: 1.0), Color(red: 0.55, green: 0.34, blue: 0.95)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 82, height: 82)
                    .shadow(color: Color.accentColor.opacity(0.32), radius: 18, x: 0, y: 8)

                Image(systemName: "photo.stack")
                    .font(.system(size: 34, weight: .medium))
                    .foregroundStyle(.white)
            }
            .accessibilityHidden(true)

            VStack(spacing: 7) {
                Text("All your photos, one folder away.")
                    .font(.system(size: 26, weight: .bold, design: .rounded))
                    .foregroundStyle(.primary)
                    .multilineTextAlignment(.center)

                Text("Open a folder to see every picture in one place. Double-click any photo for the full viewer with slideshow, zoom and info.")
                    .font(.system(size: 13.5))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .lineSpacing(2)
                    .frame(maxWidth: 460)
            }

            Button(action: onOpen) {
                Label("Open Folder…", systemImage: "folder")
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .help("Choose a folder of photos (⌘O)")

            Text("or drag a folder — or a single photo — anywhere into this window")
                .font(.system(size: 11.5))
                .foregroundStyle(.tertiary)

            HStack(spacing: 6) {
                ForEach(formats, id: \.self) { format in
                    Text(format)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.primary.opacity(0.06), in: Capsule())
                }
            }
            .accessibilityLabel(Text("Supported formats include JPEG, PNG, HEIC, TIFF, GIF, WebP and camera RAW"))
        }
        .padding(26)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .fill(Color.primary.opacity(isDropTargeted ? 0.065 : 0.028))
                .overlay {
                    RoundedRectangle(cornerRadius: 26, style: .continuous)
                        .strokeBorder(
                            isDropTargeted ? Color.accentColor : Color.primary.opacity(0.14),
                            style: StrokeStyle(
                                lineWidth: isDropTargeted ? 2.5 : 1.5,
                                dash: isDropTargeted ? [] : [8, 7]
                            )
                        )
                }
        }
        .padding(24)
        .animation(.easeOut(duration: 0.16), value: isDropTargeted)
    }
}

private struct LoadingLibraryView: View {
    let folderName: String

    var body: some View {
        VStack(spacing: 14) {
            ProgressView()
                .controlSize(.large)
            Text("Loading photos…")
                .font(.system(size: 14, weight: .semibold))
            Text(folderName)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
        }
    }
}

private struct EmptyFolderView: View {
    let folderName: String
    let includeSubfolders: Bool
    let onOpen: () -> Void
    let onIncludeSubfolders: () -> Void

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "folder.badge.questionmark")
                .font(.system(size: 48, weight: .light))
                .foregroundStyle(.secondary)

            VStack(spacing: 6) {
                Text("No Photos in “\(folderName)”")
                    .font(.system(size: 20, weight: .semibold))
                    .multilineTextAlignment(.center)
                Text(includeSubfolders
                     ? "No supported image files were found here or in any subfolder."
                     : "No supported image files were found in this folder. Try including subfolders or choose another folder.")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 430)
            }

            HStack(spacing: 10) {
                Button("Open Another Folder…", action: onOpen)
                    .buttonStyle(.borderedProminent)
                if !includeSubfolders {
                    Button("Include Subfolders", action: onIncludeSubfolders)
                        .buttonStyle(.bordered)
                }
            }
        }
        .padding(32)
    }
}

private struct NoSearchResultsView: View {
    let query: String
    let onClear: () -> Void

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 40, weight: .light))
                .foregroundStyle(.secondary)
            Text("No Photos Match “\(query)”")
                .font(.system(size: 19, weight: .semibold))
                .multilineTextAlignment(.center)
            Text("Try a different file name, or clear the search to see everything again.")
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button("Clear Search", action: onClear)
                .buttonStyle(.borderedProminent)
        }
        .padding(32)
    }
}

// MARK: - Footer

private struct LibraryFooter: View {
    @EnvironmentObject private var library: LibraryModel

    var body: some View {
        HStack(spacing: 14) {
            HStack(spacing: 6) {
                Image(systemName: "photo.on.rectangle")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                Text(statusText)
                    .font(.system(size: 11.5, weight: .medium).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                if let selected = library.selectedPhoto {
                    Text("·")
                        .foregroundStyle(.tertiary)
                    Text(selected.name)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }

            Spacer(minLength: 8)

            Toggle(isOn: $library.includeSubfolders) {
                Text("Include Subfolders")
                    .font(.system(size: 11.5, weight: .medium))
            }
            .toggleStyle(.checkbox)
            .controlSize(.small)
            .disabled(library.folderURL == nil)
            .help("Also show photos inside subfolders")
            .accessibilityLabel(Text("Include subfolders"))

            Divider()
                .frame(height: 16)

            HStack(spacing: 7) {
                Image(systemName: "square.grid.3x3")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                Slider(value: $library.thumbnailSize, in: 120...300)
                    .frame(width: 128)
                    .controlSize(.small)
                    .disabled(library.folderURL == nil)
                Image(systemName: "square.grid.2x2")
                    .font(.system(size: 14))
                    .foregroundStyle(.secondary)
            }
            .help("Thumbnail size")
            .accessibilityLabel(Text("Thumbnail size"))
        }
        .padding(.horizontal, 20)
        .frame(height: 38)
        .background(.bar)
    }

    private var statusText: String {
        if library.folderURL == nil { return "No folder open" }
        if library.isLoading && library.allPhotos.isEmpty { return "Loading photos…" }
        if library.allPhotos.isEmpty { return "No photos" }

        let total = library.allPhotos.count
        let noun = total == 1 ? "photo" : "photos"
        let query = library.searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        var text = query.isEmpty ? "\(total) \(noun)" : "\(library.photos.count) of \(total) \(noun)"
        if library.isLoading {
            text += " · Refreshing…"
        }
        return text
    }
}

// MARK: - Drop overlay & helpers

private struct DropOverlay: View {
    var body: some View {
        ZStack {
            Color.black.opacity(0.3)
                .ignoresSafeArea()

            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 3, dash: [10, 8]))
                .padding(14)

            VStack(spacing: 10) {
                Image(systemName: "square.and.arrow.down.on.square")
                    .font(.system(size: 38, weight: .medium))
                    .foregroundStyle(Color.accentColor)
                Text("Drop to Open")
                    .font(.system(size: 22, weight: .bold, design: .rounded))
                Text("Folders open as a photo library · photos open in the viewer")
                    .font(.system(size: 12.5))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 30)
            .padding(.vertical, 24)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
            }
            .shadow(color: .black.opacity(0.3), radius: 24, x: 0, y: 12)
        }
        .allowsHitTesting(false)
    }
}

private struct LibraryBackground: View {
    var body: some View {
        ZStack {
            Color(nsColor: .windowBackgroundColor)
            LinearGradient(
                colors: [
                    Color.accentColor.opacity(0.07),
                    Color.clear,
                    Color.primary.opacity(0.025)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
        .ignoresSafeArea()
    }
}

private struct WindowAccessor: NSViewRepresentable {
    let onWindow: (NSWindow) -> Void

    func makeNSView(context: Context) -> WindowReaderView {
        let view = WindowReaderView()
        view.onWindow = onWindow
        return view
    }

    func updateNSView(_ nsView: WindowReaderView, context: Context) {
        nsView.onWindow = onWindow
    }

    final class WindowReaderView: NSView {
        var onWindow: ((NSWindow) -> Void)?
        private var reported = false

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard window != nil else {
                reported = false
                return
            }
            guard !reported else { return }
            reported = true
            DispatchQueue.main.async { [weak self] in
                guard let self, let window = self.window else { return }
                self.onWindow?(window)
            }
        }
    }
}
