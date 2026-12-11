import AppKit
import CoreGraphics
import Foundation
import Observation
import TutorShotCore
import UniformTypeIdentifiers

public enum WorkspaceWindowMode: String, Sendable {
    case studio
    case miniCapture
}

public enum EditorTool: String, CaseIterable, Identifiable, Sendable {
    case select
    case crop
    case rectangle
    case ellipse
    case arrow
    case stepBadge
    case blur
    case cursor

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .select: return "选择"
        case .crop: return "裁切"
        case .rectangle: return "红框"
        case .ellipse: return "红圈"
        case .arrow: return "箭头"
        case .stepBadge: return "序号"
        case .blur: return "打码"
        case .cursor: return "光标"
        }
    }

    public var systemImage: String {
        switch self {
        case .select: return "cursorarrow"
        case .crop: return "crop"
        case .rectangle: return "rectangle"
        case .ellipse: return "circle"
        case .arrow: return "arrow.up.right"
        case .stepBadge: return "1.circle.fill"
        case .blur: return "eye.slash"
        case .cursor: return "target"
        }
    }

    public var shortcutHint: String {
        switch self {
        case .select: return "V"
        case .crop: return "C"
        case .rectangle: return "R"
        case .ellipse: return "O"
        case .arrow: return "A"
        case .stepBadge: return "N"
        case .blur: return "B"
        case .cursor: return "M"
        }
    }
}

public enum CropAspectPreset: String, CaseIterable, Identifiable, Sendable {
    case free
    case ratio4x3
    case ratio16x9
    case ratio16x10
    case ratio1x1

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .free: return "自由比例"
        case .ratio4x3: return "4:3"
        case .ratio16x9: return "16:9"
        case .ratio16x10: return "16:10"
        case .ratio1x1: return "1:1"
        }
    }

    public var aspectValue: Double? {
        switch self {
        case .free: return nil
        case .ratio4x3: return 4.0 / 3.0
        case .ratio16x9: return 16.0 / 9.0
        case .ratio16x10: return 16.0 / 10.0
        case .ratio1x1: return 1.0
        }
    }
}

@MainActor
@Observable
public final class AppState {
    public let store: WorkspaceStore
    public let renderEngine: RenderEngine
    public let windowManager: WindowManager
    public let captureService: CaptureService
    public let hotKeyManager: GlobalHotKeyManager

    // Window mode
    public var windowMode: WorkspaceWindowMode = .studio
    public var miniAlwaysOnTop: Bool = true
    public var isHiddenToMenuBar: Bool = false

    // Workspace data
    public var presets: [StylePreset] = []
    public var activePresetID: UUID = StylePreset.builtInPresets[0].id
    public var projects: [TutorialProject] = []
    public var activeProjectID: UUID = UUID()
    public var selectedShotID: UUID?
    public var selectedAnnotationID: UUID?

    // Editor controls
    public var activeTool: EditorTool = .select
    public var cropAspectPreset: CropAspectPreset = .free
    public var zoomLevel: CGFloat = 1.0 // 0 means fit-to-window
    public var fitToWindow: Bool = true

    // Target window & shutter controls
    public var availableWindows: [CapturableWindowInfo] = []
    public var selectedWindowID: CGWindowID?
    public var delaySeconds: Int = 3
    public var countdownRemaining: Int?
    public var isCapturing: Bool = false
    public var permissionStatus: PermissionStatus = PermissionStatus(accessibilityGranted: false, screenRecordingGranted: false)

    // Feedback banners
    public var statusMessage: String?
    public var errorMessage: String?

    // Transient UI sheet & inspector draft fields (kept on @Observable state so CLT builds cleanly without SwiftUIMacros)
    public var showingNewProjectSheet: Bool = false
    public var newProjectNameDraft: String = ""
    public var renamingShotID: UUID?
    public var renameShotDraft: String = ""
    public var showingSavePresetSheet: Bool = false
    public var newPresetNameDraft: String = ""
    public var customRatioWidthDraft: Double = 4
    public var customRatioHeightDraft: Double = 3
    public var fixedSizeWidthDraft: Double = 1200
    public var fixedSizeHeightDraft: Double = 900
    public var customExportWidthDraft: Int = 1600

    // Cached rendered images (invalidated cleanly via version bump)
    public var renderedResult: RenderedResult?
    public var uncroppedRawPreview: CGImage?
    public var previewVersion: Int = 0
    public var thumbnailCache: [UUID: NSImage] = [:]

