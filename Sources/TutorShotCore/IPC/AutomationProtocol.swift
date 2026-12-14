import CoreGraphics
import Foundation

public enum AutomationCommand: String, Codable, Sendable {
    case ping
    case windows
    case presets
    case projects
    case selectProject = "select_project"
    case selectPreset = "select_preset"
    case resize
    case inspectUI = "inspect_ui"
    case capture
    case annotate
    case stitch
    case export
}

public struct AnnotationOperationSpec: Codable, Equatable, Sendable {
    public var kind: AnnotationKind
    public var rect: NormalizedRect?
    public var start: NormalizedPoint?
    public var end: NormalizedPoint?
    public var point: NormalizedPoint?
    public var color: String?
    public var lineWidth: Double?
    public var cornerRadius: Double?
    public var stepNumber: Int?
    public var badgeSize: Double?
    public var blurKind: BlurKind?
    public var blurIntensity: Double?
    /// Convenience logical-pt padding around `rect` (great when framing an exact button rect from `inspect_ui`).
    public var paddingPt: Double?

    public init(
        kind: AnnotationKind,
        rect: NormalizedRect? = nil,
        start: NormalizedPoint? = nil,
        end: NormalizedPoint? = nil,
        point: NormalizedPoint? = nil,
        color: String? = nil,
        lineWidth: Double? = nil,
        cornerRadius: Double? = nil,
        stepNumber: Int? = nil,
        badgeSize: Double? = nil,
        blurKind: BlurKind? = nil,
        blurIntensity: Double? = nil,
        paddingPt: Double? = nil
    ) {
        self.kind = kind
        self.rect = rect
        self.start = start
        self.end = end
        self.point = point
        self.color = color
        self.lineWidth = lineWidth
        self.cornerRadius = cornerRadius
        self.stepNumber = stepNumber
        self.badgeSize = badgeSize
        self.blurKind = blurKind
        self.blurIntensity = blurIntensity
        self.paddingPt = paddingPt
    }
}

public struct AutomationRequest: Codable, Sendable {
    public var command: AutomationCommand

    // Target window selectors
    public var app: String?
    public var windowID: CGWindowID?

    // Project / Preset selectors
    public var projectName: String?
    public var createIfMissing: Bool?
    public var presetNameOrID: String?

    // Resize options
    public var ratio: String?
    public var width: Double?
    public var height: Double?
    public var restore: Bool?

    // UI Inspect options
    public var query: String?
    public var maxElements: Int?

    // Capture options
    public var title: String?
    public var includePopups: Bool?
    public var cropRect: NormalizedRect?
    public var delayMs: Int?

    // Annotate options
    public var shotID: UUID?
    public var clearCrop: Bool?
    public var cursorVisible: Bool?
    public var cursorPosition: NormalizedPoint?
    public var cursorShape: CursorShape?
    public var borderWidthPx: Int?
    public var borderColor: String?
    public var paddingPx: Int?
    public var replaceAnnotations: Bool?
    public var annotations: [AnnotationOperationSpec]?

    // Stitch options
    public var shotIDs: [UUID]?
    public var layout: CompositeLayoutKind?
    public var alignmentMode: CompositeAlignmentMode?
    public var captions: [String]?
    public var showFlowArrows: Bool?
    public var badgeStyle: StepBadgeStyle?
    public var showCaptions: Bool?
    public var outerBorderWidthPx: Int?
    public var cellBorderWidthPx: Int?
    public var fixedWidth: Int?

    // Export options
    public var outDir: String?
    public var compositeID: UUID?
    public var includeComposites: Bool?

    public init(command: AutomationCommand) {
        self.command = command
    }
}

public struct PresetSummaryDTO: Codable, Equatable, Sendable {
    public let id: UUID
    public let name: String
    public let windowSize: String
    public let borderWidthPx: Int
    public let cursorVisible: Bool
    public let cursorShape: String
    public let exportFormat: String
    public let exportScaleMode: String
    public let exportScaleDescription: String
    public let aliases: [String]?

