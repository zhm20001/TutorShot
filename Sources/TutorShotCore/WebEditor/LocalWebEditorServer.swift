import CoreGraphics
import Darwin
import Foundation

// MARK: - Lightweight HTTP Types

public struct LocalHTTPRequest: Sendable {
    public let method: String
    public let path: String
    public let query: [String: String]
    public let headers: [String: String]
    public let body: Data

    public init(
        method: String,
        path: String,
        query: [String: String] = [:],
        headers: [String: String] = [:],
        body: Data = Data()
    ) {
        self.method = method
        self.path = path
        self.query = query
        self.headers = headers
        self.body = body
    }
}

public struct LocalHTTPResponse: Sendable {
    public let statusCode: Int
    public let statusText: String
    public let contentType: String
    public let headers: [String: String]
    public let body: Data

    public init(
        statusCode: Int = 200,
        statusText: String = "OK",
        contentType: String = "application/json; charset=utf-8",
        headers: [String: String] = [:],
        body: Data
    ) {
        self.statusCode = statusCode
        self.statusText = statusText
        self.contentType = contentType
        self.headers = headers
        self.body = body
    }

    public static func json<T: Encodable>(_ value: T, statusCode: Int = 200, statusText: String = "OK") -> LocalHTTPResponse {
        let data = (try? AutomationConfig.makeEncoder(pretty: false).encode(value)) ?? Data("{}".utf8)
        return LocalHTTPResponse(statusCode: statusCode, statusText: statusText, contentType: "application/json; charset=utf-8", body: data)
    }

    public static func error(_ message: String, statusCode: Int = 400, statusText: String = "Bad Request") -> LocalHTTPResponse {
        struct ErrBody: Encodable { let ok: Bool; let error: String }
        return .json(ErrBody(ok: false, error: message), statusCode: statusCode, statusText: statusText)
    }

    public static func html(_ content: String) -> LocalHTTPResponse {
        LocalHTTPResponse(statusCode: 200, statusText: "OK", contentType: "text/html; charset=utf-8", body: Data(content.utf8))
    }

    public static func binary(_ data: Data, contentType: String, extraHeaders: [String: String] = [:]) -> LocalHTTPResponse {
        LocalHTTPResponse(statusCode: 200, statusText: "OK", contentType: contentType, headers: extraHeaders, body: data)
    }

    public func serialized(includeBody: Bool = true) -> Data {
        var head = "HTTP/1.1 \(statusCode) \(statusText)\r\n"
        head += "Content-Type: \(contentType)\r\n"
        head += "Content-Length: \(body.count)\r\n"
        head += "Cache-Control: no-store\r\n"
        head += "Connection: close\r\n"
        for (k, v) in headers {
            head += "\(k): \(v)\r\n"
        }
        head += "\r\n"
        var out = Data(head.utf8)
        if includeBody {
            out.append(body)
        }
        return out
    }
}

// MARK: - Web Editor API DTOs

public struct WebProjectSummaryDTO: Codable, Equatable, Sendable {
    public let id: UUID
    public let name: String
    public let defaultPresetID: UUID
    public let shotCount: Int
    public let compositeCount: Int
    public let updatedAt: Date
}

public struct WebEditorStateDTO: Codable, Equatable, Sendable {
    public let ok: Bool
    public let presets: [StylePreset]
    public let projects: [WebProjectSummaryDTO]
    public let activeProjectID: UUID
    public let activePresetID: UUID
    public let selectedShotID: UUID?
    public let project: TutorialProject
}

public struct WebShotUpdateRequest: Codable, Sendable {
    public var title: String?
    public var presetID: UUID?
    public var cropRect: NormalizedRect?
    public var clearCrop: Bool?
    public var annotations: [AnnotationItem]?
    public var capturedCursor: CapturedCursor?
    public var styleOverride: ShotStyleOverride?
    public var clearStyleOverride: Bool?

