import CoreGraphics
import Foundation
import TutorShotCore

struct TestRunner {
    private var passed = 0
    private var failed = 0

    mutating func run(_ name: String, _ body: () throws -> Void) {
        do {
            try body()
            passed += 1
            print("  PASS: \(name)")
        } catch {
            failed += 1
            print("  FAIL: \(name) -> \(error)")
        }
    }

    @MainActor
    mutating func runAsync(_ name: String, _ body: @MainActor () async throws -> Void) async {
        do {
            try await body()
            passed += 1
            print("  PASS: \(name)")
        } catch {
            failed += 1
            print("  FAIL: \(name) -> \(error)")
        }
    }

    func finish() -> Int32 {
        print("\nSummary: \(passed) passed, \(failed) failed")
        return failed == 0 ? 0 : 1
    }
}

struct AssertionFailure: Error, CustomStringConvertible {
    let message: String
    var description: String { message }
}

func expect(_ condition: @autoclosure () -> Bool, _ message: String, file: StaticString = #file, line: UInt = #line) throws {
    if !condition() {
        throw AssertionFailure(message: "\(file):\(line) - \(message)")
    }
}

@main
struct CoreTestMain {
    @MainActor
    static func main() async {
        var runner = TestRunner()
        print("Running TutorShotCoreTests...")

        runner.run("ColorRGBA round-trips hex values accurately") {
            let color = ColorRGBA(hex: "#EF4444")
            try expect(color.hexString == "#EF4444", "expected #EF4444, got \(color.hexString)")
            try expect(abs(color.r - (0xEF / 255.0)) < 0.001, "red mismatch")
            try expect(abs(color.g - (0x44 / 255.0)) < 0.001, "green mismatch")
            try expect(abs(color.b - (0x44 / 255.0)) < 0.001, "blue mismatch")
        }

        runner.run("4:3 window aspect ratio solver keeps exact ratio and stays inside visible screen") {
            let visible = CGRect(x: 0, y: 25, width: 1512, height: 920)
            let current = CGRect(x: 100, y: 100, width: 1200, height: 700)
            let solved = ScreenGeometry.solveTargetWindowFrame(
                currentFrame: current,
                visibleFrame: visible,
                spec: .aspectRatio(widthRatio: 4, heightRatio: 3)
            )
            let ratio = solved.width / solved.height
            try expect(abs(ratio - (4.0 / 3.0)) < 0.01, "ratio \(ratio) != 4:3")
            try expect(solved.minX >= visible.minX && solved.maxX <= visible.maxX, "x out of bounds")
            try expect(solved.minY >= visible.minY && solved.maxY <= visible.maxY, "y out of bounds")
        }

        runner.run("4:3 solver shrinks proportionally when height would exceed screen") {
            let visible = CGRect(x: 0, y: 25, width: 1440, height: 700)
            let current = CGRect(x: 50, y: 50, width: 1400, height: 600)
            let solved = ScreenGeometry.solveTargetWindowFrame(
                currentFrame: current,
                visibleFrame: visible,
                spec: .aspectRatio(widthRatio: 4, heightRatio: 3)
            )
            let ratio = solved.width / solved.height
            try expect(abs(ratio - (4.0 / 3.0)) < 0.01, "ratio \(ratio) != 4:3")
            try expect(solved.height <= visible.height - 24, "height exceeded visible frame")
            try expect(solved.maxY <= visible.maxY, "maxY exceeded visible frame")
        }

        runner.run("4:3 solver respects reserved right width for mini capture panel") {
            let visible = CGRect(x: 0, y: 25, width: 1512, height: 920)
            let current = CGRect(x: 1100, y: 80, width: 1000, height: 800)
            let solved = ScreenGeometry.solveTargetWindowFrame(
                currentFrame: current,
                visibleFrame: visible,
                spec: .aspectRatio(widthRatio: 4, heightRatio: 3),
                reserveRightWidth: 320
            )
            try expect(solved.maxX <= visible.maxX - 320, "overlapped right panel area")
            try expect(abs((solved.width / solved.height) - (4.0 / 3.0)) < 0.01, "ratio not preserved")
        }

        runner.run("fixedSize(1440, 1080) preserves exact 4:3 on small 2x Retina screens and stays exact on large screens") {
            // 14-inch MacBook Pro visibleFrame (~1512x870) cannot fit 1080pt height -> must shrink proportionally in 4:3
            let macbookVisible = CGRect(x: 0, y: 38, width: 1512, height: 870)
            let current = CGRect(x: 80, y: 80, width: 1300, height: 800)
            let shrunk = ScreenGeometry.solveTargetWindowFrame(
                currentFrame: current,
                visibleFrame: macbookVisible,
                spec: .fixedSize(width: 1440, height: 1080)
            )
            let shrunkRatio = shrunk.width / shrunk.height
            try expect(abs(shrunkRatio - (4.0 / 3.0)) < 0.01, "small screen fixedSize ratio distorted: \(shrunk.width)x\(shrunk.height) (ratio \(shrunkRatio))")
            try expect(shrunk.height <= macbookVisible.height - 24, "height \(shrunk.height) exceeded usable height")
            try expect(shrunk.width <= macbookVisible.width - 24, "width \(shrunk.width) exceeded usable width")
            try expect(shrunk.minX >= macbookVisible.minX && shrunk.maxX <= macbookVisible.maxX, "x out of bounds")
            try expect(shrunk.minY >= macbookVisible.minY && shrunk.maxY <= macbookVisible.maxY, "y out of bounds")

            // Also verify when mini capture panel reserves 316pt on the right of a 14" screen
            let shrunkWithMini = ScreenGeometry.solveTargetWindowFrame(
                currentFrame: current,
                visibleFrame: macbookVisible,
                spec: .fixedSize(width: 1440, height: 1080),
                reserveRightWidth: 316
            )
            let miniRatio = shrunkWithMini.width / shrunkWithMini.height
            try expect(abs(miniRatio - (4.0 / 3.0)) < 0.01, "small screen + mini panel ratio distorted: \(shrunkWithMini.width)x\(shrunkWithMini.height)")
            try expect(shrunkWithMini.maxX <= macbookVisible.maxX - 316, "overlapped mini panel")

            // 1x 3440x1440 ultrawide visibleFrame fits 1440x1080 exactly
            let ultrawideVisible = CGRect(x: 0, y: 25, width: 3440, height: 1350)
            let exact = ScreenGeometry.solveTargetWindowFrame(
                currentFrame: current,
                visibleFrame: ultrawideVisible,
                spec: .fixedSize(width: 1440, height: 1080)
            )
            try expect(exact.width == 1440 && exact.height == 1080, "expected exact 1440x1080, got \(exact.width)x\(exact.height)")
        }

        runner.run("ExportScaleMode Codable stays backward-compatible with legacy JSON and round-trips maxWidth") {
            let dec = JSONDecoder()
            let orig = try dec.decode(ExportScaleMode.self, from: Data(#"{"original":{}}"#.utf8))
            let log1x = try dec.decode(ExportScaleMode.self, from: Data(#"{"logical1x":{}}"#.utf8))
            let fixed = try dec.decode(ExportScaleMode.self, from: Data(#"{"fixedWidth":{"_0":1600}}"#.utf8))
            try expect(orig == .original, "legacy original decode failed")
            try expect(log1x == .logical1x, "legacy logical1x decode failed")
            try expect(fixed == .fixedWidth(1600), "legacy fixedWidth decode failed")

            let encoded = try JSONEncoder().encode(ExportScaleMode.maxWidth(1440))
            let decodedMax = try dec.decode(ExportScaleMode.self, from: encoded)
            try expect(decodedMax == .maxWidth(1440), "maxWidth round-trip failed")
            try expect(decodedMax.targetWidthPx == 1440, "targetWidthPx mismatch")
        }

        runner.run("AppKit <-> Quartz coordinate conversion round-trips cleanly") {
            let primaryH: CGFloat = 982
            let quartz = CGRect(x: 120, y: 60, width: 800, height: 600)
            let appKit = ScreenGeometry.quartzToAppKitRect(quartz, primaryScreenHeight: primaryH)
            let back = ScreenGeometry.appKitToQuartzRect(appKit, primaryScreenHeight: primaryH)
            try expect(back == quartz, "round-trip mismatch: \(back)")
        }

        runner.run("Normalized cursor coordinates map accurately across crop and scaling") {
            let crop = NormalizedRect(x: 0.25, y: 0.25, width: 0.5, height: 0.5)
            let rawCenter = NormalizedPoint(x: 0.5, y: 0.5)
            let pixel = ScreenGeometry.rawNormalizedToContentPixel(
                rawCenter,
                cropRect: crop,
                contentSize: CGSize(width: 800, height: 600)
            )
            try expect(abs(pixel.x - 400) < 0.001 && abs(pixel.y - 300) < 0.001, "pixel mismatch \(pixel)")
            let roundTrip = ScreenGeometry.contentPixelToRawNormalized(
                pixel,
                cropRect: crop,
                contentSize: CGSize(width: 800, height: 600)
            )
            try expect(abs(roundTrip.x - 0.5) < 0.0001 && abs(roundTrip.y - 0.5) < 0.0001, "roundTrip mismatch")
        }

        runner.run("Hit-testing identifies arrow endpoints and rectangle corners") {
            let rectItem = AnnotationItem.rectangle(rect: NormalizedRect(x: 0.2, y: 0.2, width: 0.4, height: 0.4))
            let contentSize = CGSize(width: 1000, height: 1000)

            let cornerHit = ScreenGeometry.hitTest(
                annotation: rectItem,
                at: CGPoint(x: 200, y: 200),
                cropRect: nil,
                contentSize: contentSize,
                scaleFactor: 1.0
            )
            try expect(cornerHit == .topLeft, "expected .topLeft")

            let bodyHit = ScreenGeometry.hitTest(
                annotation: rectItem,
                at: CGPoint(x: 400, y: 400),
                cropRect: nil,
                contentSize: contentSize,
                scaleFactor: 1.0
            )
            try expect(bodyHit == .body, "expected .body")

            let arrow = AnnotationItem.arrow(
                start: NormalizedPoint(x: 0.1, y: 0.1),
                end: NormalizedPoint(x: 0.5, y: 0.1)
            )
            let endHit = ScreenGeometry.hitTest(
                annotation: arrow,
                at: CGPoint(x: 500, y: 100),
                cropRect: nil,
                contentSize: contentSize,
                scaleFactor: 1.0
            )
            try expect(endHit == .arrowEnd, "expected .arrowEnd")
        }

        runner.run("WorkspaceStore persists presets, projects, and lossless raw PNGs") {
            let tempDir = FileManager.default.temporaryDirectory
                .appendingPathComponent("TutorShotTests-\(UUID().uuidString)", isDirectory: true)
            defer { try? FileManager.default.removeItem(at: tempDir) }

            let store = WorkspaceStore(baseDirectory: tempDir)
            let presets = try store.loadPresets()
            try expect(presets.count >= 5, "expected >=5 built-in presets, got \(presets.count)")
            try expect(presets.contains(where: { $0.id == StylePreset.wechatTutorialPresetID }), "missing official WeChat preset")

            var projects = try store.loadProjects(defaultPresetID: presets[0].id)
            try expect(projects.count == 1, "expected 1 initial project")

            let ctx = CGContext(
                data: nil,
                width: 40,
                height: 30,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )!
            ctx.setFillColor(ColorRGBA.tutorialBlue.cgColor)
            ctx.fill(CGRect(x: 0, y: 0, width: 40, height: 30))
            let img = ctx.makeImage()!

            let shot = Shot(
                title: "第一步",
                sourceAppName: "Orca",
                rawPixelWidth: 40,
                rawPixelHeight: 30,
                backingScale: 2.0,
                capturedCursor: CapturedCursor(originalPosition: NormalizedPoint(x: 0.5, y: 0.5)),
                presetID: presets[0].id
            )
            _ = try store.saveRawImage(img, projectID: projects[0].id, shotID: shot.id)
            projects[0].shots.append(shot)
            try store.saveProject(projects[0])

            let reloaded = try store.loadProjects(defaultPresetID: presets[0].id)
            try expect(reloaded[0].shots.count == 1, "expected 1 persisted shot")
            try expect(reloaded[0].shots[0].sourceAppName == "Orca", "app name mismatch")

            let loadedImage = try store.loadRawImage(projectID: projects[0].id, shotID: shot.id)
            try expect(loadedImage.width == 40 && loadedImage.height == 30, "loaded raw dimensions mismatch")
        }

        runner.run("WorkspaceStore.loadPresets incrementally merges new built-in presets without overwriting user edits") {
            let tempDir = FileManager.default.temporaryDirectory
                .appendingPathComponent("TutorShotPresetMerge-\(UUID().uuidString)", isDirectory: true)
            defer { try? FileManager.default.removeItem(at: tempDir) }

            let store = WorkspaceStore(baseDirectory: tempDir)
            // Simulate an older installation that only had the first 4 built-in presets (with user edit) + 1 custom preset
            var legacyBuiltIns = StylePreset.builtInPresets.filter { $0.id != StylePreset.wechatTutorialPresetID }
            legacyBuiltIns[0].name = "我的自定义修改预设"
            legacyBuiltIns[0].frameStyle.borderWidthPx = 4
            let customPreset = StylePreset(name: "用户自建预设", windowSize: .aspectRatio(widthRatio: 1, heightRatio: 1))
            try store.savePresets(legacyBuiltIns + [customPreset])

            let merged = try store.loadPresets()
            try expect(merged.count == legacyBuiltIns.count + 2, "expected legacy + custom + new built-in, got \(merged.count)")
            try expect(merged[0].name == "我的自定义修改预设", "user edit to existing built-in preset was overwritten")
            try expect(merged[0].frameStyle.borderWidthPx == 4, "user border edit was overwritten")
            try expect(merged.contains(where: { $0.id == customPreset.id }), "custom user preset lost")
            try expect(merged.contains(where: { $0.id == StylePreset.wechatTutorialPresetID }), "new WeChat built-in preset was not merged")

            // Reloading again should remain idempotent (no duplicates)
            let reloaded = try store.loadPresets()
            try expect(reloaded.count == merged.count, "second loadPresets should not duplicate presets")
        }

        runner.run("Export filename formatter expands tokens and sanitizes invalid characters") {
            let shot = Shot(
                title: "打开/设置:页面",
                sourceAppName: "Orca",
                rawPixelWidth: 800,
                rawPixelHeight: 600,
                presetID: StylePreset.builtInPresets[0].id
            )
            let name = WorkspaceStore.formattedExportFilename(
                template: "step-{nn}-{app}-{title}",
                index: 2,
                shot: shot,
                format: .png
            )
            try expect(name == "step-03-Orca-打开-设置-页面.png", "got \(name)")
        }

        runner.run("ShotUndoHistory supports undo and redo cleanly") {
            let presetID = StylePreset.builtInPresets[0].id
            let s0 = Shot(title: "Step", sourceAppName: "Orca", rawPixelWidth: 800, rawPixelHeight: 600, presetID: presetID)
            var s1 = s0
            s1.annotations.append(.stepBadge(at: NormalizedPoint(x: 0.3, y: 0.3), number: 1))
            var s2 = s1
            s2.annotations.append(.stepBadge(at: NormalizedPoint(x: 0.6, y: 0.6), number: 2))

            var history = ShotUndoHistory()
            history.recordSnapshot(s0)
            history.recordSnapshot(s1)

            try expect(history.undo(current: s2) == s1, "undo 1 mismatch")
            try expect(history.undo(current: s1) == s0, "undo 2 mismatch")
            try expect(!history.canUndo, "should have no more undo")
            try expect(history.redo(current: s0) == s1, "redo 1 mismatch")
            try expect(history.redo(current: s1) == s2, "redo 2 mismatch")
        }

        RenderEngineTests.register(into: &runner)
        CompositeTests.register(into: &runner)
        ImageImportTests.register(into: &runner)
        await AutomationTests.register(into: &runner)

        exit(runner.finish())
    }
}