    public init(from preset: StylePreset) {
        self.id = preset.id
        self.name = preset.name
        self.windowSize = preset.windowSize.displayName
        self.borderWidthPx = preset.frameStyle.borderWidthPx
        self.cursorVisible = preset.cursorStyle.isVisible
        self.cursorShape = preset.cursorStyle.shape.rawValue
        self.exportFormat = preset.exportSpec.format.rawValue
        self.exportScaleMode = preset.exportSpec.scaleMode.specIdentifier
        self.exportScaleDescription = preset.exportSpec.scaleMode.displayName
        let presetAliases = StylePreset.aliases(for: preset.id)
        self.aliases = presetAliases.isEmpty ? nil : presetAliases
    }
}

public struct ShotSummaryDTO: Codable, Equatable, Sendable {
    public let id: UUID
    public let title: String
    public let sourceAppName: String
    public let rawPixelWidth: Int
    public let rawPixelHeight: Int
    public let backingScale: Double
    public let rawImagePath: String
    public let hasCrop: Bool
    public let annotationCount: Int
    public let capturedCursor: CapturedCursor?

    public init(shot: Shot, rawImagePath: String) {
        self.id = shot.id
        self.title = shot.title
        self.sourceAppName = shot.sourceAppName
        self.rawPixelWidth = shot.rawPixelWidth
        self.rawPixelHeight = shot.rawPixelHeight
        self.backingScale = shot.backingScale
        self.rawImagePath = rawImagePath
        self.hasCrop = shot.cropRect != nil
        self.annotationCount = shot.annotations.count
        self.capturedCursor = shot.capturedCursor
    }
}

public struct CompositeSummaryDTO: Codable, Equatable, Sendable {
    public let id: UUID
    public let title: String
    public let layout: String
    public let tileCount: Int
    public let tileShotIDs: [UUID]
    public let captions: [String]
    public let exportScaleMode: String

    public init(from comp: CompositeShot) {
        self.id = comp.id
        self.title = comp.title
        self.layout = comp.style.layout.rawValue
        self.tileCount = comp.tiles.count
        self.tileShotIDs = comp.tiles.map(\.shotID)
        self.captions = comp.tiles.map(\.caption)
        self.exportScaleMode = comp.style.exportSpec.scaleMode.specIdentifier
    }
}

public struct ProjectSummaryDTO: Codable, Equatable, Sendable {
    public let id: UUID
    public let name: String
    public let shotCount: Int
    public let compositeCount: Int
    public let isActive: Bool

    public init(project: TutorialProject, isActive: Bool) {
        self.id = project.id
        self.name = project.name
        self.shotCount = project.shots.count
        self.compositeCount = project.composites.count
        self.isActive = isActive
    }
}

public struct ExportedArtifactDTO: Codable, Equatable, Sendable {
    public let kind: String // "shot" | "composite"
    public let id: UUID
    public let title: String
    public let fileName: String
    public let absolutePath: String
    public let width: Int
    public let height: Int
    public let captions: [String]?

    public init(
        kind: String,
        id: UUID,
        title: String,
        fileName: String,
        absolutePath: String,
        width: Int,
        height: Int,
        captions: [String]? = nil
    ) {
        self.kind = kind
        self.id = id
        self.title = title
        self.fileName = fileName
        self.absolutePath = absolutePath
        self.width = width
        self.height = height
        self.captions = captions
    }
}

public struct PingResultDTO: Codable, Equatable, Sendable {
    public let version: String
    public let mode: String
    public let socketPath: String?
    public let activeProjectID: UUID
    public let activeProjectName: String
    public let activePresetID: UUID
    public let activePresetName: String
    public let accessibilityGranted: Bool
    public let screenRecordingGranted: Bool
    public let permissionHint: String?

