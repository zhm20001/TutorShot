import AppKit
import CoreGraphics
import CoreImage
import CoreText
import Foundation
import ImageIO
import UniformTypeIdentifiers

public enum RenderEngineError: Error, LocalizedError {
    case contextCreationFailed
    case imageExtractionFailed
    case encodingFailed

    public var errorDescription: String? {
        switch self {
        case .contextCreationFailed:
            return "无法创建图像渲染上下文。"
        case .imageExtractionFailed:
            return "渲染引擎未能生成输出图像。"
        case .encodingFailed:
            return "导出图像编码失败。"
        }
    }
}

public struct RenderedResult: Sendable {
    public let image: CGImage
    public let contentSize: CGSize
    public let contentOrigin: CGPoint
    public let vectorScale: CGFloat

    public init(image: CGImage, contentSize: CGSize, contentOrigin: CGPoint, vectorScale: CGFloat) {
        self.image = image
        self.contentSize = contentSize
        self.contentOrigin = contentOrigin
        self.vectorScale = vectorScale
    }
}

public final class RenderEngine: @unchecked Sendable {
    private let ciContext: CIContext

    public init() {
        self.ciContext = CIContext(options: [.useSoftwareRenderer: false])
    }

    public func render(
        rawImage: CGImage,
        shot: Shot,
        preset: StylePreset,
        overrideScaleMode: ExportScaleMode? = nil,
        overrideFrameStyle: FrameStyle? = nil,
        includeAnnotations: Bool = true,
        includeCursor: Bool = true
    ) throws -> RenderedResult {
        let frameStyle = overrideFrameStyle ?? shot.effectiveFrameStyle(using: preset)
        let cursorStyle = shot.effectiveCursorStyle(using: preset)
        let exportSpec = shot.effectiveExportSpec(using: preset)
        let scaleMode = overrideScaleMode ?? exportSpec.scaleMode

        // 1. Apply privacy blur/pixelate redactions in raw image space
        let blurItems = includeAnnotations ? shot.annotations.filter { $0.kind == .blur } : []
        let redactedRaw = applyBlurRedactions(to: rawImage, items: blurItems, backingScale: shot.backingScale)

        // 2. Apply crop
        let cropPixelRect = ScreenGeometry.rawPixelCropRect(
            rawWidth: redactedRaw.width,
            rawHeight: redactedRaw.height,
            cropRect: shot.cropRect
        )
        let croppedImage = redactedRaw.cropping(to: cropPixelRect) ?? redactedRaw

        // 3. Compute final output content size & logical-to-output scale factor
        let contentSize = ScreenGeometry.outputContentPixelSize(
            croppedPixelSize: CGSize(width: croppedImage.width, height: croppedImage.height),
            backingScale: shot.backingScale,
            scaleMode: scaleMode
        )
        let logicalCroppedWidth = CGFloat(croppedImage.width) / CGFloat(max(1.0, shot.backingScale))
        let vectorScale = contentSize.width / max(1.0, logicalCroppedWidth)

        // 4. Final canvas dimensions including outer pixel border & padding
        let inset = frameStyle.totalInsetPerSide
        let finalW = max(1, Int(contentSize.width.rounded()) + inset * 2)
        let finalH = max(1, Int(contentSize.height.rounded()) + inset * 2)

        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: finalW,
            height: finalH,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            throw RenderEngineError.contextCreationFailed
        }

        ctx.interpolationQuality = .high
        ctx.setAllowsAntialiasing(true)
        ctx.setShouldAntialias(true)

        // Flip to top-left origin coordinate space for clean, consistent geometry
        ctx.translateBy(x: 0, y: CGFloat(finalH))
        ctx.scaleBy(x: 1, y: -1)

        let canvasRect = CGRect(x: 0, y: 0, width: CGFloat(finalW), height: CGFloat(finalH))
        let contentOrigin = CGPoint(x: CGFloat(inset), y: CGFloat(inset))
        let contentRect = CGRect(origin: contentOrigin, size: contentSize)

        // 5. Fill background / handle macOS window rounded-corner transparency
        let bw = CGFloat(frameStyle.borderWidthPx)
        let innerFrameRect = canvasRect.insetBy(dx: bw, dy: bw)

