import SwiftUI
import TutorShotCore

public struct InspectorPanelView: View {
    @Bindable public var state: AppState

    public init(state: AppState) {
        self.state = state
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                presetSection
                Divider()
                windowSpecSection
                Divider()
                outerFrameSection
                Divider()
                cursorSection
                Divider()
                annotationSection
                Divider()
                exportSpecSection
            }
            .padding(12)
        }
        .background(Color(NSColor.controlBackgroundColor))
        .onAppear { syncLocalNumericFields() }
        .onChange(of: state.activePresetID) { _, _ in syncLocalNumericFields() }
        .sheet(isPresented: $state.showingSavePresetSheet) {
            VStack(alignment: .leading, spacing: 14) {
                Text("另存为风格预设")
                    .font(.headline)
                TextField("例如：公众号 4:3 · 2px 灰框", text: $state.newPresetNameDraft)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 280)
                    .onSubmit { commitSavePreset() }
                HStack {
                    Spacer()
                    Button("取消") { state.showingSavePresetSheet = false }
                    Button("保存") { commitSavePreset() }
                        .buttonStyle(.borderedProminent)
                }
            }
            .padding(20)
        }
    }

    // MARK: - 1. Style Preset Section

    private var presetSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionTitle("风格预设", icon: "wand.and.stars")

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
                Button("另存预设") {
                    state.newPresetNameDraft = state.activePreset.name + " 副本"
                    state.showingSavePresetSheet = true
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button("删除") {
                    state.deleteActivePreset()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(state.presets.count <= 1)

                Spacer()
            }

            Button {
                state.applyActivePresetToAllShotsInProject()
            } label: {
                Label("同步当前风格到本教程全部图", systemImage: "square.stack.3d.up.fill")
                    .font(.system(size: 11, weight: .medium))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled((state.activeProject?.shots.isEmpty ?? true))
            .help("将当前外框、光标和导出规格一键同步到当前教程项目的所有截图")
        }
    }

    // MARK: - 2. Target Window Ratio & Sizing

    private var windowSpecSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionTitle("窗口比例与抓取", icon: "aspectratio")

            let quickSpecs: [(String, WindowSizeSpec)] = [
                ("4:3", .aspectRatio(widthRatio: 4, heightRatio: 3)),
                ("16:9", .aspectRatio(widthRatio: 16, heightRatio: 9)),
                ("16:10", .aspectRatio(widthRatio: 16, heightRatio: 10)),
                ("1:1", .aspectRatio(widthRatio: 1, heightRatio: 1))
            ]

            HStack(spacing: 5) {
                ForEach(quickSpecs, id: \.0) { label, spec in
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
                Text("自定义比例")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                TextField("宽", value: $state.customRatioWidthDraft, format: .number)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 46)
                    .controlSize(.small)
                Text(":")
                TextField("高", value: $state.customRatioHeightDraft, format: .number)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 46)
                    .controlSize(.small)
                Button("设为比例") {
                    guard state.customRatioWidthDraft > 0, state.customRatioHeightDraft > 0 else { return }
                    state.mutateActivePreset {
                        $0.windowSize = .aspectRatio(widthRatio: state.customRatioWidthDraft, heightRatio: state.customRatioHeightDraft)
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

            HStack(spacing: 6) {
                Text("固定尺寸 pt")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                TextField("W", value: $state.fixedSizeWidthDraft, format: .number)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 52)
                    .controlSize(.small)
                Text("×")
                TextField("H", value: $state.fixedSizeHeightDraft, format: .number)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 52)
                    .controlSize(.small)
                Button("应用") {
                    guard state.fixedSizeWidthDraft >= 200, state.fixedSizeHeightDraft >= 150 else { return }
                    state.mutateActivePreset {
                        $0.windowSize = .fixedSize(width: state.fixedSizeWidthDraft, height: state.fixedSizeHeightDraft)
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

            Toggle(isOn: Binding(
                get: { state.activePreset.includeAppPopups },
                set: { val in state.mutateActivePreset { $0.includeAppPopups = val } }
            )) {
                Text("抓取时包含应用弹出菜单 / Tooltip")
                    .font(.system(size: 11))
            }
            .toggleStyle(.checkbox)
        }
    }

    // MARK: - 3. Outer Pixel Ring & Anti-Transparency Frame

    private var outerFrameSection: some View {
        let frame = state.activePreset.frameStyle
        return VStack(alignment: .leading, spacing: 9) {
            sectionTitle("外围像素圈（无阴影/去透明）", icon: "square.dashed")

            HStack(spacing: 5) {
                Text("外框厚度")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                Spacer()
                ForEach([0, 1, 2, 4], id: \.self) { px in
                    Button("\(px)px") {
                        state.mutateActivePreset { $0.frameStyle.borderWidthPx = px }
                    }
                    .buttonStyle(.bordered)
                    .tint(frame.borderWidthPx == px ? .accentColor : .secondary)
                    .controlSize(.mini)
                }
            }

            HStack {
                Text("精确外框像素")
                    .font(.system(size: 11))
                Spacer()
                Text("\(frame.borderWidthPx) px")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)
                Stepper("", value: Binding(
                    get: { frame.borderWidthPx },
                    set: { val in state.mutateActivePreset { $0.frameStyle.borderWidthPx = max(0, min(64, val)) } }
                ), in: 0...64)
                .labelsHidden()
                .controlSize(.small)
            }

            HStack {
                Text("外框颜色")
                    .font(.system(size: 11))
                Spacer()
                quickColorDots(
                    colors: [.cleanGrayBorder, .subtleDarkBorder, .pureBlack, .pureWhite, .tutorialRed],
                    selected: frame.borderColor
                ) { chosen in
                    state.mutateActivePreset { $0.frameStyle.borderColor = chosen }
                }
                ColorPicker("", selection: Binding(
                    get: { Color(rgba: frame.borderColor) },
                    set: { color in state.mutateActivePreset { $0.frameStyle.borderColor = color.toColorRGBA } }
                ), supportsOpacity: false)
                .labelsHidden()
                .frame(width: 24)
            }

            HStack {
                Text("额外纯色留边")
                    .font(.system(size: 11))
                Spacer()
                Text("\(frame.paddingPx) px")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)
                Stepper("", value: Binding(
                    get: { frame.paddingPx },
                    set: { val in state.mutateActivePreset { $0.frameStyle.paddingPx = max(0, min(128, val)) } }
                ), in: 0...128)
                .labelsHidden()
                .controlSize(.small)
            }

            HStack {
                Text("底色 / 圆角填补色")
                    .font(.system(size: 11))
                Spacer()
                quickColorDots(
                    colors: [.pureWhite, .softPaper, ColorRGBA(hex: "#F3F4F6"), ColorRGBA(hex: "#111827")],
                    selected: frame.backgroundColor
                ) { chosen in
                    state.mutateActivePreset { $0.frameStyle.backgroundColor = chosen }
                }
                ColorPicker("", selection: Binding(
                    get: { Color(rgba: frame.backgroundColor) },
                    set: { color in state.mutateActivePreset { $0.frameStyle.backgroundColor = color.toColorRGBA } }
                ), supportsOpacity: false)
                .labelsHidden()
                .frame(width: 24)
            }

            Picker("窗口四角处理", selection: Binding(
                get: { frame.cornerMode.isOpaqueFill ? 0 : 1 },
                set: { tag in
                    state.mutateActivePreset {
                        if tag == 0 {
                            $0.frameStyle.cornerMode = .fillCornersOpaque
                        } else {
                            $0.frameStyle.cornerMode = .roundedClip(radiusPx: 12, transparentOuter: false)
                        }
                    }
                }
            )) {
                Text("填实为直角矩形（零透明）").tag(0)
                Text("统一圆角裁剪").tag(1)
            }
            .font(.system(size: 11))
            .pickerStyle(.segmented)
            .controlSize(.small)

            if case let .roundedClip(radiusPx, transparentOuter) = frame.cornerMode {
                HStack {
                    Text("圆角半径 \(Int(radiusPx))px")
                        .font(.system(size: 11))
                    Slider(value: Binding(
                        get: { radiusPx },
                        set: { val in
                            state.mutateActivePreset {
                                $0.frameStyle.cornerMode = .roundedClip(radiusPx: val.rounded(), transparentOuter: transparentOuter)
                            }
                        }
                    ), in: 0...40)
                }
                Toggle("圆角外侧保留透明", isOn: Binding(
                    get: { transparentOuter },
                    set: { val in
                        state.mutateActivePreset {
                            $0.frameStyle.cornerMode = .roundedClip(radiusPx: radiusPx, transparentOuter: val)
                        }
                    }
                ))
                .font(.system(size: 11))
                .toggleStyle(.checkbox)
            }
        }
    }

    // MARK: - 4. Custom Cursor Style

    private var cursorSection: some View {
        let cursor = state.activePreset.cursorStyle
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                sectionTitle("鼠标光标替换", icon: "target")
                Spacer()
                Toggle("", isOn: Binding(
                    get: { cursor.isVisible },
                    set: { val in state.mutateActivePreset { $0.cursorStyle.isVisible = val } }
                ))
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.mini)
            }

            if cursor.isVisible {
                Picker("光标形状", selection: Binding(
                    get: { cursor.shape },
                    set: { shape in state.mutateActivePreset { $0.cursorStyle.shape = shape } }
                )) {
                    ForEach(CursorShape.allCases, id: \.self) { shape in
                        Text(shape.displayName).tag(shape)
                    }
                }
                .font(.system(size: 11))
                .controlSize(.small)

                HStack {
                    Text("光标大小")
                        .font(.system(size: 11))
                    Slider(value: Binding(
                        get: { cursor.diameter },
                        set: { val in state.mutateActivePreset { $0.cursorStyle.diameter = val.rounded() } }
                    ), in: 16...96)
                    Text("\(Int(cursor.diameter))")
                        .font(.system(size: 10, design: .monospaced))
                        .frame(width: 24, alignment: .trailing)
                }

                if cursor.shape == .targetCircle || cursor.shape == .hollowRing || cursor.shape == .spotlight {
                    HStack {
                        Text("圆环线宽")
                            .font(.system(size: 11))
                        Slider(value: Binding(
                            get: { cursor.ringLineWidth },
                            set: { val in state.mutateActivePreset { $0.cursorStyle.ringLineWidth = (val * 2).rounded() / 2 } }
                        ), in: 1...8)
                        Text(String(format: "%.1f", cursor.ringLineWidth))
                            .font(.system(size: 10, design: .monospaced))
                            .frame(width: 24, alignment: .trailing)
                    }
                }

                if cursor.shape == .targetCircle || cursor.shape == .spotlight {
                    HStack {
                        Text("圆心半径")
                            .font(.system(size: 11))
                        Slider(value: Binding(
                            get: { cursor.centerDotRadius },
                            set: { val in state.mutateActivePreset { $0.cursorStyle.centerDotRadius = (val * 2).rounded() / 2 } }
                        ), in: 2...12)
                        Text(String(format: "%.1f", cursor.centerDotRadius))
                            .font(.system(size: 10, design: .monospaced))
                            .frame(width: 24, alignment: .trailing)
                    }
                }

                HStack {
                    Text("光标主色")
                        .font(.system(size: 11))
                    Spacer()
                    quickColorDots(
                        colors: [.tutorialRed, .tutorialOrange, .tutorialBlue, .tutorialGreen, .pureBlack],
                        selected: cursor.primaryColor
                    ) { chosen in
                        state.mutateActivePreset { $0.cursorStyle.primaryColor = chosen }
                    }
                    ColorPicker("", selection: Binding(
                        get: { Color(rgba: cursor.primaryColor) },
                        set: { c in state.mutateActivePreset { $0.cursorStyle.primaryColor = c.toColorRGBA } }
                    ), supportsOpacity: false)
                    .labelsHidden()
                    .frame(width: 24)
                }

                HStack(spacing: 6) {
                    Button {
                        state.activeTool = .cursor
                    } label: {
                        Label("画布点击定位", systemImage: "scope")
                            .font(.system(size: 11))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Button("还原抓拍位置") {
                        state.resetCursorPosition()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(state.selectedShot?.capturedCursor == nil)
                }
            }
        }
    }

    // MARK: - 5. Annotation Properties (Selected or Default)

    private var annotationSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let selected = state.selectedAnnotation {
                HStack {
                    sectionTitle("选中标注 · \(selected.kind.displayName)", icon: "pencil.tip.crop.circle")
                    Spacer()
                    Button(role: .destructive) {
                        state.deleteSelectedAnnotation()
                    } label: {
                        Image(systemName: "trash")
                            .font(.system(size: 11))
                    }
                    .buttonStyle(.borderless)
                    .help("删除选中标注 (Delete)")
                }

                if selected.kind == .blur {
                    Picker("打码方式", selection: Binding(
                        get: { selected.blurKind },
                        set: { kind in
                            var copy = selected
                            copy.blurKind = kind
                            state.updateAnnotation(copy, recordUndo: true)
                        }
                    )) {
                        ForEach(BlurKind.allCases, id: \.self) { k in
                            Text(k.displayName).tag(k)
                        }
                    }
                    .pickerStyle(.segmented)
                    .controlSize(.small)

                    HStack {
                        Text("模糊强度")
                            .font(.system(size: 11))
                        Slider(value: Binding(
                            get: { selected.blurIntensity },
                            set: { val in
                                var copy = selected
                                copy.blurIntensity = val.rounded()
                                state.updateAnnotation(copy, recordUndo: false)
                            }
                        ), in: 4...40)
                        Text("\(Int(selected.blurIntensity))")
                            .font(.system(size: 10, design: .monospaced))
                            .frame(width: 22)
                    }
                } else {
                    HStack {
                        Text("标注颜色")
                            .font(.system(size: 11))
                        Spacer()
                        quickColorDots(
                            colors: [.tutorialRed, .tutorialOrange, .tutorialBlue, .tutorialGreen, .pureBlack],
                            selected: selected.color
                        ) { chosen in
                            var copy = selected
                            copy.color = chosen
                            state.updateAnnotation(copy, recordUndo: true)
                        }
                        ColorPicker("", selection: Binding(
                            get: { Color(rgba: selected.color) },
                            set: { c in
                                var copy = selected
                                copy.color = c.toColorRGBA
                                state.updateAnnotation(copy, recordUndo: false)
                            }
                        ), supportsOpacity: false)
                        .labelsHidden()
                        .frame(width: 24)
                    }

                    if selected.kind == .stepBadge {
                        HStack {
                            Text("步骤数字")
                                .font(.system(size: 11))
                            Spacer()
                            Stepper("\(selected.stepNumber)", value: Binding(
                                get: { selected.stepNumber },
                                set: { val in
                                    var copy = selected
                                    copy.stepNumber = max(1, min(99, val))
                                    state.updateAnnotation(copy, recordUndo: true)
                                }
                            ), in: 1...99)
                            .controlSize(.small)
                        }
                        HStack {
                            Text("圆点大小")
                                .font(.system(size: 11))
                            Slider(value: Binding(
                                get: { selected.badgeSize },
                                set: { val in
                                    var copy = selected
                                    copy.badgeSize = val.rounded()
                                    state.updateAnnotation(copy, recordUndo: false)
                                }
                            ), in: 18...56)
                            Text("\(Int(selected.badgeSize))")
                                .font(.system(size: 10, design: .monospaced))
                                .frame(width: 22)
                        }
                    } else {
                        HStack {
                            Text("线条粗细")
                                .font(.system(size: 11))
                            Slider(value: Binding(
                                get: { selected.lineWidth },
                                set: { val in
                                    var copy = selected
                                    copy.lineWidth = (val * 2).rounded() / 2
                                    state.updateAnnotation(copy, recordUndo: false)
                                }
                            ), in: 1...12)
                            Text(String(format: "%.1f", selected.lineWidth))
                                .font(.system(size: 10, design: .monospaced))
                                .frame(width: 24)
                        }
                    }
                }
            } else {
                let defaults = state.activePreset.annotationDefaults
                sectionTitle("默认标注样式", icon: "paintbrush")
                HStack {
                    Text("默认颜色")
                        .font(.system(size: 11))
                    Spacer()
                    quickColorDots(
                        colors: [.tutorialRed, .tutorialOrange, .tutorialBlue, .tutorialGreen],
                        selected: defaults.strokeColor
                    ) { chosen in
                        state.mutateActivePreset {
                            $0.annotationDefaults.strokeColor = chosen
                            $0.annotationDefaults.badgeFillColor = chosen
                        }
                    }
                    ColorPicker("", selection: Binding(
                        get: { Color(rgba: defaults.strokeColor) },
                        set: { c in
                            state.mutateActivePreset {
                                $0.annotationDefaults.strokeColor = c.toColorRGBA
                                $0.annotationDefaults.badgeFillColor = c.toColorRGBA
                            }
                        }
                    ), supportsOpacity: false)
                    .labelsHidden()
                    .frame(width: 24)
                }

                HStack {
                    Text("默认线宽")
                        .font(.system(size: 11))
                    Slider(value: Binding(
                        get: { defaults.strokeWidth },
                        set: { val in state.mutateActivePreset { $0.annotationDefaults.strokeWidth = (val * 2).rounded() / 2 } }
                    ), in: 1...10)
                    Text(String(format: "%.1f", defaults.strokeWidth))
                        .font(.system(size: 10, design: .monospaced))
                        .frame(width: 24)
                }
            }
        }
    }

    // MARK: - 6. Export Spec Section

    private var exportSpecSection: some View {
        let spec = state.activePreset.exportSpec
        return VStack(alignment: .leading, spacing: 8) {
            sectionTitle("导出规格与命名", icon: "square.and.arrow.up")

            Picker("输出格式", selection: Binding(
                get: { spec.format },
                set: { fmt in state.mutateActivePreset { $0.exportSpec.format = fmt } }
            )) {
                ForEach(ExportFormat.allCases, id: \.self) { f in
                    Text(f.displayName).tag(f)
                }
            }
            .pickerStyle(.segmented)
            .controlSize(.small)

            Picker("分辨率规格", selection: Binding(
                get: {
                    switch spec.scaleMode {
                    case .original: return 0
                    case .logical1x: return 1
                    case .fixedWidth: return 2
                    case .maxWidth: return 3
                    }
                },
                set: { tag in
                    state.mutateActivePreset {
                        switch tag {
                        case 0: $0.exportSpec.scaleMode = .original
                        case 1: $0.exportSpec.scaleMode = .logical1x
                        case 2: $0.exportSpec.scaleMode = .fixedWidth(max(320, state.customExportWidthDraft))
                        default: $0.exportSpec.scaleMode = .maxWidth(max(320, state.customExportWidthDraft))
                        }
                    }
                }
            )) {
                Text("原图").tag(0)
                Text("1x").tag(1)
                Text("定宽").tag(2)
                Text("限宽").tag(3)
            }
            .font(.system(size: 11))
            .pickerStyle(.segmented)
            .controlSize(.small)

            if case .fixedWidth = spec.scaleMode {
                HStack {
                    Text("统一内容宽 (px)")
                        .font(.system(size: 11))
                    Spacer()
                    TextField("1600", value: $state.customExportWidthDraft, format: .number)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 72)
                        .controlSize(.small)
                        .onSubmit {
                            state.mutateActivePreset { $0.exportSpec.scaleMode = .fixedWidth(max(320, state.customExportWidthDraft)) }
                        }
                    Button("应用") {
                        state.mutateActivePreset { $0.exportSpec.scaleMode = .fixedWidth(max(320, state.customExportWidthDraft)) }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            } else if case .maxWidth = spec.scaleMode {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("宽度上限 (px)")
                            .font(.system(size: 11))
                        Spacer()
                        TextField("1440", value: $state.customExportWidthDraft, format: .number)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 72)
                            .controlSize(.small)
                            .onSubmit {
                                state.mutateActivePreset { $0.exportSpec.scaleMode = .maxWidth(max(320, state.customExportWidthDraft)) }
                            }
                        Button("应用") {
                            state.mutateActivePreset { $0.exportSpec.scaleMode = .maxWidth(max(320, state.customExportWidthDraft)) }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                    Text("超过上限时等比缩小，小图保持原像素不放大")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }
            }

            HStack {
                Text("批量命名")
                    .font(.system(size: 11))
                TextField("step-{nn}", text: Binding(
                    get: { spec.filenameTemplate },
                    set: { val in state.mutateActivePreset { $0.exportSpec.filenameTemplate = val } }
                ))
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 11, design: .monospaced))
                .controlSize(.small)
            }
            Text("支持变量：{nn} 两位序号、{app} 应用名、{title} 步骤标题")
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
        }
    }

    // MARK: - Helpers

    private func sectionTitle(_ title: String, icon: String) -> some View {
        Label(title, systemImage: icon)
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(.primary)
    }

    private func quickColorDots(
        colors: [ColorRGBA],
        selected: ColorRGBA,
        onSelect: @escaping (ColorRGBA) -> Void
    ) -> some View {
        HStack(spacing: 4) {
            ForEach(colors, id: \.self) { color in
                let isSelected = color.hexString == selected.hexString
                Button {
                    onSelect(color)
                } label: {
                    Circle()
                        .fill(Color(rgba: color))
                        .frame(width: 15, height: 15)
                        .overlay(
                            Circle().stroke(isSelected ? Color.accentColor : Color.primary.opacity(0.25), lineWidth: isSelected ? 2 : 1)
                        )
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func syncLocalNumericFields() {
        switch state.activePreset.windowSize {
        case let .aspectRatio(w, h):
            state.customRatioWidthDraft = w
            state.customRatioHeightDraft = h
        case let .fixedSize(w, h):
            state.fixedSizeWidthDraft = w
            state.fixedSizeHeightDraft = h
        case .keepCurrent:
            break
        }
        if let w = state.activePreset.exportSpec.scaleMode.targetWidthPx {
            state.customExportWidthDraft = w
        }
    }

    private func commitSavePreset() {
        state.saveCurrentPresetAsNew(name: state.newPresetNameDraft)
        state.showingSavePresetSheet = false
    }
}
