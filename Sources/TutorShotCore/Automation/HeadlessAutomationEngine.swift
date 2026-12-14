import AppKit
import CoreGraphics
import Foundation

@MainActor
public protocol WindowAutomationDriver: AnyObject {
    func permissionStatus() -> PermissionStatus
    func listWindows() async -> [CapturableWindowInfo]
    func resizeWindow(_ window: CapturableWindowInfo, spec: WindowSizeSpec) async throws -> WindowResizeResult
    func restoreWindow(_ window: CapturableWindowInfo, to originalFrame: CGRect) async throws -> WindowResizeResult
    func inspectUI(window: CapturableWindowInfo, query: String?, maxElements: Int) async throws -> UIInspectResult
    func captureWindow(windowID: CGWindowID, includeAppPopups: Bool) async throws -> CaptureOutput
}

@MainActor
public final class LiveWindowAutomationDriver: WindowAutomationDriver {
    private let windowManager: WindowManager
    private let captureService: CaptureService

    public init(
        windowManager: WindowManager = WindowManager(),
        captureService: CaptureService = CaptureService()
    ) {
        self.windowManager = windowManager
        self.captureService = captureService
    }

    public func permissionStatus() -> PermissionStatus {
        PermissionManager.currentStatus()
    }

    public func listWindows() async -> [CapturableWindowInfo] {
        await windowManager.listWindows(excludingOwnPID: true)
    }

    public func resizeWindow(_ window: CapturableWindowInfo, spec: WindowSizeSpec) async throws -> WindowResizeResult {
        try await windowManager.resizeWindow(window, spec: spec, reserveRightWidth: 0)
    }

    public func restoreWindow(_ window: CapturableWindowInfo, to originalFrame: CGRect) async throws -> WindowResizeResult {
        try await windowManager.restoreWindow(window, to: originalFrame)
    }

    public func inspectUI(window: CapturableWindowInfo, query: String?, maxElements: Int) async throws -> UIInspectResult {
        try await UIInspector.inspectWindowAsync(window, query: query, maxElements: maxElements)
    }

    public func captureWindow(windowID: CGWindowID, includeAppPopups: Bool) async throws -> CaptureOutput {
        try await captureService.captureWindow(windowID: windowID, includeAppPopups: includeAppPopups)
    }
}

/// Standalone, headless automation engine running directly in-process over `TutorShotCore`.
/// Reads and writes the same `~/Library/Application Support/TutorShot/` workspace as `TutorShot.app`
/// and persists lightweight cross-invocation CLI state in `cli-state.json`.
@MainActor
public final class HeadlessAutomationEngine {
    public let store: WorkspaceStore
    public let renderEngine: RenderEngine
    public let compositeRenderEngine: CompositeRenderEngine
    private let driver: any WindowAutomationDriver

    public private(set) var presets: [StylePreset] = []
    public private(set) var projects: [TutorialProject] = []
    public private(set) var cliState: CLISessionState = CLISessionState()

    public init(
        store: WorkspaceStore = WorkspaceStore(),
        driver: (any WindowAutomationDriver)? = nil,
        initializeAppConnection: Bool = true
    ) {
        if initializeAppConnection {
            Self.ensureHeadlessAppConnection()
        }
        self.store = store
        let engine = RenderEngine()
        self.renderEngine = engine
        self.compositeRenderEngine = CompositeRenderEngine(singleRenderEngine: engine)
        self.driver = driver ?? LiveWindowAutomationDriver()
        reloadFromDisk()
    }

    /// Initializes NSApplication with `.prohibited` activation policy so WindowServer APIs
    /// (`NSScreen`, `NSEvent.mouseLocation`, `SCShareableContent`, `AXUIElement`) work cleanly
    /// from a headless CLI without showing a Dock icon or stealing focus.
    public static func ensureHeadlessAppConnection() {
        let app = NSApplication.shared
        if !app.isRunning {
            app.setActivationPolicy(.prohibited)
        }
    }