    // Private caches & tasks
    @ObservationIgnored private var rawImageCache: [UUID: CGImage] = [:]
    @ObservationIgnored private var undoHistories: [UUID: ShotUndoHistory] = [:]
    @ObservationIgnored private var delayedCaptureTask: Task<Void, Never>?
    @ObservationIgnored private var statusDismissTask: Task<Void, Never>?

    // Coordinator callbacks
    @ObservationIgnored public var onWindowModeChanged: ((WorkspaceWindowMode) -> Void)?
    @ObservationIgnored public var onMiniAlwaysOnTopChanged: ((Bool) -> Void)?
    @ObservationIgnored public var onHideToMenuBar: (() -> Void)?
    @ObservationIgnored public var onShowMainWindow: ((WorkspaceWindowMode?) -> Void)?
    @ObservationIgnored public var onCountdownUpdated: ((Int?) -> Void)?
    @ObservationIgnored public var onShotCapturedToast: ((Shot, NSImage?) -> Void)?

    public init(store: WorkspaceStore = WorkspaceStore()) {
        self.store = store
        self.renderEngine = RenderEngine()
        self.windowManager = WindowManager()
        self.captureService = CaptureService()
        self.hotKeyManager = GlobalHotKeyManager()

        loadInitialWorkspace()
        refreshPermissions()
    }

    // MARK: - Computed Helpers

    public var activePreset: StylePreset {
        presets.first(where: { $0.id == activePresetID }) ?? presets.first ?? StylePreset.builtInPresets[0]
    }

    public var activeProjectIndex: Int? {
        projects.firstIndex(where: { $0.id == activeProjectID })
    }

    public var activeProject: TutorialProject? {
        guard let idx = activeProjectIndex else { return nil }
        return projects[idx]
    }

    public var selectedShotIndex: Int? {
        guard let proj = activeProject, let sid = selectedShotID else { return nil }
        return proj.shots.firstIndex(where: { $0.id == sid })
    }

    public var selectedShot: Shot? {
        guard let proj = activeProject, let idx = selectedShotIndex else { return nil }
        return proj.shots[idx]
    }

    public var selectedShotPreset: StylePreset {
        guard let shot = selectedShot else { return activePreset }
        return presets.first(where: { $0.id == shot.presetID }) ?? activePreset
    }

    public var selectedAnnotation: AnnotationItem? {
        guard let shot = selectedShot, let aid = selectedAnnotationID else { return nil }
        return shot.annotations.first(where: { $0.id == aid })
    }

    public var selectedTargetWindow: CapturableWindowInfo? {
        guard let wid = selectedWindowID else { return nil }
        return availableWindows.first(where: { $0.id == wid })
    }

    public var canRestoreSelectedWindow: Bool {
        guard let wid = selectedWindowID else { return false }
        return windowManager.canRestore(windowID: wid)
    }

    public var canUndo: Bool {
        guard let sid = selectedShotID else { return false }
        return undoHistories[sid]?.canUndo ?? false
    }

    public var canRedo: Bool {
        guard let sid = selectedShotID else { return false }
        return undoHistories[sid]?.canRedo ?? false
    }

    // MARK: - Startup & Lifecycle

    private func loadInitialWorkspace() {
        do {
            let loadedPresets = try store.loadPresets()
            self.presets = loadedPresets
            self.activePresetID = loadedPresets[0].id

            let loadedProjects = try store.loadProjects(defaultPresetID: activePresetID)
            self.projects = loadedProjects
            self.activeProjectID = loadedProjects[0].id
            self.selectedShotID = loadedProjects[0].shots.last?.id
            if let proj = activeProject, presets.contains(where: { $0.id == proj.defaultPresetID }) {
                self.activePresetID = proj.defaultPresetID
            }
            rebuildSelectedPreview()
            preloadThumbnailsForActiveProject()
        } catch {
            self.presets = StylePreset.builtInPresets
            self.activePresetID = StylePreset.builtInPresets[0].id
            let fallback = TutorialProject(name: "默认教程图集", defaultPresetID: activePresetID)
            self.projects = [fallback]
            self.activeProjectID = fallback.id
            reportError("加载本地图集失败：\(error.localizedDescription)")
        }
    }

