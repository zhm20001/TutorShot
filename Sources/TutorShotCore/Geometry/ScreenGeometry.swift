import CoreGraphics
import Foundation

public enum ResizeHandle: Equatable, Sendable {
    case topLeft
    case topRight
    case bottomLeft
    case bottomRight
    case arrowStart
    case arrowEnd
    case body
}

public enum ScreenGeometry {
    /// Converts a point from AppKit screen coordinates (bottom-left of primary screen = 0,0)
    /// to Quartz / AXUIElement screen coordinates (top-left of primary screen = 0,0).
    public static func appKitToQuartzPoint(_ point: CGPoint, primaryScreenHeight: CGFloat) -> CGPoint {
        CGPoint(x: point.x, y: primaryScreenHeight - point.y)
    }

    /// Converts a rect from AppKit screen coordinates (bottom-left origin)
    /// to Quartz / AXUIElement screen coordinates (top-left origin).
    public static func appKitToQuartzRect(_ rect: CGRect, primaryScreenHeight: CGFloat) -> CGRect {
        CGRect(
            x: rect.origin.x,
            y: primaryScreenHeight - (rect.origin.y + rect.height),
            width: rect.width,
            height: rect.height
        )
    }

    /// Converts a rect from Quartz / AXUIElement screen coordinates (top-left origin)
    /// back to AppKit screen coordinates (bottom-left origin).
    public static func quartzToAppKitRect(_ rect: CGRect, primaryScreenHeight: CGFloat) -> CGRect {
        CGRect(
            x: rect.origin.x,
            y: primaryScreenHeight - (rect.origin.y + rect.height),
            width: rect.width,
            height: rect.height
        )
    }

    /// Solves the target window frame in Quartz/AX top-left coordinates given the current window frame,
    /// the screen's usable visible frame (in Quartz top-left coordinates), and the desired WindowSizeSpec.
    /// Guarantees the resulting rect fits strictly inside `visibleFrame` while preserving the requested aspect ratio.
    public static func solveTargetWindowFrame(
        currentFrame: CGRect,
        visibleFrame: CGRect,
        spec: WindowSizeSpec,
        reserveRightWidth: CGFloat = 0,
        margin: CGFloat = 12
    ) -> CGRect {
        let usable = CGRect(
            x: visibleFrame.minX + margin,
            y: visibleFrame.minY + margin,
            width: max(200, visibleFrame.width - margin * 2 - max(0, reserveRightWidth)),
            height: max(150, visibleFrame.height - margin * 2)
        )

        switch spec {
        case .keepCurrent:
            return clampOrigin(currentFrame, inside: usable)

        case let .fixedSize(targetW, targetH):
            guard targetW > 0, targetH > 0 else { return currentFrame }
            let ratio = CGFloat(targetW / targetH)
            var width = CGFloat(targetW)
            var height = CGFloat(targetH)
            let maxW = floor(usable.width)
            let maxH = floor(usable.height)
            if width > maxW || height > maxH {
                let fitted = fitAspect(ratio: ratio, inside: CGSize(width: maxW, height: maxH))
                width = fitted.width
                height = fitted.height
            }
            let proposed = CGRect(x: currentFrame.minX, y: currentFrame.minY, width: width.rounded(), height: height.rounded())
            return clampOrigin(proposed, inside: usable)

        case let .aspectRatio(wRatio, hRatio):
            guard wRatio > 0, hRatio > 0 else { return currentFrame }
            let ratio = CGFloat(wRatio / hRatio)
            // Keep current width as the anchor when possible, computing height from ratio.
            // If current width is tiny or exceeds usable area, fit cleanly within usable area.
            var width = min(max(currentFrame.width, 480), usable.width)
            var height = (width / ratio).rounded()
            if height > usable.height {
                height = usable.height.rounded(.down)
                width = (height * ratio).rounded()
            }
            if width > usable.width {
                let fitted = fitAspect(ratio: ratio, inside: usable.size)
                width = fitted.width
                height = fitted.height
            }
            let proposed = CGRect(x: currentFrame.minX, y: currentFrame.minY, width: width, height: height)
            return clampOrigin(proposed, inside: usable)
        }
    }