    public init(
        title: String? = nil,
        presetID: UUID? = nil,
        cropRect: NormalizedRect? = nil,
        clearCrop: Bool? = nil,
        annotations: [AnnotationItem]? = nil,
        capturedCursor: CapturedCursor? = nil,
        styleOverride: ShotStyleOverride? = nil,
        clearStyleOverride: Bool? = nil
    ) {
        self.title = title
        self.presetID = presetID
        self.cropRect = cropRect
        self.clearCrop = clearCrop
        self.annotations = annotations
        self.capturedCursor = capturedCursor
        self.styleOverride = styleOverride
        self.clearStyleOverride = clearStyleOverride
    }
}

public struct WebSelectProjectRequest: Codable, Sendable {
    public var projectID: UUID?
    public var name: String?

    public init(projectID: UUID? = nil, name: String? = nil) {
        self.projectID = projectID
        self.name = name
    }
}

public struct WebSelectPresetRequest: Codable, Sendable {
    public var presetID: UUID?
    public var query: String?

    public init(presetID: UUID? = nil, query: String? = nil) {
        self.presetID = presetID
        self.query = query
    }
}

public struct WebBatchExportRequest: Codable, Sendable {
    public var outDir: String
    public var includeComposites: Bool?

    public init(outDir: String, includeComposites: Bool? = nil) {
        self.outDir = outDir
        self.includeComposites = includeComposites
    }
}

// MARK: - API Router (Testable Without Opening Sockets)

public final class WebEditorAPIHandler: @unchecked Sendable {
    public let store: WorkspaceStore
    public let renderEngine: RenderEngine
    public let compositeRenderEngine: CompositeRenderEngine
    private let lock = NSLock()
    private let initialProjectID: UUID?
    private let initialShotID: UUID?

    public init(
        store: WorkspaceStore = WorkspaceStore(),
        initialProjectID: UUID? = nil,
        initialShotID: UUID? = nil
    ) {
        self.store = store
        let engine = RenderEngine()
        self.renderEngine = engine
        self.compositeRenderEngine = CompositeRenderEngine(singleRenderEngine: engine)
        self.initialProjectID = initialProjectID
        self.initialShotID = initialShotID
    }

    public func handle(_ req: LocalHTTPRequest) -> LocalHTTPResponse {
        lock.lock()
        defer { lock.unlock() }

        let rawMethod = req.method.uppercased()
        let method = (rawMethod == "HEAD") ? "GET" : rawMethod
        let path = req.path

        if method == "GET" && (path == "/" || path == "/index.html") {
            return .html(WebEditorHTML.renderPage(initialProjectID: initialProjectID, initialShotID: initialShotID))
        }

        if method == "GET" && path == "/api/health" {
            struct Health: Encodable { let ok: Bool; let mode: String; let version: String }
            return .json(Health(ok: true, mode: "web-editor", version: AutomationConfig.version))
        }

        if method == "GET" && path == "/api/state" {
            return handleGetState(requestedProjectID: req.query["project"].flatMap(UUID.init))
        }

        if method == "POST" && path == "/api/select-project" {
            return handleSelectProject(req.body)
        }

        if method == "POST" && path == "/api/select-preset" {
            return handleSelectPreset(req.body)
        }

        // /api/projects/<pid>/...
        let parts = path.split(separator: "/").map(String.init)
        if parts.count >= 3 && parts[0] == "api" && parts[1] == "projects",
           let projectID = UUID(uuidString: parts[2]) {
            if parts.count == 4 && parts[3] == "export" && method == "POST" {
                return handleBatchExport(projectID: projectID, body: req.body)
            }
            if parts.count == 5 && parts[3] == "shots" && parts[4] == "import" && method == "POST" {
                return handleImportShot(
                    projectID: projectID,
                    filename: req.query["filename"] ?? req.headers["x-filename"],
                    body: req.body
                )
            }
            if parts.count >= 5 && parts[3] == "shots",
               let shotID = UUID(uuidString: parts[4]) {
                if parts.count == 5 && (method == "POST" || method == "PUT") {
                    return handleUpdateShot(projectID: projectID, shotID: shotID, body: req.body)
                }
                if parts.count == 6 && method == "GET" {
                    switch parts[5] {
                    case "raw":
                        return handleGetRawShot(projectID: projectID, shotID: shotID)
                    case "render":
                        let width = req.query["width"].flatMap(Int.init)
                        return handleRenderShot(projectID: projectID, shotID: shotID, overrideWidth: width, asDownload: false)
                    case "download":
                        return handleRenderShot(projectID: projectID, shotID: shotID, overrideWidth: nil, asDownload: true)
                    default:
                        break
                    }
                }
            }
            if parts.count == 6 && parts[3] == "composites",
               let compID = UUID(uuidString: parts[4]),
               method == "GET" {
                switch parts[5] {
                case "render":
                    let width = req.query["width"].flatMap(Int.init)
                    return handleRenderComposite(projectID: projectID, compositeID: compID, overrideWidth: width, asDownload: false)
                case "download":
                    return handleRenderComposite(projectID: projectID, compositeID: compID, overrideWidth: nil, asDownload: true)
                default:
                    break
                }
            }
        }

        return .error("Not Found: \(method) \(path)", statusCode: 404, statusText: "Not Found")
    }

