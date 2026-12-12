import Foundation

public enum CompositeLayoutCategory: String, CaseIterable, Sendable {
    case horizontal = "横向步骤"
    case grid = "矩阵宫格"
    case vertical = "纵向长图"
    case hero = "主从聚焦"
}

public enum CompositeLayoutKind: String, Codable, Equatable, Hashable, CaseIterable, Sendable, Identifiable {
    case horizontal2
    case horizontal3
    case horizontal4
    case horizontalAuto
    case grid2x2
    case grid3x2
    case grid2x3
    case vertical2
    case vertical3
    case verticalAuto
    case heroLeft2Right
    case heroTop2Bottom
    case heroTop3Bottom

    public var id: String { rawValue }

    public var category: CompositeLayoutCategory {
        switch self {
        case .horizontal2, .horizontal3, .horizontal4, .horizontalAuto:
            return .horizontal
        case .grid2x2, .grid3x2, .grid2x3:
            return .grid
        case .vertical2, .vertical3, .verticalAuto:
            return .vertical
        case .heroLeft2Right, .heroTop2Bottom, .heroTop3Bottom:
            return .hero
        }
    }

    public var displayName: String {
        switch self {
        case .horizontal2: return "横向 1×2"
        case .horizontal3: return "横向 1×3"
        case .horizontal4: return "横向 1×4"
        case .horizontalAuto: return "横向单行 1×N"
        case .grid2x2: return "田字 2×2"
        case .grid3x2: return "六步 3×2"
        case .grid2x3: return "六步 2×3"
        case .vertical2: return "纵向 2×1"
        case .vertical3: return "纵向 3×1"
        case .verticalAuto: return "纵向单列 N×1"
        case .heroLeft2Right: return "左1大 + 右2小"
        case .heroTop2Bottom: return "上1大 + 下2小"
        case .heroTop3Bottom: return "上1大 + 下3小"
        }
    }

    public var shortLabel: String {
        switch self {
        case .horizontal2: return "1×2"
        case .horizontal3: return "1×3"
        case .horizontal4: return "1×4"
        case .horizontalAuto: return "1×N"
        case .grid2x2: return "2×2"
        case .grid3x2: return "3×2"
        case .grid2x3: return "2×3"
        case .vertical2: return "2×1"
        case .vertical3: return "3×1"
        case .verticalAuto: return "N×1"
        case .heroLeft2Right: return "左1右2"
        case .heroTop2Bottom: return "上1下2"
        case .heroTop3Bottom: return "上1下3"
        }
    }

    public static func recommended(for count: Int) -> CompositeLayoutKind {
        switch count {
        case ...2: return .horizontal2
        case 3: return .horizontal3
        case 4: return .grid2x2
        case 5...6: return .grid3x2
        default: return .horizontalAuto
        }
    }
}

public enum CompositeAlignmentMode: String, Codable, Equatable, Hashable, CaseIterable, Sendable, Identifiable {
    case preserveUIScale
    case equalEdgeFit
    case uniformGridContain

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .preserveUIScale: return "保持 UI 字号一致"
        case .equalEdgeFit: return "等高/等宽对齐"
        case .uniformGridContain: return "严格等大宫格"
        }
    }

    public var description: String {
        switch self {
        case .preserveUIScale:
            return "各局部小图保持同一界面缩放比例，不足处以纯色底居中补齐，避免窄图文字被放大。"
        case .equalEdgeFit:
            return "横排统一高度、竖排统一宽度，等比缩放且不裁切原始内容。"
        case .uniformGridContain:
            return "所有格子严格等宽等高，每张图居中完整显示，适合规整宫格。"
        }
    }
}

public enum StepBadgeStyle: String, Codable, Equatable, Hashable, CaseIterable, Sendable, Identifiable {
    case none
    case numberedCircle
    case stepPill

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .none: return "无角标"
        case .numberedCircle: return "圆形序号 ①②③"
        case .stepPill: return "胶囊 Step 1"
        }
    }
}

public struct CompositeStyle: Codable, Equatable, Hashable, Sendable {
    public var layout: CompositeLayoutKind
    public var alignmentMode: CompositeAlignmentMode
    public var gapPx: Int
    public var outerPaddingPx: Int
    public var canvasBackgroundColor: ColorRGBA
    public var cellBorderWidthPx: Int
    public var cellBorderColor: ColorRGBA
    public var cellBackgroundColor: ColorRGBA
    public var outerBorderWidthPx: Int
    public var outerBorderColor: ColorRGBA
    public var showFlowArrows: Bool
    public var arrowColor: ColorRGBA
    public var badgeStyle: StepBadgeStyle
    public var badgeColor: ColorRGBA
    public var showCaptions: Bool
    public var captionColor: ColorRGBA
    public var exportSpec: ExportSpec

