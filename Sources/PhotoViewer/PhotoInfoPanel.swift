import AppKit
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Metadata

struct PhotoMetadata {
    var pixelWidth: Int?
    var pixelHeight: Int?
    var colorModel: String?
    var profileName: String?
    var camera: String?
    var lens: String?
    var exposureTime: Double?
    var fNumber: Double?
    var iso: Int?
    var focalLength: Double?
    var captureDate: Date?
    var fileType: String?

    static func load(from url: URL) -> PhotoMetadata {
        var metadata = PhotoMetadata()
        metadata.fileType = UTType(filenameExtension: url.pathExtension)?.localizedDescription
            ?? (url.pathExtension.isEmpty ? nil : url.pathExtension.uppercased())

        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] else {
            return metadata
        }

        var width = (properties[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue
        var height = (properties[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue

        let tiff = properties[kCGImagePropertyTIFFDictionary] as? [CFString: Any]
        let exif = properties[kCGImagePropertyExifDictionary] as? [CFString: Any]

        let orientation = (properties[kCGImagePropertyOrientation] as? NSNumber)?.intValue
            ?? (tiff?[kCGImagePropertyTIFFOrientation] as? NSNumber)?.intValue
        if let orientation, (5...8).contains(orientation) {
            swap(&width, &height)
        }
        metadata.pixelWidth = width
        metadata.pixelHeight = height
        metadata.colorModel = string(properties[kCGImagePropertyColorModel])
        metadata.profileName = string(properties[kCGImagePropertyProfileName])

        if let tiff {
            let make = string(tiff[kCGImagePropertyTIFFMake])
            let model = string(tiff[kCGImagePropertyTIFFModel])
            if let make, let model {
                if model.lowercased().hasPrefix(make.lowercased()) {
                    metadata.camera = model
                } else {
                    metadata.camera = "\(make) \(model)"
                }
            } else {
                metadata.camera = model ?? make
            }
        }

        if let exif {
            metadata.lens = string(exif[kCGImagePropertyExifLensModel])
                ?? string(exif[kCGImagePropertyExifLensMake])
            metadata.exposureTime = number(exif[kCGImagePropertyExifExposureTime])
            metadata.fNumber = number(exif[kCGImagePropertyExifFNumber])
            metadata.focalLength = number(exif[kCGImagePropertyExifFocalLength])

            if let isoValues = exif[kCGImagePropertyExifISOSpeedRatings] as? [NSNumber], let first = isoValues.first {
                metadata.iso = first.intValue
            } else if let isoArray = exif[kCGImagePropertyExifISOSpeedRatings] as? [Int], let first = isoArray.first {
                metadata.iso = first
            } else if let iso = exif[kCGImagePropertyExifISOSpeedRatings] as? NSNumber {
                metadata.iso = iso.intValue
            }

            let dateString = string(exif[kCGImagePropertyExifDateTimeOriginal])
                ?? string(exif[kCGImagePropertyExifDateTimeDigitized])
                ?? string(tiff?[kCGImagePropertyTIFFDateTime])
            metadata.captureDate = parseExifDate(dateString)
        } else {
            metadata.captureDate = parseExifDate(string(tiff?[kCGImagePropertyTIFFDateTime]))
        }

        return metadata
    }

    var dimensionsText: String? {
        guard let pixelWidth, let pixelHeight else { return nil }
        return "\(pixelWidth) × \(pixelHeight) px"
    }

    var megapixelsText: String? {
        guard let pixelWidth, let pixelHeight, pixelWidth > 0, pixelHeight > 0 else { return nil }
        let megapixels = Double(pixelWidth) * Double(pixelHeight) / 1_000_000
        return String(format: "%.1f MP", megapixels)
    }

    var exposureText: String? {
        guard let exposureTime, exposureTime > 0 else { return nil }
        if exposureTime >= 1 {
            return "\(trimNumber(exposureTime)) s"
        }
        let denominator = Int((1 / exposureTime).rounded())
        if denominator <= 1 {
            return "1 s"
        }
        return "1/\(denominator) s"
    }

    var apertureText: String? {
        guard let fNumber, fNumber > 0 else { return nil }
        return "ƒ/\(trimNumber(fNumber))"
    }

    var isoText: String? {
        guard let iso else { return nil }
        return "ISO \(iso)"
    }

    var focalLengthText: String? {
        guard let focalLength, focalLength > 0 else { return nil }
        return "\(trimNumber(focalLength)) mm"
    }

    private static func string(_ value: Any?) -> String? {
        guard let string = value as? String else { return nil }
        let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private static func number(_ value: Any?) -> Double? {
        if let number = value as? NSNumber { return number.doubleValue }
        if let double = value as? Double { return double }
        return nil
    }

    private static func parseExifDate(_ value: String?) -> Date? {
        guard let value else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy:MM:dd HH:mm:ss"
        return formatter.date(from: value)
    }

    private func trimNumber(_ value: Double) -> String {
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.numberStyle = .decimal
        formatter.usesGroupingSeparator = false
        formatter.minimumFractionDigits = 0
        formatter.maximumFractionDigits = 1
        return formatter.string(from: NSNumber(value: value)) ?? "\(value)"
    }
}

// MARK: - Info panel

struct PhotoInfoPanel: View {
    let photo: Photo
    let onClose: () -> Void

    @State private var metadata: PhotoMetadata?
    @State private var isLoading = true
    @State private var copiedPath = false

    private let panelWidth: CGFloat = 308

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Divider().overlay(Color.white.opacity(0.1))

            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 20) {
                    titleBlock

                    if isLoading {
                        HStack(spacing: 8) {
                            ProgressView()
                                .controlSize(.small)
                                .tint(.white.opacity(0.7))
                            Text("Reading metadata…")
                                .font(.system(size: 12))
                                .foregroundStyle(.white.opacity(0.55))
                        }
                        .padding(.vertical, 4)
                    } else {
                        if !imageRows.isEmpty {
                            InfoSection(title: "Image", rows: imageRows)
                        }
                        if !cameraRows.isEmpty {
                            InfoSection(title: "Camera", rows: cameraRows)
                        }
                        if !dateRows.isEmpty {
                            InfoSection(title: "Dates", rows: dateRows)
                        }
                    }

                    pathSection
                }
                .padding(18)
            }

            Divider().overlay(Color.white.opacity(0.1))

            footer
        }
        .frame(width: panelWidth)
        .frame(maxHeight: .infinity)
        .background {
            ZStack {
                Rectangle().fill(.ultraThinMaterial)
                Color.black.opacity(0.42)
            }
        }
        .overlay(alignment: .leading) {
            Rectangle()
                .fill(Color.white.opacity(0.1))
                .frame(width: 1)
        }
        .shadow(color: .black.opacity(0.35), radius: 18, x: -6, y: 0)
        .environment(\.colorScheme, .dark)
        .task(id: photo.url) {
            isLoading = true
            metadata = nil
            copiedPath = false
            let url = photo.url
            let loaded = await Task.detached(priority: .userInitiated) {
                PhotoMetadata.load(from: url)
            }.value
            guard !Task.isCancelled else { return }
            metadata = loaded
            isLoading = false
        }
    }

