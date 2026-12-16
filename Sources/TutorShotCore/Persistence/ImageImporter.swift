import CoreGraphics
import CoreImage
import Foundation
import ImageIO
import UniformTypeIdentifiers

public struct ImportedImageData: Sendable {
    public let image: CGImage
    public let backingScale: Double
    public let suggestedTitle: String
    public let sourceFilename: String?

    public init(
        image: CGImage,
        backingScale: Double,
        suggestedTitle: String,
        sourceFilename: String? = nil
    ) {
        self.image = image
        self.backingScale = max(1.0, backingScale)
        self.suggestedTitle = suggestedTitle
        self.sourceFilename = sourceFilename
    }
}

public enum ImageImportError: Error, LocalizedError, Equatable {
    case emptyData
    case fileReadFailed(String)
    case unsupportedOrCorruptedImage(String?)
    case imageTooLarge(width: Int, height: Int, maxDimension: Int)

    public var errorDescription: String? {
        switch self {
        case .emptyData:
            return "图片文件为空，无法导入。"
        case let .fileReadFailed(name):
            return "无法读取本地文件「\(name)」。"
        case let .unsupportedOrCorruptedImage(name):
            if let name, !name.isEmpty {
                return "无法解码「\(name)」，请确认是有效的 PNG/JPEG/HEIC/WebP/TIFF/BMP/GIF 图片。"
            }
            return "无法解码该图片，请确认是有效的 PNG/JPEG/HEIC/WebP/TIFF/BMP/GIF 图片。"
        case let .imageTooLarge(width, height, maxDim):
            return "图片尺寸过大（\(width)×\(height) px），超出单边上限 \(maxDim) px。"
        }
    }
}

private final class SharedOrientationCIContext: @unchecked Sendable {
    static let shared = SharedOrientationCIContext()
    let context: CIContext

    private init() {
        self.context = CIContext(options: [
            .useSoftwareRenderer: false,
            .workingColorSpace: CGColorSpace(name: CGColorSpace.sRGB) as Any
        ])
    }
}

public enum ImageImporter {
    public static let maxPixelDimension: Int = 16_384
    public static let defaultSourceAppName: String = "本地导入"

    public static let supportedContentTypes: [UTType] = [
        .image,
        .png,
        .jpeg,
        .heic,
        .webP,
        .tiff,
        .bmp,
        .gif
    ]

