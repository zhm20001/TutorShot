import CoreGraphics
import Foundation
import ImageIO
import TutorShotCore
import UniformTypeIdentifiers

enum ImageImportTests {
    static func register(into runner: inout TestRunner) {
        runner.run("ImageImporter decodes PNG and JPEG with DPI-aware backingScale and filename title") {
            let img2x = makeSolidImage(width: 1200, height: 800, color: ColorRGBA.tutorialBlue)
            let png2x = encodeImage(img2x, type: .png, dpi: 144)
            let decoded2x = try ImageImporter.decode(data: png2x, filename: "/tmp/登录页面截图.png")
            try expect(decoded2x.image.width == 1200 && decoded2x.image.height == 800, "2x PNG dimensions mismatch")
            try expect(decoded2x.backingScale == 2.0, "expected 2.0 backingScale for 144 DPI, got \(decoded2x.backingScale)")
            try expect(decoded2x.suggestedTitle == "登录页面截图", "unexpected title: \(decoded2x.suggestedTitle)")
            try expect(decoded2x.sourceFilename == "登录页面截图.png", "unexpected sourceFilename")

            let img1x = makeSolidImage(width: 960, height: 640, color: ColorRGBA.tutorialGreen)
            let jpg1x = encodeImage(img1x, type: .jpeg, dpi: 72)
            let decoded1x = try ImageImporter.decode(data: jpg1x, filename: "overview.jpg")
            try expect(decoded1x.image.width == 960 && decoded1x.image.height == 640, "1x JPEG dimensions mismatch")
            try expect(decoded1x.backingScale == 1.0, "expected 1.0 backingScale for 72 DPI, got \(decoded1x.backingScale)")
            try expect(decoded1x.suggestedTitle == "overview", "unexpected jpeg title")

            // Missing DPI heuristic: >=2000px -> 2.0, <2000px -> 1.0
            try expect(ImageImporter.inferBackingScale(pixelWidth: 2400, dpiWidth: nil) == 2.0, "wide image without DPI should infer 2.0")
            try expect(ImageImporter.inferBackingScale(pixelWidth: 1280, dpiWidth: nil) == 1.0, "medium image without DPI should infer 1.0")
        }

        runner.run("ImageImporter corrects EXIF rotated images into upright pixel dimensions") {
            // Raw 60x40 image with red top-left quadrant (x: 0..<20, y: 0..<20 in top-left coords).
            // Tagged EXIF orientation 6 (rotate 90° CW): upright result must be 40x60 with red in top-right!
            let raw = makeCornerMarkedImage(width: 60, height: 40)
            let rotatedJPEG = encodeImage(raw, type: .jpeg, dpi: 72, orientation: 6)

            let decoded = try ImageImporter.decode(data: rotatedJPEG, filename: "portrait.jpg")
            try expect(decoded.image.width == 40 && decoded.image.height == 60, "expected upright 40x60, got \(decoded.image.width)x\(decoded.image.height)")

            // Sample top-right pixel (x=35, y=5 in top-left coords) -> should be predominantly red
            let topRight = samplePixelRGBA(decoded.image, x: 35, y: 5)
            try expect(topRight.r > 200 && topRight.g < 60 && topRight.b < 60, "expected red at top-right after 90° CW rotation, got \(topRight)")

            // Sample bottom-left pixel (x=5, y=55) -> should be predominantly white
            let bottomLeft = samplePixelRGBA(decoded.image, x: 5, y: 55)
            try expect(bottomLeft.r > 220 && bottomLeft.g > 220 && bottomLeft.b > 220, "expected white at bottom-left, got \(bottomLeft)")
        }

        runner.run("ImageImporter rejects empty data, corrupted bytes, and directories cleanly") {
            do {
                _ = try ImageImporter.decode(data: Data(), filename: "empty.png")
                try expect(false, "empty data should throw")
            } catch let err as ImageImportError {
                try expect(err == .emptyData, "expected .emptyData, got \(err)")
            }

            do {
                _ = try ImageImporter.decode(data: Data("not an image".utf8), filename: "notes.txt")
                try expect(false, "non-image bytes should throw")
            } catch let err as ImageImportError {
                if case .unsupportedOrCorruptedImage = err {
                    // ok
                } else {
                    try expect(false, "expected .unsupportedOrCorruptedImage, got \(err)")
                }
            }

            let tempDir = FileManager.default.temporaryDirectory
                .appendingPathComponent("TutorShotImportErr-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: tempDir) }

            do {
                _ = try ImageImporter.decode(fileURL: tempDir)
                try expect(false, "directory URL should throw")
            } catch let err as ImageImportError {
                if case .fileReadFailed = err {
                    // ok
                } else {
                    try expect(false, "expected .fileReadFailed, got \(err)")
                }
            }
        }

        runner.run("ImageImporter imports into TutorialProject without inheriting lockedCropRect and renders cleanly") {
            let tempDir = FileManager.default.temporaryDirectory
                .appendingPathComponent("TutorShotImportProject-\(UUID().uuidString)", isDirectory: true)
            defer { try? FileManager.default.removeItem(at: tempDir) }

            let store = WorkspaceStore(baseDirectory: tempDir)
            let presets = try store.loadPresets()
            let wechat = presets.first(where: { $0.id == StylePreset.wechatTutorialPresetID })!

            var project = TutorialProject(
                name: "本地导入测试",
                defaultPresetID: wechat.id,
                lockedCropRect: NormalizedRect(x: 0.1, y: 0.1, width: 0.5, height: 0.5)
            )
            try store.saveProject(project)

            let fileURL = tempDir.appendingPathComponent("产品首页.png")
            let img = makeSolidImage(width: 1000, height: 750, color: ColorRGBA.pureWhite)
            try encodeImage(img, type: .png, dpi: 72).write(to: fileURL)

            let (shot, _, rawURL) = try ImageImporter.importImage(
                fileURL: fileURL,
                into: &project,
                presetID: wechat.id,
                store: store
            )
            try expect(FileManager.default.fileExists(atPath: rawURL.path), "raw PNG should exist on disk")
            try expect(shot.title == "产品首页", "title mismatch: \(shot.title)")
            try expect(shot.sourceAppName == ImageImporter.defaultSourceAppName, "sourceAppName mismatch")
            try expect(shot.sourceWindowTitle == "产品首页.png", "sourceWindowTitle mismatch")
            try expect(shot.capturedCursor == nil, "imported shot should have nil capturedCursor")
            try expect(shot.cropRect == nil, "imported shot must not inherit lockedCropRect")

            // Fallback title when filename is absent
            let (_, _, _) = try ImageImporter.importImage(
                data: encodeImage(img, type: .png, dpi: 72),
                filename: nil,
                into: &project,
                presetID: wechat.id,
                store: store
            )
            try expect(project.shots.count == 2, "expected 2 shots")
            try expect(project.shots[1].title == "导入图片 02", "expected fallback title '导入图片 02', got \(project.shots[1].title)")

            // Render imported shot through RenderEngine (1000x750 <= 1440 + 1px border each side = 1002x752)
            let loadedRaw = try store.loadRawImage(projectID: project.id, shotID: shot.id)
            var annotated = shot
            annotated.annotations.append(.rectangle(rect: NormalizedRect(x: 0.2, y: 0.2, width: 0.3, height: 0.2)))
            let rendered = try RenderEngine().render(rawImage: loadedRaw, shot: annotated, preset: wechat)
            try expect(rendered.image.width == 1002 && rendered.image.height == 752, "unexpected rendered size \(rendered.image.width)x\(rendered.image.height)")
        }
    }

    // MARK: - Helpers

    private static func makeSolidImage(width: Int, height: Int, color: ColorRGBA) -> CGImage {
        let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        ctx.setFillColor(color.cgColor)
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return ctx.makeImage()!
    }

    private static func makeCornerMarkedImage(width: Int, height: Int) -> CGImage {
        let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        // Flip to top-left origin so drawing (0,0,20,20) paints visual top-left corner
        ctx.translateBy(x: 0, y: CGFloat(height))
        ctx.scaleBy(x: 1, y: -1)
        ctx.setFillColor(ColorRGBA.pureWhite.cgColor)
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        ctx.setFillColor(ColorRGBA(r: 1, g: 0, b: 0, a: 1).cgColor)
        ctx.fill(CGRect(x: 0, y: 0, width: 20, height: 20))
        return ctx.makeImage()!
    }

    private static func encodeImage(
        _ image: CGImage,
        type: UTType,
        dpi: Double? = nil,
        orientation: Int? = nil
    ) -> Data {
        let data = NSMutableData()
        let dest = CGImageDestinationCreateWithData(data as CFMutableData, type.identifier as CFString, 1, nil)!
        var props: [CFString: Any] = [:]
        if let dpi {
            props[kCGImagePropertyDPIWidth] = dpi
            props[kCGImagePropertyDPIHeight] = dpi
        }
        if let orientation {
            props[kCGImagePropertyOrientation] = orientation
        }
        if type == .jpeg {
            props[kCGImageDestinationLossyCompressionQuality] = 1.0
        }
        CGImageDestinationAddImage(dest, image, props.isEmpty ? nil : (props as CFDictionary))
        CGImageDestinationFinalize(dest)
        return data as Data
    }

    private static func samplePixelRGBA(_ image: CGImage, x: Int, y: Int) -> (r: UInt8, g: UInt8, b: UInt8, a: UInt8) {
        var pixel: [UInt8] = [0, 0, 0, 0]
        let ctx = CGContext(
            data: &pixel,
            width: 1,
            height: 1,
            bitsPerComponent: 8,
            bytesPerRow: 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        // Shift image so target top-left pixel (x, y) lands at the 1x1 context origin
        ctx.translateBy(x: -CGFloat(x), y: -CGFloat(image.height - 1 - y))
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return (pixel[0], pixel[1], pixel[2], pixel[3])
    }
}
