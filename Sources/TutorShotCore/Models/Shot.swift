import Foundation

public struct CapturedCursor: Codable, Equatable, Hashable, Sendable {
    public var originalPosition: NormalizedPoint
    public var currentPosition: NormalizedPoint
    public var wasInsideWindow: Bool

    public init(
        originalPosition: NormalizedPoint,
        currentPosition: NormalizedPoint? = nil,
        wasInsideWindow: Bool = true
    ) {
        self.originalPosition = originalPosition
        self.currentPosition = currentPosition ?? originalPosition
        self.wasInsideWindow = wasInsideWindow
    }

    /// Renders only if the cursor was captured inside the window or was explicitly repositioned by the user/CLI.
    public var shouldRender: Bool {
        wasInsideWindow || currentPosition != originalPosition
    }
}

public struct ShotStyleOverride: Codable, Equatable, Hashable, Sendable {
    public var frameStyle: FrameStyle?
    public var cursorStyle: CursorStyle?
    public var exportSpec: ExportSpec?

    public init(
        frameStyle: FrameStyle? = nil,
        cursorStyle: CursorStyle? = nil,
        exportSpec: ExportSpec? = nil
    ) {
        self.frameStyle = frameStyle
        self.cursorStyle = cursorStyle
        self.exportSpec = exportSpec
    }

    public var isEmpty: Bool {
        frameStyle == nil && cursorStyle == nil && exportSpec == nil
    }
}

public struct Shot: Identifiable, Codable, Equatable, Sendable {
    public var id: UUID
    public var title: String
    public var createdAt: Date
    public var sourceAppName: String
    public var sourceWindowTitle: String
    public var rawPixelWidth: Int
    public var rawPixelHeight: Int
    public var backingScale: Double
    public var capturedCursor: CapturedCursor?
    public var cropRect: NormalizedRect?
    public var annotations: [AnnotationItem]
    public var presetID: UUID
    public var styleOverride: ShotStyleOverride?

    public init(
        id: UUID = UUID(),
        title: String,
        createdAt: Date = Date(),
        sourceAppName: String,
        sourceWindowTitle: String = "",
        rawPixelWidth: Int,
        rawPixelHeight: Int,
        backingScale: Double = 2.0,
        capturedCursor: CapturedCursor? = nil,
        cropRect: NormalizedRect? = nil,
        annotations: [AnnotationItem] = [],
        presetID: UUID,
        styleOverride: ShotStyleOverride? = nil
    ) {
        self.id = id
        self.title = title
        self.createdAt = createdAt
        self.sourceAppName = sourceAppName
        self.sourceWindowTitle = sourceWindowTitle
        self.rawPixelWidth = rawPixelWidth
        self.rawPixelHeight = rawPixelHeight
        self.backingScale = max(1.0, backingScale)
        self.capturedCursor = capturedCursor
        self.cropRect = cropRect
        self.annotations = annotations
        self.presetID = presetID
        self.styleOverride = styleOverride
    }

    public func effectiveFrameStyle(using preset: StylePreset) -> FrameStyle {
        styleOverride?.frameStyle ?? preset.frameStyle
    }

    public func effectiveCursorStyle(using preset: StylePreset) -> CursorStyle {
        styleOverride?.cursorStyle ?? preset.cursorStyle
    }

    public func effectiveExportSpec(using preset: StylePreset) -> ExportSpec {
        styleOverride?.exportSpec ?? preset.exportSpec
    }

    public var nextStepNumber: Int {
        let maxNum = annotations
            .filter { $0.kind == .stepBadge }
            .map(\.stepNumber)
            .max() ?? 0
        return maxNum + 1
    }
}

public struct TutorialProject: Identifiable, Codable, Equatable, Sendable {
    public var id: UUID
    public var name: String
    public var createdAt: Date
    public var updatedAt: Date
    public var defaultPresetID: UUID
    public var shots: [Shot]
    public var composites: [CompositeShot]
    public var lockedCropRect: NormalizedRect?

    public init(
        id: UUID = UUID(),
        name: String,
        createdAt: Date = Date(),
        updatedAt: Date = Date(),
        defaultPresetID: UUID,
        shots: [Shot] = [],
        composites: [CompositeShot] = [],
        lockedCropRect: NormalizedRect? = nil
    ) {
        self.id = id
        self.name = name
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.defaultPresetID = defaultPresetID
        self.shots = shots
        self.composites = composites
        self.lockedCropRect = lockedCropRect
    }

    enum CodingKeys: String, CodingKey {
        case id, name, createdAt, updatedAt, defaultPresetID, shots, composites, lockedCropRect
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decode(UUID.self, forKey: .id)
        self.name = try container.decode(String.self, forKey: .name)
        self.createdAt = try container.decode(Date.self, forKey: .createdAt)
        self.updatedAt = try container.decode(Date.self, forKey: .updatedAt)
        self.defaultPresetID = try container.decode(UUID.self, forKey: .defaultPresetID)
        self.shots = try container.decodeIfPresent([Shot].self, forKey: .shots) ?? []
        self.composites = try container.decodeIfPresent([CompositeShot].self, forKey: .composites) ?? []
        self.lockedCropRect = try container.decodeIfPresent(NormalizedRect.self, forKey: .lockedCropRect)
    }
}