    public func startGlobalHotKeys() {
        hotKeyManager.registerDefaults { [weak self] action in
            guard let self else { return }
            switch action {
            case .captureNow:
                Task { await self.captureNow() }
            case .captureDelayed:
                self.startDelayedCapture()
            case .resizeTarget:
                Task { await self.resizeTargetWindow() }
            }
        }
    }

    public func shutdown() {
        delayedCaptureTask?.cancel()
        statusDismissTask?.cancel()
        hotKeyManager.unregisterAll()
        persistActiveProject()
        persistPresets()
    }

    // MARK: - Window Modes

    public func switchWindowMode(to mode: WorkspaceWindowMode) {
        isHiddenToMenuBar = false
        windowMode = mode
        onWindowModeChanged?(mode)
    }

    public func setMiniAlwaysOnTop(_ enabled: Bool) {
        miniAlwaysOnTop = enabled
        onMiniAlwaysOnTopChanged?(enabled)
    }

    public func hideToMenuBar() {
        isHiddenToMenuBar = true
        onHideToMenuBar?()
    }

    public func revealMainWindow(mode: WorkspaceWindowMode? = nil) {
        isHiddenToMenuBar = false
        if let mode {
            windowMode = mode
        }
        onShowMainWindow?(mode)
    }

    // MARK: - Permissions & Target Window Discovery

    public func refreshPermissions() {
        permissionStatus = PermissionManager.currentStatus()
    }

    public func refreshWindows() async {
        refreshPermissions()
        let windows = await windowManager.listWindows(excludingOwnPID: true)
        availableWindows = windows

        if let currentID = selectedWindowID, windows.contains(where: { $0.id == currentID }) {
            return
        }
        // Smart default: pick Orca if running, otherwise pick the first large non-system window
        if let orca = windows.first(where: { $0.appName.localizedCaseInsensitiveContains("orca") }) {
            selectedWindowID = orca.id
        } else {
            selectedWindowID = windows.first?.id
        }
    }

    public func resizeTargetWindow() async {
        refreshPermissions()
        guard let target = await resolveActiveTargetWindow() else {
            reportError("请先在目标窗口下拉列表中选择一个应用窗口。")
            return
        }
        let reserveRight: CGFloat = (windowMode == .miniCapture) ? 316 : 0
        do {
            let result = try await windowManager.resizeWindow(
                target,
                spec: activePreset.windowSize,
                reserveRightWidth: reserveRight
            )
            await refreshWindows()
            if result.didHitAppConstraint {
                reportStatus(result.message, duration: 5.0)
            } else {
                reportStatus(result.message)
            }
        } catch {
            reportError(error.localizedDescription)
        }
    }

    public func restoreTargetWindow() async {
        refreshPermissions()
        guard let target = await resolveActiveTargetWindow() else {
            reportError("请先选择目标窗口。")
            return
        }
        do {
            let result = try await windowManager.restoreWindow(target)
            await refreshWindows()
            reportStatus(result.message)
        } catch {
            reportError(error.localizedDescription)
        }
    }

    private func resolveActiveTargetWindow() async -> CapturableWindowInfo? {
        if availableWindows.isEmpty {
            await refreshWindows()
        }
        if let selected = selectedTargetWindow {
            return selected
        }
        await refreshWindows()
        return selectedTargetWindow
    }

    // MARK: - Capture Flow (Instant & Delayed)

    public func startDelayedCapture() {
        delayedCaptureTask?.cancel()
        let seconds = max(1, min(delaySeconds, 10))
        countdownRemaining = seconds
        onCountdownUpdated?(seconds)

        delayedCaptureTask = Task { [weak self] in
            guard let self else { return }
            var remaining = seconds
            while remaining > 0 {
                if Task.isCancelled {
                    self.countdownRemaining = nil
                    self.onCountdownUpdated?(nil)
                    return
                }
                self.countdownRemaining = remaining
                self.onCountdownUpdated?(remaining)
                try? await Task.sleep(for: .seconds(1))
                remaining -= 1
            }
            self.countdownRemaining = nil
            self.onCountdownUpdated?(nil)
            if !Task.isCancelled {
                await self.captureNow()
            }
        }
    }

    public func cancelDelayedCapture() {
        delayedCaptureTask?.cancel()
        delayedCaptureTask = nil
        countdownRemaining = nil
        onCountdownUpdated?(nil)
        reportStatus("已取消延时抓拍")
    }