    public static func fitAspect(ratio: CGFloat, inside bounds: CGSize) -> CGSize {
        guard ratio > 0, bounds.width > 0, bounds.height > 0 else { return bounds }
        let maxW = floor(bounds.width)
        let maxH = floor(bounds.height)
        guard maxW > 0, maxH > 0 else { return bounds }
        let boundsRatio = maxW / maxH
        if boundsRatio >= ratio {
            let h = maxH
            let w = min(maxW, (h * ratio).rounded())
            return CGSize(width: w, height: h)
        } else {
            let w = maxW
            let h = min(maxH, (w / ratio).rounded())
            return CGSize(width: w, height: h)
        }
    }

    public static func clampOrigin(_ rect: CGRect, inside container: CGRect) -> CGRect {
        let clampedW = min(rect.width, container.width)
        let clampedH = min(rect.height, container.height)
        let x = min(max(rect.minX, container.minX), container.maxX - clampedW)
        let y = min(max(rect.minY, container.minY), container.maxY - clampedH)
        return CGRect(x: x.rounded(), y: y.rounded(), width: clampedW.rounded(), height: clampedH.rounded())
    }

    /// Computes a compact right-docked frame in AppKit screen coordinates for the Mini Capture window.
    public static func miniCaptureWindowAppKitFrame(
        visibleAppKitFrame: CGRect,
        width: CGFloat = 290,
        height: CGFloat = 520,
        margin: CGFloat = 16
    ) -> CGRect {
        let clampedW = min(width, visibleAppKitFrame.width - margin * 2)
        let clampedH = min(height, visibleAppKitFrame.height - margin * 2)
        let x = visibleAppKitFrame.maxX - clampedW - margin
        let y = visibleAppKitFrame.maxY - clampedH - margin
        return CGRect(x: x.rounded(), y: y.rounded(), width: clampedW.rounded(), height: clampedH.rounded())
    }

    /// Computes normalized cursor coordinate inside a window (Quartz top-left coordinates).
    /// Returns `(point, isInside)`.
    public static func windowRelativeNormalizedPoint(
        quartzCursorPoint: CGPoint,
        quartzWindowFrame: CGRect
    ) -> (point: NormalizedPoint, isInside: Bool) {
        guard quartzWindowFrame.width > 0, quartzWindowFrame.height > 0 else {
            return (NormalizedPoint(x: 0.5, y: 0.5), false)
        }
        let nx = Double((quartzCursorPoint.x - quartzWindowFrame.minX) / quartzWindowFrame.width)
        let ny = Double((quartzCursorPoint.y - quartzWindowFrame.minY) / quartzWindowFrame.height)
        let inside = nx >= 0 && nx <= 1 && ny >= 0 && ny <= 1
        return (NormalizedPoint(x: nx, y: ny).clampedToUnit, inside)
    }

    /// Computes exact pixel crop rectangle on the raw image (top-left pixel coordinates).
    public static func rawPixelCropRect(
        rawWidth: Int,
        rawHeight: Int,
        cropRect: NormalizedRect?
    ) -> CGRect {
        let full = CGRect(x: 0, y: 0, width: rawWidth, height: rawHeight)
        guard let crop = cropRect?.clampedToUnit, crop.width > 0.001, crop.height > 0.001 else {
            return full
        }
        let x = floor(crop.x * Double(rawWidth))
        let y = floor(crop.y * Double(rawHeight))
        let maxX = ceil(crop.maxX * Double(rawWidth))
        let maxY = ceil(crop.maxY * Double(rawHeight))
        let w = max(1, min(Double(rawWidth) - x, maxX - x))
        let h = max(1, min(Double(rawHeight) - y, maxY - y))
        return CGRect(x: x, y: y, width: w, height: h)
    }

