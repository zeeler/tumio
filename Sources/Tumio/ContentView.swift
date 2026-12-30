import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @StateObject private var model = AppModel()
    @State private var showSettings = false

    private var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.5.0"
    }

    var body: some View {
        VStack(spacing: 0) {
            HeaderView(version: appVersion, model: model) {
                showSettings = true
            }
            Divider()
            if !model.modelCheckCompleted || model.currentInstall == nil || model.modelNotice != nil {
                ModelStatusBanner(model: model)
                    .padding(.horizontal, 20)
                    .padding(.top, 12)
            }
            GeometryReader { geometry in
                let columnWidth = max(0, (geometry.size.width - 18) / 2)
                HStack(alignment: .top, spacing: 18) {
                    ScrollView(.vertical) {
                        VStack(alignment: .leading, spacing: 14) {
                            ReferenceSection(model: model)
                            PromptSection(model: model)
                            ControlSection(model: model)
                            AdvancedSection(model: model)
                            LogSection(model: model)
                        }
                        .frame(width: columnWidth, alignment: .topLeading)
                        .padding(.bottom, 2)
                    }
                    .scrollIndicators(.automatic)
                    .frame(width: columnWidth, height: geometry.size.height, alignment: .topLeading)

                    ResultPanel(model: model)
                        .frame(width: columnWidth, height: geometry.size.height, alignment: .topLeading)
                }
            }
            .padding(20)
        }
        .frame(minWidth: 1080, minHeight: 880)
        .background(Color(nsColor: .windowBackgroundColor))
        .sheet(isPresented: $showSettings) {
            SettingsView(model: model)
        }
        .sheet(isPresented: $model.showOnboarding) {
            OnboardingView(model: model)
        }
        .onAppear {
            if model.logs.isEmpty {
                model.appendLog("Tumio v\(appVersion) 已启动")
            }
            model.bootstrap()
        }
    }
}

struct HeaderView: View {
    let version: String
    @ObservedObject var model: AppModel
    let onSettings: () -> Void

