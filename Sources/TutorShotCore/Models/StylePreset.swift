import Foundation

public enum WindowSizeSpec: Codable, Equatable, Hashable, Sendable {
    case aspectRatio(widthRatio: Double, heightRatio: Double)
    case fixedSize(width: Double, height: Double)
    case keepCurrent

    public var displayName: String {
        switch self {
        case let .aspectRatio(w, h):
            return "\(Self.formatNumber(w)):\(Self.formatNumber(h))"
        case let .fixedSize(w, h):
            return "\(Int(w.rounded()))×\(Int(h.rounded()))"
        case .keepCurrent:
            return "保持原尺寸"
        }
    }

    public var aspectValue: Double? {
        switch self {
        case let .aspectRatio(w, h) where w > 0 && h > 0:
            return w / h
        case let .fixedSize(w, h) where w > 0 && h > 0:
            return w / h
        default:
            return nil
        }
    }

    private static func formatNumber(_ value: Double) -> String {
        if value.rounded() == value {
            return String(Int(value))
        }
        return String(format: "%.1f", value)
    }
}

public enum CornerMode: Codable, Equatable, Hashable, Sendable {
    /// Fills any transparent macOS window corner pixels with `backgroundColor` to guarantee a 100% opaque crisp rectangle.
    case fillCornersOpaque
    /// Clips content cleanly to a specified corner radius (in output pixels), with optional transparent outer corners.
    case roundedClip(radiusPx: Double, transparentOuter: Bool)

    public var isOpaqueFill: Bool {
        if case .fillCornersOpaque = self { return true }
        return false
    }
}

public struct FrameStyle: Codable, Equatable, Hashable, Sendable {
    /// Exact crisp outer stroke width in output pixels (e.g. 0, 1, 2, ...).
    public var borderWidthPx: Int
    public var borderColor: ColorRGBA
    /// Extra solid padding around the window content inside the outer border, in output pixels.
    public var paddingPx: Int
    /// Solid fill color used for padding and opaque corner backfill.
    public var backgroundColor: ColorRGBA
    public var cornerMode: CornerMode

    public init(
        borderWidthPx: Int = 1,
        borderColor: ColorRGBA = .cleanGrayBorder,
        paddingPx: Int = 0,
        backgroundColor: ColorRGBA = .pureWhite,
        cornerMode: CornerMode = .fillCornersOpaque
    ) {
        self.borderWidthPx = max(0, min(borderWidthPx, 128))
        self.borderColor = borderColor
        self.paddingPx = max(0, min(paddingPx, 256))
        self.backgroundColor = backgroundColor
        self.cornerMode = cornerMode
    }

    /// Total pixels added on each side of the content image.
    public var totalInsetPerSide: Int {
        borderWidthPx + paddingPx
    }
}

public enum CursorShape: String, Codable, Equatable, CaseIterable, Sendable {
    case targetCircle
    case hollowRing
    case solidDot
    case spotlight
    case arrow

    public var displayName: String {
        switch self {
        case .targetCircle: return "带圆心的圆形"
        case .hollowRing: return "空心圆环"
        case .solidDot: return "实心圆点"
        case .spotlight: return "高亮光晕圆"
        case .arrow: return "简洁矢量箭头"
        }
    }
}

public struct CursorStyle: Codable, Equatable, Hashable, Sendable {
    public var isVisible: Bool
    public var shape: CursorShape
    /// Outer diameter (or arrow length) in 1x logical reference pixels.
    public var diameter: Double
    public var ringLineWidth: Double
    public var centerDotRadius: Double
    public var primaryColor: ColorRGBA
    public var accentColor: ColorRGBA
    public var fillOpacity: Double

