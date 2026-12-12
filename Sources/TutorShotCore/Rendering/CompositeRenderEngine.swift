import AppKit
import CoreGraphics
import CoreText
import Foundation

public enum CompositeRenderError: Error, LocalizedError {
    case emptyTiles
    case contextCreationFailed
    case imageExtractionFailed

    public var errorDescription: String? {
        switch self {
        case .emptyTiles:
            return "步骤拼图中没有可用的子图。"
        case .contextCreationFailed:
            return "无法创建拼图渲染上下文。"
        case .imageExtractionFailed:
            return "拼图渲染输出失败。"
        }
    }
}

public struct CompositeTileInput: Sendable {
    public let tile: CompositeTile
    public let image: CGImage
    public let backingScale: Double

    public init(tile: CompositeTile, image: CGImage, backingScale: Double) {
        self.tile = tile
        self.image = image
        self.backingScale = max(1.0, backingScale)
    }
}

public struct CompositeSlotLayout: Equatable, Sendable {
    public let index: Int
    public let tileID: UUID
    public let cellRect: CGRect
    public let imageDrawRect: CGRect
    public let captionRect: CGRect?

    public init(index: Int, tileID: UUID, cellRect: CGRect, imageDrawRect: CGRect, captionRect: CGRect?) {
        self.index = index
        self.tileID = tileID
        self.cellRect = cellRect
        self.imageDrawRect = imageDrawRect
        self.captionRect = captionRect
    }
}

public struct FlowArrowConnector: Equatable, Sendable {
    public let start: CGPoint
    public let end: CGPoint

    public init(start: CGPoint, end: CGPoint) {
        self.start = start
        self.end = end
    }
}

public struct CompositeLayoutPlan: Equatable, Sendable {
    public let innerCanvasSize: CGSize
    public let slots: [CompositeSlotLayout]
    public let arrows: [FlowArrowConnector]
    public let referenceDensity: CGFloat

    public init(
        innerCanvasSize: CGSize,
        slots: [CompositeSlotLayout],
        arrows: [FlowArrowConnector],
        referenceDensity: CGFloat
    ) {
        self.innerCanvasSize = innerCanvasSize
        self.slots = slots
        self.arrows = arrows
        self.referenceDensity = referenceDensity
    }
}

public enum CompositeLayoutSolver {
    /// Computes deterministic top-left pixel rects for every tile, caption, and flow arrow connector.
    /// `tileSizes` are the raw pixel sizes paired with each tile's ID and backingScale.
    public static func solve(
        tiles: [(id: UUID, pixelSize: CGSize, backingScale: Double)],
        style: CompositeStyle
    ) -> CompositeLayoutPlan {
        guard !tiles.isEmpty else {
            return CompositeLayoutPlan(innerCanvasSize: .zero, slots: [], arrows: [], referenceDensity: 1.0)
        }

        let density = CGFloat(tiles.map(\.backingScale).max() ?? 2.0)
        let pad = CGFloat(style.outerPaddingPx) * density
        let rawGap = CGFloat(style.gapPx) * density
        let gap = style.showFlowArrows ? max(rawGap, 24.0 * density) : rawGap
        let captionH: CGFloat = style.showCaptions ? (28.0 * density).rounded() : 0
        let captionGap: CGFloat = style.showCaptions ? (6.0 * density).rounded() : 0
        let captionTotalH = captionH + captionGap

        // Normalize every tile to the shared reference density so UI fonts from 1x and 2x displays match visually
        let normalizedSizes: [CGSize] = tiles.map { item in
            let factor = density / CGFloat(max(1.0, item.backingScale))
            return CGSize(
                width: max(1, (item.pixelSize.width * factor).rounded()),
                height: max(1, (item.pixelSize.height * factor).rounded())
            )
        }

        if tiles.count == 1 {
            let sz = normalizedSizes[0]
            let cellRect = CGRect(x: pad, y: pad, width: sz.width, height: sz.height)
            let capRect = style.showCaptions ? CGRect(x: cellRect.minX, y: cellRect.maxY + captionGap, width: cellRect.width, height: captionH) : nil
            let innerSize = CGSize(width: sz.width + pad * 2, height: sz.height + captionTotalH + pad * 2)
            return CompositeLayoutPlan(
                innerCanvasSize: innerSize,
                slots: [CompositeSlotLayout(index: 0, tileID: tiles[0].id, cellRect: cellRect, imageDrawRect: cellRect, captionRect: capRect)],
                arrows: [],
                referenceDensity: density
            )
        }

        switch style.layout {
        case .heroLeft2Right:
            return solveHeroLeft(
                tiles: tiles,
                normalizedSizes: normalizedSizes,
                style: style,
                density: density,
                pad: pad,
                gap: gap,
                captionH: captionH,
                captionGap: captionGap
            )

        case .heroTop2Bottom, .heroTop3Bottom:
            return solveHeroTop(
                tiles: tiles,
                normalizedSizes: normalizedSizes,
                style: style,
                density: density,
                pad: pad,
                gap: gap,
                captionH: captionH,
                captionGap: captionGap
            )

        case .vertical2, .vertical3, .verticalAuto:
            return solveSingleColumn(
                tiles: tiles,
                normalizedSizes: normalizedSizes,
                style: style,
                density: density,
                pad: pad,
                gap: gap,
                captionH: captionH,
                captionGap: captionGap
            )

        case .horizontal2, .horizontal3, .horizontal4, .horizontalAuto, .grid2x2, .grid3x2, .grid2x3:
            let columns: Int
            switch style.layout {
            case .horizontal2, .grid2x2, .grid2x3: columns = min(tiles.count, 2)
            case .horizontal3, .grid3x2: columns = min(tiles.count, 3)
            case .horizontal4: columns = min(tiles.count, 4)
            case .horizontalAuto: columns = tiles.count
            default: columns = min(tiles.count, 3)
            }
            if columns >= tiles.count {
                return solveSingleRow(
                    tiles: tiles,
                    normalizedSizes: normalizedSizes,
                    style: style,
                    density: density,
                    pad: pad,
                    gap: gap,
                    captionH: captionH,
                    captionGap: captionGap
                )
            } else {
                return solveGrid(
                    tiles: tiles,
                    normalizedSizes: normalizedSizes,
                    columns: columns,
                    style: style,
                    density: density,
                    pad: pad,
                    gap: gap,
                    captionH: captionH,
                    captionGap: captionGap
                )
            }
        }
    }