    public func reloadFromDisk() {
        let loadedPresets = (try? store.loadPresets()) ?? StylePreset.builtInPresets
        self.presets = loadedPresets.isEmpty ? StylePreset.builtInPresets : loadedPresets

        var state = store.loadCLIState()
        let fallbackPresetID = self.presets[0].id
        if let savedPresetID = state.activePresetID,
           !self.presets.contains(where: { $0.id == savedPresetID }) {
            state.activePresetID = nil
        }

        let initialPresetID = state.activePresetID ?? fallbackPresetID
        let loadedProjects = (try? store.loadProjects(defaultPresetID: initialPresetID))
            ?? [TutorialProject(name: "默认教程图集", defaultPresetID: initialPresetID)]
        self.projects = loadedProjects

        if let savedProjID = state.activeProjectID,
           !self.projects.contains(where: { $0.id == savedProjID }) {
            state.activeProjectID = nil
        }
        if state.activeProjectID == nil {
            state.activeProjectID = self.projects[0].id
        }

        if state.activePresetID == nil {
            if let proj = self.projects.first(where: { $0.id == state.activeProjectID }),
               self.presets.contains(where: { $0.id == proj.defaultPresetID }) {
                state.activePresetID = proj.defaultPresetID
            } else {
                state.activePresetID = fallbackPresetID
            }
        }

        if let proj = self.projects.first(where: { $0.id == state.activeProjectID }) {
            if let savedShotID = state.selectedShotID,
               !proj.shots.contains(where: { $0.id == savedShotID }) {
                state.selectedShotID = proj.shots.last?.id
            } else if state.selectedShotID == nil {
                state.selectedShotID = proj.shots.last?.id
            }
        }

        self.cliState = state
    }

    // MARK: - Active Accessors

    public var activePresetID: UUID {
        cliState.activePresetID ?? presets.first?.id ?? StylePreset.builtInPresets[0].id
    }

    public var activePreset: StylePreset {
        presets.first(where: { $0.id == activePresetID }) ?? presets.first ?? StylePreset.builtInPresets[0]
    }

    public var activeProjectIndex: Int? {
        guard let pid = cliState.activeProjectID else { return projects.isEmpty ? nil : 0 }
        return projects.firstIndex(where: { $0.id == pid }) ?? (projects.isEmpty ? nil : 0)
    }

    public var activeProject: TutorialProject? {
        guard let idx = activeProjectIndex else { return nil }
        return projects[idx]
    }

    private func persistCLIState() {
        try? store.saveCLIState(cliState)
    }

    private func persistActiveProject() throws {
        guard let project = activeProject else { return }
        try store.saveProject(project)
    }

    // MARK: - Command Dispatcher

    public func execute(_ req: AutomationRequest) async -> AutomationResponse {
        do {
            switch req.command {
            case .ping:
                return handlePing()
            case .windows:
                return await handleWindows()
            case .presets:
                return handlePresets()
            case .projects:
                return handleProjects()
            case .selectProject:
                return try handleSelectProject(req)
            case .selectPreset:
                return try handleSelectPreset(req)
            case .resize:
                return try await handleResize(req)
            case .inspectUI:
                return try await handleInspectUI(req)
            case .capture:
                return try await handleCapture(req)
            case .annotate:
                return try handleAnnotate(req)
            case .stitch:
                return try handleStitch(req)
            case .export:
                return try handleExport(req)
            }
        } catch {
            return .failure(error.localizedDescription)
        }
    }

    // MARK: - Handlers

    private func handlePing() -> AutomationResponse {
        let perms = driver.permissionStatus()
        let hint: String?
        if perms.allGranted {
            hint = nil
        } else {
            var missing: [String] = []
            if !perms.accessibilityGranted { missing.append("辅助功能") }
            if !perms.screenRecordingGranted { missing.append("录屏与系统录音") }
            hint = "当前无头直连模式缺少「\(missing.joined(separator: "、"))」权限。该权限归属当前宿主应用（如 Orca / Terminal / iTerm2），请在「系统设置 → 隐私与安全性」中为当前宿主终端或 Orca 授权，无需反复给 TutorShot.app 授权。"
        }

        var payload = AutomationPayload()
        payload.ping = PingResultDTO(
            version: "1.2.0",
            mode: "standalone",
            socketPath: nil,
            activeProjectID: activeProject?.id ?? UUID(),
            activeProjectName: activeProject?.name ?? "",
            activePresetID: activePreset.id,
            activePresetName: activePreset.name,
            accessibilityGranted: perms.accessibilityGranted,
            screenRecordingGranted: perms.screenRecordingGranted,
            permissionHint: hint
        )
        return .success(payload)
    }

    private func handleWindows() async -> AutomationResponse {
        let windows = await driver.listWindows()
        var payload = AutomationPayload()
        payload.windows = windows
        return .success(payload)
    }

