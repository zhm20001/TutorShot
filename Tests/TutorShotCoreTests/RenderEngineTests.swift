import CoreGraphics
import Foundation
import TutorShotCore

enum RenderEngineTests {
    static func register(into runner: inout TestRunner) {
        runner.run("RenderEngine adds exact 1px/2px opaque border with zero transparent corner pixels") {
            let raw = makeRawImageWithTransparentCorners(width: 200, height: 150)
            let preset = StylePreset(
                name: "Test",
                frameStyle: FrameStyle(
                    borderWidthPx: 2,
                    borderColor: ColorRGBA(hex: "#FF0000"),
                    paddingPx: 0,
                    backgroundColor: ColorRGBA(hex: "#FFFFFF"),
                    cornerMode: .fillCornersOpaque
                ),
                cursorStyle: CursorStyle(isVisible: false),
                exportSpec: ExportSpec(format: .png, scaleMode: .original)
            )
            let shot = Shot(
                title: "BorderTest",
                sourceAppName: "Orca",
                rawPixelWidth: 200,
                rawPixelHeight: 150,
                backingScale: 2.0,
                presetID: preset.id
            )

            let engine = RenderEngine()
            let result = try engine.render(rawImage: raw, shot: shot, preset: preset)

            try expect(result.image.width == 204, "expected width 204, got \(result.image.width)")
            try expect(result.image.height == 154, "expected height 154, got \(result.image.height)")

            // Top-left corner pixel (0, 0) must be exact opaque red border (#FF0000)
            let borderPx = samplePixelRGBA(result.image, x: 0, y: 0)
            try expect(borderPx.a == 255, "border alpha should be 255, got \(borderPx.a)")
            try expect(borderPx.r > 240 && borderPx.g < 15 && borderPx.b < 15, "border pixel should be red, got \(borderPx)")

            // Pixel (2, 2) was transparent corner in raw image; must now be opaque white (#FFFFFF)
            let filledCorner = samplePixelRGBA(result.image, x: 2, y: 2)
            try expect(filledCorner.a == 255, "filled corner alpha should be 255, got \(filledCorner.a)")
            try expect(filledCorner.r > 240 && filledCorner.g > 240 && filledCorner.b > 240, "filled corner should be white, got \(filledCorner)")

            // Center pixel (102, 77) should retain raw image's blue fill
            let centerPx = samplePixelRGBA(result.image, x: 102, y: 77)
            try expect(centerPx.b > 180 && centerPx.a == 255, "center pixel should be blue, got \(centerPx)")
        }

        runner.run("RenderEngine draws targetCircle cursor (ring + center dot) at exact captured coordinate") {
            let raw = makeSolidImage(width: 200, height: 200, color: .pureWhite)
            let preset = StylePreset(
                name: "CursorTest",
                frameStyle: FrameStyle(borderWidthPx: 0, paddingPx: 0),
                cursorStyle: CursorStyle(
                    isVisible: true,
                    shape: .targetCircle,
                    diameter: 40,
                    ringLineWidth: 3,
                    centerDotRadius: 5,
                    primaryColor: ColorRGBA(hex: "#EF4444"),
                    accentColor: .pureWhite,
                    fillOpacity: 0.0
                ),
                exportSpec: ExportSpec(scaleMode: .original)
            )
            let shot = Shot(
                title: "Cursor",
                sourceAppName: "Orca",
                rawPixelWidth: 200,
                rawPixelHeight: 200,
                backingScale: 1.0,
                capturedCursor: CapturedCursor(originalPosition: NormalizedPoint(x: 0.5, y: 0.5)),
                presetID: preset.id
            )

            let engine = RenderEngine()
            let rendered = try engine.render(rawImage: raw, shot: shot, preset: preset)

            // Exact center (100, 100) must be red (center dot of targetCircle)
            let dotPx = samplePixelRGBA(rendered.image, x: 100, y: 100)
            try expect(dotPx.r > 200 && dotPx.g < 100, "center dot should be red, got \(dotPx)")

            // Point on outer ring at (120, 100) (radius = 20) must be red
            let ringPx = samplePixelRGBA(rendered.image, x: 120, y: 100)
            try expect(ringPx.r > 200 && ringPx.g < 100, "outer ring should be red, got \(ringPx)")

            // Midpoint between center dot and outer ring (110, 100) should stay white
            let gapPx = samplePixelRGBA(rendered.image, x: 110, y: 100)
            try expect(gapPx.r > 240 && gapPx.g > 240 && gapPx.b > 240, "gap inside ring should stay white, got \(gapPx)")
        }

        runner.run("RenderEngine skips unmoved cursor captured outside window but renders once repositioned") {
            let raw = makeSolidImage(width: 200, height: 200, color: .pureWhite)
            let preset = StylePreset(
                name: "OutsideCursor",
                frameStyle: FrameStyle(borderWidthPx: 0, paddingPx: 0),
                cursorStyle: CursorStyle(isVisible: true, shape: .targetCircle, diameter: 40),
                exportSpec: ExportSpec(scaleMode: .original)
            )
            let outsideShot = Shot(
                title: "Outside",
                sourceAppName: "ChatGPT",
                rawPixelWidth: 200,
                rawPixelHeight: 200,
                backingScale: 1.0,
                capturedCursor: CapturedCursor(
                    originalPosition: NormalizedPoint(x: 1.0, y: 0.5),
                    currentPosition: NormalizedPoint(x: 1.0, y: 0.5),
                    wasInsideWindow: false
                ),
                presetID: preset.id
            )
            let engine = RenderEngine()
            let clean = try engine.render(rawImage: raw, shot: outsideShot, preset: preset)
            let edgePx = samplePixelRGBA(clean.image, x: 199, y: 100)
            try expect(edgePx.r > 240 && edgePx.g > 240 && edgePx.b > 240, "unmoved out-of-window cursor should not paint edge, got \(edgePx)")

            // Once explicitly moved inside, it should render
            var movedShot = outsideShot
            movedShot.capturedCursor?.currentPosition = NormalizedPoint(x: 0.5, y: 0.5)
            let movedRendered = try engine.render(rawImage: raw, shot: movedShot, preset: preset)
            let centerPx = samplePixelRGBA(movedRendered.image, x: 100, y: 100)
            try expect(centerPx.r > 200 && centerPx.g < 100, "repositioned cursor should render red dot, got \(centerPx)")
        }

        runner.run("RenderEngine applies crop, fixedWidth scaling, and 1px border at final resolution") {
            let raw = makeSolidImage(width: 400, height: 300, color: .pureWhite)
            let preset = StylePreset(
                name: "CropScale",
                frameStyle: FrameStyle(borderWidthPx: 1, borderColor: .pureBlack, paddingPx: 0),
                cursorStyle: CursorStyle(isVisible: false),
                exportSpec: ExportSpec(scaleMode: .fixedWidth(300))
            )
            let shot = Shot(
                title: "Crop",
                sourceAppName: "Orca",
                rawPixelWidth: 400,
                rawPixelHeight: 300,
                backingScale: 2.0,
                cropRect: NormalizedRect(x: 0.25, y: 0.25, width: 0.5, height: 0.5),
                presetID: preset.id
            )

            let engine = RenderEngine()
            let rendered = try engine.render(rawImage: raw, shot: shot, preset: preset)
            // Cropped aspect is 200x150 (4:3) -> fixedWidth 300 => content 300x225 -> + 1px border per side => 302x227
            try expect(rendered.image.width == 302, "expected 302, got \(rendered.image.width)")
            try expect(rendered.image.height == 227, "expected 227, got \(rendered.image.height)")
        }

        runner.run("RenderEngine maxWidth(1440) downsamples Retina shots but never upscales smaller crops") {
            let wechatPreset = StylePreset.builtInPresets.first(where: { $0.id == StylePreset.wechatTutorialPresetID })!
            try expect(wechatPreset.exportSpec.scaleMode == .maxWidth(1440), "WeChat preset should use maxWidth(1440)")
            try expect(wechatPreset.exportSpec.format == .png, "WeChat preset should export PNG")
            try expect(wechatPreset.frameStyle.borderWidthPx == 1, "WeChat preset should have 1px border")

            let engine = RenderEngine()

            // Case 1: 2x Retina full window (2400x1800) -> downsamples to 1440x1080 (+2px border = 1442x1082)
            let retinaRaw = makeSolidImage(width: 2400, height: 1800, color: .pureWhite)
            let retinaShot = Shot(
                title: "RetinaFull",
                sourceAppName: "Orca",
                rawPixelWidth: 2400,
                rawPixelHeight: 1800,
                backingScale: 2.0,
                presetID: wechatPreset.id
            )
            let retinaRendered = try engine.render(rawImage: retinaRaw, shot: retinaShot, preset: wechatPreset)
            try expect(retinaRendered.contentSize.width == 1440 && retinaRendered.contentSize.height == 1080, "expected content 1440x1080, got \(retinaRendered.contentSize)")
            try expect(retinaRendered.image.width == 1442 && retinaRendered.image.height == 1082, "expected 1442x1082, got \(retinaRendered.image.width)x\(retinaRendered.image.height)")

            // Case 2: 1x full window (1440x1080) -> stays native 1440x1080 (+2px border = 1442x1082)
            let nativeRaw = makeSolidImage(width: 1440, height: 1080, color: .pureWhite)
            let nativeShot = Shot(
                title: "NativeFull",
                sourceAppName: "Orca",
                rawPixelWidth: 1440,
                rawPixelHeight: 1080,
                backingScale: 1.0,
                presetID: wechatPreset.id
            )
            let nativeRendered = try engine.render(rawImage: nativeRaw, shot: nativeShot, preset: wechatPreset)
            try expect(nativeRendered.contentSize.width == 1440 && nativeRendered.contentSize.height == 1080, "expected native 1440x1080, got \(nativeRendered.contentSize)")

            // Case 3: 1x cropped detail (960x600 <= 1440) -> never upscaled, stays 960x600 (+2px border = 962x602)
            let smallCropShot = Shot(
                title: "SmallCrop",
                sourceAppName: "Orca",
                rawPixelWidth: 1440,
                rawPixelHeight: 1080,
                backingScale: 1.0,
                cropRect: NormalizedRect(x: 0, y: 0, width: 960.0 / 1440.0, height: 600.0 / 1080.0),
                presetID: wechatPreset.id
            )
            let smallRendered = try engine.render(rawImage: nativeRaw, shot: smallCropShot, preset: wechatPreset)
            try expect(smallRendered.contentSize.width == 960 && smallRendered.contentSize.height == 600, "small crop must not upscale, got \(smallRendered.contentSize)")
            try expect(smallRendered.image.width == 962 && smallRendered.image.height == 602, "expected 962x602, got \(smallRendered.image.width)x\(smallRendered.image.height)")
        }

        runner.run("RenderEngine applies privacy blur redaction and vector annotations without crashing") {
            let raw = makeCheckerboardImage(width: 240, height: 180)
            let preset = StylePreset.builtInPresets[0]
            var shot = Shot(
                title: "FullPipeline",
                sourceAppName: "Orca",
                rawPixelWidth: 240,
                rawPixelHeight: 180,
                backingScale: 2.0,
                capturedCursor: CapturedCursor(originalPosition: NormalizedPoint(x: 0.7, y: 0.6)),
                presetID: preset.id
            )
            shot.annotations = [
                .blur(rect: NormalizedRect(x: 0.1, y: 0.1, width: 0.3, height: 0.2)),
                .rectangle(rect: NormalizedRect(x: 0.2, y: 0.3, width: 0.3, height: 0.25)),
                .ellipse(rect: NormalizedRect(x: 0.55, y: 0.2, width: 0.25, height: 0.25)),
                .arrow(start: NormalizedPoint(x: 0.15, y: 0.8), end: NormalizedPoint(x: 0.5, y: 0.5)),
                .stepBadge(at: NormalizedPoint(x: 0.2, y: 0.3), number: 1)
            ]

            let engine = RenderEngine()
            let rendered = try engine.render(rawImage: raw, shot: shot, preset: preset)
            let pngData = try engine.encode(rendered.image, format: .png)
            let jpgData = try engine.encode(rendered.image, format: .jpeg, jpegQuality: 0.9)
            try expect(pngData.count > 200, "PNG output unexpectedly small")
            try expect(jpgData.count > 200, "JPEG output unexpectedly small")
        }

        runner.run("RenderEngine preserves top-to-bottom image orientation (no vertical flip)") {
            // Top half red, bottom half green
            let raw = makeTwoBandImage(width: 100, height: 100, top: ColorRGBA(hex: "#FF0000"), bottom: ColorRGBA(hex: "#00FF00"))
            let preset = StylePreset(
                name: "Orient",
                frameStyle: FrameStyle(borderWidthPx: 0, paddingPx: 0),
                cursorStyle: CursorStyle(isVisible: false),
                exportSpec: ExportSpec(scaleMode: .original)
            )
            let shot = Shot(
                title: "Orient",
                sourceAppName: "Orca",
                rawPixelWidth: 100,
                rawPixelHeight: 100,
                backingScale: 1.0,
                presetID: preset.id
            )
            let engine = RenderEngine()
            let rendered = try engine.render(rawImage: raw, shot: shot, preset: preset)
            let topPx = samplePixelRGBA(rendered.image, x: 50, y: 15)
            let bottomPx = samplePixelRGBA(rendered.image, x: 50, y: 85)
            try expect(topPx.r > 220 && topPx.g < 30, "top band should be red, got \(topPx)")
            try expect(bottomPx.g > 220 && bottomPx.r < 30, "bottom band should be green, got \(bottomPx)")
        }
    }

