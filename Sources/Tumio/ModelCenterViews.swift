import AppKit
import SwiftUI

struct ModelsSettingsTab: View {
    @ObservedObject var model: AppModel
    @Binding var selectedTab: SettingsTab

    private var installedSpecs: [ModelSpec] {
        ModelCatalog.all.filter { model.installedModels[$0.id] != nil }
    }

    private var availableSpecs: [ModelSpec] {
        ModelCatalog.all.filter { model.installedModels[$0.id] == nil }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .center, spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("当前默认模型")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text(model.currentModelName)
                            .font(.title3.weight(.semibold))
                        if let spec = model.currentModel {
                            Text("\(spec.badgeText) · \(spec.stepsText) · \(spec.sizeText)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    if let profile = model.systemProfile {
                        Text("\(profile.memoryGB)GB 内存 · 磁盘剩余 \(formatGB(profile.freeDiskBytes))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(16)
                .background(
                    Color(hex: "#0F9F8F").opacity(0.08),
                    in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                )

                ModelUpdateSection(model: model)

                if !model.runtimeReady {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "wrench.and.screwdriver.fill")
                            .foregroundStyle(Color(hex: "#D97706"))
                        VStack(alignment: .leading, spacing: 2) {
                            Text("运行环境未就绪")
                                .font(.callout.weight(.medium))
                            Text("准备 Python / MLX / MFLUX 环境后才能下载模型和生成图片。")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("去准备运行环境") {
                            selectedTab = .general
                        }
                        .controlSize(.small)
                    }
                    .padding(10)
                    .background(
                        Color(hex: "#F59E0B").opacity(0.12),
                        in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                    )
                }

                if let error = model.downloadError {
                    DownloadErrorBanner(message: error) {
                        model.downloadError = nil
                    }
                }

                sectionTitle("已安装", subtitle: "选择一个作为默认模型；默认模型会用于下一次生成。")
                if installedSpecs.isEmpty {
                    Text("还没有安装模型。请从下方可下载列表中选择一个。")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 6)
                } else {
                    ForEach(installedSpecs) { spec in
                        ModelRowView(model: model, spec: spec)
                    }
                }

                sectionTitle("可下载", subtitle: "模型下载需要网络；下载完成后可在已安装列表中设为默认。")
                if availableSpecs.isEmpty {
                    Text("所有模型都已安装。")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 6)
                } else {
                    ForEach(availableSpecs) { spec in
                        ModelRowView(model: model, spec: spec)
                    }
                }

                HStack(spacing: 10) {
                    Button {
                        model.refreshModelState()
                        model.runSystemCheck()
                    } label: {
                        Label("重新扫描模型", systemImage: "arrow.clockwise")
                    }
                    .controlSize(.small)
                    .disabled(
                        model.systemCheckRunning
                            || model.isDownloadingModel
                            || model.isUpdatingModel
                            || model.appUpdateInstalling
                    )
                    Spacer()
                    Text("新模型目录：~/Library/Application Support/Tumio/Models/")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .textSelection(.enabled)
                }
            }
            .padding(22)
        }
    }

    private func sectionTitle(_ title: String, subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.headline)
            Text(subtitle)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

struct SystemCheckTab: View {
    @ObservedObject var model: AppModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("macOS 软硬件检查")
                            .font(.headline)
                        Text("只做本机检测；不会加载模型权重，也不会消耗 GPU 推理时间。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button {
                        model.runSystemCheck()
                    } label: {
                        Label("重新检测", systemImage: "arrow.clockwise")
                    }
                    .controlSize(.small)
                    .disabled(model.systemCheckRunning)
                }

                if model.systemCheckRunning {
                    HStack(spacing: 10) {
                        ProgressView()
                            .controlSize(.small)
                        Text("正在检测芯片、内存、磁盘和 Python / MFLUX 运行环境…")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 12)
                }

                if let error = model.systemCheckError {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                        Text(error)
                            .textSelection(.enabled)
                    }
                    .font(.caption)
                    .foregroundStyle(Color(hex: "#b45309"))
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        Color(hex: "#F59E0B").opacity(0.12),
                        in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                    )
                }

                if let profile = model.systemProfile {
                    SystemCheckDetailView(model: model, profile: profile)
                } else if !model.systemCheckRunning {
                    Text("尚未检测。点击右上角的“重新检测”。")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }

                Text("推荐规则：32GB 机器优先 4-bit；8-bit 只有在内存更充裕时才自动推荐。磁盘还会额外保留约 2GB 余量。")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
            .padding(22)
        }
    }
}

