import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

public struct SavedWindowFrame: Codable, Equatable, Sendable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double
    public var appName: String?
    public var savedAt: Date

    public init(rect: CGRect, appName: String? = nil, savedAt: Date = Date()) {
        self.x = Double(rect.origin.x)
        self.y = Double(rect.origin.y)
        self.width = Double(rect.size.width)
        self.height = Double(rect.size.height)
        self.appName = appName
        self.savedAt = savedAt
    }

    public var cgRect: CGRect {
        CGRect(x: x, y: y, width: width, height: height)
    }
}

public struct CLISessionState: Codable, Equatable, Sendable {
    public var activeProjectID: UUID?
    public var activePresetID: UUID?
    public var selectedShotID: UUID?
    public var selectedWindowID: CGWindowID?
    /// Maps CGWindowID (decimal string) -> original Quartz CGRect saved prior to resize.
    public var savedWindowFrames: [String: SavedWindowFrame]
    public var updatedAt: Date

    public init(
        activeProjectID: UUID? = nil,
        activePresetID: UUID? = nil,
        selectedShotID: UUID? = nil,
        selectedWindowID: CGWindowID? = nil,
        savedWindowFrames: [String: SavedWindowFrame] = [:],
        updatedAt: Date = Date()
    ) {
        self.activeProjectID = activeProjectID
        self.activePresetID = activePresetID
        self.selectedShotID = selectedShotID
        self.selectedWindowID = selectedWindowID
        self.savedWindowFrames = savedWindowFrames
        self.updatedAt = updatedAt
    }
}

public enum WorkspaceStoreError: Error, LocalizedError {
    case failedToEncodeRawPNG
    case rawImageNotFound(URL)
    case projectNotFound(UUID)

    public var errorDescription: String? {
        switch self {
        case .failedToEncodeRawPNG:
            return "无法将原始截图编码为 PNG 文件。"
        case let .rawImageNotFound(url):
            return "找不到原始截图文件：\(url.lastPathComponent)"
        case let .projectNotFound(id):
            return "找不到教程项目：\(id.uuidString)"
        }
    }
}

public final class WorkspaceStore: Sendable {
    public let baseDirectory: URL

    public init(baseDirectory: URL? = nil) {
        if let baseDirectory {
            self.baseDirectory = baseDirectory
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
            self.baseDirectory = appSupport.appendingPathComponent("TutorShot", isDirectory: true)
        }
    }

    private static func makeEncoder() -> JSONEncoder {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        enc.dateEncodingStrategy = .iso8601
        return enc
    }

    private static func makeDecoder() -> JSONDecoder {
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        return dec
    }

    public var presetsURL: URL {
        baseDirectory.appendingPathComponent("presets.json")
    }

    public var cliStateURL: URL {
        baseDirectory.appendingPathComponent("cli-state.json")
    }

    public var projectsDirectory: URL {
        baseDirectory.appendingPathComponent("projects", isDirectory: true)
    }

    public func projectDirectory(id: UUID) -> URL {
        projectsDirectory.appendingPathComponent(id.uuidString, isDirectory: true)
    }

    public func projectMetadataURL(id: UUID) -> URL {
        projectDirectory(id: id).appendingPathComponent("project.json")
    }

    public func rawImagesDirectory(projectID: UUID) -> URL {
        projectDirectory(id: projectID).appendingPathComponent("raw", isDirectory: true)
    }

    public func rawImageURL(projectID: UUID, shotID: UUID) -> URL {
        rawImagesDirectory(projectID: projectID).appendingPathComponent("\(shotID.uuidString).png")
    }

    public func ensureDirectories() throws {
        try FileManager.default.createDirectory(at: baseDirectory, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: projectsDirectory, withIntermediateDirectories: true)
    }

    // MARK: - Presets

    public func loadPresets() throws -> [StylePreset] {
        try ensureDirectories()
        guard FileManager.default.fileExists(atPath: presetsURL.path) else {
            let defaults = StylePreset.builtInPresets
            try savePresets(defaults)
            return defaults
        }
        let data = try Data(contentsOf: presetsURL)
        var presets = try Self.makeDecoder().decode([StylePreset].self, from: data)
        if presets.isEmpty {
            let defaults = StylePreset.builtInPresets
            try savePresets(defaults)
            return defaults
        }

        // Incrementally append newly added built-in presets by fixed UUID without overwriting user edits.
        let existingIDs = Set(presets.map(\.id))
        let missingBuiltIns = StylePreset.builtInPresets.filter { !existingIDs.contains($0.id) }
        if !missingBuiltIns.isEmpty {
            presets.append(contentsOf: missingBuiltIns)
            try savePresets(presets)
        }
        return presets
    }

