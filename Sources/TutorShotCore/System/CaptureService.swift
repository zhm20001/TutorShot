import AppKit
import CoreGraphics
import Foundation
@preconcurrency import ScreenCaptureKit

public struct CaptureOutput: Sendable {
    public let image: CGImage
    public let backingScale: Double
    public let capturedCursor: CapturedCursor
    public let windowFrame: CGRect
    public let appName: String
    public let windowTitle: String

    public init(
        image: CGImage,
        backingScale: Double,
        capturedCursor: CapturedCursor,
        windowFrame: CGRect,
        appName: String,
        windowTitle: String
    ) {
        self.image = image
        self.backingScale = backingScale
        self.capturedCursor = capturedCursor
        self.windowFrame = windowFrame
        self.appName = appName
        self.windowTitle = windowTitle
    }
}

public enum CaptureServiceError: Error, LocalizedError {
    case screenRecordingPermissionDenied
    case windowNotFound
    case displayNotFound
    case captureFailed(String)

    public var errorDescription: String? {
        switch self {
        case .screenRecordingPermissionDenied:
            return "需要「屏幕录制」权限才能无阴影抓取目标窗口。请在系统设置 -> 隐私与安全性 -> 录屏与系统录音中允许 TutorShot。"
        case .windowNotFound:
            return "找不到目标应用窗口（可能已关闭、最小化或切换到了其他空间）。请刷新窗口列表后重试。"
        case .displayNotFound:
            return "无法定位目标窗口所在的显示器。"
        case let .captureFailed(reason):
            return "截图失败：\(reason)"
        }
    }
}

@MainActor
public final class CaptureService {
    public init() {}

    /// Captures a single isolated window (with zero macOS shadow & hidden OS cursor),
    /// while recording the exact normalized cursor coordinates at shutter instant.
    public func captureWindow(
        windowID: CGWindowID,
        includeAppPopups: Bool = false
    ) async throws -> CaptureOutput {
        // Record exact mouse position IMMEDIATELY at shutter time (AppKit bottom-left screen coords)
        let mouseAppKit = NSEvent.mouseLocation
        let screens = NSScreen.screens
        let primaryScreenHeight = screens.first?.frame.height ?? 900
        let mouseQuartz = ScreenGeometry.appKitToQuartzPoint(mouseAppKit, primaryScreenHeight: primaryScreenHeight)

        let content: SCShareableContent
        do {
            content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        } catch {
            if !CGPreflightScreenCaptureAccess() {
                throw CaptureServiceError.screenRecordingPermissionDenied
            }
            throw CaptureServiceError.captureFailed(error.localizedDescription)
        }

        guard let scWindow = content.windows.first(where: { $0.windowID == windowID }) else {
            throw CaptureServiceError.windowNotFound
        }

        let windowFrame = scWindow.frame
        let scale = backingScale(forQuartzRect: windowFrame, screens: screens, primaryScreenHeight: primaryScreenHeight)
        let cursorRel = ScreenGeometry.windowRelativeNormalizedPoint(
            quartzCursorPoint: mouseQuartz,
            quartzWindowFrame: windowFrame
        )
        let capturedCursor = CapturedCursor(
            originalPosition: cursorRel.point,
            currentPosition: cursorRel.point,
            wasInsideWindow: cursorRel.isInside
        )

        let config = SCStreamConfiguration()
        config.showsCursor = false
        config.scalesToFit = false
        config.pixelFormat = kCVPixelFormatType_32BGRA
        config.width = max(1, Int((windowFrame.width * scale).rounded()))
        config.height = max(1, Int((windowFrame.height * scale).rounded()))

        let filter: SCContentFilter
        if includeAppPopups,
           let owningApp = scWindow.owningApplication,
           let display = matchingDisplay(forQuartzRect: windowFrame, displays: content.displays) {
            // Captures target app + its open dropdown menus/tooltips while still excluding desktop & other apps
            filter = SCContentFilter(display: display, including: [owningApp], exceptingWindows: [])
            config.ignoreShadowsDisplay = true
            let localSourceRect = CGRect(
                x: windowFrame.minX - display.frame.minX,
                y: windowFrame.minY - display.frame.minY,
                width: windowFrame.width,
                height: windowFrame.height
            ).intersection(CGRect(origin: .zero, size: display.frame.size))
            if !localSourceRect.isEmpty {
                config.sourceRect = localSourceRect
                config.width = max(1, Int((localSourceRect.width * scale).rounded()))
                config.height = max(1, Int((localSourceRect.height * scale).rounded()))
            }
        } else {
            // Pure isolated single-window capture: zero desktop clutter, zero overlapping windows, zero drop shadow!
            filter = SCContentFilter(desktopIndependentWindow: scWindow)
            config.ignoreShadowsSingleWindow = true
        }

        let cgImage: CGImage
        do {
            cgImage = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
        } catch {
            throw CaptureServiceError.captureFailed(error.localizedDescription)
        }

        return CaptureOutput(
            image: cgImage,
            backingScale: Double(scale),
            capturedCursor: capturedCursor,
            windowFrame: windowFrame,
            appName: scWindow.owningApplication?.applicationName ?? "应用",
            windowTitle: scWindow.title ?? ""
        )
    }

    private func backingScale(
        forQuartzRect rect: CGRect,
        screens: [NSScreen],
        primaryScreenHeight: CGFloat
    ) -> CGFloat {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        for screen in screens {
            let screenQuartz = ScreenGeometry.appKitToQuartzRect(screen.frame, primaryScreenHeight: primaryScreenHeight)
            if screenQuartz.contains(center) {
                return max(1.0, screen.backingScaleFactor)
            }
        }
        return max(1.0, NSScreen.main?.backingScaleFactor ?? 2.0)
    }

    private func matchingDisplay(forQuartzRect rect: CGRect, displays: [SCDisplay]) -> SCDisplay? {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        if let direct = displays.first(where: { $0.frame.contains(center) }) {
            return direct
        }
        return displays.max { a, b in
            let ia = a.frame.intersection(rect)
            let ib = b.frame.intersection(rect)
            let areaA = ia.isNull ? 0 : ia.width * ia.height
            let areaB = ib.isNull ? 0 : ib.width * ib.height
            return areaA < areaB
        }
    }
}
