import Foundation

public struct NormalizedPoint: Codable, Equatable, Hashable, Sendable {
    public var x: Double
    public var y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }

    public var clampedToUnit: NormalizedPoint {
        NormalizedPoint(x: min(max(x, 0), 1), y: min(max(y, 0), 1))
    }

    public func distance(to other: NormalizedPoint) -> Double {
        hypot(x - other.x, y - other.y)
    }
}

public struct NormalizedRect: Codable, Equatable, Hashable, Sendable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    public static let full = NormalizedRect(x: 0, y: 0, width: 1, height: 1)

    public var minX: Double { min(x, x + width) }
    public var maxX: Double { max(x, x + width) }
    public var minY: Double { min(y, y + height) }
    public var maxY: Double { max(y, y + height) }

    public var center: NormalizedPoint {
        NormalizedPoint(x: (minX + maxX) / 2, y: (minY + maxY) / 2)
    }

    public var standardized: NormalizedRect {
        NormalizedRect(x: minX, y: minY, width: abs(width), height: abs(height))
    }

    public var clampedToUnit: NormalizedRect {
        let s = standardized
        let x0 = min(max(s.x, 0), 1)
        let y0 = min(max(s.y, 0), 1)
        let x1 = min(max(s.maxX, 0), 1)
        let y1 = min(max(s.maxY, 0), 1)
        return NormalizedRect(x: x0, y: y0, width: max(0, x1 - x0), height: max(0, y1 - y0))
    }

    public func contains(_ point: NormalizedPoint, tolerance: Double = 0) -> Bool {
        point.x >= (minX - tolerance)
            && point.x <= (maxX + tolerance)
            && point.y >= (minY - tolerance)
            && point.y <= (maxY + tolerance)
    }

    public func translated(dx: Double, dy: Double) -> NormalizedRect {
        NormalizedRect(x: x + dx, y: y + dy, width: width, height: height)
    }
}

public enum AnnotationKind: String, Codable, Equatable, CaseIterable, Sendable {
    case rectangle
    case ellipse
    case arrow
    case stepBadge
    case blur

    public var displayName: String {
        switch self {
        case .rectangle: return "红框"
        case .ellipse: return "红圈"
        case .arrow: return "箭头"
        case .stepBadge: return "步骤序号"
        case .blur: return "隐私打码"
        }
    }
}

public enum BlurKind: String, Codable, Equatable, CaseIterable, Sendable {
    case gaussian
    case pixelate

    public var displayName: String {
        switch self {
        case .gaussian: return "高斯模糊"
        case .pixelate: return "像素马赛克"
        }
    }
}

public struct AnnotationItem: Identifiable, Codable, Equatable, Sendable {
    public var id: UUID
    public var kind: AnnotationKind
    public var rect: NormalizedRect
    public var startPoint: NormalizedPoint?
    public var endPoint: NormalizedPoint?
    public var color: ColorRGBA
    public var textColor: ColorRGBA
    public var lineWidth: Double
    public var cornerRadius: Double
    public var stepNumber: Int
    public var badgeSize: Double
    public var blurKind: BlurKind
    public var blurIntensity: Double

    public init(
        id: UUID = UUID(),
        kind: AnnotationKind,
        rect: NormalizedRect = .full,
        startPoint: NormalizedPoint? = nil,
        endPoint: NormalizedPoint? = nil,
        color: ColorRGBA = .tutorialRed,
        textColor: ColorRGBA = .pureWhite,
        lineWidth: Double = 3.0,
        cornerRadius: Double = 6.0,
        stepNumber: Int = 1,
        badgeSize: Double = 28.0,
        blurKind: BlurKind = .gaussian,
        blurIntensity: Double = 14.0
    ) {
        self.id = id
        self.kind = kind
        self.rect = rect
        self.startPoint = startPoint
        self.endPoint = endPoint
        self.color = color
        self.textColor = textColor
        self.lineWidth = lineWidth
        self.cornerRadius = cornerRadius
        self.stepNumber = stepNumber
        self.badgeSize = badgeSize
        self.blurKind = blurKind
        self.blurIntensity = blurIntensity
    }

    public static func rectangle(
        rect: NormalizedRect,
        defaults: AnnotationDefaults = .init()
    ) -> AnnotationItem {
        AnnotationItem(
            kind: .rectangle,
            rect: rect.standardized,
            color: defaults.strokeColor,
            lineWidth: defaults.strokeWidth,
            cornerRadius: defaults.rectangleCornerRadius
        )
    }

    public static func ellipse(
        rect: NormalizedRect,
        defaults: AnnotationDefaults = .init()
    ) -> AnnotationItem {
        AnnotationItem(
            kind: .ellipse,
            rect: rect.standardized,
            color: defaults.strokeColor,
            lineWidth: defaults.strokeWidth,
            cornerRadius: 0
        )
    }

    public static func arrow(
        start: NormalizedPoint,
        end: NormalizedPoint,
        defaults: AnnotationDefaults = .init()
    ) -> AnnotationItem {
        let box = NormalizedRect(
            x: min(start.x, end.x),
            y: min(start.y, end.y),
            width: abs(end.x - start.x),
            height: abs(end.y - start.y)
        )
        return AnnotationItem(
            kind: .arrow,
            rect: box,
            startPoint: start,
            endPoint: end,
            color: defaults.strokeColor,
            lineWidth: defaults.strokeWidth
        )
    }

    public static func stepBadge(
        at point: NormalizedPoint,
        number: Int,
        defaults: AnnotationDefaults = .init()
    ) -> AnnotationItem {
        AnnotationItem(
            kind: .stepBadge,
            rect: NormalizedRect(x: point.x, y: point.y, width: 0, height: 0),
            color: defaults.badgeFillColor,
            textColor: defaults.badgeTextColor,
            lineWidth: 2.0,
            stepNumber: number,
            badgeSize: defaults.badgeSize
        )
    }

    public static func blur(
        rect: NormalizedRect,
        defaults: AnnotationDefaults = .init()
    ) -> AnnotationItem {
        AnnotationItem(
            kind: .blur,
            rect: rect.standardized,
            color: .subtleDarkBorder,
            lineWidth: 1.0,
            cornerRadius: 4.0,
            blurKind: defaults.blurKind,
            blurIntensity: defaults.blurIntensity
        )
    }
}
