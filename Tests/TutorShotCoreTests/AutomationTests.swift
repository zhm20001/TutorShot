import CoreGraphics
import Foundation
import TutorShotCore

@MainActor
private final class MockWindowDriver: WindowAutomationDriver {
    var permissions = PermissionStatus(accessibilityGranted: true, screenRecordingGranted: true)
    var windows: [CapturableWindowInfo]
    var resizedSpecs: [WindowSizeSpec] = []
    var restoredFrames: [CGRect] = []

    init(windows: [CapturableWindowInfo]) {
        self.windows = windows
    }

    func permissionStatus() -> PermissionStatus { permissions }
    func listWindows() async -> [CapturableWindowInfo] { windows }

    func resizeWindow(_ window: CapturableWindowInfo, spec: WindowSizeSpec) async throws -> WindowResizeResult {
        resizedSpecs.append(spec)
        let target: CGRect
        switch spec {
        case let .fixedSize(w, h):
            target = CGRect(x: window.frame.minX, y: window.frame.minY, width: w, height: h)
        case let .aspectRatio(rw, rh):
            target = CGRect(x: window.frame.minX, y: window.frame.minY, width: 1200, height: (1200 * rh / rw).rounded())
        case .keepCurrent:
            target = window.frame
        }
        let previous = window.frame
        if let idx = windows.firstIndex(where: { $0.id == window.id }) {
            let old = windows[idx]
            windows[idx] = CapturableWindowInfo(
                id: old.id, pid: old.pid, appName: old.appName,
                bundleIdentifier: old.bundleIdentifier, title: old.title, frame: target
            )
        }
        return WindowResizeResult(
            requestedFrame: target,
            actualFrame: target,
            previousFrame: previous,
            didHitAppConstraint: false,
            message: "resized"
        )
    }

    func restoreWindow(_ window: CapturableWindowInfo, to originalFrame: CGRect) async throws -> WindowResizeResult {
        restoredFrames.append(originalFrame)
        if let idx = windows.firstIndex(where: { $0.id == window.id }) {
            let old = windows[idx]
            windows[idx] = CapturableWindowInfo(
                id: old.id, pid: old.pid, appName: old.appName,
                bundleIdentifier: old.bundleIdentifier, title: old.title, frame: originalFrame
            )
        }
        return WindowResizeResult(
            requestedFrame: originalFrame,
            actualFrame: originalFrame,
            previousFrame: window.frame,
            didHitAppConstraint: false,
            message: "restored"
        )
    }

    func inspectUI(window: CapturableWindowInfo, query: String?, maxElements: Int) async throws -> UIInspectResult {
        UIInspectResult(
            windowID: window.id,
            appName: window.appName,
            windowTitle: window.title,
            windowFrame: window.frame,
            elements: [],
            truncated: false
        )
    }

