import AppKit
import CoreGraphics
import SwiftUI
import TutorShotCore

public struct EditorCanvasView: NSViewRepresentable {
    public let state: AppState
    public let previewVersion: Int
    public let activeTool: EditorTool
    public let selectedAnnotationID: UUID?
    public let cropAspectPreset: CropAspectPreset
    public let zoomLevel: CGFloat
    public let fitToWindow: Bool

    public func makeNSView(context: Context) -> EditorCanvasNSView {
        let view = EditorCanvasNSView(state: state)
        return view
    }

    public func updateNSView(_ nsView: EditorCanvasNSView, context: Context) {
        nsView.syncFromState()
    }
}

@MainActor
public final class EditorCanvasNSView: NSView {
    private let state: AppState

    private enum DragOperation {
        case none
        case creatingAnnotation(kind: AnnotationKind, startContentPx: CGPoint, currentContentPx: CGPoint)
        case movingAnnotation(id: UUID, handle: ResizeHandle, startContentPx: CGPoint, original: AnnotationItem)
        case movingCursor(didRecordUndo: Bool)
        case editingCrop(handle: ResizeHandle?, startRawNorm: NormalizedPoint, originalCrop: NormalizedRect)
    }

    private var dragOp: DragOperation = .none
    private var liveCropDraft: NormalizedRect?
    private var lastDisplayImageRect: CGRect = .zero

    public override var isFlipped: Bool { true }
    public override var acceptsFirstResponder: Bool { true }

    public init(state: AppState) {
        self.state = state
        super.init(frame: .zero)
        wantsLayer = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    public func syncFromState() {
        if state.activeTool == .crop {
            if case .none = dragOp {
                if let existingCrop = state.selectedShot?.cropRect {
                    liveCropDraft = existingCrop
                } else if liveCropDraft == nil {
                    liveCropDraft = NormalizedRect(x: 0.08, y: 0.08, width: 0.84, height: 0.84)
                }
            }
        } else {
            liveCropDraft = nil
        }
        window?.invalidateCursorRects(for: self)
        needsDisplay = true
    }

    public override func resetCursorRects() {
        let cursor: NSCursor
        switch state.activeTool {
        case .select:
            cursor = .arrow
        case .crop, .rectangle, .ellipse, .arrow, .blur, .cursor, .stepBadge:
            cursor = .crosshair
        }
        addCursorRect(bounds, cursor: cursor)
    }

    public override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }

        // Clean studio canvas backdrop
        ctx.setFillColor(NSColor(calibratedWhite: 0.14, alpha: 1.0).cgColor)
        ctx.fill(bounds)

        guard let shot = state.selectedShot else { return }

