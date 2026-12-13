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
    /// Interactive controls that users click, toggle, type into, or select.
    /// Ranked ahead of passive content roles so large chat/document trees never crowd out UI buttons.
    public static let interactiveRoles: Set<String> = [
        "AXButton",
        "AXMenuButton",
        "AXPopUpButton",
        "AXCheckBox",
        "AXRadioButton",
        "AXSwitch",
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
        "AXIncrementor",
        "AXColorWell"
    ]

    /// Structural and content roles useful as secondary targets or landmarks.
    public static let contentRoles: Set<String> = [
        "AXCell",
        "AXOutlineRow",
        "AXRow",
        "AXHeading",
        "AXStaticText",
        "AXImage",
        "AXTabGroup"
    ]

    private static let valueBearingRoles: Set<String> = [
        "AXStaticText",
        "AXTextField",
        "AXTextArea",
        "AXSearchField",
        "AXComboBox",
        "AXPopUpButton",
        "AXHeading",
        "AXCheckBox",
        "AXSwitch",
        "AXSlider"
    ]

    private static let labelSynthesizingRoles: Set<String> = [
        "AXButton",
        "AXMenuButton",
        "AXPopUpButton",
        "AXCheckBox",
        "AXRadioButton",
        "AXSwitch",
        "AXTab",
        "AXMenuItem",
        "AXLink",
        "AXRow",
        "AXOutlineRow",
        "AXCell"
    ]

    private static let skippedSubtreeRoles: Set<String> = [
        "AXScrollBar"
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

    /// Returns true if an inspected element represents an interactive control (including React/Electron clickable groups).
    public static func isInteractiveElement(_ item: InspectedUIElement) -> Bool {
        interactiveRoles.contains(item.role) || item.subrole == "AXClickableGroup"
    }

    /// Pure filtering, deduplication, and priority ranking helper so interactive controls always
    /// surface ahead of verbose static text (e.g. chat logs in Electron/WebView apps).
    public static func selectAndRankElements(
        _ candidates: [InspectedUIElement],
        query: String?,
        limit: Int
    ) -> (elements: [InspectedUIElement], truncated: Bool) {
        let clampedLimit = max(1, min(limit, 500))
        let trimmedQuery = query?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let queryTokens: [String] = {
            guard let q = trimmedQuery, !q.isEmpty else { return [] }
            return q.split(whereSeparator: \.isWhitespace).map(String.init)
        }()

        // 1. Filter by query (if provided) and deduplicate identical frames with same role & label.
        var dedupKeys: Set<String> = []
        var filtered: [(index: Int, item: InspectedUIElement, matchScore: Int)] = []

        for (idx, item) in candidates.enumerated() {
            let key = dedupKey(for: item)
            guard dedupKeys.insert(key).inserted else { continue }

            if let q = trimmedQuery, !q.isEmpty {
                guard let score = queryMatchScore(item: item, fullQuery: q, tokens: queryTokens) else {
                    continue
                }
                filtered.append((idx, item, score))
            } else {
                filtered.append((idx, item, 0))
            }
        }

        // 2. Drop inner passive AXStaticText/AXImage duplicates whose label already belongs to
        //    an enclosing interactive control (common in Electron `<button><span>Text</span></button>`).
        let interactiveItems = filtered.map(\.item).filter(isInteractiveElement)
        let cleaned = filtered.filter { entry in
            if isInteractiveElement(entry.item) { return true }
            guard entry.item.role == "AXStaticText" || entry.item.role == "AXImage" else { return true }
            let itemLabel = entry.item.label.lowercased()
            let c = entry.item.center
            return !interactiveItems.contains { parent in
                let r = parent.normalizedRect
                let inside = c.x >= r.x && c.x <= (r.x + r.width) && c.y >= r.y && c.y <= (r.y + r.height)
                guard inside else { return false }
                let parentLabel = parent.label.lowercased()
                return parentLabel == itemLabel || parentLabel.contains(itemLabel)
            }
        }

        // 3. Rank: interactive controls first; within query mode, sort by match quality & conciseness;
        //    within browse mode, keep natural traversal order per tier.
        let sorted = cleaned.sorted { lhs, rhs in
            let lInteractive = isInteractiveElement(lhs.item)
            let rInteractive = isInteractiveElement(rhs.item)
            if lInteractive != rInteractive {
                return lInteractive && !rInteractive
            }
            if lhs.matchScore != rhs.matchScore {
                return lhs.matchScore > rhs.matchScore
            }
            if let q = trimmedQuery, !q.isEmpty {
                let lLen = lhs.item.label.count
                let rLen = rhs.item.label.count
                if lLen != rLen {
                    return lLen < rLen
                }
            }
            return lhs.index < rhs.index
        }

        let truncated = sorted.count > clampedLimit
        let result = Array(sorted.prefix(clampedLimit).map(\.item))
        return (result, truncated)
    }

    /// Async entry point used by LocalAutomationServer: enables Chromium/Electron manual accessibility
    /// lazily and waits briefly (without blocking MainActor) if the target renderer is still populating
    /// its AXWebArea tree on first inspection.
    @MainActor
    public static func inspectWindowAsync(
        _ window: CapturableWindowInfo,
        query: String? = nil,
        maxElements: Int = 200,
        maxDepth: Int = 40,
        maxVisitedNodes: Int = 12_000
    ) async throws -> UIInspectResult {
        guard AXIsProcessTrusted() else {
            throw UIInspectorError.accessibilityPermissionDenied
        }

        let appElement = AXUIElementCreateApplication(window.pid)
        let freshlyEnabled = enableEnhancedAccessibilityIfNeeded(on: appElement)

        var lastScan = try performScan(
            appElement: appElement,
            window: window,
            query: query,
            maxElements: maxElements,
            maxDepth: maxDepth,
            maxVisitedNodes: maxVisitedNodes
        )

        // Electron / Chromium apps build their renderer AXWebArea asynchronously after
        // AXManualAccessibility is toggled on. Retry briefly if the web area hasn't populated yet.
        let retryDelaysMs: [UInt64] = [150, 220, 280]
        var attempt = 0
        while attempt < retryDelaysMs.count,
              shouldRetryForLazyWebTree(scan: lastScan, freshlyEnabled: freshlyEnabled) {
            try? await Task.sleep(for: .milliseconds(retryDelaysMs[attempt]))
            attempt += 1
            lastScan = try performScan(
                appElement: appElement,
                window: window,
                query: query,
                maxElements: maxElements,
                maxDepth: maxDepth,
                maxVisitedNodes: maxVisitedNodes
            )
        }

        return lastScan.result
    }

    @MainActor
    public static func inspectWindow(
        _ window: CapturableWindowInfo,
        query: String? = nil,
        maxElements: Int = 200,
        maxDepth: Int = 40,
        maxVisitedNodes: Int = 12_000
    ) throws -> UIInspectResult {
        guard AXIsProcessTrusted() else {
            throw UIInspectorError.accessibilityPermissionDenied
        }

        let appElement = AXUIElementCreateApplication(window.pid)
        _ = enableEnhancedAccessibilityIfNeeded(on: appElement)

        let scan = try performScan(
            appElement: appElement,
            window: window,
            query: query,
            maxElements: maxElements,
            maxDepth: maxDepth,
            maxVisitedNodes: maxVisitedNodes
        )
        return scan.result
    }

    // MARK: - Internal Scan Engine

    private struct ScanOutput {
        let result: UIInspectResult
        let rawCandidateCount: Int
        let sawWebArea: Bool
        let webAreaChildCount: Int
    }

    private static func shouldRetryForLazyWebTree(scan: ScanOutput, freshlyEnabled: Bool) -> Bool {
        if scan.sawWebArea && scan.webAreaChildCount == 0 {
            return true
        }
        if freshlyEnabled && scan.rawCandidateCount <= 12 {
            return true
        }
        return false
    }

    /// Enables Chromium/Electron (`AXManualAccessibility`) and general WebKit/Qt (`AXEnhancedUserInterface`)
    /// accessibility trees on the target application. Safe no-op on native AppKit/SwiftUI apps.
    /// Returns `true` if at least one attribute was newly activated.
    private static func enableEnhancedAccessibilityIfNeeded(on appElement: AXUIElement) -> Bool {
        var newlyEnabled = false
        for attr in ["AXManualAccessibility", "AXEnhancedUserInterface"] as [CFString] {
            if readBool(appElement, attribute: attr) == true {
                continue
            }
            if AXUIElementSetAttributeValue(appElement, attr, kCFBooleanTrue) == .success {
                newlyEnabled = true
            }
        }
        return newlyEnabled
    }

    private static func performScan(
        appElement: AXUIElement,
        window: CapturableWindowInfo,
        query: String?,
        maxElements: Int,
        maxDepth: Int,
        maxVisitedNodes: Int
    ) throws -> ScanOutput {
        var windowsObj: CFTypeRef?
        let status = AXUIElementCopyAttributeValue(appElement, kAXWindowsAttribute as CFString, &windowsObj)
        guard status == .success, let axWindows = windowsObj as? [AXUIElement], !axWindows.isEmpty else {
            throw UIInspectorError.windowNotFound(window.displayLabel)
        }

        let targetAXWindow = bestMatchingWindow(axWindows, target: window)
        let actualWindowFrame = readFrame(targetAXWindow) ?? window.frame

        var candidates: [InspectedUIElement] = []
        var visitedNodes = 0
        var visitTruncated = false
        var sawWebArea = false
        var webAreaChildCount = 0

        func walk(_ element: AXUIElement, depth: Int) {
            guard depth <= maxDepth else { return }
            if visitedNodes >= maxVisitedNodes {
                visitTruncated = true
                return
            }
            visitedNodes += 1

            let role = readString(element, attribute: kAXRoleAttribute as CFString) ?? ""
            if depth > 0, skippedSubtreeRoles.contains(role) {
                return
            }

            let children = readChildren(element)
            if role == "AXWebArea" {
                sawWebArea = true
                webAreaChildCount += children.count
            }

            if depth > 0, let frame = readFrame(element),
               let normRect = normalizeElementFrame(frame, withinWindowFrame: actualWindowFrame) {
                if let inspected = buildInspectedElement(
                    element: element,
                    role: role,
                    frame: frame,
                    normRect: normRect,
                    children: children
                ) {
                    candidates.append(inspected)
                }
            }

            for child in children {
                if visitedNodes >= maxVisitedNodes {
                    visitTruncated = true
                    return
                }
                walk(child, depth: depth + 1)
            }
        }

        walk(targetAXWindow, depth: 0)

        let ranked = selectAndRankElements(candidates, query: query, limit: maxElements)
        let result = UIInspectResult(
            windowID: window.id,
            appName: window.appName,
            windowTitle: window.title,
            windowFrame: actualWindowFrame,
            elements: ranked.elements,
            truncated: ranked.truncated || visitTruncated
        )
        return ScanOutput(
            result: result,
            rawCandidateCount: candidates.count,
            sawWebArea: sawWebArea,
            webAreaChildCount: webAreaChildCount
        )
    }

    private static func buildInspectedElement(
        element: AXUIElement,
        role: String,
        frame: CGRect,
        normRect: NormalizedRect,
        children: [AXUIElement]
    ) -> InspectedUIElement? {
        let isStandardInteractive = interactiveRoles.contains(role)
        let isStandardContent = contentRoles.contains(role)

        var effectiveSubrole = readString(element, attribute: kAXSubroleAttribute as CFString)

        // Support React / Electron clickable <div onClick> controls exposed as compact AXGroups
        if !isStandardInteractive && !isStandardContent {
            guard role == "AXGroup" else { return nil }
            let area = normRect.width * normRect.height
            guard area <= 0.08, frame.width <= 520, frame.height <= 80 else { return nil }
            guard supportsPressAction(element) else { return nil }
            effectiveSubrole = effectiveSubrole ?? "AXClickableGroup"
        }

        var title = cleanOptional(readString(element, attribute: kAXTitleAttribute as CFString))
        let directDesc = cleanOptional(readString(element, attribute: kAXDescriptionAttribute as CFString))
        let helpText = cleanOptional(readString(element, attribute: kAXHelpAttribute as CFString))
        let desc = directDesc ?? helpText

        let directIdent = cleanOptional(readString(element, attribute: kAXIdentifierAttribute as CFString))
        let domIdent = cleanOptional(readString(element, attribute: "AXDOMIdentifier" as CFString))
        let ident = directIdent ?? domIdent

        let val: String? = valueBearingRoles.contains(role)
            ? cleanOptional(readString(element, attribute: kAXValueAttribute as CFString), maxLength: 80)
            : nil

        // Synthesize button/link/tab/clickable-group labels from nested AXStaticText children
        // when Chromium/React omits AXTitle on the outer interactive wrapper.
        if title == nil, (labelSynthesizingRoles.contains(role) || effectiveSubrole == "AXClickableGroup") {
            title = cleanOptional(synthesizeDescendantText(from: children, maxDepth: 3, maxNodes: 10))
        }

        // Skip unlabeled generic images/text/clickable groups with zero semantic metadata
        let hasIdentity = (title != nil || desc != nil || ident != nil || val != nil)
        if (role == "AXImage" || role == "AXStaticText" || effectiveSubrole == "AXClickableGroup") && !hasIdentity {
            return nil
        }

        return InspectedUIElement(
            role: role,
            subrole: effectiveSubrole,
            title: title,
            description: desc,
            identifier: ident,
            valuePreview: val,
            frame: frame,
            normalizedRect: normRect
        )
    }

    private static func synthesizeDescendantText(
        from initialChildren: [AXUIElement],
        maxDepth: Int,
        maxNodes: Int
    ) -> String? {
        var collected: [String] = []
        var visited = 0

        func scan(_ nodes: [AXUIElement], depth: Int) {
            guard depth <= maxDepth, visited < maxNodes, collected.count < 3 else { return }
            for node in nodes {
                guard visited < maxNodes, collected.count < 3 else { return }
                visited += 1
                let role = readString(node, attribute: kAXRoleAttribute as CFString) ?? ""
                if role == "AXStaticText" {
                    if let text = cleanOptional(readString(node, attribute: kAXValueAttribute as CFString), maxLength: 50)
                        ?? cleanOptional(readString(node, attribute: kAXTitleAttribute as CFString), maxLength: 50) {
                        if !collected.contains(text) {
                            collected.append(text)
                        }
                    }
                } else if depth < maxDepth {
                    let sub = readChildren(node)
                    if !sub.isEmpty {
                        scan(sub, depth: depth + 1)
                    }
                }
            }
        }

        scan(initialChildren, depth: 1)
        guard !collected.isEmpty else { return nil }
        return collected.joined(separator: " ")
    }

    private static func queryMatchScore(
        item: InspectedUIElement,
        fullQuery: String,
        tokens: [String]
    ) -> Int? {
        let primaryFields = [item.title, item.description, item.valuePreview, item.identifier]
            .compactMap { $0?.lowercased() }
        let metaFields = [item.role.lowercased(), (item.subrole ?? "").lowercased()]
        let haystack = (primaryFields + metaFields).joined(separator: " ")

        let exactPhrase = haystack.contains(fullQuery)
        let allTokens = !tokens.isEmpty && tokens.allSatisfy { haystack.contains($0) }
        guard exactPhrase || allTokens else { return nil }

        let primaryLabel = item.label.lowercased()
        if primaryLabel == fullQuery { return 100 }
        if primaryFields.contains(fullQuery) { return 95 }
        if primaryLabel.hasPrefix(fullQuery) { return 85 }
        if primaryFields.contains(where: { $0.contains(fullQuery) }) { return 75 }
        if exactPhrase { return 60 }
        return 45
    }

    private static func dedupKey(for item: InspectedUIElement) -> String {
        let rx = Int((item.frame.origin.x / 2).rounded())
        let ry = Int((item.frame.origin.y / 2).rounded())
        let rw = Int((item.frame.size.width / 2).rounded())
        let rh = Int((item.frame.size.height / 2).rounded())
        return "\(item.role)|\(item.subrole ?? "")|\(item.label.lowercased())|\(rx),\(ry),\(rw),\(rh)"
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

    private static func readChildren(_ element: AXUIElement) -> [AXUIElement] {
        var childrenObj: CFTypeRef?
        if AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &childrenObj) == .success,
           let children = childrenObj as? [AXUIElement], !children.isEmpty {
            return children
        }
        var visibleObj: CFTypeRef?
        if AXUIElementCopyAttributeValue(element, kAXVisibleChildrenAttribute as CFString, &visibleObj) == .success,
           let visible = visibleObj as? [AXUIElement], !visible.isEmpty {
            return visible
        }
        return []
    }

    private static func supportsPressAction(_ element: AXUIElement) -> Bool {
        var actionsRef: CFArray?
        guard AXUIElementCopyActionNames(element, &actionsRef) == .success,
              let actions = actionsRef as? [String] else {
            return false
        }
        return actions.contains(kAXPressAction as String)
    }

    private static func readBool(_ element: AXUIElement, attribute: CFString) -> Bool? {
        var ref: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute, &ref) == .success else { return nil }
        return ref as? Bool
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