struct SystemCheckDetailView: View {
    @ObservedObject var model: AppModel
    let profile: SystemProfile

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                StatCard(icon: "cpu", title: "芯片", value: profile.chip, subtitle: profile.architecture == "arm64" ? "Apple Silicon · arm64" : profile.architecture)
                StatCard(icon: "memorychip", title: "统一内存", value: "\(profile.memoryGB)GB", subtitle: "决定可运行的模型档位")
                StatCard(icon: "airplayvideo", title: "GPU", value: profile.gpuCores.map { "\($0) 核" } ?? "未检测到", subtitle: profile.metalSupport ?? "Metal 信息不可用")
                StatCard(icon: "internaldrive", title: "可用磁盘", value: formatGB(profile.freeDiskBytes), subtitle: "下载模型前需保留 2GB 余量")
            }

            GroupBox {
                VStack(alignment: .leading, spacing: 10) {
                    infoRow("macOS", profile.macOSVersion)
                    infoRow("平台支持", profile.isAppleSilicon ? "Apple Silicon（受支持）" : "仅支持 Apple Silicon（Intel Mac 不受支持）")
                    infoRow("CPU 核数", "\(profile.cpuCores)")
                    infoRow("Python", profile.pythonVersion ?? "未检测到")
                    infoRow("MLX", profile.mlxVersion ?? "未检测到")
                    infoRow("MFLUX", profile.mfluxVersion ?? "未检测到")
                    infoRow("运行环境", profile.runtimeOK ? "正常，可加载 Qwen-Image-2.1" : (profile.pythonError ?? "异常"))
                    infoRow("检测时间", profile.checkedAt.formatted(date: .abbreviated, time: .shortened))
                }
                .padding(6)
            } label: {
                Label("软件与运行环境", systemImage: "gear")
                    .font(.headline)
            }

            if let spec = ModelCatalog.spec(for: model.recommendedModelID) {
                VStack(alignment: .leading, spacing: 5) {
                    Label("本机推荐", systemImage: "sparkles")
                        .font(.headline)
                    Text(spec.name)
                        .font(.title3.weight(.semibold))
                    Text(model.fit(for: spec).detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    Color(hex: "#0F9F8F").opacity(0.08),
                    in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                )
            }
        }
    }

    private func infoRow(_ label: String, _ value: String) -> some View {
        HStack(alignment: .top) {
            Text(label)
                .foregroundStyle(.secondary)
                .frame(width: 84, alignment: .leading)
            Text(value)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .font(.callout)
    }
}

struct StatCard: View {
    let icon: String
    let title: String
    let value: String
    let subtitle: String

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(Color(hex: "#0F9F8F"))
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(value)
                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                    .lineLimit(1)
                Text(subtitle)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .lineLimit(2)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            Color.primary.opacity(0.035),
            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
        )
    }
}

struct ModelRowView: View {
    @ObservedObject var model: AppModel
    let spec: ModelSpec
    @State private var confirmDelete = false