    // MARK: - Workspace Loading Helpers

    private func loadWorkspace(preferredProjectID: UUID? = nil) throws -> (
        presets: [StylePreset],
        projects: [TutorialProject],
        cliState: CLISessionState,
        activeProject: TutorialProject,
        activePreset: StylePreset
    ) {
        let presets = try store.loadPresets()
        var cliState = store.loadCLIState()
        let presetID = (cliState.activePresetID.flatMap { pid in presets.contains(where: { $0.id == pid }) ? pid : nil }) ?? presets[0].id
        let projects = try store.loadProjects(defaultPresetID: presetID)

        let chosenProject: TutorialProject
        if let pref = preferredProjectID, let match = projects.first(where: { $0.id == pref }) {
            chosenProject = match
        } else if let saved = cliState.activeProjectID, let match = projects.first(where: { $0.id == saved }) {
            chosenProject = match
        } else {
            chosenProject = projects[0]
        }

        let activePreset: StylePreset
        if let saved = cliState.activePresetID, let match = presets.first(where: { $0.id == saved }) {
            activePreset = match
        } else if let projDef = presets.first(where: { $0.id == chosenProject.defaultPresetID }) {
            activePreset = projDef
        } else {
            activePreset = presets[0]
        }

        cliState.activeProjectID = chosenProject.id
        cliState.activePresetID = activePreset.id
        return (presets, projects, cliState, chosenProject, activePreset)
    }

    private func buildStateResponse(preferredProjectID: UUID? = nil) -> LocalHTTPResponse {
        do {
            let ws = try loadWorkspace(preferredProjectID: preferredProjectID)
            let summaries = ws.projects.map {
                WebProjectSummaryDTO(
                    id: $0.id,
                    name: $0.name,
                    defaultPresetID: $0.defaultPresetID,
                    shotCount: $0.shots.count,
                    compositeCount: $0.composites.count,
                    updatedAt: $0.updatedAt
                )
            }
            let selectedShotID: UUID?
            if let savedShot = ws.cliState.selectedShotID,
               ws.activeProject.shots.contains(where: { $0.id == savedShot }) {
                selectedShotID = savedShot
            } else {
                selectedShotID = ws.activeProject.shots.last?.id
            }

            let dto = WebEditorStateDTO(
                ok: true,
                presets: ws.presets,
                projects: summaries,
                activeProjectID: ws.activeProject.id,
                activePresetID: ws.activePreset.id,
                selectedShotID: selectedShotID,
                project: ws.activeProject
            )
            return .json(dto)
        } catch {
            return .error(error.localizedDescription, statusCode: 500, statusText: "Internal Server Error")
        }
    }

    // MARK: - Route Handlers

    private func handleGetState(requestedProjectID: UUID?) -> LocalHTTPResponse {
        buildStateResponse(preferredProjectID: requestedProjectID)
    }

