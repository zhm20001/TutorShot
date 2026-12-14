import CoreGraphics
import Darwin
import Foundation
import TutorShotCore

@main
struct TutorShotCLI {
    @MainActor
    static func main() async {
        let args = Array(CommandLine.arguments.dropFirst())
        if args.isEmpty || args.contains("-h") || args.contains("--help") || args.first == "help" {
            printHelp()
            exit(0)
        }

        // Extract leading global flags so `--via-app --socket X ping` and `ping --via-app` both work seamlessly
        var subcommand: String?
        var rest: [String] = []
        var idx = 0
        while idx < args.count {
            let tok = args[idx]
            if subcommand == nil {
                if tok == "--socket" && idx + 1 < args.count {
                    rest.append(tok)
                    rest.append(args[idx + 1])
                    idx += 2
                    continue
                } else if tok.hasPrefix("--socket=") || tok == "--via-app" || tok == "--no-launch" || tok == "--compact" {
                    rest.append(tok)
                    idx += 1
                    continue
                } else {
                    subcommand = tok
                    idx += 1
                    continue
                }
            } else {
                rest.append(tok)
                idx += 1
            }
        }

        guard let resolvedSubcommand = subcommand else {
            printHelp()
            exit(0)
        }

        let parsed = parseFlags(rest)
        if resolvedSubcommand == "edit" {
            do {
                try await runWebEditor(parsed: parsed)
                exit(0)
            } catch {
                fputs("ERROR: \(error.localizedDescription)\n", stderr)
                exit(1)
            }
        }

        let useIPC = parsed.booleans.contains("via-app") || parsed.values["socket"] != nil
        let socketPath = parsed.values["socket"] ?? AutomationConfig.defaultSocketPath()
        let allowAutoLaunch = !parsed.booleans.contains("no-launch")

        do {
            let request = try buildRequest(subcommand: resolvedSubcommand, parsed: parsed)
            let response: AutomationResponse
            if useIPC {
                response = try sendWithOptionalLaunch(request, socketPath: socketPath, allowAutoLaunch: allowAutoLaunch)
            } else {
                let engine = HeadlessAutomationEngine()
                response = await engine.execute(request)
            }
            let encoder = AutomationConfig.makeEncoder(pretty: !parsed.booleans.contains("compact"))
            let outData = try encoder.encode(response)
            if let str = String(data: outData, encoding: .utf8) {
                print(str)
            }
            exit(response.ok ? 0 : 1)
        } catch {
            let errResp = AutomationResponse.failure(error.localizedDescription)
            if let data = try? AutomationConfig.makeEncoder(pretty: true).encode(errResp),
               let str = String(data: data, encoding: .utf8) {
                fputs(str + "\n", stderr)
            } else {
                fputs("ERROR: \(error.localizedDescription)\n", stderr)
            }
            exit(1)
        }
    }

    // MARK: - Auto-Connect & Optional Background Launch of TutorShot.app