    public static func decode(fileURL: URL) throws -> ImportedImageData {
        let filename = fileURL.lastPathComponent
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: fileURL.path, isDirectory: &isDirectory),
              !isDirectory.boolValue else {
            throw ImageImportError.fileReadFailed(filename)
        }
        let data: Data
        do {
            data = try Data(contentsOf: fileURL)
        } catch {
            throw ImageImportError.fileReadFailed(filename)
        }
        return try decode(data: data, filename: filename)
    }

    public static func decode(data: Data, filename: String? = nil) throws -> ImportedImageData {
        guard !data.isEmpty else {
            throw ImageImportError.emptyData
        }

        let cleanFilename = filename.map { ($0 as NSString).lastPathComponent }
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              CGImageSourceGetCount(source) > 0 else {
            throw ImageImportError.unsupportedOrCorruptedImage(cleanFilename)
        }

        let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        if let propW = (props?[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue,
           let propH = (props?[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue,
           (propW > maxPixelDimension || propH > maxPixelDimension) {
            throw ImageImportError.imageTooLarge(width: propW, height: propH, maxDimension: maxPixelDimension)
        }

        let decodeOptions: [CFString: Any] = [
            kCGImageSourceShouldCacheImmediately: true
        ]
        guard let rawImage = CGImageSourceCreateImageAtIndex(source, 0, decodeOptions as CFDictionary),
              rawImage.width > 0,
              rawImage.height > 0 else {
            throw ImageImportError.unsupportedOrCorruptedImage(cleanFilename)
        }

        if rawImage.width > maxPixelDimension || rawImage.height > maxPixelDimension {
            throw ImageImportError.imageTooLarge(
                width: rawImage.width,
                height: rawImage.height,
                maxDimension: maxPixelDimension
            )
        }

        let orientation = extractExifOrientation(from: props)
        let uprightImage = normalizeOrientation(rawImage, exifOrientation: orientation)
        let dpiWidth = (props?[kCGImagePropertyDPIWidth] as? NSNumber)?.doubleValue
        let backingScale = inferBackingScale(pixelWidth: uprightImage.width, dpiWidth: dpiWidth)
        let suggestedTitle = deriveTitle(from: cleanFilename)

        return ImportedImageData(
            image: uprightImage,
            backingScale: backingScale,
            suggestedTitle: suggestedTitle,
            sourceFilename: cleanFilename
        )
    }

    public static func inferBackingScale(pixelWidth: Int, dpiWidth: Double?) -> Double {
        if let dpi = dpiWidth, dpi > 0 {
            if dpi >= 130.0 {
                return min(3.0, max(1.0, (dpi / 72.0).rounded()))
            }
            return 1.0
        }
        return pixelWidth >= 2000 ? 2.0 : 1.0
    }

    public static func deriveTitle(from filename: String?) -> String {
        guard let raw = filename?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return ""
        }
        let last = (raw as NSString).lastPathComponent
        let stem = (last as NSString).deletingPathExtension.trimmingCharacters(in: .whitespacesAndNewlines)
        return stem
    }

    public static func makeShot(
        from imported: ImportedImageData,
        presetID: UUID,
        fallbackIndex: Int
    ) -> Shot {
        let trimmed = imported.suggestedTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        let title = trimmed.isEmpty ? String(format: "导入图片 %02d", max(1, fallbackIndex)) : trimmed
        return Shot(
            title: title,
            sourceAppName: defaultSourceAppName,
            sourceWindowTitle: imported.sourceFilename ?? "",
            rawPixelWidth: imported.image.width,
            rawPixelHeight: imported.image.height,
            backingScale: imported.backingScale,
            capturedCursor: nil,
            cropRect: nil,
            presetID: presetID
        )
    }

    @discardableResult
    public static func importImage(
        data: Data,
        filename: String?,
        into project: inout TutorialProject,
        presetID: UUID,
        store: WorkspaceStore
    ) throws -> (shot: Shot, rawImage: CGImage, rawURL: URL) {
        let imported = try decode(data: data, filename: filename)
        let shot = makeShot(from: imported, presetID: presetID, fallbackIndex: project.shots.count + 1)
        let rawURL = try store.saveRawImage(imported.image, projectID: project.id, shotID: shot.id)
        project.shots.append(shot)
        project.updatedAt = Date()
        try store.saveProject(project)
        return (shot, imported.image, rawURL)
    }

    @discardableResult
    public static func importImage(
        fileURL: URL,
        into project: inout TutorialProject,
        presetID: UUID,
        store: WorkspaceStore
    ) throws -> (shot: Shot, rawImage: CGImage, rawURL: URL) {
        let imported = try decode(fileURL: fileURL)
        let shot = makeShot(from: imported, presetID: presetID, fallbackIndex: project.shots.count + 1)
        let rawURL = try store.saveRawImage(imported.image, projectID: project.id, shotID: shot.id)
        project.shots.append(shot)
        project.updatedAt = Date()
        try store.saveProject(project)
        return (shot, imported.image, rawURL)
    }

    // MARK: - Orientation Helpers

    private static func extractExifOrientation(from properties: [CFString: Any]?) -> Int32 {
        if let val = (properties?[kCGImagePropertyOrientation] as? NSNumber)?.int32Value,
           (1...8).contains(val) {
            return val
        }
        if let tiff = properties?[kCGImagePropertyTIFFDictionary] as? [CFString: Any],
           let val = (tiff[kCGImagePropertyTIFFOrientation] as? NSNumber)?.int32Value,
           (1...8).contains(val) {
            return val
        }
        return 1
    }

    private static func normalizeOrientation(_ image: CGImage, exifOrientation: Int32) -> CGImage {
        guard (2...8).contains(exifOrientation) else {
            return image
        }
        let oriented = CIImage(cgImage: image).oriented(forExifOrientation: exifOrientation)
        let extent = oriented.extent.integral
        guard !extent.isEmpty,
              let rendered = SharedOrientationCIContext.shared.context.createCGImage(oriented, from: extent) else {
            return image
        }
        return rendered
    }
}
