import AppKit
import SwiftUI
import TutorShotCore

@MainActor
public final class WindowCoordinator: NSObject, NSWindowDelegate, NSMenuDelegate {
    public let state: AppState
    private var mainWindow: NSWindow?
    private var statusItem: NSStatusItem?
    private var savedStudioFrame: CGRect?

    private var countdownPanel: NSPanel?
    private var toastPanel: NSPanel?
    private var toastDismissTask: Task<Void, Never>?
    private var automationServer: LocalAutomationServer?
    private var appActiveObserver: NSObjectProtocol?

    public init(state: AppState) {
        self.state = state
        super.init()
        bindCallbacks()
    }

    private func bindCallbacks() {
        state.onWindowModeChanged = { [weak self] mode in
            self?.applyWindowMode(mode)
        }
        state.onMiniAlwaysOnTopChanged = { [weak self] alwaysOnTop in
            guard let self, self.state.windowMode == .miniCapture else { return }
            self.mainWindow?.level = alwaysOnTop ? .floating : .normal
        }
        state.onHideToMenuBar = { [weak self] in
            self?.mainWindow?.orderOut(nil)
        }
        state.onShowMainWindow = { [weak self] mode in
            guard let self else { return }
            if let mode {
                self.applyWindowMode(mode)
            }
            self.showAndFocusMainWindow()
        }
        state.onCountdownUpdated = { [weak self] remaining in
            self?.updateCountdownHUD(remaining: remaining)
        }
        state.onShotCapturedToast = { [weak self] shot, thumb in
            self?.showCaptureToast(shot: shot, thumbnail: thumb)
        }
    }