    private func handlePresets() -> AutomationResponse {
        var payload = AutomationPayload()
        payload.presets = presets.map(PresetSummaryDTO.init)
        return .success(payload)
    }

    private func handleProjects() -> AutomationResponse {
        let activeID = activeProject?.id
        var payload = AutomationPayload()
        payload.projects = projects.map {
            ProjectSummaryDTO(project: $0, isActive: $0.id == activeID)
        }
        if let active = activeProject {
            payload.activeShots = active.shots.map { shot in
                let rawPath = store.rawImageURL(projectID: active.id, shotID: shot.id).path
                return ShotSummaryDTO(shot: shot, rawImagePath: rawPath)
            }
            payload.activeComposites = active.composites.map(CompositeSummaryDTO.init)
        }
        return .success(payload)
    }

    private func handleSelectProject(_ req: AutomationRequest) throws -> AutomationResponse {
        guard let name = req.projectName?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty else {
            return .failure("请提供 --name 教程项目名称。")
        }
        if let existing = projects.first(where: { $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame }) {
            cliState.activeProjectID = existing.id
            cliState.selectedShotID = existing.shots.last?.id
            if presets.contains(where: { $0.id == existing.defaultPresetID }) {
                cliState.activePresetID = existing.defaultPresetID
            }
            persistCLIState()
        } else if req.createIfMissing ?? true {
            let newProject = TutorialProject(name: name, defaultPresetID: activePreset.id)
            projects.insert(newProject, at: 0)
            cliState.activeProjectID = newProject.id
            cliState.selectedShotID = nil
            try store.saveProject(newProject)
            persistCLIState()
        } else {
            return .failure("找不到名为「\(name)」的教程项目。")
        }
        return handleProjects()
    }

    private func handleSelectPreset(_ req: AutomationRequest) throws -> AutomationResponse {
        guard let key = req.presetNameOrID?.trimmingCharacters(in: .whitespacesAndNewlines), !key.isEmpty else {
            return .failure("请提供预设名称、别名（如 公众号 / wechat）或 UUID。")
        }
        guard let matched = StylePreset.match(query: key, in: presets) else {
            return .failure("未找到匹配的风格预设：\(key)")
        }
        cliState.activePresetID = matched.id
        if let idx = activeProjectIndex {
            projects[idx].defaultPresetID = matched.id
            projects[idx].updatedAt = Date()
            try persistActiveProject()
        }
        persistCLIState()

        var payload = AutomationPayload()
        payload.presets = [PresetSummaryDTO(from: matched)]
        payload.message = "已切换预设为「\(matched.name)」"
        return .success(payload)
    }

    private func handleResize(_ req: AutomationRequest) async throws -> AutomationResponse {
        let target = try await resolveWindow(app: req.app, windowID: req.windowID)
        cliState.selectedWindowID = target.id
        let key = String(target.id)

        let result: WindowResizeResult
        if req.restore == true {
            let resolvedKey: String
            let saved: SavedWindowFrame
            if let direct = cliState.savedWindowFrames[key] {
                resolvedKey = key
                saved = direct
            } else {
                // Fallback if a single saved frame matches the same app name
                let appMatches = cliState.savedWindowFrames.filter {
                    $0.value.appName?.localizedCaseInsensitiveCompare(target.appName) == .orderedSame
                }
                if appMatches.count == 1, let only = appMatches.first {
                    resolvedKey = only.key
                    saved = only.value
                } else {
                    throw WindowManagerError.noSavedOriginalFrame
                }
            }
            result = try await driver.restoreWindow(target, to: saved.cgRect)
            cliState.savedWindowFrames.removeValue(forKey: resolvedKey)
            persistCLIState()
        } else {
            let spec: WindowSizeSpec
            if let ratioStr = req.ratio {
                guard let parsed = AutomationConfig.parseRatioSpec(ratioStr) else {
                    return .failure("无效的宽高比格式：\(ratioStr)（示例：4:3 或 16:9）")
                }
                spec = parsed
            } else if let w = req.width, let h = req.height, w >= 200, h >= 150 {
                spec = .fixedSize(width: w, height: h)
            } else {
                spec = activePreset.windowSize
            }
            result = try await driver.resizeWindow(target, spec: spec)
            if cliState.savedWindowFrames[key] == nil {
                let originalRect = result.previousFrame ?? target.frame
                cliState.savedWindowFrames[key] = SavedWindowFrame(rect: originalRect, appName: target.appName)
            }
            persistCLIState()
        }

        var payload = AutomationPayload()
        payload.resize = ResizeResultDTO(
            appName: target.appName,
            windowID: target.id,
            requestedFrame: result.requestedFrame,
            actualFrame: result.actualFrame,
            didHitAppConstraint: result.didHitAppConstraint,
            message: result.message
        )
        return .success(payload)
    }