    /// Computes the output pixel dimensions of the image content (prior to adding FrameStyle border/padding).
    public static func outputContentPixelSize(
        croppedPixelSize: CGSize,
        backingScale: Double,
        scaleMode: ExportScaleMode
    ) -> CGSize {
        let baseW = max(1, croppedPixelSize.width)
        let baseH = max(1, croppedPixelSize.height)
        let safeScale = max(1.0, backingScale)

        switch scaleMode {
        case .original:
            return CGSize(width: baseW.rounded(), height: baseH.rounded())
        case .logical1x:
            let w = max(1, (baseW / safeScale).rounded())
            let h = max(1, (baseH / safeScale).rounded())
            return CGSize(width: w, height: h)
        case let .fixedWidth(targetWidth):
            let clampedW = CGFloat(max(64, targetWidth))
            let ratio = clampedW / baseW
            let h = max(1, (baseH * ratio).rounded())
            return CGSize(width: clampedW, height: h)
        case let .maxWidth(limitWidth):
            let clampedLimit = CGFloat(max(64, limitWidth))
            if baseW > clampedLimit {
                let ratio = clampedLimit / baseW
                let h = max(1, (baseH * ratio).rounded())
                return CGSize(width: clampedLimit, height: h)
            } else {
                return CGSize(width: baseW.rounded(), height: baseH.rounded())
            }
        }
    }

    /// Maps a normalized point in raw image space (top-left [0,1]) to cropped+scaled output content pixel space (top-left).
    public static func rawNormalizedToContentPixel(
        _ point: NormalizedPoint,
        cropRect: NormalizedRect?,
        contentSize: CGSize
    ) -> CGPoint {
        let crop = cropRect?.clampedToUnit ?? .full
        let cropW = max(0.0001, crop.width)
        let cropH = max(0.0001, crop.height)
        let relX = (point.x - crop.x) / cropW
        let relY = (point.y - crop.y) / cropH
        return CGPoint(x: relX * contentSize.width, y: relY * contentSize.height)
    }

    /// Maps a point in cropped+scaled output content pixel space (top-left) back to raw-image normalized space [0,1].
    public static func contentPixelToRawNormalized(
        _ pixelPoint: CGPoint,
        cropRect: NormalizedRect?,
        contentSize: CGSize
    ) -> NormalizedPoint {
        let crop = cropRect?.clampedToUnit ?? .full
        let safeW = max(1.0, contentSize.width)
        let safeH = max(1.0, contentSize.height)
        let relX = Double(pixelPoint.x / safeW)
        let relY = Double(pixelPoint.y / safeH)
        return NormalizedPoint(
            x: crop.x + relX * crop.width,
            y: crop.y + relY * crop.height
        )
    }

    /// Maps a normalized rect in raw image space to output content pixel space (top-left).
    public static func rawNormalizedToContentPixelRect(
        _ rect: NormalizedRect,
        cropRect: NormalizedRect?,
        contentSize: CGSize
    ) -> CGRect {
        let s = rect.standardized
        let tl = rawNormalizedToContentPixel(NormalizedPoint(x: s.minX, y: s.minY), cropRect: cropRect, contentSize: contentSize)
        let br = rawNormalizedToContentPixel(NormalizedPoint(x: s.maxX, y: s.maxY), cropRect: cropRect, contentSize: contentSize)
        return CGRect(x: tl.x, y: tl.y, width: br.x - tl.x, height: br.y - tl.y)
    }

    /// Computes distance from a point to a line segment in pixel coordinates.
    public static func distancePointToSegment(point: CGPoint, start: CGPoint, end: CGPoint) -> CGFloat {
        let dx = end.x - start.x
        let dy = end.y - start.y
        let lenSq = dx * dx + dy * dy
        if lenSq < 0.0001 {
            return hypot(point.x - start.x, point.y - start.y)
        }
        let t = max(0, min(1, ((point.x - start.x) * dx + (point.y - start.y) * dy) / lenSq))
        let proj = CGPoint(x: start.x + t * dx, y: start.y + t * dy)
        return hypot(point.x - proj.x, point.y - proj.y)
    }