        switch frameStyle.cornerMode {
        case .fillCornersOpaque:
            // Guarantee zero transparent pixels anywhere in the output image
            let opaqueBG = frameStyle.backgroundColor.withAlpha(1.0).cgColor
            ctx.setFillColor(opaqueBG)
            ctx.fill(canvasRect)

        case let .roundedClip(radiusPx, transparentOuter):
            if !transparentOuter {
                ctx.setFillColor(frameStyle.backgroundColor.withAlpha(1.0).cgColor)
                ctx.fill(canvasRect)
            }
            let innerRadius = max(0, CGFloat(radiusPx) - bw)
            let clipPath = CGPath(
                roundedRect: innerFrameRect,
                cornerWidth: min(innerRadius, innerFrameRect.width / 2),
                cornerHeight: min(innerRadius, innerFrameRect.height / 2),
                transform: nil
            )
            ctx.saveGState()
            ctx.addPath(clipPath)
            ctx.clip()
            ctx.setFillColor(frameStyle.backgroundColor.withAlpha(1.0).cgColor)
            ctx.fill(innerFrameRect)
        }

        // 6. Draw cropped & scaled window image into contentRect
        drawImageTopLeft(croppedImage, in: contentRect, context: ctx)

        // 7. Draw vector annotations clipped to contentRect
        if includeAnnotations {
            ctx.saveGState()
            ctx.clip(to: contentRect)
            ctx.translateBy(x: contentRect.minX, y: contentRect.minY)
            for item in shot.annotations where item.kind != .blur {
                drawAnnotation(
                    item,
                    cropRect: shot.cropRect,
                    contentSize: contentSize,
                    vectorScale: vectorScale,
                    in: ctx
                )
            }
            ctx.restoreGState()
        }

        // 8. Draw custom cursor overlay (skip unmoved cursors captured outside the target window)
        if includeCursor, cursorStyle.isVisible, let cursor = shot.capturedCursor, cursor.shouldRender {
            let cursorPixel = ScreenGeometry.rawNormalizedToContentPixel(
                cursor.currentPosition,
                cropRect: shot.cropRect,
                contentSize: contentSize
            )
            let margin = CGFloat(cursorStyle.diameter) * vectorScale
            let expandedBounds = CGRect(origin: .zero, size: contentSize).insetBy(dx: -margin, dy: -margin)
            if expandedBounds.contains(cursorPixel) {
                ctx.saveGState()
                ctx.clip(to: contentRect)
                ctx.translateBy(x: contentRect.minX, y: contentRect.minY)
                drawCursor(
                    at: cursorPixel,
                    style: cursorStyle,
                    vectorScale: vectorScale,
                    in: ctx
                )
                ctx.restoreGState()
            }
        }

        if case .roundedClip = frameStyle.cornerMode {
            ctx.restoreGState()
        }

        // 9. Draw exact pixel-aligned outer border ring (e.g., 1px or 2px sharp border)
        if frameStyle.borderWidthPx > 0 {
            ctx.saveGState()
            ctx.setStrokeColor(frameStyle.borderColor.cgColor)
            ctx.setLineWidth(bw)
            let strokeRect = canvasRect.insetBy(dx: bw / 2.0, dy: bw / 2.0)

            switch frameStyle.cornerMode {
            case .fillCornersOpaque:
                // Turn off anti-aliasing for integer-aligned crisp straight pixel borders
                ctx.setShouldAntialias(false)
                ctx.stroke(strokeRect)
                ctx.setShouldAntialias(true)
            case let .roundedClip(radiusPx, _):
                let r = min(max(0, CGFloat(radiusPx) - bw / 2.0), min(strokeRect.width, strokeRect.height) / 2.0)
                let borderPath = CGPath(roundedRect: strokeRect, cornerWidth: r, cornerHeight: r, transform: nil)
                ctx.addPath(borderPath)
                ctx.strokePath()
            }
            ctx.restoreGState()
        }

        guard let outputImage = ctx.makeImage() else {
            throw RenderEngineError.imageExtractionFailed
        }