    private func handleInspectUI(_ req: AutomationRequest) async throws -> AutomationResponse {
        let target = try await resolveWindow(app: req.app, windowID: req.windowID)
        cliState.selectedWindowID = target.id
        persistCLIState()
        let inspected = try await driver.inspectUI(
            window: target,
            query: req.query,
            maxElements: req.maxElements ?? 200
        )
        var payload = AutomationPayload()
        payload.inspectUI = inspected
        return .success(payload)
    }

    private func handleCapture(_ req: AutomationRequest) async throws -> AutomationResponse {
        guard let projIdx = activeProjectIndex else {
            return .failure("当前没有激活的教程项目。")
        }
        let target = try await resolveWindow(app: req.app, windowID: req.windowID)
        cliState.selectedWindowID = target.id

        if let delayMs = req.delayMs, delayMs > 0 {
            try? await Task.sleep(for: .milliseconds(min(delayMs, 15_000)))
        }

        let includePopups = req.includePopups ?? activePreset.includeAppPopups
        let output = try await driver.captureWindow(windowID: target.id, includeAppPopups: includePopups)

        let shotNumber = projects[projIdx].shots.count + 1
        let inheritedCrop = req.cropRect?.clampedToUnit ?? projects[projIdx].lockedCropRect
        let trimmedTitle = req.title?.trimmingCharacters(in: .whitespacesAndNewlines)
        let title = (trimmedTitle?.isEmpty == false) ? trimmedTitle! : String(format: "步骤 %02d", shotNumber)

        let shot = Shot(
            title: title,
            sourceAppName: output.appName,
            sourceWindowTitle: output.windowTitle,
            rawPixelWidth: output.image.width,
            rawPixelHeight: output.image.height,
            backingScale: output.backingScale,
            capturedCursor: output.capturedCursor,
            cropRect: inheritedCrop,
            presetID: activePreset.id
        )

        let rawURL = try store.saveRawImage(output.image, projectID: projects[projIdx].id, shotID: shot.id)
        projects[projIdx].shots.append(shot)
        projects[projIdx].updatedAt = Date()
        try persistActiveProject()

        cliState.selectedShotID = shot.id
        persistCLIState()

        var payload = AutomationPayload()
        payload.shot = ShotSummaryDTO(shot: shot, rawImagePath: rawURL.path)
        return .success(payload)
    }

