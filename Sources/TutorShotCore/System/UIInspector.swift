import ApplicationServices
import CoreGraphics
import Foundation

public struct InspectedUIElement: Codable, Equatable, Sendable {
    public let role: String
    public let subrole: String?
    public let title: String?
    public let description: String?
    public let identifier: String?
    public let valuePreview: String?
    public let frame: CGRect
    public let normalizedRect: NormalizedRect
    public let center: NormalizedPoint

    public init(
        role: String,
        subrole: String? = nil,
        title: String? = nil,
        description: String? = nil,
        identifier: String? = nil,
        valuePreview: String? = nil,
        frame: CGRect,
        normalizedRect: NormalizedRect
    ) {
        self.role = role
        self.subrole = subrole
        self.title = title
        self.description = description
        self.identifier = identifier
        self.valuePreview = valuePreview
        self.frame = frame
        self.normalizedRect = normalizedRect
        self.center = normalizedRect.center
    }

    public var label: String {
        for candidate in [title, description, valuePreview, identifier] {
            if let s = candidate?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty {
                return s
            }
        }
        return role
    }
}

public struct UIInspectResult: Codable, Equatable, Sendable {
    public let windowID: CGWindowID
    public let appName: String
    public let windowTitle: String
    public let windowFrame: CGRect
    public let elements: [InspectedUIElement]
    public let truncated: Bool

    public init(
        windowID: CGWindowID,
        appName: String,
        windowTitle: String,
        windowFrame: CGRect,
        elements: [InspectedUIElement],
        truncated: Bool
    ) {
        self.windowID = windowID
        self.appName = appName
        self.windowTitle = windowTitle
        self.windowFrame = windowFrame
        self.elements = elements
        self.truncated = truncated
    }
}

public enum UIInspectorError: Error, LocalizedError {
    case accessibilityPermissionDenied
    case windowNotFound(String)

    public var errorDescription: String? {
        switch self {
        case .accessibilityPermissionDenied:
            return "需要「辅助功能」权限才能读取目标应用窗口内的 UI 控件坐标。"
        case let .windowNotFound(label):
            return "未找到目标应用窗口：\(label)"
        }
    }
}

public enum UIInspector {
    private static let interestingRoles: Set<String> = [
        "AXButton",
        "AXMenuButton",
        "AXPopUpButton",
        "AXCheckBox",
        "AXRadioButton",
        "AXTextField",
        "AXTextArea",
        "AXSearchField",
        "AXComboBox",
        "AXTab",
        "AXMenuItem",
        "AXLink",
        "AXSlider",
        "AXSegmentedControl",
        "AXDisclosureTriangle",
        "AXCell",
        "AXOutlineRow",
        "AXStaticText",
        "AXImage"
    ]

    /// Pure geometry helper: converts a child UI element's Quartz top-left frame into
    /// a normalized `[0, 1]` rect relative to its parent window frame.
    /// Returns `nil` if the element is outside the window, too tiny (<8pt), or covers >92% of the window.
    public static func normalizeElementFrame(
        _ elementFrame: CGRect,
        withinWindowFrame windowFrame: CGRect,
        minDimensionPt: CGFloat = 8,
        maxAreaFraction: Double = 0.92
    ) -> NormalizedRect? {
        guard windowFrame.width > 1, windowFrame.height > 1 else { return nil }
        guard elementFrame.width >= minDimensionPt, elementFrame.height >= minDimensionPt else { return nil }

        let clipped = elementFrame.intersection(windowFrame)
        guard !clipped.isNull, clipped.width >= minDimensionPt, clipped.height >= minDimensionPt else { return nil }

        let norm = NormalizedRect(
            x: Double((clipped.minX - windowFrame.minX) / windowFrame.width),
            y: Double((clipped.minY - windowFrame.minY) / windowFrame.height),
            width: Double(clipped.width / windowFrame.width),
            height: Double(clipped.height / windowFrame.height)
        ).clampedToUnit

        let areaFraction = norm.width * norm.height
        guard areaFraction > 0.00005, areaFraction <= maxAreaFraction else { return nil }
        return norm
    }

    /// Expands a normalized rect by `paddingPt` on all four sides given logical window dimensions.
    public static func expandNormalizedRect(
        _ rect: NormalizedRect,
        paddingPt: Double,
        windowLogicalWidth: Double,
        windowLogicalHeight: Double
    ) -> NormalizedRect {
        guard paddingPt > 0, windowLogicalWidth > 1, windowLogicalHeight > 1 else {
            return rect.clampedToUnit
        }
        let dx = paddingPt / windowLogicalWidth
        let dy = paddingPt / windowLogicalHeight
        return NormalizedRect(
            x: rect.x - dx,
            y: rect.y - dy,
            width: rect.width + dx * 2,
            height: rect.height + dy * 2
        ).clampedToUnit
    }