    public func captureNow() async {
        guard !isCapturing else { return }
        refreshPermissions()
        guard let target = await resolveActiveTargetWindow() else {
            reportError("请先选择要截取的目标应用窗口。")
            return
        }

        isCapturing = true
        defer { isCapturing = false }

        do {
            let output = try await captureService.captureWindow(
                windowID: target.id,
                includeAppPopups: activePreset.includeAppPopups
            )
            try addCapturedOutput(output)
        } catch {
            reportError(error.localizedDescription)
        }
    }

    private func addCapturedOutput(_ output: CaptureOutput) throws {
        guard let projIdx = activeProjectIndex else { return }
        let shotNumber = projects[projIdx].shots.count + 1
        let shot = Shot(
            title: String(format: "步骤 %02d", shotNumber),
            sourceAppName: output.appName,
            sourceWindowTitle: output.windowTitle,
            rawPixelWidth: output.image.width,
            rawPixelHeight: output.image.height,
            backingScale: output.backingScale,
            capturedCursor: output.capturedCursor,
            presetID: activePreset.id
        )

        _ = try store.saveRawImage(output.image, projectID: projects[projIdx].id, shotID: shot.id)
        rawImageCache[shot.id] = output.image

        projects[projIdx].shots.append(shot)
        projects[projIdx].updatedAt = Date()
        selectedShotID = shot.id
        selectedAnnotationID = nil
        persistActiveProject()

        rebuildSelectedPreview()
        let thumb = updateThumbnail(for: shot, rawImage: output.image)
        reportStatus("已截取 \(output.appName)（\(output.image.width)×\(output.image.height) px）")
        if isHiddenToMenuBar || windowMode == .miniCapture {
            onShotCapturedToast?(shot, thumb)
        }
    }

    // MARK: - Non-Destructive Shot Editing & Undo

    public func selectShot(_ id: UUID?) {
        selectedShotID = id
        selectedAnnotationID = nil
        if activeTool == .crop {
            activeTool = .select
        }
        rebuildSelectedPreview()
    }

    public func recordUndoSnapshot() {
        guard let shot = selectedShot else { return }
        var history = undoHistories[shot.id] ?? ShotUndoHistory()
        history.recordSnapshot(shot)
        undoHistories[shot.id] = history
    }

    public func undo() {
        guard let projIdx = activeProjectIndex,
              let shotIdx = selectedShotIndex else { return }
        let current = projects[projIdx].shots[shotIdx]
        var history = undoHistories[current.id] ?? ShotUndoHistory()
        guard let restored = history.undo(current: current) else { return }
        undoHistories[current.id] = history
        projects[projIdx].shots[shotIdx] = restored
        projects[projIdx].updatedAt = Date()
        selectedAnnotationID = nil
        persistActiveProject()
        rebuildSelectedPreview()
        refreshThumbnailForSelectedShot()
    }

    public func redo() {
        guard let projIdx = activeProjectIndex,
              let shotIdx = selectedShotIndex else { return }
        let current = projects[projIdx].shots[shotIdx]
        var history = undoHistories[current.id] ?? ShotUndoHistory()
        guard let restored = history.redo(current: current) else { return }
        undoHistories[current.id] = history
        projects[projIdx].shots[shotIdx] = restored
        projects[projIdx].updatedAt = Date()
        selectedAnnotationID = nil
        persistActiveProject()
        rebuildSelectedPreview()
        refreshThumbnailForSelectedShot()
    }

    public func mutateSelectedShot(recordUndo: Bool = true, _ transform: (inout Shot) -> Void) {
        guard let projIdx = activeProjectIndex,
              let shotIdx = selectedShotIndex else { return }
        if recordUndo {
            recordUndoSnapshot()
        }
        transform(&projects[projIdx].shots[shotIdx])
        projects[projIdx].updatedAt = Date()
        persistActiveProject()
        rebuildSelectedPreview()
        refreshThumbnailForSelectedShot()
    }

    public func addAnnotation(_ item: AnnotationItem) {
        mutateSelectedShot(recordUndo: true) { shot in
            shot.annotations.append(item)
        }
        selectedAnnotationID = item.id
    }

    public func updateAnnotation(_ item: AnnotationItem, recordUndo: Bool = false) {
        mutateSelectedShot(recordUndo: recordUndo) { shot in
            if let idx = shot.annotations.firstIndex(where: { $0.id == item.id }) {
                shot.annotations[idx] = item
            }
        }
    }

