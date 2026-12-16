import AppKit
import SwiftUI

struct PhotoGridView: View {
    @EnvironmentObject private var library: LibraryModel
    let thumbnailSize: CGFloat
    let onOpen: (Photo) -> Void

    private let horizontalSpacing: CGFloat = 16
    private let verticalSpacing: CGFloat = 24
    private let horizontalPadding: CGFloat = 24

    var body: some View {
        GeometryReader { proxy in
            let availableWidth = max(1, proxy.size.width - horizontalPadding * 2)
            let columnCount = max(1, Int((availableWidth + horizontalSpacing) / (thumbnailSize + horizontalSpacing)))
            let cellWidth = floor((availableWidth - CGFloat(columnCount - 1) * horizontalSpacing) / CGFloat(columnCount))

            ScrollViewReader { scrollProxy in
                ScrollView(.vertical) {
                    LazyVGrid(
                        columns: Array(
                            repeating: GridItem(.fixed(cellWidth), spacing: horizontalSpacing, alignment: .top),
                            count: columnCount
                        ),
                        spacing: verticalSpacing
                    ) {
                        ForEach(library.photos) { photo in
                            PhotoCell(
                                photo: photo,
                                width: cellWidth,
                                isSelected: library.selectedPhotoID == photo.id,
                                onSelect: { library.select(photo) },
                                onOpen: {
                                    library.select(photo)
                                    onOpen(photo)
                                }
                            )
                            .id(photo.id)
                        }
                    }
                    .padding(.horizontal, horizontalPadding)
                    .padding(.top, 20)
                    .padding(.bottom, 28)
                }
                .onAppear {
                    library.gridColumns = columnCount
                }
                .onChange(of: columnCount) { newValue in
                    library.gridColumns = newValue
                }
                .onChange(of: library.scrollTarget) { target in
                    guard let target else { return }
                    withAnimation(.easeInOut(duration: 0.2)) {
                        scrollProxy.scrollTo(target, anchor: .center)
                    }
                }
            }
        }
    }
}

struct PhotoCell: View {
    let photo: Photo
    let width: CGFloat
    let isSelected: Bool
    let onSelect: () -> Void
    let onOpen: () -> Void

    @State private var isHovering = false
    @State private var thumbnail: NSImage?
    @State private var failed = false

    private var frameHeight: CGFloat {
        max(90, width * 0.75)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            thumbnailView
            Text(photo.name)
                .font(.system(size: 12, weight: isSelected ? .semibold : .regular))
                .foregroundStyle(isSelected ? Color.primary : Color.primary.opacity(0.82))
                .lineLimit(1)
                .truncationMode(.middle)
                .padding(.horizontal, 2)
        }
        .frame(width: width, alignment: .leading)
        .contentShape(Rectangle())
        .onTapGesture(count: 2) {
            onSelect()
            onOpen()
        }
        .onTapGesture {
            onSelect()
        }
        .contextMenu {
            Button("Open") {
                onSelect()
                onOpen()
            }
            Divider()
            Button("Reveal in Finder") {
                onSelect()
                NSWorkspace.shared.activateFileViewerSelecting([photo.url])
            }
            Button("Copy Path") {
                let pasteboard = NSPasteboard.general
                pasteboard.clearContents()
                pasteboard.setString(photo.url.path, forType: .string)
            }
            Button("Copy File Name") {
                let pasteboard = NSPasteboard.general
                pasteboard.clearContents()
                pasteboard.setString(photo.name, forType: .string)
            }
        }
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.15)) {
                isHovering = hovering
            }
        }
        .help("\(photo.name)\nDouble-click to open")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(photo.name)
        .accessibilityHint(Text("Double-click or press Return to open"))
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : [.isButton])
        .accessibilityAction {
            onSelect()
        }
        .accessibilityAction(named: Text("Open")) {
            onSelect()
            onOpen()
        }
    }

    private var thumbnailView: some View {
        ZStack {
            LinearGradient(
                colors: placeholderColors,
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            if let thumbnail {
                Image(nsImage: thumbnail)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFill()
                    .transition(.opacity)
            } else if failed {
                VStack(spacing: 6) {
                    Image(systemName: "photo.badge.exclamationmark")
                        .font(.system(size: 22, weight: .medium))
                    Text("Preview unavailable")
                        .font(.system(size: 10, weight: .medium))
                }
                .foregroundStyle(.white.opacity(0.8))
            } else {
                ProgressView()
                    .controlSize(.small)
                    .tint(.white.opacity(0.85))
            }
        }
        .frame(width: width, height: frameHeight)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(
                    isSelected ? Color.accentColor : Color.white.opacity(isHovering ? 0.4 : 0),
                    lineWidth: isSelected ? 3 : 1
                )
        }
        .overlay(alignment: .topTrailing) {
            if isSelected {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 19, weight: .semibold))
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(.white, Color.accentColor)
                    .shadow(color: .black.opacity(0.35), radius: 3, y: 1)
                    .padding(8)
                    .transition(.scale.combined(with: .opacity))
            }
        }
        .shadow(
            color: .black.opacity(isHovering ? 0.28 : 0.14),
            radius: isHovering ? 12 : 5,
            x: 0,
            y: isHovering ? 7 : 3
        )
        .scaleEffect(isHovering && !isSelected ? 1.018 : 1)
        .animation(.easeOut(duration: 0.16), value: isHovering)
        .animation(.easeOut(duration: 0.15), value: isSelected)
        .task(id: photo.url) {
            if let cached = ImageStore.shared.cachedThumbnail(for: photo.url) {
                thumbnail = cached
                failed = false
                return
            }
            thumbnail = nil
            failed = false
            let pixelSize = max(720, Int(width * 2.2))
            let image = await ImageStore.shared.thumbnail(for: photo.url, maxPixelSize: CGFloat(pixelSize))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.2)) {
                if let image {
                    thumbnail = image
                } else {
                    failed = true
                }
            }
        }
    }

    private var placeholderColors: [Color] {
        let palettes: [[Color]] = [
            [Color(red: 0.22, green: 0.32, blue: 0.55), Color(red: 0.10, green: 0.15, blue: 0.28)],
            [Color(red: 0.45, green: 0.27, blue: 0.42), Color(red: 0.20, green: 0.12, blue: 0.24)],
            [Color(red: 0.16, green: 0.42, blue: 0.42), Color(red: 0.08, green: 0.20, blue: 0.24)],
            [Color(red: 0.50, green: 0.36, blue: 0.22), Color(red: 0.24, green: 0.16, blue: 0.10)],
            [Color(red: 0.33, green: 0.36, blue: 0.42), Color(red: 0.15, green: 0.17, blue: 0.21)]
        ]
        let seed = photo.name.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0x7FFFFFFF }
        return palettes[seed % palettes.count]
    }
}
