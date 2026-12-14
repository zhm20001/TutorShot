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
            version: "1.2.0",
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
        guard let beforeShot = state.selectedShot else {
            return .failure("无法选中目标截图。")
        }
        let shotPreset = state.selectedShotPreset
        let logicalW = Double(beforeShot.rawPixelWidth) / max(1.0, beforeShot.backingScale)
        let logicalH = Double(beforeShot.rawPixelHeight) / max(1.0, beforeShot.backingScale)

        state.mutateSelectedShot(recordUndo: true) { shot in
            if let title = req.title?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty {
                shot.title = title
            }
            if req.clearCrop == true {
                shot.cropRect = nil
            } else if let crop = req.cropRect {
                shot.cropRect = crop.clampedToUnit
            }

            // Per-shot FrameStyle overrides
            if req.borderWidthPx != nil || req.borderColor != nil || req.paddingPx != nil {
                var override = shot.styleOverride ?? ShotStyleOverride()
                var frame = override.frameStyle ?? shot.effectiveFrameStyle(using: shotPreset)
                if let bw = req.borderWidthPx { frame.borderWidthPx = max(0, min(64, bw)) }
                if let bc = req.borderColor { frame.borderColor = ColorRGBA(hex: bc) }
                if let pad = req.paddingPx { frame.paddingPx = max(0, min(128, pad)) }
                override.frameStyle = frame
                shot.styleOverride = override
            }

            // Per-shot CursorStyle overrides & position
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

        let dirURL = URL(fileURLWithPath: (outDirPath as NSString).expandingTildeInPath, isDirectory: true)
        try FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)

        var exported: [ExportedArtifactDTO] = []

        if let singleShotID = req.shotID {
            guard let idx = project.shots.firstIndex(where: { $0.id == singleShotID }),
                  let raw = state.loadRawImageCached(projectID: project.id, shotID: singleShotID) else {
                return .failure("找不到指定截图：\(singleShotID.uuidString)")
            }
            let shot = project.shots[idx]
            let preset = state.presets.first(where: { $0.id == shot.presetID }) ?? state.activePreset
            let spec = shot.effectiveExportSpec(using: preset)
            let fileName = WorkspaceStore.formattedExportFilename(template: spec.filenameTemplate, index: idx, shot: shot, format: spec.format)
            let dest = dirURL.appendingPathComponent(fileName)
            let rendered = try state.renderEngine.render(rawImage: raw, shot: shot, preset: preset)
            let data = try state.renderEngine.encode(rendered.image, format: spec.format, jpegQuality: spec.jpegQuality)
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
        } else if let singleCompID = req.compositeID {
            guard let idx = project.composites.firstIndex(where: { $0.id == singleCompID }) else {
                return .failure("找不到指定步骤拼图：\(singleCompID.uuidString)")
            }
            let comp = project.composites[idx]
            let spec = comp.style.exportSpec
            let fileName = WorkspaceStore.formattedCompositeExportFilename(template: spec.filenameTemplate, index: idx, composite: comp, format: spec.format)
            let dest = dirURL.appendingPathComponent(fileName)
            let rendered = try state.renderCompositeImage(comp)
            let data = try state.renderEngine.encode(rendered, format: spec.format, jpegQuality: spec.jpegQuality)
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
        } else {
            for (idx, shot) in project.shots.enumerated() {
                guard let raw = state.loadRawImageCached(projectID: project.id, shotID: shot.id) else { continue }
                let preset = state.presets.first(where: { $0.id == shot.presetID }) ?? state.activePreset
                let spec = shot.effectiveExportSpec(using: preset)
                let fileName = WorkspaceStore.formattedExportFilename(template: spec.filenameTemplate, index: idx, shot: shot, format: spec.format)
                let dest = dirURL.appendingPathComponent(fileName)
                let rendered = try state.renderEngine.render(rawImage: raw, shot: shot, preset: preset)
                let data = try state.renderEngine.encode(rendered.image, format: spec.format, jpegQuality: spec.jpegQuality)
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
            if req.includeComposites ?? true {
                for (idx, comp) in project.composites.enumerated() {
                    let spec = comp.style.exportSpec
                    let fileName = WorkspaceStore.formattedCompositeExportFilename(template: spec.filenameTemplate, index: idx, composite: comp, format: spec.format)
                    let dest = dirURL.appendingPathComponent(fileName)
                    let rendered = try state.renderCompositeImage(comp)
                    let data = try state.renderEngine.encode(rendered, format: spec.format, jpegQuality: spec.jpegQuality)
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
            }
        }

        var payload = AutomationPayload()
        payload.exported = exported
        payload.message = "已导出 \(exported.count) 个文件到 \(dirURL.path)"
        return .success(payload)
    }

    // MARK: - Window Resolution Helper

    private func resolveWindow(app: String?, windowID: CGWindowID?) async throws -> CapturableWindowInfo {
        await state.refreshWindows()

        if let wid = windowID, let match = state.availableWindows.first(where: { $0.id == wid }) {
            return match
        }
        if let appQuery = app?.trimmingCharacters(in: .whitespacesAndNewlines), !appQuery.isEmpty {
            let matches = state.availableWindows.filter {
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
        if let current = state.selectedTargetWindow {
            return current
        }
        throw CaptureServiceError.windowNotFound
    }
}
