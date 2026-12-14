import AppKit
import ApplicationServices
import CoreGraphics
import Foundation
@preconcurrency import ScreenCaptureKit

public struct CapturableWindowInfo: Identifiable, Codable, Equatable, Hashable, Sendable {
    public let id: CGWindowID
    public let pid: pid_t
    public let appName: String
    public let bundleIdentifier: String?
    public let title: String
    /// Window frame in Quartz/AX top-left global screen coordinates.
    public let frame: CGRect
    public let isOnScreen: Bool

    public init(
        id: CGWindowID,
        pid: pid_t,
        appName: String,
        bundleIdentifier: String? = nil,
        title: String,
        frame: CGRect,
        isOnScreen: Bool = true
    ) {
        self.id = id
        self.pid = pid
        self.appName = appName
        self.bundleIdentifier = bundleIdentifier
        self.title = title
        self.frame = frame
        self.isOnScreen = isOnScreen
    }

    public var displayLabel: String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty || trimmed == appName {
            return appName
        }
        return "\(appName) — \(trimmed)"
    }
}

public struct WindowResizeResult: Sendable {
    public let requestedFrame: CGRect
    public let actualFrame: CGRect
    public let previousFrame: CGRect?
    public let didHitAppConstraint: Bool
    public let message: String

    public init(
        requestedFrame: CGRect,
        actualFrame: CGRect,
        previousFrame: CGRect? = nil,
        didHitAppConstraint: Bool,
        message: String
    ) {
        self.requestedFrame = requestedFrame
        self.actualFrame = actualFrame
        self.previousFrame = previousFrame
        self.didHitAppConstraint = didHitAppConstraint
        self.message = message
    }
}

public enum WindowManagerError: Error, LocalizedError {
    case accessibilityPermissionDenied
    case targetWindowElementNotFound(String)
    case noSavedOriginalFrame
    case failedToApplyResize(String)

    public var errorDescription: String? {
        switch self {
        case .accessibilityPermissionDenied:
            return "需要「辅助功能」权限才能自动调整其他应用窗口的比例和尺寸。请在系统设置中授权 TutorShot。"
        case let .targetWindowElementNotFound(name):
            return "未找到「\(name)」的可调整窗口（可能已关闭或最小化）。"
        case .noSavedOriginalFrame:
            return "该窗口尚未记录原始尺寸，无需还原。"
        case let .failedToApplyResize(name):
            return "「\(name)」拒绝了窗口尺寸调整（可能处于全屏或固定尺寸状态）。"
        }
    }
}

@MainActor
public final class WindowManager {
    private var originalFrames: [CGWindowID: CGRect] = [:]

    private static let excludedAppNames: Set<String> = [
        "Window Server",
        "Control Center",
        "Dock",
        "Notification Center",
        "Spotlight",
        "Wallpaper",
        "SystemUIServer"
    ]

    public init() {}

    public func canRestore(windowID: CGWindowID) -> Bool {
        originalFrames[windowID] != nil
    }

    public func listWindows(excludingOwnPID: Bool = true) async -> [CapturableWindowInfo] {
        let ownPID = ProcessInfo.processInfo.processIdentifier

        // Prefer ScreenCaptureKit list when Screen Recording permission is available
        if CGPreflightScreenCaptureAccess(),
           let content = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true) {
            let results: [CapturableWindowInfo] = content.windows.compactMap { win in
                guard win.windowLayer == 0 else { return nil }
                guard let app = win.owningApplication else { return nil }
                if excludingOwnPID && app.processID == ownPID { return nil }
                if Self.excludedAppNames.contains(app.applicationName) { return nil }
                guard win.frame.width >= 140, win.frame.height >= 100 else { return nil }
                return CapturableWindowInfo(
                    id: win.windowID,
                    pid: app.processID,
                    appName: app.applicationName,
                    bundleIdentifier: app.bundleIdentifier,
                    title: win.title ?? "",
                    frame: win.frame,
                    isOnScreen: win.isOnScreen
                )
            }
            if !results.isEmpty {
                return deduplicatedAndSorted(results)
            }
        }