    private func handleAnnotate(_ req: AutomationRequest) throws -> AutomationResponse {
        guard let projIdx = activeProjectIndex else {
            return .failure("当前没有激活的教程项目。")
        }

        let shotIdx: Int
        if let explicit = req.shotID {
            guard let found = projects[projIdx].shots.firstIndex(where: { $0.id == explicit }) else {
                return .failure("在当前项目中找不到指定截图：\(explicit.uuidString)")
            }
            shotIdx = found
        } else if let current = cliState.selectedShotID,
                  let found = projects[projIdx].shots.firstIndex(where: { $0.id == current }) {
            shotIdx = found
        } else if !projects[projIdx].shots.isEmpty {
            shotIdx = projects[projIdx].shots.count - 1
        } else {
            return .failure("当前项目里还没有截图。")
        }

        var shot = projects[projIdx].shots[shotIdx]
        let shotPreset = presets.first(where: { $0.id == shot.presetID }) ?? activePreset
        let logicalW = Double(shot.rawPixelWidth) / max(1.0, shot.backingScale)
        let logicalH = Double(shot.rawPixelHeight) / max(1.0, shot.backingScale)

        if let title = req.title?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty {
            shot.title = title
        }
        if req.clearCrop == true {
            shot.cropRect = nil
        } else if let crop = req.cropRect {
            shot.cropRect = crop.clampedToUnit
        }

        if req.borderWidthPx != nil || req.borderColor != nil || req.paddingPx != nil {
            var override = shot.styleOverride ?? ShotStyleOverride()
            var frame = override.frameStyle ?? shot.effectiveFrameStyle(using: shotPreset)
            if let bw = req.borderWidthPx { frame.borderWidthPx = max(0, min(64, bw)) }
            if let bc = req.borderColor { frame.borderColor = ColorRGBA(hex: bc) }
            if let pad = req.paddingPx { frame.paddingPx = max(0, min(128, pad)) }
            override.frameStyle = frame
            shot.styleOverride = override
        }

        if req.cursorVisible != nil || req.cursorShape != nil {
            var override = shot.styleOverride ?? ShotStyleOverride()
            var cursor = override.cursorStyle ?? shot.effectiveCursorStyle(using: shotPreset)
            if let vis = req.cursorVisible { cursor.isVisible = vis }
            if let shape = req.cursorShape { cursor.shape = shape }
            override.cursorStyle = cursor
            shot.styleOverride = override
        }
        if let pos = req.cursorPosition {
            if var c = shot.capturedCursor {
                c.currentPosition = pos.clampedToUnit
                shot.capturedCursor = c
            } else {
                shot.capturedCursor = CapturedCursor(originalPosition: pos.clampedToUnit)
            }
        }

        if req.replaceAnnotations == true {
            shot.annotations.removeAll()
        }

        if let ops = req.annotations {
            let defaults = shotPreset.annotationDefaults
            var nextBadge = shot.nextStepNumber
            for op in ops {
                let color = op.color.map { ColorRGBA(hex: $0) } ?? defaults.strokeColor
                let lw = op.lineWidth ?? defaults.strokeWidth
                switch op.kind {
                case .rectangle:
                    guard var rect = op.rect else { continue }
                    if let pad = op.paddingPt, pad > 0 {
                        rect = UIInspector.expandNormalizedRect(rect, paddingPt: pad, windowLogicalWidth: logicalW, windowLogicalHeight: logicalH)
                    }
                    shot.annotations.append(
                        AnnotationItem(
                            kind: .rectangle,
                            rect: rect.standardized.clampedToUnit,
                            color: color,
                            lineWidth: lw,
                            cornerRadius: op.cornerRadius ?? defaults.rectangleCornerRadius
                        )
                    )
                case .ellipse:
                    guard var rect = op.rect else { continue }
                    if let pad = op.paddingPt, pad > 0 {
                        rect = UIInspector.expandNormalizedRect(rect, paddingPt: pad, windowLogicalWidth: logicalW, windowLogicalHeight: logicalH)
                    }
                    shot.annotations.append(
                        AnnotationItem(
                            kind: .ellipse,
                            rect: rect.standardized.clampedToUnit,
                            color: color,
                            lineWidth: lw,
                            cornerRadius: 0
                        )
                    )
                case .arrow:
                    guard let start = op.start, let end = op.end else { continue }
                    var item = AnnotationItem.arrow(start: start.clampedToUnit, end: end.clampedToUnit, defaults: defaults)
                    item.color = color
                    item.lineWidth = lw
                    shot.annotations.append(item)
                case .stepBadge:
                    guard let pt = op.point ?? op.rect?.center else { continue }
                    let num = op.stepNumber ?? nextBadge
                    nextBadge = max(nextBadge + 1, num + 1)
                    var item = AnnotationItem.stepBadge(at: pt.clampedToUnit, number: num, defaults: defaults)
                    item.color = op.color.map { ColorRGBA(hex: $0) } ?? defaults.badgeFillColor
                    item.badgeSize = op.badgeSize ?? defaults.badgeSize
                    shot.annotations.append(item)
                case .blur:
                    guard let rect = op.rect else { continue }
                    var item = AnnotationItem.blur(rect: rect.standardized.clampedToUnit, defaults: defaults)
                    item.blurKind = op.blurKind ?? defaults.blurKind
                    item.blurIntensity = op.blurIntensity ?? defaults.blurIntensity
                    shot.annotations.append(item)
                }
            }
        }

        projects[projIdx].shots[shotIdx] = shot
        projects[projIdx].updatedAt = Date()
        try persistActiveProject()

        cliState.selectedShotID = shot.id
        persistCLIState()

        let rawPath = store.rawImageURL(projectID: projects[projIdx].id, shotID: shot.id).path
        var payload = AutomationPayload()
        payload.shot = ShotSummaryDTO(shot: shot, rawImagePath: rawPath)
        return .success(payload)
    }