    public func deleteSelectedAnnotation() {
        guard let aid = selectedAnnotationID else { return }
        mutateSelectedShot(recordUndo: true) { shot in
            shot.annotations.removeAll(where: { $0.id == aid })
        }
        selectedAnnotationID = nil
    }

    public func setCursorPosition(_ point: NormalizedPoint, recordUndo: Bool = false) {
        mutateSelectedShot(recordUndo: recordUndo) { shot in
            if var cursor = shot.capturedCursor {
                cursor.currentPosition = point.clampedToUnit
                shot.capturedCursor = cursor
            } else {
                shot.capturedCursor = CapturedCursor(originalPosition: point.clampedToUnit)
            }
        }
    }

    public func resetCursorPosition() {
        mutateSelectedShot(recordUndo: true) { shot in
            if var cursor = shot.capturedCursor {
                cursor.currentPosition = cursor.originalPosition
                shot.capturedCursor = cursor
            }
        }
        reportStatus("已还原到抓拍瞬间的鼠标位置")
    }

    public func setCropRect(_ rect: NormalizedRect?, recordUndo: Bool = true) {
        mutateSelectedShot(recordUndo: recordUndo) { shot in
            if let r = rect?.clampedToUnit, r.width > 0.02, r.height > 0.02 {
                shot.cropRect = r
            } else {
                shot.cropRect = nil
            }
        }
    }

    public func clearCrop() {
        setCropRect(nil, recordUndo: true)
        reportStatus("已清除裁切")
    }

    // MARK: - Style Presets & Batch Sync

    public func selectPreset(_ id: UUID) {
        guard presets.contains(where: { $0.id == id }) else { return }
        activePresetID = id
        if let projIdx = activeProjectIndex {
            projects[projIdx].defaultPresetID = id
            persistActiveProject()
        }
        // Also bind currently selected shot to this preset & clear stale overrides so switching presets gives instant live preview!
        if selectedShot != nil {
            mutateSelectedShot(recordUndo: true) { shot in
                shot.presetID = id
                shot.styleOverride = nil
            }
        } else {
            rebuildSelectedPreview()
        }
    }

    public func mutateActivePreset(_ transform: (inout StylePreset) -> Void) {
        guard let idx = presets.firstIndex(where: { $0.id == activePresetID }) else { return }
        transform(&presets[idx])
        persistPresets()
        // If current shot has a per-shot override for the edited property, clear it so the preset edit reflects immediately
        if let projIdx = activeProjectIndex, let shotIdx = selectedShotIndex {
            if projects[projIdx].shots[shotIdx].presetID == activePresetID {
                projects[projIdx].shots[shotIdx].styleOverride = nil
                persistActiveProject()
            }
        }
        rebuildSelectedPreview()
        refreshThumbnailForSelectedShot()
    }

    public func applyActivePresetToAllShotsInProject() {
        guard let projIdx = activeProjectIndex else { return }
        let pid = activePresetID
        projects[projIdx].defaultPresetID = pid
        for i in projects[projIdx].shots.indices {
            projects[projIdx].shots[i].presetID = pid
            projects[projIdx].shots[i].styleOverride = nil
        }
        projects[projIdx].updatedAt = Date()
        persistActiveProject()
        rebuildSelectedPreview()
        preloadThumbnailsForActiveProject()
        reportStatus("已将「\(activePreset.name)」统一同步到本教程全部 \(projects[projIdx].shots.count) 张截图")
    }

    public func saveCurrentPresetAsNew(name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        var copy = activePreset
        copy.id = UUID()
        copy.name = trimmed
        presets.append(copy)
        activePresetID = copy.id
        persistPresets()
        reportStatus("已另存风格预设「\(trimmed)」")
    }

    public func deleteActivePreset() {
        guard presets.count > 1 else {
            reportError("至少需要保留一个风格预设。")
            return
        }
        let removingID = activePresetID
        presets.removeAll(where: { $0.id == removingID })
        activePresetID = presets[0].id
        persistPresets()
        rebuildSelectedPreview()
    }

    // MARK: - Project & Shot Gallery Management

    public func selectProject(_ id: UUID) {
        guard let proj = projects.first(where: { $0.id == id }) else { return }
        activeProjectID = id
        if presets.contains(where: { $0.id == proj.defaultPresetID }) {
            activePresetID = proj.defaultPresetID
        }
        selectedShotID = proj.shots.last?.id
        selectedAnnotationID = nil
        rebuildSelectedPreview()
        preloadThumbnailsForActiveProject()
    }