    public func savePresets(_ presets: [StylePreset]) throws {
        try ensureDirectories()
        let data = try Self.makeEncoder().encode(presets)
        try data.write(to: presetsURL, options: .atomic)
    }

    // MARK: - CLI Session State

    public func loadCLIState() -> CLISessionState {
        guard FileManager.default.fileExists(atPath: cliStateURL.path),
              let data = try? Data(contentsOf: cliStateURL),
              let decoded = try? Self.makeDecoder().decode(CLISessionState.self, from: data) else {
            return CLISessionState()
        }
        return decoded
    }

    public func saveCLIState(_ state: CLISessionState) throws {
        try ensureDirectories()
        var copy = state
        copy.updatedAt = Date()
        let data = try Self.makeEncoder().encode(copy)
        try data.write(to: cliStateURL, options: .atomic)
    }

    /// Lightweight filesystem modification token covering presets, cli-state, and all project.json files.
    public func workspaceModificationToken() -> String {
        let fm = FileManager.default
        var parts: [String] = []
        func stamp(_ url: URL, label: String) {
            if let attrs = try? fm.attributesOfItem(atPath: url.path) {
                let mtime = (attrs[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
                let size = (attrs[.size] as? NSNumber)?.int64Value ?? 0
                parts.append("\(label):\(Int64(mtime * 1000)):\(size)")
            }
        }
        stamp(presetsURL, label: "presets")
        stamp(cliStateURL, label: "cli")
        if let dirs = try? fm.contentsOfDirectory(
            at: projectsDirectory,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) {
            for dir in dirs.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
                let meta = dir.appendingPathComponent("project.json")
                stamp(meta, label: dir.lastPathComponent)
            }
        }
        return parts.joined(separator: "|")
    }

    // MARK: - Projects

    public func loadProjects(defaultPresetID: UUID) throws -> [TutorialProject] {
        try ensureDirectories()
        let contents = try FileManager.default.contentsOfDirectory(
            at: projectsDirectory,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        )

        var loaded: [TutorialProject] = []
        for dir in contents {
            let metaURL = dir.appendingPathComponent("project.json")
            guard FileManager.default.fileExists(atPath: metaURL.path) else { continue }
            if let data = try? Data(contentsOf: metaURL),
               let project = try? Self.makeDecoder().decode(TutorialProject.self, from: data) {
                loaded.append(project)
            }
        }

        loaded.sort { $0.updatedAt > $1.updatedAt }
        if loaded.isEmpty {
            let initial = TutorialProject(name: "默认教程图集", defaultPresetID: defaultPresetID)
            try saveProject(initial)
            return [initial]
        }
        return loaded
    }

    public func saveProject(_ project: TutorialProject) throws {
        try ensureDirectories()
        let dir = projectDirectory(id: project.id)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: rawImagesDirectory(projectID: project.id), withIntermediateDirectories: true)
        let data = try Self.makeEncoder().encode(project)
        try data.write(to: projectMetadataURL(id: project.id), options: .atomic)
    }

    public func deleteProject(id: UUID) throws {
        let dir = projectDirectory(id: id)
        if FileManager.default.fileExists(atPath: dir.path) {
            try FileManager.default.removeItem(at: dir)
        }
    }

    // MARK: - Raw Shot Images

    public func saveRawImage(_ image: CGImage, projectID: UUID, shotID: UUID) throws -> URL {
        try ensureDirectories()
        let rawDir = rawImagesDirectory(projectID: projectID)
        try FileManager.default.createDirectory(at: rawDir, withIntermediateDirectories: true)
        let destURL = rawImageURL(projectID: projectID, shotID: shotID)
        guard let dest = CGImageDestinationCreateWithURL(
            destURL as CFURL,
            UTType.png.identifier as CFString,
            1,
            nil
        ) else {
            throw WorkspaceStoreError.failedToEncodeRawPNG
        }
        CGImageDestinationAddImage(dest, image, nil)
        guard CGImageDestinationFinalize(dest) else {
            throw WorkspaceStoreError.failedToEncodeRawPNG
        }
        return destURL
    }

