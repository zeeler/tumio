import AppKit
import Combine
import Foundation
import SwiftUI
import UniformTypeIdentifiers

enum AppDefaults {
    static let home = FileManager.default.homeDirectoryForCurrentUser.path
    static let legacyDataDirectory = home + "/Documents/ds_projects/ai_for_beginner/chatr_mlx"
    static let legacyPythonPath = legacyDataDirectory + "/.venv/bin/python"
    static let dataDirectory = home + "/Library/Application Support/Tumio/Engine"
    static let pythonPath = dataDirectory + "/venv/bin/python"
    static let outputDirectory = home + "/Pictures/Tumio"
    static let automaticDownloadEndpoints = [
        "https://huggingface.co",
        "https://hf-mirror.com",
        "https://hf-mirror.net"
    ]

    static var hasLegacyEnvironment: Bool {
        FileManager.default.fileExists(atPath: legacyPythonPath)
            || FileManager.default.fileExists(atPath: legacyDataDirectory + "/hf_cache")
    }

    static func register() {
        let defaults = UserDefaults.standard
        defaults.register(defaults: [
            "outputDirectory": outputDirectory,
            "downloadEndpoint": "auto",
            "autoOptimizePrompt": true
        ])
        // Existing development installs keep their chatr_mlx environment.
        // Fresh installs use the app-managed engine below Application Support.
        if defaults.object(forKey: "backendDataDirectory") == nil {
            defaults.set(hasLegacyEnvironment ? legacyDataDirectory : dataDirectory, forKey: "backendDataDirectory")
        }
        if defaults.object(forKey: "backendPythonPath") == nil {
            defaults.set(hasLegacyEnvironment ? legacyPythonPath : pythonPath, forKey: "backendPythonPath")
        }
        try? FileManager.default.createDirectory(atPath: dataDirectory, withIntermediateDirectories: true)
    }
}

enum PromptMode: String, CaseIterable, Identifiable {
    case manual = "录入"
    case file = "导入文件"
    var id: String { rawValue }
}

enum OutputAspect: String, CaseIterable, Identifiable {
    case square = "1:1"
    case portrait = "3:4"
    case landscape = "4:3"
    case story = "9:16"
    case wide = "16:9"

    var id: String { rawValue }

    var width: Int {
        switch self {
        case .square: 1024
        case .portrait: 864
        case .landscape: 1152
        case .story: 576
        case .wide: 1024
        }
    }

    var height: Int {
        switch self {
        case .square: 1024
        case .portrait: 1152
        case .landscape: 864
        case .story: 1024
        case .wide: 576
        }
    }

    var label: String { "\(rawValue)   \(width)×\(height)" }
}

struct ReferenceImage: Identifiable {
    let id = UUID()
    let image: NSImage
    let pngData: Data
}

struct LogEntry: Identifiable {
    let id = UUID()
    let time: String
    let message: String
}

struct BackendEvent: Decodable {
    let type: String
    let stage: String?
    let message: String?
    let value: Double?
    let current: Int?
    let total: Int?
    let image: String?
    let seed: Int?
    let totalSeconds: Double?
    let generationSeconds: Double?
    let loadSeconds: Double?
    let peakMemoryGB: Double?
    let cpuSeconds: Double?
    let cpuAverageCores: Double?
    let processPeakRSSGB: Double?
    let steps: Int?
    let width: Int?
    let height: Int?
    let promptUsed: String?
    let promptOptimized: Bool?
    let promptOptimizationSeconds: Double?
    let promptAuditReason: String?

    enum CodingKeys: String, CodingKey {
        case type, stage, message, value, current, total, image, seed
        case steps, width, height
        case totalSeconds = "total_seconds"
        case generationSeconds = "generation_seconds"
        case loadSeconds = "load_seconds"
        case peakMemoryGB = "peak_memory_gb"
        case cpuSeconds = "cpu_seconds"
        case cpuAverageCores = "cpu_avg_cores"
        case processPeakRSSGB = "process_peak_rss_gb"
        case promptUsed = "prompt_used"
        case promptOptimized = "prompt_optimized"
        case promptOptimizationSeconds = "prompt_optimization_seconds"
        case promptAuditReason = "prompt_audit_reason"
    }
}

struct GenerationMetrics: Equatable {
    let totalSeconds: Double
    let generationSeconds: Double?
    let loadSeconds: Double?
    let peakMemoryGB: Double?
    let cpuSeconds: Double?
    let cpuAverageCores: Double?
    let processPeakRSSGB: Double?
    let gpuAveragePercent: Double?
    let gpuPeakPercent: Double?
    let steps: Int?
    let width: Int?
    let height: Int?
    let modelName: String?
    let promptWasOptimized: Bool
    let promptOptimizationSeconds: Double?
}

final class LockedText {
    private let lock = NSLock()
    private var value = ""

    func append(_ text: String) {
        lock.lock()
        value.append(text)
        if value.count > 20_000 { value = String(value.suffix(20_000)) }
        lock.unlock()
    }

    func tail(_ count: Int = 2_000) -> String {
        lock.lock()
        defer { lock.unlock() }
        return String(value.suffix(count))
    }
}

final class LineReader {
    private var buffer = Data()
    private let onLine: (String) -> Void

    init(onLine: @escaping (String) -> Void) {
        self.onLine = onLine
    }

    func feed(_ data: Data) {
        guard !data.isEmpty else { return }
        buffer.append(data)
        while let newline = buffer.firstIndex(of: 0x0A) {
            let lineData = buffer[buffer.startIndex..<newline]
            buffer.removeSubrange(buffer.startIndex...newline)
            onLine(String(decoding: lineData, as: UTF8.self))
        }
    }

    func flush() {
        if !buffer.isEmpty {
            onLine(String(decoding: buffer, as: UTF8.self))
            buffer.removeAll(keepingCapacity: false)
        }
    }
}

