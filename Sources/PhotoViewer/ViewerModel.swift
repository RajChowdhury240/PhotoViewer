import AppKit
import SwiftUI

/// Navigation, slideshow, zoom and chrome state for the full-window photo viewer.
@MainActor
final class ViewerModel: ObservableObject {
    @Published var isPresented: Bool = false
    @Published private(set) var photos: [Photo] = []
    @Published var currentIndex: Int = 0

    // Slideshow
    @Published var isSlideshowPlaying: Bool = false
    @Published var slideshowInterval: Double = 3.0 {
        didSet {
            if oldValue != slideshowInterval { slideshowSettingsChanged() }
        }
    }
    @Published var loopSlideshow: Bool = true
    @Published var shuffleSlideshow: Bool = false {
        didSet {
            if oldValue != shuffleSlideshow {
                shuffleVisited = [currentIndex]
                if isSlideshowPlaying { restartSlideshowTimer() }
            }
        }
    }

    static let intervalChoices: [Double] = [1, 2, 3, 5, 8, 10, 15, 20, 30]

    // Zoom / pan (driven by ZoomableImage with these bindings)
    @Published var zoomScale: CGFloat = 1
    @Published var panOffset: CGSize = .zero

    // Chrome
    @Published var showInfo: Bool = false
    @Published var controlsVisible: Bool = true
    @Published var isFullScreen: Bool = false

    static let minZoom: CGFloat = 1
    static let maxZoom: CGFloat = 8
    static let doubleClickZoom: CGFloat = 2.5

    private var slideshowTask: Task<Void, Never>?
    private var hideControlsTask: Task<Void, Never>?
    private var shuffleVisited: Set<Int> = []
    private var lastMouseActivity: Date = .distantPast
    private var pointerOverControls: Bool = false

    // MARK: Computed

    var currentPhoto: Photo? {
        guard photos.indices.contains(currentIndex) else { return nil }
        return photos[currentIndex]
    }

    var hasPrevious: Bool { photos.count > 1 }
    var hasNext: Bool { photos.count > 1 }
    var positionText: String {
        guard !photos.isEmpty else { return "" }
        return "\(currentIndex + 1) of \(photos.count)"
    }
    var zoomPercentText: String {
        "\(Int((zoomScale * 100).rounded()))%"
    }

    // MARK: Open / close / sync

    func open(photo: Photo, in photos: [Photo], startIndex: Int? = nil) {
        self.photos = photos
        if let startIndex, photos.indices.contains(startIndex) {
            currentIndex = startIndex
        } else if let index = photos.firstIndex(where: { $0.id == photo.id }) {
            currentIndex = index
        } else {
            self.photos = [photo]
            currentIndex = 0
        }

        stopSlideshow(showControls: true)
        resetZoom()
        shuffleVisited = [currentIndex]
        controlsVisible = true
        pointerOverControls = false
        isPresented = true
    }

    /// Keeps the viewer in sync if the underlying library changes (refresh, sort, etc.).
    func syncPhotos(_ newPhotos: [Photo]) {
        guard isPresented else {
            photos = newPhotos
            return
        }

        let currentID = currentPhoto?.id
        let previousIndex = currentIndex
        photos = newPhotos

        if newPhotos.isEmpty {
            close()
            return
        }

        if let currentID, let index = newPhotos.firstIndex(where: { $0.id == currentID }) {
            currentIndex = index
        } else {
            currentIndex = max(0, min(previousIndex, newPhotos.count - 1))
            resetZoom()
        }
        shuffleVisited = [currentIndex]
    }

    func close() {
        stopSlideshow(showControls: true)
        resetZoom()
        controlsVisible = true
        pointerOverControls = false
        isPresented = false

        if isFullScreen {
            exitFullScreen()
        }
    }

    // MARK: Navigation

    func goTo(_ index: Int) {
        guard photos.indices.contains(index) else { return }
        guard index != currentIndex else {
            resetZoom()
            return
        }
        currentIndex = index
        if shuffleSlideshow { shuffleVisited.insert(index) }
        resetZoom()
        if isSlideshowPlaying { restartSlideshowTimer() }
    }

    /// Manual next — wraps around at the end.
    func next() {
        guard !photos.isEmpty else { return }
        let nextIndex = (currentIndex + 1) % photos.count
        goTo(nextIndex)
    }

    /// Manual previous — wraps around at the start.
    func previous() {
        guard !photos.isEmpty else { return }
        let previousIndex = (currentIndex - 1 + photos.count) % photos.count
        goTo(previousIndex)
    }

    func first() {
        guard !photos.isEmpty else { return }
        goTo(0)
    }

    func last() {
        guard !photos.isEmpty else { return }
        goTo(photos.count - 1)
    }

    // MARK: Slideshow

    func toggleSlideshow() {
        if isSlideshowPlaying {
            pauseSlideshow()
        } else {
            startSlideshow()
        }
    }

    func startSlideshow() {
        guard !photos.isEmpty else { return }

        if photos.count > 1 {
            if shuffleSlideshow {
                shuffleVisited = [currentIndex]
            } else if !loopSlideshow && currentIndex == photos.count - 1 {
                // Don't start a non-looping slideshow already stuck on the last photo.
                goTo(0)
            }
        }

        isSlideshowPlaying = true
        lastMouseActivity = Date()
        pointerOverControls = false
        withAnimation(.easeOut(duration: 0.2)) { controlsVisible = true }
        restartSlideshowTimer()
        startHideCountdown()
    }