    func captureWindow(windowID: CGWindowID, includeAppPopups: Bool) async throws -> CaptureOutput {
        let win = windows.first(where: { $0.id == windowID }) ?? windows[0]
        let ctx = CGContext(
            data: nil,
            width: 2400,
            height: 1800,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        ctx.setFillColor(ColorRGBA.pureWhite.cgColor)
        ctx.fill(CGRect(x: 0, y: 0, width: 2400, height: 1800))
        return CaptureOutput(
            image: ctx.makeImage()!,
            backingScale: 2.0,
            capturedCursor: CapturedCursor(originalPosition: NormalizedPoint(x: 0.5, y: 0.5)),
            windowFrame: win.frame,
            appName: win.appName,
            windowTitle: win.title
        )
    }
}

enum AutomationTests {
    @MainActor
    static func register(into runner: inout TestRunner) async {
        runner.run("UIInspector normalizes element frame accurately and rejects outer wrappers/tiny noise") {
            let winFrame = CGRect(x: 100, y: 50, width: 1000, height: 800)

            // Normal button at (200, 130, 120, 40) -> x=0.1, y=0.1, w=0.12, h=0.05
            let btn = CGRect(x: 200, y: 130, width: 120, height: 40)
            let norm = UIInspector.normalizeElementFrame(btn, withinWindowFrame: winFrame)
            try expect(norm != nil, "button should normalize")
            try expect(abs((norm?.x ?? 0) - 0.1) < 0.0001, "x mismatch")
            try expect(abs((norm?.y ?? 0) - 0.1) < 0.0001, "y mismatch")
            try expect(abs((norm?.width ?? 0) - 0.12) < 0.0001, "w mismatch")
            try expect(abs((norm?.height ?? 0) - 0.05) < 0.0001, "h mismatch")

            // Full-window wrapper should be filtered out
            let wrapper = CGRect(x: 100, y: 50, width: 990, height: 790)
            try expect(UIInspector.normalizeElementFrame(wrapper, withinWindowFrame: winFrame) == nil, "outer wrapper should be filtered")

            // Tiny 4x4 noise should be filtered out
            let tiny = CGRect(x: 150, y: 100, width: 4, height: 4)
            try expect(UIInspector.normalizeElementFrame(tiny, withinWindowFrame: winFrame) == nil, "tiny element should be filtered")
        }

        runner.run("UIInspector expands normalized rect cleanly by logical paddingPt") {
            let base = NormalizedRect(x: 0.2, y: 0.2, width: 0.1, height: 0.05)
            let expanded = UIInspector.expandNormalizedRect(
                base,
                paddingPt: 10,
                windowLogicalWidth: 1000,
                windowLogicalHeight: 500
            )
            // dx = 0.01, dy = 0.02
            try expect(abs(expanded.x - 0.19) < 0.0001, "expanded x mismatch")
            try expect(abs(expanded.y - 0.18) < 0.0001, "expanded y mismatch")
            try expect(abs(expanded.width - 0.12) < 0.0001, "expanded w mismatch")
            try expect(abs(expanded.height - 0.09) < 0.0001, "expanded h mismatch")
        }

        runner.run("UIInspector prioritizes interactive controls and deduplicates inner static text") {
            let longChat = InspectedUIElement(
                role: "AXStaticText",
                valuePreview: "这里是一段很长的聊天记录，里面顺便提到了端口和工作区管理功能",
                frame: CGRect(x: 400, y: 200, width: 500, height: 40),
                normalizedRect: NormalizedRect(x: 0.4, y: 0.2, width: 0.5, height: 0.05)
            )
            let innerSpan = InspectedUIElement(
                role: "AXStaticText",
                valuePreview: "新建 bot",
                frame: CGRect(x: 46, y: 204, width: 52, height: 14),
                normalizedRect: NormalizedRect(x: 0.046, y: 0.204, width: 0.052, height: 0.014)
            )
            let button = InspectedUIElement(
                role: "AXButton",
                title: "新建 bot",
                frame: CGRect(x: 36, y: 196, width: 76, height: 28),
                normalizedRect: NormalizedRect(x: 0.036, y: 0.196, width: 0.076, height: 0.028)
            )
            let clickableRow = InspectedUIElement(
                role: "AXGroup",
                subrole: "AXClickableGroup",
                title: "端口，4 个工作区端口",
                frame: CGRect(x: 900, y: 980, width: 40, height: 20),
                normalizedRect: NormalizedRect(x: 0.90, y: 0.98, width: 0.04, height: 0.02)
            )

            // Browse mode: interactive elements surface before long chat text, and innerSpan is deduplicated
            let browse = UIInspector.selectAndRankElements([longChat, innerSpan, button, clickableRow], query: nil, limit: 10)
            try expect(browse.elements.count == 3, "innerSpan should be deduplicated into button, got \(browse.elements.count)")
            try expect(browse.elements[0].role == "AXButton", "button should rank ahead of static text")
            try expect(browse.elements[1].subrole == "AXClickableGroup", "clickable group should rank ahead of static text")
            try expect(browse.elements[2].role == "AXStaticText", "static text should appear after interactive controls")

            // Query mode: interactive control matching "端口" ranks ahead of verbose chat text mentioning "端口"
            let portQuery = UIInspector.selectAndRankElements([longChat, button, clickableRow], query: "端口", limit: 10)
            try expect(portQuery.elements.count == 2, "expected 2 matches for 端口")
            try expect(portQuery.elements[0].title == "端口，4 个工作区端口", "interactive match must rank first")

            // Multi-word query matches outer button cleanly
            let botQuery = UIInspector.selectAndRankElements([longChat, innerSpan, button], query: "新建 bot", limit: 10)
            try expect(botQuery.elements.count == 1, "inner span should be deduplicated under enclosing button")
            try expect(botQuery.elements[0].role == "AXButton", "should return outer AXButton")
        }

        runner.run("AutomationConfig parses ratio strings cleanly") {
            try expect(AutomationConfig.parseRatioSpec("4:3") == .aspectRatio(widthRatio: 4, heightRatio: 3), "4:3 failed")
            try expect(AutomationConfig.parseRatioSpec("16/9") == .aspectRatio(widthRatio: 16, heightRatio: 9), "16/9 failed")
            try expect(AutomationConfig.parseRatioSpec("invalid") == nil, "invalid should return nil")
        }

        runner.run("AutomationOperations.resolveWindow matches bundleIdentifier aliases like codex -> com.openai.codex") {
            let windows = [
                CapturableWindowInfo(id: 1, pid: 10, appName: "Orca", bundleIdentifier: "com.stablyai.orca", title: "Orca", frame: CGRect(x: 0, y: 0, width: 1000, height: 800)),
                CapturableWindowInfo(id: 2, pid: 20, appName: "ChatGPT", bundleIdentifier: "com.openai.codex", title: "识别文字", frame: CGRect(x: 0, y: 0, width: 1440, height: 1080))
            ]
            let byAlias = try AutomationOperations.resolveWindow(app: "codex", windowID: nil, in: windows)
            try expect(byAlias.id == 2, "expected codex to match com.openai.codex, got \(byAlias.appName)")
            let byFullBundle = try AutomationOperations.resolveWindow(app: "com.openai.codex", windowID: nil, in: windows)
            try expect(byFullBundle.id == 2, "expected full bundle ID match")
            let byAppName = try AutomationOperations.resolveWindow(app: "Orca", windowID: nil, in: windows)
            try expect(byAppName.id == 1, "expected Orca appName match")
        }

        runner.run("StylePreset.match resolves WeChat preset by Chinese name, English aliases, and UUID") {
            let presets = StylePreset.builtInPresets
            let expectedID = StylePreset.wechatTutorialPresetID

            for selector in ["公众号", "微信", "微信公众号", "wechat", "WeChat", "weixin", "mp", "MP", expectedID.uuidString, "微信公众号 4:3 · 1440×1080 · 1px 细框"] {
                let matched = StylePreset.match(query: selector, in: presets)
                try expect(matched?.id == expectedID, "selector '\(selector)' failed to match WeChat preset")
            }

            let wideMatch = StylePreset.match(query: "16:9", in: presets)
            try expect(wideMatch?.name.contains("16:9") == true, "16:9 substring match failed")
            try expect(StylePreset.match(query: "nonexistent-preset-xyz", in: presets) == nil, "unknown selector should return nil")

            let wechatPreset = presets.first(where: { $0.id == expectedID })!
            let dto = PresetSummaryDTO(from: wechatPreset)
            try expect(dto.windowSize == "1440×1080", "unexpected DTO windowSize: \(dto.windowSize)")
            try expect(dto.exportFormat == "png", "unexpected DTO exportFormat: \(dto.exportFormat)")
            try expect(dto.exportScaleMode == "maxWidth(1440)", "unexpected DTO exportScaleMode: \(dto.exportScaleMode)")
            try expect(dto.borderWidthPx == 1, "unexpected DTO borderWidthPx: \(dto.borderWidthPx)")
            try expect(dto.cursorVisible && dto.cursorShape == "targetCircle", "unexpected DTO cursor spec")
            try expect(dto.aliases?.contains("wechat") == true && dto.aliases?.contains("公众号") == true, "DTO missing aliases")
        }

        runner.run("UnixSocketServer and UnixSocketClient exchange AutomationRequest/Response cleanly") {
            let shortID = String(UUID().uuidString.prefix(8))
            let sockPath = "/tmp/ts-test-\(shortID).sock"

            let server = UnixSocketServer(socketPath: sockPath) { req in
                var payload = AutomationPayload()
                payload.message = "echo:\(req.command.rawValue):\(req.app ?? "none")"
                return .success(payload)
            }
            try server.start()
            defer { server.stop() }

            var req = AutomationRequest(command: .ping)
            req.app = "Orca"
            let resp = try UnixSocketClient.send(req, socketPath: sockPath, timeoutSeconds: 5)
            try expect(resp.ok, "response should be ok")
            try expect(resp.data?.message == "echo:ping:Orca", "got \(resp.data?.message ?? "nil")")
        }

        runner.run("WorkspaceStore persists cli-state.json including savedWindowFrames") {
            let tempDir = FileManager.default.temporaryDirectory
                .appendingPathComponent("TutorShotCLIState-\(UUID().uuidString)", isDirectory: true)
            defer { try? FileManager.default.removeItem(at: tempDir) }

            let store = WorkspaceStore(baseDirectory: tempDir)
            let projID = UUID()
            let shotID = UUID()
            let origRect = CGRect(x: 120, y: 80, width: 1680, height: 960)
            let state = CLISessionState(
                activeProjectID: projID,
                activePresetID: StylePreset.wechatTutorialPresetID,
                selectedShotID: shotID,
                selectedWindowID: 4242,
                savedWindowFrames: ["4242": SavedWindowFrame(rect: origRect, appName: "Orca")]
            )
            try store.saveCLIState(state)

            let loaded = store.loadCLIState()
            try expect(loaded.activeProjectID == projID, "activeProjectID mismatch")
            try expect(loaded.activePresetID == StylePreset.wechatTutorialPresetID, "activePresetID mismatch")
            try expect(loaded.selectedShotID == shotID, "selectedShotID mismatch")
            try expect(loaded.selectedWindowID == 4242, "selectedWindowID mismatch")
            try expect(loaded.savedWindowFrames["4242"]?.cgRect == origRect, "savedWindowFrames rect mismatch")
        }

        await runner.runAsync("HeadlessAutomationEngine runs full standalone pipeline and restores window frame across invocations") {
            let tempDir = FileManager.default.temporaryDirectory
                .appendingPathComponent("TutorShotHeadless-\(UUID().uuidString)", isDirectory: true)
            let outDir = tempDir.appendingPathComponent("exported", isDirectory: true)
            defer { try? FileManager.default.removeItem(at: tempDir) }

            let store = WorkspaceStore(baseDirectory: tempDir)
            let originalFrame = CGRect(x: 100, y: 60, width: 1600, height: 920)
            let driver = MockWindowDriver(windows: [
                CapturableWindowInfo(id: 9001, pid: 1234, appName: "Orca", title: "Workspace", frame: originalFrame)
            ])
            driver.permissions = PermissionStatus(accessibilityGranted: false, screenRecordingGranted: true)

            // Invocation 1: ping + select-project + select-preset + resize
            let engine1 = HeadlessAutomationEngine(store: store, driver: driver, initializeAppConnection: false)
            let pingResp = await engine1.execute(AutomationRequest(command: .ping))
            try expect(pingResp.ok, "ping should succeed")
            try expect(pingResp.data?.ping?.mode == "standalone", "expected standalone mode")
            try expect(pingResp.data?.ping?.socketPath == nil, "standalone should have nil socketPath")
            try expect(pingResp.data?.ping?.permissionHint?.contains("宿主") == true, "missing host permission hint")

            var selProj = AutomationRequest(command: .selectProject)
            selProj.projectName = "公众号教程测试"
            let projResp = await engine1.execute(selProj)
            try expect(projResp.ok, "select-project failed: \(projResp.error ?? "")")

            var selPreset = AutomationRequest(command: .selectPreset)
            selPreset.presetNameOrID = "公众号"
            let presetResp = await engine1.execute(selPreset)
            try expect(presetResp.ok, "select-preset failed: \(presetResp.error ?? "")")
            try expect(presetResp.data?.presets?.first?.id == StylePreset.wechatTutorialPresetID, "wrong preset selected")

            var resizeReq = AutomationRequest(command: .resize)
            resizeReq.app = "Orca"
            let resizeResp = await engine1.execute(resizeReq)
            try expect(resizeResp.ok, "resize failed: \(resizeResp.error ?? "")")
            try expect(driver.resizedSpecs.last == .fixedSize(width: 1440, height: 1080), "resize should use active WeChat preset 1440x1080")

            // Invocation 2 (brand new engine instance reading cli-state.json): capture x2 -> annotate -> stitch -> export -> resize --restore
            let engine2 = HeadlessAutomationEngine(store: store, driver: driver, initializeAppConnection: false)
            try expect(engine2.activePreset.id == StylePreset.wechatTutorialPresetID, "preset not restored from cli-state.json")
            try expect(engine2.activeProject?.name == "公众号教程测试", "project not restored from cli-state.json")

            var cap1 = AutomationRequest(command: .capture)
            cap1.app = "Orca"
            cap1.title = "步骤一"
            let cap1Resp = await engine2.execute(cap1)
            try expect(cap1Resp.ok, "capture 1 failed: \(cap1Resp.error ?? "")")
            let shot1ID = cap1Resp.data!.shot!.id

            var cap2 = AutomationRequest(command: .capture)
            cap2.app = "Orca"
            cap2.title = "步骤二"
            let cap2Resp = await engine2.execute(cap2)
            try expect(cap2Resp.ok, "capture 2 failed: \(cap2Resp.error ?? "")")
            let shot2ID = cap2Resp.data!.shot!.id

            var annReq = AutomationRequest(command: .annotate)
            annReq.shotID = shot1ID
            annReq.annotations = [
                AnnotationOperationSpec(kind: .rectangle, rect: NormalizedRect(x: 0.1, y: 0.1, width: 0.2, height: 0.1), paddingPt: 6),
                AnnotationOperationSpec(kind: .blur, rect: NormalizedRect(x: 0.7, y: 0.8, width: 0.2, height: 0.05))
            ]
            let annResp = await engine2.execute(annReq)
            try expect(annResp.ok && annResp.data?.shot?.annotationCount == 2, "annotate failed")

            var stitchReq = AutomationRequest(command: .stitch)
            stitchReq.shotIDs = [shot1ID, shot2ID]
            stitchReq.layout = .horizontal2
            stitchReq.captions = ["打开设置", "点击确认"]
            let stitchResp = await engine2.execute(stitchReq)
            try expect(stitchResp.ok, "stitch failed: \(stitchResp.error ?? "")")
            try expect(stitchResp.data?.composite?.exportScaleMode == "fixedWidth(1440)", "stitch should inherit 1440px width, got \(stitchResp.data?.composite?.exportScaleMode ?? "nil")")

            var expReq = AutomationRequest(command: .export)
            expReq.outDir = outDir.path
            let expResp = await engine2.execute(expReq)
            try expect(expResp.ok, "export failed: \(expResp.error ?? "")")
            let exported = expResp.data?.exported ?? []
            try expect(exported.count == 3, "expected 2 shots + 1 composite, got \(exported.count)")
            for artifact in exported {
                try expect(FileManager.default.fileExists(atPath: artifact.absolutePath), "missing exported file \(artifact.absolutePath)")
                // 1440 content + 1px border each side = 1442px
                try expect(artifact.width == 1442, "expected 1442px wide export, got \(artifact.width) for \(artifact.fileName)")
            }

            // Invocation 3: restore window frame across invocations
            let engine3 = HeadlessAutomationEngine(store: store, driver: driver, initializeAppConnection: false)
            var restoreReq = AutomationRequest(command: .resize)
            restoreReq.app = "Orca"
            restoreReq.restore = true
            let restoreResp = await engine3.execute(restoreReq)
            try expect(restoreResp.ok, "restore failed: \(restoreResp.error ?? "")")
            try expect(driver.restoredFrames.last == originalFrame, "restored frame mismatch: \(String(describing: driver.restoredFrames.last))")
            try expect(store.loadCLIState().savedWindowFrames["9001"] == nil, "savedWindowFrame should be cleared after restore")
        }

        await runner.runAsync("WebEditorAPIHandler and LocalHTTPServer serve HTML, persist shot edits, and render via RenderEngine") {
            let tempDir = FileManager.default.temporaryDirectory
                .appendingPathComponent("TutorShotWebEditor-\(UUID().uuidString)", isDirectory: true)
            let outDir = tempDir.appendingPathComponent("web-export", isDirectory: true)
            defer { try? FileManager.default.removeItem(at: tempDir) }

            let store = WorkspaceStore(baseDirectory: tempDir)
            let presets = try store.loadPresets()
            let wechatPreset = presets.first(where: { $0.id == StylePreset.wechatTutorialPresetID })!

            var project = TutorialProject(name: "Web编辑测试", defaultPresetID: wechatPreset.id)
            let shot = Shot(
                title: "原始标题",
                sourceAppName: "Orca",
                rawPixelWidth: 2400,
                rawPixelHeight: 1800,
                backingScale: 2.0,
                capturedCursor: CapturedCursor(originalPosition: NormalizedPoint(x: 0.4, y: 0.5)),
                presetID: wechatPreset.id
            )
            // Create 2400x1800 raw PNG
            let ctx = CGContext(
                data: nil, width: 2400, height: 1800,
                bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )!
            ctx.setFillColor(ColorRGBA.pureWhite.cgColor)
            ctx.fill(CGRect(x: 0, y: 0, width: 2400, height: 1800))
            _ = try store.saveRawImage(ctx.makeImage()!, projectID: project.id, shotID: shot.id)
            project.shots.append(shot)
            try store.saveProject(project)

            let handler = WebEditorAPIHandler(store: store, initialProjectID: project.id, initialShotID: shot.id)

            // 1. HTML page & state
            let htmlResp = handler.handle(LocalHTTPRequest(method: "GET", path: "/"))
            try expect(htmlResp.statusCode == 200, "GET / expected 200")
            try expect(String(data: htmlResp.body, encoding: .utf8)?.contains("TutorShot Web Canvas") == true, "HTML missing title")

            let stateResp = handler.handle(LocalHTTPRequest(method: "GET", path: "/api/state"))
            try expect(stateResp.statusCode == 200, "GET /api/state expected 200")
            let decodedState = try AutomationConfig.makeDecoder().decode(WebEditorStateDTO.self, from: stateResp.body)
            try expect(decodedState.project.shots.count == 1, "expected 1 shot in web state")

            // 2. Save edited shot (crop + rectangle annotation + updated title)
            let updatePayload = WebShotUpdateRequest(
                title: "微调后标题",
                presetID: wechatPreset.id,
                cropRect: NormalizedRect(x: 0.0, y: 0.0, width: 0.5, height: 0.5),
                annotations: [
                    AnnotationItem.rectangle(rect: NormalizedRect(x: 0.1, y: 0.1, width: 0.2, height: 0.15))
                ]
            )
            let updateBody = try AutomationConfig.makeEncoder().encode(updatePayload)
            let saveResp = handler.handle(LocalHTTPRequest(
                method: "POST",
                path: "/api/projects/\(project.id.uuidString)/shots/\(shot.id.uuidString)",
                body: updateBody
            ))
            try expect(saveResp.statusCode == 200, "POST shot update expected 200, got \(saveResp.statusCode)")

            // Verify persisted on disk
            let reloadedProjects = try store.loadProjects(defaultPresetID: wechatPreset.id)
            let persistedShot = reloadedProjects.first(where: { $0.id == project.id })?.shots.first(where: { $0.id == shot.id })
            try expect(persistedShot?.title == "微调后标题", "persisted title mismatch")
            try expect(persistedShot?.annotations.count == 1, "persisted annotation count mismatch")
            try expect(persistedShot?.cropRect != nil, "persisted cropRect missing")

            // 3. Render via RenderEngine (cropped 1200x900 <= maxWidth(1440) -> stays 1200x900 + 1px border = 1202x902)
            let renderResp = handler.handle(LocalHTTPRequest(
                method: "GET",
                path: "/api/projects/\(project.id.uuidString)/shots/\(shot.id.uuidString)/render"
            ))
            try expect(renderResp.statusCode == 200, "GET render expected 200")
            try expect(renderResp.contentType == "image/png", "expected image/png")
            try expect(renderResp.headers["X-Rendered-Width"] == "1202", "expected 1202px width, got \(renderResp.headers["X-Rendered-Width"] ?? "nil")")
            try expect(renderResp.headers["X-Rendered-Height"] == "902", "expected 902px height, got \(renderResp.headers["X-Rendered-Height"] ?? "nil")")
            try expect(renderResp.body.prefix(4) == Data([0x89, 0x50, 0x4E, 0x47]), "render body is not valid PNG")

            // 4. Batch export API writes PNG to disk
            let exportBody = try AutomationConfig.makeEncoder().encode(WebBatchExportRequest(outDir: outDir.path, includeComposites: true))
            let exportResp = handler.handle(LocalHTTPRequest(
                method: "POST",
                path: "/api/projects/\(project.id.uuidString)/export",
                body: exportBody
            ))
            try expect(exportResp.statusCode == 200, "POST batch export expected 200")
            try expect(FileManager.default.fileExists(atPath: outDir.appendingPathComponent("step-01.png").path), "batch export PNG not written")

            // 5. Real TCP loopback test on 127.0.0.1 ephemeral port
            let server = LocalHTTPServer(port: 0, handler: handler)
            try server.start()
            defer { server.stop() }
            try expect(server.boundPort > 0, "ephemeral port should be assigned")

            let healthURL = URL(string: "\(server.baseURLString)/api/health")!
            let (healthData, httpResp) = try await URLSession.shared.data(from: healthURL)
            let status = (httpResp as? HTTPURLResponse)?.statusCode ?? 0
            try expect(status == 200, "loopback GET /api/health failed with status \(status)")
            try expect(String(data: healthData, encoding: .utf8)?.contains("web-editor") == true, "unexpected health payload")

            var headReq = URLRequest(url: healthURL)
            headReq.httpMethod = "HEAD"
            let (headData, headResp) = try await URLSession.shared.data(for: headReq)
            try expect((headResp as? HTTPURLResponse)?.statusCode == 200, "HEAD /api/health should return 200")
            try expect(headData.isEmpty, "HEAD response body should be empty")

            // 6. Real TCP loopback local image import (Chinese filename + binary PNG body)
            let importCtx = CGContext(
                data: nil, width: 640, height: 480,
                bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )!
            importCtx.setFillColor(ColorRGBA.tutorialOrange.cgColor)
            importCtx.fill(CGRect(x: 0, y: 0, width: 640, height: 480))
            let importPNG = try RenderEngine().encode(importCtx.makeImage()!, format: .png)

            let encodedFilename = "本地导入-测试图.png".addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed)!
            var importReq = URLRequest(url: URL(string: "\(server.baseURLString)/api/projects/\(project.id.uuidString)/shots/import?filename=\(encodedFilename)")!)
            importReq.httpMethod = "POST"
            importReq.setValue("image/png", forHTTPHeaderField: "Content-Type")
            importReq.httpBody = importPNG

            let (importData, importResp) = try await URLSession.shared.data(for: importReq)
            try expect((importResp as? HTTPURLResponse)?.statusCode == 200, "POST shot import expected 200, got \((importResp as? HTTPURLResponse)?.statusCode ?? 0)")

            struct ImportedShotResp: Decodable { let ok: Bool; let shot: Shot }
            let importedDTO = try AutomationConfig.makeDecoder().decode(ImportedShotResp.self, from: importData)
            try expect(importedDTO.ok, "import response ok should be true")
            try expect(importedDTO.shot.title == "本地导入-测试图", "imported title mismatch: \(importedDTO.shot.title)")
            try expect(importedDTO.shot.sourceAppName == ImageImporter.defaultSourceAppName, "imported sourceAppName mismatch")
            try expect(importedDTO.shot.rawPixelWidth == 640 && importedDTO.shot.rawPixelHeight == 480, "imported dimensions mismatch")
            try expect(importedDTO.shot.capturedCursor == nil, "imported shot should have nil cursor")

            // Verify imported shot can be rendered immediately via RenderEngine API (640x480 + 1px border = 642x482)
            let importedRenderResp = handler.handle(LocalHTTPRequest(
                method: "GET",
                path: "/api/projects/\(project.id.uuidString)/shots/\(importedDTO.shot.id.uuidString)/render"
            ))
            try expect(importedRenderResp.statusCode == 200, "render imported shot expected 200")
            try expect(importedRenderResp.headers["X-Rendered-Width"] == "642", "expected 642px width, got \(importedRenderResp.headers["X-Rendered-Width"] ?? "nil")")
            try expect(importedRenderResp.headers["X-Rendered-Height"] == "482", "expected 482px height, got \(importedRenderResp.headers["X-Rendered-Height"] ?? "nil")")

            // Invalid payload returns 400
            let badImportResp = handler.handle(LocalHTTPRequest(
                method: "POST",
                path: "/api/projects/\(project.id.uuidString)/shots/import",
                query: ["filename": "broken.txt"],
                body: Data("definitely not an image".utf8)
            ))
            try expect(badImportResp.statusCode == 400, "bad image import should return 400, got \(badImportResp.statusCode)")
        }
    }
}