    private var install: InstalledModel? { model.installedModels[spec.id] }
    private var fit: ModelFit { model.fit(for: spec) }
    private var isDefault: Bool { model.defaultModelID == spec.id }
    private var isDownloading: Bool { model.downloadingModelID == spec.id }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(spec.name)
                            .font(.headline)
                        if isDefault {
                            ModelBadge(text: "当前默认", color: Color(hex: "#0F9F8F"))
                        }
                        if model.recommendedModelID == spec.id {
                            ModelBadge(text: "推荐", color: Color(hex: "#7C3AED"))
                        }
                    }
                    Text(spec.summary)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text("\(spec.badgeText) · \(spec.stepsText) · 参考图编辑\(spec.supportsReferenceImages ? "支持" : "不支持") · 约 \(spec.sizeText)")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
                Spacer(minLength: 4)
            }

            HStack(spacing: 8) {
                FitBadge(fit: fit)
                if let install, !install.isAppManaged {
                    Text("由 chatr_mlx 管理")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
                Spacer()

                if isDownloading {
                    Button("取消下载") {
                        model.cancelModelDownload()
                    }
                    .controlSize(.small)
                } else if install != nil {
                    if isDefault {
                        Label("使用中", systemImage: "checkmark.circle.fill")
                            .font(.caption)
                            .foregroundStyle(Color(hex: "#0F9F8F"))
                    } else {
                        Button("设为默认") {
                            model.setDefaultModel(spec.id)
                        }
                        .controlSize(.small)
                        .disabled(model.isGenerating || model.isUpdatingModel || model.appUpdateInstalling)
                    }
                    if let install, install.isAppManaged, !isDefault {
                        Button("删除", role: .destructive) {
                            confirmDelete = true
                        }
                        .controlSize(.small)
                        .disabled(
                            model.isGenerating
                                || model.isDownloadingModel
                                || model.isUpdatingModel
                                || model.appUpdateInstalling
                        )
                    }
                } else {
                    Button("下载并安装") {
                        model.startModelDownload(spec)
                    }
                    .controlSize(.small)
                    .disabled(
                        !fit.canInstall
                            || model.isDownloadingModel
                            || model.isUpdatingModel
                            || model.appUpdateInstalling
                            || !model.runtimeReady
                    )
                }
            }

            Text(fit.detail)
                .font(.caption2)
                .foregroundStyle(.tertiary)

            if isDownloading {
                ProgressView(value: model.downloadProgress, total: 1)
                    .progressViewStyle(.linear)
                HStack {
                    Text(model.downloadStatus)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Spacer()
                    Text("\(Int(model.downloadProgress * 100))%")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(14)
        .background(
            Color.primary.opacity(0.035),
            in: RoundedRectangle(cornerRadius: 14, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(isDefault ? Color(hex: "#0F9F8F").opacity(0.35) : Color.primary.opacity(0.07), lineWidth: 1)
        )
        .alert("删除 \(spec.name)？", isPresented: $confirmDelete) {
            Button("删除", role: .destructive) {
                model.deleteModel(spec.id)
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("删除后可以重新下载，下载文件会从 App 的模型目录移除。原 chatr_mlx 缓存不会被删除。")
        }
    }
}

struct FitBadge: View {
    let fit: ModelFit

    var body: some View {
        Text(fit.title)
            .font(.caption2.weight(.medium))
            .foregroundStyle(color)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(color.opacity(0.12), in: Capsule())
    }

    private var color: Color {
        switch fit.level {
        case .recommended: return Color(hex: "#0F9F8F")
        case .compatible: return .secondary
        case .optional: return Color(hex: "#D97706")
        case .insufficientMemory, .insufficientDisk, .unsupportedPlatform: return .red
        case .checking: return .secondary
        }
    }
}

struct ModelBadge: View {
    let text: String
    let color: Color

    var body: some View {
        Text(text)
            .font(.caption2.weight(.medium))
            .foregroundStyle(color)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(color.opacity(0.12), in: Capsule())
    }
}

struct DownloadErrorBanner: View {
    let message: String
    let dismiss: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
            Text("下载失败：\(message)")
                .textSelection(.enabled)
            Spacer()
            Button("关闭", action: dismiss)
                .buttonStyle(.plain)
                .font(.caption)
        }
        .font(.caption)
        .foregroundStyle(Color(hex: "#b45309"))
        .padding(10)
        .background(
            Color(hex: "#F59E0B").opacity(0.12),
            in: RoundedRectangle(cornerRadius: 10, style: .continuous)
        )
    }
}

struct OnboardingView: View {
    @ObservedObject var model: AppModel

    private var otherSpecs: [ModelSpec] {
        ModelCatalog.all.filter { $0.id != model.recommendedModelID }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("开始使用 Tumio")
                        .font(.title2.weight(.semibold))
                    Text("先检查本机，准备运行环境，再选择一个适合本机的本地生图模型。")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("稍后再说") {
                    model.dismissOnboarding()
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .font(.caption)
            }
            .padding(.horizontal, 24)
            .padding(.top, 20)
            .padding(.bottom, 14)

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if model.systemCheckRunning || model.systemProfile == nil {
                        HStack(spacing: 10) {
                            ProgressView()
                                .controlSize(.small)
                            Text("正在检测本机软硬件…")
                                .font(.callout)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 12)
                    } else if let profile = model.systemProfile {
                        SystemCheckSummaryView(profile: profile)
                    }

                    if let error = model.systemCheckError {
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: "exclamationmark.triangle.fill")
                            Text(error)
                        }
                        .font(.caption)
                        .foregroundStyle(Color(hex: "#b45309"))
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(
                            Color(hex: "#F59E0B").opacity(0.12),
                            in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                        )
                    }

                    if let profile = model.systemProfile {
                        if profile.isAppleSilicon && model.runtimeReady {
                            Text("第 2 步：选择模型")
                                .font(.headline)

                            if let error = model.downloadError {
                                DownloadErrorBanner(message: error) {
                                    model.downloadError = nil
                                }
                            }

                            if let recommended = ModelCatalog.spec(for: model.recommendedModelID) {
                                VStack(alignment: .leading, spacing: 8) {
                                    Text("为你推荐")
                                        .font(.headline)
                                    ModelRowView(model: model, spec: recommended)
                                }

                                VStack(alignment: .leading, spacing: 8) {
                                    Text("其他可选模型")
                                        .font(.headline)
                                    ForEach(otherSpecs) { spec in
                                        ModelRowView(model: model, spec: spec)
                                    }
                                }
                            } else {
                                Text("当前本机内存或磁盘空间不满足这些模型的建议要求。可以减少其他文件后重新检测。")
                                    .font(.callout)
                                    .foregroundStyle(.secondary)
                            }

                            Text("下载只在点击“下载并安装”后开始。关闭本窗口后，模型管理和系统检查仍可在设置中打开。")
                                .font(.caption)
                                .foregroundStyle(.tertiary)
                        } else if profile.isAppleSilicon {
                            Text("第 1 步：准备运行环境")
                                .font(.headline)
                            RuntimeSetupControls(model: model)
                        } else {
                            Text("设备兼容性")
                                .font(.headline)
                            RuntimeSetupControls(model: model)
                        }
                    } else if !model.systemCheckRunning {
                        RuntimeSetupControls(model: model)
                    }
                }
                .padding(24)
            }

            Divider()

            HStack {
                Button("重新检测") {
                    model.runSystemCheck()
                }
                .controlSize(.small)
                .disabled(
                    model.systemCheckRunning
                        || model.isPreparingEnvironment
                        || model.appUpdateInstalling
                )
                Spacer()
                if let spec = ModelCatalog.spec(for: model.recommendedModelID) {
                    Text("推荐：\(spec.name)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Button("稍后再说") {
                    model.dismissOnboarding()
                }
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 14)
        }
        .frame(width: 780, height: 760)
        .background(Color(nsColor: .windowBackgroundColor))
        .onAppear {
            if model.systemProfile == nil {
                model.runSystemCheck()
            }
        }
    }
}