    var body: some View {
        HStack(spacing: 14) {
            LogoView()
                .frame(width: 54, height: 54)
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("Tumio")
                    .font(.system(size: 30, weight: .heavy, design: .rounded))
                    .foregroundStyle(
                        LinearGradient(
                            colors: [
                                Color(hex: "#0EA5E9"),
                                Color(hex: "#14B8A6"),
                                Color(hex: "#22C55E")
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                Text("图苗")
                    .font(.system(size: 27, weight: .heavy, design: .rounded))
                    .foregroundStyle(
                        LinearGradient(
                            colors: [
                                Color(hex: "#F97316"),
                                Color(hex: "#EC4899"),
                                Color(hex: "#8B5CF6")
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                Text("v\(version)")
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color.primary.opacity(0.06), in: Capsule())
            }
            Spacer()
            if let update = model.availableAppUpdate {
                HStack(spacing: 8) {
                    if model.appUpdateInstalling {
                        ProgressView()
                            .controlSize(.small)
                        Text(model.appUpdateStatus.isEmpty ? "正在更新应用…" : model.appUpdateStatus)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    } else {
                        Text("发现新版本 v\(update.versionText)")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(Color(hex: "#B45309"))
                            .lineLimit(1)
                            .help(update.notes.isEmpty ? update.name : update.notes)
                        Button("更新") {
                            model.installAvailableAppUpdate()
                        }
                        .controlSize(.small)
                        .buttonStyle(.borderedProminent)
                        .tint(Color(hex: "#0EA5E9"))
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(
                    Color(hex: "#F59E0B").opacity(0.13),
                    in: Capsule()
                )
            }
            Button(action: onSettings) {
                Image(systemName: "gearshape")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(width: 30, height: 30)
                    .background(Color.primary.opacity(0.06), in: Circle())
            }
            .buttonStyle(.plain)
            .help("设置")
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 14)
        .background(.background)
        .alert(
            "无法更新 Tumio",
            isPresented: Binding(
                get: { model.appUpdateError != nil },
                set: { newValue in
                    if !newValue { model.clearAppUpdateError() }
                }
            )
        ) {
            Button("好") {
                model.clearAppUpdateError()
            }
        } message: {
            Text(model.appUpdateError ?? "")
        }
    }
}

struct LogoView: View {
    private static let logoImage: NSImage? = {
        guard let url = Bundle.main.url(forResource: "logo", withExtension: "png") else { return nil }
        return NSImage(contentsOf: url)
    }()

    var body: some View {
        Group {
            if let image = Self.logoImage {
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
            } else {
                ZStack {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [Color(hex: "#0EA5E9"), Color(hex: "#22C55E"), Color(hex: "#F59E0B")],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                    Image(systemName: "camera.macro")
                        .font(.system(size: 24, weight: .semibold))
                        .foregroundStyle(.white)
                }
            }
        }
        .shadow(color: .black.opacity(0.12), radius: 4, x: 0, y: 2)
    }
}

struct ModelStatusBanner: View {
    @ObservedObject var model: AppModel

    var body: some View {
        HStack(spacing: 10) {
            if !model.modelCheckCompleted {
                ProgressView()
                    .controlSize(.small)
                Text("正在检查本地模型…")
                    .font(.callout)
                Spacer()
            } else if model.currentInstall == nil {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(Color(hex: "#D97706"))
                Text("未安装可用的本地模型。请先选择并下载一个模型。")
                    .font(.callout)
                Spacer()
                Button("选择模型…") {
                    model.presentOnboarding()
                }
                .controlSize(.small)
            } else if let notice = model.modelNotice {
                Image(systemName: "arrow.triangle.2.circlepath")
                    .foregroundStyle(Color(hex: "#D97706"))
                Text(notice)
                    .font(.callout)
                Spacer()
                Button("知道了") {
                    model.modelNotice = nil
                }
                .buttonStyle(.plain)
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(
            Color(hex: "#F59E0B").opacity(0.12),
            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(Color(hex: "#F59E0B").opacity(0.25), lineWidth: 1)
        )
    }
}

struct ReferenceSection: View {
    @ObservedObject var model: AppModel
    @State private var draggingID: UUID?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Label("参考图片", systemImage: "photo.stack")
                    .font(.headline)
                Text("\(model.references.count)/6")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2)
                    .background(Color.primary.opacity(0.06), in: Capsule())
                Spacer()
                if !model.references.isEmpty {
                    Button("清空") {
                        model.clearReferences()
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .font(.caption)
                    .disabled(model.isGenerating)
                }
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(Array(model.references.enumerated()), id: \.element.id) { index, reference in
                        ReferenceThumbnail(
                            reference: reference,
                            index: index,
                            total: model.references.count,
                            model: model,
                            draggingID: $draggingID
                        )
                    }
                    if model.references.count < 6 {
                        Button {
                            model.chooseReferences()
                        } label: {
                            VStack(spacing: 8) {
                                Image(systemName: "plus")
                                    .font(.system(size: 22, weight: .medium))
                                Text("添加图片")
                                    .font(.caption)
                            }
                            .foregroundStyle(.secondary)
                            .frame(width: 102, height: 126)
                            .background(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .strokeBorder(style: StrokeStyle(lineWidth: 1.2, dash: [6, 4]))
                                    .foregroundStyle(Color.secondary.opacity(0.45))
                            )
                            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .disabled(model.isGenerating)
                        .accessibilityLabel("添加参考图片")
                        .help("添加参考图片（支持 PNG / JPEG / WebP / HEIC 等）")
                    }
                }
                .padding(.vertical, 2)
            }
            .frame(height: 132)

            Text(verbatim: model.currentModel?.isFlux3ImageKlein == true
                 ? "0 张 = 纯文生图；1–6 张 = 参考图编辑。FLUX 3 请写完整的场景描述（人物、服装、姿势、背景、光线），不要使用 Qwen 的 <image1> 标签；拖动可调整顺序。"
                 : "0 张 = 纯文生图；1–6 张 = 参考图编辑。多张图请用 <image1>、<image2>… 指代（1 张图直接描述即可）；拖动可调整顺序。")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .tumioCard()
    }
}

struct ReferenceThumbnail: View {
    let reference: ReferenceImage
    let index: Int
    let total: Int
    @ObservedObject var model: AppModel
    @Binding var draggingID: UUID?

    var body: some View {
        ZStack(alignment: .topLeading) {
            Image(nsImage: reference.image)
                .resizable()
                .scaledToFill()
                .frame(width: 102, height: 126)
                .clipped()
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(Color.primary.opacity(0.10), lineWidth: 1)
                )

            Text("\(index + 1)")
                .font(.system(size: 11, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
                .frame(width: 22, height: 22)
                .background(Color.black.opacity(0.65), in: Circle())
                .padding(6)

            if !model.isGenerating {
                Button {
                    model.removeReference(reference.id)
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 18))
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.white, Color.black.opacity(0.68))
                }
                .buttonStyle(.plain)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                .padding(4)
                .help("移除")
            }
        }
        .frame(width: 102, height: 126)
        .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .onDrag {
            draggingID = reference.id
            return NSItemProvider(object: reference.id.uuidString as NSString)
        }
        .onDrop(
            of: [UTType.text],
            delegate: ReferenceDropDelegate(
                targetID: reference.id,
                model: model,
                draggingID: $draggingID
            )
        )
        .contextMenu {
            Button("前移") {
                model.moveReference(from: index, to: max(0, index - 1))
            }
            .disabled(index == 0 || model.isGenerating)
            Button("后移") {
                model.moveReference(from: index, to: min(total - 1, index + 1))
            }
            .disabled(index >= total - 1 || model.isGenerating)
            Divider()
            Button("移除", role: .destructive) {
                model.removeReference(reference.id)
            }
            .disabled(model.isGenerating)
        }
        .help("第 \(index + 1) 张参考图；拖动排序")
    }
}

struct ReferenceDropDelegate: DropDelegate {
    let targetID: UUID
    let model: AppModel
    @Binding var draggingID: UUID?

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: .move)
    }

    func dropEntered(info: DropInfo) {
        guard let draggingID,
              draggingID != targetID,
              let from = model.references.firstIndex(where: { $0.id == draggingID }),
              let to = model.references.firstIndex(where: { $0.id == targetID }),
              !model.isGenerating else { return }
        model.moveReference(from: from, to: to)
    }

    func performDrop(info: DropInfo) -> Bool {
        draggingID = nil
        return true
    }
}

struct PromptSection: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Label("提示词", systemImage: "text.alignleft")
                    .font(.headline)
                Spacer()
                HStack(spacing: 6) {
                    PromptSourceButton(
                        title: "录入",
                        isSelected: model.promptMode == .manual,
                        isDisabled: model.isGenerating
                            || (model.promptMode != nil && model.promptMode != .manual)
                    ) {
                        model.selectPromptMode(.manual)
                    }
                    PromptSourceButton(
                        title: "导入文件",
                        isSelected: model.promptMode == .file,
                        isDisabled: model.isGenerating
                            || (model.promptMode != nil && model.promptMode != .file)
                    ) {
                        model.selectPromptMode(.file)
                    }
                    if model.promptMode != nil {
                        Button("重新选择") {
                            model.resetPromptMode()
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Color(hex: "#0F9F8F"))
                        .disabled(model.isGenerating)
                        .help("清除当前方式；已录入或导入的内容会保留")
                    }
                }
            }