    public func start() {
        setupStatusBarItem()
        createMainWindow()
        showAndFocusMainWindow()
        state.startGlobalHotKeys()
        let ipcServer = LocalAutomationServer(state: state)
        ipcServer.start()
        self.automationServer = ipcServer
        appActiveObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.state.reloadWorkspaceFromDiskIfNeeded(force: false)
            }
        }
        Task {
            await state.refreshWindows()
        }
    }

    public func cleanupBeforeTerminate() {
        if let observer = appActiveObserver {
            NotificationCenter.default.removeObserver(observer)
            appActiveObserver = nil
        }
        automationServer?.stop()
        automationServer = nil
        toastDismissTask?.cancel()
        countdownPanel?.close()
        toastPanel?.close()
        if let item = statusItem {
            NSStatusBar.system.removeStatusItem(item)
            statusItem = nil
        }
        state.shutdown()
    }

    // MARK: - Main Window Lifecycle

    private func createMainWindow() {
        let rootView = RootContentView(state: state)
        let hosting = NSHostingController(rootView: rootView)

        let screenVisible = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame
            ?? CGRect(x: 0, y: 0, width: 1440, height: 875)
        let initialW = min(1320, screenVisible.width - 80)
        let initialH = min(820, screenVisible.height - 80)
        let initialRect = CGRect(
            x: screenVisible.midX - initialW / 2,
            y: screenVisible.midY - initialH / 2,
            width: initialW,
            height: initialH
        )
        savedStudioFrame = initialRect

        let window = NSWindow(
            contentRect: initialRect,
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = "TutorShot — 教程截图工坊"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = false
        window.contentViewController = hosting
        window.minSize = NSSize(width: 960, height: 620)
        window.delegate = self
        window.isReleasedWhenClosed = false
        window.collectionBehavior = [.fullScreenAuxiliary]
        self.mainWindow = window
    }

    public func showAndFocusMainWindow() {
        guard let window = mainWindow else { return }
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    private func applyWindowMode(_ mode: WorkspaceWindowMode) {
        guard let window = mainWindow else { return }

        switch mode {
        case .miniCapture:
            if window.frame.width > 500 {
                savedStudioFrame = window.frame
            }
            let visible = (window.screen ?? NSScreen.main ?? NSScreen.screens.first)?.visibleFrame
                ?? CGRect(x: 0, y: 0, width: 1440, height: 875)
            let miniFrame = ScreenGeometry.miniCaptureWindowAppKitFrame(
                visibleAppKitFrame: visible,
                width: 300,
                height: 550,
                margin: 14
            )
            window.minSize = NSSize(width: 276, height: 420)
            window.maxSize = NSSize(width: 380, height: visible.height)
            window.level = state.miniAlwaysOnTop ? .floating : .normal
            window.setFrame(miniFrame, display: true, animate: true)

        case .studio:
            window.level = .normal
            window.minSize = NSSize(width: 960, height: 620)
            window.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
            let targetFrame: CGRect
            if let saved = savedStudioFrame {
                targetFrame = saved
            } else {
                let visible = (window.screen ?? NSScreen.main ?? NSScreen.screens.first)?.visibleFrame
                    ?? CGRect(x: 0, y: 0, width: 1440, height: 875)
                let w = min(1320, visible.width - 80)
                let h = min(820, visible.height - 80)
                targetFrame = CGRect(x: visible.midX - w / 2, y: visible.midY - h / 2, width: w, height: h)
            }
            window.setFrame(targetFrame, display: true, animate: true)
        }
    }

    // MARK: - NSWindowDelegate (Close Window Truly Quits App!)

    public func windowDidBecomeKey(_ notification: Notification) {
        state.reloadWorkspaceFromDiskIfNeeded(force: false)
    }

    public func windowShouldClose(_ sender: NSWindow) -> Bool {
        // Explicit "缩到菜单栏" hides via orderOut() without closing.
        // Clicking the red close button (×) truly terminates TutorShot so it NEVER lingers in the menu bar!
        if sender === mainWindow {
            NSApp.terminate(nil)
            return false
        }
        return true
    }

    // MARK: - Menu Bar Status Item

    private func setupStatusBarItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = item.button {
            let img = NSImage(systemSymbolName: "camera.viewfinder", accessibilityDescription: "TutorShot")
            img?.isTemplate = true
            button.image = img
            button.toolTip = "TutorShot 教程截图工坊"
        }
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        self.statusItem = item
    }

    public func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()

        let targetLabel = state.selectedTargetWindow?.displayLabel ?? "未选择目标窗口"
        let header = NSMenuItem(title: "目标：\(targetLabel)", action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)

        let presetLabel = NSMenuItem(title: "预设：\(state.activePreset.name)", action: nil, keyEquivalent: "")
        presetLabel.isEnabled = false
        menu.addItem(presetLabel)

        menu.addItem(.separator())

        let captureItem = NSMenuItem(title: "立即截取目标窗口", action: #selector(menuCaptureNow), keyEquivalent: "s")
        captureItem.keyEquivalentModifierMask = [.command, .option]
        captureItem.target = self
        menu.addItem(captureItem)

        let delayItem = NSMenuItem(title: "延时 \(state.delaySeconds) 秒截取", action: #selector(menuCaptureDelayed), keyEquivalent: "d")
        delayItem.keyEquivalentModifierMask = [.command, .option]
        delayItem.target = self
        menu.addItem(delayItem)

        let resizeItem = NSMenuItem(
            title: "调整窗口为 \(state.activePreset.windowSize.displayName)",
            action: #selector(menuResizeWindow),
            keyEquivalent: "r"
        )
        resizeItem.keyEquivalentModifierMask = [.command, .option]
        resizeItem.target = self
        menu.addItem(resizeItem)

        if state.canRestoreSelectedWindow {
            let restoreItem = NSMenuItem(title: "还原目标窗口原尺寸", action: #selector(menuRestoreWindow), keyEquivalent: "")
            restoreItem.target = self
            menu.addItem(restoreItem)
        }

        menu.addItem(.separator())

        let miniItem = NSMenuItem(title: "右侧迷你抓拍小窗", action: #selector(menuOpenMini), keyEquivalent: "")
        miniItem.target = self
        miniItem.state = (!state.isHiddenToMenuBar && state.windowMode == .miniCapture) ? .on : .off
        menu.addItem(miniItem)

        let studioItem = NSMenuItem(title: "完整编辑工作台", action: #selector(menuOpenStudio), keyEquivalent: "")
        studioItem.target = self
        studioItem.state = (!state.isHiddenToMenuBar && state.windowMode == .studio) ? .on : .off
        menu.addItem(studioItem)

        let hideItem = NSMenuItem(title: "缩到菜单栏（隐藏窗口）", action: #selector(menuHideWindow), keyEquivalent: "")
        hideItem.target = self
        hideItem.state = state.isHiddenToMenuBar ? .on : .off
        menu.addItem(hideItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: "彻底退出 TutorShot", action: #selector(menuQuitApp), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)
    }

    @objc private func menuCaptureNow() {
        Task { await state.captureNow() }
    }

    @objc private func menuCaptureDelayed() {
        state.startDelayedCapture()
    }

    @objc private func menuResizeWindow() {
        Task { await state.resizeTargetWindow() }
    }

    @objc private func menuRestoreWindow() {
        Task { await state.restoreTargetWindow() }
    }

    @objc private func menuOpenMini() {
        state.revealMainWindow(mode: .miniCapture)
    }

    @objc private func menuOpenStudio() {
        state.revealMainWindow(mode: .studio)
    }

    @objc private func menuHideWindow() {
        state.hideToMenuBar()
    }

    @objc private func menuQuitApp() {
        NSApp.terminate(nil)
    }

    // MARK: - Non-Activating Countdown HUD (Never steals focus from hover/menus!)

    private func updateCountdownHUD(remaining: Int?) {
        guard let remaining else {
            countdownPanel?.orderOut(nil)
            countdownPanel = nil
            return
        }

        let hudView = CountdownHUDView(remaining: remaining) { [weak self] in
            self?.state.cancelDelayedCapture()
        }

        if let panel = countdownPanel {
            panel.contentViewController = NSHostingController(rootView: hudView)
            panel.orderFrontRegardless()
            return
        }

        let visible = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame
            ?? CGRect(x: 0, y: 0, width: 1440, height: 875)
        let panelW: CGFloat = 240
        let panelH: CGFloat = 94
        let rect = CGRect(
            x: visible.midX - panelW / 2,
            y: visible.maxY - panelH - 28,
            width: panelW,
            height: panelH
        )

        let panel = NSPanel(
            contentRect: rect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.hidesOnDeactivate = false
        panel.contentViewController = NSHostingController(rootView: hudView)
        panel.orderFrontRegardless()
        self.countdownPanel = panel
    }

    // MARK: - Non-Activating Capture Confirmation Toast

    private func showCaptureToast(shot: Shot, thumbnail: NSImage?) {
        toastDismissTask?.cancel()
        toastPanel?.orderOut(nil)

        let toastView = CaptureToastView(
            shotTitle: shot.title,
            appName: shot.sourceAppName,
            thumbnail: thumbnail,
            onCopy: { [weak self] in
                self?.state.copyShotToClipboard(shot)
                self?.dismissToast()
            },
            onEdit: { [weak self] in
                self?.dismissToast()
                self?.state.selectShot(shot.id)
                self?.state.revealMainWindow(mode: .studio)
            },
            onDismiss: { [weak self] in
                self?.dismissToast()
            }
        )

        let visible = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame
            ?? CGRect(x: 0, y: 0, width: 1440, height: 875)
        let panelW: CGFloat = 310
        let panelH: CGFloat = 86
        let rect = CGRect(
            x: visible.maxX - panelW - 18,
            y: visible.minY + 18,
            width: panelW,
            height: panelH
        )

        let panel = NSPanel(
            contentRect: rect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.hidesOnDeactivate = false
        panel.contentViewController = NSHostingController(rootView: toastView)
        panel.orderFrontRegardless()
        self.toastPanel = panel

        toastDismissTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(4.0))
            guard !Task.isCancelled else { return }
            self?.dismissToast()
        }
    }

    private func dismissToast() {
        toastDismissTask?.cancel()
        toastPanel?.orderOut(nil)
        toastPanel = nil
    }
}

private struct CountdownHUDView: View {
    let remaining: Int
    let onCancel: () -> Void

    var body: some View {
        HStack(spacing: 14) {
            Text("\(remaining)")
                .font(.system(size: 40, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
                .frame(width: 52, height: 52)
                .background(Circle().fill(Color.red.opacity(0.9)))

            VStack(alignment: .leading, spacing: 4) {
                Text("准备抓取目标窗口")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                Text("可悬停鼠标或展开菜单")
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.78))
                Button("取消", action: onCancel)
                    .buttonStyle(.plain)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.orange)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color.black.opacity(0.84))
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(Color.white.opacity(0.16), lineWidth: 1)
                )
        )
    }
}

private struct CaptureToastView: View {
    let shotTitle: String
    let appName: String
    let thumbnail: NSImage?
    let onCopy: () -> Void
    let onEdit: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            if let thumbnail {
                Image(nsImage: thumbnail)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(width: 64, height: 54)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.white.opacity(0.2), lineWidth: 1))
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("已归入图集 · \(shotTitle)")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text(appName)
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.7))
                    .lineLimit(1)
                HStack(spacing: 8) {
                    Button("复制", action: onCopy)
                        .buttonStyle(.borderedProminent)
                        .controlSize(.mini)
                    Button("标注", action: onEdit)
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                }
            }
            Spacer(minLength: 0)
            Button(action: onDismiss) {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.white.opacity(0.6))
            }
            .buttonStyle(.plain)
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color(NSColor.windowBackgroundColor).opacity(0.95))
                .colorScheme(.dark)
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(Color.white.opacity(0.15), lineWidth: 1)
                )
        )
    }
}
