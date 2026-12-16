import AppKit
import SwiftUI

@MainActor
final class AppModel {
    static let shared = AppModel()

    let library: LibraryModel
    let viewer: ViewerModel

    private init() {
        let library = LibraryModel()
        let viewer = ViewerModel()
        self.library = library
        self.viewer = viewer
        library.onOpenPhoto = { [weak viewer] photo, photos in
            viewer?.open(photo: photo, in: photos)
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Support launching the executable directly with a folder or image path.
        let arguments = CommandLine.arguments.dropFirst().filter { !$0.hasPrefix("-") }
        if let path = arguments.first(where: { FileManager.default.fileExists(atPath: $0) }) {
            AppModel.shared.library.open(path: path)
        }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        AppModel.shared.library.open(urls: urls)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}

@main
struct PhotoViewerApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var library = AppModel.shared.library
    @StateObject private var viewer = AppModel.shared.viewer

    var body: some Scene {
        Window("Photo Viewer", id: "main") {
            ContentView()
                .environmentObject(library)
                .environmentObject(viewer)
                .frame(minWidth: 900, minHeight: 600)
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentMinSize)
        .defaultSize(width: 1240, height: 820)
        .commands {
            PhotoViewerCommands(library: library, viewer: viewer)
        }
    }
}

struct PhotoViewerCommands: Commands {
    @ObservedObject var library: LibraryModel
    @ObservedObject var viewer: ViewerModel

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("Open Folder…") {
                library.chooseFolder()
            }
            .keyboardShortcut("o", modifiers: .command)

            Button("Refresh") {
                library.reload()
            }
            .keyboardShortcut("r", modifiers: .command)
            .disabled(library.folderURL == nil)
        }

        CommandMenu("Photo") {
            Button(viewer.isSlideshowPlaying ? "Pause Slideshow" : "Start Slideshow") {
                viewer.toggleSlideshow()
            }
            .keyboardShortcut(.space, modifiers: [])
            .disabled(!viewer.isPresented || viewer.photos.isEmpty)

            Divider()

            Button("Previous Photo") {
                viewer.previous()
            }
            .keyboardShortcut(.leftArrow, modifiers: [])
            .disabled(!viewer.isPresented || viewer.photos.isEmpty)

            Button("Next Photo") {
                viewer.next()
            }
            .keyboardShortcut(.rightArrow, modifiers: [])
            .disabled(!viewer.isPresented || viewer.photos.isEmpty)

            Button("First Photo") {
                viewer.first()
            }
            .keyboardShortcut(.home, modifiers: [])
            .disabled(!viewer.isPresented || viewer.photos.isEmpty)

            Button("Last Photo") {
                viewer.last()
            }
            .keyboardShortcut(.end, modifiers: [])
            .disabled(!viewer.isPresented || viewer.photos.isEmpty)

            Divider()

            Button(viewer.showInfo ? "Hide Info" : "Show Info") {
                viewer.toggleInfo()
            }
            .keyboardShortcut("i", modifiers: [])
            .disabled(!viewer.isPresented || viewer.photos.isEmpty)

            Button("Zoom In") {
                viewer.zoomIn()
            }
            .keyboardShortcut("+", modifiers: [])
            .disabled(!viewer.isPresented || viewer.photos.isEmpty)

            Button("Zoom Out") {
                viewer.zoomOut()
            }
            .keyboardShortcut("-", modifiers: [])
            .disabled(!viewer.isPresented || viewer.photos.isEmpty)

            Button("Fit to Window") {
                viewer.resetZoom()
            }
            .keyboardShortcut("0", modifiers: [])
            .disabled(!viewer.isPresented || viewer.photos.isEmpty)

            Divider()

            Button(viewer.isFullScreen ? "Exit Full Screen" : "Enter Full Screen") {
                viewer.toggleFullScreen()
            }
            .disabled(!viewer.isPresented)

            Button("Back to Library") {
                viewer.close()
            }
            .disabled(!viewer.isPresented)
        }
    }
}
