import AppKit
import TutorShotCore

@main
@MainActor
final class TutorShotApplicationDelegate: NSObject, NSApplicationDelegate {
    private var appState: AppState?
    private var coordinator: WindowCoordinator?
    private var pendingOpenURLs: [URL] = []

    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.regular)
        let delegate = TutorShotApplicationDelegate()
        app.delegate = delegate
        app.run()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let state = AppState()
        let coordinator = WindowCoordinator(state: state)
        self.appState = state
        self.coordinator = coordinator

        buildMainMenu()
        coordinator.start()

        if !pendingOpenURLs.isEmpty {
            let urls = pendingOpenURLs
            pendingOpenURLs.removeAll()
            state.revealMainWindow(mode: .studio)
            _ = state.importImages(from: urls)
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        coordinator?.cleanupBeforeTerminate()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            appState?.revealMainWindow()
        }
        return true
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        guard !urls.isEmpty else { return }
        if let state = appState {
            state.revealMainWindow(mode: .studio)
            _ = state.importImages(from: urls)
        } else {
            pendingOpenURLs.append(contentsOf: urls)
        }
    }

    private var isEditingTextField: Bool {
        NSApp.keyWindow?.firstResponder is NSTextView
    }

    private func buildMainMenu() {
        let mainMenu = NSMenu()

        // App menu
        let appMenuItem = NSMenuItem()
        let appMenu = NSMenu(title: "TutorShot")
        appMenu.addItem(withTitle: "关于 TutorShot", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        let hideBarItem = NSMenuItem(title: "缩到右上角菜单栏", action: #selector(actionHideToMenuBar), keyEquivalent: "M")
        hideBarItem.keyEquivalentModifierMask = [.command, .shift]
        appMenu.addItem(hideBarItem)
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "彻底退出 TutorShot", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appMenuItem.submenu = appMenu
        mainMenu.addItem(appMenuItem)

        // Edit menu
        let editMenuItem = NSMenuItem()
        let editMenu = NSMenu(title: "编辑")
        editMenu.addItem(withTitle: "撤销", action: #selector(actionUndo), keyEquivalent: "z")
        let redoItem = NSMenuItem(title: "重做", action: #selector(actionRedo), keyEquivalent: "Z")
        redoItem.keyEquivalentModifierMask = [.command, .shift]
        editMenu.addItem(redoItem)
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "剪切", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "复制（图片或文本）", action: #selector(actionCopySmart), keyEquivalent: "c")
        editMenu.addItem(withTitle: "粘贴", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "全选", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "删除选中标注", action: #selector(actionDeleteAnnotation), keyEquivalent: "\u{8}")
        editMenuItem.submenu = editMenu
        mainMenu.addItem(editMenuItem)

        // Capture menu
        let captureMenuItem = NSMenuItem()
        let captureMenu = NSMenu(title: "抓拍")
        let capNow = NSMenuItem(title: "立即截取目标窗口", action: #selector(actionCaptureNow), keyEquivalent: "s")
        capNow.keyEquivalentModifierMask = [.command, .option]
        captureMenu.addItem(capNow)
        let capDelay = NSMenuItem(title: "延时截取目标窗口", action: #selector(actionCaptureDelayed), keyEquivalent: "d")
        capDelay.keyEquivalentModifierMask = [.command, .option]
        captureMenu.addItem(capDelay)
        let resizeItem = NSMenuItem(title: "调整目标窗口比例", action: #selector(actionResizeTarget), keyEquivalent: "r")
        resizeItem.keyEquivalentModifierMask = [.command, .option]
        captureMenu.addItem(resizeItem)
        captureMenu.addItem(.separator())
        captureMenu.addItem(withTitle: "导入本地图片...", action: #selector(actionImportImages), keyEquivalent: "i")
        captureMenu.addItem(withTitle: "从磁盘刷新图集", action: #selector(actionReloadFromDisk), keyEquivalent: "r")
        captureMenu.addItem(.separator())
        captureMenu.addItem(withTitle: "导出当前截图...", action: #selector(actionExportSingle), keyEquivalent: "e")
        let batchItem = NSMenuItem(title: "批量导出当前教程...", action: #selector(actionExportBatch), keyEquivalent: "E")
        batchItem.keyEquivalentModifierMask = [.command, .shift]
        captureMenu.addItem(batchItem)
        captureMenuItem.submenu = captureMenu
        mainMenu.addItem(captureMenuItem)

        // Window mode menu
        let windowMenuItem = NSMenuItem()
        let windowMenu = NSMenu(title: "窗口")
        windowMenu.addItem(withTitle: "完整编辑工作台", action: #selector(actionStudioMode), keyEquivalent: "1")
        windowMenu.addItem(withTitle: "右侧迷你抓拍小窗", action: #selector(actionMiniMode), keyEquivalent: "2")
        windowMenu.addItem(.separator())
        let hideItem = NSMenuItem(title: "缩到菜单栏", action: #selector(actionHideToMenuBar), keyEquivalent: "M")
        hideItem.keyEquivalentModifierMask = [.command, .shift]
        windowMenu.addItem(hideItem)
        windowMenuItem.submenu = windowMenu
        mainMenu.addItem(windowMenuItem)

        NSApp.mainMenu = mainMenu
    }

    @objc private func actionHideToMenuBar() { appState?.hideToMenuBar() }

    @objc private func actionUndo() {
        if isEditingTextField {
            NSApp.sendAction(Selector(("undo:")), to: nil, from: nil)
        } else {
            appState?.undo()
        }
    }

    @objc private func actionRedo() {
        if isEditingTextField {
            NSApp.sendAction(Selector(("redo:")), to: nil, from: nil)
        } else {
            appState?.redo()
        }
    }

    @objc private func actionCopySmart() {
        if isEditingTextField {
            NSApp.sendAction(#selector(NSText.copy(_:)), to: nil, from: nil)
        } else {
            appState?.copyShotToClipboard()
        }
    }

    @objc private func actionDeleteAnnotation() {
        if isEditingTextField {
            NSApp.sendAction(#selector(NSText.delete(_:)), to: nil, from: nil)
        } else {
            appState?.deleteSelectedAnnotation()
        }
    }

    @objc private func actionCaptureNow() { Task { await appState?.captureNow() } }
    @objc private func actionCaptureDelayed() { appState?.startDelayedCapture() }
    @objc private func actionResizeTarget() { Task { await appState?.resizeTargetWindow() } }
    @objc private func actionImportImages() { appState?.importImagesWithPanel() }
    @objc private func actionReloadFromDisk() { appState?.reloadWorkspaceFromDiskIfNeeded(force: true) }
    @objc private func actionExportSingle() { appState?.exportSelectedShotWithPanel() }
    @objc private func actionExportBatch() { appState?.batchExportProjectWithPanel() }
    @objc private func actionStudioMode() { appState?.revealMainWindow(mode: .studio) }
    @objc private func actionMiniMode() { appState?.revealMainWindow(mode: .miniCapture) }
}