struct RuntimeSetupControls: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let profile = model.systemProfile {
                if !profile.isAppleSilicon {
                    runtimeMessage(
                        icon: "xmark.octagon.fill",
                        title: "此 Mac 不受支持",
                        detail: "Tumio 需要 Apple Silicon（M 系列）和 MLX。目前检测到 \(profile.chip) / \(profile.architecture)。"
                    )
                } else if profile.runtimeOK {
                    runtimeReady(profile)
                } else {
                    runtimeSetup
                }
            } else if model.systemCheckRunning {
                HStack(spacing: 8) {
                    ProgressView()
                        .controlSize(.small)
                    Text(model.environmentSetupStatus.isEmpty ? "正在检查 Python / MLX / MFLUX…" : model.environmentSetupStatus)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            } else {
                HStack {
                    Text("尚未完成运行环境检查。")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("重新检测") {
                        model.refreshPythonCandidates()
                        model.runSystemCheck()
                    }
                    .controlSize(.small)
                }
            }
        }
    }

    private var pythonSelection: Binding<String> {
        Binding(
            get: {
                if model.supportedPythonCandidates.contains(where: { $0.path == model.pythonBasePath }) {
                    return model.pythonBasePath
                }
                return model.supportedPythonCandidates.first?.path ?? ""
            },
            set: { model.selectPythonBasePath($0) }
        )
    }

    private func runtimeReady(_ profile: SystemProfile) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Label("运行环境已就绪", systemImage: "checkmark.seal.fill")
                    .font(.callout.weight(.medium))
                    .foregroundStyle(Color(hex: "#0F9F8F"))
                Spacer()
                if let version = profile.mfluxVersion {
                    Text("mflux \(version)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
            Text("Python \(profile.pythonVersion ?? "?") · MLX \(profile.mlxVersion ?? "?") · \(model.pythonPath)")
                .font(.caption)
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
                .lineLimit(2)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            Color(hex: "#0F9F8F").opacity(0.08),
            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
        )
    }

    @ViewBuilder
    private var runtimeSetup: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let profile = model.systemProfile {
                runtimeMessage(
                    icon: "wrench.and.screwdriver.fill",
                    title: "需要准备运行环境",
                    detail: "当前没有完整可用的 Python / MLX / MFLUX 环境。检测到 \(profile.chip) · \(profile.memoryGB)GB。"
                )
            }

            if !model.pythonDiscoveryCompleted {
                HStack(spacing: 8) {
                    ProgressView()
                        .controlSize(.small)
                    Text("正在查找 Python 3.11+（Apple Silicon 原生）…")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            } else if model.supportedPythonCandidates.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("未找到可用的 Python")
                        .font(.callout.weight(.medium))
                    Text("需要 Apple Silicon 原生 Python 3.11+（建议 3.11–3.13）。macOS 自带的 /usr/bin/python3 可能版本过低；也可以用下面的按钮手动选择 Python。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    if !model.pythonCandidates.isEmpty {
                        Text("已检测到：" + model.pythonCandidates.prefix(4).map { "Python \($0.version) \($0.architecture)" }.joined(separator: " / "))
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                    HStack(spacing: 8) {
                        Button("选择 Python…") {
                            model.choosePythonBaseExecutable()
                        }
                        Button("重新查找") {
                            model.refreshPythonCandidates()
                            model.runSystemCheck()
                        }
                    }
                    .controlSize(.small)
                }
            } else {
                LabeledContent("基础 Python") {
                    HStack(spacing: 8) {
                        Picker("基础 Python", selection: pythonSelection) {
                            ForEach(model.supportedPythonCandidates) { candidate in
                                Text(candidate.displayName).tag(candidate.path)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.menu)
                        .frame(maxWidth: 420)
                        Button("选择…") {
                            model.choosePythonBaseExecutable()
                        }
                        .controlSize(.small)
                    }
                }

                if model.isPreparingEnvironment {
                    ProgressView(value: model.environmentSetupProgress, total: 1)
                        .progressViewStyle(.linear)
                    HStack {
                        Text(model.environmentSetupStatus)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                        Spacer()
                        Text("\(Int(model.environmentSetupProgress * 100))%")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                } else {
                    HStack(spacing: 8) {
                        Button("准备运行环境") {
                            model.prepareRuntime()
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(Color(hex: "#0F9F8F"))
                        .controlSize(.small)
                        .disabled(
                            !model.platformSupported
                                || model.isPreparingEnvironment
                                || model.appUpdateInstalling
                        )
                        Button("重新查找") {
                            model.refreshPythonCandidates()
                            model.runSystemCheck()
                        }
                        .controlSize(.small)
                    }
                }

                Text("会创建独立的虚拟环境：~/Library/Application Support/Tumio/Engine/venv，然后安装 mflux \(PythonEnvironmentInstaller.mfluxVersion)。不会改动系统 Python。需要联网，首次安装可能几分钟。")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if let error = model.environmentSetupError {
                ScrollView {
                    Text(error)
                        .font(.system(size: 10, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 120)
                .padding(8)
                .background(
                    Color.red.opacity(0.08),
                    in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                )
            }
        }
    }

    private func runtimeMessage(icon: String, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: icon)
                .foregroundStyle(Color(hex: "#D97706"))
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.callout.weight(.medium))
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            Color(hex: "#F59E0B").opacity(0.10),
            in: RoundedRectangle(cornerRadius: 10, style: .continuous)
        )
    }
}

struct SystemCheckSummaryView: View {
    let profile: SystemProfile

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("本机检查")
                .font(.headline)
            HStack(spacing: 8) {
                SummaryChip(icon: "cpu", text: profile.chip)
                SummaryChip(icon: "memorychip", text: "\(profile.memoryGB)GB")
                SummaryChip(icon: "airplayvideo", text: "\(profile.gpuCores.map(String.init) ?? "?") GPU")
                SummaryChip(icon: "internaldrive", text: "磁盘剩余 \(formatGB(profile.freeDiskBytes))")
            }
            Text("\(profile.macOSVersion) · \(profile.architecture) · Python/MFLUX \(profile.runtimeOK ? "正常" : "异常")")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            Color.primary.opacity(0.035),
            in: RoundedRectangle(cornerRadius: 14, style: .continuous)
        )
    }
}

struct SummaryChip: View {
    let icon: String
    let text: String

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: icon)
                .font(.caption2)
            Text(text)
                .font(.caption)
                .lineLimit(1)
        }
        .foregroundStyle(.secondary)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(Color.primary.opacity(0.06), in: Capsule())
    }
}

func formatGB(_ bytes: Int64) -> String {
    String(format: "%.1f GB", Double(bytes) / 1_000_000_000)
}