    // MARK: - Single Row (1x2, 1x3, 1x4, 1xN)

    private static func solveSingleRow(
        tiles: [(id: UUID, pixelSize: CGSize, backingScale: Double)],
        normalizedSizes: [CGSize],
        style: CompositeStyle,
        density: CGFloat,
        pad: CGFloat,
        gap: CGFloat,
        captionH: CGFloat,
        captionGap: CGFloat
    ) -> CompositeLayoutPlan {
        let maxW = normalizedSizes.map(\.width).max() ?? 100
        let maxH = normalizedSizes.map(\.height).max() ?? 100
        let minH = normalizedSizes.map(\.height).min() ?? maxH
        let equalH: CGFloat = (minH >= maxH * 0.55) ? minH : ((minH + maxH) * 0.5).rounded()

        var slots: [CompositeSlotLayout] = []
        var arrows: [FlowArrowConnector] = []
        var cursorX = pad
        var totalHeight: CGFloat = 0

        for (i, size) in normalizedSizes.enumerated() {
            let cellRect: CGRect
            let imageRect: CGRect

            switch style.alignmentMode {
            case .preserveUIScale:
                cellRect = CGRect(x: cursorX, y: pad, width: size.width, height: maxH)
                imageRect = CGRect(
                    x: cellRect.minX,
                    y: cellRect.minY + ((maxH - size.height) / 2.0).rounded(),
                    width: size.width,
                    height: size.height
                )

            case .equalEdgeFit:
                let scale = equalH / max(1, size.height)
                let drawW = max(1, (size.width * scale).rounded())
                cellRect = CGRect(x: cursorX, y: pad, width: drawW, height: equalH)
                imageRect = cellRect

            case .uniformGridContain:
                cellRect = CGRect(x: cursorX, y: pad, width: maxW, height: maxH)
                imageRect = aspectFitCentered(contentSize: size, inside: cellRect)
            }

            let capRect = style.showCaptions
                ? CGRect(x: cellRect.minX, y: cellRect.maxY + captionGap, width: cellRect.width, height: captionH)
                : nil

            slots.append(CompositeSlotLayout(index: i, tileID: tiles[i].id, cellRect: cellRect, imageDrawRect: imageRect, captionRect: capRect))
            totalHeight = max(totalHeight, (capRect?.maxY ?? cellRect.maxY) - pad)

            if i > 0, style.showFlowArrows {
                let prev = slots[i - 1].cellRect
                let midY = (prev.midY + cellRect.midY) / 2.0
                arrows.append(horizontalArrow(fromMaxX: prev.maxX, toMinX: cellRect.minX, midY: midY, density: density))
            }

            cursorX = cellRect.maxX + gap
        }

        let innerW = (slots.last?.cellRect.maxX ?? pad) + pad
        let innerH = totalHeight + pad * 2
        return CompositeLayoutPlan(
            innerCanvasSize: CGSize(width: innerW.rounded(), height: innerH.rounded()),
            slots: slots,
            arrows: arrows,
            referenceDensity: density
        )
    }

    // MARK: - Single Column (2x1, 3x1, Nx1)