    public func createProject(name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let title = trimmed.isEmpty ? "新建教程 \(projects.count + 1)" : trimmed
        let project = TutorialProject(name: title, defaultPresetID: activePresetID)
        projects.insert(project, at: 0)
        activeProjectID = project.id
        selectedShotID = nil
        selectedAnnotationID = nil
        persistActiveProject()
        rebuildSelectedPreview()
        reportStatus("已新建教程图集「\(title)」")
    }

    public func renameActiveProject(_ newName: String) {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let idx = activeProjectIndex else { return }
        projects[idx].name = trimmed
        projects[idx].updatedAt = Date()
        persistActiveProject()
    }

    public func deleteShot(id: UUID) {
        guard let projIdx = activeProjectIndex,
              let shotIdx = projects[projIdx].shots.firstIndex(where: { $0.id == id }) else { return }
        let projID = projects[projIdx].id
        projects[projIdx].shots.remove(at: shotIdx)
        projects[projIdx].updatedAt = Date()
        store.deleteRawImage(projectID: projID, shotID: id)
        rawImageCache.removeValue(forKey: id)
        thumbnailCache.removeValue(forKey: id)
        undoHistories.removeValue(forKey: id)
        persistActiveProject()

        if selectedShotID == id {
            let remaining = projects[projIdx].shots
            selectedShotID = remaining.isEmpty ? nil : remaining[min(shotIdx, remaining.count - 1)].id
            selectedAnnotationID = nil
            rebuildSelectedPreview()
        }
    }

    public func moveShot(id: UUID, direction: Int) {
        guard let projIdx = activeProjectIndex,
              let idx = projects[projIdx].shots.firstIndex(where: { $0.id == id }) else { return }
        let target = idx + direction
        guard target >= 0, target < projects[projIdx].shots.count else { return }
        projects[projIdx].shots.swapAt(idx, target)
        projects[projIdx].updatedAt = Date()
        persistActiveProject()
    }

    public func renameShot(id: UUID, newTitle: String) {
        guard let projIdx = activeProjectIndex,
              let idx = projects[projIdx].shots.firstIndex(where: { $0.id == id }) else { return }
        let trimmed = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        projects[projIdx].shots[idx].title = trimmed
        projects[projIdx].updatedAt = Date()
        persistActiveProject()
    }

    // MARK: - Clipboard & Export

    public func copyShotToClipboard(_ shot: Shot? = nil) {
        guard let targetShot = shot ?? selectedShot,
              let project = activeProject,
              let raw = loadRawImageCached(projectID: project.id, shotID: targetShot.id) else {
            reportError("当前没有可复制的截图。")
            return
        }
        let preset = presets.first(where: { $0.id == targetShot.presetID }) ?? activePreset
        do {
            let rendered = try renderEngine.render(rawImage: raw, shot: targetShot, preset: preset)
            let pngData = try renderEngine.encode(rendered.image, format: .png)
            let pb = NSPasteboard.general
            pb.clearContents()
            pb.setData(pngData, forType: .png)
            let nsImage = NSImage(cgImage: rendered.image, size: NSSize(width: rendered.image.width, height: rendered.image.height))
            pb.writeObjects([nsImage])
            reportStatus("已复制 PNG 到剪贴板（\(rendered.image.width)×\(rendered.image.height) px）")
        } catch {
            reportError("复制失败：\(error.localizedDescription)")
        }
    }

    public func exportSelectedShotWithPanel() {
        guard let shot = selectedShot,
              let project = activeProject,
              let raw = loadRawImageCached(projectID: project.id, shotID: shot.id) else {
            reportError("请先选择一张截图。")
            return
        }
        let preset = presets.first(where: { $0.id == shot.presetID }) ?? activePreset
        let spec = shot.effectiveExportSpec(using: preset)
        let index = selectedShotIndex ?? 0
        let suggested = WorkspaceStore.formattedExportFilename(
            template: spec.filenameTemplate,
            index: index,
            shot: shot,
            format: spec.format
        )

        let panel = NSSavePanel()
        panel.nameFieldStringValue = suggested
        panel.allowedContentTypes = [spec.format == .png ? .png : .jpeg]
        panel.canCreateDirectories = true
        panel.title = "导出当前教程截图"

        if panel.runModal() == .OK, let url = panel.url {
            do {
                try renderEngine.exportToURL(rawImage: raw, shot: shot, preset: preset, destinationURL: url)
                reportStatus("已导出：\(url.lastPathComponent)")
            } catch {
                reportError("导出失败：\(error.localizedDescription)")
            }
        }
    }

