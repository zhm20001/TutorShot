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

        runner.run("AutomationConfig parses ratio strings cleanly") {
            try expect(AutomationConfig.parseRatioSpec("4:3") == .aspectRatio(widthRatio: 4, heightRatio: 3), "4:3 failed")
            try expect(AutomationConfig.parseRatioSpec("16/9") == .aspectRatio(widthRatio: 16, heightRatio: 9), "16/9 failed")
            try expect(AutomationConfig.parseRatioSpec("invalid") == nil, "invalid should return nil")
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