    private static func solveSingleColumn(
        tiles: [(id: UUID, pixelSize: CGSize, backingScale: Double)],
        normalizedSizes: [CGSize],
        style: CompositeStyle,
        density: CGFloat,
        pad: CGFloat,
        gap: CGFloat,
        captionH: CGFloat,
        captionGap: CGFloat
    ) -> CompositeLayoutPlan {
        let maxW = normalizedSizes.map(\.width).max() ?? 100
        let minW = normalizedSizes.map(\.width).min() ?? maxW
        let maxH = normalizedSizes.map(\.height).max() ?? 100
        let equalW: CGFloat = (minW >= maxW * 0.55) ? minW : ((minW + maxW) * 0.5).rounded()

        var slots: [CompositeSlotLayout] = []
        var arrows: [FlowArrowConnector] = []
        var cursorY = pad
        var totalWidth: CGFloat = 0

        for (i, size) in normalizedSizes.enumerated() {
            let cellRect: CGRect
            let imageRect: CGRect

            switch style.alignmentMode {
            case .preserveUIScale:
                cellRect = CGRect(x: pad, y: cursorY, width: maxW, height: size.height)
                imageRect = CGRect(
                    x: cellRect.minX + ((maxW - size.width) / 2.0).rounded(),
                    y: cellRect.minY,
                    width: size.width,
                    height: size.height
                )

            case .equalEdgeFit:
                let scale = equalW / max(1, size.width)
                let drawH = max(1, (size.height * scale).rounded())
                cellRect = CGRect(x: pad, y: cursorY, width: equalW, height: drawH)
                imageRect = cellRect

            case .uniformGridContain:
                cellRect = CGRect(x: pad, y: cursorY, width: maxW, height: maxH)
                imageRect = aspectFitCentered(contentSize: size, inside: cellRect)
            }

            let capRect = style.showCaptions
                ? CGRect(x: cellRect.minX, y: cellRect.maxY + captionGap, width: cellRect.width, height: captionH)
                : nil

            slots.append(CompositeSlotLayout(index: i, tileID: tiles[i].id, cellRect: cellRect, imageDrawRect: imageRect, captionRect: capRect))
            totalWidth = max(totalWidth, cellRect.width)

            if i > 0, style.showFlowArrows {
                let prevBottom = slots[i - 1].captionRect?.maxY ?? slots[i - 1].cellRect.maxY
                let midX = cellRect.midX
                arrows.append(verticalArrow(fromMaxY: prevBottom, toMinY: cellRect.minY, midX: midX, density: density))
            }

            cursorY = (capRect?.maxY ?? cellRect.maxY) + gap
        }

        let lastBottom = slots.last.map { $0.captionRect?.maxY ?? $0.cellRect.maxY } ?? pad
        return CompositeLayoutPlan(
            innerCanvasSize: CGSize(width: (totalWidth + pad * 2).rounded(), height: (lastBottom + pad).rounded()),
            slots: slots,
            arrows: arrows,
            referenceDensity: density
        )
    }

    // MARK: - Matrix Grid (2x2, 3x2, 2x3)

    private static func solveGrid(
        tiles: [(id: UUID, pixelSize: CGSize, backingScale: Double)],
        normalizedSizes: [CGSize],
        columns: Int,
        style: CompositeStyle,
        density: CGFloat,
        pad: CGFloat,
        gap: CGFloat,
        captionH: CGFloat,
        captionGap: CGFloat
    ) -> CompositeLayoutPlan {
        let maxW = normalizedSizes.map(\.width).max() ?? 100
        let maxH = normalizedSizes.map(\.height).max() ?? 100
        let minW = normalizedSizes.map(\.width).min() ?? maxW
        let minH = normalizedSizes.map(\.height).min() ?? maxH

        let cellW: CGFloat
        let cellH: CGFloat
        switch style.alignmentMode {
        case .preserveUIScale, .uniformGridContain:
            cellW = maxW
            cellH = maxH
        case .equalEdgeFit:
            cellW = (minW >= maxW * 0.55) ? minW : ((minW + maxW) * 0.5).rounded()
            cellH = (minH >= maxH * 0.55) ? minH : ((minH + maxH) * 0.5).rounded()
        }

        let rowBlockH = cellH + (style.showCaptions ? (captionH + captionGap) : 0)
        let rows = Int(ceil(Double(tiles.count) / Double(columns)))

        var slots: [CompositeSlotLayout] = []
        var arrows: [FlowArrowConnector] = []

        for (i, size) in normalizedSizes.enumerated() {
            let row = i / columns
            let col = i % columns
            let x = pad + CGFloat(col) * (cellW + gap)
            let y = pad + CGFloat(row) * (rowBlockH + gap)
            let cellRect = CGRect(x: x, y: y, width: cellW, height: cellH)

            let imageRect: CGRect
            switch style.alignmentMode {
            case .preserveUIScale:
                if size.width <= cellW && size.height <= cellH {
                    imageRect = CGRect(
                        x: cellRect.minX + ((cellW - size.width) / 2.0).rounded(),
                        y: cellRect.minY + ((cellH - size.height) / 2.0).rounded(),
                        width: size.width,
                        height: size.height
                    )
                } else {
                    imageRect = aspectFitCentered(contentSize: size, inside: cellRect)
                }
            case .equalEdgeFit, .uniformGridContain:
                imageRect = aspectFitCentered(contentSize: size, inside: cellRect)
            }

            let capRect = style.showCaptions
                ? CGRect(x: cellRect.minX, y: cellRect.maxY + captionGap, width: cellRect.width, height: captionH)
                : nil

            slots.append(CompositeSlotLayout(index: i, tileID: tiles[i].id, cellRect: cellRect, imageDrawRect: imageRect, captionRect: capRect))

            // Horizontal flow arrow between consecutive items within the same row
            if col > 0, style.showFlowArrows {
                let prev = slots[i - 1].cellRect
                arrows.append(horizontalArrow(fromMaxX: prev.maxX, toMinX: cellRect.minX, midY: cellRect.midY, density: density))
            }
        }

        let innerW = pad * 2 + CGFloat(columns) * cellW + CGFloat(max(0, columns - 1)) * gap
        let innerH = pad * 2 + CGFloat(rows) * rowBlockH + CGFloat(max(0, rows - 1)) * gap
        return CompositeLayoutPlan(
            innerCanvasSize: CGSize(width: innerW.rounded(), height: innerH.rounded()),
            slots: slots,
            arrows: arrows,
            referenceDensity: density
        )
    }