    /// Hit-tests an annotation in content pixel coordinates (top-left origin).
    public static func hitTest(
        annotation: AnnotationItem,
        at point: CGPoint,
        cropRect: NormalizedRect?,
        contentSize: CGSize,
        scaleFactor: CGFloat,
        handleRadius: CGFloat = 10
    ) -> ResizeHandle? {
        switch annotation.kind {
        case .arrow:
            guard let sp = annotation.startPoint, let ep = annotation.endPoint else { return nil }
            let p1 = rawNormalizedToContentPixel(sp, cropRect: cropRect, contentSize: contentSize)
            let p2 = rawNormalizedToContentPixel(ep, cropRect: cropRect, contentSize: contentSize)
            if hypot(point.x - p1.x, point.y - p1.y) <= handleRadius { return .arrowStart }
            if hypot(point.x - p2.x, point.y - p2.y) <= handleRadius { return .arrowEnd }
            let hitThreshold = max(10, CGFloat(annotation.lineWidth) * scaleFactor + 6)
            if distancePointToSegment(point: point, start: p1, end: p2) <= hitThreshold {
                return .body
            }
            return nil

        case .stepBadge:
            let center = rawNormalizedToContentPixel(annotation.rect.center, cropRect: cropRect, contentSize: contentSize)
            let radius = max(14, CGFloat(annotation.badgeSize) * scaleFactor * 0.6)
            return hypot(point.x - center.x, point.y - center.y) <= radius ? .body : nil

        case .rectangle, .ellipse, .blur:
            let r = rawNormalizedToContentPixelRect(annotation.rect, cropRect: cropRect, contentSize: contentSize)
            let corners: [(CGPoint, ResizeHandle)] = [
                (CGPoint(x: r.minX, y: r.minY), .topLeft),
                (CGPoint(x: r.maxX, y: r.minY), .topRight),
                (CGPoint(x: r.minX, y: r.maxY), .bottomLeft),
                (CGPoint(x: r.maxX, y: r.maxY), .bottomRight)
            ]
            for (corner, handle) in corners {
                if hypot(point.x - corner.x, point.y - corner.y) <= handleRadius {
                    return handle
                }
            }
            if annotation.kind == .blur {
                return r.insetBy(dx: -4, dy: -4).contains(point) ? .body : nil
            }
            // For outline shapes (red box / red circle), allow hitting either the border OR inside for intuitive drag.
            let expanded = r.insetBy(dx: -max(8, CGFloat(annotation.lineWidth) * scaleFactor), dy: -max(8, CGFloat(annotation.lineWidth) * scaleFactor))
            return expanded.contains(point) ? .body : nil
        }
    }

    /// Constrains an end point when Shift is held during annotation creation.
    public static func constrainShiftDrag(
        start: CGPoint,
        current: CGPoint,
        for kind: AnnotationKind
    ) -> CGPoint {
        let dx = current.x - start.x
        let dy = current.y - start.y
        switch kind {
        case .ellipse, .rectangle, .blur:
            let side = max(abs(dx), abs(dy))
            return CGPoint(
                x: start.x + (dx >= 0 ? side : -side),
                y: start.y + (dy >= 0 ? side : -side)
            )
        case .arrow:
            // Snap to nearest 45-degree angle
            let angle = atan2(dy, dx)
            let snapped = (angle / (.pi / 4)).rounded() * (.pi / 4)
            let dist = hypot(dx, dy)
            return CGPoint(
                x: start.x + cos(snapped) * dist,
                y: start.y + sin(snapped) * dist
            )
        case .stepBadge:
            return current
        }
    }
}