    public init(
        layout: CompositeLayoutKind = .horizontal3,
        alignmentMode: CompositeAlignmentMode = .preserveUIScale,
        gapPx: Int = 18,
        outerPaddingPx: Int = 14,
        canvasBackgroundColor: ColorRGBA = .softPaper,
        cellBorderWidthPx: Int = 1,
        cellBorderColor: ColorRGBA = .cleanGrayBorder,
        cellBackgroundColor: ColorRGBA = .pureWhite,
        outerBorderWidthPx: Int = 1,
        outerBorderColor: ColorRGBA = .cleanGrayBorder,
        showFlowArrows: Bool = true,
        arrowColor: ColorRGBA = .tutorialRed,
        badgeStyle: StepBadgeStyle = .numberedCircle,
        badgeColor: ColorRGBA = .tutorialRed,
        showCaptions: Bool = false,
        captionColor: ColorRGBA = ColorRGBA(hex: "#1F2937"),
        exportSpec: ExportSpec = ExportSpec(format: .png, scaleMode: .original, filenameTemplate: "combo-{nn}")
    ) {
        self.layout = layout
        self.alignmentMode = alignmentMode
        self.gapPx = max(0, min(gapPx, 80))
        self.outerPaddingPx = max(0, min(outerPaddingPx, 96))
        self.canvasBackgroundColor = canvasBackgroundColor
        self.cellBorderWidthPx = max(0, min(cellBorderWidthPx, 16))
        self.cellBorderColor = cellBorderColor
        self.cellBackgroundColor = cellBackgroundColor
        self.outerBorderWidthPx = max(0, min(outerBorderWidthPx, 64))
        self.outerBorderColor = outerBorderColor
        self.showFlowArrows = showFlowArrows
        self.arrowColor = arrowColor
        self.badgeStyle = badgeStyle
        self.badgeColor = badgeColor
        self.showCaptions = showCaptions
        self.captionColor = captionColor
        self.exportSpec = exportSpec
    }
}

public struct CompositeStyleRecipe: Identifiable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let summary: String
    public let style: CompositeStyle

    public static let builtInRecipes: [CompositeStyleRecipe] = [
        CompositeStyleRecipe(
            id: "h3-steps",
            name: "三连横排步骤条",
            summary: "1×3 · 保持字号一致 · 流程红箭头 + 序号角标",
            style: CompositeStyle(
                layout: .horizontal3,
                alignmentMode: .preserveUIScale,
                gapPx: 22,
                outerPaddingPx: 14,
                canvasBackgroundColor: .softPaper,
                cellBorderWidthPx: 1,
                outerBorderWidthPx: 1,
                showFlowArrows: true,
                badgeStyle: .numberedCircle,
                showCaptions: false
            )
        ),
        CompositeStyleRecipe(
            id: "grid-2x2",
            name: "田字四步宫格 2×2",
            summary: "2×2 · 严格等大宫格 · 清晰步骤序号",
            style: CompositeStyle(
                layout: .grid2x2,
                alignmentMode: .uniformGridContain,
                gapPx: 20,
                outerPaddingPx: 14,
                canvasBackgroundColor: .softPaper,
                cellBorderWidthPx: 1,
                outerBorderWidthPx: 1,
                showFlowArrows: true,
                badgeStyle: .numberedCircle,
                showCaptions: false
            )
        ),
        CompositeStyleRecipe(
            id: "h2-compare",
            name: "双步 / 前后对比 1×2",
            summary: "1×2 · 等高对齐 · Step 胶囊 + 底部图注",
            style: CompositeStyle(
                layout: .horizontal2,
                alignmentMode: .equalEdgeFit,
                gapPx: 24,
                outerPaddingPx: 14,
                canvasBackgroundColor: .pureWhite,
                cellBorderWidthPx: 1,
                outerBorderWidthPx: 1,
                showFlowArrows: true,
                badgeStyle: .stepPill,
                showCaptions: true
            )
        ),
        CompositeStyleRecipe(
            id: "hero-left-2",
            name: "主从聚焦 · 左1大右2小",
            summary: "左侧总览 + 右侧两步局部特写",
            style: CompositeStyle(
                layout: .heroLeft2Right,
                alignmentMode: .equalEdgeFit,
                gapPx: 20,
                outerPaddingPx: 14,
                canvasBackgroundColor: .softPaper,
                cellBorderWidthPx: 1,
                outerBorderWidthPx: 1,
                showFlowArrows: true,
                badgeStyle: .stepPill,
                showCaptions: false
            )
        ),
        CompositeStyleRecipe(
            id: "hero-top-3",
            name: "主从聚焦 · 上1大下3小",
            summary: "上方总览 + 下方三步局部特写",
            style: CompositeStyle(
                layout: .heroTop3Bottom,
                alignmentMode: .equalEdgeFit,
                gapPx: 18,
                outerPaddingPx: 14,
                canvasBackgroundColor: .softPaper,
                cellBorderWidthPx: 1,
                outerBorderWidthPx: 1,
                showFlowArrows: true,
                badgeStyle: .numberedCircle,
                showCaptions: false
            )
        ),
        CompositeStyleRecipe(
            id: "vertical-flow",
            name: "纵向步骤长图（移动端）",
            summary: "单列竖排 · 向下箭头 + 底部说明条",
            style: CompositeStyle(
                layout: .verticalAuto,
                alignmentMode: .equalEdgeFit,
                gapPx: 22,
                outerPaddingPx: 14,
                canvasBackgroundColor: .pureWhite,
                cellBorderWidthPx: 1,
                outerBorderWidthPx: 1,
                showFlowArrows: true,
                badgeStyle: .stepPill,
                showCaptions: true
            )
        )
    ]
}

public struct CompositeTile: Identifiable, Codable, Equatable, Hashable, Sendable {
    public var id: UUID
    public var shotID: UUID
    public var caption: String

    public init(id: UUID = UUID(), shotID: UUID, caption: String = "") {
        self.id = id
        self.shotID = shotID
        self.caption = caption
    }
}

public struct CompositeShot: Identifiable, Codable, Equatable, Sendable {
    public var id: UUID
    public var title: String
    public var createdAt: Date
    public var updatedAt: Date
    public var tiles: [CompositeTile]
    public var style: CompositeStyle

    public init(
        id: UUID = UUID(),
        title: String,
        createdAt: Date = Date(),
        updatedAt: Date = Date(),
        tiles: [CompositeTile],
        style: CompositeStyle = CompositeStyle()
    ) {
        self.id = id
        self.title = title
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.tiles = tiles
        self.style = style
    }
}