        return RenderedResult(
            image: outputImage,
            contentSize: contentSize,
            contentOrigin: contentOrigin,
            vectorScale: vectorScale
        )
    }

    public func encode(
        _ image: CGImage,
        format: ExportFormat,
        jpegQuality: Double = 0.92
    ) throws -> Data {
        let data = NSMutableData()
        let utType: UTType = (format == .png) ? .png : .jpeg
        guard let dest = CGImageDestinationCreateWithData(data as CFMutableData, utType.identifier as CFString, 1, nil) else {
            throw RenderEngineError.encodingFailed
        }
        var properties: [CFString: Any] = [:]
        if format == .jpeg {
            properties[kCGImageDestinationLossyCompressionQuality] = min(max(jpegQuality, 0.1), 1.0)
        }
        CGImageDestinationAddImage(dest, image, properties as CFDictionary)
        guard CGImageDestinationFinalize(dest) else {
            throw RenderEngineError.encodingFailed
        }
        return data as Data
    }

    public func exportToURL(
        rawImage: CGImage,
        shot: Shot,
        preset: StylePreset,
        destinationURL: URL
    ) throws {
        let spec = shot.effectiveExportSpec(using: preset)
        let rendered = try render(rawImage: rawImage, shot: shot, preset: preset)
        let data = try encode(rendered.image, format: spec.format, jpegQuality: spec.jpegQuality)
        try data.write(to: destinationURL, options: .atomic)
    }

    // MARK: - Blur / Pixelate Redactions

    private func applyBlurRedactions(
        to rawImage: CGImage,
        items: [AnnotationItem],
        backingScale: Double
    ) -> CGImage {
        guard !items.isEmpty else { return rawImage }

        let rawW = CGFloat(rawImage.width)
        let rawH = CGFloat(rawImage.height)
        let extent = CGRect(x: 0, y: 0, width: rawW, height: rawH)
        var composite = CIImage(cgImage: rawImage)

        for item in items {
            let norm = item.rect.clampedToUnit
            guard norm.width > 0.001, norm.height > 0.001 else { continue }
            let x = floor(norm.x * rawW)
            let topY = floor(norm.y * rawH)
            let w = ceil(norm.width * rawW)
            let h = ceil(norm.height * rawH)
            // Convert top-left rect to CoreImage bottom-left origin
            let ciRect = CGRect(x: x, y: max(0, rawH - (topY + h)), width: w, height: h)
                .intersection(extent)
            guard !ciRect.isEmpty else { continue }

            let intensity = max(2.0, item.blurIntensity) * max(1.0, backingScale)
            let filtered: CIImage
            switch item.blurKind {
            case .gaussian:
                filtered = composite
                    .clampedToExtent()
                    .applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: intensity])
                    .cropped(to: ciRect)
            case .pixelate:
                filtered = composite
                    .clampedToExtent()
                    .applyingFilter("CIPixellate", parameters: [kCIInputScaleKey: max(6.0, intensity * 0.9)])
                    .cropped(to: ciRect)
            }
            composite = filtered.composited(over: composite)
        }

        return ciContext.createCGImage(composite, from: extent) ?? rawImage
    }

    // MARK: - Image Drawing Helper

    private func drawImageTopLeft(_ image: CGImage, in rect: CGRect, context ctx: CGContext) {
        ctx.saveGState()
        ctx.translateBy(x: rect.minX, y: rect.maxY)
        ctx.scaleBy(x: 1, y: -1)
        ctx.draw(image, in: CGRect(origin: .zero, size: rect.size))
        ctx.restoreGState()
    }

    // MARK: - Vector Annotations

    private func drawAnnotation(
        _ item: AnnotationItem,
        cropRect: NormalizedRect?,
        contentSize: CGSize,
        vectorScale: CGFloat,
        in ctx: CGContext
    ) {
        let lw = max(1.0, CGFloat(item.lineWidth) * vectorScale)
        ctx.saveGState()
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)

        switch item.kind {
        case .rectangle:
            let r = ScreenGeometry.rawNormalizedToContentPixelRect(item.rect, cropRect: cropRect, contentSize: contentSize)
            guard r.width > 1, r.height > 1 else { break }
            let cr = min(CGFloat(item.cornerRadius) * vectorScale, min(r.width, r.height) / 2.0)
            let path = CGPath(roundedRect: r, cornerWidth: cr, cornerHeight: cr, transform: nil)
            // Soft translucent interior highlight for visual clarity? Keep subtle 0% by default so UI stays crisp.
            ctx.setStrokeColor(item.color.cgColor)
            ctx.setLineWidth(lw)
            ctx.addPath(path)
            ctx.strokePath()

        case .ellipse:
            let r = ScreenGeometry.rawNormalizedToContentPixelRect(item.rect, cropRect: cropRect, contentSize: contentSize)
            guard r.width > 1, r.height > 1 else { break }
            ctx.setStrokeColor(item.color.cgColor)
            ctx.setLineWidth(lw)
            ctx.strokeEllipse(in: r)

        case .arrow:
            guard let sp = item.startPoint, let ep = item.endPoint else { break }
            let start = ScreenGeometry.rawNormalizedToContentPixel(sp, cropRect: cropRect, contentSize: contentSize)
            let end = ScreenGeometry.rawNormalizedToContentPixel(ep, cropRect: cropRect, contentSize: contentSize)
            let dx = end.x - start.x
            let dy = end.y - start.y
            let length = hypot(dx, dy)
            guard length > 2 else { break }

            let angle = atan2(dy, dx)
            let headLength = max(lw * 4.2, 14.0 * vectorScale)
            let headWidth = max(lw * 3.0, 10.0 * vectorScale)
            let effectiveHeadLen = min(headLength, length * 0.55)

            let shaftEnd = CGPoint(
                x: end.x - cos(angle) * (effectiveHeadLen * 0.78),
                y: end.y - sin(angle) * (effectiveHeadLen * 0.78)
            )

            // Draw shaft
            ctx.setStrokeColor(item.color.cgColor)
            ctx.setLineWidth(lw)
            ctx.move(to: start)
            ctx.addLine(to: shaftEnd)
            ctx.strokePath()

            // Draw filled triangular head
            let perpX = -sin(angle)
            let perpY = cos(angle)
            let baseCenter = CGPoint(
                x: end.x - cos(angle) * effectiveHeadLen,
                y: end.y - sin(angle) * effectiveHeadLen
            )
            let leftWing = CGPoint(x: baseCenter.x + perpX * (headWidth / 2), y: baseCenter.y + perpY * (headWidth / 2))
            let rightWing = CGPoint(x: baseCenter.x - perpX * (headWidth / 2), y: baseCenter.y - perpY * (headWidth / 2))

            ctx.setFillColor(item.color.cgColor)
            ctx.beginPath()
            ctx.move(to: end)
            ctx.addLine(to: leftWing)
            ctx.addLine(to: rightWing)
            ctx.closePath()
            ctx.fillPath()

        case .stepBadge:
            let center = ScreenGeometry.rawNormalizedToContentPixel(item.rect.center, cropRect: cropRect, contentSize: contentSize)
            let diameter = max(16.0, CGFloat(item.badgeSize) * vectorScale)
            let radius = diameter / 2.0
            let circleRect = CGRect(x: center.x - radius, y: center.y - radius, width: diameter, height: diameter)

            // Subtle white outer halo for separation on dark/busy backgrounds
            ctx.setStrokeColor(ColorRGBA.pureWhite.withAlpha(0.92).cgColor)
            ctx.setLineWidth(max(1.5, 2.0 * vectorScale))
            ctx.setFillColor(item.color.cgColor)
            ctx.fillEllipse(in: circleRect)
            ctx.strokeEllipse(in: circleRect)

            // Draw centered step numeral using CoreText (un-flip locally)
            let text = "\(item.stepNumber)"
            let fontSize = diameter * 0.56
            let font = CTFontCreateWithName("SFProDisplay-Bold" as CFString, fontSize, nil)
            let attributes: [NSAttributedString.Key: Any] = [
                NSAttributedString.Key(kCTFontAttributeName as String): font,
                NSAttributedString.Key(kCTForegroundColorAttributeName as String): item.textColor.cgColor
            ]
            let attrString = NSAttributedString(string: text, attributes: attributes)
            let line = CTLineCreateWithAttributedString(attrString)
            let bounds = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)

            ctx.saveGState()
            ctx.translateBy(x: center.x, y: center.y)
            ctx.scaleBy(x: 1, y: -1)
            let drawX = -bounds.width / 2.0 - bounds.origin.x
            let drawY = -bounds.height / 2.0 - bounds.origin.y
            ctx.textPosition = CGPoint(x: drawX, y: drawY)
            CTLineDraw(line, ctx)
            ctx.restoreGState()

        case .blur:
            break
        }

        ctx.restoreGState()
    }

    // MARK: - Custom Cursor Drawing

    private func drawCursor(
        at point: CGPoint,
        style: CursorStyle,
        vectorScale: CGFloat,
        in ctx: CGContext
    ) {
        let diameter = CGFloat(style.diameter) * vectorScale
        let radius = diameter / 2.0
        let ringWidth = max(1.0, CGFloat(style.ringLineWidth) * vectorScale)
        let dotRadius = max(1.5, CGFloat(style.centerDotRadius) * vectorScale)
        let haloWidth = max(1.0, 1.5 * vectorScale)

        ctx.saveGState()
        let ringRect = CGRect(x: point.x - radius, y: point.y - radius, width: diameter, height: diameter)
        let dotRect = CGRect(x: point.x - dotRadius, y: point.y - dotRadius, width: dotRadius * 2, height: dotRadius * 2)

        switch style.shape {
        case .targetCircle:
            // Translucent inner fill
            if style.fillOpacity > 0.001 {
                ctx.setFillColor(style.primaryColor.withAlpha(style.fillOpacity).cgColor)
                ctx.fillEllipse(in: ringRect)
            }
            // High-contrast accent halo behind outer ring
            ctx.setStrokeColor(style.accentColor.withAlpha(0.88).cgColor)
            ctx.setLineWidth(ringWidth + haloWidth * 2)
            ctx.strokeEllipse(in: ringRect)
            // Primary outer circle
            ctx.setStrokeColor(style.primaryColor.cgColor)
            ctx.setLineWidth(ringWidth)
            ctx.strokeEllipse(in: ringRect)
            // Center dot with crisp halo
            ctx.setFillColor(style.accentColor.withAlpha(0.95).cgColor)
            ctx.fillEllipse(in: dotRect.insetBy(dx: -haloWidth, dy: -haloWidth))
            ctx.setFillColor(style.primaryColor.cgColor)
            ctx.fillEllipse(in: dotRect)

        case .hollowRing:
            ctx.setStrokeColor(style.accentColor.withAlpha(0.88).cgColor)
            ctx.setLineWidth(ringWidth + haloWidth * 2)
            ctx.strokeEllipse(in: ringRect)
            ctx.setStrokeColor(style.primaryColor.cgColor)
            ctx.setLineWidth(ringWidth)
            ctx.strokeEllipse(in: ringRect)

        case .solidDot:
            let solidR = max(dotRadius * 2.0, radius * 0.45)
            let solidRect = CGRect(x: point.x - solidR, y: point.y - solidR, width: solidR * 2, height: solidR * 2)
            ctx.setFillColor(style.primaryColor.cgColor)
            ctx.fillEllipse(in: solidRect)
            ctx.setStrokeColor(style.accentColor.cgColor)
            ctx.setLineWidth(max(1.5, 2.0 * vectorScale))
            ctx.strokeEllipse(in: solidRect)

        case .spotlight:
            let outerGlowR = radius * 1.35
            let glowRect = CGRect(x: point.x - outerGlowR, y: point.y - outerGlowR, width: outerGlowR * 2, height: outerGlowR * 2)
            ctx.setFillColor(style.primaryColor.withAlpha(max(0.16, style.fillOpacity)).cgColor)
            ctx.fillEllipse(in: glowRect)
            ctx.setStrokeColor(style.primaryColor.withAlpha(0.45).cgColor)
            ctx.setLineWidth(ringWidth * 0.8)
            ctx.strokeEllipse(in: glowRect)
            ctx.setStrokeColor(style.primaryColor.cgColor)
            ctx.setLineWidth(ringWidth)
            ctx.strokeEllipse(in: ringRect)
            ctx.setFillColor(style.primaryColor.cgColor)
            ctx.fillEllipse(in: dotRect)

        case .arrow:
            // Draw crisp custom vector pointer anchored with tip at `point`
            let scale = diameter / 32.0
            let path = CGMutablePath()
            path.move(to: point)
            path.addLine(to: CGPoint(x: point.x, y: point.y + 24 * scale))
            path.addLine(to: CGPoint(x: point.x + 6.5 * scale, y: point.y + 18.5 * scale))
            path.addLine(to: CGPoint(x: point.x + 11.5 * scale, y: point.y + 28.5 * scale))
            path.addLine(to: CGPoint(x: point.x + 15.0 * scale, y: point.y + 26.8 * scale))
            path.addLine(to: CGPoint(x: point.x + 10.2 * scale, y: point.y + 16.8 * scale))
            path.addLine(to: CGPoint(x: point.x + 18.0 * scale, y: point.y + 16.5 * scale))
            path.closeSubpath()

            ctx.setLineJoin(.round)
            ctx.setLineWidth(max(1.5, 2.2 * vectorScale))
            ctx.setStrokeColor(style.accentColor.cgColor)
            ctx.setFillColor(style.primaryColor.cgColor)
            ctx.addPath(path)
            ctx.drawPath(using: .fillStroke)
        }

        ctx.restoreGState()
    }
}