    public init(
        isVisible: Bool = true,
        shape: CursorShape = .targetCircle,
        diameter: Double = 36.0,
        ringLineWidth: Double = 2.5,
        centerDotRadius: Double = 4.0,
        primaryColor: ColorRGBA = .tutorialRed,
        accentColor: ColorRGBA = .pureWhite,
        fillOpacity: Double = 0.14
    ) {
        self.isVisible = isVisible
        self.shape = shape
        self.diameter = max(10, min(diameter, 160))
        self.ringLineWidth = max(1, min(ringLineWidth, 16))
        self.centerDotRadius = max(1.5, min(centerDotRadius, 24))
        self.primaryColor = primaryColor
        self.accentColor = accentColor
        self.fillOpacity = min(max(fillOpacity, 0), 1)
    }
}

public struct AnnotationDefaults: Codable, Equatable, Hashable, Sendable {
    public var strokeColor: ColorRGBA
    public var strokeWidth: Double
    public var rectangleCornerRadius: Double
    public var badgeFillColor: ColorRGBA
    public var badgeTextColor: ColorRGBA
    public var badgeSize: Double
    public var blurKind: BlurKind
    public var blurIntensity: Double

    public init(
        strokeColor: ColorRGBA = .tutorialRed,
        strokeWidth: Double = 3.0,
        rectangleCornerRadius: Double = 6.0,
        badgeFillColor: ColorRGBA = .tutorialRed,
        badgeTextColor: ColorRGBA = .pureWhite,
        badgeSize: Double = 28.0,
        blurKind: BlurKind = .gaussian,
        blurIntensity: Double = 14.0
    ) {
        self.strokeColor = strokeColor
        self.strokeWidth = strokeWidth
        self.rectangleCornerRadius = rectangleCornerRadius
        self.badgeFillColor = badgeFillColor
        self.badgeTextColor = badgeTextColor
        self.badgeSize = badgeSize
        self.blurKind = blurKind
        self.blurIntensity = blurIntensity
    }
}

public enum ExportFormat: String, Codable, Equatable, CaseIterable, Sendable {
    case png
    case jpeg

    public var fileExtension: String {
        switch self {
        case .png: return "png"
        case .jpeg: return "jpg"
        }
    }

    public var displayName: String {
        switch self {
        case .png: return "PNG (无损)"
        case .jpeg: return "JPEG (轻量)"
        }
    }
}

public enum ExportScaleMode: Codable, Equatable, Hashable, Sendable {
    case original
    case logical1x
    case fixedWidth(Int)

    public var displayName: String {
        switch self {
        case .original: return "原始 Retina 分辨率"
        case .logical1x: return "标准 1x 尺寸"
        case let .fixedWidth(w): return "统一宽度 \(w)px"
        }
    }
}

public struct ExportSpec: Codable, Equatable, Hashable, Sendable {
    public var format: ExportFormat
    public var jpegQuality: Double
    public var scaleMode: ExportScaleMode
    public var filenameTemplate: String

    public init(
        format: ExportFormat = .png,
        jpegQuality: Double = 0.92,
        scaleMode: ExportScaleMode = .original,
        filenameTemplate: String = "step-{nn}"
    ) {
        self.format = format
        self.jpegQuality = min(max(jpegQuality, 0.1), 1.0)
        self.scaleMode = scaleMode
        self.filenameTemplate = filenameTemplate
    }
}