            switch model.promptMode {
            case .some(.manual):
                ZStack(alignment: .topLeading) {
                    TextEditor(text: $model.manualPrompt)
                        .font(.system(size: 13))
                        .scrollContentBackground(.hidden)
                        .padding(8)
                        .background(
                            Color.primary.opacity(0.045),
                            in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .stroke(Color.primary.opacity(0.06), lineWidth: 1)
                        )
                    if model.manualPrompt.isEmpty {
                        Text("在这里输入提示词，描述主体、环境、镜头、光线和风格……")
                            .font(.system(size: 12))
                            .foregroundStyle(.tertiary)
                            .padding(.horizontal, 15)
                            .padding(.vertical, 17)
                            .allowsHitTesting(false)
                    }
                }
                .frame(height: 170)
            case .some(.file):
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 10) {
                        Button {
                            model.choosePromptFile()
                        } label: {
                            Label(model.promptFileName == nil ? "选择提示词文件…" : "更换文件…",
                                  systemImage: "doc.text")
                        }
                        .controlSize(.small)
                        .disabled(model.isGenerating)
                        if let name = model.promptFileName {
                            Text(name)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        } else {
                            Text("尚未选择")
                                .font(.caption)
                                .foregroundStyle(.tertiary)
                        }
                        Spacer()
                        Label("只读", systemImage: "lock")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                    if model.promptFileText.isEmpty {
                        Text("选择一个 UTF-8 编码的 .txt 提示词文件，内容会在这里预览。")
                            .font(.system(size: 12))
                            .foregroundStyle(.tertiary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .frame(height: 128)
                            .padding(10)
                            .background(
                                Color.primary.opacity(0.035),
                                in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                            )
                    } else {
                        ScrollView {
                            Text(model.promptFileText)
                                .font(.system(size: 13))
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(10)
                        }
                        .frame(height: 138)
                        .background(
                            Color.primary.opacity(0.035),
                            in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                        )
                    }
                }
            case .none:
                VStack(spacing: 8) {
                    Image(systemName: "cursorarrow.click.2")
                        .font(.system(size: 24, weight: .light))
                        .foregroundStyle(Color.secondary.opacity(0.55))
                    Text("请选择一种提示词方式")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    Text("“录入”可直接编辑并随时修改；“导入文件”展示的文本只读。")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .frame(height: 170)
                .background(
                    Color.primary.opacity(0.025),
                    in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                )
            }

            HStack(spacing: 6) {
                Text("\(model.activePrompt.count) 字符")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.tertiary)
                Spacer()
                Text(model.references.isEmpty ? "0 张参考图：将走纯文生图" : "\(model.references.count) 张参考图：将走参考图编辑")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if !model.references.isEmpty, model.autoOptimizePrompt {
                if model.promptOptimizationAvailable {
                    HStack(alignment: .top, spacing: 6) {
                        Image(systemName: "wand.and.stars")
                            .font(.caption2)
                        Text("点击生成后会先用当前 Qwen 模型内置的视觉编码器查看参考图，必要时自动补充或改写提示词。")
                            .font(.caption2)
                    }
                    .foregroundStyle(.secondary)
                } else if let message = model.promptOptimizationSetupMessage {
                    Text(message)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .tumioCard()
    }
}

struct PromptSourceButton: View {
    let title: String
    let isSelected: Bool
    let isDisabled: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: isSelected ? "circle.inset.filled" : "circle")
                    .font(.system(size: 12, weight: .medium))
                Text(title)
                    .font(.system(size: 12, weight: .medium))
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .foregroundStyle(isSelected ? Color(hex: "#0F9F8F") : Color.primary)
            .background(
                isSelected
                    ? Color(hex: "#0F9F8F").opacity(0.15)
                    : Color.primary.opacity(0.06),
                in: Capsule()
            )
            .overlay(
                Capsule()
                    .stroke(isSelected ? Color(hex: "#0F9F8F").opacity(0.45) : Color.clear, lineWidth: 1)
            )
            .opacity(isDisabled ? 0.35 : 1)
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
        .help(isDisabled ? "该方式已锁定；点“重新选择”可切换" : "选择\(title)")
    }
}