    // MARK: - Hero Left + Right Stack (左1大 + 右2小)

    private static func solveHeroLeft(
        tiles: [(id: UUID, pixelSize: CGSize, backingScale: Double)],
        normalizedSizes: [CGSize],
        style: CompositeStyle,
        density: CGFloat,
        pad: CGFloat,
        gap: CGFloat,
        captionH: CGFloat,
        captionGap: CGFloat
    ) -> CompositeLayoutPlan {
        let heroSize = normalizedSizes[0]
        let subSizes = Array(normalizedSizes.dropFirst())
        let subCount = subSizes.count
        let captionBlockH = style.showCaptions ? (captionH + captionGap) : 0

        // Compute consistent right-column width
        let subMaxW = subSizes.map(\.width).max() ?? 300
        let subMinW = subSizes.map(\.width).min() ?? subMaxW
        let rightW: CGFloat = (style.alignmentMode == .equalEdgeFit)
            ? ((subMinW >= subMaxW * 0.55) ? subMinW : ((subMinW + subMaxW) * 0.5).rounded())
            : subMaxW

        let subMaxH = subSizes.map(\.height).max() ?? 200
        var subCellHeights: [CGFloat] = []
        for s in subSizes {
            switch style.alignmentMode {
            case .preserveUIScale:
                subCellHeights.append(s.height)
            case .equalEdgeFit:
                let scale = rightW / max(1, s.width)
                subCellHeights.append(max(1, (s.height * scale).rounded()))
            case .uniformGridContain:
                subCellHeights.append(subMaxH)
            }
        }

        let totalRightH = subCellHeights.reduce(0, +) + CGFloat(subCount) * captionBlockH + CGFloat(max(0, subCount - 1)) * gap
        let heroCellH = max(80, totalRightH - captionBlockH)
        let heroAspect = heroSize.width / max(1, heroSize.height)
        let heroCellW = max(100, (heroCellH * heroAspect).rounded())

        let heroCellRect = CGRect(x: pad, y: pad, width: heroCellW, height: heroCellH)
        let heroDrawRect = aspectFitCentered(contentSize: heroSize, inside: heroCellRect)
        let heroCapRect = style.showCaptions
            ? CGRect(x: heroCellRect.minX, y: heroCellRect.maxY + captionGap, width: heroCellRect.width, height: captionH)
            : nil

        var slots: [CompositeSlotLayout] = [
            CompositeSlotLayout(index: 0, tileID: tiles[0].id, cellRect: heroCellRect, imageDrawRect: heroDrawRect, captionRect: heroCapRect)
        ]
        var arrows: [FlowArrowConnector] = []

        let rightX = heroCellRect.maxX + gap
        var cursorY = pad
        for idx in 0..<subCount {
            let tileIndex = idx + 1
            let s = subSizes[idx]
            let h = subCellHeights[idx]
            let cellRect = CGRect(x: rightX, y: cursorY, width: rightW, height: h)
            let drawRect: CGRect
            if style.alignmentMode == .preserveUIScale && s.width <= rightW && s.height <= h {
                drawRect = CGRect(
                    x: cellRect.minX + ((rightW - s.width) / 2.0).rounded(),
                    y: cellRect.minY + ((h - s.height) / 2.0).rounded(),
                    width: s.width,
                    height: s.height
                )
            } else {
                drawRect = aspectFitCentered(contentSize: s, inside: cellRect)
            }
            let capRect = style.showCaptions
                ? CGRect(x: cellRect.minX, y: cellRect.maxY + captionGap, width: cellRect.width, height: captionH)
                : nil

            slots.append(CompositeSlotLayout(index: tileIndex, tileID: tiles[tileIndex].id, cellRect: cellRect, imageDrawRect: drawRect, captionRect: capRect))

            if idx > 0, style.showFlowArrows {
                let prevBottom = slots[tileIndex - 1].captionRect?.maxY ?? slots[tileIndex - 1].cellRect.maxY
                arrows.append(verticalArrow(fromMaxY: prevBottom, toMinY: cellRect.minY, midX: cellRect.midX, density: density))
            }

            cursorY = (capRect?.maxY ?? cellRect.maxY) + gap
        }

        if style.showFlowArrows {
            arrows.insert(horizontalArrow(fromMaxX: heroCellRect.maxX, toMinX: rightX, midY: heroCellRect.midY, density: density), at: 0)
        }

        let innerW = rightX + rightW + pad
        let innerH = pad + totalRightH + pad
        return CompositeLayoutPlan(
            innerCanvasSize: CGSize(width: innerW.rounded(), height: innerH.rounded()),
            slots: slots,
            arrows: arrows,
            referenceDensity: density
        )
    }