    private func handleSelectProject(_ body: Data) -> LocalHTTPResponse {
        do {
            let req = try AutomationConfig.makeDecoder().decode(WebSelectProjectRequest.self, from: body)
            let ws = try loadWorkspace()
            let target: TutorialProject?
            if let pid = req.projectID {
                target = ws.projects.first(where: { $0.id == pid })
            } else if let name = req.name?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty {
                target = ws.projects.first(where: { $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame })
            } else {
                target = nil
            }
            guard let chosen = target else {
                return .error("找不到指定教程项目。", statusCode: 404, statusText: "Not Found")
            }
            var state = ws.cliState
            state.activeProjectID = chosen.id
            state.selectedShotID = chosen.shots.last?.id
            if ws.presets.contains(where: { $0.id == chosen.defaultPresetID }) {
                state.activePresetID = chosen.defaultPresetID
            }
            try store.saveCLIState(state)
            return buildStateResponse(preferredProjectID: chosen.id)
        } catch {
            return .error(error.localizedDescription)
        }
    }

    private func handleSelectPreset(_ body: Data) -> LocalHTTPResponse {
        do {
            let req = try AutomationConfig.makeDecoder().decode(WebSelectPresetRequest.self, from: body)
            let ws = try loadWorkspace()
            let target: StylePreset?
            if let pid = req.presetID {
                target = ws.presets.first(where: { $0.id == pid })
            } else if let query = req.query {
                target = StylePreset.match(query: query, in: ws.presets)
            } else {
                target = nil
            }
            guard let chosen = target else {
                return .error("未找到指定预设。", statusCode: 404, statusText: "Not Found")
            }
            var state = ws.cliState
            state.activePresetID = chosen.id
            try store.saveCLIState(state)

            var activeProj = ws.activeProject
            activeProj.defaultPresetID = chosen.id
            activeProj.updatedAt = Date()
            try store.saveProject(activeProj)

            return buildStateResponse(preferredProjectID: activeProj.id)
        } catch {
            return .error(error.localizedDescription)
        }
    }

    private func handleImportShot(projectID: UUID, filename: String?, body: Data) -> LocalHTTPResponse {
        do {
            let ws = try loadWorkspace(preferredProjectID: projectID)
            guard var project = ws.projects.first(where: { $0.id == projectID }) else {
                return .error("找不到指定的教程项目。", statusCode: 404, statusText: "Not Found")
            }

            let (shot, _, _) = try ImageImporter.importImage(
                data: body,
                filename: filename,
                into: &project,
                presetID: ws.activePreset.id,
                store: store
            )

            var state = ws.cliState
            state.activeProjectID = project.id
            state.selectedShotID = shot.id
            try store.saveCLIState(state)

            struct ImportedResp: Encodable { let ok: Bool; let shot: Shot; let updatedAt: Date }
            return .json(ImportedResp(ok: true, shot: shot, updatedAt: project.updatedAt))
        } catch let err as ImageImportError {
            return .error(err.localizedDescription, statusCode: 400, statusText: "Bad Request")
        } catch {
            return .error(error.localizedDescription, statusCode: 500, statusText: "Internal Server Error")
        }
    }

    private func handleUpdateShot(projectID: UUID, shotID: UUID, body: Data) -> LocalHTTPResponse {
        do {
            let patch = try AutomationConfig.makeDecoder().decode(WebShotUpdateRequest.self, from: body)
            let ws = try loadWorkspace(preferredProjectID: projectID)
            guard var project = ws.projects.first(where: { $0.id == projectID }),
                  let shotIdx = project.shots.firstIndex(where: { $0.id == shotID }) else {
                return .error("找不到指定的项目或截图。", statusCode: 404, statusText: "Not Found")
            }

            var shot = project.shots[shotIdx]
            if let title = patch.title?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty {
                shot.title = title
            }
            if let presetID = patch.presetID, ws.presets.contains(where: { $0.id == presetID }) {
                shot.presetID = presetID
            }
            if patch.clearCrop == true {
                shot.cropRect = nil
            } else if let crop = patch.cropRect {
                let c = crop.clampedToUnit
                shot.cropRect = (c.width > 0.01 && c.height > 0.01) ? c : nil
            }
            if let annotations = patch.annotations {
                shot.annotations = annotations
            }
            if let cursor = patch.capturedCursor {
                shot.capturedCursor = cursor
            }
            if patch.clearStyleOverride == true {
                shot.styleOverride = nil
            } else if let override = patch.styleOverride {
                shot.styleOverride = override
            }

            project.shots[shotIdx] = shot
            project.updatedAt = Date()
            try store.saveProject(project)

            var state = ws.cliState
            state.activeProjectID = project.id
            state.selectedShotID = shot.id
            try store.saveCLIState(state)

            struct SavedResp: Encodable { let ok: Bool; let shot: Shot; let updatedAt: Date }
            return .json(SavedResp(ok: true, shot: shot, updatedAt: project.updatedAt))
        } catch {
            return .error(error.localizedDescription)
        }
    }

