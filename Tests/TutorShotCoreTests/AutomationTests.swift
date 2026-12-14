import CoreGraphics
import Foundation
import TutorShotCore

enum AutomationTests {
    static func register(into runner: inout TestRunner) {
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
    }
}
