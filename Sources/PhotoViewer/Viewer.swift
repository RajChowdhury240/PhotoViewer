import AppKit
import SwiftUI

struct Viewer: View {
    @ObservedObject var viewer: ViewerModel

    static let panelWidth: CGFloat = 308

    var body: some View {
        ZStack {
            background

            // Photo canvas
            ZStack {
                if let photo = viewer.currentPhoto {
                    ZoomableImage(
                        photo: photo,
                        zoomScale: $viewer.zoomScale,
                        panOffset: $viewer.panOffset,
                        onDoubleClick: { viewer.toggleDoubleClickZoom() }
                    )
                    .id(photo.id)
                    .transition(.opacity)
                } else {
                    emptyState
                }
            }
            .animation(.easeInOut(duration: 0.18), value: viewer.currentIndex)
            .padding(.trailing, viewer.showInfo ? Self.panelWidth : 0)
            .animation(.easeInOut(duration: 0.24), value: viewer.showInfo)

            // Chrome (top bar + bottom controls) — auto-hides during slideshow
            if viewer.controlsVisible {
                ViewerTopBar(viewer: viewer)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .transition(.opacity)
                    .zIndex(2)

                ViewerBottomBar(viewer: viewer)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                    .transition(.opacity)
                    .zIndex(2)
            }

            // Info panel
            if viewer.showInfo, let photo = viewer.currentPhoto {
                HStack(spacing: 0) {
                    Spacer(minLength: 0)
                    PhotoInfoPanel(photo: photo, onClose: { viewer.toggleInfo() })
                        .transition(.move(edge: .trailing).combined(with: .opacity))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
                .animation(.easeInOut(duration: 0.24), value: viewer.showInfo)
                .zIndex(4)
            }
        }
        .animation(.easeInOut(duration: 0.25), value: viewer.controlsVisible)
        .background(Color.black)
        .ignoresSafeArea()
        .environment(\.colorScheme, .dark)
        .onContinuousHover { phase in
            if case .active = phase {
                viewer.noteMouseActivity()
            }
        }
        .onAppear {
            // Make sure a search field left focused in the library doesn't swallow viewer shortcuts.
            DispatchQueue.main.async {
                NSApp.keyWindow?.makeFirstResponder(nil)
            }
        }
    }

    private var background: some View {
        ZStack {
            Color(red: 0.028, green: 0.03, blue: 0.038)
            RadialGradient(
                colors: [
                    Color(red: 0.13, green: 0.14, blue: 0.18).opacity(0.75),
                    Color(red: 0.028, green: 0.03, blue: 0.038).opacity(0)
                ],
                center: .center,
                startRadius: 20,
                endRadius: 820
            )
        }
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "photo.on.rectangle.angled")
                .font(.system(size: 44, weight: .light))
                .foregroundStyle(.white.opacity(0.4))
            Text("No Photo Selected")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.white.opacity(0.85))
        }
    }
}

// MARK: - Top bar

private struct ViewerTopBar: View {
    @ObservedObject var viewer: ViewerModel

    var body: some View {
        let leading: CGFloat = viewer.isFullScreen ? 24 : 84
        let trailing: CGFloat = (viewer.showInfo ? Viewer.panelWidth : 0) + 18

        ZStack(alignment: .top) {
            LinearGradient(
                colors: [Color.black.opacity(0.78), Color.black.opacity(0.38), Color.black.opacity(0)],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: 112)
            .frame(maxWidth: .infinity, alignment: .top)
            .allowsHitTesting(false)

            HStack(spacing: 12) {
                ViewerTextButton(
                    title: "Library",
                    systemImage: "chevron.left",
                    isProminent: false,
                    help: "Back to library (Esc)",
                    action: { viewer.close() }
                )
                .fixedSize()

                Spacer(minLength: 8)

                if let photo = viewer.currentPhoto {
                    VStack(spacing: 2) {
                        Text(photo.name)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.96))
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Text(viewer.positionText)
                            .font(.system(size: 11, weight: .medium).monospacedDigit())
                            .foregroundStyle(.white.opacity(0.58))
                    }
                    .frame(maxWidth: 420)
                    .layoutPriority(1)
                    .accessibilityElement(children: .combine)
                }

                Spacer(minLength: 8)

                HStack(spacing: 6) {
                    ViewerIconButton(
                        systemImage: viewer.showInfo ? "info.circle.fill" : "info.circle",
                        help: "Toggle info (I)",
                        isActive: viewer.showInfo,
                        action: { viewer.toggleInfo() }
                    )
                    ViewerIconButton(
                        systemImage: viewer.isFullScreen
                            ? "arrow.down.right.and.arrow.up.left"
                            : "arrow.up.left.and.arrow.down.right",
                        help: viewer.isFullScreen ? "Exit full screen (F)" : "Full screen (F)",
                        isActive: viewer.isFullScreen,
                        action: { viewer.toggleFullScreen() }
                    )
                }
                .fixedSize()
            }
            .padding(.leading, leading)
            .padding(.trailing, trailing)
            .padding(.top, viewer.isFullScreen ? 18 : 12)
            .onHover { viewer.setPointerOverControls($0) }
        }
        .frame(maxWidth: .infinity, alignment: .top)
    }
}