    private func handleStitch(_ req: AutomationRequest) throws -> AutomationResponse {
        guard let projIdx = activeProjectIndex else {
            return .failure("当前没有激活的教程项目。")
        }

        let shotIDs: [UUID]
        if let explicit = req.shotIDs, !explicit.isEmpty {
            shotIDs = explicit
        } else {
            shotIDs = Array(projects[projIdx].shots.suffix(3)).map(\.id)
        }
        guard shotIDs.count >= 2 else {
            return .failure("步骤拼图至少需要 2 张有效截图。")
        }

        let shotsByID = Dictionary(uniqueKeysWithValues: projects[projIdx].shots.map { ($0.id, $0) })
        let validTiles: [CompositeTile] = shotIDs.compactMap { sid in
            guard let shot = shotsByID[sid] else { return nil }
            return CompositeTile(shotID: sid, caption: shot.title)
        }
        guard validTiles.count >= 2 else {
            return .failure("创建步骤拼图失败（请确认提供的 shotID 均属于当前项目）。")
        }

        let chosenLayout = req.layout ?? CompositeLayoutKind.recommended(for: validTiles.count)
        let comboIndex = projects[projIdx].composites.count + 1
        var style = CompositeStyle(layout: chosenLayout)
        style.outerBorderWidthPx = activePreset.frameStyle.borderWidthPx
        style.outerBorderColor = activePreset.frameStyle.borderColor
        style.exportSpec.format = activePreset.exportSpec.format
        style.exportSpec.jpegQuality = activePreset.exportSpec.jpegQuality
        if let targetWidth = activePreset.exportSpec.scaleMode.targetWidthPx {
            style.exportSpec.scaleMode = .fixedWidth(targetWidth)
        }

        var comp = CompositeShot(
            title: String(format: "步骤拼图 %02d（%d图）", comboIndex, validTiles.count),
            tiles: validTiles,
            style: style
        )

        if let title = req.title?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty {
            comp.title = title
        }
        if let alignment = req.alignmentMode {
            comp.style.alignmentMode = alignment
        }
        if let arrows = req.showFlowArrows {
            comp.style.showFlowArrows = arrows
        }
        if let badge = req.badgeStyle {
            comp.style.badgeStyle = badge
        }
        if let captions = req.captions {
            for (i, cap) in captions.enumerated() where i < comp.tiles.count {
                comp.tiles[i].caption = cap
            }
            comp.style.showCaptions = req.showCaptions ?? true
        } else if let showCap = req.showCaptions {
            comp.style.showCaptions = showCap
        }
        if let obw = req.outerBorderWidthPx {
            comp.style.outerBorderWidthPx = max(0, min(64, obw))
        }
        if let cbw = req.cellBorderWidthPx {
            comp.style.cellBorderWidthPx = max(0, min(16, cbw))
        }
        if let fw = req.fixedWidth, fw >= 320 {
            comp.style.exportSpec.scaleMode = .fixedWidth(fw)
        }

        projects[projIdx].composites.append(comp)
        projects[projIdx].updatedAt = Date()
        try persistActiveProject()

        var payload = AutomationPayload()
        payload.composite = CompositeSummaryDTO(from: comp)
        return .success(payload)
    }

    private func handleExport(_ req: AutomationRequest) throws -> AutomationResponse {
        guard let project = activeProject else {
            return .failure("当前没有激活的教程项目。")
        }
        guard let outDirPath = req.outDir?.trimmingCharacters(in: .whitespacesAndNewlines), !outDirPath.isEmpty else {
            return .failure("请提供 --out 导出目录路径。")
        }

        let dirURL = URL(fileURLWithPath: (outDirPath as NSString).expandingTildeInPath, isDirectory: true)
        try FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)

        let shotsByID = Dictionary(uniqueKeysWithValues: project.shots.map { ($0.id, $0) })
        let presetsByID = Dictionary(uniqueKeysWithValues: presets.map { ($0.id, $0) })
        var rawCache: [UUID: CGImage] = [:]
        func loadRaw(_ shotID: UUID) -> CGImage? {
            if let cached = rawCache[shotID] { return cached }
            guard let img = try? store.loadRawImage(projectID: project.id, shotID: shotID) else { return nil }
            rawCache[shotID] = img
            return img
        }

        var exported: [ExportedArtifactDTO] = []