struct ControlSection: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: "cube.box")
                    .font(.caption)
                Text("默认模型：\(model.currentModelName)")
                    .font(.caption)
                Spacer()
            }
            .foregroundStyle(.secondary)

            HStack(spacing: 12) {
                Text("输出比例")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Picker("输出比例", selection: $model.outputAspect) {
                    ForEach(OutputAspect.allCases) { aspect in
                        Text(aspect.label).tag(aspect)
                    }
                }
                .labelsHidden()
                .frame(width: 200)
                .disabled(model.isGenerating)

                Spacer()

                if model.isGenerating {
                    Button("取消") {
                        model.cancelGeneration()
                    }
                    .controlSize(.large)
                }
                Button {
                    model.generate()
                } label: {
                    Label("生成图片", systemImage: "sparkles")
                        .font(.system(size: 13, weight: .semibold))
                        .padding(.horizontal, 8)
                }
                .buttonStyle(.borderedProminent)
                .tint(Color(hex: "#0F9F8F"))
                .controlSize(.large)
                .disabled(!model.canGenerate)
                .keyboardShortcut(.return, modifiers: [.command])
                .help("⌘↩ 生成")
            }

            if model.isGenerating || model.progress > 0 {
                ProgressView(value: model.progress, total: 1)
                    .progressViewStyle(.linear)
                    .tint(Color(hex: "#10B981"))
                HStack {
                    Text(model.status)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Spacer()
                    Text("\(Int(model.progress * 100))%")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
        }
        .tumioCard()
    }
}

struct AdvancedSection: View {
    @ObservedObject var model: AppModel