    public func loadRawImage(projectID: UUID, shotID: UUID) throws -> CGImage {
        let url = rawImageURL(projectID: projectID, shotID: shotID)
        guard FileManager.default.fileExists(atPath: url.path),
              let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            throw WorkspaceStoreError.rawImageNotFound(url)
        }
        return image
    }

    public func deleteRawImage(projectID: UUID, shotID: UUID) {
        let url = rawImageURL(projectID: projectID, shotID: shotID)
        try? FileManager.default.removeItem(at: url)
    }

    // MARK: - Export Naming

    public static func formattedExportFilename(
        template: String,
        index: Int,
        shot: Shot,
        format: ExportFormat
    ) -> String {
        let oneBased = max(1, index + 1)
        let padded2 = String(format: "%02d", oneBased)
        let padded3 = String(format: "%03d", oneBased)
        let sanitizedTitle = sanitizeFilenameComponent(shot.title)
        let sanitizedApp = sanitizeFilenameComponent(shot.sourceAppName)

        var stem = template.trimmingCharacters(in: .whitespacesAndNewlines)
        if stem.isEmpty { stem = "step-{nn}" }

        stem = stem
            .replacingOccurrences(of: "{nnn}", with: padded3)
            .replacingOccurrences(of: "{nn}", with: padded2)
            .replacingOccurrences(of: "{n}", with: String(oneBased))
            .replacingOccurrences(of: "{title}", with: sanitizedTitle)
            .replacingOccurrences(of: "{app}", with: sanitizedApp)

        stem = sanitizeFilenameComponent(stem)
        if stem.isEmpty { stem = "step-\(padded2)" }
        return "\(stem).\(format.fileExtension)"
    }

    public static func formattedCompositeExportFilename(
        template: String,
        index: Int,
        composite: CompositeShot,
        format: ExportFormat
    ) -> String {
        let oneBased = max(1, index + 1)
        let padded2 = String(format: "%02d", oneBased)
        let padded3 = String(format: "%03d", oneBased)
        let sanitizedTitle = sanitizeFilenameComponent(composite.title)

        var stem = template.trimmingCharacters(in: .whitespacesAndNewlines)
        if stem.isEmpty { stem = "combo-{nn}" }

        stem = stem
            .replacingOccurrences(of: "{nnn}", with: padded3)
            .replacingOccurrences(of: "{nn}", with: padded2)
            .replacingOccurrences(of: "{n}", with: String(oneBased))
            .replacingOccurrences(of: "{title}", with: sanitizedTitle)
            .replacingOccurrences(of: "{app}", with: "combo")

        stem = sanitizeFilenameComponent(stem)
        if stem.isEmpty { stem = "combo-\(padded2)" }
        return "\(stem).\(format.fileExtension)"
    }

    private static func sanitizeFilenameComponent(_ raw: String) -> String {
        let forbidden = CharacterSet(charactersIn: "/:\\?%*|\"<>")
        let parts = raw.components(separatedBy: forbidden)
        return parts.joined(separator: "-").trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

public struct ShotUndoHistory: Sendable {
    private var undoStack: [Shot] = []
    private var redoStack: [Shot] = []
    public let maxDepth: Int

    public init(maxDepth: Int = 50) {
        self.maxDepth = max(5, maxDepth)
    }

    public var canUndo: Bool { !undoStack.isEmpty }
    public var canRedo: Bool { !redoStack.isEmpty }

    public mutating func recordSnapshot(_ beforeChange: Shot) {
        if undoStack.last == beforeChange { return }
        undoStack.append(beforeChange)
        if undoStack.count > maxDepth {
            undoStack.removeFirst(undoStack.count - maxDepth)
        }
        redoStack.removeAll()
    }

    public mutating func undo(current: Shot) -> Shot? {
        guard let previous = undoStack.popLast() else { return nil }
        redoStack.append(current)
        return previous
    }

    public mutating func redo(current: Shot) -> Shot? {
        guard let next = redoStack.popLast() else { return nil }
        undoStack.append(current)
        return next
    }

    public mutating func clear() {
        undoStack.removeAll()
        redoStack.removeAll()
    }
}