    private func handleGetRawShot(projectID: UUID, shotID: UUID) -> LocalHTTPResponse {
        let url = store.rawImageURL(projectID: projectID, shotID: shotID)
        guard let data = try? Data(contentsOf: url) else {
            return .error("找不到原始截图文件。", statusCode: 404, statusText: "Not Found")
        }
        return .binary(data, contentType: "image/png")
    }

    private func handleRenderShot(
        projectID: UUID,
        shotID: UUID,
        overrideWidth: Int?,
        asDownload: Bool
    ) -> LocalHTTPResponse {
        do {
            let ws = try loadWorkspace(preferredProjectID: projectID)
            guard let project = ws.projects.first(where: { $0.id == projectID }),
                  let idx = project.shots.firstIndex(where: { $0.id == shotID }) else {
                return .error("找不到指定的项目或截图。", statusCode: 404, statusText: "Not Found")
            }
            let shot = project.shots[idx]
            let raw = try store.loadRawImage(projectID: projectID, shotID: shotID)
            let preset = ws.presets.first(where: { $0.id == shot.presetID }) ?? ws.activePreset
            let spec = shot.effectiveExportSpec(using: preset)
            let overrideScale: ExportScaleMode? = overrideWidth.map { .fixedWidth(max(64, min(2400, $0))) }

            let rendered = try renderEngine.render(
                rawImage: raw,
                shot: shot,
                preset: preset,
                overrideScaleMode: overrideScale
            )
            let outputFormat: ExportFormat = asDownload ? spec.format : .png
            let encoded = try renderEngine.encode(rendered.image, format: outputFormat, jpegQuality: spec.jpegQuality)

            var extraHeaders: [String: String] = [
                "X-Rendered-Width": "\(rendered.image.width)",
                "X-Rendered-Height": "\(rendered.image.height)",
                "X-Export-Format": outputFormat.rawValue
            ]
            if asDownload {
                let fileName = WorkspaceStore.formattedExportFilename(
                    template: spec.filenameTemplate,
                    index: idx,
                    shot: shot,
                    format: outputFormat
                )
                let encodedName = fileName.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? "shot.\(outputFormat.fileExtension)"
                extraHeaders["Content-Disposition"] = "attachment; filename=\"step-\(String(format: "%02d", idx + 1)).\(outputFormat.fileExtension)\"; filename*=UTF-8''\(encodedName)"
            }
            let mime = (outputFormat == .png) ? "image/png" : "image/jpeg"
            return .binary(encoded, contentType: mime, extraHeaders: extraHeaders)
        } catch {
            return .error(error.localizedDescription, statusCode: 500, statusText: "Internal Server Error")
        }
    }