    private static func sendWithOptionalLaunch(
        _ request: AutomationRequest,
        socketPath: String,
        allowAutoLaunch: Bool
    ) throws -> AutomationResponse {
        do {
            return try UnixSocketClient.send(request, socketPath: socketPath)
        } catch let err as UnixSocketError {
            guard allowAutoLaunch, case .connectFailed = err, let appURL = discoverAppBundleURL() else {
                throw err
            }
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: "/usr/bin/open")
            proc.arguments = ["-g", appURL.path]
            try? proc.run()
            proc.waitUntilExit()

            let deadline = Date().addingTimeInterval(5.0)
            while Date() < deadline {
                usleep(150_000)
                if let resp = try? UnixSocketClient.send(request, socketPath: socketPath) {
                    return resp
                }
            }
            throw err
        }
    }

    private static func discoverAppBundleURL() -> URL? {
        // 1. Explicit env override
        if let envPath = ProcessInfo.processInfo.environment["TUTORSHOT_APP"],
           FileManager.default.fileExists(atPath: envPath) {
            return URL(fileURLWithPath: envPath)
        }

        // 2. If CLI is inside TutorShot.app/Contents/MacOS/tutorshot-cli
        let exeURL = URL(fileURLWithPath: CommandLine.arguments[0]).resolvingSymlinksInPath()
        let candidateBundle = exeURL.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        if candidateBundle.pathExtension == "app", FileManager.default.fileExists(atPath: candidateBundle.path) {
            return candidateBundle
        }

        // 3. Common local build & /Applications paths
        let candidates = [
            "/Applications/TutorShot.app",
            FileManager.default.currentDirectoryPath + "/dist/TutorShot.app",
            NSHomeDirectory() + "/Applications/TutorShot.app"
        ]
        for path in candidates where FileManager.default.fileExists(atPath: path) {
            return URL(fileURLWithPath: path)
        }
        return nil
    }

    // MARK: - Request Builder

    private struct ParsedArgs {
        var values: [String: String] = [:]
        var multiValues: [String: [String]] = [:]
        var booleans: Set<String> = []
        var positionals: [String] = []
    }

    private static func parseFlags(_ args: [String]) -> ParsedArgs {
        var result = ParsedArgs()
        var i = 0
        while i < args.count {
            let token = args[i]
            if token.hasPrefix("--") {
                let rawKey = String(token.dropFirst(2))
                if let eqIdx = rawKey.firstIndex(of: "=") {
                    let key = String(rawKey[..<eqIdx])
                    let val = String(rawKey[rawKey.index(after: eqIdx)...])
                    result.values[key] = val
                    result.multiValues[key, default: []].append(val)
                } else if i + 1 < args.count, !args[i + 1].hasPrefix("--") {
                    let val = args[i + 1]
                    result.values[rawKey] = val
                    result.multiValues[rawKey, default: []].append(val)
                    i += 1
                } else {
                    result.booleans.insert(rawKey)
                }
            } else {
                result.positionals.append(token)
            }
            i += 1
        }
        return result
    }

    private static func buildRequest(subcommand: String, parsed: ParsedArgs) throws -> AutomationRequest {
        switch subcommand {
        case "ping":
            return AutomationRequest(command: .ping)

        case "windows":
            return AutomationRequest(command: .windows)

        case "presets":
            return AutomationRequest(command: .presets)

        case "projects":
            return AutomationRequest(command: .projects)

        case "select-project":
            var req = AutomationRequest(command: .selectProject)
            req.projectName = parsed.values["name"] ?? parsed.positionals.first
            req.createIfMissing = !parsed.booleans.contains("no-create")
            return req

        case "select-preset":
            var req = AutomationRequest(command: .selectPreset)
            req.presetNameOrID = parsed.values["preset"] ?? parsed.values["name"] ?? parsed.positionals.first
            return req

        case "resize":
            var req = AutomationRequest(command: .resize)
            req.app = parsed.values["app"]
            req.windowID = parsed.values["window-id"].flatMap(UInt32.init)
            req.ratio = parsed.values["ratio"]
            req.width = parsed.values["width"].flatMap(Double.init)
            req.height = parsed.values["height"].flatMap(Double.init)
            if parsed.booleans.contains("restore") { req.restore = true }
            return req

        case "inspect-ui":
            var req = AutomationRequest(command: .inspectUI)
            req.app = parsed.values["app"]
            req.windowID = parsed.values["window-id"].flatMap(UInt32.init)
            req.query = parsed.values["query"]
            req.maxElements = parsed.values["max"].flatMap(Int.init)
            return req

        case "capture":
            var req = AutomationRequest(command: .capture)
            req.app = parsed.values["app"]
            req.windowID = parsed.values["window-id"].flatMap(UInt32.init)
            req.title = parsed.values["title"]
            if parsed.booleans.contains("popups") {
                req.includePopups = true
            } else if let pop = parsed.values["popups"] {
                req.includePopups = parseBool(pop)
            }
            if let cropStr = parsed.values["crop"] {
                req.cropRect = try parseNormalizedRect(cropStr)
            }
            req.delayMs = parsed.values["delay-ms"].flatMap(Int.init)
            return req

        case "annotate":
            var req = AutomationRequest(command: .annotate)
            if let sidStr = parsed.values["shot"] {
                guard let uuid = UUID(uuidString: sidStr) else {
                    throw CLIError("无效的 shot UUID：\(sidStr)")
                }
                req.shotID = uuid
            }
            req.title = parsed.values["title"]
            if parsed.booleans.contains("clear-crop") { req.clearCrop = true }
            if let cropStr = parsed.values["crop"] {
                req.cropRect = try parseNormalizedRect(cropStr)
            }
            if let vis = parsed.values["cursor-visible"] {
                req.cursorVisible = parseBool(vis)
            }
            if let posStr = parsed.values["cursor-pos"] {
                req.cursorPosition = try parseNormalizedPoint(posStr)
            }
            if let shapeStr = parsed.values["cursor-shape"] {
                guard let shape = CursorShape(rawValue: shapeStr) else {
                    throw CLIError("不支持的光标形状：\(shapeStr)，可选：targetCircle, hollowRing, solidDot, spotlight, arrow")
                }
                req.cursorShape = shape
            }
            req.borderWidthPx = parsed.values["border-px"].flatMap(Int.init)
            req.borderColor = parsed.values["border-color"]
            req.paddingPx = parsed.values["padding-px"].flatMap(Int.init)
            if parsed.booleans.contains("replace") { req.replaceAnnotations = true }

            var ops: [AnnotationOperationSpec] = []
            if let opsJSON = parsed.values["ops"] {
                let data = Data(opsJSON.utf8)
                ops.append(contentsOf: try AutomationConfig.makeDecoder().decode([AnnotationOperationSpec].self, from: data))
            }
            if let opsFile = parsed.values["ops-file"] {
                let data = try Data(contentsOf: URL(fileURLWithPath: (opsFile as NSString).expandingTildeInPath))
                ops.append(contentsOf: try AutomationConfig.makeDecoder().decode([AnnotationOperationSpec].self, from: data))
            }

            let commonColor = parsed.values["color"]
            let commonLW = parsed.values["line-width"].flatMap(Double.init)
            let rectPadding = parsed.values["rect-padding"].flatMap(Double.init)

            for r in parsed.multiValues["rect"] ?? [] {
                ops.append(AnnotationOperationSpec(
                    kind: .rectangle,
                    rect: try parseNormalizedRect(r),
                    color: commonColor,
                    lineWidth: commonLW,
                    paddingPt: rectPadding
                ))
            }
            for c in parsed.multiValues["circle"] ?? [] {
                ops.append(AnnotationOperationSpec(
                    kind: .ellipse,
                    rect: try parseNormalizedRect(c),
                    color: commonColor,
                    lineWidth: commonLW,
                    paddingPt: rectPadding
                ))
            }
            for a in parsed.multiValues["arrow"] ?? [] {
                let (s, e) = try parseArrowPoints(a)
                ops.append(AnnotationOperationSpec(kind: .arrow, start: s, end: e, color: commonColor, lineWidth: commonLW))
            }
            for b in parsed.multiValues["badge"] ?? [] {
                let (pt, num) = try parseBadgeSpec(b)
                ops.append(AnnotationOperationSpec(kind: .stepBadge, point: pt, color: commonColor, stepNumber: num))
            }
            for bl in parsed.multiValues["blur"] ?? [] {
                ops.append(AnnotationOperationSpec(kind: .blur, rect: try parseNormalizedRect(bl)))
            }
            if !ops.isEmpty {
                req.annotations = ops
            }
            return req

        case "stitch":
            var req = AutomationRequest(command: .stitch)
            if let shotsStr = parsed.values["shots"] {
                let ids = try shotsStr.split(separator: ",").map { raw -> UUID in
                    let trimmed = raw.trimmingCharacters(in: .whitespaces)
                    guard let u = UUID(uuidString: trimmed) else {
                        throw CLIError("无效的 shot UUID：\(trimmed)")
                    }
                    return u
                }
                req.shotIDs = ids
            }
            if let layoutStr = parsed.values["layout"] {
                guard let layout = CompositeLayoutKind(rawValue: layoutStr) else {
                    let all = CompositeLayoutKind.allCases.map(\.rawValue).joined(separator: ", ")
                    throw CLIError("不支持的拼图布局：\(layoutStr)，可选：\(all)")
                }
                req.layout = layout
            }
            if let alignStr = parsed.values["alignment"] {
                guard let mode = CompositeAlignmentMode(rawValue: alignStr) else {
                    throw CLIError("不支持的对齐模式：\(alignStr)，可选：preserveUIScale, equalEdgeFit, uniformGridContain")
                }
                req.alignmentMode = mode
            }
            req.title = parsed.values["title"]
            if let capsStr = parsed.values["captions"] {
                req.captions = capsStr.components(separatedBy: "|")
            }
            if let arrowsStr = parsed.values["arrows"] {
                req.showFlowArrows = parseBool(arrowsStr)
            }
            if let badgeStr = parsed.values["badge"] {
                guard let bs = StepBadgeStyle(rawValue: badgeStr) else {
                    throw CLIError("不支持的步骤角标：\(badgeStr)，可选：none, numberedCircle, stepPill")
                }
                req.badgeStyle = bs
            }
            if let showCap = parsed.values["show-captions"] {
                req.showCaptions = parseBool(showCap)
            }
            req.outerBorderWidthPx = parsed.values["border-px"].flatMap(Int.init)
            req.cellBorderWidthPx = parsed.values["cell-border-px"].flatMap(Int.init)
            req.fixedWidth = parsed.values["fixed-width"].flatMap(Int.init)
            return req

        case "export":
            var req = AutomationRequest(command: .export)
            req.outDir = parsed.values["out"] ?? parsed.positionals.first
            if let sidStr = parsed.values["shot"] {
                guard let u = UUID(uuidString: sidStr) else { throw CLIError("无效的 shot UUID：\(sidStr)") }
                req.shotID = u
            }
            if let cidStr = parsed.values["composite"] {
                guard let u = UUID(uuidString: cidStr) else { throw CLIError("无效的 composite UUID：\(cidStr)") }
                req.compositeID = u
            }
            if parsed.booleans.contains("no-composites") {
                req.includeComposites = false
            }
            return req

        case "raw":
            let jsonData: Data
            if let str = parsed.values["json"] {
                jsonData = Data(str.utf8)
            } else {
                jsonData = FileHandle.standardInput.readDataToEndOfFile()
            }
            return try AutomationConfig.makeDecoder().decode(AutomationRequest.self, from: jsonData)

        default:
            throw CLIError("未知子命令：\(subcommand)。运行 tutorshot --help 查看可用命令。")
        }
    }

    // MARK: - Built-in Local Web Canvas (`tutorshot edit`)

    @MainActor
    private static func runWebEditor(parsed: ParsedArgs) async throws {
        HeadlessAutomationEngine.ensureHeadlessAppConnection()
        let store = WorkspaceStore()
        let presets = try store.loadPresets()
        var cliState = store.loadCLIState()
        let defaultPresetID = cliState.activePresetID ?? presets[0].id
        let projects = try store.loadProjects(defaultPresetID: defaultPresetID)

        var initialProjectID: UUID? = cliState.activeProjectID
        if let projArg = parsed.values["project"]?.trimmingCharacters(in: .whitespacesAndNewlines), !projArg.isEmpty {
            if let uuid = UUID(uuidString: projArg), projects.contains(where: { $0.id == uuid }) {
                initialProjectID = uuid
            } else if let byName = projects.first(where: { $0.name.localizedCaseInsensitiveCompare(projArg) == .orderedSame }) {
                initialProjectID = byName.id
            } else if let partial = projects.first(where: { $0.name.localizedCaseInsensitiveContains(projArg) }) {
                initialProjectID = partial.id
            } else {
                throw CLIError("找不到教程项目：\(projArg)")
            }
            cliState.activeProjectID = initialProjectID
            try? store.saveCLIState(cliState)
        }

        var initialShotID: UUID?
        if let shotStr = parsed.values["shot"]?.trimmingCharacters(in: .whitespacesAndNewlines), !shotStr.isEmpty {
            guard let uuid = UUID(uuidString: shotStr) else {
                throw CLIError("无效的 shot UUID：\(shotStr)")
            }
            initialShotID = uuid
        }

        let explicitPort: UInt16?
        if let portStr = parsed.values["port"] {
            guard let p = UInt16(portStr) else {
                throw CLIError("无效的端口号：\(portStr)（范围 0~65535）")
            }
            explicitPort = p
        } else {
            explicitPort = nil
        }

        let handler = WebEditorAPIHandler(
            store: store,
            initialProjectID: initialProjectID,
            initialShotID: initialShotID
        )

        let server: LocalHTTPServer
        if let port = explicitPort {
            let srv = LocalHTTPServer(port: port, handler: handler)
            try srv.start()
            server = srv
        } else {
            // Try tidy default port 48120 first, falling back to an ephemeral OS port if occupied.
            let preferred = LocalHTTPServer(port: 48120, handler: handler)
            do {
                try preferred.start()
                server = preferred
            } catch {
                let fallback = LocalHTTPServer(port: 0, handler: handler)
                try fallback.start()
                server = fallback
            }
        }

        let urlString = server.baseURLString + "/"
        print("TutorShot Web Editor listening at \(urlString)")
        print("Press Ctrl+C to stop.")
        fflush(stdout)

        if !parsed.booleans.contains("no-open") {
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: "/usr/bin/open")
            proc.arguments = [urlString]
            try? proc.run()
        }

        await waitForTerminationSignal()
        server.stop()
        print("\nTutorShot Web Editor stopped.")
        fflush(stdout)
    }

    private static func waitForTerminationSignal() async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            signal(SIGINT, SIG_IGN)
            signal(SIGTERM, SIG_IGN)
            let sigQueue = DispatchQueue(label: "com.tutorshot.cli.signals")
            let intSrc = DispatchSource.makeSignalSource(signal: SIGINT, queue: sigQueue)
            let termSrc = DispatchSource.makeSignalSource(signal: SIGTERM, queue: sigQueue)
            var resumed = false
            let finish: () -> Void = {
                guard !resumed else { return }
                resumed = true
                intSrc.cancel()
                termSrc.cancel()
                continuation.resume()
            }
            intSrc.setEventHandler(handler: finish)
            termSrc.setEventHandler(handler: finish)
            intSrc.resume()
            termSrc.resume()
        }
    }

    // MARK: - Parsers

    private struct CLIError: Error, LocalizedError {
        let message: String
        init(_ message: String) { self.message = message }
        var errorDescription: String? { message }
    }

    private static func parseBool(_ str: String) -> Bool {
        let lower = str.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return lower == "true" || lower == "1" || lower == "yes" || lower == "on"
    }

    private static func parseNormalizedRect(_ str: String) throws -> NormalizedRect {
        let parts = str.split(separator: ",").compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
        guard parts.count == 4 else {
            throw CLIError("归一化矩形格式应为 x,y,w,h（范围 0~1），收到：\(str)")
        }
        return NormalizedRect(x: parts[0], y: parts[1], width: parts[2], height: parts[3]).clampedToUnit
    }

    private static func parseNormalizedPoint(_ str: String) throws -> NormalizedPoint {
        let parts = str.split(separator: ",").compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
        guard parts.count == 2 else {
            throw CLIError("归一化坐标格式应为 x,y（范围 0~1），收到：\(str)")
        }
        return NormalizedPoint(x: parts[0], y: parts[1]).clampedToUnit
    }

    private static func parseArrowPoints(_ str: String) throws -> (NormalizedPoint, NormalizedPoint) {
        let parts = str.split(separator: ",").compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
        guard parts.count == 4 else {
            throw CLIError("箭头坐标格式应为 x1,y1,x2,y2（范围 0~1），收到：\(str)")
        }
        return (
            NormalizedPoint(x: parts[0], y: parts[1]).clampedToUnit,
            NormalizedPoint(x: parts[2], y: parts[3]).clampedToUnit
        )
    }

    private static func parseBadgeSpec(_ str: String) throws -> (NormalizedPoint, Int?) {
        let parts = str.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        guard parts.count == 2 || parts.count == 3,
              let x = Double(parts[0]), let y = Double(parts[1]) else {
            throw CLIError("序号坐标格式应为 x,y 或 x,y,编号（范围 0~1），收到：\(str)")
        }
        let num = parts.count == 3 ? Int(parts[2]) : nil
        return (NormalizedPoint(x: x, y: y).clampedToUnit, num)
    }

    private static func printHelp() {
        print("""
        tutorshot — Standalone headless tutorial capture & annotation CLI for macOS (JSON stdout)

        Runs directly in-process by default (no TutorShot.app required, no Dock icon).
        TCC permissions (Screen Recording & Accessibility) are inherited from your host terminal / Orca.

        GLOBAL OPTIONS:
          --compact             Print single-line compact JSON
          --via-app             Route command over Unix-socket IPC to running TutorShot.app (legacy mode)
          --socket <path>       Override IPC socket path (implies --via-app; default: /tmp/tutorshot-<uid>.sock)
          --no-launch           With --via-app, do not auto-launch TutorShot.app if socket is offline

        SUBCOMMANDS:
          ping
              Check runtime mode (standalone/ipc), active project/preset, and macOS TCC permissions.

          windows
              List visible capturable application windows with windowID and frame.

          presets
              List all style presets.

          projects
              List projects, plus shots & composites in the active project.

          select-project --name <title> [--no-create]
              Switch to (or create) a tutorial project.

          select-preset --preset <name-alias-or-uuid>
              Switch the active style preset by name, alias (e.g. "公众号", "微信", "wechat", "weixin", "mp"), or UUID.

          resize [--app <name> | --window-id <id>] [--ratio 4:3 | --width W --height H | --restore]
              Resize target application window (or restore original frame).
              Omitting --ratio/--width/--height applies the active preset's windowSize (e.g. 1440×1080, shrinking proportionally on smaller screens).

          inspect-ui [--app <name> | --window-id <id>] [--query <text>] [--max 200]
              Inspect visible AXUIElement controls inside target window; returns exact normalized [0,1] rects & centers.

          capture [--app <name> | --window-id <id>] [--title <str>] [--popups] [--crop x,y,w,h] [--delay-ms <ms>]
              Capture isolated window without shadow, save raw PNG, and return shotID + rawImagePath.

          annotate [--shot <uuid>] [--title <str>] [--crop x,y,w,h | --clear-crop]
                   [--cursor-visible true|false] [--cursor-pos x,y]
                   [--cursor-shape targetCircle|hollowRing|solidDot|spotlight|arrow]
                   [--border-px N] [--border-color "#D0D7DE"] [--padding-px N]
                   [--replace] [--color "#EF4444"] [--line-width 3] [--rect-padding 6]
                   [--rect x,y,w,h] [--circle x,y,w,h] [--arrow x1,y1,x2,y2]
                   [--badge x,y[,num]] [--blur x,y,w,h]
                   [--ops '<JSON array>' | --ops-file <path>]
              Non-destructively annotate or adjust a shot (updates TutorShot.app canvas live).

          stitch [--shots id1,id2,id3]
                 [--layout horizontal2|horizontal3|horizontal4|horizontalAuto|grid2x2|grid3x2|grid2x3|vertical2|vertical3|verticalAuto|heroLeft2Right|heroTop2Bottom|heroTop3Bottom]
                 [--alignment preserveUIScale|equalEdgeFit|uniformGridContain]
                 [--title <str>] [--captions "Step 1|Step 2|Step 3"]
                 [--arrows true|false] [--badge none|numberedCircle|stepPill]
                 [--show-captions true|false] [--border-px N] [--cell-border-px N] [--fixed-width 1440]
              Create a non-destructive multi-shot composite strip/grid.
              Omitting --fixed-width inherits the active preset's target width (e.g. 1440px) when configured.

          export --out <dir> [--shot <uuid> | --composite <uuid>] [--no-composites]
              Render & export final images and return a JSON manifest for Markdown authoring.

          edit [--project <name>] [--shot <uuid>] [--port <port>] [--no-open]
              Start the built-in zero-dependency local web canvas editor on 127.0.0.1.
              Edits project.json directly and previews/exports via TutorShotCore.RenderEngine.
              Press Ctrl+C to exit cleanly.

          raw [--json '<AutomationRequest JSON>']
              Send raw AutomationRequest JSON (from --json or stdin).
        """)
    }
}