    // MARK: - Hero Top + Bottom Row (上1大 + 下2/3小)

    private static func solveHeroTop(
        tiles: [(id: UUID, pixelSize: CGSize, backingScale: Double)],
        normalizedSizes: [CGSize],
        style: CompositeStyle,
        density: CGFloat,
        pad: CGFloat,
        gap: CGFloat,
        captionH: CGFloat,
        captionGap: CGFloat
    ) -> CompositeLayoutPlan {
        let heroSize = normalizedSizes[0]
        let subSizes = Array(normalizedSizes.dropFirst())
        let subCount = subSizes.count
        let captionBlockH = style.showCaptions ? (captionH + captionGap) : 0

        let minHeroW = CGFloat(subCount) * (160 * density) + CGFloat(max(0, subCount - 1)) * gap
        let heroW = max(heroSize.width, minHeroW)
        let heroH = (heroW / max(0.01, heroSize.width / max(1, heroSize.height))).rounded()

        let heroCellRect = CGRect(x: pad, y: pad, width: heroW, height: heroH)
        let heroDrawRect = aspectFitCentered(contentSize: heroSize, inside: heroCellRect)
        let heroCapRect = style.showCaptions
            ? CGRect(x: heroCellRect.minX, y: heroCellRect.maxY + captionGap, width: heroCellRect.width, height: captionH)
            : nil

        let subCellW = floor((heroW - CGFloat(max(0, subCount - 1)) * gap) / CGFloat(max(1, subCount)))
        // Determine clean uniform bottom row height so all bottom tiles share a neat baseline
        let idealHeights = subSizes.map { s -> CGFloat in
            let aspect = s.width / max(1, s.height)
            return (subCellW / max(0.1, aspect)).rounded()
        }
        let subCellH = min(
            max(80 * density, idealHeights.max() ?? (180 * density)),
            heroH * 0.85
        ).rounded()

        var slots: [CompositeSlotLayout] = [
            CompositeSlotLayout(index: 0, tileID: tiles[0].id, cellRect: heroCellRect, imageDrawRect: heroDrawRect, captionRect: heroCapRect)
        ]
        var arrows: [FlowArrowConnector] = []

        let rowY = (heroCapRect?.maxY ?? heroCellRect.maxY) + gap
        if style.showFlowArrows {
            let heroBottom = heroCapRect?.maxY ?? heroCellRect.maxY
            arrows.append(verticalArrow(fromMaxY: heroBottom, toMinY: rowY, midX: heroCellRect.midX, density: density))
        }

        // Distribute any leftover 1-2px rounding cleanly by centering bottom row under Hero
        let totalBottomW = CGFloat(subCount) * subCellW + CGFloat(max(0, subCount - 1)) * gap
        let startX = pad + ((heroW - totalBottomW) / 2.0).rounded()

        for idx in 0..<subCount {
            let tileIndex = idx + 1
            let x = startX + CGFloat(idx) * (subCellW + gap)
            let cellRect = CGRect(x: x, y: rowY, width: subCellW, height: subCellH)
            let s = subSizes[idx]
            let drawRect: CGRect
            if style.alignmentMode == .preserveUIScale && s.width <= subCellW && s.height <= subCellH {
                drawRect = CGRect(
                    x: cellRect.minX + ((subCellW - s.width) / 2.0).rounded(),
                    y: cellRect.minY + ((subCellH - s.height) / 2.0).rounded(),
                    width: s.width,
                    height: s.height
                )
            } else {
                drawRect = aspectFitCentered(contentSize: s, inside: cellRect)
            }
            let capRect = style.showCaptions
                ? CGRect(x: cellRect.minX, y: cellRect.maxY + captionGap, width: cellRect.width, height: captionH)
                : nil
            slots.append(CompositeSlotLayout(index: tileIndex, tileID: tiles[tileIndex].id, cellRect: cellRect, imageDrawRect: drawRect, captionRect: capRect))

            if idx > 0, style.showFlowArrows {
                let prev = slots[tileIndex - 1].cellRect
                arrows.append(horizontalArrow(fromMaxX: prev.maxX, toMinX: cellRect.minX, midY: cellRect.midY, density: density))
            }
        }

        let innerW = pad * 2 + heroW
        let innerH = rowY + subCellH + captionBlockH + pad
        return CompositeLayoutPlan(
            innerCanvasSize: CGSize(width: innerW.rounded(), height: innerH.rounded()),
            slots: slots,
            arrows: arrows,
            referenceDensity: density
        )
    }