    private func handleRenderComposite(
        projectID: UUID,
        compositeID: UUID,
        overrideWidth: Int?,
        asDownload: Bool
    ) -> LocalHTTPResponse {
        do {
            let ws = try loadWorkspace(preferredProjectID: projectID)
            guard let project = ws.projects.first(where: { $0.id == projectID }),
                  let idx = project.composites.firstIndex(where: { $0.id == compositeID }) else {
                return .error("找不到指定步骤拼图。", statusCode: 404, statusText: "Not Found")
            }
            let comp = project.composites[idx]
            let shotsByID = Dictionary(uniqueKeysWithValues: project.shots.map { ($0.id, $0) })
            let presetsByID = Dictionary(uniqueKeysWithValues: ws.presets.map { ($0.id, $0) })
            let overrideScale: ExportScaleMode? = overrideWidth.map { .fixedWidth(max(64, min(2400, $0))) }

            let rendered = try compositeRenderEngine.renderComposite(
                comp,
                shotsByID: shotsByID,
                presetsByID: presetsByID,
                fallbackPreset: ws.activePreset,
                rawImageProvider: { [store] sid in
                    try? store.loadRawImage(projectID: projectID, shotID: sid)
                },
                overrideScaleMode: overrideScale
            )
            let spec = comp.style.exportSpec
            let outputFormat: ExportFormat = asDownload ? spec.format : .png
            let encoded = try renderEngine.encode(rendered, format: outputFormat, jpegQuality: spec.jpegQuality)

            var extraHeaders: [String: String] = [
                "X-Rendered-Width": "\(rendered.width)",
                "X-Rendered-Height": "\(rendered.height)",
                "X-Export-Format": outputFormat.rawValue
            ]
            if asDownload {
                let fileName = WorkspaceStore.formattedCompositeExportFilename(
                    template: spec.filenameTemplate,
                    index: idx,
                    composite: comp,
                    format: outputFormat
                )
                let encodedName = fileName.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? "combo.\(outputFormat.fileExtension)"
                extraHeaders["Content-Disposition"] = "attachment; filename=\"combo-\(String(format: "%02d", idx + 1)).\(outputFormat.fileExtension)\"; filename*=UTF-8''\(encodedName)"
            }
            let mime = (outputFormat == .png) ? "image/png" : "image/jpeg"
            return .binary(encoded, contentType: mime, extraHeaders: extraHeaders)
        } catch {
            return .error(error.localizedDescription, statusCode: 500, statusText: "Internal Server Error")
        }
    }

    private func handleBatchExport(projectID: UUID, body: Data) -> LocalHTTPResponse {
        do {
            let req = try AutomationConfig.makeDecoder().decode(WebBatchExportRequest.self, from: body)
            let outPath = req.outDir.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !outPath.isEmpty else {
                return .error("请填写导出目录路径。")
            }
            let ws = try loadWorkspace(preferredProjectID: projectID)
            guard let project = ws.projects.first(where: { $0.id == projectID }) else {
                return .error("找不到指定项目。", statusCode: 404, statusText: "Not Found")
            }

            let (dirURL, exported) = try AutomationOperations.exportProjectArtifacts(
                project: project,
                presets: ws.presets,
                fallbackPreset: ws.activePreset,
                outDirPath: outPath,
                includeComposites: req.includeComposites ?? true,
                renderEngine: renderEngine,
                compositeRenderEngine: compositeRenderEngine,
                rawImageLoader: { [store] sid in
                    try? store.loadRawImage(projectID: project.id, shotID: sid)
                }
            )

            struct ExportResp: Encodable { let ok: Bool; let message: String; let exported: [ExportedArtifactDTO] }
            return .json(ExportResp(ok: true, message: "已导出 \(exported.count) 个文件到 \(dirURL.path)", exported: exported))
        } catch {
            return .error(error.localizedDescription, statusCode: 500, statusText: "Internal Server Error")
        }
    }
}

// MARK: - Zero-Dependency Loopback POSIX TCP HTTP Server (127.0.0.1)

public enum LocalHTTPServerError: Error, LocalizedError {
    case socketCreationFailed(Int32)
    case bindFailed(UInt16, Int32)
    case listenFailed(Int32)

    public var errorDescription: String? {
        switch self {
        case let .socketCreationFailed(code):
            return "创建本地 HTTP Socket 失败 (errno=\(code))"
        case let .bindFailed(port, code):
            return "无法监听 127.0.0.1:\(port)（errno=\(code)，端口可能已被占用）"
        case let .listenFailed(code):
            return "监听本地 HTTP 端口失败 (errno=\(code))"
        }
    }
}