final class AppModel: ObservableObject {
    @Published var references: [ReferenceImage] = []
    @Published var promptMode: PromptMode?
    @Published var manualPrompt = ""
    @Published var promptFileName: String?
    @Published var promptFileText = ""
    @Published var logs: [LogEntry] = []
    @Published var progress: Double = 0
    @Published var status = "准备就绪"
    @Published var isGenerating = false
    @Published var resultImage: NSImage?
    @Published var resultURL: URL?
    @Published var resultMetrics: GenerationMetrics?
    @Published var alertMessage: String?
    @Published var outputAspect: OutputAspect = .portrait
    @Published var steps = 8
    @Published var seed = 42
    @Published var computeFloat16 = false
    @Published var lowRAM = true
    @Published var advancedExpanded = false
    @Published var installedModels: [String: InstalledModel] = [:]
    @Published var defaultModelID: String?
    @Published var recommendedModelID: String?
    @Published var systemProfile: SystemProfile?
    @Published var systemCheckRunning = false
    @Published var systemCheckError: String?
    @Published var showOnboarding = false
    @Published var modelNotice: String?
    @Published var downloadingModelID: String?
    @Published var downloadProgress: Double = 0
    @Published var downloadStatus = ""
    @Published var downloadError: String?
    @Published var modelCheckCompleted = false
    @Published var pythonCandidates: [PythonCandidate] = []
    @Published var pythonBasePath = ""
    @Published var pythonDiscoveryCompleted = false
    @Published var isPreparingEnvironment = false
    @Published var environmentSetupProgress: Double = 0
    @Published var environmentSetupStatus = ""
    @Published var environmentSetupError: String?
    @Published var downloadEndpointUsed: String?
    @Published var modelUpdateChecking = false
    @Published var modelUpdateStatus = ""
    @Published var modelUpdateError: String?
    @Published var modelUpdateCandidates: [ModelUpdateCandidate] = []
    @Published var modelUpdateSources: [ModelUpdateSourceStatus] = []
    @Published var modelUpdateCheckedAt: Date?
    @Published var modelUpdateTargetModelID: String?
    @Published var modelUpdateCurrentChecked = false
    @Published var modelUpdateInstalledMessage: String?
    @Published var modelUpdateDownloadingID: String?
    @Published var modelUpdateDownloadProgress: Double = 0
    @Published var modelUpdateDownloadStatus = ""
    @Published var modelUpdateDownloadError: String?
    @Published var availableAppUpdate: AppUpdateRelease?
    @Published var appUpdateInstalling = false
    @Published var appUpdateStatus = ""
    @Published var appUpdateError: String?
    @Published var autoOptimizePrompt = (UserDefaults.standard.object(forKey: "autoOptimizePrompt") as? Bool) ?? true
    @Published var promptWasOptimized = false
    @Published var optimizedPrompt: String?
    @Published var promptAuditReason: String?
    @Published var promptOptimizationSeconds: Double?
    private var process: Process?
    private var stdoutHandle: FileHandle?
    private var stderrHandle: FileHandle?
    private var stdoutReader: LineReader?
    private var stderrBuffer = LockedText()
    private var runID = UUID()
    private var cancellationRequested = false
    private var receivedResult = false
    private var receivedError = false
    private var pendingOutputURL: URL?
    private var runDirectory: URL?
    private var modelBootstrapDidRun = false
    private var downloadProcess: Process?
    private var downloadStdoutHandle: FileHandle?
    private var downloadStderrHandle: FileHandle?
    private var downloadStdoutReader: LineReader?
    private var downloadStderrBuffer = LockedText()
    private var downloadTimer: Timer?
    private var downloadRunID = UUID()
    private var downloadCancellationRequested = false
    private var updateCheckProcess: Process?
    private var updateCheckStdoutHandle: FileHandle?
    private var updateCheckStderrHandle: FileHandle?
    private var updateCheckStdoutReader: LineReader?
    private var updateCheckStderrBuffer = LockedText()
    private var updateCheckRunID = UUID()
    private var updateCheckReceivedReport = false
    private var updateDownloadProcess: Process?
    private var updateDownloadStdoutHandle: FileHandle?
    private var updateDownloadStderrHandle: FileHandle?
    private var updateDownloadStdoutReader: LineReader?
    private var updateDownloadStderrBuffer = LockedText()
    private var updateDownloadTimer: Timer?
    private var updateDownloadRunID = UUID()
    private var updateDownloadCancellationRequested = false
    private var updateTargetCandidate: ModelUpdateCandidate?
    private var updateTargetSpec: ModelSpec?
    private var updateStagingRoot: URL?
    private var updateJobURL: URL?
    private var updateTargetWasAppManaged = false
    private var appUpdateTimer: Timer?
    private var appUpdateCheckInProgress = false
    private var pendingSystemCheck = false
    private var pythonDiscoveryInProgress = false
    private var gpuSampleTimer: Timer?
    private var gpuSamples: [Double] = []
    private var generationModelName = ""
    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        return formatter
    }()

    private static let fileFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd_HHmmss"
        return formatter
    }()

    var activePrompt: String {
        guard let promptMode else { return "" }
        switch promptMode {
        case .manual:
            return manualPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        case .file:
            return promptFileText.trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }

    var canGenerate: Bool {
        !isGenerating && !activePrompt.isEmpty && references.count <= 6
            && currentInstall != nil && runtimeReady && !isUpdatingModel && !appUpdateInstalling
    }

    var runtimeReady: Bool { systemProfile?.runtimeOK == true }
    var platformSupported: Bool { systemProfile?.isAppleSilicon == true }
    var supportedPythonCandidates: [PythonCandidate] {
        pythonCandidates.filter(\.isUsableBase)
    }

    var currentInstall: InstalledModel? {
        guard let defaultModelID else { return nil }
        return installedModels[defaultModelID]
    }

    var currentModel: ModelSpec? { currentInstall?.spec }
    var currentModelName: String { currentModel?.name ?? "未安装模型" }
    var stepsOptions: [Int] { currentModel?.supportedSteps ?? [8] }
    var isDownloadingModel: Bool { downloadingModelID != nil }
    var isUpdatingModel: Bool { modelUpdateDownloadingID != nil }
    var modelUpdateResultsMatchCurrentModel: Bool {
        modelUpdateTargetModelID != nil && modelUpdateTargetModelID == defaultModelID
    }
    var canCheckModelUpdates: Bool {
        currentInstall != nil && runtimeReady
            && !modelUpdateChecking && !isUpdatingModel && !appUpdateInstalling
    }

    var promptOptimizationAvailable: Bool {
        currentModel?.supportsPromptOptimization == true
    }

    var promptOptimizationSetupMessage: String? {
        guard let currentModel else { return nil }
        if currentModel.supportsPromptOptimization { return nil }
        if currentModel.isFlux3ImageKlein {
            return "FLUX 3 的参考图编辑使用完整场景描述；当前只支持 Qwen-Image-2.1 系列的提示词自动优化。"
        }
        return "当前模型不支持提示词自动优化。"
    }

    var currentModelStepNote: String {
        guard let spec = currentModel else {
            return "安装模型后可选择对应步数；安装后会根据模型显示可用选项。"
        }
        if spec.requiresLoRA {
            return "4 / 8 步自动加载 ChatR Turbo LoRA；35 步不加载 LoRA，仅用于质量对照。"
        }
        if spec.isFlux3ImageKlein {
            return "FLUX 3 Image Klein 默认 16 步；蒸馏模型不需要 guidance 或负向提示词，参考图编辑请使用完整的场景描述。"
        }
        return "官方 Turbo 模型默认 8 步，不加载 ChatR LoRA。float16 和 low-ram 可继续使用。"
    }

    func fit(for spec: ModelSpec) -> ModelFit {
        guard let profile = systemProfile else {
            return ModelFit(level: .checking, title: "检测中", detail: "正在检测本机内存和磁盘空间")
        }
        if !profile.isAppleSilicon {
            return ModelFit(
                level: .unsupportedPlatform,
                title: "不支持 Intel Mac",
                detail: "Tumio 需要 Apple Silicon（M 系列）与 MLX，Intel Mac 不受支持"
            )
        }
        if profile.memoryGB < spec.minimumRAMGB {
            return ModelFit(
                level: .insufficientMemory,
                title: "内存不足",
                detail: "至少需要约 \(spec.minimumRAMGB)GB 统一内存，本机为 \(profile.memoryGB)GB"
            )
        }
        let buffer: Int64 = 2_147_483_648
        if installedModels[spec.id] == nil && profile.freeDiskBytes < spec.downloadBytes + buffer {
            return ModelFit(
                level: .insufficientDisk,
                title: "磁盘空间不足",
                detail: "还需要约 \(spec.sizeText) 下载空间，并在下载后保留至少 2GB 余量"
            )
        }
        if spec.isFlux3ImageKlein && profile.memoryGB < spec.comfortableRAMGB {
            return ModelFit(
                level: .optional,
                title: "可选，需实测",
                detail: "FLUX 3 在 32GB 及以下较慢（M1 Max 32GB 实测 512×768、16 步、3 张参考图约 13 分钟）；48GB 更从容"
            )
        }
        if spec.id == ModelCatalog.turbo8bit.id && profile.memoryGB < spec.comfortableRAMGB {
            return ModelFit(
                level: .optional,
                title: "可选，需实测",
                detail: "本机 \(profile.memoryGB)GB 内存偏紧；更建议 4-bit，8-bit 可尝试但不自动推荐"
            )
        }
        if recommendedModelID == spec.id {
            return ModelFit(
                level: .recommended,
                title: "推荐给你",
                detail: "适合本机的 \(profile.memoryGB)GB 内存与当前磁盘空间"
            )
        }
        return ModelFit(
            level: .compatible,
            title: "适合本机",
            detail: "满足本机 \(profile.memoryGB)GB 内存与磁盘要求"
        )
    }

    private func runnableFit(for spec: ModelSpec) -> Bool {
        guard let profile = systemProfile, profile.memoryGB >= spec.minimumRAMGB else { return false }
        if installedModels[spec.id] == nil {
            let buffer: Int64 = 2_147_483_648
            if profile.freeDiskBytes < spec.downloadBytes + buffer { return false }
        }
        return true
    }

    private func updateRecommendedModel() {
        guard let profile = systemProfile, profile.isAppleSilicon else {
            recommendedModelID = nil
            return
        }
        recommendedModelID = ModelCatalog.all.first(where: runnableFit)?.id
    }

    var outputSize: String {
        "\(outputAspect.width)×\(outputAspect.height)"
    }

    var pythonPath: String {
        let value = UserDefaults.standard.string(forKey: "backendPythonPath") ?? AppDefaults.pythonPath
        return (value as NSString).expandingTildeInPath
    }

    var dataDirectory: String {
        let value = UserDefaults.standard.string(forKey: "backendDataDirectory") ?? AppDefaults.dataDirectory
        return (value as NSString).expandingTildeInPath
    }

    var outputDirectory: String {
        let value = UserDefaults.standard.string(forKey: "outputDirectory") ?? AppDefaults.outputDirectory
        return (value as NSString).expandingTildeInPath
    }

    private var backendScriptURL: URL? {
        if let url = Bundle.main.url(forResource: "tumio_backend", withExtension: "py") {
            return url
        }
        let projectRoot = URL(fileURLWithPath: dataDirectory).deletingLastPathComponent()
        let fallback = projectRoot.appendingPathComponent("tumio/Backend/tumio_backend.py")
        return FileManager.default.fileExists(atPath: fallback.path) ? fallback : nil
    }

    private var modelUpdatesScriptURL: URL? {
        if let url = Bundle.main.url(forResource: "tumio_model_updates", withExtension: "py") {
            return url
        }
        let projectRoot = URL(fileURLWithPath: dataDirectory).deletingLastPathComponent()
        let fallback = projectRoot.appendingPathComponent("tumio/Backend/tumio_model_updates.py")
        return FileManager.default.fileExists(atPath: fallback.path) ? fallback : nil
    }

    private var modelUpdatesRootURL: URL {
        ModelStore.modelsRoot
            .deletingLastPathComponent()
            .appendingPathComponent("ModelUpdates", isDirectory: true)
    }

    func appendLog(_ message: String) {
        let entry = LogEntry(time: Self.timeFormatter.string(from: Date()), message: message)
        logs.append(entry)
        if logs.count > 400 { logs.removeFirst(logs.count - 400) }
    }

    func randomizeSeed() {
        seed = Int.random(in: 0...2_147_483_647)
    }

    func setAutoOptimizePrompt(_ enabled: Bool) {
        autoOptimizePrompt = enabled
        UserDefaults.standard.set(enabled, forKey: "autoOptimizePrompt")
    }

    func chooseReferences() {
        let panel = NSOpenPanel()
        panel.title = "选择参考图片（最多 6 张）"
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        if panel.runModal() == .OK {
            addReferences(panel.urls)
        }
    }

    func addReferences(_ urls: [URL]) {
        let remaining = max(0, 6 - references.count)
        guard remaining > 0 else {
            appendLog("参考图已达上限 6 张")
            return
        }
        var added = 0
        for url in urls where references.count < 6 {
            guard let image = NSImage(contentsOf: url),
                  let tiff = image.tiffRepresentation,
                  let bitmap = NSBitmapImageRep(data: tiff),
                  let png = bitmap.representation(using: .png, properties: [:]) else {
                appendLog("无法读取图片：\(url.lastPathComponent)")
                continue
            }
            references.append(ReferenceImage(image: image, pngData: png))
            added += 1
        }
        if urls.count > remaining {
            appendLog("参考图最多 6 张，已忽略多余文件")
        }
        if added > 0 {
            appendLog("已添加 \(added) 张参考图，当前顺序为 1–\(references.count)")
        }
    }

    func removeReference(_ id: UUID) {
        references.removeAll { $0.id == id }
    }

    func clearReferences() {
        references.removeAll()
        appendLog("已清空参考图")
    }

    func moveReference(from source: Int, to destination: Int) {
        guard references.indices.contains(source),
              destination >= 0, destination <= references.count,
              source != destination else { return }
        withAnimation(.easeInOut(duration: 0.15)) {
            references.move(fromOffsets: IndexSet(integer: source),
                            toOffset: destination > source ? destination + 1 : destination)
        }
    }

    @discardableResult
    func choosePromptFile() -> Bool {
        let panel = NSOpenPanel()
        panel.title = "选择提示词文本文件"
        panel.allowedContentTypes = [.plainText, .text]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        if panel.runModal() == .OK, let url = panel.url {
            do {
                var text = try String(contentsOf: url, encoding: .utf8)
                if text.hasPrefix("\u{FEFF}") { text.removeFirst() }
                text = text.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !text.isEmpty else {
                    appendLog("提示词文件为空：\(url.lastPathComponent)")
                    return false
                }
                promptFileText = text
                promptFileName = url.lastPathComponent
                promptMode = .file
                appendLog("已选择提示词文件：\(url.lastPathComponent)（\(text.count) 字符）")
                return true
            } catch {
                appendLog("提示词文件必须为 UTF-8 文本：\(error.localizedDescription)")
                return false
            }
        }
        return false
    }

    func selectPromptMode(_ mode: PromptMode) {
        guard !isGenerating else { return }
        if let current = promptMode, current != mode { return }
        promptMode = mode
        if mode == .file, promptFileText.isEmpty {
            if !choosePromptFile() {
                promptMode = nil
            }
        }
    }

    func resetPromptMode() {
        guard !isGenerating else { return }
        promptMode = nil
    }

    // MARK: - Model center

    var downloadEndpoint: String {
        UserDefaults.standard.string(forKey: "downloadEndpoint") ?? "auto"
    }

    var downloadEndpoints: [String] {
        let value = downloadEndpoint.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.isEmpty || value == "auto" {
            return AppDefaults.automaticDownloadEndpoints
        }
        return [value]
    }

    private var modelUpdateHFEndpoints: [String] {
        var seen = Set<String>()
        return (downloadEndpoints + AppDefaults.automaticDownloadEndpoints).filter {
            seen.insert($0).inserted
        }
    }

    func bootstrap() {
        guard !modelBootstrapDidRun else { return }
        modelBootstrapDidRun = true
        refreshModelState(promptIfNoModel: true)
        refreshPythonCandidates()
        runSystemCheck()
        startAppUpdateScheduler()
    }

    func refreshPythonCandidates() {
        guard !pythonDiscoveryInProgress else { return }
        pythonDiscoveryInProgress = true
        let defaults = UserDefaults.standard
        let stored = defaults.string(forKey: "pythonBasePath") ?? pythonBasePath
        let extra = [stored, pythonPath].filter { !$0.isEmpty }
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let candidates = PythonEnvironmentProbe.discoverCandidates(extraPaths: extra)
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.pythonCandidates = candidates
                self.pythonDiscoveryCompleted = true
                self.pythonDiscoveryInProgress = false
                if let existing = candidates.first(where: { $0.path == stored && $0.isUsableBase }) {
                    self.pythonBasePath = existing.path
                } else if let preferred = PythonEnvironmentProbe.preferredBase(from: candidates) {
                    self.pythonBasePath = preferred.path
                } else {
                    self.pythonBasePath = ""
                }
                if !self.pythonBasePath.isEmpty {
                    defaults.set(self.pythonBasePath, forKey: "pythonBasePath")
                }
            }
        }
    }

    func selectPythonBasePath(_ path: String) {
        guard pythonCandidates.contains(where: { $0.path == path && $0.isUsableBase }) else { return }
        pythonBasePath = path
        UserDefaults.standard.set(path, forKey: "pythonBasePath")
        environmentSetupError = nil
    }

    func choosePythonBaseExecutable() {
        let panel = NSOpenPanel()
        panel.title = "选择 Python 3.11+（Apple Silicon）解释器"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            guard let candidate = PythonEnvironmentProbe.inspect(path: url.path) else {
                environmentSetupError = "无法识别该 Python 解释器：\(url.path)"
                return
            }
            guard candidate.isUsableBase else {
                environmentSetupError = "这个 Python 不可用：需要 arm64 的 Python 3.11 或更高版本（且不能是虚拟环境）。"
                return
            }
            if !pythonCandidates.contains(where: { $0.path == candidate.path }) {
                pythonCandidates.append(candidate)
            }
            pythonBasePath = candidate.path
            UserDefaults.standard.set(candidate.path, forKey: "pythonBasePath")
            environmentSetupError = nil
        }
    }

    func prepareRuntime() {
        guard !isPreparingEnvironment, !appUpdateInstalling else { return }
        guard platformSupported else {
            environmentSetupError = "当前平台不受支持：Tumio 需要 Apple Silicon（M 系列）Mac。"
            return
        }
        guard let candidate = supportedPythonCandidates.first(where: { $0.path == pythonBasePath })
            ?? supportedPythonCandidates.first else {
            environmentSetupError = "没有找到可用的 Python 3.11+（Apple Silicon 原生）。请安装 Python 3.12 后重试。"
            return
        }
        if SystemProbe.freeDiskBytes() < 4 * 1_073_741_824 {
            environmentSetupError = "磁盘空间不足：准备运行环境至少需要保留约 4GB 余量。"
            return
        }

        isPreparingEnvironment = true
        environmentSetupError = nil
        environmentSetupProgress = 0.02
        environmentSetupStatus = "准备运行环境…"
        let engineRoot = URL(fileURLWithPath: AppDefaults.dataDirectory, isDirectory: true)
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result = PythonEnvironmentInstaller.install(
                basePython: candidate.path,
                engineRoot: engineRoot
            ) { progress, status in
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.isPreparingEnvironment else { return }
                    self.environmentSetupProgress = progress
                    self.environmentSetupStatus = status
                }
            }
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.isPreparingEnvironment = false
                switch result {
                case .success:
                    let defaults = UserDefaults.standard
                    defaults.set(AppDefaults.pythonPath, forKey: "backendPythonPath")
                    defaults.set(candidate.path, forKey: "pythonBasePath")
                    self.environmentSetupProgress = 1
                    self.environmentSetupStatus = "运行环境已就绪，正在重新检测…"
                    self.environmentSetupError = nil
                    self.appendLog("运行环境安装完成：mflux \(PythonEnvironmentInstaller.mfluxVersion)")
                    self.systemProfile = nil
                    self.runSystemCheck()
                case .failure(let error):
                    self.environmentSetupProgress = 0
                    self.environmentSetupStatus = "运行环境安装失败"
                    self.environmentSetupError = "\(error.message)\n\n\(error.logTail)"
                    self.appendLog("运行环境安装失败：\(error.message)")
                }
            }
        }
    }

    func refreshModelState(promptIfNoModel: Bool = false) {
        let dataURL = URL(fileURLWithPath: dataDirectory, isDirectory: true)
        let found = ModelStore.scan(dataDirectory: dataURL)
        installedModels = found

        let defaults = UserDefaults.standard
        let saved = defaults.string(forKey: "defaultModelID")
        var chosen = saved
        var notice: String?

        if let saved, found[saved] == nil {
            if let fallback = preferredInstalledModel(from: found) {
                chosen = fallback.id
                notice = "默认模型不可用，已自动切换到 \(fallback.name)"
            } else {
                chosen = nil
            }
        } else if saved == nil, let fallback = preferredInstalledModel(from: found) {
            chosen = fallback.id
        }

        let previousDefault = defaultModelID
        defaultModelID = chosen
        if previousDefault != chosen {
            resetModelUpdateState()
        }
        if let chosen {
            defaults.set(chosen, forKey: "defaultModelID")
        } else {
            defaults.removeObject(forKey: "defaultModelID")
        }
        if let chosen, let install = found[chosen], !install.spec.supportedSteps.contains(steps) {
            steps = install.spec.defaultSteps
        }
        if let notice {
            modelNotice = notice
        }
        modelCheckCompleted = true
        updateRecommendedModel()

        if found.isEmpty && promptIfNoModel {
            showOnboarding = true
        }
    }

    private func preferredInstalledModel(from found: [String: InstalledModel]) -> ModelSpec? {
        if let recommendedModelID, let install = found[recommendedModelID] {
            return install.spec
        }
        for spec in ModelCatalog.all {
            if found[spec.id] != nil { return spec }
        }
        return nil
    }

    func runSystemCheck() {
        if systemCheckRunning {
            pendingSystemCheck = true
            return
        }
        refreshPythonCandidates()
        systemCheckRunning = true
        systemCheckError = nil
        let python = pythonPath
        let dataURL = URL(fileURLWithPath: dataDirectory, isDirectory: true)
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let profile = SystemProbe.collect(pythonPath: python, dataDirectory: dataURL)
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.systemProfile = profile
                self.systemCheckRunning = false
                self.updateRecommendedModel()
                // macOS may have asked for Documents access while the Python probe
                // was starting. Re-scan once the probe finishes so an existing
                // chatr_mlx model is picked up without requiring an app restart.
                self.refreshModelState(promptIfNoModel: false)
                if self.currentInstall != nil {
                    self.showOnboarding = false
                }
                if !profile.runtimeOK {
                    self.systemCheckError = profile.pythonError ?? "无法检测 Python / MFLUX 运行环境"
                }
                if self.pendingSystemCheck {
                    self.pendingSystemCheck = false
                    self.runSystemCheck()
                }
            }
        }
    }

    func presentOnboarding() {
        showOnboarding = true
        if !pythonDiscoveryCompleted { refreshPythonCandidates() }
        if systemProfile == nil { runSystemCheck() }
    }

    func dismissOnboarding() {
        showOnboarding = false
    }

    func setDefaultModel(_ id: String) {
        guard !isGenerating, !isUpdatingModel, let install = installedModels[id] else { return }
        defaultModelID = id
        UserDefaults.standard.set(id, forKey: "defaultModelID")
        if !install.spec.supportedSteps.contains(steps) {
            steps = install.spec.defaultSteps
        }
        modelNotice = nil
        resetModelUpdateState()
        appendLog("默认模型切换为：\(install.spec.name)")
    }

    func deleteModel(_ id: String) {
        guard !isGenerating, !isUpdatingModel, id != defaultModelID, let install = installedModels[id] else { return }
        guard install.isAppManaged else {
            appendLog("该模型由 chatr_mlx 管理，App 内不删除：\(install.spec.name)")
            return
        }
        do {
            try ModelStore.removeAppManaged(install)
            appendLog("已删除模型：\(install.spec.name)")
            refreshModelState(promptIfNoModel: false)
            runSystemCheck()
        } catch {
            appendLog("删除模型失败：\(error.localizedDescription)")
        }
    }

    func startModelDownload(_ spec: ModelSpec) {
        guard !isDownloadingModel, !isUpdatingModel, !appUpdateInstalling else { return }
        guard installedModels[spec.id] == nil else { return }
        guard runtimeReady else {
            downloadError = "运行环境未就绪，请先在“通用”设置中准备 Python / MLX / MFLUX 环境。"
            return
        }
        guard let modelManagerScript = Bundle.main.url(forResource: "tumio_model_manager", withExtension: "py") else {
            downloadError = "找不到 tumio_model_manager.py"
            appendLog(downloadError ?? "")
            return
        }
        let pythonURL = URL(fileURLWithPath: pythonPath)
        guard FileManager.default.isExecutableFile(atPath: pythonURL.path) else {
            downloadError = "Python 解释器不存在或不可执行：\(pythonPath)"
            appendLog(downloadError ?? "")
            return
        }
        let fit = fit(for: spec)
        guard fit.canInstall else {
            downloadError = "\(fit.title)：\(fit.detail)"
            return
        }
        let buffer: Int64 = 2_147_483_648
        let freeDisk = SystemProbe.freeDiskBytes()
        guard freeDisk >= spec.downloadBytes + buffer else {
            downloadError = "磁盘空间不足：还需要约 \(spec.sizeText)，并保留 2GB 余量"
            return
        }

        let modelRoot = ModelStore.appManagedModelURL(for: spec)
        do {
            try FileManager.default.createDirectory(at: modelRoot, withIntermediateDirectories: true)
        } catch {
            downloadError = "无法创建模型目录：\(error.localizedDescription)"
            return
        }

        let downloads: [[String: Any]] = spec.downloads.map { source in
            let localDir = modelRoot.appendingPathComponent(source.subdirectory, isDirectory: true)
            var entry: [String: Any] = [
                "repo_id": source.repoID,
                "revision": source.revision,
                "local_dir": localDir.path
            ]
            entry["allow_patterns"] = source.allowPatterns ?? NSNull()
            return entry
        }
        let job: [String: Any] = [
            "model_id": spec.id,
            "downloads": downloads,
            "endpoints": downloadEndpoints
        ]

        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let downloadsDir = support.appendingPathComponent("Tumio/Downloads", isDirectory: true)
        let currentDownloadRunID = UUID()
        let jobURL = downloadsDir.appendingPathComponent("\(currentDownloadRunID.uuidString).json")
        do {
            try FileManager.default.createDirectory(at: downloadsDir, withIntermediateDirectories: true)
            let data = try JSONSerialization.data(withJSONObject: job, options: [.prettyPrinted, .sortedKeys])
            try data.write(to: jobURL, options: .atomic)
        } catch {
            downloadError = "无法写入下载任务：\(error.localizedDescription)"
            return
        }

        downloadTimer?.invalidate()
        downloadTimer = nil
        downloadRunID = currentDownloadRunID
        downloadingModelID = spec.id
        downloadProgress = 0
        downloadStatus = "准备下载 \(spec.name)…"
        downloadError = nil
        downloadEndpointUsed = nil
        downloadCancellationRequested = false
        downloadStderrBuffer = LockedText()

        let process = Process()
        process.executableURL = pythonURL
        process.arguments = [modelManagerScript.path, jobURL.path]
        process.currentDirectoryURL = URL(fileURLWithPath: dataDirectory, isDirectory: true)
        var environment = ProcessInfo.processInfo.environment
        environment.removeValue(forKey: "HF_HUB_OFFLINE")
        environment["HF_HOME"] = dataDirectory + "/hf_cache"
        environment["HF_HUB_DISABLE_XET"] = "1"
        environment["HF_HUB_DISABLE_TELEMETRY"] = "1"
        environment["PYTHONUNBUFFERED"] = "1"
        environment["PYTHONIOENCODING"] = "utf-8"
        process.environment = environment
        process.qualityOfService = .utility

        let outputPipe = Pipe()
        let errorPipe = Pipe()
        process.standardOutput = outputPipe
        process.standardError = errorPipe
        process.standardInput = FileHandle.nullDevice
        downloadStdoutHandle = outputPipe.fileHandleForReading
        downloadStderrHandle = errorPipe.fileHandleForReading

        let stdoutReader = LineReader { [weak self] line in
            DispatchQueue.main.async { [weak self] in
                self?.handleDownloadEventLine(line)
            }
        }
        downloadStdoutReader = stdoutReader
        let errorBuffer = downloadStderrBuffer
        let stderrReader = LineReader { line in errorBuffer.append(line + "\n") }
        outputPipe.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if !data.isEmpty { stdoutReader.feed(data) }
        }
        errorPipe.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if !data.isEmpty { stderrReader.feed(data) }
        }
        process.terminationHandler = { [weak self] finished in
            let exitCode = finished.terminationStatus
            let finishedRunID = currentDownloadRunID
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                self?.finishModelDownload(exitCode: exitCode, runID: finishedRunID)
            }
        }

        do {
            try process.run()
            downloadProcess = process
            appendLog("开始下载模型：\(spec.name)")
            downloadTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
                self?.refreshDownloadProgress()
            }
        } catch {
            downloadingModelID = nil
            downloadStatus = "下载失败"
            downloadError = "无法启动下载进程：\(error.localizedDescription)"
            appendLog(downloadError ?? "")
            outputPipe.fileHandleForReading.readabilityHandler = nil
            errorPipe.fileHandleForReading.readabilityHandler = nil
        }
    }

    func cancelModelDownload() {
        guard let process = downloadProcess, downloadingModelID != nil else { return }
        downloadCancellationRequested = true
        downloadStatus = "取消中…"
        appendLog("正在取消模型下载…")
        process.terminate()
    }

    private func refreshDownloadProgress() {
        guard let id = downloadingModelID, let spec = ModelCatalog.spec(for: id) else { return }
        let bytes = ModelStore.directoryBytes(ModelStore.appManagedModelURL(for: spec))
        let value = spec.downloadBytes > 0 ? min(0.99, Double(bytes) / Double(spec.downloadBytes)) : 0
        downloadProgress = max(downloadProgress, value)
        var status = "正在下载：\(ByteCountFormatter.string(fromByteCount: bytes, countStyle: .decimal)) / \(spec.sizeText)"
        if let endpoint = downloadEndpointUsed, !endpoint.isEmpty {
            status += " · 当前镜像 \(endpoint)"
        }
        downloadStatus = status
    }

    private func handleDownloadEventLine(_ line: String) {
        guard let data = line.data(using: .utf8),
              let event = try? JSONDecoder().decode(BackendEvent.self, from: data) else { return }
        if let message = event.message {
            downloadStatus = message
            if event.type == "endpoint" {
                downloadEndpointUsed = message
            }
        }
        if event.type == "error", let message = event.message {
            downloadError = message
        }
    }

    private func finishModelDownload(exitCode: Int32, runID finishedRunID: UUID) {
        guard finishedRunID == downloadRunID else { return }
        downloadTimer?.invalidate()
        downloadTimer = nil
        downloadStdoutHandle?.readabilityHandler = nil
        downloadStderrHandle?.readabilityHandler = nil
        downloadStdoutReader?.flush()
        let wasCancelled = downloadCancellationRequested
        let modelID = downloadingModelID
        let spec = ModelCatalog.spec(for: modelID)
        downloadProcess = nil

        if wasCancelled {
            downloadingModelID = nil
            downloadStatus = "已取消下载（已下载部分保留，可以重新下载续传）"
            appendLog("已取消模型下载：\(spec?.name ?? "")")
            return
        }

        if exitCode == 0, let spec, let installed = ModelStore.scanAppManaged(spec) {
            installedModels[spec.id] = installed
            if defaultModelID == nil {
                UserDefaults.standard.set(spec.id, forKey: "defaultModelID")
                defaultModelID = spec.id
                if !spec.supportedSteps.contains(steps) { steps = spec.defaultSteps }
            }
            try? ModelUpdateStore.saveRecord(ModelUpdateStore.recordFromSpec(spec), for: spec)
            refreshModelState(promptIfNoModel: false)
            downloadProgress = 1
            downloadStatus = "已安装：\(spec.name)"
            downloadError = nil
            appendLog("已安装模型：\(spec.name)")
            showOnboarding = false
            runSystemCheck()
        } else {
            downloadStatus = "下载失败"
            if downloadError == nil {
                if exitCode == 0 {
                    downloadError = "下载完成但模型文件校验失败，请重试"
                } else {
                    let tail = downloadStderrBuffer.tail(1_000).trimmingCharacters(in: .whitespacesAndNewlines)
                    downloadError = tail.isEmpty ? "下载进程退出（\(exitCode)）" : String(tail.suffix(240))
                }
            }
            appendLog("模型下载失败：\(downloadError ?? "")")
        }
        downloadingModelID = nil
    }

    // MARK: - Model updates

    func resetModelUpdateState() {
        modelUpdateError = nil
        modelUpdateStatus = ""
        modelUpdateCandidates = []
        modelUpdateSources = []
        modelUpdateCheckedAt = nil
        modelUpdateTargetModelID = nil
        modelUpdateCurrentChecked = false
        modelUpdateInstalledMessage = nil
    }

    func checkDefaultModelUpdates() {
        guard !modelUpdateChecking, !isUpdatingModel, !appUpdateInstalling else { return }
        guard let install = currentInstall else {
            modelUpdateError = "请先安装并选择一个默认模型。"
            return
        }
        let spec = install.spec
        guard runtimeReady else {
            modelUpdateError = "运行环境未就绪，请先准备 Python / MLX / MFLUX 环境。"
            return
        }
        guard let scriptURL = modelUpdatesScriptURL else {
            modelUpdateError = "找不到 tumio_model_updates.py"
            appendLog(modelUpdateError ?? "")
            return
        }
        let pythonURL = URL(fileURLWithPath: pythonPath)
        guard FileManager.default.isExecutableFile(atPath: pythonURL.path) else {
            modelUpdateError = "Python 解释器不存在或不可执行：\(pythonPath)"
            appendLog(modelUpdateError ?? "")
            return
        }

        let downloads = ModelUpdateStore.currentDownloads(for: spec, installed: install)
        guard !downloads.isEmpty else {
            modelUpdateError = "当前模型缺少上游仓库信息，无法检查更新。"
            return
        }
        let query = ModelUpdateQuery.make(
            spec: spec,
            downloads: downloads,
            hfEndpoints: modelUpdateHFEndpoints
        )
        let updatesRoot = modelUpdatesRootURL
        let runID = UUID()
        let jobURL = updatesRoot.appendingPathComponent(
            "check-\(runID.uuidString).json",
            isDirectory: false
        )
        do {
            try FileManager.default.createDirectory(at: updatesRoot, withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(query)
            try data.write(to: jobURL, options: .atomic)
        } catch {
            modelUpdateError = "无法写入更新检查任务：\(error.localizedDescription)"
            return
        }

        modelUpdateChecking = true
        modelUpdateError = nil
        modelUpdateStatus = "准备检查更新…"
        modelUpdateCandidates = []
        modelUpdateSources = []
        modelUpdateCheckedAt = nil
        modelUpdateTargetModelID = spec.id
        modelUpdateCurrentChecked = false
        modelUpdateInstalledMessage = nil
        modelUpdateDownloadError = nil
        updateCheckRunID = runID
        updateCheckReceivedReport = false
        updateCheckStderrBuffer = LockedText()

        let process = Process()
        process.executableURL = pythonURL
        process.arguments = [scriptURL.path, jobURL.path]
        process.currentDirectoryURL = URL(fileURLWithPath: dataDirectory, isDirectory: true)
        var environment = ProcessInfo.processInfo.environment
        environment.removeValue(forKey: "HF_HUB_OFFLINE")
        environment["HF_HOME"] = dataDirectory + "/hf_cache"
        environment["HF_HUB_DISABLE_XET"] = "1"
        environment["HF_HUB_DISABLE_TELEMETRY"] = "1"
        environment["PYTHONUNBUFFERED"] = "1"
        environment["PYTHONIOENCODING"] = "utf-8"
        process.environment = environment
        process.qualityOfService = .utility

        let outputPipe = Pipe()
        let errorPipe = Pipe()
        process.standardOutput = outputPipe
        process.standardError = errorPipe
        process.standardInput = FileHandle.nullDevice
        updateCheckStdoutHandle = outputPipe.fileHandleForReading
        updateCheckStderrHandle = errorPipe.fileHandleForReading

        let stdoutReader = LineReader { [weak self] line in
            DispatchQueue.main.async { [weak self] in
                self?.handleModelUpdateEventLine(line, runID: runID)
            }
        }
        updateCheckStdoutReader = stdoutReader
        let stderrBuffer = updateCheckStderrBuffer
        let stderrReader = LineReader { line in stderrBuffer.append(line + "\n") }
        outputPipe.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if !data.isEmpty { stdoutReader.feed(data) }
        }
        errorPipe.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if !data.isEmpty { stderrReader.feed(data) }
        }
        process.terminationHandler = { [weak self] finished in
            let exitCode = finished.terminationStatus
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                self?.finishModelUpdateCheck(exitCode: exitCode, runID: runID, jobURL: jobURL)
            }
        }

        do {
            try process.run()
            updateCheckProcess = process
            appendLog("开始检查模型更新：\(spec.name)")
        } catch {
            updateCheckStdoutHandle?.readabilityHandler = nil
            updateCheckStderrHandle?.readabilityHandler = nil
            updateCheckStdoutHandle = nil
            updateCheckStderrHandle = nil
            updateCheckStdoutReader = nil
            updateCheckProcess = nil
            modelUpdateChecking = false
            modelUpdateStatus = "检查失败"
            modelUpdateError = "无法启动更新检查：\(error.localizedDescription)"
            try? FileManager.default.removeItem(at: jobURL)
            appendLog(modelUpdateError ?? "")
        }
    }

    private func handleModelUpdateEventLine(_ line: String, runID: UUID) {
        guard runID == updateCheckRunID,
              let data = line.data(using: .utf8),
              let event = try? JSONDecoder().decode(ModelUpdateEvent.self, from: data) else { return }
        switch event.type {
        case "progress":
            if let message = event.message {
                modelUpdateStatus = message
            }
        case "result":
            guard let report = event.report else { return }
            updateCheckReceivedReport = true
            modelUpdateCandidates = report.candidates
            modelUpdateSources = report.sources
            modelUpdateTargetModelID = report.modelID
            modelUpdateCurrentChecked = report.currentModelChecked
            let formatter = ISO8601DateFormatter()
            modelUpdateCheckedAt = formatter.date(from: report.checkedAt) ?? Date()
            modelUpdateError = nil
            modelUpdateStatus = "检查完成"
        case "error":
            if let message = event.message {
                modelUpdateError = message
            }
        default:
            break
        }
    }

    private func finishModelUpdateCheck(exitCode: Int32, runID: UUID, jobURL: URL) {
        guard runID == updateCheckRunID else { return }
        updateCheckStdoutHandle?.readabilityHandler = nil
        updateCheckStderrHandle?.readabilityHandler = nil
        updateCheckStdoutReader?.flush()
        updateCheckStdoutHandle = nil
        updateCheckStderrHandle = nil
        updateCheckStdoutReader = nil
        updateCheckProcess = nil
        modelUpdateChecking = false
        try? FileManager.default.removeItem(at: jobURL)

        if updateCheckReceivedReport {
            modelUpdateStatus = "检查完成"
            appendLog("模型更新检查完成：发现 \(modelUpdateCandidates.count) 个更新提示")
        } else {
            if modelUpdateError == nil {
                let tail = updateCheckStderrBuffer
                    .tail(900)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                modelUpdateError = exitCode == 0
                    ? "更新检查没有返回结果"
                    : (tail.isEmpty ? "更新检查进程退出（\(exitCode)）" : String(tail.suffix(300)))
            }
            modelUpdateStatus = "检查失败"
            appendLog("模型更新检查失败：\(modelUpdateError ?? "")")
        }
    }

    func startModelUpdate(_ candidate: ModelUpdateCandidate) {
        guard candidate.kind == .current,
              candidate.compatible,
              let downloads = candidate.downloads,
              !downloads.isEmpty else { return }
        guard !isGenerating, !isDownloadingModel, !isUpdatingModel,
              !modelUpdateChecking, !appUpdateInstalling else { return }
        guard candidate.modelID == defaultModelID,
              let install = currentInstall,
              install.spec.id == candidate.modelID else {
            modelUpdateDownloadError = "默认模型已经变化，请重新检查更新。"
            return
        }
        let spec = install.spec
        let expectedSubdirectories = Set(spec.downloads.map(\.subdirectory))
        let providedSubdirectories = Set(downloads.map(\.subdirectory))
        guard expectedSubdirectories == providedSubdirectories else {
            modelUpdateDownloadError = "更新包的文件目录与当前模型不匹配，已取消替换。"
            return
        }
        guard runtimeReady else {
            modelUpdateDownloadError = "运行环境未就绪，请先准备 Python / MLX / MFLUX 环境。"
            return
        }
        guard let modelManagerURL = Bundle.main.url(
            forResource: "tumio_model_manager",
            withExtension: "py"
        ) else {
            modelUpdateDownloadError = "找不到 tumio_model_manager.py"
            appendLog(modelUpdateDownloadError ?? "")
            return
        }
        let pythonURL = URL(fileURLWithPath: pythonPath)
        guard FileManager.default.isExecutableFile(atPath: pythonURL.path) else {
            modelUpdateDownloadError = "Python 解释器不存在或不可执行：\(pythonPath)"
            appendLog(modelUpdateDownloadError ?? "")
            return
        }

        let estimatedBytes = max(candidate.estimatedBytes ?? 0, spec.downloadBytes)
        let buffer: Int64 = 2_147_483_648
        let freeDisk = SystemProbe.freeDiskBytes()
        guard freeDisk >= estimatedBytes + buffer else {
            modelUpdateDownloadError = "磁盘空间不足：还需要约 \(ByteCountFormatter.string(fromByteCount: estimatedBytes, countStyle: .decimal))，并保留 2GB 余量"
            return
        }

        let updatesRoot = modelUpdatesRootURL
        let runID = UUID()
        let stagingRoot = updatesRoot.appendingPathComponent(
            "staging-\(runID.uuidString)",
            isDirectory: true
        )
        let jobURL = updatesRoot.appendingPathComponent(
            "update-\(runID.uuidString).json",
            isDirectory: false
        )
        do {
            try FileManager.default.createDirectory(at: updatesRoot, withIntermediateDirectories: true)
            if FileManager.default.fileExists(atPath: stagingRoot.path) {
                try FileManager.default.removeItem(at: stagingRoot)
            }
            try FileManager.default.createDirectory(at: stagingRoot, withIntermediateDirectories: true)
            let jobDownloads: [[String: Any]] = downloads.map { source in
                let localDir = stagingRoot.appendingPathComponent(source.subdirectory, isDirectory: true)
                var entry: [String: Any] = [
                    "repo_id": source.repoID,
                    "revision": source.revision,
                    "local_dir": localDir.path
                ]
                entry["allow_patterns"] = source.allowPatterns ?? NSNull()
                return entry
            }
            let job: [String: Any] = [
                "model_id": spec.id,
                "downloads": jobDownloads,
                "endpoints": downloadEndpoints
            ]
            let data = try JSONSerialization.data(withJSONObject: job, options: [.prettyPrinted, .sortedKeys])
            try data.write(to: jobURL, options: .atomic)
        } catch {
            try? FileManager.default.removeItem(at: stagingRoot)
            modelUpdateDownloadError = "无法创建模型更新任务：\(error.localizedDescription)"
            return
        }

        updateDownloadTimer?.invalidate()
        updateDownloadTimer = nil
        updateDownloadRunID = runID
        updateTargetCandidate = candidate
        updateTargetSpec = spec
        updateStagingRoot = stagingRoot
        updateJobURL = jobURL
        updateTargetWasAppManaged = install.isAppManaged
        updateDownloadCancellationRequested = false
        updateDownloadStderrBuffer = LockedText()
        modelUpdateDownloadingID = candidate.id
        modelUpdateDownloadProgress = 0
        modelUpdateDownloadStatus = "准备下载模型更新…"
        modelUpdateDownloadError = nil
        modelUpdateInstalledMessage = nil

        let process = Process()
        process.executableURL = pythonURL
        process.arguments = [modelManagerURL.path, jobURL.path]
        process.currentDirectoryURL = URL(fileURLWithPath: dataDirectory, isDirectory: true)
        var environment = ProcessInfo.processInfo.environment
        environment.removeValue(forKey: "HF_HUB_OFFLINE")
        environment["HF_HOME"] = dataDirectory + "/hf_cache"
        environment["HF_HUB_DISABLE_XET"] = "1"
        environment["HF_HUB_DISABLE_TELEMETRY"] = "1"
        environment["PYTHONUNBUFFERED"] = "1"
        environment["PYTHONIOENCODING"] = "utf-8"
        process.environment = environment
        process.qualityOfService = .utility

        let outputPipe = Pipe()
        let errorPipe = Pipe()
        process.standardOutput = outputPipe
        process.standardError = errorPipe
        process.standardInput = FileHandle.nullDevice
        updateDownloadStdoutHandle = outputPipe.fileHandleForReading
        updateDownloadStderrHandle = errorPipe.fileHandleForReading

        let stdoutReader = LineReader { [weak self] line in
            DispatchQueue.main.async { [weak self] in
                self?.handleModelUpdateDownloadLine(line)
            }
        }
        updateDownloadStdoutReader = stdoutReader
        let stderrBuffer = updateDownloadStderrBuffer
        let stderrReader = LineReader { line in stderrBuffer.append(line + "\n") }
        outputPipe.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if !data.isEmpty { stdoutReader.feed(data) }
        }
        errorPipe.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if !data.isEmpty { stderrReader.feed(data) }
        }
        process.terminationHandler = { [weak self] finished in
            let exitCode = finished.terminationStatus
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                self?.finishModelUpdateDownload(exitCode: exitCode, runID: runID)
            }
        }

        do {
            try process.run()
            updateDownloadProcess = process
            appendLog("开始下载模型更新：\(spec.name)")
            updateDownloadTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
                self?.refreshModelUpdateDownloadProgress()
            }
        } catch {
            updateDownloadStdoutHandle?.readabilityHandler = nil
            updateDownloadStderrHandle?.readabilityHandler = nil
            updateDownloadStdoutHandle = nil
            updateDownloadStderrHandle = nil
            updateDownloadStdoutReader = nil
            updateDownloadProcess = nil
            try? FileManager.default.removeItem(at: stagingRoot)
            try? FileManager.default.removeItem(at: jobURL)
            updateTargetCandidate = nil
            updateTargetSpec = nil
            updateStagingRoot = nil
            updateJobURL = nil
            modelUpdateDownloadingID = nil
            modelUpdateDownloadStatus = "更新失败"
            modelUpdateDownloadError = "无法启动模型更新下载：\(error.localizedDescription)"
            appendLog(modelUpdateDownloadError ?? "")
        }
    }

    func cancelModelUpdateDownload() {
        guard let process = updateDownloadProcess, modelUpdateDownloadingID != nil else { return }
        updateDownloadCancellationRequested = true
        modelUpdateDownloadStatus = "取消更新中…"
        appendLog("正在取消模型更新下载…")
        process.terminate()
    }

    private func handleModelUpdateDownloadLine(_ line: String) {
        guard let data = line.data(using: .utf8),
              let event = try? JSONDecoder().decode(BackendEvent.self, from: data) else { return }
        if event.type == "error", let message = event.message {
            modelUpdateDownloadError = message
        } else if let message = event.message {
            modelUpdateDownloadStatus = message
        }
    }

    private func refreshModelUpdateDownloadProgress() {
        guard let candidate = updateTargetCandidate,
              let spec = updateTargetSpec,
              let stagingRoot = updateStagingRoot else { return }
        let total = max(candidate.estimatedBytes ?? 0, spec.downloadBytes)
        let downloaded = ModelStore.directoryBytes(stagingRoot)
        if total > 0 {
            modelUpdateDownloadProgress = max(
                modelUpdateDownloadProgress,
                min(0.99, Double(downloaded) / Double(total))
            )
        }
        let downloadedText = ByteCountFormatter.string(fromByteCount: downloaded, countStyle: .decimal)
        let totalText = ByteCountFormatter.string(fromByteCount: total, countStyle: .decimal)
        modelUpdateDownloadStatus = "正在下载模型更新：\(downloadedText) / \(totalText)"
    }

    private func finishModelUpdateDownload(exitCode: Int32, runID: UUID) {
        guard runID == updateDownloadRunID else { return }
        updateDownloadTimer?.invalidate()
        updateDownloadTimer = nil
        updateDownloadStdoutHandle?.readabilityHandler = nil
        updateDownloadStderrHandle?.readabilityHandler = nil
        updateDownloadStdoutReader?.flush()
        updateDownloadStdoutHandle = nil
        updateDownloadStderrHandle = nil
        updateDownloadStdoutReader = nil
        updateDownloadProcess = nil

        let wasCancelled = updateDownloadCancellationRequested
        let candidate = updateTargetCandidate
        let spec = updateTargetSpec
        let stagingRoot = updateStagingRoot
        let jobURL = updateJobURL
        let wasAppManaged = updateTargetWasAppManaged
        let fileManager = FileManager.default

        func cleanupFiles() {
            if let stagingRoot { try? fileManager.removeItem(at: stagingRoot) }
            if let jobURL { try? fileManager.removeItem(at: jobURL) }
        }
        func clearUpdateDownloadState() {
            modelUpdateDownloadingID = nil
            updateTargetCandidate = nil
            updateTargetSpec = nil
            updateStagingRoot = nil
            updateJobURL = nil
            updateDownloadCancellationRequested = false
        }

        if wasCancelled {
            cleanupFiles()
            modelUpdateDownloadStatus = "已取消模型更新（原模型未改动）"
            modelUpdateDownloadError = nil
            modelUpdateDownloadProgress = 0
            appendLog("已取消模型更新下载")
            clearUpdateDownloadState()
            return
        }

        guard exitCode == 0 else {
            cleanupFiles()
            let tail = updateDownloadStderrBuffer
                .tail(900)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let message = modelUpdateDownloadError
                ?? (tail.isEmpty ? "模型更新下载进程退出（\(exitCode)）" : String(tail.suffix(260)))
            modelUpdateDownloadStatus = "更新失败（原模型未改动）"
            modelUpdateDownloadError = message
            appendLog("模型更新下载失败：\(message)")
            clearUpdateDownloadState()
            return
        }

        guard let candidate,
              let spec,
              let stagingRoot,
              let downloads = candidate.downloads,
              !downloads.isEmpty else {
            cleanupFiles()
            modelUpdateDownloadStatus = "更新失败（原模型未改动）"
            modelUpdateDownloadError = "更新任务信息丢失，未替换模型。"
            appendLog("模型更新失败：更新任务信息丢失")
            clearUpdateDownloadState()
            return
        }

        let record = ModelUpdateStore.record(modelID: spec.id, downloads: downloads)
        let backupRoot = modelUpdatesRootURL.appendingPathComponent(
            "backup-\(runID.uuidString)",
            isDirectory: true
        )
        do {
            try ModelUpdateInstaller.apply(
                stagingRoot: stagingRoot,
                finalRoot: ModelStore.appManagedModelURL(for: spec),
                backupRoot: backupRoot,
                spec: spec,
                record: record
            )
        } catch {
            cleanupFiles()
            modelUpdateDownloadStatus = "更新失败（原模型未改动）"
            modelUpdateDownloadError = "替换模型失败：\(error.localizedDescription)"
            appendLog("模型更新替换失败：\(error.localizedDescription)")
            clearUpdateDownloadState()
            return
        }

        cleanupFiles()
        if let installed = ModelStore.scanAppManaged(spec) {
            installedModels[spec.id] = installed
        }
        modelUpdateDownloadProgress = 1
        modelUpdateDownloadStatus = "已更新并替换：\(spec.name)"
        modelUpdateDownloadError = nil
        modelUpdateCandidates.removeAll { $0.id == candidate.id }
        modelUpdateCheckedAt = Date()
        modelUpdateTargetModelID = spec.id
        modelUpdateCurrentChecked = true
        var message = "已更新并替换当前默认模型：\(spec.name)"
        if !wasAppManaged {
            message += "。旧 chatr_mlx 缓存保留，但 App 现在优先使用新版本。"
        }
        modelUpdateInstalledMessage = message
        clearUpdateDownloadState()
        appendLog("模型更新完成：\(spec.name)")
        refreshModelState(promptIfNoModel: false)
        runSystemCheck()
    }

    // MARK: - App updates

    private func startAppUpdateScheduler() {
        guard appUpdateTimer == nil else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
            self?.performScheduledAppUpdateCheck()
        }
        let timer = Timer(timeInterval: 4 * 60 * 60, repeats: true) { [weak self] _ in
            self?.performScheduledAppUpdateCheck()
        }
        RunLoop.main.add(timer, forMode: .common)
        appUpdateTimer = timer
    }

    private func performScheduledAppUpdateCheck() {
        guard availableAppUpdate == nil,
              !appUpdateInstalling,
              !appUpdateCheckInProgress else { return }
        guard AppUpdateBudget.consume() else { return }
        guard let currentVersion = AppUpdateService.currentAppVersion() else {
            appendLog("应用更新检查失败：无法读取当前版本号")
            return
        }
        appUpdateCheckInProgress = true
        Task { @MainActor [weak self] in
            do {
                let release = try await AppUpdateService.latestRelease(currentVersion: currentVersion)
                self?.finishAppUpdateCheck(release: release, error: nil)
            } catch {
                self?.finishAppUpdateCheck(release: nil, error: error)
            }
        }
    }

    private func finishAppUpdateCheck(release: AppUpdateRelease?, error: Error?) {
        appUpdateCheckInProgress = false
        if let error {
            appendLog("应用更新检查失败：\(error.localizedDescription)")
            return
        }
        guard let release else {
            appendLog("应用更新：已是最新版本")
            return
        }
        availableAppUpdate = release
        appUpdateTimer?.invalidate()
        appUpdateTimer = nil
        appendLog("应用更新：发现新版本 v\(release.versionText)")
    }

    func installAvailableAppUpdate() {
        guard let release = availableAppUpdate, !appUpdateInstalling else { return }
        guard !isGenerating, !isDownloadingModel, !isUpdatingModel, !isPreparingEnvironment else {
            appUpdateError = "当前正在生成图片或处理模型，请等任务完成后再更新应用。"
            return
        }
        let appURL = AppUpdateService.runningAppBundleURL
        do {
            try AppUpdateService.validateInstallLocation(appURL)
        } catch {
            appUpdateError = error.localizedDescription
            return
        }

        appUpdateError = nil
        appUpdateInstalling = true
        appUpdateStatus = "正在下载更新…"
        appendLog("开始下载应用更新：v\(release.versionText)")
        Task { @MainActor [weak self] in
            do {
                let prepared = try await AppUpdateService.downloadAndPrepare(release: release)
                guard let self else { return }
                self.appUpdateStatus = "正在安装更新，Tumio 即将重启…"
                do {
                    try AppUpdateService.launchInstaller(
                        prepared: prepared,
                        appURL: appURL
                    )
                    self.appendLog("应用更新已准备完成，正在重启 Tumio…")
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                        NSApp.terminate(nil)
                    }
                } catch {
                    try? FileManager.default.removeItem(at: prepared.runRoot)
                    self.appUpdateInstalling = false
                    self.appUpdateStatus = ""
                    self.appUpdateError = error.localizedDescription
                    self.appendLog("应用更新失败：\(error.localizedDescription)")
                }
            } catch {
                guard let self else { return }
                self.appUpdateInstalling = false
                self.appUpdateStatus = ""
                self.appUpdateError = error.localizedDescription
                self.appendLog("应用更新失败：\(error.localizedDescription)")
            }
        }
    }

    func clearAppUpdateError() {
        appUpdateError = nil
    }

    func generate() {
        guard canGenerate else {
            appendLog("请先安装并选择可用模型、填入提示词，且参考图不超过 6 张")
            return
        }
        let prompt = activePrompt
        guard let install = currentInstall else {
            appendLog("没有可用模型")
            return
        }
        let spec = install.spec
        guard spec.supportedSteps.contains(steps) else {
            appendLog("模型 \(spec.name) 不支持当前步数，请选择 \(spec.stepsText)")
            return
        }
        guard references.count <= 6 else {
            appendLog("参考图最多 6 张")
            return
        }
        guard let scriptURL = backendScriptURL else {
            appendLog("找不到 tumio_backend.py")
            return
        }
        let pythonURL = URL(fileURLWithPath: pythonPath)
        guard FileManager.default.isExecutableFile(atPath: pythonURL.path) else {
            appendLog("Python 解释器不存在或不可执行：\(pythonPath)")
            return
        }
        let dataURL = URL(fileURLWithPath: dataDirectory, isDirectory: true)
        let outputDirectoryURL = URL(fileURLWithPath: outputDirectory, isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: outputDirectoryURL, withIntermediateDirectories: true)
        } catch {
            appendLog("无法创建输出目录：\(error.localizedDescription)")
            return
        }

        let applicationSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let runsRoot = applicationSupport.appendingPathComponent("Tumio/Runs", isDirectory: true)
        let currentRunID = UUID()
        let runDir = runsRoot.appendingPathComponent(currentRunID.uuidString)
        do {
            try FileManager.default.createDirectory(at: runDir, withIntermediateDirectories: true)
        } catch {
            appendLog("无法创建任务目录：\(error.localizedDescription)")
            return
        }

        var referencePaths: [String] = []
        do {
            for (index, reference) in references.enumerated() {
                let filename = String(format: "reference_%02d.png", index + 1)
                let fileURL = runDir.appendingPathComponent(filename)
                try reference.pngData.write(to: fileURL, options: .atomic)
                referencePaths.append(fileURL.path)
            }
        } catch {
            appendLog("无法写入参考图：\(error.localizedDescription)")
            return
        }

        let outputURL = makeOutputURL(in: outputDirectoryURL)
        let isChatR = spec.id == ModelCatalog.chatrOmni.id
        let loraURL = install.loraURL(for: steps)
        if spec.requiresLoRA && loraURL == nil {
            appendLog("模型 \(spec.name) 缺少 \(steps) 步 LoRA 文件，请重新安装")
            return
        }
        let guidance = (isChatR && steps == 35) ? 5.0 : 1.0
        let negativePrompt: String? = (isChatR && steps == 35) ? " " : nil

        let job: [String: Any] = [
            "references": referencePaths,
            "prompt": prompt,
            "steps": steps,
            "seed": max(0, seed),
            "width": outputAspect.width,
            "height": outputAspect.height,
            "output": outputURL.path,
            "output_resolution": 1024,
            "low_ram": lowRAM,
            "compute_precision": computeFloat16 ? "float16" : NSNull(),
            "model_id": spec.id,
            "model_path": install.modelURL.path,
            "model_config": spec.runtimeConfig.rawValue,
            "lora_path": loraURL?.path ?? NSNull(),
            "guidance": guidance,
            "negative_prompt": negativePrompt ?? NSNull(),
            "auto_optimize_prompt": autoOptimizePrompt && !references.isEmpty && spec.supportsPromptOptimization
        ]
        let jobURL = runDir.appendingPathComponent("job.json")
        do {
            let data = try JSONSerialization.data(withJSONObject: job, options: [.prettyPrinted, .sortedKeys])
            try data.write(to: jobURL, options: .atomic)
        } catch {
            appendLog("无法写入任务文件：\(error.localizedDescription)")
            return
        }

        logs.removeAll()
        progress = 0
        status = "准备启动本地模型…"
        resultImage = nil
        resultURL = nil
        resultMetrics = nil
        promptWasOptimized = false
        optimizedPrompt = nil
        promptAuditReason = nil
        promptOptimizationSeconds = nil
        generationModelName = spec.name
        stopGPUSampling()
        gpuSamples.removeAll()
        isGenerating = true
        cancellationRequested = false
        receivedResult = false
        receivedError = false
        pendingOutputURL = outputURL
        runDirectory = runDir
        runID = currentRunID
        stderrBuffer = LockedText()

        let process = Process()
        process.executableURL = pythonURL
        process.arguments = [scriptURL.path, jobURL.path]
        process.currentDirectoryURL = dataURL
        var environment = ProcessInfo.processInfo.environment
        environment["HF_HOME"] = dataURL.appendingPathComponent("hf_cache").path
        environment["HF_HUB_OFFLINE"] = "1"
        environment["HF_HUB_DISABLE_TELEMETRY"] = "1"
        environment["PYTHONUNBUFFERED"] = "1"
        environment["PYTHONIOENCODING"] = "utf-8"
        process.environment = environment
        process.qualityOfService = .userInitiated

        let outputPipe = Pipe()
        let errorPipe = Pipe()
        process.standardOutput = outputPipe
        process.standardError = errorPipe
        process.standardInput = FileHandle.nullDevice
        stdoutHandle = outputPipe.fileHandleForReading
        stderrHandle = errorPipe.fileHandleForReading

        let stdoutReader = LineReader { [weak self] line in
            DispatchQueue.main.async { [weak self] in
                self?.handleEventLine(line)
            }
        }
        self.stdoutReader = stdoutReader
        let errorBuffer = self.stderrBuffer
        let stderrReader = LineReader { line in
            errorBuffer.append(line + "\n")
        }
        outputPipe.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if !data.isEmpty { stdoutReader.feed(data) }
        }
        errorPipe.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if !data.isEmpty { stderrReader.feed(data) }
        }
        process.terminationHandler = { [weak self] finished in
            let exitCode = finished.terminationStatus
            let finishedRunID = currentRunID
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
                self?.finishRun(exitCode: exitCode, runID: finishedRunID)
            }
        }

        do {
            try process.run()
            self.process = process
            startGPUSampling()
            appendLog("启动本地生成：\(spec.name)，\(references.isEmpty ? "文生图" : "参考图编辑")，\(steps) 步，\(outputAspect.label)")
        } catch {
            isGenerating = false
            stopGPUSampling()
            status = "启动失败"
            appendLog("无法启动后端：\(error.localizedDescription)")
            outputPipe.fileHandleForReading.readabilityHandler = nil
            errorPipe.fileHandleForReading.readabilityHandler = nil
        }
    }

    func cancelGeneration() {
        guard let process, isGenerating else { return }
        cancellationRequested = true
        status = "取消中…"
        appendLog("正在取消生成…")
        process.terminate()
    }

    func revealResultInFinder() {
        guard let resultURL else { return }
        NSWorkspace.shared.activateFileViewerSelecting([resultURL])
    }

    private func makeOutputURL(in directory: URL) -> URL {
        let base = Self.fileFormatter.string(from: Date())
        var candidate = directory.appendingPathComponent("Tumio_\(base).png")
        var suffix = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            candidate = directory.appendingPathComponent("Tumio_\(base)_\(suffix).png")
            suffix += 1
        }
        return candidate
    }

    private func handleEventLine(_ line: String) {
        guard !line.isEmpty, let data = line.data(using: .utf8) else { return }
        guard let event = try? JSONDecoder().decode(BackendEvent.self, from: data) else {
            return
        }
        switch event.type {
        case "progress":
            if let value = event.value {
                progress = min(1, max(0, value))
            }
            if let current = event.current, let total = event.total {
                status = "去噪 \(current)/\(total)"
            } else if let message = event.message {
                status = message
            }
        case "log":
            if let message = event.message { appendLog(message) }
        case "result":
            receivedResult = true
            if let image = event.image {
                let url = URL(fileURLWithPath: image)
                resultURL = url
                resultImage = NSImage(contentsOf: url)
                status = "完成"
                progress = 1
                stopGPUSampling()
                let gpuAverage: Double?
                let gpuPeak: Double?
                if gpuSamples.isEmpty {
                    gpuAverage = nil
                    gpuPeak = nil
                } else {
                    gpuAverage = gpuSamples.reduce(0, +) / Double(gpuSamples.count)
                    gpuPeak = gpuSamples.max()
                }
                if let totalSeconds = event.totalSeconds {
                    let cpuAverage = event.cpuAverageCores ?? event.cpuSeconds.flatMap { cpu in
                        totalSeconds > 0 ? cpu / totalSeconds : nil
                    }
                    let promptOptimized = event.promptOptimized ?? false
                    promptWasOptimized = promptOptimized
                    optimizedPrompt = promptOptimized ? event.promptUsed : nil
                    promptAuditReason = promptOptimized ? event.promptAuditReason : nil
                    promptOptimizationSeconds = event.promptOptimizationSeconds
                    resultMetrics = GenerationMetrics(
                        totalSeconds: totalSeconds,
                        generationSeconds: event.generationSeconds,
                        loadSeconds: event.loadSeconds,
                        peakMemoryGB: event.peakMemoryGB,
                        cpuSeconds: event.cpuSeconds,
                        cpuAverageCores: cpuAverage,
                        processPeakRSSGB: event.processPeakRSSGB,
                        gpuAveragePercent: gpuAverage,
                        gpuPeakPercent: gpuPeak,
                        steps: event.steps,
                        width: event.width,
                        height: event.height,
                        modelName: generationModelName,
                        promptWasOptimized: promptOptimized,
                        promptOptimizationSeconds: event.promptOptimizationSeconds
                    )
                }
                let seconds = event.totalSeconds.map { String(format: "%.1f", $0) } ?? "?"
                let peak = event.peakMemoryGB.map { String(format: "%.1f", $0) } ?? "?"
                var log = "生成完成：用时 \(seconds)s，峰值 \(peak) GB"
                if let gpuAverage {
                    log += "，GPU 平均 \(Int(gpuAverage.rounded()))%"
                }
                if let cpuAverage = resultMetrics?.cpuAverageCores {
                    log += "，CPU 平均 \(String(format: "%.1f", cpuAverage)) 核"
                }
                appendLog(log)
            }
        case "error":
            receivedError = true
            status = "生成失败"
            if let message = event.message {
                appendLog("错误：\(message)")
            }
        default:
            break
        }
    }

    private func finishRun(exitCode: Int32, runID finishedRunID: UUID) {
        guard finishedRunID == runID else { return }
        stopGPUSampling()
        stdoutHandle?.readabilityHandler = nil
        stderrHandle?.readabilityHandler = nil
        stdoutReader?.flush()
        let wasCancelled = cancellationRequested

        isGenerating = false
        process = nil

        if wasCancelled {
            status = "已取消"
            appendLog("已取消生成")
        } else if exitCode == 0 {
            if !receivedResult, let pendingOutputURL,
               FileManager.default.fileExists(atPath: pendingOutputURL.path) {
                resultURL = pendingOutputURL
                resultImage = NSImage(contentsOf: pendingOutputURL)
                receivedResult = true
                progress = 1
                status = "完成"
            }
            if receivedResult {
                status = "完成"
            } else {
                status = "生成失败"
                appendLog("后端已退出，但没有返回结果")
            }
        } else {
            status = "生成失败"
            if !receivedError {
                let tail = stderrBuffer.tail(1_500).trimmingCharacters(in: .whitespacesAndNewlines)
                appendLog("生成进程异常退出（\(exitCode)）")
                if !tail.isEmpty { appendLog(tail) }
            }
        }
        pendingOutputURL = nil
    }

    private func startGPUSampling() {
        stopGPUSampling()
        gpuSamples.removeAll()
        gpuSampleTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            guard let self, self.isGenerating else { return }
            if let value = GPUUtilizationReader.sample() {
                self.gpuSamples.append(value)
            }
        }
    }

    private func stopGPUSampling() {
        gpuSampleTimer?.invalidate()
        gpuSampleTimer = nil
    }
}