public struct StylePreset: Identifiable, Codable, Equatable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var windowSize: WindowSizeSpec
    public var frameStyle: FrameStyle
    public var cursorStyle: CursorStyle
    public var annotationDefaults: AnnotationDefaults
    public var exportSpec: ExportSpec
    /// When enabled, captures the target app's popup menus / tooltips overlapping the window.
    public var includeAppPopups: Bool

    public init(
        id: UUID = UUID(),
        name: String,
        windowSize: WindowSizeSpec = .aspectRatio(widthRatio: 4, heightRatio: 3),
        frameStyle: FrameStyle = .init(),
        cursorStyle: CursorStyle = .init(),
        annotationDefaults: AnnotationDefaults = .init(),
        exportSpec: ExportSpec = .init(),
        includeAppPopups: Bool = false
    ) {
        self.id = id
        self.name = name
        self.windowSize = windowSize
        self.frameStyle = frameStyle
        self.cursorStyle = cursorStyle
        self.annotationDefaults = annotationDefaults
        self.exportSpec = exportSpec
        self.includeAppPopups = includeAppPopups
    }

    public static let builtInPresets: [StylePreset] = [
        StylePreset(
            id: UUID(uuidString: "11111111-1111-4111-8111-111111111101")!,
            name: "教程标准 4:3 · 1px 细框 · 带圆心光标",
            windowSize: .aspectRatio(widthRatio: 4, heightRatio: 3),
            frameStyle: FrameStyle(
                borderWidthPx: 1,
                borderColor: .cleanGrayBorder,
                paddingPx: 0,
                backgroundColor: .pureWhite,
                cornerMode: .fillCornersOpaque
            ),
            cursorStyle: CursorStyle(
                isVisible: true,
                shape: .targetCircle,
                diameter: 36,
                ringLineWidth: 2.5,
                centerDotRadius: 4.0,
                primaryColor: .tutorialRed,
                accentColor: .pureWhite,
                fillOpacity: 0.14
            ),
            annotationDefaults: AnnotationDefaults(),
            exportSpec: ExportSpec(format: .png, scaleMode: .original, filenameTemplate: "step-{nn}"),
            includeAppPopups: false
        ),
        StylePreset(
            id: UUID(uuidString: "11111111-1111-4111-8111-111111111102")!,
            name: "宽屏演示 16:9 · 2px 灰框 · 带圆心光标",
            windowSize: .aspectRatio(widthRatio: 16, heightRatio: 9),
            frameStyle: FrameStyle(
                borderWidthPx: 2,
                borderColor: .cleanGrayBorder,
                paddingPx: 0,
                backgroundColor: .pureWhite,
                cornerMode: .fillCornersOpaque
            ),
            cursorStyle: CursorStyle(
                isVisible: true,
                shape: .targetCircle,
                diameter: 38,
                ringLineWidth: 2.5,
                centerDotRadius: 4.5,
                primaryColor: .tutorialRed,
                accentColor: .pureWhite,
                fillOpacity: 0.14
            ),
            annotationDefaults: AnnotationDefaults(),
            exportSpec: ExportSpec(format: .png, scaleMode: .fixedWidth(1600), filenameTemplate: "step-{nn}"),
            includeAppPopups: false
        ),
        StylePreset(
            id: UUID(uuidString: "11111111-1111-4111-8111-111111111103")!,
            name: "深色文章 4:3 · 2px 暗边 · 隐藏鼠标",
            windowSize: .aspectRatio(widthRatio: 4, heightRatio: 3),
            frameStyle: FrameStyle(
                borderWidthPx: 2,
                borderColor: .subtleDarkBorder,
                paddingPx: 0,
                backgroundColor: ColorRGBA(hex: "#111827"),
                cornerMode: .fillCornersOpaque
            ),
            cursorStyle: CursorStyle(isVisible: false, shape: .targetCircle),
            annotationDefaults: AnnotationDefaults(strokeColor: .tutorialOrange),
            exportSpec: ExportSpec(format: .png, scaleMode: .original, filenameTemplate: "shot-{nn}"),
            includeAppPopups: false
        ),
        StylePreset(
            id: UUID(uuidString: "11111111-1111-4111-8111-111111111104")!,
            name: "紧贴无边距 4:3 · 0px 零外框",
            windowSize: .aspectRatio(widthRatio: 4, heightRatio: 3),
            frameStyle: FrameStyle(
                borderWidthPx: 0,
                borderColor: .cleanGrayBorder,
                paddingPx: 0,
                backgroundColor: .pureWhite,
                cornerMode: .fillCornersOpaque
            ),
            cursorStyle: CursorStyle(isVisible: true, shape: .targetCircle),
            annotationDefaults: AnnotationDefaults(),
            exportSpec: ExportSpec(format: .png, scaleMode: .original, filenameTemplate: "fig-{nn}"),
            includeAppPopups: false
        )
    ]
}