public final class LocalHTTPServer: @unchecked Sendable {
    private let handler: WebEditorAPIHandler
    private let requestedPort: UInt16
    private let queue = DispatchQueue(label: "com.tutorshot.webeditor.http", qos: .userInitiated, attributes: .concurrent)
    private let acceptQueue = DispatchQueue(label: "com.tutorshot.webeditor.accept", qos: .userInitiated)
    private var listenFD: Int32 = -1
    private var acceptSource: DispatchSourceRead?
    public private(set) var boundPort: UInt16 = 0

    public init(port: UInt16 = 0, handler: WebEditorAPIHandler) {
        self.requestedPort = port
        self.handler = handler
    }

    public var baseURLString: String {
        "http://127.0.0.1:\(boundPort)"
    }

    public func start() throws {
        let fd = Darwin.socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else {
            throw LocalHTTPServerError.socketCreationFailed(errno)
        }

        var yes: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &yes, socklen_t(MemoryLayout<Int32>.size))

        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = requestedPort.bigEndian
        addr.sin_addr = in_addr(s_addr: inet_addr("127.0.0.1"))

        let bindRes = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
                Darwin.bind(fd, sockPtr, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard bindRes == 0 else {
            let err = errno
            Darwin.close(fd)
            throw LocalHTTPServerError.bindFailed(requestedPort, err)
        }

        guard Darwin.listen(fd, 32) == 0 else {
            let err = errno
            Darwin.close(fd)
            throw LocalHTTPServerError.listenFailed(err)
        }

        var boundAddr = sockaddr_in()
        var boundLen = socklen_t(MemoryLayout<sockaddr_in>.size)
        let nameRes = withUnsafeMutablePointer(to: &boundAddr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
                Darwin.getsockname(fd, sockPtr, &boundLen)
            }
        }
        if nameRes == 0 {
            self.boundPort = UInt16(bigEndian: boundAddr.sin_port)
        } else {
            self.boundPort = requestedPort
        }

        let flags = fcntl(fd, F_GETFL, 0)
        _ = fcntl(fd, F_SETFL, flags | O_NONBLOCK)
        self.listenFD = fd

