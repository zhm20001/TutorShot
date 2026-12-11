import SwiftUI
import TutorShotCore

public struct StudioWorkbenchView: View {
    @Bindable public var state: AppState

    public init(state: AppState) {
        self.state = state
    }

    public var body: some View {
        VStack(spacing: 0) {
            topToolbar
            Divider()

            if !state.permissionStatus.allGranted {
                PermissionBannerView(
                    status: state.permissionStatus,
                    compact: false,
                    onRefresh: { state.refreshPermissions() }
                )
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                Divider()
            }

            HSplitView {
                ShotGallerySidebar(state: state)
                    .frame(minWidth: 190, idealWidth: 218, maxWidth: 270)

                canvasColumn
                    .frame(minWidth: 480, maxWidth: .infinity, maxHeight: .infinity)

                InspectorPanelView(state: state)
                    .frame(minWidth: 280, idealWidth: 306, maxWidth: 360)
            }
        }
        .background(Color(NSColor.windowBackgroundColor))
        .onAppear {
            Task { await state.refreshWindows() }
        }
    }

    // MARK: - Top Toolbar

    private var topToolbar: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Spacer().frame(width: 64) // macOS traffic lights zone

                // Target window picker + refresh
                HStack(spacing: 4) {
                    Picker("", selection: Binding(
                        get: { state.selectedWindowID ?? 0 },
                        set: { newID in state.selectedWindowID = newID == 0 ? nil : newID }
                    )) {
                        if state.availableWindows.isEmpty {
                            Text("未检测到目标窗口").tag(CGWindowID(0))
                        } else {
                            ForEach(state.availableWindows) { win in
                                Text(win.displayLabel).tag(win.id)
                            }
                        }
                    }
                    .labelsHidden()
                    .frame(width: 190)
                    .controlSize(.small)

                    Button {
                        Task { await state.refreshWindows() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .help("刷新当前打开的应用窗口")
                }

                // Resize + Restore target window
                Button {
                    Task { await state.resizeTargetWindow() }
                } label: {
                    Label("调为 \(state.activePreset.windowSize.displayName)", systemImage: "aspectratio")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("将目标应用窗口调整为预设比例 (⌥⌘R)")

                if state.canRestoreSelectedWindow {
                    Button("还原") {
                        Task { await state.restoreTargetWindow() }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .help("恢复目标窗口调整前的原始大小")
                }

                // Shutter buttons
                Button {
                    Task { await state.captureNow() }
                } label: {
                    Label("立即截取", systemImage: "camera.fill")
                }
                .buttonStyle(.borderedProminent)
                .tint(.red)
                .controlSize(.small)
                .disabled(state.isCapturing || state.selectedTargetWindow == nil)
                .help("无阴影抓取目标窗口并记录光标坐标 (⌥⌘S)")

                Button {
                    if state.countdownRemaining != nil {
                        state.cancelDelayedCapture()
                    } else {
                        state.startDelayedCapture()
                    }
                } label: {
                    Label(
                        state.countdownRemaining.map { "取消(\($0)s)" } ?? "延时 \(state.delaySeconds)s",
                        systemImage: "timer"
                    )
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(state.selectedTargetWindow == nil)
                .help("延时倒计时抓取，方便悬停鼠标或展开下拉菜单 (⌥⌘D)")

                Spacer()

                // Window mode switches: Mini right-side panel & Hide to Menu Bar
                Button {
                    state.switchWindowMode(to: .miniCapture)
                } label: {
                    Label("迷你抓拍小窗", systemImage: "sidebar.right")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("缩小为停靠在屏幕右侧的迷你抓拍小窗，不遮挡左侧目标应用")

                Button {
                    state.hideToMenuBar()
                } label: {
                    Image(systemName: "menubar.arrow.up.rectangle")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("缩到右上角菜单栏（点击窗口 × 或 ⌘Q 将彻底退出软件）")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)

            Divider()

            // Annotation & export secondary bar
            HStack(spacing: 8) {
                HStack(spacing: 4) {
                    ForEach(EditorTool.allCases) { tool in
                        let active = state.activeTool == tool
                        Button {
                            state.activeTool = tool
                        } label: {
                            Label(tool.displayName, systemImage: tool.systemImage)
                                .font(.system(size: 11, weight: active ? .semibold : .regular))
                        }
                        .buttonStyle(.bordered)
                        .tint(active ? .accentColor : .secondary)
                        .controlSize(.small)
                        .help("\(tool.displayName)（快捷键 \(tool.shortcutHint)）")
                    }
                }

                Divider().frame(height: 18)

                Button {
                    state.undo()
                } label: {
                    Image(systemName: "arrow.uturn.backward")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(!state.canUndo)
                .help("撤销 (⌘Z)")

                Button {
                    state.redo()
                } label: {
                    Image(systemName: "arrow.uturn.forward")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(!state.canRedo)
                .help("重做 (⇧⌘Z)")

                Spacer()

                Button {
                    state.copyShotToClipboard()
                } label: {
                    Label("复制 PNG", systemImage: "doc.on.doc")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(state.selectedShot == nil)
                .help("复制渲染好的最终图片到剪贴板，可直接粘贴进文章 (⌘C)")

                Button {
                    state.exportSelectedShotWithPanel()
                } label: {
                    Label("导出当前图", systemImage: "square.and.arrow.up")
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .disabled(state.selectedShot == nil)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(Color.primary.opacity(0.02))
        }
    }

    // MARK: - Center Canvas Column

    private var canvasColumn: some View {
        VStack(spacing: 0) {
            if state.activeTool == .crop, state.selectedShot != nil {
                cropBar
                Divider()
            }

            ZStack {
                if state.selectedShot != nil {
                    EditorCanvasView(
                        state: state,
                        previewVersion: state.previewVersion,
                        activeTool: state.activeTool,
                        selectedAnnotationID: state.selectedAnnotationID,
                        cropAspectPreset: state.cropAspectPreset,
                        zoomLevel: state.zoomLevel,
                        fitToWindow: state.fitToWindow
                    )
                } else {
                    emptyCanvasPlaceholder
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            Divider()
            canvasFooterBar
        }
    }

    private var cropBar: some View {
        HStack(spacing: 10) {
            Image(systemName: "crop")
                .foregroundStyle(Color.accentColor)
            Text("裁切模式：拖拽白框四角或框内调整局部区域")
                .font(.system(size: 11, weight: .medium))

            Picker("比例锁定", selection: $state.cropAspectPreset) {
                ForEach(CropAspectPreset.allCases) { preset in
                    Text(preset.displayName).tag(preset)
                }
            }
            .pickerStyle(.segmented)
            .controlSize(.small)
            .frame(maxWidth: 320)

            Spacer()

            Button("清除裁切") {
                state.clearCrop()
                state.activeTool = .select
            }
            .buttonStyle(.bordered)
            .controlSize(.small)

            Button("完成裁切") {
                state.activeTool = .select
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(Color.accentColor.opacity(0.08))
    }

    private var emptyCanvasPlaceholder: some View {
        VStack(spacing: 16) {
            Image(systemName: "macwindow.badge.plus")
                .font(.system(size: 46))
                .foregroundStyle(.secondary)
            Text("准备好制作统一风格的教程截图")
                .font(.system(size: 17, weight: .semibold))
            Text("1. 在顶部选择目标应用（如 Orca）并点击「调为 4:3」\n2. 点击「立即截取」或切到右侧「迷你抓拍小窗」随时抓拍\n3. 抓好后直接在这里裁切、画红框/红圈、调整带圆心光标并导出")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .lineSpacing(4)

            HStack(spacing: 10) {
                Button {
                    state.switchWindowMode(to: .miniCapture)
                } label: {
                    Label("切换到右侧迷你抓拍小窗", systemImage: "sidebar.right")
                }
                .buttonStyle(.bordered)

                Button {
                    Task { await state.captureNow() }
                } label: {
                    Label("立即截取当前选中窗口", systemImage: "camera.fill")
                }
                .buttonStyle(.borderedProminent)
                .tint(.red)
                .disabled(state.selectedTargetWindow == nil)
            }
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(NSColor(calibratedWhite: 0.14, alpha: 1)))
        .colorScheme(.dark)
    }

    private var canvasFooterBar: some View {
        HStack(spacing: 12) {
            if let rendered = state.renderedResult {
                Text("输出尺寸：\(rendered.image.width) × \(rendered.image.height) px")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)
                let bw = state.activePreset.frameStyle.borderWidthPx
                let pad = state.activePreset.frameStyle.paddingPx
                Text("外围：\(bw)px 框 + \(pad)px 留边")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            } else {
                Text("提示：Shift 拖动可画正圆 / 正方形 / 45° 水平箭头；Delete 删除选中标注")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }

            Spacer()

            HStack(spacing: 6) {
                Button("适应窗口") {
                    state.fitToWindow = true
                }
                .buttonStyle(.bordered)
                .tint(state.fitToWindow ? .accentColor : .secondary)
                .controlSize(.mini)

                ForEach([0.5, 1.0, 1.5, 2.0], id: \.self) { z in
                    let active = !state.fitToWindow && abs(state.zoomLevel - z) < 0.01
                    Button("\(Int(z * 100))%") {
                        state.fitToWindow = false
                        state.zoomLevel = z
                    }
                    .buttonStyle(.bordered)
                    .tint(active ? .accentColor : .secondary)
                    .controlSize(.mini)
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(Color(NSColor.controlBackgroundColor))
    }
}
