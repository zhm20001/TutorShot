import SwiftUI
import TutorShotCore

public struct CompositeInspectorView: View {
    @Bindable public var state: AppState

    public init(state: AppState) {
        self.state = state
    }

    public var body: some View {
        if let composite = state.selectedComposite {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    recipesSection
                    Divider()
                    layoutGridSection(composite.style)
                    Divider()
                    alignmentSection(composite.style)
                    Divider()
                    tilesQueueSection(composite)
                    Divider()
                    guideElementsSection(composite.style)
                    Divider()
                    bordersAndSpacingSection(composite.style)
                    Divider()
                    exportSection(composite.style)
                }
                .padding(12)
            }
            .background(Color(NSColor.controlBackgroundColor))
        }
    }

    // MARK: - 1. Curated Recipes

    private var recipesSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionTitle("快捷拼图预设", icon: "sparkles.rectangle.stack")

            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 6) {
                ForEach(CompositeStyleRecipe.builtInRecipes) { recipe in
                    Button {
                        state.applyCompositeRecipe(recipe)
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(recipe.name)
                                .font(.system(size: 11, weight: .medium))
                                .lineLimit(1)
                            Text(recipe.style.layout.shortLabel)
                                .font(.system(size: 9, design: .monospaced))
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 3)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .help(recipe.summary)
                }
            }
        }
    }

    // MARK: - 2. All 13 Layout Kinds Grouped

    private func layoutGridSection(_ style: CompositeStyle) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionTitle("排列布局（共 13 种）", icon: "square.grid.2x2")

            ForEach(CompositeLayoutCategory.allCases, id: \.self) { category in
                let kinds = CompositeLayoutKind.allCases.filter { $0.category == category }
                VStack(alignment: .leading, spacing: 4) {
                    Text(category.rawValue)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)

                    HStack(spacing: 4) {
                        ForEach(kinds) { kind in
                            let active = style.layout == kind
                            Button(kind.shortLabel) {
                                state.mutateSelectedComposite { $0.style.layout = kind }
                            }
                            .buttonStyle(.bordered)
                            .tint(active ? .purple : .secondary)
                            .controlSize(.mini)
                            .frame(maxWidth: .infinity)
                            .help(kind.displayName)
                        }
                    }
                }
            }
        }
    }

    // MARK: - 3. Alignment Strategy

    private func alignmentSection(_ style: CompositeStyle) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            sectionTitle("子图尺寸对齐策略", icon: "align.vertical.center")

            Picker("", selection: Binding(
                get: { style.alignmentMode },
                set: { mode in state.mutateSelectedComposite { $0.style.alignmentMode = mode } }
            )) {
                ForEach(CompositeAlignmentMode.allCases) { mode in
                    Text(mode.displayName).tag(mode)
                }
            }
            .labelsHidden()
            .controlSize(.small)
            .frame(maxWidth: .infinity)

            Text(style.alignmentMode.description)
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - 4. Tiles Queue (Reorder, Captions, Jump to Source Shot, Add/Remove)

    private func tilesQueueSection(_ composite: CompositeShot) -> some View {
        let shotsByID = Dictionary(uniqueKeysWithValues: (state.activeProject?.shots ?? []).map { ($0.id, $0) })
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                sectionTitle("子图顺序与图注 (\(composite.tiles.count))", icon: "list.number")
                Spacer()
                if let shots = state.activeProject?.shots, !shots.isEmpty {
                    Menu {
                        ForEach(Array(shots.enumerated()), id: \.element.id) { idx, shot in
                            Button(String(format: "%02d · %@", idx + 1, shot.title)) {
                                state.appendShotToSelectedComposite(shotID: shot.id)
                            }
                        }
                    } label: {
                        Label("添加图", systemImage: "plus")
                            .font(.system(size: 11))
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                }
            }

            VStack(spacing: 6) {
                ForEach(Array(composite.tiles.enumerated()), id: \.element.id) { idx, tile in
                    VStack(alignment: .leading, spacing: 5) {
                        HStack(spacing: 6) {
                            Text("\(idx + 1)")
                                .font(.system(size: 10, weight: .bold, design: .monospaced))
                                .foregroundStyle(.white)
                                .frame(width: 18, height: 18)
                                .background(Circle().fill(Color.purple))

                            if let thumb = state.thumbnailCache[tile.shotID] {
                                Image(nsImage: thumb)
                                    .resizable()
                                    .aspectRatio(contentMode: .fit)
                                    .frame(width: 34, height: 24)
                                    .clipShape(RoundedRectangle(cornerRadius: 3))
                            }

                            Text(shotsByID[tile.shotID]?.title ?? "已删除截图")
                                .font(.system(size: 11, weight: .medium))
                                .lineLimit(1)

                            Spacer(minLength: 2)

                            Button {
                                state.selectShot(tile.shotID)
                            } label: {
                                Image(systemName: "pencil")
                                    .font(.system(size: 10))
                            }
                            .buttonStyle(.borderless)
                            .help("跳转去编辑这张原始单图（改红框/光标/裁切会同步回拼图）")

                            Button {
                                state.moveCompositeTile(id: tile.id, direction: -1)
                            } label: {
                                Image(systemName: "chevron.up")
                                    .font(.system(size: 10))
                            }
                            .buttonStyle(.borderless)
                            .disabled(idx == 0)

                            Button {
                                state.moveCompositeTile(id: tile.id, direction: 1)
                            } label: {
                                Image(systemName: "chevron.down")
                                    .font(.system(size: 10))
                            }
                            .buttonStyle(.borderless)
                            .disabled(idx == composite.tiles.count - 1)

                            Button {
                                state.removeCompositeTile(id: tile.id)
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.system(size: 10))
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.borderless)
                            .disabled(composite.tiles.count <= 2)
                        }

                        if composite.style.showCaptions {
                            TextField("输入第 \(idx + 1) 步图注说明...", text: Binding(
                                get: { tile.caption },
                                set: { newVal in
                                    state.mutateSelectedComposite { c in
                                        if let ti = c.tiles.firstIndex(where: { $0.id == tile.id }) {
                                            c.tiles[ti].caption = newVal
                                        }
                                    }
                                }
                            ))
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 11))
                            .controlSize(.small)
                        }
                    }
                    .padding(6)
                    .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.04)))
                }
            }
        }
    }

    // MARK: - 5. Guide Elements (Flow Arrows, Step Badges, Captions)

    private func guideElementsSection(_ style: CompositeStyle) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            sectionTitle("步骤引导元素", icon: "arrow.right.circle")

            HStack {
                Toggle("子图间流程箭头 (→ / ↓)", isOn: Binding(
                    get: { style.showFlowArrows },
                    set: { val in state.mutateSelectedComposite { $0.style.showFlowArrows = val } }
                ))
                .font(.system(size: 11))
                .toggleStyle(.switch)
                .controlSize(.mini)

                Spacer()
                if style.showFlowArrows {
                    ColorPicker("", selection: Binding(
                        get: { Color(rgba: style.arrowColor) },
                        set: { c in state.mutateSelectedComposite { $0.style.arrowColor = c.toColorRGBA } }
                    ), supportsOpacity: false)
                    .labelsHidden()
                    .frame(width: 24)
                }
            }

            HStack {
                Text("步骤角标")
                    .font(.system(size: 11))
                Spacer()
                Picker("", selection: Binding(
                    get: { style.badgeStyle },
                    set: { bs in state.mutateSelectedComposite { $0.style.badgeStyle = bs } }
                )) {
                    ForEach(StepBadgeStyle.allCases) { bs in
                        Text(bs.displayName).tag(bs)
                    }
                }
                .labelsHidden()
                .controlSize(.small)
                .frame(width: 130)

                if style.badgeStyle != .none {
                    ColorPicker("", selection: Binding(
                        get: { Color(rgba: style.badgeColor) },
                        set: { c in state.mutateSelectedComposite { $0.style.badgeColor = c.toColorRGBA } }
                    ), supportsOpacity: false)
                    .labelsHidden()
                    .frame(width: 24)
                }
            }

            HStack {
                Toggle("显示每格底部单行图注", isOn: Binding(
                    get: { style.showCaptions },
                    set: { val in state.mutateSelectedComposite { $0.style.showCaptions = val } }
                ))
                .font(.system(size: 11))
                .toggleStyle(.switch)
                .controlSize(.mini)

                Spacer()
                if style.showCaptions {
                    ColorPicker("", selection: Binding(
                        get: { Color(rgba: style.captionColor) },
                        set: { c in state.mutateSelectedComposite { $0.style.captionColor = c.toColorRGBA } }
                    ), supportsOpacity: false)
                    .labelsHidden()
                    .frame(width: 24)
                }
            }
        }
    }

    // MARK: - 6. Dual-Layer Borders & Spacing

    private func bordersAndSpacingSection(_ style: CompositeStyle) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionTitle("间距与双层像素框", icon: "square.dashed")

            HStack {
                Text("子图间距")
                    .font(.system(size: 11))
                Spacer()
                Text("\(style.gapPx) px")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)
                Stepper("", value: Binding(
                    get: { style.gapPx },
                    set: { val in state.mutateSelectedComposite { $0.style.gapPx = max(0, min(80, val)) } }
                ), in: 0...80, step: 2)
                .labelsHidden()
                .controlSize(.small)
            }

            HStack {
                Text("画布内边距")
                    .font(.system(size: 11))
                Spacer()
                Text("\(style.outerPaddingPx) px")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)
                Stepper("", value: Binding(
                    get: { style.outerPaddingPx },
                    set: { val in state.mutateSelectedComposite { $0.style.outerPaddingPx = max(0, min(96, val)) } }
                ), in: 0...96, step: 2)
                .labelsHidden()
                .controlSize(.small)
            }

            HStack {
                Text("子图独立细框")
                    .font(.system(size: 11))
                Spacer()
                ForEach([0, 1, 2], id: \.self) { px in
                    Button("\(px)px") {
                        state.mutateSelectedComposite { $0.style.cellBorderWidthPx = px }
                    }
                    .buttonStyle(.bordered)
                    .tint(style.cellBorderWidthPx == px ? .purple : .secondary)
                    .controlSize(.mini)
                }
                ColorPicker("", selection: Binding(
                    get: { Color(rgba: style.cellBorderColor) },
                    set: { c in state.mutateSelectedComposite { $0.style.cellBorderColor = c.toColorRGBA } }
                ), supportsOpacity: false)
                .labelsHidden()
                .frame(width: 24)
            }

            HStack {
                Text("整图外围像素圈")
                    .font(.system(size: 11))
                Spacer()
                ForEach([0, 1, 2, 4], id: \.self) { px in
                    Button("\(px)px") {
                        state.mutateSelectedComposite { $0.style.outerBorderWidthPx = px }
                    }
                    .buttonStyle(.bordered)
                    .tint(style.outerBorderWidthPx == px ? .purple : .secondary)
                    .controlSize(.mini)
                }
                ColorPicker("", selection: Binding(
                    get: { Color(rgba: style.outerBorderColor) },
                    set: { c in state.mutateSelectedComposite { $0.style.outerBorderColor = c.toColorRGBA } }
                ), supportsOpacity: false)
                .labelsHidden()
                .frame(width: 24)
            }

            HStack {
                Text("画布底色（零透明）")
                    .font(.system(size: 11))
                Spacer()
                quickColorDots(
                    colors: [.pureWhite, .softPaper, ColorRGBA(hex: "#F3F4F6"), ColorRGBA(hex: "#111827")],
                    selected: style.canvasBackgroundColor
                ) { c in
                    state.mutateSelectedComposite { $0.style.canvasBackgroundColor = c }
                }
                ColorPicker("", selection: Binding(
                    get: { Color(rgba: style.canvasBackgroundColor) },
                    set: { c in state.mutateSelectedComposite { $0.style.canvasBackgroundColor = c.toColorRGBA } }
                ), supportsOpacity: false)
                .labelsHidden()
                .frame(width: 24)
            }
        }
    }

    // MARK: - 7. Export Spec

    private func exportSection(_ style: CompositeStyle) -> some View {
        let spec = style.exportSpec
        return VStack(alignment: .leading, spacing: 8) {
            sectionTitle("拼图导出规格", icon: "square.and.arrow.up")

            Picker("", selection: Binding(
                get: { spec.format },
                set: { fmt in state.mutateSelectedComposite { $0.style.exportSpec.format = fmt } }
            )) {
                ForEach(ExportFormat.allCases, id: \.self) { f in
                    Text(f.displayName).tag(f)
                }
            }
            .pickerStyle(.segmented)
            .controlSize(.small)

            Picker("", selection: Binding(
                get: {
                    switch spec.scaleMode {
                    case .original: return 0
                    case .logical1x: return 1
                    case .fixedWidth: return 2
                    case .maxWidth: return 3
                    }
                },
                set: { tag in
                    state.mutateSelectedComposite {
                        switch tag {
                        case 0: $0.style.exportSpec.scaleMode = .original
                        case 1: $0.style.exportSpec.scaleMode = .logical1x
                        case 2: $0.style.exportSpec.scaleMode = .fixedWidth(max(320, state.compositeExportWidthDraft))
                        default: $0.style.exportSpec.scaleMode = .maxWidth(max(320, state.compositeExportWidthDraft))
                        }
                    }
                }
            )) {
                Text("原图").tag(0)
                Text("1x").tag(1)
                Text("定宽").tag(2)
                Text("限宽").tag(3)
            }
            .pickerStyle(.segmented)
            .controlSize(.small)

            if case .fixedWidth = spec.scaleMode {
                HStack {
                    Text("输出总宽 (px)")
                        .font(.system(size: 11))
                    Spacer()
                    TextField("1440", value: $state.compositeExportWidthDraft, format: .number)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 72)
                        .controlSize(.small)
                        .onSubmit {
                            state.mutateSelectedComposite {
                                $0.style.exportSpec.scaleMode = .fixedWidth(max(320, state.compositeExportWidthDraft))
                            }
                        }
                    Button("应用") {
                        state.mutateSelectedComposite {
                            $0.style.exportSpec.scaleMode = .fixedWidth(max(320, state.compositeExportWidthDraft))
                        }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            } else if case .maxWidth = spec.scaleMode {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("最大总宽 (px)")
                            .font(.system(size: 11))
                        Spacer()
                        TextField("1440", value: $state.compositeExportWidthDraft, format: .number)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 72)
                            .controlSize(.small)
                            .onSubmit {
                                state.mutateSelectedComposite {
                                    $0.style.exportSpec.scaleMode = .maxWidth(max(320, state.compositeExportWidthDraft))
                                }
                            }
                        Button("应用") {
                            state.mutateSelectedComposite {
                                $0.style.exportSpec.scaleMode = .maxWidth(max(320, state.compositeExportWidthDraft))
                            }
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
                Text("命名模板")
                    .font(.system(size: 11))
                TextField("combo-{nn}", text: Binding(
                    get: { spec.filenameTemplate },
                    set: { val in state.mutateSelectedComposite { $0.style.exportSpec.filenameTemplate = val } }
                ))
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 11, design: .monospaced))
                .controlSize(.small)
            }
        }
    }

    private func sectionTitle(_ title: String, icon: String) -> some View {
        Label(title, systemImage: icon)
            .font(.system(size: 12, weight: .semibold))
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
                            Circle().stroke(isSelected ? Color.purple : Color.primary.opacity(0.25), lineWidth: isSelected ? 2 : 1)
                        )
                }
                .buttonStyle(.plain)
            }
        }
    }
}