        let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: acceptQueue)
        source.setEventHandler { [weak self] in
            self?.acceptPendingConnections()
        }
        source.setCancelHandler {
            Darwin.close(fd)
        }
        self.acceptSource = source
        source.resume()
    }

    public func stop() {
        acceptSource?.cancel()
        acceptSource = nil
        listenFD = -1
    }

    deinit {
        stop()
    }

    private func acceptPendingConnections() {
        while listenFD >= 0 {
            var clientAddr = sockaddr_in()
            var clientLen = socklen_t(MemoryLayout<sockaddr_in>.size)
            let clientFD = withUnsafeMutablePointer(to: &clientAddr) { ptr in
                ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
                    Darwin.accept(listenFD, sockPtr, &clientLen)
                }
            }
            if clientFD < 0 {
                break
            }
            // Clear inherited O_NONBLOCK from listenFD so client reads block cleanly up to SO_RCVTIMEO
            let cFlags = fcntl(clientFD, F_GETFL, 0)
            if cFlags >= 0 {
                _ = fcntl(clientFD, F_SETFL, cFlags & ~O_NONBLOCK)
            }
            var noSigPipe: Int32 = 1
            setsockopt(clientFD, SOL_SOCKET, SO_NOSIGPIPE, &noSigPipe, socklen_t(MemoryLayout<Int32>.size))
            var tv = timeval(tv_sec: 15, tv_usec: 0)
            setsockopt(clientFD, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
            setsockopt(clientFD, SOL_SOCKET, SO_SNDTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))

            queue.async { [handler] in
                Self.handleClientConnection(clientFD: clientFD, handler: handler)
            }
        }
    }

    public static let maxRequestBodyBytes: Int = 64 * 1024 * 1024
    private static let maxHeaderBytes: Int = 64 * 1024

    private enum HTTPReadOutcome {
        case request(LocalHTTPRequest)
        case payloadTooLarge
        case malformed
    }

    private static func handleClientConnection(clientFD: Int32, handler: WebEditorAPIHandler) {
        defer { Darwin.close(clientFD) }
        switch readHTTPRequest(fd: clientFD) {
        case let .request(request):
            let response = handler.handle(request)
            let includeBody = request.method.uppercased() != "HEAD"
            writeAll(fd: clientFD, data: response.serialized(includeBody: includeBody))
        case .payloadTooLarge:
            let resp = LocalHTTPResponse.error(
                "上传文件过大（单张上限 64 MB）。",
                statusCode: 413,
                statusText: "Payload Too Large"
            )
            writeAll(fd: clientFD, data: resp.serialized(includeBody: true))
        case .malformed:
            return
        }
    }

    private static func readHTTPRequest(fd: Int32) -> HTTPReadOutcome {
        var buffer = Data()
        var chunk = [UInt8](repeating: 0, count: 65_536)
        let delimiter = Data("\r\n\r\n".utf8)
        var headerEndRange: Range<Data.Index>?
        var contentLength = 0

        // Read until full HTTP headers + body (up to maxRequestBodyBytes + header)
        while true {
            let n = Darwin.read(fd, &chunk, chunk.count)
            if n < 0 {
                if errno == EINTR { continue }
                break
            }
            if n == 0 { break }
            buffer.append(contentsOf: chunk[0..<n])

            if headerEndRange == nil {
                if let found = buffer.range(of: delimiter) {
                    headerEndRange = found
                    let headData = buffer[..<found.lowerBound]
                    if let headStr = String(data: headData, encoding: .utf8) {
                        for line in headStr.components(separatedBy: "\r\n").dropFirst() {
                            if let colon = line.firstIndex(of: ":") {
                                let k = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
                                let v = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
                                if k == "content-length", let len = Int(v) {
                                    contentLength = max(0, len)
                                }
                            }
                        }
                    }
                    if contentLength > maxRequestBodyBytes {
                        return .payloadTooLarge
                    }
                } else if buffer.count > maxHeaderBytes {
                    return .malformed
                }
            }

            if let range = headerEndRange {
                let bodyBytesRead = buffer.count - range.upperBound
                if bodyBytesRead >= contentLength {
                    break
                }
                if bodyBytesRead > maxRequestBodyBytes {
                    return .payloadTooLarge
                }
            }
        }

        guard let range = headerEndRange,
              let headStr = String(data: buffer[..<range.lowerBound], encoding: .utf8) else {
            return .malformed
        }

        let lines = headStr.components(separatedBy: "\r\n")
        guard let requestLine = lines.first else { return .malformed }
        let reqParts = requestLine.split(separator: " ")
        guard reqParts.count >= 2 else { return .malformed }
        let method = String(reqParts[0])
        let rawTarget = String(reqParts[1])

        var headers: [String: String] = [:]
        for line in lines.dropFirst() {
            if let colon = line.firstIndex(of: ":") {
                let k = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
                let v = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
                headers[k] = v
            }
        }

        let comps = URLComponents(string: "http://127.0.0.1" + rawTarget)
        let path = comps?.path ?? rawTarget
        var query: [String: String] = [:]
        for item in comps?.queryItems ?? [] {
            query[item.name] = item.value ?? ""
        }

        let bodyStart = range.upperBound
        let bodyEnd = min(buffer.count, bodyStart + contentLength)
        let body = bodyEnd > bodyStart ? Data(buffer[bodyStart..<bodyEnd]) : Data()
        return .request(LocalHTTPRequest(method: method, path: path, query: query, headers: headers, body: body))
    }

    private static func writeAll(fd: Int32, data: Data) {
        data.withUnsafeBytes { rawPtr in
            guard let base = rawPtr.baseAddress else { return }
            var totalSent = 0
            while totalSent < data.count {
                let n = Darwin.write(fd, base.advanced(by: totalSent), data.count - totalSent)
                if n <= 0 { break }
                totalSent += n
            }
        }
    }
}
