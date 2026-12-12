import CoreGraphics
import Foundation
import TutorShotCore

enum CompositeTests {
    static func register(into runner: inout TestRunner) {
        runner.run("CompositeLayoutSolver arranges 3 horizontal tiles with flow arrows and preserves UI scale") {
            let tiles: [(id: UUID, pixelSize: CGSize, backingScale: Double)] = [
                (UUID(), CGSize(width: 200, height: 150), 2.0),
                (UUID(), CGSize(width: 260, height: 180), 2.0),
                (UUID(), CGSize(width: 220, height: 140), 2.0)
            ]
            let style = CompositeStyle(
                layout: .horizontal3,
                alignmentMode: .preserveUIScale,
                gapPx: 20,
                outerPaddingPx: 10,
                showFlowArrows: true,
                showCaptions: false
            )
            let plan = CompositeLayoutSolver.solve(tiles: tiles, style: style)
            try expect(plan.slots.count == 3, "expected 3 slots")
            try expect(plan.arrows.count == 2, "expected 2 horizontal arrows, got \(plan.arrows.count)")
            // All 3 slots share same cell height = maxH (180), while each image keeps exact original UI pixel size!
            try expect(plan.slots[0].cellRect.height == 180, "slot 0 cell height should match maxH 180")
            try expect(plan.slots[0].imageDrawRect.size == CGSize(width: 200, height: 150), "slot 0 image should preserve UI scale")
            try expect(plan.slots[2].imageDrawRect.size == CGSize(width: 220, height: 140), "slot 2 image should preserve UI scale")
            // Horizontal progression strictly increasing
            try expect(plan.slots[1].cellRect.minX > plan.slots[0].cellRect.maxX, "slot 1 should be right of slot 0")
            try expect(plan.slots[2].cellRect.minX > plan.slots[1].cellRect.maxX, "slot 2 should be right of slot 1")
        }

        runner.run("CompositeLayoutSolver arranges 2x2 grid with equal cells and row arrows") {
            let tiles: [(id: UUID, pixelSize: CGSize, backingScale: Double)] = (0..<4).map { _ in
                (UUID(), CGSize(width: 240, height: 180), 2.0)
            }
            let style = CompositeStyle(
                layout: .grid2x2,
                alignmentMode: .uniformGridContain,
                gapPx: 16,
                outerPaddingPx: 12,
                showFlowArrows: true,
                showCaptions: true
            )
            let plan = CompositeLayoutSolver.solve(tiles: tiles, style: style)
            try expect(plan.slots.count == 4, "expected 4 slots")
            try expect(plan.arrows.count == 2, "expected 2 intra-row arrows in 2x2 grid")
            // Top row same Y, bottom row below top row + captions
            try expect(plan.slots[0].cellRect.minY == plan.slots[1].cellRect.minY, "top row Y mismatch")
            try expect(plan.slots[2].cellRect.minY == plan.slots[3].cellRect.minY, "bottom row Y mismatch")
            try expect(plan.slots[2].cellRect.minY > (plan.slots[0].captionRect?.maxY ?? 0), "bottom row overlapped top caption")
        }

        runner.run("CompositeLayoutSolver aligns Hero Left + 2 Right top and bottom edges exactly") {
            let tiles: [(id: UUID, pixelSize: CGSize, backingScale: Double)] = [
                (UUID(), CGSize(width: 800, height: 600), 2.0),
                (UUID(), CGSize(width: 300, height: 200), 2.0),
                (UUID(), CGSize(width: 300, height: 200), 2.0)
            ]
            let style = CompositeStyle(
                layout: .heroLeft2Right,
                alignmentMode: .equalEdgeFit,
                gapPx: 20,
                outerPaddingPx: 12,
                showFlowArrows: true,
                showCaptions: false
            )
            let plan = CompositeLayoutSolver.solve(tiles: tiles, style: style)
            try expect(plan.slots.count == 3, "expected 3 slots")
            try expect(plan.slots[0].cellRect.minY == plan.slots[1].cellRect.minY, "hero top should match right-top")
            try expect(plan.slots[0].cellRect.maxY == plan.slots[2].cellRect.maxY, "hero bottom should match right-bottom")
            try expect(plan.arrows.count == 2, "expected 1 horizontal hero arrow + 1 vertical step arrow")
        }

        runner.run("CompositeLayoutSolver aligns Hero Top + 3 Bottom left and right edges") {
            let tiles: [(id: UUID, pixelSize: CGSize, backingScale: Double)] = [
                (UUID(), CGSize(width: 900, height: 600), 2.0),
                (UUID(), CGSize(width: 240, height: 180), 2.0),
                (UUID(), CGSize(width: 240, height: 180), 2.0),
                (UUID(), CGSize(width: 240, height: 180), 2.0)
            ]
            let style = CompositeStyle(
                layout: .heroTop3Bottom,
                alignmentMode: .equalEdgeFit,
                gapPx: 18,
                outerPaddingPx: 12,
                showFlowArrows: true,
                showCaptions: false
            )
            let plan = CompositeLayoutSolver.solve(tiles: tiles, style: style)
            try expect(plan.slots.count == 4, "expected 4 slots")
            try expect(plan.slots[1].cellRect.minY == plan.slots[3].cellRect.minY, "bottom row should align")
            try expect(plan.slots[1].cellRect.minY > plan.slots[0].cellRect.maxY, "bottom row should sit under hero")
        }

        runner.run("CompositeRenderEngine renders opaque 3-step horizontal composite with exact 2px outer border and fixedWidth scaling") {
            let tileImages = [
                makeSolid(width: 200, height: 150, color: .tutorialBlue),
                makeSolid(width: 200, height: 150, color: .tutorialGreen),
                makeSolid(width: 200, height: 150, color: .tutorialOrange)
            ]
            let composite = CompositeShot(
                title: "三步操作",
                tiles: [
                    CompositeTile(shotID: UUID(), caption: "1. 打开菜单"),
                    CompositeTile(shotID: UUID(), caption: "2. 勾选设置"),
                    CompositeTile(shotID: UUID(), caption: "3. 点击确认")
                ],
                style: CompositeStyle(
                    layout: .horizontal3,
                    alignmentMode: .equalEdgeFit,
                    gapPx: 16,
                    outerPaddingPx: 10,
                    canvasBackgroundColor: .pureWhite,
                    cellBorderWidthPx: 1,
                    outerBorderWidthPx: 2,
                    outerBorderColor: ColorRGBA(hex: "#0000FF"),
                    showFlowArrows: true,
                    badgeStyle: .stepPill,
                    showCaptions: true,
                    exportSpec: ExportSpec(format: .png, scaleMode: .fixedWidth(900))
                )
            )
            let inputs = zip(composite.tiles, tileImages).map {
                CompositeTileInput(tile: $0.0, image: $0.1, backingScale: 2.0)
            }

            let engine = CompositeRenderEngine()
            let output = try engine.render(composite: composite, inputs: inputs)
            // Content scaled to fixedWidth 900 + 2px outer border on each side = 904
            try expect(output.width == 904, "expected output width 904, got \(output.width)")

            let cornerPx = sampleRGBA(output, x: 0, y: 0)
            try expect(cornerPx.a == 255 && cornerPx.b > 240 && cornerPx.r < 15, "outer 2px border should be opaque blue, got \(cornerPx)")
        }

        runner.run("Legacy TutorialProject JSON without composites/lockedCropRect decodes cleanly") {
            let legacyJSON = """
            {
              "createdAt": "2026-12-11T12:00:00Z",
              "defaultPresetID": "11111111-1111-4111-8111-111111111101",
              "id": "22222222-2222-4222-8222-222222222201",
              "name": "旧版教程项目",
              "shots": [],
              "updatedAt": "2026-12-11T12:00:00Z"
            }
            """.data(using: .utf8)!

            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            let decoded = try decoder.decode(TutorialProject.self, from: legacyJSON)
            try expect(decoded.name == "旧版教程项目", "name mismatch")
            try expect(decoded.composites.isEmpty, "expected empty composites")
            try expect(decoded.lockedCropRect == nil, "expected nil lockedCropRect")
        }
    }

    private static func makeSolid(width: Int, height: Int, color: ColorRGBA) -> CGImage {
        let ctx = CGContext(
            data: nil, width: width, height: height,
            bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        ctx.setFillColor(color.cgColor)
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return ctx.makeImage()!
    }

    private static func sampleRGBA(_ image: CGImage, x: Int, y: Int) -> (r: UInt8, g: UInt8, b: UInt8, a: UInt8) {
        var pixel: [UInt8] = [0, 0, 0, 0]
        let ctx = CGContext(
            data: &pixel, width: 1, height: 1,
            bitsPerComponent: 8, bytesPerRow: 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        if let single = image.cropping(to: CGRect(x: x, y: y, width: 1, height: 1)) {
            ctx.draw(single, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        }
        return (pixel[0], pixel[1], pixel[2], pixel[3])
    }
}
