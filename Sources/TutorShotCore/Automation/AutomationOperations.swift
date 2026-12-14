import CoreGraphics
import Foundation

/// Shared, single-source-of-truth domain operations used across the headless CLI engine,
/// the legacy GUI IPC server (`LocalAutomationServer`), and the built-in web editor (`WebEditorAPIHandler`).
public enum AutomationOperations {
    // MARK: - Window Selection

    public static func resolveWindow(
        app: String?,
        windowID: CGWindowID?,
        fallbackWindowID: CGWindowID? = nil,
        in windows: [CapturableWindowInfo]
    ) throws -> CapturableWindowInfo {
        if let wid = windowID, let match = windows.first(where: { $0.id == wid }) {
            return match
        }
        if let appQuery = app?.trimmingCharacters(in: .whitespacesAndNewlines), !appQuery.isEmpty {
            let matches = windows.filter {
                $0.appName.localizedCaseInsensitiveContains(appQuery)
                    || $0.displayLabel.localizedCaseInsensitiveContains(appQuery)
                    || ($0.bundleIdentifier?.localizedCaseInsensitiveContains(appQuery) ?? false)
            }
            if let exactApp = matches.first(where: { $0.appName.localizedCaseInsensitiveCompare(appQuery) == .orderedSame }) {
                return exactApp
            }
            if let exactBundle = matches.first(where: {
                $0.bundleIdentifier?.localizedCaseInsensitiveCompare(appQuery) == .orderedSame
            }) {
                return exactBundle
            }
            if let bundleLastComponent = matches.first(where: {
                $0.bundleIdentifier?.split(separator: ".").last?.caseInsensitiveCompare(appQuery) == .orderedSame
            }) {
                return bundleLastComponent
            }
            if let first = matches.first {
                return first
            }
            throw CaptureServiceError.windowNotFound
        }
        if let fallbackID = fallbackWindowID,
           let match = windows.first(where: { $0.id == fallbackID }) {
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

    // MARK: - Shot Annotation & Style Mutation

    /// Applies all fields of an `.annotate` `AutomationRequest` onto `shot` in place.
    public static func applyAnnotations(
        from req: AutomationRequest,
        to shot: inout Shot,
        preset: StylePreset
    ) {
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
            var frame = override.frameStyle ?? shot.effectiveFrameStyle(using: preset)
            if let bw = req.borderWidthPx { frame.borderWidthPx = max(0, min(64, bw)) }
            if let bc = req.borderColor { frame.borderColor = ColorRGBA(hex: bc) }
            if let pad = req.paddingPx { frame.paddingPx = max(0, min(128, pad)) }
            override.frameStyle = frame
            shot.styleOverride = override
        }

        if req.cursorVisible != nil || req.cursorShape != nil {
            var override = shot.styleOverride ?? ShotStyleOverride()
            var cursor = override.cursorStyle ?? shot.effectiveCursorStyle(using: preset)
            if let vis = req.cursorVisible { cursor.isVisible = vis }
            if let shape = req.cursorShape { cursor.shape = shape }
            override.cursorStyle = cursor
            shot.styleOverride = override
        }
        if let pos = req.cursorPosition {
            if var c = shot.capturedCursor {
                c.currentPosition = pos.clampedToUnit
                c.wasInsideWindow = true
                shot.capturedCursor = c
            } else {
                shot.capturedCursor = CapturedCursor(originalPosition: pos.clampedToUnit, wasInsideWindow: true)
            }
        }

        if req.replaceAnnotations == true {
            shot.annotations.removeAll()
        }

        guard let ops = req.annotations else { return }
        let defaults = preset.annotationDefaults
        var nextBadge = shot.nextStepNumber
        for op in ops {
            let color = op.color.map { ColorRGBA(hex: $0) } ?? defaults.strokeColor
            let lw = op.lineWidth ?? defaults.strokeWidth
            switch op.kind {
            case .rectangle:
                guard var rect = op.rect else { continue }
                if let pad = op.paddingPt, pad > 0 {
                    rect = UIInspector.expandNormalizedRect(
                        rect,
                        paddingPt: pad,
                        windowLogicalWidth: logicalW,
                        windowLogicalHeight: logicalH
                    )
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
                    rect = UIInspector.expandNormalizedRect(
                        rect,
                        paddingPt: pad,
                        windowLogicalWidth: logicalW,
                        windowLogicalHeight: logicalH
                    )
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

    // MARK: - Composite Creation & Styling

    /// Builds a default `CompositeStyle` inheriting border, export format, and target width cap from `preset`.
    public static func makeCompositeStyle(
        layout: CompositeLayoutKind,
        inheriting preset: StylePreset
    ) -> CompositeStyle {
        var style = CompositeStyle(layout: layout)
        style.outerBorderWidthPx = preset.frameStyle.borderWidthPx
        style.outerBorderColor = preset.frameStyle.borderColor
        style.exportSpec.format = preset.exportSpec.format
        style.exportSpec.jpegQuality = preset.exportSpec.jpegQuality
        if let targetWidth = preset.exportSpec.scaleMode.targetWidthPx {
            style.exportSpec.scaleMode = .fixedWidth(targetWidth)
        }
        return style
    }

    /// Applies optional `.stitch` `AutomationRequest` overrides onto `composite` in place.
    public static func applyStitchOptions(
        from req: AutomationRequest,
        to comp: inout CompositeShot
    ) {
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

    // MARK: - Project & Artifact Export

    public static func exportProjectArtifacts(
        project: TutorialProject,
        presets: [StylePreset],
        fallbackPreset: StylePreset,
        outDirPath: String,
        singleShotID: UUID? = nil,
        singleCompositeID: UUID? = nil,
        includeComposites: Bool = true,
        renderEngine: RenderEngine,
        compositeRenderEngine: CompositeRenderEngine,
        rawImageLoader: (UUID) -> CGImage?
    ) throws -> (directory: URL, exported: [ExportedArtifactDTO]) {
        let trimmedDir = outDirPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedDir.isEmpty else {
            throw ExportOperationError.emptyOutputDirectory
        }
        let dirURL = URL(fileURLWithPath: (trimmedDir as NSString).expandingTildeInPath, isDirectory: true)
        try FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)

        let shotsByID = Dictionary(uniqueKeysWithValues: project.shots.map { ($0.id, $0) })
        let presetsByID = Dictionary(uniqueKeysWithValues: presets.map { ($0.id, $0) })
        var rawCache: [UUID: CGImage] = [:]
        func loadRaw(_ shotID: UUID) -> CGImage? {
            if let cached = rawCache[shotID] { return cached }
            guard let img = rawImageLoader(shotID) else { return nil }
            rawCache[shotID] = img
            return img
        }

        var exported: [ExportedArtifactDTO] = []

        func renderAndWriteShot(at idx: Int, shot: Shot) throws {
            guard let raw = loadRaw(shot.id) else {
                throw ExportOperationError.shotNotFound(shot.id)
            }
            let preset = presetsByID[shot.presetID] ?? fallbackPreset
            let spec = shot.effectiveExportSpec(using: preset)
            let fileName = WorkspaceStore.formattedExportFilename(
                template: spec.filenameTemplate,
                index: idx,
                shot: shot,
                format: spec.format
            )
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

        func renderAndWriteComposite(at idx: Int, comp: CompositeShot) throws {
            let spec = comp.style.exportSpec
            let fileName = WorkspaceStore.formattedCompositeExportFilename(
                template: spec.filenameTemplate,
                index: idx,
                composite: comp,
                format: spec.format
            )
            let dest = dirURL.appendingPathComponent(fileName)
            let rendered = try compositeRenderEngine.renderComposite(
                comp,
                shotsByID: shotsByID,
                presetsByID: presetsByID,
                fallbackPreset: fallbackPreset,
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

        if let sid = singleShotID {
            guard let idx = project.shots.firstIndex(where: { $0.id == sid }) else {
                throw ExportOperationError.shotNotFound(sid)
            }
            try renderAndWriteShot(at: idx, shot: project.shots[idx])
        } else if let cid = singleCompositeID {
            guard let idx = project.composites.firstIndex(where: { $0.id == cid }) else {
                throw ExportOperationError.compositeNotFound(cid)
            }
            try renderAndWriteComposite(at: idx, comp: project.composites[idx])
        } else {
            for (idx, shot) in project.shots.enumerated() where loadRaw(shot.id) != nil {
                try renderAndWriteShot(at: idx, shot: shot)
            }
            if includeComposites {
                for (idx, comp) in project.composites.enumerated() {
                    try renderAndWriteComposite(at: idx, comp: comp)
                }
            }
        }

        return (dirURL, exported)
    }
}

public enum ExportOperationError: Error, LocalizedError {
    case emptyOutputDirectory
    case shotNotFound(UUID)
    case compositeNotFound(UUID)

    public var errorDescription: String? {
        switch self {
        case .emptyOutputDirectory:
            return "请提供 --out 导出目录路径。"
        case let .shotNotFound(id):
            return "找不到指定截图：\(id.uuidString)"
        case let .compositeNotFound(id):
            return "找不到指定步骤拼图：\(id.uuidString)"
        }
    }
}