    // MARK: - Geometry Helpers

    private static func aspectFitCentered(contentSize: CGSize, inside rect: CGRect) -> CGRect {
        guard contentSize.width > 0, contentSize.height > 0, rect.width > 0, rect.height > 0 else { return rect }
        let scale = min(rect.width / contentSize.width, rect.height / contentSize.height)
        let w = (contentSize.width * scale).rounded()
        let h = (contentSize.height * scale).rounded()
        return CGRect(
            x: rect.minX + ((rect.width - w) / 2.0).rounded(),
            y: rect.minY + ((rect.height - h) / 2.0).rounded(),
            width: w,
            height: h
        )
    }

    private static func horizontalArrow(fromMaxX: CGFloat, toMinX: CGFloat, midY: CGFloat, density: CGFloat) -> FlowArrowConnector {
        let span = max(8, toMinX - fromMaxX)
        let margin = min(span * 0.22, 6 * density)
        return FlowArrowConnector(
            start: CGPoint(x: fromMaxX + margin, y: midY),
            end: CGPoint(x: toMinX - margin, y: midY)
        )
    }

    private static func verticalArrow(fromMaxY: CGFloat, toMinY: CGFloat, midX: CGFloat, density: CGFloat) -> FlowArrowConnector {
        let span = max(8, toMinY - fromMaxY)
        let margin = min(span * 0.22, 6 * density)
        return FlowArrowConnector(
            start: CGPoint(x: midX, y: fromMaxY + margin),
            end: CGPoint(x: midX, y: toMinY - margin)
        )
    }
}

public final class CompositeRenderEngine: Sendable {
    private let singleRenderEngine: RenderEngine

    public init(singleRenderEngine: RenderEngine = RenderEngine()) {
        self.singleRenderEngine = singleRenderEngine
    }

    public func render(
        composite: CompositeShot,
        inputs: [CompositeTileInput],
        overrideScaleMode: ExportScaleMode? = nil
    ) throws -> CGImage {
        guard !inputs.isEmpty else {
            throw CompositeRenderError.emptyTiles
        }

        let style = composite.style
        let plan = CompositeLayoutSolver.solve(
            tiles: inputs.map { ($0.tile.id, CGSize(width: $0.image.width, height: $0.image.height), $0.backingScale) },
            style: style
        )

        let innerW = max(1, Int(plan.innerCanvasSize.width.rounded()))
        let innerH = max(1, Int(plan.innerCanvasSize.height.rounded()))
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()

        guard let innerCtx = CGContext(
            data: nil,
            width: innerW,
            height: innerH,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            throw CompositeRenderError.contextCreationFailed
        }

        innerCtx.interpolationQuality = .high
        innerCtx.setAllowsAntialiasing(true)
        innerCtx.setShouldAntialias(true)

        // Flip to top-left coordinate system
        innerCtx.translateBy(x: 0, y: CGFloat(innerH))
        innerCtx.scaleBy(x: 1, y: -1)

        // 1. Opaque canvas background (guaranteed zero unwanted transparency)
        innerCtx.setFillColor(style.canvasBackgroundColor.withAlpha(1.0).cgColor)
        innerCtx.fill(CGRect(x: 0, y: 0, width: CGFloat(innerW), height: CGFloat(innerH)))

        let density = plan.referenceDensity
        let cellBW = CGFloat(style.cellBorderWidthPx) * density

        // 2. Render each tile cell + image + border + badge + caption
        for (idx, slot) in plan.slots.enumerated() {
            guard idx < inputs.count else { continue }
            let input = inputs[idx]

            // Cell background fill (fills letterbox cleanly when using preserveUIScale / uniformGridContain)
            innerCtx.setFillColor(style.cellBackgroundColor.withAlpha(1.0).cgColor)
            innerCtx.fill(slot.cellRect)

            // Draw child image upright inside imageDrawRect
            drawImageTopLeft(input.image, in: slot.imageDrawRect, context: innerCtx)

            // Draw step badge inside top-left corner of cell
            if style.badgeStyle != .none {
                drawStepBadge(
                    index: idx + 1,
                    style: style.badgeStyle,
                    color: style.badgeColor,
                    in: slot.cellRect,
                    density: density,
                    ctx: innerCtx
                )
            }

            // Crisp cell border around each tile
            if style.cellBorderWidthPx > 0 {
                innerCtx.saveGState()
                innerCtx.setShouldAntialias(false)
                innerCtx.setStrokeColor(style.cellBorderColor.cgColor)
                innerCtx.setLineWidth(cellBW)
                let strokeRect = slot.cellRect.insetBy(dx: cellBW / 2.0, dy: cellBW / 2.0)
                innerCtx.stroke(strokeRect)
                innerCtx.setShouldAntialias(true)
                innerCtx.restoreGState()
            }

            // Optional 1-line caption below tile
            if let capRect = slot.captionRect {
                let captionText = input.tile.caption.trimmingCharacters(in: .whitespacesAndNewlines)
                let displayCaption = captionText.isEmpty ? "步骤 \(idx + 1)" : captionText
                drawCaption(
                    displayCaption,
                    in: capRect,
                    color: style.captionColor,
                    density: density,
                    ctx: innerCtx
                )
            }
        }

        // 3. Draw flow arrows between adjacent steps
        if style.showFlowArrows {
            for arrow in plan.arrows {
                drawFlowArrow(arrow, color: style.arrowColor, density: density, ctx: innerCtx)
            }
        }

        guard let stitchedInner = innerCtx.makeImage() else {
            throw CompositeRenderError.imageExtractionFailed
        }

        // 4. Apply output scale spec & final exact pixel-aligned outer border ring
        let scaleMode = overrideScaleMode ?? style.exportSpec.scaleMode
        let scaledContentSize = ScreenGeometry.outputContentPixelSize(
            croppedPixelSize: CGSize(width: stitchedInner.width, height: stitchedInner.height),
            backingScale: Double(density),
            scaleMode: scaleMode
        )

        let outerBW = max(0, style.outerBorderWidthPx)
        let finalW = max(1, Int(scaledContentSize.width.rounded()) + outerBW * 2)
        let finalH = max(1, Int(scaledContentSize.height.rounded()) + outerBW * 2)

        guard let finalCtx = CGContext(
            data: nil,
            width: finalW,
            height: finalH,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            throw CompositeRenderError.contextCreationFailed
        }

        finalCtx.interpolationQuality = .high
        finalCtx.translateBy(x: 0, y: CGFloat(finalH))
        finalCtx.scaleBy(x: 1, y: -1)

        let finalCanvasRect = CGRect(x: 0, y: 0, width: CGFloat(finalW), height: CGFloat(finalH))
        finalCtx.setFillColor(style.canvasBackgroundColor.withAlpha(1.0).cgColor)
        finalCtx.fill(finalCanvasRect)

        let contentRect = CGRect(
            x: CGFloat(outerBW),
            y: CGFloat(outerBW),
            width: scaledContentSize.width,
            height: scaledContentSize.height
        )
        drawImageTopLeft(stitchedInner, in: contentRect, context: finalCtx)

        if outerBW > 0 {
            let bw = CGFloat(outerBW)
            finalCtx.saveGState()
            finalCtx.setShouldAntialias(false)
            finalCtx.setStrokeColor(style.outerBorderColor.cgColor)
            finalCtx.setLineWidth(bw)
            finalCtx.stroke(finalCanvasRect.insetBy(dx: bw / 2.0, dy: bw / 2.0))
            finalCtx.setShouldAntialias(true)
            finalCtx.restoreGState()
        }

        guard let finalImage = finalCtx.makeImage() else {
            throw CompositeRenderError.imageExtractionFailed
        }
        return finalImage
    }

