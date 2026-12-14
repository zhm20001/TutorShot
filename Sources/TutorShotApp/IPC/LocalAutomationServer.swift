import CoreGraphics
import Foundation
import TutorShotCore

@MainActor
public final class LocalAutomationServer {
    private let state: AppState
    private var server: UnixSocketServer?
    public let socketPath: String

    public init(state: AppState, socketPath: String = AutomationConfig.defaultSocketPath()) {
        self.state = state
        self.socketPath = socketPath
    }

    public func start() {
        let srv = UnixSocketServer(socketPath: socketPath) { [weak self] request in
            guard let self else {
                return .failure("TutorShot 实例已关闭。")
            }
            return await self.handle(request)
        }
        do {
            try srv.start()
            self.server = srv
        } catch {
            // Non-fatal: GUI app continues working normally even if socket binding fails
            fputs("[TutorShot IPC] Failed to start local socket server at \(socketPath): \(error)\n", stderr)
        }
    }

    public func stop() {
        server?.stop()
        server = nil
    }

    // MARK: - Command Router

    private func handle(_ req: AutomationRequest) async -> AutomationResponse {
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
                return handleSelectProject(req)
            case .selectPreset:
                return handleSelectPreset(req)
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

    private func handlePing() -> AutomationResponse {
        state.refreshPermissions()
        let perms = state.permissionStatus
        let hint: String? = perms.allGranted ? nil : "IPC 模式下请在「系统设置 → 隐私与安全性」中为 TutorShot.app 授权，或直接使用默认无头 CLI 模式（去掉 --via-app / --socket，权限将归属当前宿主终端/Orca）。"
        var payload = AutomationPayload()
        payload.ping = PingResultDTO(
            version: AutomationConfig.version,
            mode: "ipc",
            socketPath: socketPath,
            activeProjectID: state.activeProjectID,
            activeProjectName: state.activeProject?.name ?? "",
            activePresetID: state.activePresetID,
            activePresetName: state.activePreset.name,
            accessibilityGranted: perms.accessibilityGranted,
            screenRecordingGranted: perms.screenRecordingGranted,
            permissionHint: hint
        )
        return .success(payload)
    }

    private func handleWindows() async -> AutomationResponse {
        await state.refreshWindows()
        var payload = AutomationPayload()
        payload.windows = state.availableWindows
        return .success(payload)
    }

    private func handlePresets() -> AutomationResponse {
        var payload = AutomationPayload()
        payload.presets = state.presets.map(PresetSummaryDTO.init)
        return .success(payload)
    }

    private func handleProjects() -> AutomationResponse {
        var payload = AutomationPayload()
        payload.projects = state.projects.map {
            ProjectSummaryDTO(project: $0, isActive: $0.id == state.activeProjectID)
        }
        if let active = state.activeProject {
            payload.activeShots = active.shots.map { shot in
                let rawPath = state.store.rawImageURL(projectID: active.id, shotID: shot.id).path
                return ShotSummaryDTO(shot: shot, rawImagePath: rawPath)
            }
            payload.activeComposites = active.composites.map(CompositeSummaryDTO.init)
        }
        return .success(payload)
    }

    private func handleSelectProject(_ req: AutomationRequest) -> AutomationResponse {
        guard let name = req.projectName?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty else {
            return .failure("请提供 --name 教程项目名称。")
        }
        if let existing = state.projects.first(where: { $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame }) {
            state.selectProject(existing.id)
        } else if req.createIfMissing ?? true {
            state.createProject(name: name)
        } else {
            return .failure("找不到名为「\(name)」的教程项目。")
        }
        return handleProjects()
    }

    private func handleSelectPreset(_ req: AutomationRequest) -> AutomationResponse {
        guard let key = req.presetNameOrID?.trimmingCharacters(in: .whitespacesAndNewlines), !key.isEmpty else {
            return .failure("请提供预设名称、别名（如 公众号 / wechat）或 UUID。")
        }
        guard let matched = StylePreset.match(query: key, in: state.presets) else {
            return .failure("未找到匹配的风格预设：\(key)")
        }
        state.selectPreset(matched.id)
        var payload = AutomationPayload()
        payload.presets = [PresetSummaryDTO(from: state.activePreset)]
        payload.message = "已切换预设为「\(state.activePreset.name)」"
        return .success(payload)
    }

    private func handleResize(_ req: AutomationRequest) async throws -> AutomationResponse {
        let target = try await resolveWindow(app: req.app, windowID: req.windowID)
        state.selectedWindowID = target.id

        let result: WindowResizeResult
        if req.restore == true {
            result = try await state.windowManager.restoreWindow(target)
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
                spec = state.activePreset.windowSize
            }
            let reserveRight: CGFloat = (state.windowMode == .miniCapture) ? 316 : 0
            result = try await state.windowManager.resizeWindow(target, spec: spec, reserveRightWidth: reserveRight)
        }

        await state.refreshWindows()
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
        state.selectedWindowID = target.id
        let inspected = try await UIInspector.inspectWindowAsync(
            target,
            query: req.query,
            maxElements: req.maxElements ?? 200
        )
        var payload = AutomationPayload()
        payload.inspectUI = inspected
        return .success(payload)
    }