    @MainActor
    public static func inspectWindow(
        _ window: CapturableWindowInfo,
        query: String? = nil,
        maxElements: Int = 200,
        maxDepth: Int = 12
    ) throws -> UIInspectResult {
        guard AXIsProcessTrusted() else {
            throw UIInspectorError.accessibilityPermissionDenied
        }

        let appElement = AXUIElementCreateApplication(window.pid)
        var windowsObj: CFTypeRef?
        let status = AXUIElementCopyAttributeValue(appElement, kAXWindowsAttribute as CFString, &windowsObj)
        guard status == .success, let axWindows = windowsObj as? [AXUIElement], !axWindows.isEmpty else {
            throw UIInspectorError.windowNotFound(window.displayLabel)
        }

        let targetAXWindow = bestMatchingWindow(axWindows, target: window)
        let actualWindowFrame = readFrame(targetAXWindow) ?? window.frame
        let normalizedQuery = query?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        var collected: [InspectedUIElement] = []
        var truncated = false
        let limit = max(1, min(maxElements, 500))

        func walk(_ element: AXUIElement, depth: Int) {
            guard depth <= maxDepth else { return }
            if collected.count >= limit {
                truncated = true
                return
            }

            let role = readString(element, attribute: kAXRoleAttribute as CFString) ?? ""
            if depth > 0, interestingRoles.contains(role), let frame = readFrame(element),
               let normRect = normalizeElementFrame(frame, withinWindowFrame: actualWindowFrame) {
                let subrole = readString(element, attribute: kAXSubroleAttribute as CFString)
                let title = cleanOptional(readString(element, attribute: kAXTitleAttribute as CFString))
                let desc = cleanOptional(readString(element, attribute: kAXDescriptionAttribute as CFString))
                let ident = cleanOptional(readString(element, attribute: kAXIdentifierAttribute as CFString))
                let val = (role == "AXStaticText" || role == "AXTextField" || role == "AXPopUpButton")
                    ? cleanOptional(readString(element, attribute: kAXValueAttribute as CFString), maxLength: 60)
                    : nil

                // Skip unlabeled generic images/text with zero semantic metadata unless explicitly filtered
                let hasIdentity = (title != nil || desc != nil || ident != nil || val != nil)
                let keepRole = (role != "AXImage" && role != "AXStaticText") || hasIdentity

                if keepRole {
                    let item = InspectedUIElement(
                        role: role,
                        subrole: subrole,
                        title: title,
                        description: desc,
                        identifier: ident,
                        valuePreview: val,
                        frame: frame,
                        normalizedRect: normRect
                    )
                    if let q = normalizedQuery, !q.isEmpty {
                        let haystack = [role, subrole ?? "", title ?? "", desc ?? "", ident ?? "", val ?? ""]
                            .joined(separator: " ")
                            .lowercased()
                        if haystack.contains(q) {
                            collected.append(item)
                        }
                    } else {
                        collected.append(item)
                    }
                }
            }

            guard collected.count < limit else {
                truncated = true
                return
            }

            var childrenObj: CFTypeRef?
            if AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &childrenObj) == .success,
               let children = childrenObj as? [AXUIElement] {
                for child in children {
                    walk(child, depth: depth + 1)
                    if collected.count >= limit {
                        truncated = true
                        return
                    }
                }
            }
        }

        walk(targetAXWindow, depth: 0)

        return UIInspectResult(
            windowID: window.id,
            appName: window.appName,
            windowTitle: window.title,
            windowFrame: actualWindowFrame,
            elements: collected,
            truncated: truncated
        )
    }

    private static func bestMatchingWindow(_ candidates: [AXUIElement], target: CapturableWindowInfo) -> AXUIElement {
        var best = candidates[0]
        var bestScore = Double.greatestFiniteMagnitude
        for win in candidates {
            var score = 0.0
            if let f = readFrame(win) {
                score += Double(abs(f.minX - target.frame.minX) + abs(f.minY - target.frame.minY))
                score += Double(abs(f.width - target.frame.width) + abs(f.height - target.frame.height))
            } else {
                score += 10_000
            }
            if let t = readString(win, attribute: kAXTitleAttribute as CFString), !target.title.isEmpty, t == target.title {
                score -= 200
            }
            if score < bestScore {
                bestScore = score
                best = win
            }
        }
        return best
    }

    private static func readString(_ element: AXUIElement, attribute: CFString) -> String? {
        var ref: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute, &ref) == .success else { return nil }
        return ref as? String
    }

    private static func readFrame(_ element: AXUIElement) -> CGRect? {
        var posRef: CFTypeRef?
        var sizeRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXPositionAttribute as CFString, &posRef) == .success,
              AXUIElementCopyAttributeValue(element, kAXSizeAttribute as CFString, &sizeRef) == .success,
              let posVal = posRef, let sizeVal = sizeRef else {
            return nil
        }
        var pt = CGPoint.zero
        var sz = CGSize.zero
        guard CFGetTypeID(posVal) == AXValueGetTypeID(),
              CFGetTypeID(sizeVal) == AXValueGetTypeID(),
              AXValueGetValue(posVal as! AXValue, .cgPoint, &pt),
              AXValueGetValue(sizeVal as! AXValue, .cgSize, &sz) else {
            return nil
        }
        return CGRect(origin: pt, size: sz)
    }

    private static func cleanOptional(_ raw: String?, maxLength: Int = 80) -> String? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return nil
        }
        if trimmed.count > maxLength {
            return String(trimmed.prefix(maxLength)) + "…"
        }
        return trimmed
    }
}