    /// Convenience helper that renders each referenced `Shot` non-destructively (stripped of outer border)
    /// and stitches them into the final composite image.
    public func renderComposite(
        _ composite: CompositeShot,
        shotsByID: [UUID: Shot],
        presetsByID: [UUID: StylePreset],
        fallbackPreset: StylePreset,
        rawImageProvider: (UUID) -> CGImage?,
        overrideScaleMode: ExportScaleMode? = nil
    ) throws -> CGImage {
        let cleanCellFrame = FrameStyle(
            borderWidthPx: 0,
            borderColor: .cleanGrayBorder,
            paddingPx: 0,
            backgroundColor: composite.style.cellBackgroundColor,
            cornerMode: .fillCornersOpaque
        )

        var inputs: [CompositeTileInput] = []
        for tile in composite.tiles {
            guard let shot = shotsByID[tile.shotID],
                  let raw = rawImageProvider(shot.id) else { continue }
            let preset = presetsByID[shot.presetID] ?? fallbackPreset
            let renderedChild = try singleRenderEngine.render(
                rawImage: raw,
                shot: shot,
                preset: preset,
                overrideScaleMode: .original,
                overrideFrameStyle: cleanCellFrame
            )
            inputs.append(
                CompositeTileInput(
                    tile: tile,
                    image: renderedChild.image,
                    backingScale: shot.backingScale
                )
            )
        }

        return try render(composite: composite, inputs: inputs, overrideScaleMode: overrideScaleMode)
    }

    // MARK: - Drawing Primitives

    private func drawImageTopLeft(_ image: CGImage, in rect: CGRect, context ctx: CGContext) {
        ctx.saveGState()
        ctx.translateBy(x: rect.minX, y: rect.maxY)
        ctx.scaleBy(x: 1, y: -1)
        ctx.draw(image, in: CGRect(origin: .zero, size: rect.size))
        ctx.restoreGState()
    }