    private func handleCapture(_ req: AutomationRequest) async throws -> AutomationResponse {
        let target = try await resolveWindow(app: req.app, windowID: req.windowID)
        state.selectedWindowID = target.id

        if let delayMs = req.delayMs, delayMs > 0 {
            try? await Task.sleep(for: .milliseconds(min(delayMs, 15_000)))
        }

        let includePopups = req.includePopups ?? state.activePreset.includeAppPopups
        let output = try await state.captureService.captureWindow(
            windowID: target.id,
            includeAppPopups: includePopups
        )
        let shot = try state.ingestCapturedOutput(
            output,
            customTitle: req.title,
            overrideCrop: req.cropRect
        )

        let rawPath = state.store.rawImageURL(projectID: state.activeProjectID, shotID: shot.id).path
        var payload = AutomationPayload()
        payload.shot = ShotSummaryDTO(shot: shot, rawImagePath: rawPath)
        return .success(payload)
    }

    private func handleAnnotate(_ req: AutomationRequest) throws -> AutomationResponse {
        guard let project = state.activeProject else {
            return .failure("当前没有激活的教程项目。")
        }

        let targetShotID: UUID
        if let explicit = req.shotID {
            guard project.shots.contains(where: { $0.id == explicit }) else {
                return .failure("在当前项目中找不到指定截图：\(explicit.uuidString)")
            }
            targetShotID = explicit
        } else if let current = state.selectedShotID {
            targetShotID = current
        } else if let last = project.shots.last?.id {
            targetShotID = last
        } else {
            return .failure("当前项目里还没有截图。")
        }

        state.selectShot(targetShotID)
        guard state.selectedShot != nil else {
            return .failure("无法选中目标截图。")
        }
        let shotPreset = state.selectedShotPreset

        state.mutateSelectedShot(recordUndo: true) { shot in
            AutomationOperations.applyAnnotations(from: req, to: &shot, preset: shotPreset)
        }

        guard let updatedShot = state.selectedShot else {
            return .failure("更新标注失败。")
        }
        let rawPath = state.store.rawImageURL(projectID: project.id, shotID: updatedShot.id).path
        var payload = AutomationPayload()
        payload.shot = ShotSummaryDTO(shot: updatedShot, rawImagePath: rawPath)
        return .success(payload)
    }

    private func handleStitch(_ req: AutomationRequest) throws -> AutomationResponse {
        guard let project = state.activeProject else {
            return .failure("当前没有激活的教程项目。")
        }

        let shotIDs: [UUID]
        if let explicit = req.shotIDs, !explicit.isEmpty {
            shotIDs = explicit
        } else {
            shotIDs = Array(project.shots.suffix(3)).map(\.id)
        }
        guard shotIDs.count >= 2 else {
            return .failure("步骤拼图至少需要 2 张有效截图。")
        }

        state.createComposite(from: shotIDs, layout: req.layout)
        guard state.selectedComposite != nil else {
            return .failure("创建步骤拼图失败（请确认提供的 shotID 均属于当前项目）。")
        }

        state.mutateSelectedComposite { comp in
            AutomationOperations.applyStitchOptions(from: req, to: &comp)
        }

        guard let comp = state.selectedComposite else {
            return .failure("读取创建后的拼图失败。")
        }
        var payload = AutomationPayload()
        payload.composite = CompositeSummaryDTO(from: comp)
        return .success(payload)
    }

    private func handleExport(_ req: AutomationRequest) throws -> AutomationResponse {
        guard let project = state.activeProject else {
            return .failure("当前没有激活的教程项目。")
        }
        guard let outDirPath = req.outDir?.trimmingCharacters(in: .whitespacesAndNewlines), !outDirPath.isEmpty else {
            return .failure("请提供 --out 导出目录路径。")
        }

        let (dirURL, exported) = try AutomationOperations.exportProjectArtifacts(
            project: project,
            presets: state.presets,
            fallbackPreset: state.activePreset,
            outDirPath: outDirPath,
            singleShotID: req.shotID,
            singleCompositeID: req.compositeID,
            includeComposites: req.includeComposites ?? true,
            renderEngine: state.renderEngine,
            compositeRenderEngine: state.compositeRenderEngine,
            rawImageLoader: { [state] sid in
                state.loadRawImageCached(projectID: project.id, shotID: sid)
            }
        )

        var payload = AutomationPayload()
        payload.exported = exported
        payload.message = "已导出 \(exported.count) 个文件到 \(dirURL.path)"
        return .success(payload)
    }

    // MARK: - Window Resolution Helper

    private func resolveWindow(app: String?, windowID: CGWindowID?) async throws -> CapturableWindowInfo {
        await state.refreshWindows()
        return try AutomationOperations.resolveWindow(
            app: app,
            windowID: windowID,
            fallbackWindowID: state.selectedWindowID,
            in: state.availableWindows
        )
    }
}
