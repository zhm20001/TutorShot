import SwiftUI
import TutorShotCore

public struct MiniCaptureView: View {
    @Bindable public var state: AppState

    public init(state: AppState) {
        self.state = state
    }

    public var body: some View {
        VStack(spacing: 0) {
            headerBar
            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    PermissionBannerView(
                        status: state.permissionStatus,
                        compact: true,
                        onRefresh: { state.refreshPermissions() }
                    )

                    targetWindowSection
                    ratioSection
                    shutterSection
                    quickStyleSection
                    latestShotCard
                }
                .padding(12)
            }
        }
        .background(Color(NSColor.windowBackgroundColor))
        .onAppear {
            Task { await state.refreshWindows() }
        }
    }

    private var headerBar: some View {
        HStack(spacing: 6) {
            Spacer().frame(width: 58) // Traffic lights safe zone
            Text("迷你抓拍")
                .font(.system(size: 13, weight: .semibold))
            Spacer()

            Button {
                state.setMiniAlwaysOnTop(!state.miniAlwaysOnTop)
            } label: {
                Image(systemName: state.miniAlwaysOnTop ? "pin.fill" : "pin")
                    .font(.system(size: 11))
                    .foregroundStyle(state.miniAlwaysOnTop ? Color.accentColor : .secondary)
            }
            .buttonStyle(.borderless)
            .help(state.miniAlwaysOnTop ? "取消窗口置顶" : "窗口置顶（方便点击）")

            Button {
                state.hideToMenuBar()
            } label: {
                Image(systemName: "menubar.arrow.up.rectangle")
                    .font(.system(size: 12))
            }
            .buttonStyle(.borderless)
            .help("缩到右上角菜单栏")

            Button {
                state.switchWindowMode(to: .studio)
            } label: {
                Label("编辑台", systemImage: "rectangle.split.3x1")
                    .font(.system(size: 11, weight: .medium))
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .help("展开完整编辑工作台")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
    }

    private var targetWindowSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("目标应用窗口")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Button {
                    Task { await state.refreshWindows() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 11))
                }
                .buttonStyle(.borderless)
                .help("刷新当前打开的应用窗口")
            }

            Picker("", selection: Binding(
                get: { state.selectedWindowID ?? 0 },
                set: { newID in state.selectedWindowID = newID == 0 ? nil : newID }
            )) {
                if state.availableWindows.isEmpty {
                    Text("未检测到可用窗口").tag(CGWindowID(0))
                } else {
                    ForEach(state.availableWindows) { win in
                        Text(win.displayLabel).tag(win.id)
                    }
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .frame(maxWidth: .infinity)

            if let target = state.selectedTargetWindow {
                Text("当前尺寸：\(Int(target.frame.width)) × \(Int(target.frame.height)) pt")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var ratioSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("窗口比例规格")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)

            let quickRatios: [(String, WindowSizeSpec)] = [
                ("4:3", .aspectRatio(widthRatio: 4, heightRatio: 3)),
                ("16:9", .aspectRatio(widthRatio: 16, heightRatio: 9)),
                ("16:10", .aspectRatio(widthRatio: 16, heightRatio: 10)),
                ("1:1", .aspectRatio(widthRatio: 1, heightRatio: 1))
            ]

            HStack(spacing: 6) {
                ForEach(quickRatios, id: \.0) { label, spec in
                    let isSelected = state.activePreset.windowSize == spec
                    Button(label) {
                        state.mutateActivePreset { $0.windowSize = spec }
                    }
                    .buttonStyle(.bordered)
                    .tint(isSelected ? .accentColor : .secondary)
                    .controlSize(.small)
                    .frame(maxWidth: .infinity)
                }
            }

            HStack(spacing: 6) {
                Button {
                    Task { await state.resizeTargetWindow() }
                } label: {
                    Label("调为 \(state.activePreset.windowSize.displayName)", systemImage: "aspectratio")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.regular)
                .help("自动调整左侧目标窗口并避开本小窗 (⌥⌘R)")

                if state.canRestoreSelectedWindow {
                    Button("还原") {
                        Task { await state.restoreTargetWindow() }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.regular)
                    .help("恢复该窗口调整前的原始大小和位置")
                }
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.04)))
    }

    private var shutterSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                Task { await state.captureNow() }
            } label: {
                HStack {
                    Image(systemName: "camera.fill")
                    Text(state.isCapturing ? "截取中..." : "立即截取目标窗口")
                        .font(.system(size: 13, weight: .semibold))
                    Spacer()
                    Text("⌥⌘S")
                        .font(.system(size: 10, design: .monospaced))
                        .opacity(0.8)
                }
                .padding(.vertical, 3)
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(.red)
            .controlSize(.large)
            .disabled(state.isCapturing || state.selectedTargetWindow == nil)

            HStack(spacing: 6) {
                if let rem = state.countdownRemaining {
                    Button {
                        state.cancelDelayedCapture()
                    } label: {
                        Label("取消倒计时 (\(rem)s)", systemImage: "xmark.circle.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .tint(.orange)
                } else {
                    Button {
                        state.startDelayedCapture()
                    } label: {
                        HStack {
                            Image(systemName: "timer")
                            Text("延时 \(state.delaySeconds) 秒截")
                            Spacer()
                            Text("⌥⌘D")
                                .font(.system(size: 10, design: .monospaced))
                                .opacity(0.7)
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .disabled(state.selectedTargetWindow == nil)
                }

                Stepper("", value: $state.delaySeconds, in: 1...8)
                    .labelsHidden()
                    .controlSize(.small)
            }

            Toggle(isOn: Binding(
                get: { state.activePreset.includeAppPopups },
                set: { val in state.mutateActivePreset { $0.includeAppPopups = val } }
            )) {
                Text("包含应用下拉菜单 / Hover 浮层")
                    .font(.system(size: 11))
            }
            .toggleStyle(.checkbox)

            if state.hasLockedCrop {
                HStack(spacing: 6) {
                    Image(systemName: "lock.fill")
                        .font(.system(size: 10))
                        .foregroundStyle(.orange)
                    Text("已锁定裁切区：新抓拍自动裁切")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.orange)
                    Spacer()
                    Button("解除") {
                        state.clearLockedCropTemplate()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(RoundedRectangle(cornerRadius: 6).fill(Color.orange.opacity(0.14)))
            }
        }
    }

    private var quickStyleSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("固定风格预设")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)

            Picker("", selection: Binding(
                get: { state.activePresetID },
                set: { state.selectPreset($0) }
            )) {
                ForEach(state.presets) { preset in
                    Text(preset.name).tag(preset.id)
                }
            }
            .labelsHidden()
            .frame(maxWidth: .infinity)

            HStack(spacing: 6) {
                Text("外框")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                ForEach([0, 1, 2, 4], id: \.self) { px in
                    let active = state.activePreset.frameStyle.borderWidthPx == px
                    Button("\(px)px") {
                        state.mutateActivePreset { $0.frameStyle.borderWidthPx = px }
                    }
                    .buttonStyle(.bordered)
                    .tint(active ? .accentColor : .secondary)
                    .controlSize(.mini)
                }
                Spacer()
            }

            Toggle(isOn: Binding(
                get: { state.activePreset.cursorStyle.isVisible },
                set: { val in state.mutateActivePreset { $0.cursorStyle.isVisible = val } }
            )) {
                Text("显示自定义光标（\(state.activePreset.cursorStyle.shape.displayName)）")
                    .font(.system(size: 11))
            }
            .toggleStyle(.switch)
            .controlSize(.mini)
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.04)))
    }

    private var latestShotCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(state.activeProject?.name ?? "当前教程")
                    .font(.system(size: 11, weight: .semibold))
                    .lineLimit(1)
                Spacer()
                Text("共 \(state.activeProject?.shots.count ?? 0) 张")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }

            if let shot = state.selectedShot {
                if let thumb = state.thumbnailCache[shot.id] {
                    Image(nsImage: thumb)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(maxWidth: .infinity, maxHeight: 110)
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.primary.opacity(0.12), lineWidth: 1))
                }

                HStack(spacing: 6) {
                    Button {
                        state.copyShotToClipboard(shot)
                    } label: {
                        Label("复制 PNG", systemImage: "doc.on.doc")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Button {
                        state.switchWindowMode(to: .studio)
                    } label: {
                        Label("裁切/标注", systemImage: "pencil.and.outline")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }

                if (state.activeProject?.shots.count ?? 0) >= 2 {
                    Button {
                        let count = min(3, state.activeProject?.shots.count ?? 2)
                        state.createQuickCompositeFromRecent(count: count)
                        state.switchWindowMode(to: .studio)
                    } label: {
                        Label("将最近 \(min(3, state.activeProject?.shots.count ?? 2)) 张拼成步骤图", systemImage: "rectangle.3.group.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .tint(.purple)
                    .controlSize(.small)
                }
            } else {
                Text("点击上方「立即截取」后，截图会自动归入本教程并在此预览。")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 6)
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.04)))
    }
}