    // MARK: Sections

    private var header: some View {
        HStack(spacing: 8) {
            Image(systemName: "info.circle")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white.opacity(0.8))
            Text("Info")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white.opacity(0.92))
            Spacer()
            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.white.opacity(0.7))
                    .frame(width: 26, height: 26)
                    .background(Color.white.opacity(0.08), in: Circle())
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help("Hide info (I)")
            .accessibilityLabel("Hide info")
        }
        .padding(.horizontal, 18)
        .padding(.top, 20)
        .padding(.bottom, 14)
    }

    private var titleBlock: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(photo.name)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.white.opacity(0.95))
                .lineLimit(2)
                .truncationMode(.middle)
                .textSelection(.enabled)
            HStack(spacing: 6) {
                if let type = metadata?.fileType {
                    Text(type)
                }
                if let dimensions = metadata?.dimensionsText {
                    if metadata?.fileType != nil { Text("·") }
                    Text(dimensions)
                }
            }
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(.white.opacity(0.48))
            .lineLimit(1)
        }
    }

    private var imageRows: [(String, String)] {
        var rows: [(String, String)] = []
        if let value = metadata?.dimensionsText { rows.append(("Dimensions", value)) }
        if let value = metadata?.megapixelsText { rows.append(("Resolution", value)) }
        if let value = metadata?.colorModel { rows.append(("Color Model", value)) }
        if let value = metadata?.profileName { rows.append(("Profile", value)) }
        if let value = metadata?.fileType { rows.append(("File Type", value)) }
        return rows
    }

    private var cameraRows: [(String, String)] {
        var rows: [(String, String)] = []
        if let value = metadata?.camera { rows.append(("Camera", value)) }
        if let value = metadata?.lens { rows.append(("Lens", value)) }
        if let value = metadata?.focalLengthText { rows.append(("Focal Length", value)) }
        if let value = metadata?.apertureText { rows.append(("Aperture", value)) }
        if let value = metadata?.exposureText { rows.append(("Shutter", value)) }
        if let value = metadata?.isoText { rows.append(("ISO", value)) }
        return rows
    }

    private var dateRows: [(String, String)] {
        var rows: [(String, String)] = []
        if let captured = metadata?.captureDate {
            rows.append(("Captured", Self.dateFormatter.string(from: captured)))
        }
        if let modified = photo.modifiedDate {
            rows.append(("Modified", Self.dateFormatter.string(from: modified)))
        }
        if let created = photo.createdDate {
            rows.append(("Created", Self.dateFormatter.string(from: created)))
        }
        return rows
    }

    private var pathSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("LOCATION")
                .font(.system(size: 10, weight: .semibold))
                .tracking(0.9)
                .foregroundStyle(.white.opacity(0.4))
            Text(photo.url.path)
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(.white.opacity(0.78))
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.08), lineWidth: 1)
                }
        }
    }

    private var footer: some View {
        HStack(spacing: 8) {
            PanelButton(title: "Reveal", systemImage: "folder", action: revealInFinder)
                .help("Reveal in Finder")
            PanelButton(
                title: copiedPath ? "Copied" : "Copy Path",
                systemImage: copiedPath ? "checkmark" : "doc.on.doc",
                action: copyPath
            )
            .help("Copy full path")
        }
        .padding(14)
    }

    // MARK: Actions

    private func revealInFinder() {
        NSWorkspace.shared.activateFileViewerSelecting([photo.url])
    }

    private func copyPath() {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(photo.url.path, forType: .string)
        withAnimation(.easeOut(duration: 0.15)) { copiedPath = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            withAnimation(.easeOut(duration: 0.15)) { copiedPath = false }
        }
    }

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter
    }()
}

// MARK: - Small components

private struct InfoSection: View {
    let title: String
    let rows: [(String, String)]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title.uppercased())
                .font(.system(size: 10, weight: .semibold))
                .tracking(0.9)
                .foregroundStyle(.white.opacity(0.4))

            VStack(alignment: .leading, spacing: 8) {
                ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text(row.0)
                            .font(.system(size: 11.5))
                            .foregroundStyle(.white.opacity(0.48))
                            .frame(width: 84, alignment: .leading)
                        Text(row.1)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.white.opacity(0.9))
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
        }
    }
}

private struct PanelButton: View {
    let title: String
    let systemImage: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .font(.system(size: 12, weight: .medium))
                .lineLimit(1)
                .foregroundStyle(.white.opacity(0.92))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .background(
                    Color.white.opacity(hovering ? 0.16 : 0.09),
                    in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                )
                .overlay {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(Color.white.opacity(hovering ? 0.2 : 0.1), lineWidth: 1)
                }
                .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}