        func exportShot(at idx: Int, shot: Shot) throws {
            guard let raw = loadRaw(shot.id) else {
                throw WorkspaceStoreError.rawImageNotFound(store.rawImageURL(projectID: project.id, shotID: shot.id))
            }
            let preset = presetsByID[shot.presetID] ?? activePreset
            let spec = shot.effectiveExportSpec(using: preset)
            let fileName = WorkspaceStore.formattedExportFilename(template: spec.filenameTemplate, index: idx, shot: shot, format: spec.format)
            let dest = dirURL.appendingPathComponent(fileName)
            let rendered = try renderEngine.render(rawImage: raw, shot: shot, preset: preset)
            let data = try renderEngine.encode(rendered.image, format: spec.format, jpegQuality: spec.jpegQuality)
            try data.write(to: dest, options: .atomic)
            exported.append(ExportedArtifactDTO(
                kind: "shot",
                id: shot.id,
                title: shot.title,
                fileName: fileName,
                absolutePath: dest.path,
                width: rendered.image.width,
                height: rendered.image.height
            ))
        }

        func exportComposite(at idx: Int, comp: CompositeShot) throws {
            let spec = comp.style.exportSpec
            let fileName = WorkspaceStore.formattedCompositeExportFilename(template: spec.filenameTemplate, index: idx, composite: comp, format: spec.format)
            let dest = dirURL.appendingPathComponent(fileName)
            let rendered = try compositeRenderEngine.renderComposite(
                comp,
                shotsByID: shotsByID,
                presetsByID: presetsByID,
                fallbackPreset: activePreset,
                rawImageProvider: { loadRaw($0) }
            )
            let data = try renderEngine.encode(rendered, format: spec.format, jpegQuality: spec.jpegQuality)
            try data.write(to: dest, options: .atomic)
            exported.append(ExportedArtifactDTO(
                kind: "composite",
                id: comp.id,
                title: comp.title,
                fileName: fileName,
                absolutePath: dest.path,
                width: rendered.width,
                height: rendered.height,
                captions: comp.tiles.map(\.caption)
            ))
        }

        if let singleShotID = req.shotID {
            guard let idx = project.shots.firstIndex(where: { $0.id == singleShotID }) else {
                return .failure("找不到指定截图：\(singleShotID.uuidString)")
            }
            try exportShot(at: idx, shot: project.shots[idx])
        } else if let singleCompID = req.compositeID {
            guard let idx = project.composites.firstIndex(where: { $0.id == singleCompID }) else {
                return .failure("找不到指定步骤拼图：\(singleCompID.uuidString)")
            }
            try exportComposite(at: idx, comp: project.composites[idx])
        } else {
            for (idx, shot) in project.shots.enumerated() where loadRaw(shot.id) != nil {
                try exportShot(at: idx, shot: shot)
            }
            if req.includeComposites ?? true {
                for (idx, comp) in project.composites.enumerated() {
                    try exportComposite(at: idx, comp: comp)
                }
            }
        }

        var payload = AutomationPayload()
        payload.exported = exported
        payload.message = "已导出 \(exported.count) 个文件到 \(dirURL.path)"
        return .success(payload)
    }

    // MARK: - Window Resolution Helper

    private func resolveWindow(app: String?, windowID: CGWindowID?) async throws -> CapturableWindowInfo {
        let windows = await driver.listWindows()

        if let wid = windowID, let match = windows.first(where: { $0.id == wid }) {
            return match
        }
        if let appQuery = app?.trimmingCharacters(in: .whitespacesAndNewlines), !appQuery.isEmpty {
            let matches = windows.filter {
                $0.appName.localizedCaseInsensitiveContains(appQuery)
                    || $0.displayLabel.localizedCaseInsensitiveContains(appQuery)
            }
            if let exactApp = matches.first(where: { $0.appName.localizedCaseInsensitiveCompare(appQuery) == .orderedSame }) {
                return exactApp
            }
            if let first = matches.first {
                return first
            }
            throw CaptureServiceError.windowNotFound
        }
        if let savedWID = cliState.selectedWindowID,
           let match = windows.first(where: { $0.id == savedWID }) {
            return match
        }
        if let orca = windows.first(where: { $0.appName.localizedCaseInsensitiveContains("orca") }) {
            return orca
        }
        if let first = windows.first {
            return first
        }
        throw CaptureServiceError.windowNotFound
    }
}
