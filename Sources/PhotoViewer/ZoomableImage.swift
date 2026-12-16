import AppKit
import SwiftUI

/// The photo canvas: async full-size loading, pinch / drag / double-click zoom and pan.
struct ZoomableImage: View {
    let photo: Photo
    @Binding var zoomScale: CGFloat
    @Binding var panOffset: CGSize
    let onDoubleClick: () -> Void

    @State private var image: NSImage?
    @State private var isLoading: Bool
    @State private var isPlaceholder: Bool
    @State private var loadFailed: Bool = false
    @State private var dragStartOffset: CGSize?
    @State private var magnificationStartScale: CGFloat?

    init(
        photo: Photo,
        zoomScale: Binding<CGFloat>,
        panOffset: Binding<CGSize>,
        onDoubleClick: @escaping () -> Void
    ) {
        self.photo = photo
        _zoomScale = zoomScale
        _panOffset = panOffset
        self.onDoubleClick = onDoubleClick

        let cachedFull = ImageStore.shared.cachedFullImage(for: photo.url)
        let cachedThumb = cachedFull == nil ? ImageStore.shared.cachedThumbnail(for: photo.url) : nil
        let initialImage = cachedFull ?? cachedThumb
        _image = State(initialValue: initialImage)
        _isLoading = State(initialValue: cachedFull == nil)
        _isPlaceholder = State(initialValue: cachedFull == nil && cachedThumb != nil)
    }

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                if let image {
                    imageLayer(image, container: proxy.size)
                        .blur(radius: isPlaceholder ? 12 : 0)
                        .opacity(isPlaceholder ? 0.65 : 1)
                        .animation(.easeOut(duration: 0.25), value: isPlaceholder)

                    if isLoading && isPlaceholder {
                        ProgressView()
                            .controlSize(.regular)
                            .tint(.white)
                            .padding(16)
                            .background(.ultraThinMaterial, in: Circle())
                            .environment(\.colorScheme, .dark)
                    }
                } else if isLoading {
                    VStack(spacing: 14) {
                        ProgressView()
                            .controlSize(.regular)
                            .tint(.white.opacity(0.9))
                        Text("Loading photo…")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.white.opacity(0.65))
                    }
                } else {
                    errorView
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .clipped()
            .contentShape(Rectangle())
            .onAppear {
                clampPan(in: proxy.size)
            }
            .onChange(of: zoomScale) { _ in
                clampPan(in: proxy.size)
            }
            .onChange(of: proxy.size) { _ in
                clampPan(in: proxy.size)
            }
        }
        .task(id: photo.url) {
            await loadImage()
        }
    }

    @ViewBuilder
    private func imageLayer(_ image: NSImage, container: CGSize) -> some View {
        let fitted = fittedSize(for: image.size, in: container)

        Image(nsImage: image)
            .resizable()
            .interpolation(.high)
            .aspectRatio(contentMode: .fit)
            .frame(width: container.width, height: container.height)
            .scaleEffect(zoomScale)
            .offset(panOffset)
            .contentShape(Rectangle())
            .onTapGesture(count: 2) {
                onDoubleClick()
            }
            .gesture(dragGesture(container: container, fitted: fitted))
            .simultaneousGesture(magnificationGesture)
            .accessibilityLabel(photo.name)
            .accessibilityHint("Pinch or press plus and minus to zoom. Drag to pan.")
    }

    private var errorView: some View {
        VStack(spacing: 14) {
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 38, weight: .light))
                .foregroundStyle(.white.opacity(0.55))
            Text("Couldn’t Load Photo")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(.white.opacity(0.9))
            Text(photo.name)
                .font(.system(size: 12))
                .foregroundStyle(.white.opacity(0.55))
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 40)
            Text("The file may be damaged or use an unsupported format.")
                .font(.system(size: 12))
                .foregroundStyle(.white.opacity(0.45))
        }
    }

    // MARK: Loading

    private func loadImage() async {
        if let cached = ImageStore.shared.cachedFullImage(for: photo.url) {
            withAnimation(.easeOut(duration: 0.2)) {
                image = cached
                isPlaceholder = false
                isLoading = false
                loadFailed = false
            }
            return
        }

        if image == nil {
            isLoading = true
            loadFailed = false
        }

        let loaded = await ImageStore.shared.fullImage(for: photo.url)
        guard !Task.isCancelled else { return }

        if let loaded {
            withAnimation(.easeOut(duration: 0.22)) {
                image = loaded
                isPlaceholder = false
                isLoading = false
                loadFailed = false
            }
        } else {
            isLoading = false
            if image == nil {
                loadFailed = true
            }
        }
    }

    // MARK: Geometry

    private func fittedSize(for imageSize: CGSize, in container: CGSize) -> CGSize {
        guard imageSize.width > 0, imageSize.height > 0, container.width > 0, container.height > 0 else {
            return .zero
        }
        let scale = min(container.width / imageSize.width, container.height / imageSize.height)
        return CGSize(width: imageSize.width * scale, height: imageSize.height * scale)
    }

    private func clampedPan(_ proposed: CGSize, container: CGSize, fitted: CGSize, zoom: CGFloat) -> CGSize {
        guard fitted.width > 0, fitted.height > 0 else { return .zero }
        let scaledWidth = fitted.width * zoom
        let scaledHeight = fitted.height * zoom
        let maxX = max(0, (scaledWidth - container.width) / 2)
        let maxY = max(0, (scaledHeight - container.height) / 2)
        return CGSize(
            width: max(-maxX, min(maxX, proposed.width)),
            height: max(-maxY, min(maxY, proposed.height))
        )
    }

    private func clampPan(in container: CGSize) {
        guard let image else { return }
        let fitted = fittedSize(for: image.size, in: container)
        let clamped = clampedPan(panOffset, container: container, fitted: fitted, zoom: zoomScale)
        if clamped != panOffset {
            panOffset = clamped
        }
    }

    // MARK: Gestures

    private func dragGesture(container: CGSize, fitted: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 1)
            .onChanged { value in
                guard zoomScale > 1.001 else { return }
                let start: CGSize
                if let existing = dragStartOffset {
                    start = existing
                } else {
                    start = panOffset
                    dragStartOffset = start
                }
                let proposed = CGSize(
                    width: start.width + value.translation.width,
                    height: start.height + value.translation.height
                )
                panOffset = clampedPan(proposed, container: container, fitted: fitted, zoom: zoomScale)
            }
            .onEnded { _ in
                dragStartOffset = nil
            }
    }

    private var magnificationGesture: some Gesture {
        MagnificationGesture()
            .onChanged { value in
                let start: CGFloat
                if let existing = magnificationStartScale {
                    start = existing
                } else {
                    start = zoomScale
                    magnificationStartScale = start
                }
                zoomScale = max(ViewerModel.minZoom, min(ViewerModel.maxZoom, start * value))
            }
            .onEnded { _ in
                magnificationStartScale = nil
            }
    }
}