    func pauseSlideshow() {
        stopSlideshow(showControls: true)
    }

    private func stopSlideshow(showControls: Bool) {
        isSlideshowPlaying = false
        slideshowTask?.cancel()
        slideshowTask = nil
        hideControlsTask?.cancel()
        hideControlsTask = nil
        pointerOverControls = false
        if showControls { controlsVisible = true }
    }

    private func slideshowSettingsChanged() {
        if isSlideshowPlaying {
            restartSlideshowTimer()
        }
    }

    private func restartSlideshowTimer() {
        slideshowTask?.cancel()
        slideshowTask = nil
        guard isSlideshowPlaying else { return }

        let interval = max(0.25, slideshowInterval)
        slideshowTask = Task { [weak self] in
            while !Task.isCancelled {
                let nanoseconds = UInt64(interval * 1_000_000_000)
                do {
                    try await Task.sleep(nanoseconds: nanoseconds)
                } catch {
                    return
                }
                guard let self, !Task.isCancelled, self.isSlideshowPlaying else { return }
                self.slideshowAdvance()
            }
        }
    }

    private func slideshowAdvance() {
        guard photos.count > 1 else {
            // A single-photo slideshow has nowhere to go; keep playing if looping, otherwise stop.
            if !loopSlideshow { pauseSlideshow() }
            return
        }

        if shuffleSlideshow {
            var candidates = photos.indices.filter { !shuffleVisited.contains($0) && $0 != currentIndex }
            if candidates.isEmpty {
                if loopSlideshow {
                    shuffleVisited = [currentIndex]
                    candidates = photos.indices.filter { $0 != currentIndex }
                } else {
                    pauseSlideshow()
                    return
                }
            }
            guard let nextIndex = candidates.randomElement() else {
                pauseSlideshow()
                return
            }
            shuffleVisited.insert(nextIndex)
            goTo(nextIndex)
            return
        }

        if currentIndex + 1 < photos.count {
            goTo(currentIndex + 1)
        } else if loopSlideshow {
            goTo(0)
        } else {
            pauseSlideshow()
        }
    }

    // MARK: Controls visibility

    func noteMouseActivity() {
        lastMouseActivity = Date()
        if !controlsVisible {
            withAnimation(.easeOut(duration: 0.2)) { controlsVisible = true }
        }
        if isSlideshowPlaying, !showInfo, hideControlsTask == nil {
            startHideCountdown()
        }
    }

    func setPointerOverControls(_ hovering: Bool) {
        pointerOverControls = hovering
        lastMouseActivity = Date()
        if hovering && !controlsVisible {
            withAnimation(.easeOut(duration: 0.2)) { controlsVisible = true }
        }
        if isSlideshowPlaying, !showInfo, hideControlsTask == nil {
            startHideCountdown()
        }
    }

    private func startHideCountdown() {
        hideControlsTask?.cancel()
        hideControlsTask = nil
        guard isSlideshowPlaying, !showInfo else { return }

        lastMouseActivity = Date()
        hideControlsTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 200_000_000)
                guard let self, !Task.isCancelled else { return }
                guard self.isSlideshowPlaying, !self.showInfo else {
                    self.hideControlsTask = nil
                    return
                }
                if self.pointerOverControls {
                    self.lastMouseActivity = Date()
                    continue
                }
                if Date().timeIntervalSince(self.lastMouseActivity) >= 2.6 {
                    withAnimation(.easeInOut(duration: 0.3)) { self.controlsVisible = false }
                    self.hideControlsTask = nil
                    NSCursor.setHiddenUntilMouseMoves(true)
                    return
                }
            }
        }
    }

    // MARK: Info panel

    func toggleInfo() {
        showInfo.toggle()
        if showInfo {
            hideControlsTask?.cancel()
            hideControlsTask = nil
            withAnimation(.easeOut(duration: 0.2)) { controlsVisible = true }
        } else {
            startHideCountdown()
        }
    }

    // MARK: Zoom

    func zoomIn() {
        setZoom(zoomScale * 1.35)
    }

    func zoomOut() {
        setZoom(zoomScale / 1.35)
    }

    func resetZoom() {
        zoomScale = 1
        panOffset = .zero
    }

    func toggleDoubleClickZoom() {
        if zoomScale > 1.01 {
            withAnimation(.easeOut(duration: 0.2)) {
                zoomScale = 1
                panOffset = .zero
            }
        } else {
            withAnimation(.easeOut(duration: 0.2)) {
                zoomScale = Self.doubleClickZoom
                panOffset = .zero
            }
        }
    }

    private func setZoom(_ value: CGFloat) {
        let clamped = max(Self.minZoom, min(Self.maxZoom, value))
        withAnimation(.easeOut(duration: 0.15)) {
            zoomScale = clamped
        }
    }

    // MARK: Full screen

    func toggleFullScreen() {
        guard let window = NSApp.keyWindow ?? NSApp.mainWindow ?? NSApp.windows.first else { return }
        window.toggleFullScreen(nil)
    }

    func exitFullScreen() {
        guard let window = NSApp.keyWindow ?? NSApp.mainWindow ?? NSApp.windows.first else { return }
        if window.styleMask.contains(.fullScreen) {
            window.toggleFullScreen(nil)
        }
    }

    /// Esc exits full screen first, then returns to the library.
    func handleEscape() {
        if isFullScreen {
            exitFullScreen()
        } else {
            close()
        }
    }
}