    public init(
        version: String,
        mode: String = "standalone",
        socketPath: String? = nil,
        activeProjectID: UUID,
        activeProjectName: String,
        activePresetID: UUID,
        activePresetName: String,
        accessibilityGranted: Bool,
        screenRecordingGranted: Bool,
        permissionHint: String? = nil
    ) {
        self.version = version
        self.mode = mode
        self.socketPath = socketPath
        self.activeProjectID = activeProjectID
        self.activeProjectName = activeProjectName
        self.activePresetID = activePresetID
        self.activePresetName = activePresetName
        self.accessibilityGranted = accessibilityGranted
        self.screenRecordingGranted = screenRecordingGranted
        self.permissionHint = permissionHint
    }
}

public struct ResizeResultDTO: Codable, Equatable, Sendable {
    public let appName: String
    public let windowID: CGWindowID
    public let requestedFrame: CGRect
    public let actualFrame: CGRect
    public let didHitAppConstraint: Bool
    public let message: String

    public init(
        appName: String,
        windowID: CGWindowID,
        requestedFrame: CGRect,
        actualFrame: CGRect,
        didHitAppConstraint: Bool,
        message: String
    ) {
        self.appName = appName
        self.windowID = windowID
        self.requestedFrame = requestedFrame
        self.actualFrame = actualFrame
        self.didHitAppConstraint = didHitAppConstraint
        self.message = message
    }
}

public struct AutomationPayload: Codable, Equatable, Sendable {
    public var ping: PingResultDTO?
    public var windows: [CapturableWindowInfo]?
    public var presets: [PresetSummaryDTO]?
    public var projects: [ProjectSummaryDTO]?
    public var activeShots: [ShotSummaryDTO]?
    public var activeComposites: [CompositeSummaryDTO]?
    public var resize: ResizeResultDTO?
    public var inspectUI: UIInspectResult?
    public var shot: ShotSummaryDTO?
    public var composite: CompositeSummaryDTO?
    public var exported: [ExportedArtifactDTO]?
    public var message: String?

    public init() {}
}

public struct AutomationResponse: Codable, Equatable, Sendable {
    public let ok: Bool
    public let error: String?
    public let data: AutomationPayload?

    public init(ok: Bool, error: String? = nil, data: AutomationPayload? = nil) {
        self.ok = ok
        self.error = error
        self.data = data
    }

    public static func success(_ data: AutomationPayload) -> AutomationResponse {
        AutomationResponse(ok: true, error: nil, data: data)
    }

    public static func failure(_ message: String) -> AutomationResponse {
        AutomationResponse(ok: false, error: message, data: nil)
    }
}

public enum AutomationConfig {
    public static let version = "1.0.0"

    public static func defaultSocketPath() -> String {
        if let env = ProcessInfo.processInfo.environment["TUTORSHOT_SOCKET"], !env.isEmpty {
            return env
        }
        return "/tmp/tutorshot-\(getuid()).sock"
    }

    public static func makeEncoder(pretty: Bool = false) -> JSONEncoder {
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        if pretty {
            enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        } else {
            enc.outputFormatting = [.sortedKeys]
        }
        return enc
    }

    public static func makeDecoder() -> JSONDecoder {
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        return dec
    }

    /// Parses ratio strings like "4:3", "16:9", "16:10", "1:1" into WindowSizeSpec.
    public static func parseRatioSpec(_ ratio: String) -> WindowSizeSpec? {
        let parts = ratio.split(whereSeparator: { $0 == ":" || $0 == "/" || $0 == "x" || $0 == "X" })
        guard parts.count == 2,
              let w = Double(parts[0].trimmingCharacters(in: .whitespaces)),
              let h = Double(parts[1].trimmingCharacters(in: .whitespaces)),
              w > 0, h > 0 else {
            return nil
        }
        return .aspectRatio(widthRatio: w, heightRatio: h)
    }
}