    var body: some View {
        DisclosureGroup(isExpanded: $model.advancedExpanded) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    Text("步数")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    Picker("步数", selection: $model.steps) {
                        ForEach(model.stepsOptions, id: \.self) { step in
                            Text(step == 8 ? "8 步（默认）" : (step == 35 ? "35 步（慢）" : "\(step) 步"))
                                .tag(step)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .frame(width: 270)
                    .disabled(model.isGenerating)
                }

                HStack(spacing: 10) {
                    Text("Seed")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    TextField("Seed", value: $model.seed, format: .number)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 110)
                        .disabled(model.isGenerating)
                    Button("随机") {
                        model.randomizeSeed()
                    }
                    .controlSize(.small)
                    .disabled(model.isGenerating)

                    Spacer()

                    Toggle("float16 计算", isOn: $model.computeFloat16)
                        .toggleStyle(.switch)
                        .disabled(model.isGenerating)
                    Toggle("low-ram", isOn: $model.lowRAM)
                        .toggleStyle(.switch)
                        .disabled(model.isGenerating)
                }

                Toggle(
                    "参考图提示词自动优化",
                    isOn: Binding(
                        get: { model.autoOptimizePrompt },
                        set: { model.setAutoOptimizePrompt($0) }
                    )
                )
                .toggleStyle(.switch)
                .disabled(model.isGenerating || !model.promptOptimizationAvailable)

                Text("\(model.currentModelStepNote) float16 对 M1 系列可提速，画面会有轻微变化；low-ram 用于降低 32GB 机器的峰值内存。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                if let message = model.promptOptimizationSetupMessage {
                    Text(message)
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Text(verbatim: "开启“参考图提示词自动优化”后，Qwen-Image-2.1 的参考图编辑会在加载模型后先用当前模型的视觉编码器读图审查提示词；不充分时改写成包含 <image1> 等索引的详细描述，并处理跨参考图的遮挡冲突与姿势优先级。会增加约 30–45 秒。FLUX 3 不支持内置提示词审查。")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.top, 10)
        } label: {
            Label("高级设置", systemImage: "slider.horizontal.3")
                .font(.callout.weight(.medium))
        }
        .tumioCard()
    }
}

struct LogSection: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("日志", systemImage: "terminal")
                    .font(.headline)
                Spacer()
                Text("简单运行记录")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
            LogView(logs: model.logs)
                .frame(height: 112)
        }
        .tumioCard()
    }
}

struct LogView: View {
    let logs: [LogEntry]

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 4) {
                    if logs.isEmpty {
                        Text("等待生成…")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(.tertiary)
                    } else {
                        ForEach(logs) { entry in
                            Text("\(entry.time)  \(entry.message)")
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .id(entry.id)
                        }
                    }
                }
                .padding(10)
            }
            .background(
                Color.primary.opacity(0.045),
                in: RoundedRectangle(cornerRadius: 10, style: .continuous)
            )
            .onChange(of: logs.count) { _, _ in
                guard let last = logs.last else { return }
                withAnimation(.easeOut(duration: 0.15)) {
                    proxy.scrollTo(last.id, anchor: .bottom)
                }
            }
        }
    }
}

struct ResultPanel: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("结果", systemImage: "photo")
                    .font(.headline)
                Spacer()
                if model.resultURL != nil {
                    Button {
                        model.revealResultInFinder()
                    } label: {
                        Label("在 Finder 中显示", systemImage: "folder")
                            .font(.caption)
                    }
                    .controlSize(.small)
                }
            }

            ZStack {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color.primary.opacity(0.035))
                if let image = model.resultImage {
                    Image(nsImage: image)
                        .resizable()
                        .interpolation(.high)
                        .scaledToFit()
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .padding(6)
                } else {
                    VStack(spacing: 10) {
                        Image(systemName: "photo.on.rectangle.angled")
                            .font(.system(size: 38, weight: .light))
                            .foregroundStyle(Color.secondary.opacity(0.55))
                        Text("生成结果会显示在这里")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                        Text(model.outputSize)
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.tertiary)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            if let metrics = model.resultMetrics {
                GenerationMetricsView(metrics: metrics, modelName: metrics.modelName ?? model.currentModelName)
            }

            if model.promptWasOptimized, let prompt = model.optimizedPrompt {
                OptimizedPromptView(
                    prompt: prompt,
                    reason: model.promptAuditReason,
                    seconds: model.promptOptimizationSeconds
                )
            }

            if let url = model.resultURL {
                Text(url.lastPathComponent)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .textSelection(.enabled)
                Text(url.deletingLastPathComponent().path)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .textSelection(.enabled)
            } else {
                Text("输出目录：\(model.outputDirectory)")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .lineLimit(2)
                    .textSelection(.enabled)
            }
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(.regularMaterial)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(Color.primary.opacity(0.08), lineWidth: 1)
        )
    }
}