    // MARK: - Test Image Helpers

    private static func makeSolidImage(width: Int, height: Int, color: ColorRGBA) -> CGImage {
        let ctx = CGContext(
            data: nil, width: width, height: height,
            bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        ctx.setFillColor(color.cgColor)
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return ctx.makeImage()!
    }

    private static func makeRawImageWithTransparentCorners(width: Int, height: Int) -> CGImage {
        let ctx = CGContext(
            data: nil, width: width, height: height,
            bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        ctx.clear(CGRect(x: 0, y: 0, width: width, height: height))
        // Rounded interior leaving top-left/etc. corners transparent (simulating macOS window capture)
        let path = CGPath(
            roundedRect: CGRect(x: 0, y: 0, width: width, height: height),
            cornerWidth: 20, cornerHeight: 20, transform: nil
        )
        ctx.addPath(path)
        ctx.setFillColor(ColorRGBA.tutorialBlue.cgColor)
        ctx.fillPath()
        return ctx.makeImage()!
    }

    private static func makeCheckerboardImage(width: Int, height: Int) -> CGImage {
        let ctx = CGContext(
            data: nil, width: width, height: height,
            bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        for y in stride(from: 0, to: height, by: 10) {
            for x in stride(from: 0, to: width, by: 10) {
                let dark = ((x / 10) + (y / 10)) % 2 == 0
                ctx.setFillColor((dark ? ColorRGBA.pureBlack : ColorRGBA.pureWhite).cgColor)
                ctx.fill(CGRect(x: x, y: y, width: 10, height: 10))
            }
        }
        return ctx.makeImage()!
    }

    private static func makeTwoBandImage(width: Int, height: Int, top: ColorRGBA, bottom: ColorRGBA) -> CGImage {
        let ctx = CGContext(
            data: nil, width: width, height: height,
            bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        // CGContext default origin is bottom-left: bottom half is y in [0, h/2), top half is y in [h/2, h)
        ctx.setFillColor(bottom.cgColor)
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height / 2))
        ctx.setFillColor(top.cgColor)
        ctx.fill(CGRect(x: 0, y: height / 2, width: width, height: height / 2))
        return ctx.makeImage()!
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
        // Crop single top-left pixel (x, y)
        if let single = image.cropping(to: CGRect(x: x, y: y, width: 1, height: 1)) {
            ctx.draw(single, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        }
        return (pixel[0], pixel[1], pixel[2], pixel[3])
    }
}