        // Fallback via CGWindowList so window enumeration & resizing still works before Screen Recording is granted
        return listWindowsViaCGWindowList(excludingOwnPID: excludingOwnPID)
    }

    private func listWindowsViaCGWindowList(excludingOwnPID: Bool) -> [CapturableWindowInfo] {
        let ownPID = ProcessInfo.processInfo.processIdentifier
        guard let infoList = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
            return []
        }

        var results: [CapturableWindowInfo] = []
        for dict in infoList {
            guard let layer = dict[kCGWindowLayer as String] as? Int, layer == 0 else { continue }
            guard let pid = dict[kCGWindowOwnerPID as String] as? pid_t else { continue }
            if excludingOwnPID && pid == ownPID { continue }
            guard let windowID = dict[kCGWindowNumber as String] as? CGWindowID else { continue }
            guard let appName = dict[kCGWindowOwnerName as String] as? String else { continue }
            if Self.excludedAppNames.contains(appName) { continue }

            guard let boundsDict = dict[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: boundsDict) else {
                continue
            }
            guard frame.width >= 140, frame.height >= 100 else { continue }
            let title = (dict[kCGWindowName as String] as? String) ?? ""
            let bundleID = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier

            results.append(
                CapturableWindowInfo(
                    id: windowID,
                    pid: pid,
                    appName: appName,
                    bundleIdentifier: bundleID,
                    title: title,
                    frame: frame,
                    isOnScreen: true
                )
            )
        }
        return deduplicatedAndSorted(results)
    }

    private func deduplicatedAndSorted(_ list: [CapturableWindowInfo]) -> [CapturableWindowInfo] {
        var seen = Set<CGWindowID>()
        var unique: [CapturableWindowInfo] = []
        for item in list where !seen.contains(item.id) {
            seen.insert(item.id)
            unique.append(item)
        }
        return unique.sorted { a, b in
            if a.appName != b.appName {
                return a.appName.localizedCaseInsensitiveCompare(b.appName) == .orderedAscending
            }
            return (a.frame.width * a.frame.height) > (b.frame.width * b.frame.height)
        }
    }

    public func activateWindow(_ window: CapturableWindowInfo) {
        NSRunningApplication(processIdentifier: window.pid)?.activate(options: [])
    }

    public func resizeWindow(
        _ window: CapturableWindowInfo,
        spec: WindowSizeSpec,
        reserveRightWidth: CGFloat = 0
    ) async throws -> WindowResizeResult {
        guard AXIsProcessTrusted() else {
            throw WindowManagerError.accessibilityPermissionDenied
        }

        let axElement = try findAXWindow(matching: window)
        let currentFrame = readAXFrame(axElement) ?? window.frame

        if originalFrames[window.id] == nil {
            originalFrames[window.id] = currentFrame
        }

        let visibleQuartz = visibleScreenQuartzFrame(containing: currentFrame)
        let targetFrame = ScreenGeometry.solveTargetWindowFrame(
            currentFrame: currentFrame,
            visibleFrame: visibleQuartz,
            spec: spec,
            reserveRightWidth: reserveRightWidth
        )

        let result = try await applyFrame(targetFrame, to: axElement, appName: window.appName, specLabel: spec.displayName)
        return WindowResizeResult(
            requestedFrame: result.requestedFrame,
            actualFrame: result.actualFrame,
            previousFrame: currentFrame,
            didHitAppConstraint: result.didHitAppConstraint,
            message: result.message
        )
    }

    public func restoreWindow(_ window: CapturableWindowInfo) async throws -> WindowResizeResult {
        guard let original = originalFrames[window.id] else {
            throw WindowManagerError.noSavedOriginalFrame
        }
        let result = try await restoreWindow(window, to: original)
        originalFrames.removeValue(forKey: window.id)
        return result
    }

    public func restoreWindow(_ window: CapturableWindowInfo, to originalFrame: CGRect) async throws -> WindowResizeResult {
        guard AXIsProcessTrusted() else {
            throw WindowManagerError.accessibilityPermissionDenied
        }
        let axElement = try findAXWindow(matching: window)
        let currentFrame = readAXFrame(axElement) ?? window.frame
        let result = try await applyFrame(originalFrame, to: axElement, appName: window.appName, specLabel: "原始尺寸")
        return WindowResizeResult(
            requestedFrame: result.requestedFrame,
            actualFrame: result.actualFrame,
            previousFrame: currentFrame,
            didHitAppConstraint: result.didHitAppConstraint,
            message: result.message
        )
    }

    private func applyFrame(
        _ targetFrame: CGRect,
        to axElement: AXUIElement,
        appName: String,
        specLabel: String
    ) async throws -> WindowResizeResult {
        // Move first so screen bounds don't clamp expansion, then resize, then confirm position.
        var pos = targetFrame.origin
        var size = targetFrame.size

        if let posVal = AXValueCreate(.cgPoint, &pos) {
            AXUIElementSetAttributeValue(axElement, kAXPositionAttribute as CFString, posVal)
        }
        if let sizeVal = AXValueCreate(.cgSize, &size) {
            let err = AXUIElementSetAttributeValue(axElement, kAXSizeAttribute as CFString, sizeVal)
            if err != .success && err != .attributeUnsupported {
                // Retry once after slight delay for Electron/Chromium windows
                try? await Task.sleep(for: .milliseconds(60))
                AXUIElementSetAttributeValue(axElement, kAXSizeAttribute as CFString, sizeVal)
            }
        }
        if let posVal = AXValueCreate(.cgPoint, &pos) {
            AXUIElementSetAttributeValue(axElement, kAXPositionAttribute as CFString, posVal)
        }

        try? await Task.sleep(for: .milliseconds(160))

        let actual = readAXFrame(axElement) ?? targetFrame
        let deltaW = abs(actual.width - targetFrame.width)
        let deltaH = abs(actual.height - targetFrame.height)
        let constrained = deltaW > 8 || deltaH > 8

        let actualText = "\(Int(actual.width.rounded()))×\(Int(actual.height.rounded()))"
        let msg: String
        if constrained {
            msg = "\(appName) 存在最小/固定尺寸限制，实际调整为 \(actualText)（目标 \(specLabel)）"
        } else {
            msg = "已将 \(appName) 调整为 \(actualText)（\(specLabel)）"
        }

        return WindowResizeResult(
            requestedFrame: targetFrame,
            actualFrame: actual,
            didHitAppConstraint: constrained,
            message: msg
        )
    }

    private func findAXWindow(matching window: CapturableWindowInfo) throws -> AXUIElement {
        let appElement = AXUIElementCreateApplication(window.pid)
        var windowsObj: CFTypeRef?
        let status = AXUIElementCopyAttributeValue(appElement, kAXWindowsAttribute as CFString, &windowsObj)
        guard status == .success, let axWindows = windowsObj as? [AXUIElement], !axWindows.isEmpty else {
            throw WindowManagerError.targetWindowElementNotFound(window.displayLabel)
        }

        // Score candidates by frame proximity + title match so we reliably pick the exact window without private APIs
        var bestElement: AXUIElement?
        var bestScore = Double.greatestFiniteMagnitude

        for candidate in axWindows {
            let frame = readAXFrame(candidate)
            let title = readAXTitle(candidate) ?? ""
            var score = 0.0

            if let f = frame {
                score += Double(abs(f.minX - window.frame.minX) + abs(f.minY - window.frame.minY))
                score += Double(abs(f.width - window.frame.width) + abs(f.height - window.frame.height))
            } else {
                score += 10_000
            }
            if !window.title.isEmpty && title == window.title {
                score -= 200
            }
            if score < bestScore {
                bestScore = score
                bestElement = candidate
            }
        }

        guard let matched = bestElement else {
            throw WindowManagerError.targetWindowElementNotFound(window.displayLabel)
        }
        return matched
    }

    private func readAXFrame(_ element: AXUIElement) -> CGRect? {
        var posRef: CFTypeRef?
        var sizeRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXPositionAttribute as CFString, &posRef) == .success,
              AXUIElementCopyAttributeValue(element, kAXSizeAttribute as CFString, &sizeRef) == .success,
              let posVal = posRef,
              let sizeVal = sizeRef else {
            return nil
        }
        var point = CGPoint.zero
        var size = CGSize.zero
        guard CFGetTypeID(posVal) == AXValueGetTypeID(),
              CFGetTypeID(sizeVal) == AXValueGetTypeID(),
              AXValueGetValue(posVal as! AXValue, .cgPoint, &point),
              AXValueGetValue(sizeVal as! AXValue, .cgSize, &size) else {
            return nil
        }
        return CGRect(origin: point, size: size)
    }

    private func readAXTitle(_ element: AXUIElement) -> String? {
        var titleRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXTitleAttribute as CFString, &titleRef) == .success else {
            return nil
        }
        return titleRef as? String
    }

    private func visibleScreenQuartzFrame(containing quartzRect: CGRect) -> CGRect {
        let screens = NSScreen.screens
        let primaryHeight = screens.first?.frame.height ?? 900
        let center = CGPoint(x: quartzRect.midX, y: quartzRect.midY)

        for screen in screens {
            let fullQuartz = ScreenGeometry.appKitToQuartzRect(screen.frame, primaryScreenHeight: primaryHeight)
            if fullQuartz.contains(center) {
                return ScreenGeometry.appKitToQuartzRect(screen.visibleFrame, primaryScreenHeight: primaryHeight)
            }
        }
        let fallback = NSScreen.main ?? screens.first
        if let fallback {
            return ScreenGeometry.appKitToQuartzRect(fallback.visibleFrame, primaryScreenHeight: primaryHeight)
        }
        return CGRect(x: 0, y: 25, width: 1440, height: 875)
    }
}