struct GenerationMetricsView: View {
    let metrics: GenerationMetrics
    let modelName: String

    private let columns = [
        GridItem(.flexible(), spacing: 8),
        GridItem(.flexible(), spacing: 8)
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("本次生成")
                .font(.caption)
                .foregroundStyle(.secondary)

            LazyVGrid(columns: columns, spacing: 8) {
                MetricTile(
                    title: "总耗时",
                    value: String(format: "%.1f 秒", metrics.totalSeconds),
                    subtitle: timeSubtitle
                )

                if let memory = metrics.peakMemoryGB {
                    MetricTile(
                        title: "峰值内存",
                        value: String(format: "%.1f GB", memory),
                        subtitle: "MLX 峰值统一内存"
                    )
                }

                if let cpuAverage = metrics.cpuAverageCores {
                    MetricTile(
                        title: "CPU 平均",
                        value: String(format: "%.1f 核", cpuAverage),
                        subtitle: metrics.cpuSeconds.map { String(format: "CPU 时间 %.1f 秒", $0) } ?? "生成期间均值"
                    )
                }

                if let gpuAverage = metrics.gpuAveragePercent {
                    MetricTile(
                        title: "GPU 利用率",
                        value: "平均 \(Int(gpuAverage.rounded()))%",
                        subtitle: "峰值 \(Int((metrics.gpuPeakPercent ?? gpuAverage).rounded()))% · 全机"
                    )
                }
            }

            if let steps = metrics.steps, let width = metrics.width, let height = metrics.height {
                Text("\(steps) 步 · \(width)×\(height) · \(modelName)")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .lineLimit(2)
            }
        }
        .padding(10)
        .background(
            Color.primary.opacity(0.035),
            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
        )
    }

    private var timeSubtitle: String {
        var parts: [String] = []
        if let generation = metrics.generationSeconds {
            parts.append(String(format: "生成 %.1f 秒", generation))
        }
        if let load = metrics.loadSeconds {
            parts.append(String(format: "加载 %.1f 秒", load))
        }
        if let promptSeconds = metrics.promptOptimizationSeconds, promptSeconds > 0.05 {
            let label = metrics.promptWasOptimized ? "优化提示词" : "检查提示词"
            parts.append(String(format: "\(label) %.1f 秒", promptSeconds))
        }
        if parts.isEmpty {
            parts.append(minutesText)
        } else if metrics.totalSeconds >= 60 {
            parts.append(minutesText)
        }
        return parts.joined(separator: " · ")
    }

    private var minutesText: String {
        let minutes = Int(metrics.totalSeconds) / 60
        let seconds = Int(metrics.totalSeconds) % 60
        return minutes > 0 ? "\(minutes) 分 \(seconds) 秒" : "不到 1 分钟"
    }
}

struct OptimizedPromptView: View {
    let prompt: String
    let reason: String?
    let seconds: Double?

    @State private var expanded = false

    var body: some View {
        DisclosureGroup(isExpanded: $expanded) {
            VStack(alignment: .leading, spacing: 6) {
                if let reason, !reason.isEmpty {
                    Text(reason)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                ScrollView {
                    Text(prompt)
                        .font(.system(size: 12))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 120)
                .padding(8)
                .background(
                    Color.primary.opacity(0.035),
                    in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                )
                Text("仅用于本次生成，输入框里的原提示词没有改动。")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
            .padding(.top, 6)
        } label: {
            Label(
                seconds.map { String(format: "提示词已根据参考图自动优化（%.1f 秒）", $0) }
                    ?? "提示词已根据参考图自动优化",
                systemImage: "wand.and.stars"
            )
            .font(.caption.weight(.medium))
            .foregroundStyle(Color(hex: "#0F9F8F"))
        }
        .padding(10)
        .background(
            Color(hex: "#0F9F8F").opacity(0.07),
            in: RoundedRectangle(cornerRadius: 10, style: .continuous)
        )
    }
}

struct MetricTile: View {
    let title: String
    let value: String
    let subtitle: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 15, weight: .semibold, design: .rounded))
                .lineLimit(1)
                .minimumScaleFactor(0.80)
            Text(subtitle)
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            Color.primary.opacity(0.04),
            in: RoundedRectangle(cornerRadius: 9, style: .continuous)
        )
    }
}