    private func drawFlowArrow(_ connector: FlowArrowConnector, color: ColorRGBA, density: CGFloat, ctx: CGContext) {
        let dx = connector.end.x - connector.start.x
        let dy = connector.end.y - connector.start.y
        let length = hypot(dx, dy)
        guard length > 4 else { return }

        let angle = atan2(dy, dx)
        let lw = max(2.0, 2.5 * density)
        let headLen = min(length * 0.55, 10.0 * density)
        let headW = min(length * 0.55, 8.5 * density)
        let shaftEnd = CGPoint(
            x: connector.end.x - cos(angle) * (headLen * 0.72),
            y: connector.end.y - sin(angle) * (headLen * 0.72)
        )

        ctx.saveGState()
        ctx.setLineCap(.round)
        ctx.setStrokeColor(color.cgColor)
        ctx.setLineWidth(lw)
        ctx.move(to: connector.start)
        ctx.addLine(to: shaftEnd)
        ctx.strokePath()

        let perpX = -sin(angle)
        let perpY = cos(angle)
        let baseCenter = CGPoint(
            x: connector.end.x - cos(angle) * headLen,
            y: connector.end.y - sin(angle) * headLen
        )
        let left = CGPoint(x: baseCenter.x + perpX * (headW / 2), y: baseCenter.y + perpY * (headW / 2))
        let right = CGPoint(x: baseCenter.x - perpX * (headW / 2), y: baseCenter.y - perpY * (headW / 2))

        ctx.setFillColor(color.cgColor)
        ctx.beginPath()
        ctx.move(to: connector.end)
        ctx.addLine(to: left)
        ctx.addLine(to: right)
        ctx.closePath()
        ctx.fillPath()
        ctx.restoreGState()
    }

    private func drawStepBadge(
        index: Int,
        style: StepBadgeStyle,
        color: ColorRGBA,
        in cellRect: CGRect,
        density: CGFloat,
        ctx: CGContext
    ) {
        let inset = 8.0 * density
        ctx.saveGState()

        switch style {
        case .none:
            break

        case .numberedCircle:
            let diameter = 24.0 * density
            let rect = CGRect(x: cellRect.minX + inset, y: cellRect.minY + inset, width: diameter, height: diameter)
            ctx.setFillColor(color.cgColor)
            ctx.setStrokeColor(ColorRGBA.pureWhite.withAlpha(0.95).cgColor)
            ctx.setLineWidth(1.8 * density)
            ctx.fillEllipse(in: rect)
            ctx.strokeEllipse(in: rect)

            drawCenteredText(
                "\(index)",
                center: CGPoint(x: rect.midX, y: rect.midY),
                fontSize: diameter * 0.56,
                bold: true,
                color: .pureWhite,
                ctx: ctx
            )

        case .stepPill:
            let text = "Step \(index)"
            let fontSize = 11.5 * density
            let pillH = 22.0 * density
            let pillW = max(54.0 * density, CGFloat(text.count) * fontSize * 0.62 + 16.0 * density)
            let rect = CGRect(x: cellRect.minX + inset, y: cellRect.minY + inset, width: pillW, height: pillH)
            let path = CGPath(roundedRect: rect, cornerWidth: pillH / 2, cornerHeight: pillH / 2, transform: nil)
            ctx.setFillColor(color.cgColor)
            ctx.setStrokeColor(ColorRGBA.pureWhite.withAlpha(0.92).cgColor)
            ctx.setLineWidth(1.5 * density)
            ctx.addPath(path)
            ctx.drawPath(using: .fillStroke)

            drawCenteredText(
                text,
                center: CGPoint(x: rect.midX, y: rect.midY),
                fontSize: fontSize,
                bold: true,
                color: .pureWhite,
                ctx: ctx
            )
        }

        ctx.restoreGState()
    }

    private func drawCaption(
        _ text: String,
        in rect: CGRect,
        color: ColorRGBA,
        density: CGFloat,
        ctx: CGContext
    ) {
        drawCenteredText(
            text,
            center: CGPoint(x: rect.midX, y: rect.midY),
            fontSize: 13.0 * density,
            bold: false,
            color: color,
            ctx: ctx
        )
    }

    private func drawCenteredText(
        _ text: String,
        center: CGPoint,
        fontSize: CGFloat,
        bold: Bool,
        color: ColorRGBA,
        ctx: CGContext
    ) {
        let nsFont = NSFont.systemFont(ofSize: fontSize, weight: bold ? .bold : .medium)
        let attrs: [NSAttributedString.Key: Any] = [
            .font: nsFont,
            .foregroundColor: color.nsColor
        ]
        let attrStr = NSAttributedString(string: text, attributes: attrs)
        let line = CTLineCreateWithAttributedString(attrStr)
        let bounds = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)

        ctx.saveGState()
        ctx.translateBy(x: center.x, y: center.y)
        ctx.scaleBy(x: 1, y: -1)
        ctx.textPosition = CGPoint(
            x: -bounds.width / 2.0 - bounds.origin.x,
            y: -bounds.height / 2.0 - bounds.origin.y
        )
        CTLineDraw(line, ctx)
        ctx.restoreGState()
    }
}