        if state.activeTool == .crop, let rawImage = state.uncroppedRawPreview {
            drawCropStage(rawImage: rawImage, shot: shot, in: ctx)
        } else if let rendered = state.renderedResult {
            drawNormalStage(rendered: rendered, shot: shot, in: ctx)
        }
    }

    // MARK: - Normal WYSIWYG Stage

    private func drawNormalStage(rendered: RenderedResult, shot: Shot, in ctx: CGContext) {
        let imgW = CGFloat(rendered.image.width)
        let imgH = CGFloat(rendered.image.height)
        guard imgW > 0, imgH > 0 else { return }

        let displayRect = computeDisplayRect(pixelWidth: imgW, pixelHeight: imgH)
        lastDisplayImageRect = displayRect

        // Subtle drop elevation strictly in editor stage (NEVER part of exported PNG)
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: 6), blur: 20, color: NSColor.black.withAlphaComponent(0.45).cgColor)
        ctx.setFillColor(NSColor.black.cgColor)
        ctx.fill(displayRect)
        ctx.restoreGState()

        // Checkerboard strictly behind image to make transparent vs opaque corners unmistakable
        drawCheckerboard(in: displayRect, ctx: ctx)

        // Draw exact rendered image upright (flip locally because NSView is flipped)
        drawImageUpright(rendered.image, in: displayRect, ctx: ctx)

        // Draw selection handles for selected annotation
        let displayScale = displayRect.width / imgW
        if let selID = state.selectedAnnotationID,
           let item = shot.annotations.first(where: { $0.id == selID }) {
            drawSelectionOverlay(
                for: item,
                rendered: rendered,
                shot: shot,
                displayRect: displayRect,
                displayScale: displayScale,
                ctx: ctx
            )
        }

        // Draw subtle cursor handle indicator when cursor tool is active
        if state.activeTool == .cursor,
           let cursor = shot.capturedCursor {
            let contentPx = ScreenGeometry.rawNormalizedToContentPixel(
                cursor.currentPosition,
                cropRect: shot.cropRect,
                contentSize: rendered.contentSize
            )
            let viewPt = contentPixelToView(contentPx, rendered: rendered, displayRect: displayRect)
            drawCursorReticle(at: viewPt, ctx: ctx)
        }

        // Draw live rubber-band creation preview
        if case let .creatingAnnotation(kind, startPx, currentPx) = dragOp {
            let startView = contentPixelToView(startPx, rendered: rendered, displayRect: displayRect)
            let endView = contentPixelToView(currentPx, rendered: rendered, displayRect: displayRect)
            drawCreationPreview(kind: kind, start: startView, end: endView, ctx: ctx)
        }
    }

    // MARK: - Dedicated Crop Stage

    private func drawCropStage(rawImage: CGImage, shot: Shot, in ctx: CGContext) {
        let imgW = CGFloat(rawImage.width)
        let imgH = CGFloat(rawImage.height)
        guard imgW > 0, imgH > 0 else { return }

        let displayRect = computeDisplayRect(pixelWidth: imgW, pixelHeight: imgH)
        lastDisplayImageRect = displayRect

        drawCheckerboard(in: displayRect, ctx: ctx)
        drawImageUpright(rawImage, in: displayRect, ctx: ctx)

        let cropNorm = (liveCropDraft ?? shot.cropRect ?? .full).clampedToUnit
        let cropViewRect = CGRect(
            x: displayRect.minX + CGFloat(cropNorm.x) * displayRect.width,
            y: displayRect.minY + CGFloat(cropNorm.y) * displayRect.height,
            width: CGFloat(cropNorm.width) * displayRect.width,
            height: CGFloat(cropNorm.height) * displayRect.height
        )

        // Dark vignette outside crop rect using even-odd fill
        ctx.saveGState()
        let maskPath = CGMutablePath()
        maskPath.addRect(displayRect)
        maskPath.addRect(cropViewRect)
        ctx.addPath(maskPath)
        ctx.setFillColor(NSColor.black.withAlphaComponent(0.56).cgColor)
        ctx.fillPath(using: .evenOdd)

        // Rule of thirds gridlines
        ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.35).cgColor)
        ctx.setLineWidth(1)
        for step in 1...2 {
            let frac = CGFloat(step) / 3.0
            let vx = cropViewRect.minX + cropViewRect.width * frac
            ctx.move(to: CGPoint(x: vx, y: cropViewRect.minY))
            ctx.addLine(to: CGPoint(x: vx, y: cropViewRect.maxY))
            let hy = cropViewRect.minY + cropViewRect.height * frac
            ctx.move(to: CGPoint(x: cropViewRect.minX, y: hy))
            ctx.addLine(to: CGPoint(x: cropViewRect.maxX, y: hy))
        }
        ctx.strokePath()

        // Crisp white crop border
        ctx.setStrokeColor(NSColor.white.cgColor)
        ctx.setLineWidth(2)
        ctx.stroke(cropViewRect)

        // 4 bold corner handles
        let corners = [
            CGPoint(x: cropViewRect.minX, y: cropViewRect.minY),
            CGPoint(x: cropViewRect.maxX, y: cropViewRect.minY),
            CGPoint(x: cropViewRect.minX, y: cropViewRect.maxY),
            CGPoint(x: cropViewRect.maxX, y: cropViewRect.maxY)
        ]
        for pt in corners {
            drawHandle(at: pt, fill: .white, stroke: .systemBlue, radius: 5.5, ctx: ctx)
        }

        // Dimensions badge
        let pxW = Int((cropNorm.width * Double(rawImage.width)).rounded())
        let pxH = Int((cropNorm.height * Double(rawImage.height)).rounded())
        let label = "\(pxW) × \(pxH) px" as NSString
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .semibold),
            .foregroundColor: NSColor.white
        ]
        let textSize = label.size(withAttributes: attrs)
        let badgeRect = CGRect(
            x: cropViewRect.midX - textSize.width / 2 - 8,
            y: max(displayRect.minY + 6, cropViewRect.minY - textSize.height - 14),
            width: textSize.width + 16,
            height: textSize.height + 6
        )
        let badgePath = CGPath(roundedRect: badgeRect, cornerWidth: 6, cornerHeight: 6, transform: nil)
        ctx.setFillColor(NSColor.black.withAlphaComponent(0.78).cgColor)
        ctx.addPath(badgePath)
        ctx.fillPath()
        label.draw(at: CGPoint(x: badgeRect.minX + 8, y: badgeRect.minY + 3), withAttributes: attrs)

        ctx.restoreGState()
    }

    // MARK: - Mouse & Keyboard Events

    public override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        let viewPt = convert(event.locationInWindow, from: nil)
        guard let shot = state.selectedShot else { return }

        if state.activeTool == .crop {
            handleCropMouseDown(at: viewPt, shot: shot)
            return
        }

        guard let rendered = state.renderedResult else { return }
        let contentPx = viewToContentPixel(viewPt, rendered: rendered, displayRect: lastDisplayImageRect)

        switch state.activeTool {
        case .select:
            // 1. Check annotations top-most first
            let displayScale = lastDisplayImageRect.width / max(1, CGFloat(rendered.image.width))
            let handleRadiusPx = max(10, 11.0 / max(0.2, displayScale))

            for item in shot.annotations.reversed() {
                if let handle = ScreenGeometry.hitTest(
                    annotation: item,
                    at: contentPx,
                    cropRect: shot.cropRect,
                    contentSize: rendered.contentSize,
                    scaleFactor: rendered.vectorScale,
                    handleRadius: handleRadiusPx
                ) {
                    state.selectedAnnotationID = item.id
                    state.recordUndoSnapshot()
                    dragOp = .movingAnnotation(id: item.id, handle: handle, startContentPx: contentPx, original: item)
                    needsDisplay = true
                    return
                }
            }

            // 2. Check custom cursor direct drag if visible
            let cursorStyle = shot.effectiveCursorStyle(using: state.selectedShotPreset)
            if cursorStyle.isVisible, let cursor = shot.capturedCursor {
                let cursorPx = ScreenGeometry.rawNormalizedToContentPixel(
                    cursor.currentPosition,
                    cropRect: shot.cropRect,
                    contentSize: rendered.contentSize
                )
                let hitR = max(handleRadiusPx * 1.4, CGFloat(cursorStyle.diameter) * rendered.vectorScale * 0.6)
                if hypot(contentPx.x - cursorPx.x, contentPx.y - cursorPx.y) <= hitR {
                    state.selectedAnnotationID = nil
                    state.recordUndoSnapshot()
                    dragOp = .movingCursor(didRecordUndo: true)
                    needsDisplay = true
                    return
                }
            }

            // Empty click deselects
            state.selectedAnnotationID = nil
            dragOp = .none
            needsDisplay = true

        case .cursor:
            let norm = ScreenGeometry.contentPixelToRawNormalized(
                contentPx,
                cropRect: shot.cropRect,
                contentSize: rendered.contentSize
            ).clampedToUnit
            state.recordUndoSnapshot()
            // Ensure cursor visibility is enabled if user explicitly clicks with cursor tool
            if !shot.effectiveCursorStyle(using: state.selectedShotPreset).isVisible {
                state.mutateActivePreset { $0.cursorStyle.isVisible = true }
            }
            state.setCursorPosition(norm, recordUndo: false)
            dragOp = .movingCursor(didRecordUndo: true)

        case .stepBadge:
            let norm = ScreenGeometry.contentPixelToRawNormalized(
                contentPx,
                cropRect: shot.cropRect,
                contentSize: rendered.contentSize
            ).clampedToUnit
            let item = AnnotationItem.stepBadge(
                at: norm,
                number: shot.nextStepNumber,
                defaults: state.activePreset.annotationDefaults
            )
            state.addAnnotation(item)
            dragOp = .none

        case .rectangle:
            state.selectedAnnotationID = nil
            dragOp = .creatingAnnotation(kind: .rectangle, startContentPx: contentPx, currentContentPx: contentPx)

        case .ellipse:
            state.selectedAnnotationID = nil
            dragOp = .creatingAnnotation(kind: .ellipse, startContentPx: contentPx, currentContentPx: contentPx)

        case .arrow:
            state.selectedAnnotationID = nil
            dragOp = .creatingAnnotation(kind: .arrow, startContentPx: contentPx, currentContentPx: contentPx)

        case .blur:
            state.selectedAnnotationID = nil
            dragOp = .creatingAnnotation(kind: .blur, startContentPx: contentPx, currentContentPx: contentPx)

        case .crop:
            break
        }
    }

    public override func mouseDragged(with event: NSEvent) {
        let viewPt = convert(event.locationInWindow, from: nil)
        let shiftHeld = event.modifierFlags.contains(.shift)

        if state.activeTool == .crop {
            handleCropMouseDragged(at: viewPt)
            return
        }

        guard let shot = state.selectedShot,
              let rendered = state.renderedResult else { return }
        let rawContentPx = viewToContentPixel(viewPt, rendered: rendered, displayRect: lastDisplayImageRect)

        switch dragOp {
        case .none:
            break

        case let .creatingAnnotation(kind, startPx, _):
            let adjusted = shiftHeld ? ScreenGeometry.constrainShiftDrag(start: startPx, current: rawContentPx, for: kind) : rawContentPx
            dragOp = .creatingAnnotation(kind: kind, startContentPx: startPx, currentContentPx: adjusted)
            needsDisplay = true

        case let .movingAnnotation(id, handle, startPx, original):
            let updated = applyAnnotationDrag(
                original: original,
                handle: handle,
                startContentPx: startPx,
                currentContentPx: rawContentPx,
                cropRect: shot.cropRect,
                contentSize: rendered.contentSize
            )
            state.updateAnnotation(updated, recordUndo: false)
            dragOp = .movingAnnotation(id: id, handle: handle, startContentPx: startPx, original: original)

        case .movingCursor:
            let norm = ScreenGeometry.contentPixelToRawNormalized(
                rawContentPx,
                cropRect: shot.cropRect,
                contentSize: rendered.contentSize
            ).clampedToUnit
            state.setCursorPosition(norm, recordUndo: false)

        case .editingCrop:
            break
        }
    }

    public override func mouseUp(with event: NSEvent) {
        if state.activeTool == .crop {
            if let draft = liveCropDraft {
                state.setCropRect(draft, recordUndo: true)
            }
            dragOp = .none
            return
        }

        guard let shot = state.selectedShot,
              let rendered = state.renderedResult else {
            dragOp = .none
            return
        }

        if case let .creatingAnnotation(kind, startPx, endPx) = dragOp {
            let dist = hypot(endPx.x - startPx.x, endPx.y - startPx.y)
            if dist >= 8 {
                let nStart = ScreenGeometry.contentPixelToRawNormalized(startPx, cropRect: shot.cropRect, contentSize: rendered.contentSize).clampedToUnit
                let nEnd = ScreenGeometry.contentPixelToRawNormalized(endPx, cropRect: shot.cropRect, contentSize: rendered.contentSize).clampedToUnit
                let normRect = NormalizedRect(
                    x: min(nStart.x, nEnd.x),
                    y: min(nStart.y, nEnd.y),
                    width: abs(nEnd.x - nStart.x),
                    height: abs(nEnd.y - nStart.y)
                )
                let defaults = state.activePreset.annotationDefaults
                let item: AnnotationItem
                switch kind {
                case .rectangle:
                    item = .rectangle(rect: normRect, defaults: defaults)
                case .ellipse:
                    item = .ellipse(rect: normRect, defaults: defaults)
                case .arrow:
                    item = .arrow(start: nStart, end: nEnd, defaults: defaults)
                case .blur:
                    item = .blur(rect: normRect, defaults: defaults)
                case .stepBadge:
                    item = .stepBadge(at: nStart, number: shot.nextStepNumber, defaults: defaults)
                }
                state.addAnnotation(item)
            }
        }

        dragOp = .none
        needsDisplay = true
    }

    public override func keyDown(with event: NSEvent) {
        let mods = event.modifierFlags.intersection(.deviceIndependentFlagsMask)

        if mods == .command {
            switch event.charactersIgnoringModifiers?.lowercased() {
            case "z":
                state.undo()
                return
            case "c":
                state.copyShotToClipboard()
                return
            default:
                break
            }
        }
        if mods == [.command, .shift], event.charactersIgnoringModifiers?.lowercased() == "z" {
            state.redo()
            return
        }

        switch event.keyCode {
        case 51, 117: // Delete / Forward Delete
            if state.selectedAnnotationID != nil {
                state.deleteSelectedAnnotation()
                return
            }
        case 53: // Escape
            state.activeTool = .select
            state.selectedAnnotationID = nil
            needsDisplay = true
            return
        default:
            break
        }

        if mods.isEmpty, let ch = event.charactersIgnoringModifiers?.lowercased() {
            switch ch {
            case "v": state.activeTool = .select
            case "c": state.activeTool = .crop
            case "r": state.activeTool = .rectangle
            case "o": state.activeTool = .ellipse
            case "a": state.activeTool = .arrow
            case "n": state.activeTool = .stepBadge
            case "b": state.activeTool = .blur
            case "m": state.activeTool = .cursor
            default: super.keyDown(with: event)
            }
            return
        }

        super.keyDown(with: event)
    }

    // MARK: - Crop Drag Logic

    private func handleCropMouseDown(at viewPt: CGPoint, shot: Shot) {
        guard lastDisplayImageRect.width > 1, lastDisplayImageRect.height > 1 else { return }
        let currentCrop = (liveCropDraft ?? shot.cropRect ?? .full).clampedToUnit
        let normPt = NormalizedPoint(
            x: Double((viewPt.x - lastDisplayImageRect.minX) / lastDisplayImageRect.width),
            y: Double((viewPt.y - lastDisplayImageRect.minY) / lastDisplayImageRect.height)
        ).clampedToUnit

        let cropViewRect = CGRect(
            x: lastDisplayImageRect.minX + CGFloat(currentCrop.x) * lastDisplayImageRect.width,
            y: lastDisplayImageRect.minY + CGFloat(currentCrop.y) * lastDisplayImageRect.height,
            width: CGFloat(currentCrop.width) * lastDisplayImageRect.width,
            height: CGFloat(currentCrop.height) * lastDisplayImageRect.height
        )

        let corners: [(CGPoint, ResizeHandle)] = [
            (CGPoint(x: cropViewRect.minX, y: cropViewRect.minY), .topLeft),
            (CGPoint(x: cropViewRect.maxX, y: cropViewRect.minY), .topRight),
            (CGPoint(x: cropViewRect.minX, y: cropViewRect.maxY), .bottomLeft),
            (CGPoint(x: cropViewRect.maxX, y: cropViewRect.maxY), .bottomRight)
        ]
        for (pt, handle) in corners where hypot(viewPt.x - pt.x, viewPt.y - pt.y) <= 14 {
            dragOp = .editingCrop(handle: handle, startRawNorm: normPt, originalCrop: currentCrop)
            return
        }

        if cropViewRect.contains(viewPt) {
            dragOp = .editingCrop(handle: .body, startRawNorm: normPt, originalCrop: currentCrop)
        } else {
            let fresh = NormalizedRect(x: normPt.x, y: normPt.y, width: 0.01, height: 0.01)
            liveCropDraft = fresh
            dragOp = .editingCrop(handle: nil, startRawNorm: normPt, originalCrop: fresh)
        }
    }

    private func handleCropMouseDragged(at viewPt: CGPoint) {
        guard case let .editingCrop(handle, startNorm, original) = dragOp,
              lastDisplayImageRect.width > 1, lastDisplayImageRect.height > 1 else { return }

        let cur = NormalizedPoint(
            x: Double((viewPt.x - lastDisplayImageRect.minX) / lastDisplayImageRect.width),
            y: Double((viewPt.y - lastDisplayImageRect.minY) / lastDisplayImageRect.height)
        ).clampedToUnit

        let imgAspect = Double(lastDisplayImageRect.width / max(1, lastDisplayImageRect.height))
        let targetAspect = state.cropAspectPreset.aspectValue
        let minSpan = 0.04

        var next = original
        switch handle {
        case .body:
            let dx = cur.x - startNorm.x
            let dy = cur.y - startNorm.y
            let nx = min(max(original.x + dx, 0), 1 - original.width)
            let ny = min(max(original.y + dy, 0), 1 - original.height)
            next = NormalizedRect(x: nx, y: ny, width: original.width, height: original.height)

        case .topLeft:
            var x0 = min(cur.x, original.maxX - minSpan)
            var y0 = min(cur.y, original.maxY - minSpan)
            var w = original.maxX - x0
            var h = original.maxY - y0
            if let aspect = targetAspect {
                h = (w * imgAspect) / aspect
                y0 = original.maxY - h
                if y0 < 0 {
                    y0 = 0
                    h = original.maxY
                    w = (h * aspect) / imgAspect
                    x0 = original.maxX - w
                }
            }
            next = NormalizedRect(x: max(0, x0), y: max(0, y0), width: w, height: h).clampedToUnit

        case .topRight:
            var w = max(minSpan, cur.x - original.minX)
            var y0 = min(cur.y, original.maxY - minSpan)
            var h = original.maxY - y0
            if let aspect = targetAspect {
                h = (w * imgAspect) / aspect
                y0 = original.maxY - h
                if y0 < 0 {
                    y0 = 0
                    h = original.maxY
                    w = (h * aspect) / imgAspect
                }
            }
            next = NormalizedRect(x: original.minX, y: max(0, y0), width: min(1 - original.minX, w), height: h).clampedToUnit

        case .bottomLeft:
            var x0 = min(cur.x, original.maxX - minSpan)
            var w = original.maxX - x0
            var h = max(minSpan, cur.y - original.minY)
            if let aspect = targetAspect {
                h = (w * imgAspect) / aspect
                if original.minY + h > 1 {
                    h = 1 - original.minY
                    w = (h * aspect) / imgAspect
                    x0 = original.maxX - w
                }
            }
            next = NormalizedRect(x: max(0, x0), y: original.minY, width: w, height: min(1 - original.minY, h)).clampedToUnit

        case .bottomRight:
            var w = max(minSpan, cur.x - original.minX)
            var h = max(minSpan, cur.y - original.minY)
            if let aspect = targetAspect {
                h = (w * imgAspect) / aspect
                if original.minY + h > 1 {
                    h = 1 - original.minY
                    w = (h * aspect) / imgAspect
                }
            }
            next = NormalizedRect(x: original.minX, y: original.minY, width: min(1 - original.minX, w), height: min(1 - original.minY, h)).clampedToUnit

        case nil:
            var w = abs(cur.x - startNorm.x)
            var h = abs(cur.y - startNorm.y)
            if let aspect = targetAspect {
                h = (w * imgAspect) / aspect
                if h > 1.0 {
                    h = 1.0
                    w = (h * aspect) / imgAspect
                }
            }
            let x0 = cur.x >= startNorm.x ? startNorm.x : max(0, startNorm.x - w)
            let y0 = cur.y >= startNorm.y ? startNorm.y : max(0, startNorm.y - h)
            next = NormalizedRect(x: x0, y: y0, width: min(1 - x0, w), height: min(1 - y0, h)).clampedToUnit

        default:
            break
        }

        liveCropDraft = next
        needsDisplay = true
    }

    // MARK: - Annotation Drag Transform

    private func applyAnnotationDrag(
        original: AnnotationItem,
        handle: ResizeHandle,
        startContentPx: CGPoint,
        currentContentPx: CGPoint,
        cropRect: NormalizedRect?,
        contentSize: CGSize
    ) -> AnnotationItem {
        var updated = original
        let startNorm = ScreenGeometry.contentPixelToRawNormalized(startContentPx, cropRect: cropRect, contentSize: contentSize)
        let curNorm = ScreenGeometry.contentPixelToRawNormalized(currentContentPx, cropRect: cropRect, contentSize: contentSize)
        let dx = curNorm.x - startNorm.x
        let dy = curNorm.y - startNorm.y

        switch original.kind {
        case .arrow:
            let s0 = original.startPoint ?? original.rect.center
            let e0 = original.endPoint ?? original.rect.center
            switch handle {
            case .arrowStart:
                updated.startPoint = curNorm.clampedToUnit
            case .arrowEnd:
                updated.endPoint = curNorm.clampedToUnit
            default:
                updated.startPoint = NormalizedPoint(x: s0.x + dx, y: s0.y + dy).clampedToUnit
                updated.endPoint = NormalizedPoint(x: e0.x + dx, y: e0.y + dy).clampedToUnit
            }
            if let s = updated.startPoint, let e = updated.endPoint {
                updated.rect = NormalizedRect(x: min(s.x, e.x), y: min(s.y, e.y), width: abs(e.x - s.x), height: abs(e.y - s.y))
            }

        case .stepBadge:
            let p = NormalizedPoint(x: original.rect.x + dx, y: original.rect.y + dy).clampedToUnit
            updated.rect = NormalizedRect(x: p.x, y: p.y, width: 0, height: 0)

        case .rectangle, .ellipse, .blur:
            let r = original.rect.standardized
            let minSpan = 0.015
            switch handle {
            case .body:
                let nx = min(max(r.x + dx, 0), 1 - r.width)
                let ny = min(max(r.y + dy, 0), 1 - r.height)
                updated.rect = NormalizedRect(x: nx, y: ny, width: r.width, height: r.height)
            case .topLeft:
                let x0 = min(max(curNorm.x, 0), r.maxX - minSpan)
                let y0 = min(max(curNorm.y, 0), r.maxY - minSpan)
                updated.rect = NormalizedRect(x: x0, y: y0, width: r.maxX - x0, height: r.maxY - y0)
            case .topRight:
                let x1 = max(min(curNorm.x, 1), r.minX + minSpan)
                let y0 = min(max(curNorm.y, 0), r.maxY - minSpan)
                updated.rect = NormalizedRect(x: r.minX, y: y0, width: x1 - r.minX, height: r.maxY - y0)
            case .bottomLeft:
                let x0 = min(max(curNorm.x, 0), r.maxX - minSpan)
                let y1 = max(min(curNorm.y, 1), r.minY + minSpan)
                updated.rect = NormalizedRect(x: x0, y: r.minY, width: r.maxX - x0, height: y1 - r.minY)
            case .bottomRight:
                let x1 = max(min(curNorm.x, 1), r.minX + minSpan)
                let y1 = max(min(curNorm.y, 1), r.minY + minSpan)
                updated.rect = NormalizedRect(x: r.minX, y: r.minY, width: x1 - r.minX, height: y1 - r.minY)
            default:
                break
            }
        }
        return updated
    }

    // MARK: - Coordinate Mapping & Drawing Helpers

    private func computeDisplayRect(pixelWidth: CGFloat, pixelHeight: CGFloat) -> CGRect {
        let padding: CGFloat = 28
        let availW = max(80, bounds.width - padding * 2)
        let availH = max(80, bounds.height - padding * 2)

        let scale: CGFloat
        if state.fitToWindow {
            scale = min(availW / pixelWidth, availH / pixelHeight)
        } else {
            let backing = window?.backingScaleFactor ?? 2.0
            scale = (state.zoomLevel / backing)
        }

        let drawW = (pixelWidth * scale).rounded()
        let drawH = (pixelHeight * scale).rounded()
        let x = ((bounds.width - drawW) / 2.0).rounded()
        let y = ((bounds.height - drawH) / 2.0).rounded()
        return CGRect(x: x, y: y, width: drawW, height: drawH)
    }

    private func contentPixelToView(_ contentPx: CGPoint, rendered: RenderedResult, displayRect: CGRect) -> CGPoint {
        let imgW = max(1, CGFloat(rendered.image.width))
        let imgH = max(1, CGFloat(rendered.image.height))
        let sx = displayRect.width / imgW
        let sy = displayRect.height / imgH
        return CGPoint(
            x: displayRect.minX + (rendered.contentOrigin.x + contentPx.x) * sx,
            y: displayRect.minY + (rendered.contentOrigin.y + contentPx.y) * sy
        )
    }

    private func viewToContentPixel(_ viewPt: CGPoint, rendered: RenderedResult, displayRect: CGRect) -> CGPoint {
        let imgW = max(1, CGFloat(rendered.image.width))
        let imgH = max(1, CGFloat(rendered.image.height))
        let sx = displayRect.width / imgW
        let sy = displayRect.height / imgH
        let pxX = (viewPt.x - displayRect.minX) / max(0.0001, sx) - rendered.contentOrigin.x
        let pxY = (viewPt.y - displayRect.minY) / max(0.0001, sy) - rendered.contentOrigin.y
        return CGPoint(x: pxX, y: pxY)
    }

    private func drawImageUpright(_ image: CGImage, in rect: CGRect, ctx: CGContext) {
        ctx.saveGState()
        ctx.interpolationQuality = .high
        ctx.translateBy(x: rect.minX, y: rect.maxY)
        ctx.scaleBy(x: 1, y: -1)
        ctx.draw(image, in: CGRect(origin: .zero, size: rect.size))
        ctx.restoreGState()
    }

    private func drawCheckerboard(in rect: CGRect, ctx: CGContext) {
        ctx.saveGState()
        ctx.clip(to: rect)
        let tile: CGFloat = 10
        let light = NSColor(calibratedWhite: 0.88, alpha: 1).cgColor
        let dark = NSColor(calibratedWhite: 0.76, alpha: 1).cgColor
        ctx.setFillColor(light)
        ctx.fill(rect)
        ctx.setFillColor(dark)
        var row = 0
        var y = rect.minY
        while y < rect.maxY {
            var col = row % 2
            var x = rect.minX
            while x < rect.maxX {
                if col % 2 == 1 {
                    ctx.fill(CGRect(x: x, y: y, width: tile, height: tile))
                }
                x += tile
                col += 1
            }
            y += tile
            row += 1
        }
        ctx.restoreGState()
    }

    private func drawSelectionOverlay(
        for item: AnnotationItem,
        rendered: RenderedResult,
        shot: Shot,
        displayRect: CGRect,
        displayScale: CGFloat,
        ctx: CGContext
    ) {
        ctx.saveGState()
        switch item.kind {
        case .arrow:
            guard let sp = item.startPoint, let ep = item.endPoint else { break }
            let p1 = contentPixelToView(
                ScreenGeometry.rawNormalizedToContentPixel(sp, cropRect: shot.cropRect, contentSize: rendered.contentSize),
                rendered: rendered,
                displayRect: displayRect
            )
            let p2 = contentPixelToView(
                ScreenGeometry.rawNormalizedToContentPixel(ep, cropRect: shot.cropRect, contentSize: rendered.contentSize),
                rendered: rendered,
                displayRect: displayRect
            )
            ctx.setStrokeColor(NSColor.systemBlue.withAlphaComponent(0.8).cgColor)
            ctx.setLineWidth(1.2)
            ctx.setLineDash(phase: 0, lengths: [4, 3])
            ctx.move(to: p1)
            ctx.addLine(to: p2)
            ctx.strokePath()
            ctx.setLineDash(phase: 0, lengths: [])
            drawHandle(at: p1, fill: .white, stroke: .systemBlue, radius: 5, ctx: ctx)
            drawHandle(at: p2, fill: .white, stroke: .systemBlue, radius: 5, ctx: ctx)

        case .stepBadge:
            let centerPx = ScreenGeometry.rawNormalizedToContentPixel(item.rect.center, cropRect: shot.cropRect, contentSize: rendered.contentSize)
            let centerView = contentPixelToView(centerPx, rendered: rendered, displayRect: displayRect)
            let r = max(12, CGFloat(item.badgeSize) * rendered.vectorScale * displayScale * 0.5 + 4)
            ctx.setStrokeColor(NSColor.systemBlue.cgColor)
            ctx.setLineWidth(1.5)
            ctx.setLineDash(phase: 0, lengths: [4, 3])
            ctx.strokeEllipse(in: CGRect(x: centerView.x - r, y: centerView.y - r, width: r * 2, height: r * 2))

        case .rectangle, .ellipse, .blur:
            let contentBox = ScreenGeometry.rawNormalizedToContentPixelRect(item.rect, cropRect: shot.cropRect, contentSize: rendered.contentSize)
            let tl = contentPixelToView(CGPoint(x: contentBox.minX, y: contentBox.minY), rendered: rendered, displayRect: displayRect)
            let br = contentPixelToView(CGPoint(x: contentBox.maxX, y: contentBox.maxY), rendered: rendered, displayRect: displayRect)
            let viewBox = CGRect(x: tl.x, y: tl.y, width: br.x - tl.x, height: br.y - tl.y)

            ctx.setStrokeColor(NSColor.systemBlue.cgColor)
            ctx.setLineWidth(1.25)
            ctx.setLineDash(phase: 0, lengths: [4, 3])
            ctx.stroke(viewBox)
            ctx.setLineDash(phase: 0, lengths: [])

            let corners = [
                CGPoint(x: viewBox.minX, y: viewBox.minY),
                CGPoint(x: viewBox.maxX, y: viewBox.minY),
                CGPoint(x: viewBox.minX, y: viewBox.maxY),
                CGPoint(x: viewBox.maxX, y: viewBox.maxY)
            ]
            for c in corners {
                drawHandle(at: c, fill: .white, stroke: .systemBlue, radius: 4.5, ctx: ctx)
            }
        }
        ctx.restoreGState()
    }

    private func drawCreationPreview(kind: AnnotationKind, start: CGPoint, end: CGPoint, ctx: CGContext) {
        ctx.saveGState()
        let color = state.activePreset.annotationDefaults.strokeColor.cgColor
        ctx.setStrokeColor(kind == .blur ? NSColor.systemYellow.cgColor : color)
        ctx.setLineWidth(2.0)
        ctx.setLineDash(phase: 0, lengths: [6, 4])

        let rect = CGRect(
            x: min(start.x, end.x),
            y: min(start.y, end.y),
            width: abs(end.x - start.x),
            height: abs(end.y - start.y)
        )

        switch kind {
        case .rectangle:
            ctx.stroke(rect)
        case .ellipse:
            ctx.strokeEllipse(in: rect)
        case .blur:
            ctx.setFillColor(NSColor.systemYellow.withAlphaComponent(0.14).cgColor)
            ctx.fill(rect)
            ctx.stroke(rect)
        case .arrow:
            ctx.move(to: start)
            ctx.addLine(to: end)
            ctx.strokePath()
        case .stepBadge:
            break
        }
        ctx.restoreGState()
    }

    private func drawCursorReticle(at point: CGPoint, ctx: CGContext) {
        ctx.saveGState()
        ctx.setStrokeColor(NSColor.systemBlue.withAlphaComponent(0.85).cgColor)
        ctx.setLineWidth(1.2)
        ctx.setLineDash(phase: 0, lengths: [3, 3])
        let span: CGFloat = 24
        ctx.move(to: CGPoint(x: point.x - span, y: point.y))
        ctx.addLine(to: CGPoint(x: point.x + span, y: point.y))
        ctx.move(to: CGPoint(x: point.x, y: point.y - span))
        ctx.addLine(to: CGPoint(x: point.x, y: point.y + span))
        ctx.strokePath()
        ctx.restoreGState()
    }

    private func drawHandle(at pt: CGPoint, fill: NSColor, stroke: NSColor, radius: CGFloat, ctx: CGContext) {
        let rect = CGRect(x: pt.x - radius, y: pt.y - radius, width: radius * 2, height: radius * 2)
        ctx.setFillColor(fill.cgColor)
        ctx.fillEllipse(in: rect)
        ctx.setStrokeColor(stroke.cgColor)
        ctx.setLineWidth(1.5)
        ctx.strokeEllipse(in: rect)
    }
}