// MARK: - Bottom controls

private struct ViewerBottomBar: View {
    @ObservedObject var viewer: ViewerModel

    var body: some View {
        ZStack(alignment: .bottom) {
            LinearGradient(
                stops: [
                    .init(color: Color.black.opacity(0), location: 0),
                    .init(color: Color.black.opacity(0.5), location: 0.55),
                    .init(color: Color.black.opacity(0.82), location: 1)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: 160)
            .frame(maxWidth: .infinity, alignment: .bottom)
            .allowsHitTesting(false)

            ViewThatFits(in: .horizontal) {
                fullControls
                    .fixedSize(horizontal: true, vertical: false)
                compactControls
                    .fixedSize(horizontal: true, vertical: false)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background {
                ZStack {
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .fill(.ultraThinMaterial)
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .fill(Color.black.opacity(0.34))
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.13), lineWidth: 1)
                }
            }
            .shadow(color: .black.opacity(0.45), radius: 22, x: 0, y: 10)
            .padding(.horizontal, 18)
            .padding(.bottom, viewer.isFullScreen ? 28 : 18)
            .onHover { viewer.setPointerOverControls($0) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .padding(.trailing, viewer.showInfo ? Viewer.panelWidth : 0)
        .animation(.easeInOut(duration: 0.24), value: viewer.showInfo)
    }

    private var fullControls: some View {
        HStack(spacing: 5) {
            ViewerIconButton(
                systemImage: "backward.end.fill",
                help: "First photo (Home)",
                action: { viewer.first() }
            )
            ViewerTextButton(
                title: "Previous",
                systemImage: "chevron.left",
                help: "Previous photo (←)",
                action: { viewer.previous() }
            )
            ViewerTextButton(
                title: viewer.isSlideshowPlaying ? "Pause" : "Slideshow",
                systemImage: viewer.isSlideshowPlaying ? "pause.fill" : "play.fill",
                isProminent: true,
                help: viewer.isSlideshowPlaying ? "Pause slideshow (Space)" : "Start slideshow (Space)",
                action: { viewer.toggleSlideshow() }
            )
            ViewerTextButton(
                title: "Next",
                systemImage: "chevron.right",
                iconOnTrailing: true,
                help: "Next photo (→)",
                action: { viewer.next() }
            )
            ViewerIconButton(
                systemImage: "forward.end.fill",
                help: "Last photo (End)",
                action: { viewer.last() }
            )

            ControlDivider()

            ViewerIconButton(
                systemImage: "repeat",
                help: viewer.loopSlideshow ? "Loop slideshow: on" : "Loop slideshow: off",
                isActive: viewer.loopSlideshow,
                action: { viewer.loopSlideshow.toggle() }
            )
            ViewerIconButton(
                systemImage: "shuffle",
                help: viewer.shuffleSlideshow ? "Shuffle slideshow: on" : "Shuffle slideshow: off",
                isActive: viewer.shuffleSlideshow,
                action: { viewer.shuffleSlideshow.toggle() }
            )
            IntervalMenu(viewer: viewer, compact: false)

            ControlDivider()

            zoomControls(compact: false)
        }
    }

    private var compactControls: some View {
        HStack(spacing: 3) {
            ViewerIconButton(
                systemImage: "backward.end.fill",
                help: "First photo (Home)",
                action: { viewer.first() }
            )
            ViewerIconButton(
                systemImage: "chevron.left",
                help: "Previous photo (←)",
                action: { viewer.previous() }
            )
            ViewerIconButton(
                systemImage: viewer.isSlideshowPlaying ? "pause.fill" : "play.fill",
                help: viewer.isSlideshowPlaying ? "Pause slideshow (Space)" : "Start slideshow (Space)",
                isProminent: true,
                action: { viewer.toggleSlideshow() }
            )
            ViewerIconButton(
                systemImage: "chevron.right",
                help: "Next photo (→)",
                action: { viewer.next() }
            )
            ViewerIconButton(
                systemImage: "forward.end.fill",
                help: "Last photo (End)",
                action: { viewer.last() }
            )

            ControlDivider()

            ViewerIconButton(
                systemImage: "repeat",
                help: viewer.loopSlideshow ? "Loop slideshow: on" : "Loop slideshow: off",
                isActive: viewer.loopSlideshow,
                action: { viewer.loopSlideshow.toggle() }
            )
            ViewerIconButton(
                systemImage: "shuffle",
                help: viewer.shuffleSlideshow ? "Shuffle slideshow: on" : "Shuffle slideshow: off",
                isActive: viewer.shuffleSlideshow,
                action: { viewer.shuffleSlideshow.toggle() }
            )
            IntervalMenu(viewer: viewer, compact: true)

            ControlDivider()

            zoomControls(compact: true)
        }
    }

    @ViewBuilder
    private func zoomControls(compact: Bool) -> some View {
        ViewerIconButton(
            systemImage: "minus.magnifyingglass",
            help: "Zoom out (−)",
            isDisabled: viewer.zoomScale <= ViewerModel.minZoom + 0.001,
            action: { viewer.zoomOut() }
        )

        Button(action: { viewer.resetZoom() }) {
            Text(viewer.zoomPercentText)
                .font(.system(size: 12, weight: .semibold).monospacedDigit())
                .foregroundStyle(.white.opacity(0.86))
                .frame(width: compact ? 44 : 50, height: 32)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Zoom \(viewer.zoomPercentText) — click to fit to window (0)")
        .accessibilityLabel(Text("Zoom \(viewer.zoomPercentText), fit to window"))

        ViewerIconButton(
            systemImage: "plus.magnifyingglass",
            help: "Zoom in (+)",
            isDisabled: viewer.zoomScale >= ViewerModel.maxZoom - 0.001,
            action: { viewer.zoomIn() }
        )

        if !compact {
            ViewerIconButton(
                systemImage: "arrow.up.left.and.arrow.down.right",
                help: "Fit to window (0)",
                action: { viewer.resetZoom() }
            )
        }
    }
}

// MARK: - Controls

private struct ControlDivider: View {
    var body: some View {
        Rectangle()
            .fill(Color.white.opacity(0.14))
            .frame(width: 1, height: 20)
            .padding(.horizontal, 4)
    }
}

private struct ViewerIconButton: View {
    let systemImage: String
    let help: String
    var isActive: Bool = false
    var isProminent: Bool = false
    var isDisabled: Bool = false
    let action: () -> Void

    @State private var hovering = false

    private var foreground: Color {
        if isDisabled { return Color.white.opacity(0.26) }
        if isProminent { return Color.black.opacity(0.86) }
        if isActive { return .white }
        return Color.white.opacity(hovering ? 1 : 0.82)
    }

    private var background: Color {
        if isDisabled { return .clear }
        if isProminent { return Color.white.opacity(hovering ? 1 : 0.92) }
        if isActive { return Color.accentColor.opacity(0.95) }
        if hovering { return Color.white.opacity(0.12) }
        return .clear
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(foreground)
                .frame(width: 34, height: 32)
                .background(background, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
        .help(help)
        .accessibilityLabel(Text(help))
        .onHover { hovering in
            self.hovering = hovering && !isDisabled
        }
    }
}

private struct ViewerTextButton: View {
    let title: String
    let systemImage: String
    var iconOnTrailing: Bool = false
    var isProminent: Bool = false
    let help: String
    let action: () -> Void

    @State private var hovering = false

    private var foreground: Color {
        if isProminent { return Color.black.opacity(0.86) }
        return Color.white.opacity(hovering ? 1 : 0.9)
    }

    private var background: Color {
        if isProminent { return Color.white.opacity(hovering ? 1 : 0.92) }
        return Color.white.opacity(hovering ? 0.15 : 0.07)
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if !iconOnTrailing {
                    Image(systemName: systemImage)
                        .font(.system(size: 11.5, weight: .bold))
                }
                Text(title)
                    .font(.system(size: 12.5, weight: .semibold))
                    .lineLimit(1)
                if iconOnTrailing {
                    Image(systemName: systemImage)
                        .font(.system(size: 11.5, weight: .bold))
                }
            }
            .foregroundStyle(foreground)
            .padding(.horizontal, 12)
            .frame(height: 32)
            .background(background, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(Text(title))
        .onHover { hovering = $0 }
    }
}

private struct IntervalMenu: View {
    @ObservedObject var viewer: ViewerModel
    let compact: Bool

    @State private var hovering = false

    var body: some View {
        Menu {
            ForEach(ViewerModel.intervalChoices, id: \.self) { seconds in
                Button {
                    viewer.slideshowInterval = seconds
                } label: {
                    if viewer.slideshowInterval == seconds {
                        Label("\(Int(seconds)) seconds", systemImage: "checkmark")
                    } else {
                        Text("\(Int(seconds)) seconds")
                    }
                }
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "timer")
                    .font(.system(size: 12, weight: .semibold))
                Text("\(Int(viewer.slideshowInterval))s")
                    .font(.system(size: 12.5, weight: .semibold).monospacedDigit())
            }
            .foregroundStyle(Color.white.opacity(hovering ? 1 : 0.86))
            .padding(.horizontal, compact ? 8 : 10)
            .frame(height: 32)
            .background(
                Color.white.opacity(hovering ? 0.12 : 0.06),
                in: RoundedRectangle(cornerRadius: 9, style: .continuous)
            )
            .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Slideshow interval")
        .accessibilityLabel(Text("Slideshow interval, \(Int(viewer.slideshowInterval)) seconds"))
        .onHover { hovering = $0 }
    }
}