    public func batchExportProjectWithPanel() {
        guard let project = activeProject, !project.shots.isEmpty else {
            reportError("当前教程图集里还没有截图。")
            return
        }

        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.prompt = "导出到此文件夹"
        panel.title = "批量导出「\(project.name)」全部 \(project.shots.count) 张截图"

        if panel.runModal() == .OK, let dirURL = panel.url {
            var exportedCount = 0
            for (index, shot) in project.shots.enumerated() {
                guard let raw = loadRawImageCached(projectID: project.id, shotID: shot.id) else { continue }
                let preset = presets.first(where: { $0.id == shot.presetID }) ?? activePreset
                let spec = shot.effectiveExportSpec(using: preset)
                let filename = WorkspaceStore.formattedExportFilename(
                    template: spec.filenameTemplate,
                    index: index,
                    shot: shot,
                    format: spec.format
                )
                let destURL = dirURL.appendingPathComponent(filename)
                do {
                    try renderEngine.exportToURL(rawImage: raw, shot: shot, preset: preset, destinationURL: destURL)
                    exportedCount += 1
                } catch {
                    reportError("导出 \(filename) 失败：\(error.localizedDescription)")
                    return
                }
            }
            reportStatus("批量导出完成：共 \(exportedCount) 张图片 -> \(dirURL.lastPathComponent)")
            NSWorkspace.shared.activateFileViewerSelecting([dirURL])
        }
    }

    // MARK: - Preview & Thumbnail Rendering

    public func loadRawImageCached(projectID: UUID, shotID: UUID) -> CGImage? {
        if let cached = rawImageCache[shotID] {
            return cached
        }
        if let loaded = try? store.loadRawImage(projectID: projectID, shotID: shotID) {
            rawImageCache[shotID] = loaded
            return loaded
        }
        return nil
    }

    public func rebuildSelectedPreview() {
        guard let project = activeProject,
              let shot = selectedShot,
              let raw = loadRawImageCached(projectID: project.id, shotID: shot.id) else {
            renderedResult = nil
            uncroppedRawPreview = nil
            previewVersion += 1
            return
        }
        uncroppedRawPreview = raw
        let preset = presets.first(where: { $0.id == shot.presetID }) ?? activePreset
        do {
            renderedResult = try renderEngine.render(rawImage: raw, shot: shot, preset: preset)
        } catch {
            renderedResult = nil
            reportError(error.localizedDescription)
        }
        previewVersion += 1
    }

    private func preloadThumbnailsForActiveProject() {
        guard let project = activeProject else { return }
        for shot in project.shots {
            if let raw = loadRawImageCached(projectID: project.id, shotID: shot.id) {
                _ = updateThumbnail(for: shot, rawImage: raw)
            }
        }
    }

    private func refreshThumbnailForSelectedShot() {
        guard let project = activeProject,
              let shot = selectedShot,
              let raw = loadRawImageCached(projectID: project.id, shotID: shot.id) else { return }
        _ = updateThumbnail(for: shot, rawImage: raw)
    }

    @discardableResult
    private func updateThumbnail(for shot: Shot, rawImage: CGImage) -> NSImage? {
        let preset = presets.first(where: { $0.id == shot.presetID }) ?? activePreset
        guard let result = try? renderEngine.render(
            rawImage: rawImage,
            shot: shot,
            preset: preset,
            overrideScaleMode: .fixedWidth(360)
        ) else {
            return nil
        }
        let img = NSImage(
            cgImage: result.image,
            size: NSSize(width: result.image.width, height: result.image.height)
        )
        thumbnailCache[shot.id] = img
        return img
    }

    // MARK: - Persistence & Feedback Helpers

    private func persistActiveProject() {
        guard let project = activeProject else { return }
        try? store.saveProject(project)
    }

    private func persistPresets() {
        try? store.savePresets(presets)
    }

    public func reportStatus(_ message: String, duration: Double = 3.2) {
        errorMessage = nil
        statusMessage = message
        statusDismissTask?.cancel()
        statusDismissTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(duration))
            guard !Task.isCancelled else { return }
            self?.statusMessage = nil
        }
    }

    public func reportError(_ message: String) {
        statusMessage = nil
        errorMessage = message
    }

    public func clearMessages() {
        statusMessage = nil
        errorMessage = nil
    }
}
